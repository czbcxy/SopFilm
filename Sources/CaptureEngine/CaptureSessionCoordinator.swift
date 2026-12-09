import CoreGraphics
import Foundation
import FramingCore
import ImageIO
import UniformTypeIdentifiers

/// End-to-end live capture orchestrator tying together:
/// - `ScreenStreamCapture` + `FrameRingBuffer` (18fps, ~100ms pre-frame lock, 350ms post-frame capture)
/// - `GlobalEventMonitor` (`.listenOnly` event tap)
/// - `AccessibilityInspector` (3-tier AX + Chromium wake-up + Sobel fallback)
/// - `VisionPrivacyScanner` (100% on-device OCR privacy detection)
/// - `GestureConsolidator` (double-click merge, drag recognition, window-activation noise folding)
@MainActor
public final class CaptureSessionCoordinator: ObservableObject {

    @Published public private(set) var isRecording: Bool = false
    @Published public var steps: [SOPStepEvent] = []
    @Published public private(set) var lastCapturedThumbnail: CGImage?
    @Published public private(set) var lastCapturePulseID: Int = 0
    @Published public private(set) var lastErrorMessage: String?
    @Published public var collapseActivationNoise: Bool = true
    @Published public var autoPrivacyScanEnabled: Bool = true

    private let ringBuffer = FrameRingBuffer(capacity: 8)
    private lazy var screenCapture = ScreenStreamCapture(ringBuffer: ringBuffer)
    private let axInspector = AccessibilityInspector()
    private var eventMonitor: GlobalEventMonitor?
    private let diskQueue = DispatchQueue(label: "com.sopfilm.session-disk", qos: .utility)

    /// Thread-safe holder for the `Frame_Pre` locked immediately at `mouseDown` (`t - ~100ms`).
    private let pendingPreFrameBox = PendingFrameBox()
    private var currentSessionDir: URL?

    public init() {}

    /// Starts a live recording session. Requires Screen Recording + Accessibility permissions.
    public func startRecording() async -> Bool {
        guard !isRecording else { return true }
        lastErrorMessage = nil

        let perms = PermissionsManager.currentStatus()
        guard perms.screenRecordingGranted else {
            lastErrorMessage = "请先在「系统设置 → 隐私与安全性 → 屏幕录制」中授权 SopFilm，然后重试。"
            PermissionsManager.requestScreenRecording()
            return false
        }
        guard perms.accessibilityGranted else {
            lastErrorMessage = "请先在「系统设置 → 隐私与安全性 → 辅助功能」中授权 SopFilm，以便监听点击并识别控件。"
            PermissionsManager.requestAccessibilityPrompt()
            return false
        }

        // Prepare session storage folder.
        let sessionDir = Self.makeSessionDirectory()
        currentSessionDir = sessionDir

        do {
            try await screenCapture.start()
        } catch {
            lastErrorMessage = "启动屏幕采集流失败：\(error.localizedDescription)"
            return false
        }

        let monitor = GlobalEventMonitor(
            onMouseDown: { [weak self] timestampMs, globalPointPt, _, _ in
                self?.lockPreFrameOnMouseDown(timestampMs: timestampMs, globalPointPt: globalPointPt)
            },
            onMouseUp: { [weak self] action in
                self?.handlePointerActionCompleted(action)
            }
        )

        guard monitor.start() else {
            screenCapture.stop()
            lastErrorMessage = "无法创建只读事件监听器（请确认辅助功能权限已开启）。"
            return false
        }

        self.eventMonitor = monitor
        self.steps = []
        self.lastCapturedThumbnail = nil
        self.isRecording = true
        return true
    }

    /// Stops recording and returns the captured step list.
    @discardableResult
    public func stopRecording() -> [SOPStepEvent] {
        guard isRecording else { return steps }
        eventMonitor?.stop()
        eventMonitor = nil
        screenCapture.stop()
        isRecording = false
        return steps
    }

    /// Loads the built-in 4-step high-resolution Demo sample in `< 0.2s` (no permissions required).
    public func loadDemoSample() {
        if isRecording {
            stopRecording()
        }
        let demo = DemoSampleGenerator.generateDemoSteps()
        steps = demo
        lastCapturedThumbnail = demo.last?.framePreImage
        lastCapturePulseID += 1
        lastErrorMessage = nil
    }

    // MARK: - Mouse Lifecycle Handling

    nonisolated private func lockPreFrameOnMouseDown(timestampMs: Int64, globalPointPt: CGPoint) {
        // Immediately lock Frame_Pre from `t - 100ms` in the ring buffer.
        let targetPreTs = timestampMs - 100
        let frame = ringBuffer.frame(
            forGlobalPointPt: globalPointPt,
            closestTo: targetPreTs,
            preferBeforeOrAt: true
        )
        pendingPreFrameBox.set(frame)
    }

    nonisolated private func handlePointerActionCompleted(_ action: RawPointerAction) {
        let lockedPre = pendingPreFrameBox.take()

        let preFrame = lockedPre ?? ringBuffer.frame(
            forGlobalPointPt: action.downPointPt,
            closestTo: action.downTimestampMs - 100,
            preferBeforeOrAt: true
        )

        guard let preFrame else { return }

        let gesture = GestureConsolidator.classifyAction(action)
        let displayFramePt = preFrame.displayFramePt
        let pointerNorm = CoordinateNormalizer.normalizePoint(action.downPointPt, inDisplayFramePt: displayFramePt)
        let dragEndNorm: CGPoint? = (gesture == .drag)
            ? CoordinateNormalizer.normalizePoint(action.upPointPt, inDisplayFramePt: displayFramePt)
            : nil

        Task { [weak self] in
            guard let self else { return }

            // 1. Run 3-tier AX + Sobel inspection on dedicated serial queue.
            let inspected = await self.axInspector.inspect(
                globalPointPt: action.downPointPt,
                displayFramePt: displayFramePt,
                framePreImage: preFrame.image,
                frameSizePx: preFrame.frameSizePx,
                scaleFactor: preFrame.scaleFactor
            )

            // 2. Run 100% on-device Vision privacy scanning off main thread.
            let shouldScan = await MainActor.run { self.autoPrivacyScanEnabled }
            let sensitiveRegions: [SensitiveRegion]
            if shouldScan {
                sensitiveRegions = await Task.detached(priority: .userInitiated) {
                    VisionPrivacyScanner.scan(
                        image: preFrame.image,
                        targetRectNorm: inspected.targetRectNorm.rect,
                        isSecureField: inspected.semantics.isSecureField,
                        secureFieldRectsNorm: inspected.secureFieldRectsNorm
                    )
                }.value
            } else if inspected.semantics.isSecureField {
                sensitiveRegions = [
                    SensitiveRegion(
                        rect: inspected.targetRectNorm.rect,
                        kind: .passwordField,
                        matchedPreview: "••••••••",
                        enabled: true
                    )
                ]
            } else {
                sensitiveRegions = []
            }

            let stepId = UUID()
            let sessionDir = await MainActor.run { self.currentSessionDir }
            let prePath = self.persistFrameAsync(preFrame.image, stepId: stepId, suffix: "pre", in: sessionDir)

            let incomingStep = SOPStepEvent(
                stepId: stepId,
                index: 1,
                timestampMs: action.downTimestampMs,
                gesture: gesture,
                modifiers: action.modifiers,
                framePrePath: prePath,
                framePostPath: nil,
                frameSizePx: preFrame.frameSizePx,
                scaleFactor: preFrame.scaleFactor,
                windowContext: inspected.windowContext,
                pointerNorm: pointerNorm,
                dragEndNorm: dragEndNorm,
                targetRectNorm: inspected.targetRectNorm,
                siblingRectsNorm: inspected.siblingRectsNorm,
                semantics: inspected.semantics,
                sensitiveRectsNorm: sensitiveRegions,
                framePreImage: preFrame.image,
                framePostImage: nil
            )

            await MainActor.run {
                guard self.isRecording else { return }
                self.steps = GestureConsolidator.appendAndConsolidate(
                    existing: self.steps,
                    incoming: incomingStep,
                    collapseActivationNoise: self.collapseActivationNoise
                )
                self.lastCapturedThumbnail = preFrame.image
                self.lastCapturePulseID += 1
            }

            // 3. Asynchronously capture Frame_Post 350ms after mouseUp.
            let displayID = preFrame.displayID
            try? await Task.sleep(nanoseconds: 350_000_000)
            if let postFrame = self.ringBuffer.latestFrame(for: displayID) {
                let postPath = self.persistFrameAsync(postFrame.image, stepId: stepId, suffix: "post", in: sessionDir)
                await MainActor.run {
                    if let idx = self.steps.firstIndex(where: { $0.stepId == stepId }) {
                        self.steps[idx].framePostPath = postPath
                        self.steps[idx].framePostImage = postFrame.image
                    }
                }
            }
        }
    }

    nonisolated private func persistFrameAsync(
        _ image: CGImage,
        stepId: UUID,
        suffix: String,
        in dir: URL?
    ) -> String {
        guard let dir else { return "memory://\(stepId.uuidString)-\(suffix)" }
        let fileURL = dir.appendingPathComponent("\(stepId.uuidString)-\(suffix).png")
        diskQueue.async {
            guard let dest = CGImageDestinationCreateWithURL(fileURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                return
            }
            CGImageDestinationAddImage(dest, image, nil)
            CGImageDestinationFinalize(dest)
        }
        return fileURL.path
    }

    private static func makeSessionDirectory() -> URL? {
        let fm = FileManager.default
        guard let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let folder = appSupport
            .appendingPathComponent("SopFilm", isDirectory: true)
            .appendingPathComponent("Sessions", isDirectory: true)
            .appendingPathComponent("session-\(formatter.string(from: Date()))", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}

private final class PendingFrameBox: @unchecked Sendable {
    private let lock = NSLock()
    private var frame: TimestampedFrame?

    func set(_ newFrame: TimestampedFrame?) {
        lock.lock()
        frame = newFrame
        lock.unlock()
    }

    func take() -> TimestampedFrame? {
        lock.lock()
        let value = frame
        frame = nil
        lock.unlock()
        return value
    }
}

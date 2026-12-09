import CoreGraphics
import Foundation
import FramingCore

/// End-to-end live capture orchestrator tying together:
/// - `ScreenStreamCapture` + `FrameRingBuffer` (18fps, ~100ms pre-frame lock, purely in-memory)
/// - `GlobalEventMonitor` (`.listenOnly` event tap)
/// - Own-PID window hit-test filter (ignores clicks on SopFilm's own HUD / Workbench)
/// - `AccessibilityInspector` (3-tier AX + Chromium wake-up + Sobel fallback)
/// - `VisionPrivacyScanner` (100% on-device OCR privacy detection)
/// - Monotonic sequence ordering + `GestureConsolidator` (guarantees chronological order & double-click merge)
/// - Drain-on-stop lifecycle (waits for all in-flight capture tasks so the final click is never dropped)
@MainActor
public final class CaptureSessionCoordinator: ObservableObject {

    public typealias OwnWindowHitTester = @Sendable (_ globalPointPt: CGPoint) -> Bool
    public typealias StepProcessor = @Sendable (
        _ action: RawPointerAction,
        _ preFrame: TimestampedFrame,
        _ autoPrivacyScan: Bool
    ) async -> SOPStepEvent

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

    private let ownWindowHitTester: OwnWindowHitTester
    private let customStepProcessor: StepProcessor?

    /// Thread-safe state shared with nonisolated event tap callbacks.
    private let captureState = CaptureStateBox()

    /// Active recording session ID (remains valid during stop-draining so in-flight steps commit).
    private var activeSessionID: UUID?
    /// Raw captured steps with monotonic capture sequence numbers for deterministic chronological sorting.
    private var rawSessionSteps: [(seq: Int, step: SOPStepEvent)] = []
    /// Tracked in-flight async capture tasks drained on `stopRecording()`.
    private var inFlightTasks: [UUID: Task<Void, Never>] = [:]

    public init(
        ownWindowHitTester: @escaping OwnWindowHitTester = { point in
            AccessibilityInspector.isPointInsideOwnWindow(point)
        },
        stepProcessor: StepProcessor? = nil
    ) {
        self.ownWindowHitTester = ownWindowHitTester
        self.customStepProcessor = stepProcessor
    }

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

        clearSessionStorage()

        do {
            try await screenCapture.start()
        } catch {
            lastErrorMessage = "启动屏幕采集流失败：\(error.localizedDescription)"
            return false
        }

        let sessionID = UUID()
        activeSessionID = sessionID
        captureState.beginSession(sessionID: sessionID)

        let monitor = GlobalEventMonitor(
            onMouseDown: { [weak self] timestampMs, globalPointPt, _, _ in
                self?.lockPreFrameOnMouseDown(timestampMs: timestampMs, globalPointPt: globalPointPt)
            },
            onMouseUp: { [weak self] action in
                self?.handlePointerActionCompleted(action)
            }
        )

        guard monitor.start() else {
            captureState.stopAcceptingEvents()
            activeSessionID = nil
            screenCapture.stop()
            lastErrorMessage = "无法创建只读事件监听器（请确认辅助功能权限已开启）。"
            return false
        }

        self.eventMonitor = monitor
        self.isRecording = true
        return true
    }

    /// Stops recording gracefully:
    /// 1. Immediately stops event intake so no further clicks enter.
    /// 2. Drains ALL in-flight async AX/Vision capture tasks so the final click is never lost.
    /// 3. Closes `isRecording` and stops `ScreenStreamCapture`.
    @discardableResult
    public func stopRecording() async -> [SOPStepEvent] {
        guard isRecording || !inFlightTasks.isEmpty else { return steps }

        // 1. Freeze new event intake immediately.
        captureState.stopAcceptingEvents()
        eventMonitor?.stop()
        eventMonitor = nil

        // 2. Drain all pending enqueues (from eventTap thread) and in-flight pointer processing tasks.
        while captureState.hasPendingEnqueues || !inFlightTasks.isEmpty {
            if !inFlightTasks.isEmpty {
                let pending = Array(inFlightTasks.values)
                for task in pending {
                    await task.value
                }
            } else {
                await Task.yield()
            }
        }

        // 3. Shut down stream and finalize state.
        screenCapture.stop()
        ringBuffer.clear()
        activeSessionID = nil
        isRecording = false
        return steps
    }

    /// Immediate synchronous shutdown intended strictly for `applicationWillTerminate`.
    public func forceStopOnTerminate() {
        captureState.stopAcceptingEvents()
        eventMonitor?.stop()
        eventMonitor = nil
        for task in inFlightTasks.values {
            task.cancel()
        }
        inFlightTasks.removeAll()
        screenCapture.stop()
        ringBuffer.clear()
        activeSessionID = nil
        isRecording = false
    }

    /// Clears all in-memory captured frames and steps so raw frames are promptly reclaimed.
    public func clearSessionStorage() {
        rawSessionSteps.removeAll()
        steps.removeAll()
        lastCapturedThumbnail = nil
        ringBuffer.clear()
    }

    /// Loads the built-in 4-step high-resolution Demo sample in `< 0.2s` (no permissions required).
    public func loadDemoSample() {
        if isRecording {
            forceStopOnTerminate()
        }
        clearSessionStorage()
        let demo = DemoSampleGenerator.generateDemoSteps()
        steps = demo
        lastCapturedThumbnail = demo.last?.framePreImage
        lastCapturePulseID += 1
        lastErrorMessage = nil
    }

    // MARK: - Testing Seams

    /// Starts a lightweight recording session without ScreenCaptureKit/CGEventTap for deterministic unit tests.
    public func beginTestingSession() {
        clearSessionStorage()
        let sessionID = UUID()
        activeSessionID = sessionID
        captureState.beginSession(sessionID: sessionID)
        isRecording = true
    }

    /// Simulates a `mouseDown` + `mouseUp` pointer action with a pre-captured frame during tests.
    public func submitTestingPointerAction(_ action: RawPointerAction, preFrame: TimestampedFrame) {
        guard captureState.isAcceptingEvents else { return }
        if ownWindowHitTester(action.downPointPt) {
            return
        }
        enqueueCapturedAction(action: action, preFrame: preFrame)
    }

    // MARK: - Mouse Lifecycle Handling

    nonisolated private func lockPreFrameOnMouseDown(timestampMs: Int64, globalPointPt: CGPoint) {
        guard captureState.isAcceptingEvents else { return }

        // Ignore clicks targeting SopFilm's own visible HUD or Workbench window.
        if ownWindowHitTester(globalPointPt) {
            captureState.markCurrentClickIgnored()
            return
        }

        // Immediately lock Frame_Pre from `t - 100ms` in the ring buffer.
        let targetPreTs = timestampMs - 100
        let frame = ringBuffer.frame(
            forGlobalPointPt: globalPointPt,
            closestTo: targetPreTs,
            preferBeforeOrAt: true
        )
        captureState.setPendingPreFrame(frame)
    }

    nonisolated private func handlePointerActionCompleted(_ action: RawPointerAction) {
        let pending = captureState.takePendingClick()
        guard pending.accepting else { return }

        if pending.wasIgnored || ownWindowHitTester(action.downPointPt) {
            return
        }

        let preFrame = pending.frame ?? ringBuffer.frame(
            forGlobalPointPt: action.downPointPt,
            closestTo: action.downTimestampMs - 100,
            preferBeforeOrAt: true
        )
        guard let preFrame else { return }

        captureState.incrementPendingEnqueue()
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.enqueueCapturedAction(action: action, preFrame: preFrame)
            self.captureState.decrementPendingEnqueue()
        }
    }

    private func enqueueCapturedAction(action: RawPointerAction, preFrame: TimestampedFrame) {
        guard let sessionID = activeSessionID else { return }

        let seq = captureState.nextSequenceNumber()
        let taskID = UUID()
        let autoScan = autoPrivacyScanEnabled

        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            defer {
                self.inFlightTasks.removeValue(forKey: taskID)
            }

            let step: SOPStepEvent
            if let processor = self.customStepProcessor {
                step = await processor(action, preFrame, autoScan)
            } else {
                step = await self.buildStepEvent(
                    action: action,
                    preFrame: preFrame,
                    autoPrivacyScan: autoScan
                )
            }

            // Commit if this session is still active (either recording or draining on stop).
            guard self.activeSessionID == sessionID else { return }
            self.rawSessionSteps.append((seq: seq, step: step))

            let orderedRaw = self.rawSessionSteps
                .sorted { lhs, rhs in
                    if lhs.step.timestampMs != rhs.step.timestampMs {
                        return lhs.step.timestampMs < rhs.step.timestampMs
                    }
                    return lhs.seq < rhs.seq
                }
                .map(\.step)

            self.steps = GestureConsolidator.consolidate(
                steps: orderedRaw,
                collapseActivationNoise: self.collapseActivationNoise
            )
            self.lastCapturedThumbnail = preFrame.image
            self.lastCapturePulseID += 1
        }

        inFlightTasks[taskID] = task
    }

    nonisolated private func buildStepEvent(
        action: RawPointerAction,
        preFrame: TimestampedFrame,
        autoPrivacyScan: Bool
    ) async -> SOPStepEvent {
        let gesture = GestureConsolidator.classifyAction(action)
        let displayFramePt = preFrame.displayFramePt
        let pointerNorm = CoordinateNormalizer.normalizePoint(action.downPointPt, inDisplayFramePt: displayFramePt)
        let dragEndNorm: CGPoint? = (gesture == .drag)
            ? CoordinateNormalizer.normalizePoint(action.upPointPt, inDisplayFramePt: displayFramePt)
            : nil

        // 1. Run 3-tier AX + Sobel inspection on dedicated serial queue.
        let inspected = await axInspector.inspect(
            globalPointPt: action.downPointPt,
            displayFramePt: displayFramePt,
            framePreImage: preFrame.image,
            frameSizePx: preFrame.frameSizePx,
            scaleFactor: preFrame.scaleFactor
        )

        // 2. Run 100% on-device Vision privacy scanning off main thread.
        let sensitiveRegions: [SensitiveRegion]
        if autoPrivacyScan {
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

        // Keep raw unredacted screenshots strictly in memory (never written permanently to disk).
        let stepId = UUID()
        return SOPStepEvent(
            stepId: stepId,
            index: 1,
            timestampMs: action.downTimestampMs,
            gesture: gesture,
            modifiers: action.modifiers,
            framePrePath: "memory://\(stepId.uuidString)-pre",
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
    }
}

private final class CaptureStateBox: @unchecked Sendable {
    private let lock = NSLock()
    private var acceptingEvents: Bool = false
    private var sessionID: UUID?
    private var sequenceCounter: Int = 0
    private var pendingPreFrame: TimestampedFrame?
    private var ignoreCurrentClick: Bool = false
    private var pendingEnqueues: Int = 0

    var isAcceptingEvents: Bool {
        lock.withLock { acceptingEvents }
    }

    var hasPendingEnqueues: Bool {
        lock.withLock { pendingEnqueues > 0 }
    }

    func incrementPendingEnqueue() {
        lock.withLock { pendingEnqueues += 1 }
    }

    func decrementPendingEnqueue() {
        lock.withLock { pendingEnqueues = max(0, pendingEnqueues - 1) }
    }

    func beginSession(sessionID: UUID) {
        lock.withLock {
            self.sessionID = sessionID
            self.acceptingEvents = true
            self.sequenceCounter = 0
            self.pendingPreFrame = nil
            self.ignoreCurrentClick = false
            self.pendingEnqueues = 0
        }
    }

    func stopAcceptingEvents() {
        lock.withLock {
            self.acceptingEvents = false
            self.pendingPreFrame = nil
            self.ignoreCurrentClick = false
        }
    }

    func nextSequenceNumber() -> Int {
        lock.withLock {
            sequenceCounter += 1
            return sequenceCounter
        }
    }

    func markCurrentClickIgnored() {
        lock.withLock {
            ignoreCurrentClick = true
            pendingPreFrame = nil
        }
    }

    func setPendingPreFrame(_ frame: TimestampedFrame?) {
        lock.withLock {
            ignoreCurrentClick = false
            pendingPreFrame = frame
        }
    }

    func takePendingClick() -> (accepting: Bool, wasIgnored: Bool, frame: TimestampedFrame?) {
        lock.withLock {
            let result = (acceptingEvents, ignoreCurrentClick, pendingPreFrame)
            ignoreCurrentClick = false
            pendingPreFrame = nil
            return result
        }
    }
}

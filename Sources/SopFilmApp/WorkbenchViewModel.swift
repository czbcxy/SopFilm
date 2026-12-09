import AppKit
import CaptureEngine
import Combine
import CoreGraphics
import FilmRenderer
import Foundation
import FramingCore
import UniformTypeIdentifiers

public enum PreviewMode: String, CaseIterable, Identifiable {
    case singleFrame = "单步精修"
    case longStrip = "长图总览"

    public var id: String { rawValue }
}

/// Central view model driving both the Recording HUD and the 5-Second Film Workbench.
@MainActor
public final class WorkbenchViewModel: ObservableObject {

    @Published public var selectedTheme: FilmThemeID = .darkroomSilver {
        didSet { rerenderAll() }
    }
    @Published public var selectedAspectRatio: FilmAspectRatio = .ratio16x10 {
        didSet { rerenderAll() }
    }
    @Published public var previewMode: PreviewMode = .singleFrame
    @Published public var documentTitle: String = ""
    @Published public var selectedStepID: UUID?
    @Published public var permissionStatus: PermissionStatus = PermissionsManager.currentStatus()
    @Published public var statusToast: String?
    @Published public var isPolishingCopy: Bool = false
    @Published public var showAIPolishSheet: Bool = false
    @Published public var aiPolishConfig: AIPolishConfig = AIPolishConfig.load()

    @Published public private(set) var renderedCardCache: [UUID: CGImage] = [:]
    @Published public private(set) var renderedLongStrip: CGImage?

    public let captureCoordinator: CaptureSessionCoordinator
    private let frameRenderer = FilmFrameRenderer()
    private lazy var stripExporter = FilmLongStripExporter(frameRenderer: frameRenderer)
    private lazy var htmlExporter = InteractiveHTMLExporter(frameRenderer: frameRenderer)

    private var cancellables: Set<AnyCancellable> = []
    private var toastClearTask: Task<Void, Never>?

    /// Callbacks wired by AppDelegate to show/hide the HUD and bring up the Workbench window.
    public var onShowHUD: (() -> Void)?
    public var onHideHUD: (() -> Void)?
    public var onOpenWorkbench: (() -> Void)?

    public init(captureCoordinator: CaptureSessionCoordinator = CaptureSessionCoordinator()) {
        self.captureCoordinator = captureCoordinator

        captureCoordinator.$steps
            .receive(on: RunLoop.main)
            .sink { [weak self] newSteps in
                guard let self else { return }
                if self.selectedStepID == nil || !newSteps.contains(where: { $0.stepId == self.selectedStepID }) {
                    self.selectedStepID = newSteps.first?.stepId
                }
                if self.documentTitle.isEmpty, let appName = newSteps.first?.windowContext.appName, !appName.isEmpty {
                    self.documentTitle = "\(appName) 操作指南"
                }
                self.rerenderAll()
            }
            .store(in: &cancellables)
    }

    public var steps: [SOPStepEvent] {
        captureCoordinator.steps
    }

    public var isRecording: Bool {
        captureCoordinator.isRecording
    }

    public var renderOptions: FilmRenderOptions {
        FilmRenderOptions(
            theme: selectedTheme,
            aspectRatio: selectedAspectRatio,
            scale: 2.0
        )
    }

    public var selectedStep: SOPStepEvent? {
        guard let id = selectedStepID else { return steps.first }
        return steps.first(where: { $0.stepId == id }) ?? steps.first
    }

    public var selectedFraming: FramingResult? {
        guard let step = selectedStep else { return nil }
        return FramingEngine.computeFraming(for: step, aspectRatio: selectedAspectRatio)
    }

    // MARK: - Permissions

    public func refreshPermissions() {
        permissionStatus = PermissionsManager.currentStatus()
    }

    public func requestScreenRecording() {
        PermissionsManager.requestScreenRecording()
        PermissionsManager.openScreenRecordingSettings()
        refreshPermissions()
    }

    public func requestAccessibility() {
        PermissionsManager.requestAccessibilityPrompt()
        PermissionsManager.openAccessibilitySettings()
        refreshPermissions()
    }

    // MARK: - Recording Lifecycle

    public func toggleRecording() {
        if isRecording {
            stopRecordingAndOpenWorkbench()
        } else {
            Task {
                await startRecording()
            }
        }
    }

    public func startRecording() async {
        refreshPermissions()
        let started = await captureCoordinator.startRecording()
        if started {
            onShowHUD?()
            showToast("录制已开始 · 每次点击自动抓帧，按 ⌥⇧R 结束出片")
        } else {
            onOpenWorkbench?()
            if let err = captureCoordinator.lastErrorMessage {
                showToast(err)
            }
        }
    }

    public func stopRecordingAndOpenWorkbench() {
        let captured = captureCoordinator.stopRecording()
        onHideHUD?()
        if captured.isEmpty {
            showToast("未捕获到操作步骤，已打开工作台（可点击「载入示例胶片」体验）")
        } else {
            selectedStepID = captured.first?.stepId
            rerenderAll()
            showToast("已生成 \(captured.count) 步智能特写胶片！")
            if aiPolishConfig.enabled {
                Task { await runAIPolish() }
            }
        }
        onOpenWorkbench?()
    }

    public func loadDemoSample() {
        onHideHUD?()
        captureCoordinator.loadDemoSample()
        documentTitle = "CloudSail Studio 工作流发布指南"
        selectedStepID = captureCoordinator.steps.first?.stepId
        rerenderAll()
        showToast("已载入 4 步高保真示例胶片（含智能构图、小地图与脱敏遮罩）")
    }

    // MARK: - Step Editing

    public func updateTitle(for stepID: UUID, title: String) {
        guard let idx = captureCoordinator.steps.firstIndex(where: { $0.stepId == stepID }) else { return }
        captureCoordinator.steps[idx].customTitle = title
        rerenderStep(at: idx)
    }

    public func toggleSensitiveRegion(stepID: UUID, regionID: UUID) {
        guard let sIdx = captureCoordinator.steps.firstIndex(where: { $0.stepId == stepID }),
              let rIdx = captureCoordinator.steps[sIdx].sensitiveRectsNorm.firstIndex(where: { $0.id == regionID })
        else { return }
        captureCoordinator.steps[sIdx].sensitiveRectsNorm[rIdx].enabled.toggle()
        rerenderStep(at: sIdx)
    }

    public func deleteStep(_ stepID: UUID) {
        var list = captureCoordinator.steps
        guard let idx = list.firstIndex(where: { $0.stepId == stepID }) else { return }
        list.remove(at: idx)
        let reindexed = GestureConsolidator.reindex(list)
        captureCoordinator.steps = reindexed
        renderedCardCache.removeValue(forKey: stepID)
        if selectedStepID == stepID {
            selectedStepID = reindexed.indices.contains(idx) ? reindexed[idx].stepId : reindexed.last?.stepId
        }
        rerenderAll()
        showToast("已删除该帧并重新编号")
    }

    /// Adjusts the manual crop focus point in `[0, 1]` `framePre` coordinates when user drags on the preview.
    public func nudgeFocus(for stepID: UUID, deltaViewportNorm: CGSize) {
        guard let idx = captureCoordinator.steps.firstIndex(where: { $0.stepId == stepID }) else { return }
        let step = captureCoordinator.steps[idx]
        let framing = FramingEngine.computeFraming(for: step, aspectRatio: selectedAspectRatio)

        let baseFocus: CGPoint
        if let existing = step.customFocusNorm {
            baseFocus = existing
        } else {
            let cropCenterNorm = CGPoint(x: framing.cropRectNorm.midX, y: framing.cropRectNorm.midY)
            baseFocus = cropCenterNorm
        }

        // Dragging content right means shifting focus window left (natural pan feel).
        let newX = min(max(baseFocus.x - deltaViewportNorm.width * framing.cropRectNorm.width, 0.0), 1.0)
        let newY = min(max(baseFocus.y - deltaViewportNorm.height * framing.cropRectNorm.height, 0.0), 1.0)
        captureCoordinator.steps[idx].customFocusNorm = CGPoint(x: newX, y: newY)
        rerenderStep(at: idx)
    }

    public func resetFocus(for stepID: UUID) {
        guard let idx = captureCoordinator.steps.firstIndex(where: { $0.stepId == stepID }) else { return }
        captureCoordinator.steps[idx].customFocusNorm = nil
        rerenderStep(at: idx)
        showToast("已恢复智能自动构图焦点")
    }

    // MARK: - AI Polish (Optional Async)

    public func saveAIPolishConfig(_ config: AIPolishConfig) {
        aiPolishConfig = config
        config.save()
    }

    public func runAIPolish() async {
        guard !steps.isEmpty, !isPolishingCopy else { return }
        isPolishingCopy = true
        let snapshot = steps
        let config = aiPolishConfig

        let polishedMap = await AIPolishService.polishSteps(snapshot, config: config)
        for idx in captureCoordinator.steps.indices {
            let id = captureCoordinator.steps[idx].stepId
            if let title = polishedMap[id] {
                captureCoordinator.steps[idx].customTitle = title
            }
        }
        isPolishingCopy = false
        rerenderAll()
        showToast("已完成 \(polishedMap.count) 条步骤图标文案润色")
    }

    // MARK: - Exporting & Clipboard

    public func copyLongStripToClipboard() {
        guard !steps.isEmpty else {
            showToast("请先录制或载入示例胶片")
            return
        }
        guard let pngData = stripExporter.exportLongStripPNGData(
            steps: steps,
            documentTitle: documentTitle,
            options: renderOptions
        ) else {
            showToast("生成长图失败")
            return
        }
        if FilmLongStripExporter.copyPNGToPasteboard(pngData) {
            showToast("已复制 @2x 高清长图到剪贴板，直接 ⌘V 粘贴到飞书 / Notion / 微信！")
        } else {
            showToast("写入剪贴板失败")
        }
    }

    public func exportLongStripPNG() {
        guard !steps.isEmpty else {
            showToast("请先录制或载入示例胶片")
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(sanitizedFileBaseName()).png"
        panel.title = "导出 SOP 胶片高清长图 (@2x PNG)"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let pngData = stripExporter.exportLongStripPNGData(
            steps: steps,
            documentTitle: documentTitle,
            options: renderOptions
        ) else {
            showToast("导出 PNG 失败")
            return
        }
        do {
            try pngData.write(to: url, options: .atomic)
            showToast("已导出高清长图：\(url.lastPathComponent)")
        } catch {
            showToast("保存失败：\(error.localizedDescription)")
        }
    }

    public func exportInteractiveHTML() {
        guard !steps.isEmpty else {
            showToast("请先录制或载入示例胶片")
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = "\(sanitizedFileBaseName()).html"
        panel.title = "导出单文件自包含交互式 HTML 胶片"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        let html = htmlExporter.exportHTML(
            steps: steps,
            documentTitle: documentTitle,
            options: renderOptions
        )
        do {
            try Data(html.utf8).write(to: url, options: .atomic)
            showToast("已导出单文件交互胶片：\(url.lastPathComponent)")
        } catch {
            showToast("保存失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Rendering Cache

    public func rerenderAll() {
        let currentSteps = steps
        let opts = renderOptions
        let total = currentSteps.count

        var cache: [UUID: CGImage] = [:]
        for (idx, raw) in currentSteps.enumerated() {
            var s = raw
            s.index = idx + 1
            if let img = frameRenderer.renderFrameCard(step: s, totalSteps: total, options: opts) {
                cache[s.stepId] = img
            }
        }
        renderedCardCache = cache
        renderedLongStrip = currentSteps.isEmpty
            ? nil
            : stripExporter.renderLongStrip(steps: currentSteps, documentTitle: documentTitle, options: opts)
    }

    private func rerenderStep(at index: Int) {
        guard steps.indices.contains(index) else { return }
        var step = steps[index]
        step.index = index + 1
        let opts = renderOptions
        if let img = frameRenderer.renderFrameCard(step: step, totalSteps: steps.count, options: opts) {
            renderedCardCache[step.stepId] = img
        }
        renderedLongStrip = stripExporter.renderLongStrip(
            steps: steps,
            documentTitle: documentTitle,
            options: opts
        )
    }

    private func sanitizedFileBaseName() -> String {
        let base = documentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = base.isEmpty ? "SopFilm-Guide" : base.replacingOccurrences(of: "/", with: "-")
        return cleaned
    }

    public func showToast(_ message: String) {
        statusToast = message
        toastClearTask?.cancel()
        toastClearTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled {
                self.statusToast = nil
            }
        }
    }
}

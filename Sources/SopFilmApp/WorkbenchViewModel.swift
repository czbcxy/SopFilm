import AppKit
import CaptureEngine
import Combine
import CoreGraphics
import FilmRenderer
import Foundation
import FramingCore
import UniformTypeIdentifiers

public enum PreviewMode: String, CaseIterable, Identifiable {
    case longStrip = "长图总览"
    case singleFrame = "单步精修"

    public var id: String { rawValue }
}

public enum WorkbenchShellStyle: String, CaseIterable, Identifiable {
    case linear = "Linear 极简暗黑"
    case scifi = "航天控制台"

    public var id: String { rawValue }
}

/// Central view model driving both the Recording HUD and the 5-Second Film Workbench.
/// All heavy CoreGraphics frame & long-strip rendering runs off the main thread with cancellation
/// and debouncing so title typing and focus dragging stay completely smooth.
@MainActor
public final class WorkbenchViewModel: ObservableObject {

    @Published public var selectedTheme: FilmThemeID = .darkroomSilver {
        didSet { rerenderAll() }
    }
    @Published public var selectedAspectRatio: FilmAspectRatio = .ratio16x10 {
        didSet { rerenderAll() }
    }
    @Published public var selectedViewMode: StepViewMode = .closeup
    @Published public var showCursor: Bool = true
    @Published public var showWindowChrome: Bool = true {
        didSet { rerenderAll() }
    }
    @Published public var shellStyle: WorkbenchShellStyle = .linear
    @Published public var previewMode: PreviewMode = .longStrip
    @Published public var documentTitle: String = ""
    @Published public var selectedStepID: UUID?
    @Published public var permissionStatus: PermissionStatus = PermissionsManager.currentStatus()
    @Published public var statusToast: String?
    @Published public var isPolishingCopy: Bool = false
    @Published public var showAIPolishSheet: Bool = false
    @Published public var aiPolishConfig: AIPolishConfig = AIPolishConfig.load()
    @Published public private(set) var isRecording: Bool = false
    @Published public private(set) var isDemoSession: Bool = false

    @Published public private(set) var renderedCardCache: [UUID: CGImage] = [:]
    @Published public private(set) var renderedLongStrip: CGImage?

    public let captureCoordinator: CaptureSessionCoordinator
    private let frameRenderer = FilmFrameRenderer()
    private lazy var stripExporter = FilmLongStripExporter(frameRenderer: frameRenderer)
    private lazy var htmlExporter = InteractiveHTMLExporter(frameRenderer: frameRenderer)

    private var cancellables: Set<AnyCancellable> = []
    private var toastClearTask: Task<Void, Never>?

    /// Background rendering task handles for cancellation & debouncing.
    private var renderAllTask: Task<Void, Never>?
    private var longStripRenderTask: Task<Void, Never>?
    private var stepRenderTasks: [UUID: Task<Void, Never>] = [:]

    /// Callbacks wired by AppDelegate to show/hide the HUD and show/hide the Workbench window.
    public var onShowHUD: (() -> Void)?
    public var onHideHUD: (() -> Void)?
    public var onOpenWorkbench: (() -> Void)?
    public var onHideWorkbench: (() -> Void)?

    private let startRecordingAction: (@MainActor () async -> Bool)?

    public init(
        captureCoordinator: CaptureSessionCoordinator = CaptureSessionCoordinator(),
        startRecordingAction: (@MainActor () async -> Bool)? = nil
    ) {
        self.captureCoordinator = captureCoordinator
        self.startRecordingAction = startRecordingAction
        self.isRecording = captureCoordinator.isRecording

        captureCoordinator.$isRecording
            .receive(on: RunLoop.main)
            .sink { [weak self] recording in
                self?.isRecording = recording
            }
            .store(in: &cancellables)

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
                // Avoid heavy long-strip stitching while actively recording; render once recording stops.
                if !self.captureCoordinator.isRecording {
                    self.rerenderAll()
                }
            }
            .store(in: &cancellables)
    }

    public var steps: [SOPStepEvent] {
        captureCoordinator.steps
    }

    public var renderOptions: FilmRenderOptions {
        FilmRenderOptions(
            theme: selectedTheme,
            aspectRatio: selectedAspectRatio,
            viewMode: selectedViewMode,
            showCursor: showCursor,
            showWindowChrome: showWindowChrome,
            scale: 2.0
        )
    }

    public var selectedStep: SOPStepEvent? {
        guard let id = selectedStepID else { return steps.first }
        return steps.first(where: { $0.stepId == id }) ?? steps.first
    }

    public var selectedFraming: FramingResult? {
        guard let step = selectedStep else { return nil }
        let mode = effectiveViewMode(for: step)
        return FramingEngine.computeFraming(for: step, aspectRatio: selectedAspectRatio, viewMode: mode)
    }

    public func effectiveViewMode(for step: SOPStepEvent) -> StepViewMode {
        step.viewModeOverride ?? selectedViewMode
    }

    public func effectiveShowCursor(for step: SOPStepEvent) -> Bool {
        step.showCursorOverride ?? showCursor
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
        let started: Bool
        if let startRecordingAction {
            started = await startRecordingAction()
        } else {
            started = await captureCoordinator.startRecording()
        }
        if started {
            isDemoSession = false
            documentTitle = ""
            onHideWorkbench?()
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
        onHideHUD?()
        Task { @MainActor [weak self] in
            await self?.completeStopRecordingAndOpenWorkbench()
        }
    }

    /// Async entry point for stopping recording and restoring the Workbench (used for deterministic testing).
    public func stopRecordingAndOpenWorkbenchAsync() async {
        onHideHUD?()
        await completeStopRecordingAndOpenWorkbench()
    }

    private func completeStopRecordingAndOpenWorkbench() async {
        let captured = await captureCoordinator.stopRecording()
        if captured.isEmpty {
            showToast("未捕获到操作步骤，已打开工作台（可点击「载入示例胶片」体验）")
        } else {
            isDemoSession = false
            selectedStepID = captured.first?.stepId
            previewMode = .longStrip
            rerenderAll()
            showToast("已生成 \(captured.count) 步智能特写胶片！")
        }
        onOpenWorkbench?()
        if !captured.isEmpty && aiPolishConfig.enabled {
            await runAIPolish()
        }
    }

    public func loadDemoSample() {
        onHideHUD?()
        captureCoordinator.loadDemoSample()
        isDemoSession = true
        documentTitle = "CloudSail Studio 工作流发布指南"
        selectedStepID = captureCoordinator.steps.first?.stepId
        previewMode = .longStrip
        rerenderAll()
        showToast("已载入 4 步高保真示例胶片（含智能构图、小地图与脱敏遮罩）")
    }

    /// Selects a specific step card from the left rail and enters single-frame editing mode.
    public func selectStepForEditing(_ stepID: UUID) {
        selectedStepID = stepID
        previewMode = .singleFrame
    }

    // MARK: - Step Editing

    public func updateTitle(for stepID: UUID, title: String) {
        guard let idx = captureCoordinator.steps.firstIndex(where: { $0.stepId == stepID }) else { return }
        captureCoordinator.steps[idx].customTitle = title
        rerenderStepAsync(at: idx, longStripDebounceMs: 180)
    }

    public func scheduleDocumentTitleRerender() {
        scheduleLongStripRender(debounceMs: 180)
    }

    public func toggleSensitiveRegion(stepID: UUID, regionID: UUID) {
        guard let sIdx = captureCoordinator.steps.firstIndex(where: { $0.stepId == stepID }),
              let rIdx = captureCoordinator.steps[sIdx].sensitiveRectsNorm.firstIndex(where: { $0.id == regionID })
        else { return }
        captureCoordinator.steps[sIdx].sensitiveRectsNorm[rIdx].enabled.toggle()
        rerenderStepAsync(at: sIdx, longStripDebounceMs: 120)
    }

    public func deleteStep(_ stepID: UUID) {
        var list = captureCoordinator.steps
        guard let idx = list.firstIndex(where: { $0.stepId == stepID }) else { return }
        list.remove(at: idx)
        let reindexed = GestureConsolidator.reindex(list)
        captureCoordinator.steps = reindexed
        renderedCardCache.removeValue(forKey: stepID)
        stepRenderTasks[stepID]?.cancel()
        stepRenderTasks.removeValue(forKey: stepID)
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
        let newFocus = FramingEngine.nudgedFocusNorm(
            for: step,
            aspectRatio: selectedAspectRatio,
            deltaViewportNorm: deltaViewportNorm
        )
        captureCoordinator.steps[idx].customFocusNorm = newFocus
        rerenderStepAsync(at: idx, longStripDebounceMs: 200)
    }

    public func resetFocus(for stepID: UUID) {
        guard let idx = captureCoordinator.steps.firstIndex(where: { $0.stepId == stepID }) else { return }
        captureCoordinator.steps[idx].customFocusNorm = nil
        rerenderStepAsync(at: idx, longStripDebounceMs: 120)
        showToast("已恢复智能自动构图焦点")
    }

    public func setGlobalViewMode(_ mode: StepViewMode) {
        selectedViewMode = mode
        for idx in captureCoordinator.steps.indices {
            captureCoordinator.steps[idx].viewModeOverride = nil
        }
        rerenderAll()
        showToast(mode == .full ? "已切换为全部仅显示大屏" : "已切换为全部智能特写")
    }

    public func toggleGlobalShowCursor() {
        showCursor.toggle()
        for idx in captureCoordinator.steps.indices {
            captureCoordinator.steps[idx].showCursorOverride = nil
        }
        rerenderAll()
        showToast(showCursor ? "已恢复显示全部鼠标指针" : "已隐藏全部鼠标指针与波纹")
    }

    public func setStepViewMode(for stepID: UUID, mode: StepViewMode) {
        guard let idx = captureCoordinator.steps.firstIndex(where: { $0.stepId == stepID }) else { return }
        captureCoordinator.steps[idx].viewModeOverride = mode
        rerenderStepAsync(at: idx, longStripDebounceMs: 120)
        let stepNum = captureCoordinator.steps[idx].index
        showToast(mode == .full ? "第 \(stepNum) 帧已切换为完整大屏" : "第 \(stepNum) 帧已切回智能特写")
    }

    public func setStepShowCursor(for stepID: UUID, show: Bool) {
        guard let idx = captureCoordinator.steps.firstIndex(where: { $0.stepId == stepID }) else { return }
        captureCoordinator.steps[idx].showCursorOverride = show
        rerenderStepAsync(at: idx, longStripDebounceMs: 120)
        let stepNum = captureCoordinator.steps[idx].index
        showToast(show ? "第 \(stepNum) 帧已显示鼠标" : "第 \(stepNum) 帧已去掉鼠标")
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
        let snapshotSteps = steps
        let title = documentTitle
        let opts = renderOptions
        let exporter = stripExporter

        Task { @MainActor [weak self] in
            let pngData = await Task.detached(priority: .userInitiated) {
                exporter.exportLongStripPNGData(steps: snapshotSteps, documentTitle: title, options: opts)
            }.value

            guard let self else { return }
            guard let pngData else {
                self.showToast("生成长图失败")
                return
            }
            if FilmLongStripExporter.copyPNGToPasteboard(pngData) {
                self.showToast("已复制 @2x 高清长图到剪贴板，直接 ⌘V 粘贴到飞书 / Notion / 微信！")
            } else {
                self.showToast("写入剪贴板失败")
            }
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
        let snapshotSteps = steps
        let title = documentTitle
        let opts = renderOptions
        let exporter = stripExporter

        Task { @MainActor [weak self] in
            let pngData = await Task.detached(priority: .userInitiated) {
                exporter.exportLongStripPNGData(steps: snapshotSteps, documentTitle: title, options: opts)
            }.value
            guard let self else { return }
            guard let pngData else {
                self.showToast("导出 PNG 失败")
                return
            }
            do {
                try pngData.write(to: url, options: .atomic)
                self.showToast("已导出高清长图：\(url.lastPathComponent)")
            } catch {
                self.showToast("保存失败：\(error.localizedDescription)")
            }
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
        let snapshotSteps = steps
        let title = documentTitle
        let opts = renderOptions
        let exporter = htmlExporter

        Task { @MainActor [weak self] in
            let html = await Task.detached(priority: .userInitiated) {
                exporter.exportHTML(steps: snapshotSteps, documentTitle: title, options: opts)
            }.value
            guard let self else { return }
            do {
                try Data(html.utf8).write(to: url, options: .atomic)
                self.showToast("已导出单文件交互胶片：\(url.lastPathComponent)")
            } catch {
                self.showToast("保存失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - Asynchronous Background Rendering Cache

    public func rerenderAll() {
        renderAllTask?.cancel()
        longStripRenderTask?.cancel()
        for task in stepRenderTasks.values {
            task.cancel()
        }
        stepRenderTasks.removeAll()

        let currentSteps = steps
        guard !currentSteps.isEmpty else {
            renderedCardCache = [:]
            renderedLongStrip = nil
            return
        }

        let opts = renderOptions
        let title = documentTitle
        let renderer = frameRenderer
        let exporter = stripExporter

        renderAllTask = Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> ([UUID: CGImage], CGImage?) in
                var cache: [UUID: CGImage] = [:]
                let total = currentSteps.count
                for (idx, raw) in currentSteps.enumerated() {
                    if Task.isCancelled { return ([:], nil) }
                    var s = raw
                    s.index = idx + 1
                    if let img = renderer.renderFrameCard(step: s, totalSteps: total, options: opts) {
                        cache[s.stepId] = img
                    }
                }
                if Task.isCancelled { return ([:], nil) }
                let strip = exporter.renderLongStrip(steps: currentSteps, documentTitle: title, options: opts)
                return (cache, strip)
            }.value

            guard let self, !Task.isCancelled else { return }
            self.renderedCardCache = result.0
            self.renderedLongStrip = result.1
        }
    }

    private func rerenderStepAsync(at index: Int, longStripDebounceMs: UInt64) {
        guard steps.indices.contains(index) else { return }
        var mutableStep = steps[index]
        mutableStep.index = index + 1
        let stepSnapshot = mutableStep
        let stepID = stepSnapshot.stepId
        let total = steps.count
        let opts = renderOptions
        let renderer = frameRenderer

        stepRenderTasks[stepID]?.cancel()
        stepRenderTasks[stepID] = Task { @MainActor [weak self] in
            let cardImg = await Task.detached(priority: .userInitiated) {
                renderer.renderFrameCard(step: stepSnapshot, totalSteps: total, options: opts)
            }.value
            guard let self, !Task.isCancelled else { return }
            if let cardImg {
                self.renderedCardCache[stepID] = cardImg
            }
            self.stepRenderTasks.removeValue(forKey: stepID)
        }

        scheduleLongStripRender(debounceMs: longStripDebounceMs)
    }

    private func scheduleLongStripRender(debounceMs: UInt64) {
        longStripRenderTask?.cancel()
        let currentSteps = steps
        guard !currentSteps.isEmpty else {
            renderedLongStrip = nil
            return
        }

        let title = documentTitle
        let opts = renderOptions
        let exporter = stripExporter

        longStripRenderTask = Task { @MainActor [weak self] in
            if debounceMs > 0 {
                try? await Task.sleep(nanoseconds: debounceMs * 1_000_000)
            }
            guard let self, !Task.isCancelled else { return }

            let strip = await Task.detached(priority: .utility) {
                exporter.renderLongStrip(steps: currentSteps, documentTitle: title, options: opts)
            }.value
            guard !Task.isCancelled else { return }
            self.renderedLongStrip = strip
        }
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

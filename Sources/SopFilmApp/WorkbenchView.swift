import CaptureEngine
import FilmRenderer
import FramingCore
import SwiftUI

/// The 5-Second Film Workbench: tweak theme, aspect ratio, step copy, focus pan,
/// privacy glass blocks, delete frames, copy long strip, and export PNG / interactive HTML.
public struct WorkbenchView: View {
    @ObservedObject var viewModel: WorkbenchViewModel

    @State private var lastDragTranslation: CGSize = .zero
    @State private var showReplaceWithDemoConfirm: Bool = false
    @State private var isHoveringMinimapHotspot: Bool = false
    @State private var pulseReadyDot: Bool = false

    private var isSciFiShell: Bool {
        viewModel.shellStyle == .scifi
    }

    // Demo-matched Studio Dark Palette
    private let studioBg = Color(red: 0.043, green: 0.051, blue: 0.067)      // #0B0D11
    private let studioPanel = Color(red: 0.067, green: 0.078, blue: 0.106)   // #11141B
    private let studioPanel2 = Color(red: 0.090, green: 0.106, blue: 0.141)  // #171B24
    private let studioTopbar = Color(red: 0.051, green: 0.063, blue: 0.090)  // #0D1017
    private let studioAccent = Color(red: 0.961, green: 0.620, blue: 0.043)  // #F59E0B
    private let studioCyan = Color(red: 0.133, green: 0.827, blue: 0.933)    // #22D3EE
    private let studioBorder = Color.white.opacity(0.08)
    private let studioBorderStrong = Color.white.opacity(0.16)

    public init(viewModel: WorkbenchViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            topActionBar
            Divider()

            if !viewModel.permissionStatus.isFullyAuthorized {
                permissionBanner
                Divider()
            }

            if viewModel.steps.isEmpty {
                emptyStateView
            } else {
                mainWorkbenchSplit
            }
        }
        .frame(minWidth: 720, minHeight: 580)
        .preferredColorScheme(.dark)
        .background(
            ZStack {
                studioBg
                GridBackdropView()
            }
        )
        .overlay(alignment: .bottom) {
            if let toast = viewModel.statusToast {
                toastPill(toast)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.statusToast)
        .sheet(isPresented: $viewModel.showAIPolishSheet) {
            AIPolishSettingsSheet(
                config: viewModel.aiPolishConfig,
                onSave: { newConfig in
                    viewModel.saveAIPolishConfig(newConfig)
                    viewModel.showAIPolishSheet = false
                },
                onCancel: {
                    viewModel.showAIPolishSheet = false
                }
            )
        }
        .confirmationDialog(
            "载入示例胶片将替换当前已录制的 \(viewModel.steps.count) 步内容，确定继续？",
            isPresented: $showReplaceWithDemoConfirm,
            titleVisibility: .visible
        ) {
            Button("替换并载入示例", role: .destructive) {
                viewModel.loadDemoSample()
            }
            Button("取消", role: .cancel) {}
        }
        .onAppear {
            viewModel.refreshPermissions()
        }
    }

    // MARK: - Top Minimalist Single-Row Action Bar (Demo-Matched)

    private var topActionBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Text("SF")
                        .font(.system(size: 11.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(studioBg)
                        .frame(width: 24, height: 24)
                        .background(studioAccent, in: RoundedRectangle(cornerRadius: isSciFiShell ? 0 : 6, style: .continuous))

                    readyStatusPill

                    Button(action: { viewModel.toggleRecording() }) {
                        HStack(spacing: 5) {
                            Image(systemName: viewModel.isRecording ? "stop.circle.fill" : "record.circle")
                                .foregroundStyle(viewModel.isRecording ? .white : .red)
                            Text(viewModel.isRecording ? "停止 (⌥⇧R)" : "录制 (⌥⇧R)")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            viewModel.isRecording ? Color.red : studioPanel2,
                            in: studioControlShape(radius: 7)
                        )
                        .overlay(studioControlShape(radius: 7).stroke(viewModel.isRecording ? Color.red : studioBorderStrong, lineWidth: 1))
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    Button(action: {
                        if !viewModel.steps.isEmpty && !viewModel.isDemoSession {
                            showReplaceWithDemoConfirm = true
                        } else {
                            viewModel.loadDemoSample()
                        }
                    }) {
                        Text("示例预览")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(studioPanel2, in: studioControlShape(radius: 7))
                            .overlay(studioControlShape(radius: 7).stroke(studioBorderStrong, lineWidth: 1))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .buttonStyle(.plain)
                }

                Divider().frame(height: 18).overlay(studioBorder)

                HStack(spacing: 6) {
                    studioSegmented(
                        items: [(WorkbenchShellStyle.linear, "Linear 极简"), (WorkbenchShellStyle.scifi, "航天控制台")],
                        selection: viewModel.shellStyle,
                        onSelect: { viewModel.shellStyle = $0 }
                    )

                    studioSegmented(
                        items: [(StepViewMode.closeup, "智能特写"), (StepViewMode.full, "仅显示大屏")],
                        selection: viewModel.selectedViewMode,
                        onSelect: { viewModel.setGlobalViewMode($0) }
                    )

                    Button(action: { viewModel.toggleGlobalShowCursor() }) {
                        Text(viewModel.showCursor ? "显示鼠标" : "已隐藏鼠标")
                            .font(.system(size: 11.5, weight: .medium))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                viewModel.showCursor ? Color.white.opacity(0.10) : studioPanel2,
                                in: studioControlShape(radius: 7)
                            )
                            .overlay(studioControlShape(radius: 7).stroke(studioBorder, lineWidth: 1))
                            .foregroundStyle(viewModel.showCursor ? .white : .secondary)
                    }
                    .buttonStyle(.plain)

                    studioSegmented(
                        items: [(FilmAspectRatio.ratio16x10, "16:10"), (FilmAspectRatio.ratio4x3, "4:3")],
                        selection: viewModel.selectedAspectRatio,
                        onSelect: { viewModel.selectedAspectRatio = $0 }
                    )
                }

                Divider().frame(height: 18).overlay(studioBorder)

                HStack(spacing: 6) {
                    Button(action: { viewModel.exportLongStripPNG() }) {
                        Text("PNG")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(studioPanel2, in: studioControlShape(radius: 7))
                            .overlay(studioControlShape(radius: 7).stroke(studioBorderStrong, lineWidth: 1))
                            .foregroundStyle(viewModel.steps.isEmpty ? Color.secondary : Color.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.steps.isEmpty)

                    Button(action: { viewModel.exportInteractiveHTML() }) {
                        Text("导出 HTML")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(studioPanel2, in: studioControlShape(radius: 7))
                            .overlay(studioControlShape(radius: 7).stroke(studioBorderStrong, lineWidth: 1))
                            .foregroundStyle(viewModel.steps.isEmpty ? Color.secondary : Color.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.steps.isEmpty)

                    Button(action: { viewModel.copyLongStripToClipboard() }) {
                        Text("复制 @2x 长图")
                            .font(.system(size: 12, weight: .bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(
                                viewModel.steps.isEmpty ? studioAccent.opacity(0.45) : studioAccent,
                                in: studioControlShape(radius: 7)
                            )
                            .foregroundStyle(studioBg)
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.steps.isEmpty)

                    Menu {
                        Button {
                            Task { await viewModel.runAIPolish() }
                        } label: {
                            Label("立即润色步骤文案", systemImage: "wand.and.stars")
                        }
                        .disabled(viewModel.steps.isEmpty || viewModel.isPolishingCopy)
                        Divider()
                        Button {
                            viewModel.showAIPolishSheet = true
                        } label: {
                            Label("AI 润色与接口设置…", systemImage: "slider.horizontal.3")
                        }
                    } label: {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 12))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(studioPanel2, in: studioControlShape(radius: 7))
                            .overlay(studioControlShape(radius: 7).stroke(studioBorderStrong, lineWidth: 1))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
        .background(studioTopbar.opacity(0.96))
    }

    private func studioControlShape(radius: CGFloat) -> AnyShape {
        if isSciFiShell {
            return AnyShape(ChamferedShape(cut: 7))
        }
        return AnyShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private func studioSegmented<T: Hashable>(
        items: [(T, String)],
        selection: T,
        onSelect: @escaping (T) -> Void
    ) -> some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.0) { value, label in
                let isSelected = selection == value
                Button(action: { onSelect(value) }) {
                    Text(label)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            isSelected ? Color.white.opacity(0.11) : Color.clear,
                            in: studioControlShape(radius: 5)
                        )
                        .foregroundStyle(isSelected ? .white : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(studioPanel2, in: studioControlShape(radius: 7))
        .overlay(studioControlShape(radius: 7).stroke(studioBorder, lineWidth: 1))
    }

    /// Row 1: Primary workflow controls (Record / Demo on left; Copy / Export / AI Polish on right).
    private var primaryWorkflowBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                primaryWorkflowLeftControls
                Spacer(minLength: 10)
                primaryWorkflowRightControls
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    primaryWorkflowLeftControls
                    Divider().frame(height: 20)
                    primaryWorkflowRightControls
                }
            }
        }
    }

    private var primaryWorkflowLeftControls: some View {
        HStack(spacing: 8) {
            // Record / Stop primary button
            Button(action: { viewModel.toggleRecording() }) {
                HStack(spacing: 6) {
                    Image(systemName: viewModel.isRecording ? "stop.circle.fill" : "record.circle")
                        .foregroundStyle(viewModel.isRecording ? .white : .red)
                    Text(viewModel.isRecording ? "停止录制 (⌥⇧R)" : "开始录制 (⌥⇧R)")
                        .fontWeight(.semibold)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    viewModel.isRecording ? Color.red : Color.primary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .foregroundStyle(viewModel.isRecording ? .white : .primary)
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)

            // Instant Demo Sample loader (prompts before replacing unsaved recorded steps)
            Button(action: {
                if !viewModel.steps.isEmpty && !viewModel.isDemoSession {
                    showReplaceWithDemoConfirm = true
                } else {
                    viewModel.loadDemoSample()
                }
            }) {
                Label("载入示例胶片", systemImage: "sparkles.rectangle.stack")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .fixedSize(horizontal: true, vertical: false)

            readyStatusPill
        }
    }

    private var readyStatusPill: some View {
        let accentColor: Color = isSciFiShell ? Color(red: 0.133, green: 0.827, blue: 0.933) : Color.green
        return HStack(spacing: 6) {
            Circle()
                .fill(accentColor)
                .frame(width: 6, height: 6)
                .opacity(pulseReadyDot ? 0.45 : 1.0)
                .scaleEffect(pulseReadyDot ? 0.82 : 1.0)
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                        pulseReadyDot = true
                    }
                }
            Text(String(format: "READY · %02d FRAMES", viewModel.steps.count))
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(accentColor)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: isSciFiShell ? 0 : 999))
        .overlay(
            RoundedRectangle(cornerRadius: isSciFiShell ? 0 : 999)
                .stroke(accentColor.opacity(0.35), lineWidth: 1)
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    private var primaryWorkflowRightControls: some View {
        HStack(spacing: 8) {
            // One-click Copy Long Strip + Export PNG + Export HTML
            Button(action: { viewModel.copyLongStripToClipboard() }) {
                Label("复制长图", systemImage: "doc.on.clipboard")
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.steps.isEmpty)
            .fixedSize(horizontal: true, vertical: false)

            Button(action: { viewModel.exportLongStripPNG() }) {
                Label("PNG", systemImage: "photo")
                    .font(.system(size: 12.5))
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.steps.isEmpty)
            .fixedSize(horizontal: true, vertical: false)

            Button(action: { viewModel.exportInteractiveHTML() }) {
                Label("交互 HTML", systemImage: "globe")
                    .font(.system(size: 12.5))
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.steps.isEmpty)
            .fixedSize(horizontal: true, vertical: false)

            // Split Menu: primary click runs AI polish (or opens settings when empty); dropdown offers polish & settings.
            Menu {
                Button {
                    Task { await viewModel.runAIPolish() }
                } label: {
                    Label("立即润色步骤文案", systemImage: "wand.and.stars")
                }
                .disabled(viewModel.steps.isEmpty || viewModel.isPolishingCopy)

                Divider()

                Button {
                    viewModel.showAIPolishSheet = true
                } label: {
                    Label("AI 润色与接口设置…", systemImage: "slider.horizontal.3")
                }
            } label: {
                if viewModel.isPolishingCopy {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.small)
                        Text("润色中")
                            .font(.system(size: 12.5))
                    }
                } else {
                    Label("AI 润色", systemImage: "wand.and.stars")
                        .font(.system(size: 12.5))
                }
            } primaryAction: {
                if !viewModel.steps.isEmpty && !viewModel.isPolishingCopy {
                    Task { await viewModel.runAIPolish() }
                } else {
                    viewModel.showAIPolishSheet = true
                }
            }
            .menuStyle(.borderedButton)
            .fixedSize(horizontal: true, vertical: false)
            .help("点击直接异步润色步骤文案，展开菜单可配置 AI 接口")
        }
    }

    /// Row 2: Film theme pills, aspect ratio (16:10 / 4:3), and preview mode (长图总览 / 单步精修).
    private var filmStyleAndPreviewBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                themePillsBar
                Divider().frame(height: 18)
                shellStylePicker
                aspectRatioPicker
                globalViewModePicker
                globalCursorToggleButton
                Spacer(minLength: 8)
                previewModePicker
            }

            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    themePillsBar
                }
                HStack(spacing: 8) {
                    shellStylePicker
                    aspectRatioPicker
                    globalViewModePicker
                    globalCursorToggleButton
                    Spacer(minLength: 8)
                    previewModePicker
                }
            }
        }
    }

    private var shellStylePicker: some View {
        Picker("", selection: $viewModel.shellStyle) {
            Text("Linear 极简").tag(WorkbenchShellStyle.linear)
            Text("航天控制台").tag(WorkbenchShellStyle.scifi)
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(width: 158)
        .fixedSize(horizontal: true, vertical: false)
        .help("切换工作台外壳风格：Linear 极简暗黑 / 航天控制台")
    }

    private var themePillsBar: some View {
        HStack(spacing: 4) {
            ForEach(FilmThemeID.allCases) { theme in
                let isSelected = viewModel.selectedTheme == theme
                Button(action: { viewModel.selectedTheme = theme }) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(themeSwatchColor(theme))
                            .frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 0.7))
                        Text(theme.displayName)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        isSelected ? Color.accentColor.opacity(0.16) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .help(theme.subtitle)
            }
        }
    }

    private var aspectRatioPicker: some View {
        Picker("", selection: $viewModel.selectedAspectRatio) {
            ForEach(FilmAspectRatio.allCases) { ratio in
                Text(ratio.rawValue).tag(ratio)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(width: 108)
        .fixedSize(horizontal: true, vertical: false)
        .help("切换胶片单帧画幅比例")
    }

    private var globalViewModePicker: some View {
        Picker(
            "",
            selection: Binding(
                get: { viewModel.selectedViewMode },
                set: { viewModel.setGlobalViewMode($0) }
            )
        ) {
            Text("智能特写").tag(StepViewMode.closeup)
            Text("仅显示大屏").tag(StepViewMode.full)
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(width: 156)
        .fixedSize(horizontal: true, vertical: false)
        .help("全局切换「智能特写」或「仅显示完整大屏」")
    }

    private var globalCursorToggleButton: some View {
        Button(action: { viewModel.toggleGlobalShowCursor() }) {
            Label(
                viewModel.showCursor ? "显示鼠标" : "已隐藏鼠标",
                systemImage: viewModel.showCursor ? "cursorarrow" : "cursorarrow.slash"
            )
            .font(.system(size: 11.5, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                viewModel.showCursor ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.12),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(viewModel.showCursor ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .help("一键切换所有帧是否显示鼠标指针与点击波纹")
    }

    private var previewModePicker: some View {
        Picker("", selection: $viewModel.previewMode) {
            ForEach(PreviewMode.allCases) { mode in
                Text(mode.rawValue).tag(mode)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(width: 148)
        .fixedSize(horizontal: true, vertical: false)
        .help("切换完整长图总览与单步特写精修")
    }

    // MARK: - Compact Permission Status Strip (De-noised)

    private var permissionBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield")
                .font(.system(size: 12.5))
                .foregroundStyle(.orange)

            Text("需要屏幕录制与辅助功能权限以实时录屏（未授权也可点「载入示例胶片」预览）")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if !viewModel.permissionStatus.screenRecordingGranted {
                    Button("开启录屏") {
                        viewModel.requestScreenRecording()
                    }
                    .controlSize(.mini)
                }
                if !viewModel.permissionStatus.accessibilityGranted {
                    Button("开启辅助功能") {
                        viewModel.requestAccessibility()
                    }
                    .controlSize(.mini)
                }
                Button("刷新") {
                    viewModel.refreshPermissions()
                }
                .controlSize(.mini)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.06))
    }

    // MARK: - Empty Welcome State

    private var emptyStateView: some View {
        VStack(spacing: 18) {
            Spacer()
            VStack(spacing: 16) {
                Image(systemName: "film.stack")
                    .font(.system(size: 44))
                    .foregroundStyle(isSciFiShell ? studioCyan : studioAccent)

                Text("点哪生哪 · SOP 胶片")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)

                Text("按 ⌥⇧R 一键开始录制：每点击一次自动锁定操作前瞬间，智能居中构图、本地脱敏，5 秒出片。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)

                HStack(spacing: 12) {
                    Button(action: { viewModel.toggleRecording() }) {
                        Label("立即开始录制 (⌥⇧R)", systemImage: "record.circle")
                            .font(.system(size: 13, weight: .bold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(studioAccent, in: studioControlShape(radius: 8))
                            .foregroundStyle(studioBg)
                    }
                    .buttonStyle(.plain)

                    Button(action: { viewModel.loadDemoSample() }) {
                        Label("载入 4 步高保真示例胶片", systemImage: "sparkles")
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(studioPanel2, in: studioControlShape(radius: 8))
                            .overlay(studioControlShape(radius: 8).stroke(studioBorderStrong, lineWidth: 1))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(34)
            .background(studioPanel, in: studioControlShape(radius: 14))
            .overlay {
                if isSciFiShell {
                    CornerBracketsOverlay(color: studioCyan)
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(studioBorder, lineWidth: 1)
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Main 3-Column Workbench Split

    private var mainWorkbenchSplit: some View {
        HSplitView {
            leftFilmstripRail
                .frame(minWidth: 168, idealWidth: 224, maxWidth: 280)

            centerPreviewStage
                .frame(minWidth: 310, maxWidth: .infinity)

            rightInspectorPanel
                .frame(minWidth: 215, idealWidth: 276, maxWidth: 340)
        }
    }

    private var leftFilmstripRail: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("胶片分镜 (\(viewModel.steps.count))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("TIMELINE")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(viewModel.steps) { step in
                        let isSelected = viewModel.selectedStep?.stepId == step.stepId
                        stepRailCard(step: step, isSelected: isSelected)
                    }
                }
                .padding(10)
            }
        }
        .background(studioPanel)
    }

    private func stepRailCard(step: SOPStepEvent, isSelected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let cardImg = viewModel.renderedCardCache[step.stepId] {
                        Image(decorative: cardImg, scale: 2.0)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        Rectangle()
                            .fill(Color.secondary.opacity(0.15))
                            .aspectRatio(1.3, contentMode: .fit)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                Button(action: { viewModel.deleteStep(step.stepId) }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white, Color.black.opacity(0.65))
                }
                .buttonStyle(.plain)
                .padding(5)
                .help("删除此帧")
            }

            HStack(spacing: 6) {
                Text(String(format: "%02d", step.index))
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(Color.accentColor)

                Text(step.resolvedTitle)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer()

                let activeMasks = step.sensitiveRectsNorm.filter(\.enabled).count
                if activeMasks > 0 {
                    Label("\(activeMasks)", systemImage: "eye.slash.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(7)
        .background(
            isSelected ? studioAccent.opacity(0.14) : studioPanel2,
            in: studioControlShape(radius: 9)
        )
        .overlay {
            if isSciFiShell && isSelected {
                CornerBracketsOverlay(color: studioCyan)
            } else {
                studioControlShape(radius: 9)
                    .stroke(isSelected ? studioAccent : studioBorder, lineWidth: isSelected ? 1.5 : 1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            viewModel.selectStepForEditing(step.stepId)
        }
    }

    // MARK: - Center Preview Stage

    private var centerPreviewStage: some View {
        VStack(spacing: 0) {
            // Sub-bar on stage: 4 Themes + Preview Mode (LongStrip / SingleFrame)
            HStack(spacing: 10) {
                themePillsBar
                Spacer(minLength: 8)
                previewModePicker
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(studioPanel.opacity(0.65))
            .overlay(alignment: .bottom) {
                Divider().overlay(studioBorder)
            }

            if viewModel.previewMode == .longStrip {
                longStripPreview
            } else if let step = viewModel.selectedStep {
                singleStepInteractivePreview(step: step)
            }
        }
        .background(Color.clear)
    }

    private func singleStepInteractivePreview(step: SOPStepEvent) -> some View {
        let effectiveMode = viewModel.effectiveViewMode(for: step)
        let cursorVisible = viewModel.effectiveShowCursor(for: step)
        let framing = viewModel.selectedFraming

        return VStack(spacing: 10) {
            HStack {
                Label(
                    effectiveMode == .full
                        ? "完整大屏全景预览 · 可点击左上角按钮切回特写或去掉鼠标"
                        : "拖动画面可微调特写裁剪焦点 · 点击左下角小地图可切换大屏",
                    systemImage: effectiveMode == .full ? "rectangle.inset.filled" : "hand.draw"
                )
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                Spacer()
                if effectiveMode == .closeup, step.customFocusNorm != nil {
                    Button("恢复智能焦点") {
                        viewModel.resetFocus(for: step.stepId)
                    }
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            GeometryReader { geo in
                if let rendered = viewModel.renderedCardCache[step.stepId] {
                    let imgAspect = CGFloat(rendered.width) / max(CGFloat(rendered.height), 1)
                    let maxW = max(geo.size.width - 32, 100)
                    let maxH = max(geo.size.height - 24, 100)
                    let displaySize: CGSize = {
                        if maxW / maxH > imgAspect {
                            return CGSize(width: maxH * imgAspect, height: maxH)
                        } else {
                            return CGSize(width: maxW, height: maxW / imgAspect)
                        }
                    }()

                    ZStack {
                        ZStack(alignment: .topLeading) {
                            Image(decorative: rendered, scale: 2.0)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: displaySize.width, height: displaySize.height)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .shadow(color: Color.black.opacity(0.22), radius: 16, y: 8)
                                .gesture(
                                    DragGesture(minimumDistance: 3)
                                        .onChanged { value in
                                            guard effectiveMode == .closeup else { return }
                                            let dx = (value.translation.width - lastDragTranslation.width) / max(displaySize.width, 1)
                                            let dy = (value.translation.height - lastDragTranslation.height) / max(displaySize.height, 1)
                                            lastDragTranslation = value.translation
                                            viewModel.nudgeFocus(for: step.stepId, deltaViewportNorm: CGSize(width: dx, height: dy))
                                        }
                                        .onEnded { _ in
                                            lastDragTranslation = .zero
                                        }
                                )

                            if effectiveMode == .full {
                                HStack(spacing: 8) {
                                    Button(action: {
                                        viewModel.setStepViewMode(for: step.stepId, mode: .closeup)
                                    }) {
                                        Text("完整大屏 · 切回特写")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(Color.yellow)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(Color.black.opacity(0.78), in: Capsule())
                                            .overlay(Capsule().stroke(Color.yellow.opacity(0.55), lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)

                                    Button(action: {
                                        viewModel.setStepShowCursor(for: step.stepId, show: !cursorVisible)
                                    }) {
                                        Text(cursorVisible ? "去掉鼠标" : "已去掉鼠标 · 恢复")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(cursorVisible ? .white : Color.yellow)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(Color.black.opacity(0.78), in: Capsule())
                                            .overlay(
                                                Capsule().stroke(
                                                    cursorVisible ? Color.white.opacity(0.35) : Color.yellow.opacity(0.55),
                                                    lineWidth: 1
                                                )
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(12)
                            } else if let minimap = framing?.minimap {
                                let opts = viewModel.renderOptions
                                let cardPt = opts.cardSizePt
                                let pad = opts.outerPaddingPt
                                let box = minimap.rectInViewportPt
                                let scaleX = displaySize.width / max(cardPt.width, 1)
                                let scaleY = displaySize.height / max(cardPt.height, 1)
                                let hotX = (pad + box.minX) * scaleX
                                let hotY = (pad + box.minY) * scaleY
                                let hotW = box.width * scaleX
                                let hotH = box.height * scaleY

                                Button(action: {
                                    isHoveringMinimapHotspot = false
                                    viewModel.setStepViewMode(for: step.stepId, mode: .full)
                                }) {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isHoveringMinimapHotspot ? Color.yellow.opacity(0.16) : Color.clear)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(isHoveringMinimapHotspot ? Color.yellow : Color.clear, lineWidth: 2)
                                        )
                                        .overlay(alignment: .top) {
                                            if isHoveringMinimapHotspot {
                                                Text("点击切换显示大屏")
                                                    .font(.system(size: 10.5, weight: .semibold))
                                                    .foregroundStyle(Color.yellow)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 3)
                                                    .background(Color.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 5))
                                                    .offset(y: -26)
                                                    .fixedSize()
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .frame(width: hotW, height: hotH)
                                .offset(x: hotX, y: hotY)
                                .onHover { hovering in
                                    isHoveringMinimapHotspot = hovering
                                    if hovering {
                                        NSCursor.pointingHand.push()
                                    } else {
                                        NSCursor.pop()
                                    }
                                }
                                .help("点击切换显示完整大屏")
                            }
                        }
                        .frame(width: displaySize.width, height: displaySize.height)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            }

            // Quick interactive privacy chips bar below preview
            if !step.sensitiveRectsNorm.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Text("脱敏遮罩点击开关：")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        ForEach(step.sensitiveRectsNorm) { region in
                            Button(action: {
                                viewModel.toggleSensitiveRegion(stepID: step.stepId, regionID: region.id)
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: region.enabled ? "eye.slash.fill" : "eye")
                                        .font(.system(size: 10.5))
                                    Text(region.kind.displayName)
                                        .font(.system(size: 11.5, weight: .medium))
                                    if let preview = region.matchedPreview {
                                        Text(preview)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .opacity(0.75)
                                    }
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    region.enabled ? Color.orange.opacity(0.18) : Color.secondary.opacity(0.12),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().stroke(region.enabled ? Color.orange : Color.secondary.opacity(0.3), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private var longStripPreview: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let strip = viewModel.renderedLongStrip {
                    Image(decorative: strip, scale: 2.0)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 740)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: Color.black.opacity(0.2), radius: 14, y: 6)
                        .padding(20)
                } else {
                    Text("正在生成长图预览…")
                        .foregroundStyle(.secondary)
                        .padding(40)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Right Inspector Panel

    private var rightInspectorPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Document Title
                VStack(alignment: .leading, spacing: 6) {
                    Text("胶片总标题")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("输入 SOP 指南标题", text: $viewModel.documentTitle)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: viewModel.documentTitle) { _, _ in
                            viewModel.scheduleDocumentTitleRerender()
                        }
                }

                Divider()

                if let step = viewModel.selectedStep {
                    // Step Headline Editor
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("第 \(step.index) 步文案")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(step.windowContext.appName)
                                .font(.system(size: 10.5))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.12), in: Capsule())
                        }

                        TextField(
                            "步骤文案",
                            text: Binding(
                                get: { step.customTitle ?? step.resolvedTitle },
                                set: { viewModel.updateTitle(for: step.stepId, title: $0) }
                            )
                        )
                        .textFieldStyle(.roundedBorder)
                    }

                    // Framing Diagnostics & View Controls
                    if let framing = viewModel.selectedFraming {
                        let effectiveMode = viewModel.effectiveViewMode(for: step)
                        let cursorVisible = viewModel.effectiveShowCursor(for: step)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("画框装帧增强")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("FRAMING")
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }

                            Toggle(isOn: $viewModel.showWindowChrome) {
                                Text("极简浏览器窗口顶栏")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .toggleStyle(.switch)
                            .controlSize(.small)

                            Toggle(isOn: Binding(
                                get: { effectiveMode == .full },
                                set: { viewModel.setStepViewMode(for: step.stepId, mode: $0 ? .full : .closeup) }
                            )) {
                                Text("仅显示大屏（多屏截图）")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .toggleStyle(.switch)
                            .controlSize(.small)

                            Toggle(isOn: Binding(
                                get: { cursorVisible },
                                set: { viewModel.setStepShowCursor(for: step.stepId, show: $0) }
                            )) {
                                Text("显示鼠标指针与波纹")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .toggleStyle(.switch)
                            .controlSize(.small)

                            Divider()

                            HStack {
                                Text("构图与输出指标")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("TELEMETRY")
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }

                            LabeledContent {
                                Text(effectiveMode == .full ? "1.00x (FULL)" : String(format: "%.2fx", framing.zoomFactor))
                                    .font(.system(size: 11.5, design: .monospaced))
                            } label: {
                                Text("ZOOM_FACTOR")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }

                            LabeledContent {
                                Text(step.targetRectNorm.source.displayBadge)
                                    .font(.system(size: 11.5))
                            } label: {
                                Text("TARGET")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }

                            LabeledContent {
                                Text("100% LOCAL")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.green)
                            } label: {
                                Text("PRIVACY")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }

                            if effectiveMode == .closeup, step.customFocusNorm != nil {
                                Button("重置为自动构图焦点") {
                                    viewModel.resetFocus(for: step.stepId)
                                }
                                .controlSize(.small)
                            }
                        }
                        .font(.system(size: 12))
                        .padding(11)
                        .background(
                            Group {
                                if isSciFiShell {
                                    ChamferedShape(cut: 10)
                                        .fill(Color.primary.opacity(0.04))
                                } else {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(Color.primary.opacity(0.04))
                                }
                            }
                        )
                        .overlay {
                            if isSciFiShell {
                                CornerBracketsOverlay(color: Color(red: 0.133, green: 0.827, blue: 0.933))
                            } else {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                            }
                        }
                    }

                    // Privacy Masks Section
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("端侧毛玻璃脱敏")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(step.sensitiveRectsNorm.count) 处")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }

                        if step.sensitiveRectsNorm.isEmpty {
                            Text("当前帧未检出高危密钥、邮箱或手机号。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 4)
                        } else {
                            ForEach(step.sensitiveRectsNorm) { region in
                                Toggle(isOn: Binding(
                                    get: { region.enabled },
                                    set: { _ in viewModel.toggleSensitiveRegion(stepID: step.stepId, regionID: region.id) }
                                )) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(region.kind.displayName)
                                            .font(.system(size: 12, weight: .medium))
                                        if let preview = region.matchedPreview {
                                            Text(preview)
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            }
                        }
                    }

                    Divider()

                    Button(role: .destructive, action: { viewModel.deleteStep(step.stepId) }) {
                        Label("删除当前步骤帧", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                Spacer(minLength: 12)
            }
            .padding(14)
        }
        .background(studioPanel)
    }

    // MARK: - Helpers

    private func toastPill(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(
            Capsule().fill(Color.black.opacity(0.84))
        )
        .shadow(color: Color.black.opacity(0.25), radius: 10, y: 4)
    }

    private func themeSwatchColor(_ theme: FilmThemeID) -> Color {
        switch theme {
        case .darkroomSilver: return Color(red: 0.96, green: 0.62, blue: 0.04)
        case .fujiWarmWhite: return Color(red: 0.06, green: 0.46, blue: 0.43)
        case .auroraStudio: return Color(red: 0.22, green: 0.74, blue: 0.97)
        case .minimalDocWhite: return Color(red: 0.12, green: 0.15, blue: 0.22)
        }
    }

    private func cornerLabel(_ corner: MinimapCorner) -> String {
        switch corner {
        case .bottomRight: return "右下角避让"
        case .bottomLeft: return "左下角避让"
        case .topRight: return "右上角避让"
        case .topLeft: return "左上角避让"
        }
    }
}

// MARK: - Optional AI Polish Settings Sheet

private struct AIPolishSettingsSheet: View {
    @State private var draft: AIPolishConfig
    let onSave: (AIPolishConfig) -> Void
    let onCancel: () -> Void

    init(config: AIPolishConfig, onSave: @escaping (AIPolishConfig) -> Void, onCancel: @escaping () -> Void) {
        _draft = State(initialValue: config)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("可选无 Prompt 异步 AI 图标文案润色")
                .font(.system(size: 16, weight: .bold))

            Text("开启后，停止录制出片时会在后台异步为步骤补充精准图标与更自然的中文标题（绝不阻塞出片；未填写 API Key 时使用纯本地规则润色，100% 离线）。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            Toggle("出片后自动异步润色文案", isOn: $draft.enabled)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("OpenAI 兼容接口（可选，留空即纯本地润色；API Key 存入 macOS 钥匙串）")
                    .font(.system(size: 12, weight: .semibold))
                TextField("Endpoint URL (仅支持 https:// 或本地回环)", text: $draft.endpointURL)
                    .textFieldStyle(.roundedBorder)
                if !draft.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !AIPolishConfig.isValidEndpointURL(draft.endpointURL)
                {
                    Text("安全校验：仅允许 https:// 接口地址（本地调试允许 http://localhost 或 http://127.0.0.1）。")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }
                SecureField("API Key (可选，安全存入钥匙串)", text: $draft.apiKey)
                    .textFieldStyle(.roundedBorder)
                TextField("Model (如 gpt-4o-mini)", text: $draft.model)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                Button("保存设置") {
                    onSave(draft)
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    !draft.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && !AIPolishConfig.isValidEndpointURL(draft.endpointURL)
                )
            }
            .padding(.top, 8)
        }
        .padding(20)
        .frame(width: 440)
    }
}

// MARK: - Aesthetic Helpers (Grid Backdrop, Chamfered Panels, L-Brackets)

private struct GridBackdropView: View {
    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 32
            var path = Path()
            var x: CGFloat = 0
            while x <= size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += spacing
            }
            var y: CGFloat = 0
            while y <= size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += spacing
            }
            context.stroke(path, with: .color(Color.white.opacity(0.02)), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

private struct ChamferedShape: Shape {
    var cut: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + cut))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + cut, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - cut))
        p.closeSubpath()
        return p
    }
}

private struct CornerBracketsOverlay: View {
    var color: Color
    var len: CGFloat = 9

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Path { p in
                // Top-left L
                p.move(to: CGPoint(x: 0, y: len))
                p.addLine(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: len, y: 0))
                // Bottom-right L
                p.move(to: CGPoint(x: w - len, y: h))
                p.addLine(to: CGPoint(x: w, y: h))
                p.addLine(to: CGPoint(x: w, y: h - len))
            }
            .stroke(color.opacity(0.85), lineWidth: 1.5)
        }
        .allowsHitTesting(false)
    }
}

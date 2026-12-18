import AppKit
import CaptureEngine
import SwiftUI

@main
struct SopFilmApplication: App {
    @NSApplicationDelegateAdaptor(SopFilmAppDelegate.self) private var appDelegate

    var body: some Scene {
        // Dedicated ObservedObject subviews ensure MenuBarExtra icon & title react immediately
        // whenever recording state changes.
        MenuBarExtra {
            MenuBarContentView(
                viewModel: appDelegate.viewModel,
                onOpenWorkbench: { appDelegate.openWorkbenchWindow() }
            )
        } label: {
            MenuBarLabelView(viewModel: appDelegate.viewModel)
        }
    }
}

private struct MenuBarLabelView: View {
    @ObservedObject var viewModel: WorkbenchViewModel

    var body: some View {
        Label(
            "SopFilm",
            systemImage: viewModel.isRecording ? "record.circle.fill" : "film.stack"
        )
    }
}

private struct MenuBarContentView: View {
    @ObservedObject var viewModel: WorkbenchViewModel
    let onOpenWorkbench: () -> Void

    var body: some View {
        Button(viewModel.isRecording ? "停止录制并出片 (⌥⇧R)" : "开始录制胶片 (⌥⇧R)") {
            viewModel.toggleRecording()
        }
        .keyboardShortcut("r", modifiers: [.option, .shift])

        Divider()

        Button("打开 5 秒出片工作台") {
            onOpenWorkbench()
        }

        Button("载入示例胶片预览") {
            if viewModel.steps.isEmpty || viewModel.isDemoSession {
                viewModel.loadDemoSample()
            } else {
                viewModel.showToast("当前已有 \(viewModel.steps.count) 步录制内容，如需替换请在工作台点击「载入示例胶片」确认")
            }
            onOpenWorkbench()
        }

        Divider()

        Button("检查录屏与辅助功能权限") {
            viewModel.refreshPermissions()
            onOpenWorkbench()
        }

        Divider()

        Button("退出 SopFilm") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: [.command])
    }
}

@MainActor
final class SopFilmAppDelegate: NSObject, NSApplicationDelegate {
    let viewModel = WorkbenchViewModel()
    private lazy var hudController = RecordingHUDController(viewModel: viewModel)
    private var hotkeyManager: GlobalHotkeyManager?
    private var workbenchWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        if let appIcon = AppIconRenderer.loadApplicationIcon() {
            NSApp.applicationIconImage = appIcon
        }

        viewModel.onShowHUD = { [weak self] in
            self?.hudController.show()
        }
        viewModel.onHideHUD = { [weak self] in
            self?.hudController.hide()
        }
        viewModel.onOpenWorkbench = { [weak self] in
            self?.openWorkbenchWindow()
        }
        viewModel.onHideWorkbench = { [weak self] in
            self?.hideWorkbenchWindow()
        }

        // Register global shortcut ⌥⇧R to start/stop recording anywhere.
        let manager = GlobalHotkeyManager { [weak self] in
            Task { @MainActor in
                self?.viewModel.toggleRecording()
            }
        }
        _ = manager.registerOptionShiftR()
        self.hotkeyManager = manager

        // Open Workbench window on launch with zero setup wizard friction.
        openWorkbenchWindow()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkeyManager?.unregister()
        viewModel.captureCoordinator.forceStopOnTerminate()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openWorkbenchWindow()
        }
        return true
    }

    func openWorkbenchWindow() {
        if let window = workbenchWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = WorkbenchWindowFactory.makeWindow(viewModel: viewModel)
        self.workbenchWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func hideWorkbenchWindow() {
        workbenchWindow?.orderOut(nil)
    }
}

/// Factory for the main Workbench window, kept public so automated tests can verify
/// window properties (such as allowing external screenshot capture and narrow minimum size).
@MainActor
public enum WorkbenchWindowFactory {
    public static let minimumSize = NSSize(width: 720, height: 580)

    public static func makeWindow(viewModel: WorkbenchViewModel) -> NSWindow {
        let contentView = WorkbenchView(viewModel: viewModel)
        let hosting = NSHostingController(rootView: contentView)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "点哪生哪 · SOP 胶片工作台"
        window.minSize = minimumSize
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(red: 0.043, green: 0.051, blue: 0.067, alpha: 1.0)
        window.titlebarAppearsTransparent = true
        window.contentViewController = hosting
        window.center()
        window.isReleasedWhenClosed = false
        // Keep the default window sharingType (.readOnly) so external screenshot tools
        // (macOS Screenshot, WeChat, Snipaste, CleanShot, etc.) can capture the Workbench.
        // During live recording, ScreenStreamCapture excludes SopFilm's own process via SCContentFilter.
        return window
    }
}

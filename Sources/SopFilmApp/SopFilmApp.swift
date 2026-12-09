import AppKit
import CaptureEngine
import SwiftUI

@main
struct SopFilmApplication: App {
    @NSApplicationDelegateAdaptor(SopFilmAppDelegate.self) private var appDelegate

    var body: some Scene {
        // Menu bar status item always available for 1-click recording & quick demo.
        MenuBarExtra {
            Button(appDelegate.viewModel.isRecording ? "停止录制并出片 (⌥⇧R)" : "开始录制胶片 (⌥⇧R)") {
                appDelegate.viewModel.toggleRecording()
            }
            .keyboardShortcut("r", modifiers: [.option, .shift])

            Divider()

            Button("打开 5 秒出片工作台") {
                appDelegate.openWorkbenchWindow()
            }

            Button("载入示例胶片预览") {
                appDelegate.viewModel.loadDemoSample()
                appDelegate.openWorkbenchWindow()
            }

            Divider()

            Button("检查录屏与辅助功能权限") {
                appDelegate.viewModel.refreshPermissions()
                appDelegate.openWorkbenchWindow()
            }

            Divider()

            Button("退出 SopFilm") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: [.command])
        } label: {
            Label(
                "SopFilm",
                systemImage: appDelegate.viewModel.isRecording ? "record.circle.fill" : "film.stack"
            )
        }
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

        viewModel.onShowHUD = { [weak self] in
            self?.hudController.show()
        }
        viewModel.onHideHUD = { [weak self] in
            self?.hudController.hide()
        }
        viewModel.onOpenWorkbench = { [weak self] in
            self?.openWorkbenchWindow()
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
        _ = viewModel.captureCoordinator.stopRecording()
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

        let contentView = WorkbenchView(viewModel: viewModel)
        let hosting = NSHostingController(rootView: contentView)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "点哪生哪 · SOP 胶片工作台"
        window.contentViewController = hosting
        window.center()
        window.isReleasedWhenClosed = false
        // Exclude Workbench window from ScreenCaptureKit frames as extra belt-and-suspenders protection.
        window.sharingType = .none

        self.workbenchWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

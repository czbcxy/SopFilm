import AppKit
import CaptureEngine
import SwiftUI

/// Non-activating floating filmstrip HUD shown during active recording.
/// Uses `sharingType = .none` in addition to `SCContentFilter` exclusion so the HUD never
/// leaks into captured SOP frames and never steals keyboard/mouse focus from the target app.
@MainActor
public final class RecordingHUDController {

    private var panel: NSPanel?
    private let viewModel: WorkbenchViewModel

    public init(viewModel: WorkbenchViewModel) {
        self.viewModel = viewModel
    }

    public func show() {
        if panel == nil {
            createPanel()
        }
        guard let panel else { return }
        positionAtBottomCenter(panel)
        panel.orderFrontRegardless()
    }

    public func hide() {
        panel?.orderOut(nil)
    }

    private func createPanel() {
        let hudView = RecordingHUDView(
            coordinator: viewModel.captureCoordinator,
            onStop: { [weak self] in
                self?.viewModel.stopRecordingAndOpenWorkbench()
            }
        )

        let hosting = NSHostingController(rootView: hudView)
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 344, height: 64),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = hosting
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        // Extra protection: exclude window from ScreenCaptureKit / screenshot composition.
        panel.sharingType = .none

        self.panel = panel
    }

    private func positionAtBottomCenter(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let frame = screen.visibleFrame
        let size = panel.frame.size
        let x = frame.midX - size.width * 0.5
        let y = frame.minY + 28
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

private struct RecordingHUDView: View {
    @ObservedObject var coordinator: CaptureSessionCoordinator
    let onStop: () -> Void

    @State private var showPlusOne = false
    @State private var pulseDot = false

    var body: some View {
        HStack(spacing: 12) {
            // Pulsing REC indicator
            ZStack {
                Circle()
                    .fill(Color.red.opacity(0.28))
                    .frame(width: 22, height: 22)
                    .scaleEffect(pulseDot ? 1.25 : 0.85)
                Circle()
                    .fill(Color.red)
                    .frame(width: 10, height: 10)
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    pulseDot = true
                }
            }

            // Latest captured mini film thumbnail
            Group {
                if let thumb = coordinator.lastCapturedThumbnail {
                    Image(decorative: thumb, scale: 2.0)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Color.white.opacity(0.08)
                        Image(systemName: "film")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 48, height: 32)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(Color.white.opacity(0.22), lineWidth: 1)
            )

            // Frame count + live +1 pop feedback
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("已抓 \(coordinator.steps.count) 帧")
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                    if showPlusOne {
                        Text("+1")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.orange, in: Capsule())
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Text("点哪生哪 · ⌥⇧R 结束")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.68))
            }

            Spacer(minLength: 4)

            Button(action: onStop) {
                HStack(spacing: 4) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 10))
                    Text("出片")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.orange, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.09, green: 0.10, blue: 0.13).opacity(0.94))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.16), lineWidth: 1)
                )
        )
        .onChange(of: coordinator.lastCapturePulseID) { _, _ in
            withAnimation(.spring(response: 0.22, dampingFraction: 0.65)) {
                showPlusOne = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
                withAnimation(.easeOut(duration: 0.25)) {
                    showPlusOne = false
                }
            }
        }
    }
}

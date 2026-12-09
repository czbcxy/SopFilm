import AppKit
import CaptureEngine
import CoreGraphics
import FramingCore
import SopFilmApp
import XCTest

final class WorkbenchAndSecurityTests: XCTestCase {

    private func makeTestImage(width: Int = 64, height: Int = 40) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return ctx.makeImage()!
    }

    @MainActor
    func testWorkbenchWindowAllowsExternalScreenshotsAndSupportsNarrowSize() {
        let vm = WorkbenchViewModel()
        let window = WorkbenchWindowFactory.makeWindow(viewModel: vm)

        // External screenshot apps (macOS Screenshot, WeChat, Snipaste, CleanShot) require
        // the Workbench window NOT to set `sharingType = .none`.
        XCTAssertNotEqual(window.sharingType, .none)
        XCTAssertEqual(window.sharingType, .readOnly)

        // Minimum size must support narrow / half-screen layouts without clipping toolbar controls.
        XCTAssertEqual(window.minSize.width, 720)
        XCTAssertEqual(window.minSize.height, 580)
    }

    @MainActor
    func testStartRecordingHidesWorkbenchOnSuccessAndKeepsOpenOnFailure() async {
        // 1. Success path: hides Workbench and shows HUD.
        let successVM = WorkbenchViewModel(startRecordingAction: { true })
        var hideWorkbenchCount = 0
        var showHUDCount = 0
        var openWorkbenchCount = 0

        successVM.onHideWorkbench = { hideWorkbenchCount += 1 }
        successVM.onShowHUD = { showHUDCount += 1 }
        successVM.onOpenWorkbench = { openWorkbenchCount += 1 }

        await successVM.startRecording()

        XCTAssertEqual(hideWorkbenchCount, 1)
        XCTAssertEqual(showHUDCount, 1)
        XCTAssertEqual(openWorkbenchCount, 0)

        // 2. Failure path (e.g. missing TCC permission): does NOT hide Workbench or show HUD, keeps Workbench open.
        let failVM = WorkbenchViewModel(startRecordingAction: { false })
        var failHideWorkbenchCount = 0
        var failShowHUDCount = 0
        var failOpenWorkbenchCount = 0

        failVM.onHideWorkbench = { failHideWorkbenchCount += 1 }
        failVM.onShowHUD = { failShowHUDCount += 1 }
        failVM.onOpenWorkbench = { failOpenWorkbenchCount += 1 }

        await failVM.startRecording()

        XCTAssertEqual(failHideWorkbenchCount, 0)
        XCTAssertEqual(failShowHUDCount, 0)
        XCTAssertEqual(failOpenWorkbenchCount, 1)
    }

    @MainActor
    func testAppIconRendererProducesCrispIconImage() {
        let cgImage = AppIconRenderer.renderCGImage(pixelSize: 256)
        XCTAssertNotNil(cgImage)
        XCTAssertEqual(cgImage?.width, 256)
        XCTAssertEqual(cgImage?.height, 256)

        let nsImage = AppIconRenderer.loadApplicationIcon()
        XCTAssertNotNil(nsImage)
        XCTAssertGreaterThan(nsImage?.size.width ?? 0, 0)
        XCTAssertGreaterThan(nsImage?.size.height ?? 0, 0)
    }

    @MainActor
    func testStopRecordingRestoresWorkbenchAndDefaultsToLongStrip() async {
        let displayFrame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let preFrame = TimestampedFrame(
            timestampMs: 9900,
            image: makeTestImage(),
            displayID: 1,
            displayFramePt: displayFrame,
            scaleFactor: 2.0
        )

        let coordinator = CaptureSessionCoordinator(
            ownWindowHitTester: { _ in false },
            stepProcessor: { action, frame, _ in
                SOPStepEvent(
                    index: 1,
                    timestampMs: action.downTimestampMs,
                    gesture: GestureConsolidator.classifyAction(action),
                    framePrePath: "memory://test-pre",
                    frameSizePx: frame.frameSizePx,
                    scaleFactor: frame.scaleFactor,
                    windowContext: WindowContext(
                        appName: "TestApp",
                        bundleId: "com.test.app",
                        windowTitle: "Main",
                        windowBoundsNorm: CGRect(x: 0, y: 0, width: 1, height: 1)
                    ),
                    pointerNorm: CGPoint(x: 0.4, y: 0.5),
                    targetRectNorm: NormalizedTargetRect(
                        rect: CGRect(x: 0.35, y: 0.45, width: 0.1, height: 0.08),
                        source: .ax
                    ),
                    semantics: ElementSemantics(role: "AXButton", rawLabel: "保存"),
                    framePreImage: frame.image
                )
            }
        )

        let vm = WorkbenchViewModel(captureCoordinator: coordinator)
        var hideHUDCount = 0
        var openWorkbenchCount = 0
        vm.onHideHUD = { hideHUDCount += 1 }
        vm.onOpenWorkbench = { openWorkbenchCount += 1 }

        // Simulate active recording with one captured click while previously in single-frame mode.
        vm.previewMode = .singleFrame
        coordinator.beginTestingSession()
        coordinator.submitTestingPointerAction(
            RawPointerAction(
                downTimestampMs: 10000,
                upTimestampMs: 10050,
                downPointPt: CGPoint(x: 512, y: 400),
                upPointPt: CGPoint(x: 512, y: 400),
                isRightButton: false
            ),
            preFrame: preFrame
        )

        await vm.stopRecordingAndOpenWorkbenchAsync()

        XCTAssertEqual(hideHUDCount, 1)
        XCTAssertEqual(openWorkbenchCount, 1)
        XCTAssertEqual(vm.steps.count, 1)
        XCTAssertEqual(vm.previewMode, .longStrip)
        XCTAssertEqual(vm.selectedStepID, vm.steps.first?.stepId)
    }

    @MainActor
    func testLoadDemoSampleDefaultsToLongStripAndSelectingCardEntersSingleFrame() {
        let vm = WorkbenchViewModel()
        XCTAssertEqual(vm.previewMode, .longStrip)

        vm.previewMode = .singleFrame
        vm.loadDemoSample()

        XCTAssertEqual(vm.previewMode, .longStrip)
        XCTAssertGreaterThanOrEqual(vm.steps.count, 2)

        let secondStep = vm.steps[1]
        vm.selectStepForEditing(secondStep.stepId)
        XCTAssertEqual(vm.previewMode, .singleFrame)
        XCTAssertEqual(vm.selectedStepID, secondStep.stepId)
    }

    @MainActor
    func testWorkbenchViewModelNudgeFocusCoordinateMappingAndClamping() {
        let coordinator = CaptureSessionCoordinator()
        let vm = WorkbenchViewModel(captureCoordinator: coordinator)
        vm.loadDemoSample()

        guard let first = vm.steps.first else {
            return XCTFail("Demo steps should not be empty")
        }
        let baselineFraming = FramingEngine.computeFraming(for: first, aspectRatio: vm.selectedAspectRatio)
        let expectedBaseX = baselineFraming.cropRectNorm.minX + baselineFraming.cropRectNorm.width * 0.50
        let expectedBaseY = baselineFraming.cropRectNorm.minY + baselineFraming.cropRectNorm.height * 0.48

        // Drag viewport right by +10% and down by +10% -> focus shifts left/up by 10% of crop dimensions.
        vm.nudgeFocus(for: first.stepId, deltaViewportNorm: CGSize(width: 0.10, height: 0.10))
        let updated = vm.steps[0].customFocusNorm
        XCTAssertNotNil(updated)
        XCTAssertEqual(
            updated!.x,
            min(max(expectedBaseX - 0.10 * baselineFraming.cropRectNorm.width, 0), 1),
            accuracy: 0.0001
        )
        XCTAssertEqual(
            updated!.y,
            min(max(expectedBaseY - 0.10 * baselineFraming.cropRectNorm.height, 0), 1),
            accuracy: 0.0001
        )

        // Extreme drag must clamp cleanly into [0, 1].
        vm.nudgeFocus(for: first.stepId, deltaViewportNorm: CGSize(width: 50.0, height: -50.0))
        let clamped = vm.steps[0].customFocusNorm!
        XCTAssertEqual(clamped.x, 0.0, accuracy: 0.0001)
        XCTAssertEqual(clamped.y, 1.0, accuracy: 0.0001)

        // Reset restores nil customFocusNorm.
        vm.resetFocus(for: first.stepId)
        XCTAssertNil(vm.steps[0].customFocusNorm)
    }

    func testAIPolishEndpointURLValidationPolicy() {
        XCTAssertTrue(AIPolishConfig.isValidEndpointURL("https://api.openai.com/v1/chat/completions"))
        XCTAssertTrue(AIPolishConfig.isValidEndpointURL("http://127.0.0.1:11434/v1/chat/completions"))
        XCTAssertTrue(AIPolishConfig.isValidEndpointURL("http://localhost:8080/v1/chat/completions"))

        // Plain remote HTTP, file://, ftp://, empty strings must be rejected.
        XCTAssertFalse(AIPolishConfig.isValidEndpointURL("http://api.openai.com/v1/chat/completions"))
        XCTAssertFalse(AIPolishConfig.isValidEndpointURL("http://192.168.1.10:8080/v1/chat"))
        XCTAssertFalse(AIPolishConfig.isValidEndpointURL("file:///etc/passwd"))
        XCTAssertFalse(AIPolishConfig.isValidEndpointURL("ftp://example.com/api"))
        XCTAssertFalse(AIPolishConfig.isValidEndpointURL(""))
        XCTAssertFalse(AIPolishConfig.isValidEndpointURL("not-a-url"))
    }
}

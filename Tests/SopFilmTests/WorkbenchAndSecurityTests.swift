import CaptureEngine
import CoreGraphics
import FramingCore
import SopFilmApp
import XCTest

final class WorkbenchAndSecurityTests: XCTestCase {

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

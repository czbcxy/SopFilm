import CaptureEngine
import CoreGraphics
import FramingCore
import XCTest

final class CaptureAndCopyTests: XCTestCase {

    private func makeTestImage(width: Int = 16, height: Int = 16) -> CGImage {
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

    func testFrameRingBufferLocksPreClickFrameAtMinus100ms() {
        let buffer = FrameRingBuffer(capacity: 8)
        let displayFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)

        for i in 0..<10 {
            let ts = Int64(1000 + i * 55)
            buffer.push(
                TimestampedFrame(
                    timestampMs: ts,
                    image: makeTestImage(),
                    displayID: 1,
                    displayFramePt: displayFrame,
                    scaleFactor: 2.0
                )
            )
        }

        let pre = buffer.frame(
            forGlobalPointPt: CGPoint(x: 500, y: 400),
            closestTo: 1400,
            preferBeforeOrAt: true
        )
        XCTAssertNotNil(pre)
        XCTAssertEqual(pre?.timestampMs, 1385)
    }

    func testFrameRingBufferCrossDisplayRoutingWithNegativeCoordinates() {
        let buffer = FrameRingBuffer(capacity: 8)
        let primaryFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let leftSecondaryFrame = CGRect(x: -1920, y: -120, width: 1920, height: 1080)

        buffer.push(TimestampedFrame(timestampMs: 2000, image: makeTestImage(width: 20, height: 20), displayID: 10, displayFramePt: primaryFrame, scaleFactor: 2.0))
        buffer.push(TimestampedFrame(timestampMs: 2010, image: makeTestImage(width: 30, height: 30), displayID: 20, displayFramePt: leftSecondaryFrame, scaleFactor: 1.0))

        // Click on secondary display (negative X/Y) routes to displayID 20.
        let leftHit = buffer.frame(forGlobalPointPt: CGPoint(x: -500, y: -40), closestTo: 2050)
        XCTAssertEqual(leftHit?.displayID, 20)
        XCTAssertEqual(leftHit?.scaleFactor, 1.0)
        XCTAssertEqual(leftHit?.image.width, 30)

        // Click on primary display routes to displayID 10.
        let primaryHit = buffer.frame(forGlobalPointPt: CGPoint(x: 720, y: 450), closestTo: 2050)
        XCTAssertEqual(primaryHit?.displayID, 10)
        XCTAssertEqual(primaryHit?.scaleFactor, 2.0)
        XCTAssertEqual(primaryHit?.image.width, 20)
    }

    func testOwnPIDWindowHitTestingInZOrder() {
        let ownPID: pid_t = 9999
        let safariPID: pid_t = 4200

        let hudRect = CGRect(x: 500, y: 800, width: 344, height: 64)
        let workbenchRect = CGRect(x: 100, y: 100, width: 1000, height: 700)
        let safariRect = CGRect(x: 0, y: 0, width: 1440, height: 900)

        // Front-to-back Z-order: Floating HUD (own) -> Safari (other) -> Workbench (own, occluded behind Safari).
        let windows: [AccessibilityInspector.WindowLayerEntry] = [
            .init(ownerPID: ownPID, layer: 3, alpha: 1.0, boundsPt: hudRect),
            .init(ownerPID: safariPID, layer: 0, alpha: 1.0, boundsPt: safariRect),
            .init(ownerPID: ownPID, layer: 0, alpha: 1.0, boundsPt: workbenchRect)
        ]

        // Click on floating HUD -> must be detected as own window (ignored).
        XCTAssertTrue(
            AccessibilityInspector.isPointInsideOwnWindow(CGPoint(x: 620, y: 825), windows: windows, ownPID: ownPID)
        )
        // Click on Safari (even where occluded Workbench lies underneath) -> must NOT be ignored.
        XCTAssertFalse(
            AccessibilityInspector.isPointInsideOwnWindow(CGPoint(x: 300, y: 300), windows: windows, ownPID: ownPID)
        )

        // When Workbench is frontmost (above Safari), click inside Workbench must be ignored.
        let workbenchFront: [AccessibilityInspector.WindowLayerEntry] = [
            .init(ownerPID: ownPID, layer: 0, alpha: 1.0, boundsPt: workbenchRect),
            .init(ownerPID: safariPID, layer: 0, alpha: 1.0, boundsPt: safariRect)
        ]
        XCTAssertTrue(
            AccessibilityInspector.isPointInsideOwnWindow(CGPoint(x: 300, y: 300), windows: workbenchFront, ownPID: ownPID)
        )
    }

    /// [P0] Verifies that calling `stopRecording()` milliseconds after a click drains the in-flight
    /// capture task and NEVER silently drops the final click.
    @MainActor
    func testStopRecordingDrainsFinalInFlightClickWithoutDropping() async {
        let displayFrame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let preFrame = TimestampedFrame(
            timestampMs: 9900,
            image: makeTestImage(width: 64, height: 40),
            displayID: 1,
            displayFramePt: displayFrame,
            scaleFactor: 2.0
        )

        let coordinator = CaptureSessionCoordinator(
            ownWindowHitTester: { _ in false },
            stepProcessor: { action, frame, _ in
                // Simulate 90ms async AX + Vision OCR delay.
                try? await Task.sleep(nanoseconds: 90_000_000)
                return SOPStepEvent(
                    index: 1,
                    timestampMs: action.downTimestampMs,
                    gesture: GestureConsolidator.classifyAction(action),
                    frameSizePx: frame.frameSizePx,
                    scaleFactor: frame.scaleFactor,
                    windowContext: WindowContext(appName: "Safari", bundleId: "com.apple.Safari", windowTitle: "Docs", windowBoundsNorm: CGRect(x: 0, y: 0, width: 1, height: 1)),
                    pointerNorm: CoordinateNormalizer.normalizePoint(action.downPointPt, inDisplayFramePt: frame.displayFramePt),
                    targetRectNorm: NormalizedTargetRect(rect: CGRect(x: 0.4, y: 0.4, width: 0.1, height: 0.05), source: .ax),
                    semantics: ElementSemantics(role: "AXButton", rawLabel: "最终提交")
                )
            }
        )

        coordinator.beginTestingSession()

        let finalClick = RawPointerAction(
            downTimestampMs: 10_000,
            upTimestampMs: 10_040,
            downPointPt: CGPoint(x: 560, y: 340),
            upPointPt: CGPoint(x: 560, y: 340)
        )
        coordinator.submitTestingPointerAction(finalClick, preFrame: preFrame)

        // Immediately stop recording ~2ms later while the 90ms processor is still in-flight.
        try? await Task.sleep(nanoseconds: 2_000_000)
        let resultSteps = await coordinator.stopRecording()

        XCTAssertFalse(coordinator.isRecording)
        XCTAssertEqual(resultSteps.count, 1, "Final in-flight click must be drained and preserved on stopRecording()")
        XCTAssertEqual(resultSteps.first?.semantics.rawLabel, "最终提交")
    }

    /// [P1] Verifies out-of-order async OCR completions still preserve chronological `downTimestampMs`
    /// ordering and correctly merge rapid double-clicks.
    @MainActor
    func testOutOfOrderAsyncCompletionsPreserveOrderAndMergeDoubleClick() async {
        let displayFrame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let preFrame = TimestampedFrame(
            timestampMs: 1000,
            image: makeTestImage(width: 2560, height: 1600),
            displayID: 1,
            displayFramePt: displayFrame,
            scaleFactor: 2.0
        )

        let coordinator = CaptureSessionCoordinator(
            ownWindowHitTester: { _ in false },
            stepProcessor: { action, frame, _ in
                // Deliberately invert completion latency:
                // Click 1 (t=1000) takes 110ms, Click 2 (t=1140, double-click partner) takes 15ms,
                // Click 3 (t=2000, distinct later click) takes 30ms.
                let delayNs: UInt64
                let label: String
                if action.downTimestampMs == 1000 {
                    delayNs = 110_000_000
                    label = "打开项目"
                } else if action.downTimestampMs == 1140 {
                    delayNs = 15_000_000
                    label = "打开项目"
                } else {
                    delayNs = 30_000_000
                    label = "发布上线"
                }
                try? await Task.sleep(nanoseconds: delayNs)

                return SOPStepEvent(
                    index: 1,
                    timestampMs: action.downTimestampMs,
                    gesture: GestureConsolidator.classifyAction(action),
                    frameSizePx: frame.frameSizePx,
                    scaleFactor: frame.scaleFactor,
                    windowContext: WindowContext(appName: "Finder", bundleId: "com.apple.finder", windowTitle: "Workspace", windowBoundsNorm: CGRect(x: 0, y: 0, width: 1, height: 1)),
                    pointerNorm: CoordinateNormalizer.normalizePoint(action.downPointPt, inDisplayFramePt: frame.displayFramePt),
                    targetRectNorm: NormalizedTargetRect(rect: CGRect(x: 0.3, y: 0.3, width: 0.1, height: 0.05), source: .ax),
                    semantics: ElementSemantics(role: "AXRow", rawLabel: label)
                )
            }
        )

        coordinator.beginTestingSession()

        // Rapid double-click at (400, 300): t=1000 and t=1140 (<250ms, <6pt)
        coordinator.submitTestingPointerAction(
            RawPointerAction(downTimestampMs: 1000, upTimestampMs: 1030, downPointPt: CGPoint(x: 400, y: 300), upPointPt: CGPoint(x: 400, y: 300)),
            preFrame: preFrame
        )
        coordinator.submitTestingPointerAction(
            RawPointerAction(downTimestampMs: 1140, upTimestampMs: 1170, downPointPt: CGPoint(x: 402, y: 301), upPointPt: CGPoint(x: 402, y: 301)),
            preFrame: preFrame
        )
        // Distinct later click at t=2000
        coordinator.submitTestingPointerAction(
            RawPointerAction(downTimestampMs: 2000, upTimestampMs: 2040, downPointPt: CGPoint(x: 820, y: 520), upPointPt: CGPoint(x: 820, y: 520)),
            preFrame: preFrame
        )

        let finalSteps = await coordinator.stopRecording()

        XCTAssertEqual(finalSteps.count, 2, "First two clicks must merge into a single doubleClick despite out-of-order completion")
        XCTAssertEqual(finalSteps[0].gesture, .doubleClick)
        XCTAssertEqual(finalSteps[0].semantics.rawLabel, "打开项目")
        XCTAssertEqual(finalSteps[1].gesture, .click)
        XCTAssertEqual(finalSteps[1].semantics.rawLabel, "发布上线")
        XCTAssertLessThan(finalSteps[0].timestampMs, finalSteps[1].timestampMs)
    }

    @MainActor
    func testCoordinatorIgnoresClicksInsideOwnWindow() async {
        let displayFrame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let ownHudBounds = CGRect(x: 460, y: 710, width: 360, height: 70)
        let preFrame = TimestampedFrame(
            timestampMs: 1000,
            image: makeTestImage(width: 64, height: 40),
            displayID: 1,
            displayFramePt: displayFrame,
            scaleFactor: 2.0
        )

        let coordinator = CaptureSessionCoordinator(
            ownWindowHitTester: { pt in ownHudBounds.contains(pt) },
            stepProcessor: { action, frame, _ in
                SOPStepEvent(
                    index: 1,
                    timestampMs: action.downTimestampMs,
                    gesture: .click,
                    frameSizePx: frame.frameSizePx,
                    scaleFactor: frame.scaleFactor,
                    windowContext: WindowContext(appName: "Other", bundleId: "com.other.app", windowTitle: "", windowBoundsNorm: CGRect(x: 0, y: 0, width: 1, height: 1)),
                    pointerNorm: CoordinateNormalizer.normalizePoint(action.downPointPt, inDisplayFramePt: frame.displayFramePt),
                    targetRectNorm: NormalizedTargetRect(rect: CGRect(x: 0.2, y: 0.2, width: 0.1, height: 0.05), source: .ax),
                    semantics: ElementSemantics(role: "AXButton", rawLabel: "真实按钮")
                )
            }
        )

        coordinator.beginTestingSession()

        // Click inside own HUD -> must be ignored.
        coordinator.submitTestingPointerAction(
            RawPointerAction(downTimestampMs: 1000, upTimestampMs: 1020, downPointPt: CGPoint(x: 600, y: 740), upPointPt: CGPoint(x: 600, y: 740)),
            preFrame: preFrame
        )
        // Click outside own HUD -> must be captured.
        coordinator.submitTestingPointerAction(
            RawPointerAction(downTimestampMs: 1500, upTimestampMs: 1520, downPointPt: CGPoint(x: 200, y: 200), upPointPt: CGPoint(x: 200, y: 200)),
            preFrame: preFrame
        )

        let steps = await coordinator.stopRecording()
        XCTAssertEqual(steps.count, 1)
        XCTAssertEqual(steps[0].timestampMs, 1500)
    }

    func testCopyGeneratorDeterministicChineseTitlesAndShortcuts() {
        XCTAssertEqual(
            CopyGenerator.generateTitle(gesture: .click, role: "AXButton", rawLabel: "导出", index: 1),
            "点击「导出」按钮"
        )
        XCTAssertEqual(
            CopyGenerator.generateTitle(gesture: .click, role: "AXTextField", rawLabel: "API Key", index: 2),
            "输入「API Key」"
        )
        XCTAssertEqual(
            CopyGenerator.generateTitle(gesture: .doubleClick, role: "AXMenuItem", rawLabel: "高清长图", index: 3),
            "双击「高清长图」菜单项"
        )
        XCTAssertEqual(
            CopyGenerator.generateTitle(gesture: .click, role: "", rawLabel: "", index: 4),
            "点击第 4 步位置"
        )
        XCTAssertEqual(
            CopyGenerator.generateTitle(gesture: .click, role: "AXSecureTextField", rawLabel: "登录密码", index: 2, isSecureField: true),
            "输入「登录密码」"
        )
        XCTAssertEqual(CopyGenerator.formatShortcutCapsule(["⌘", "S"]), "⌘ + S")
        XCTAssertEqual(CopyGenerator.formatStepCounter(index: 1, total: 4), "01 / 04")
    }
}

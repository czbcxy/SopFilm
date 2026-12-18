import CoreGraphics
import FramingCore
import XCTest

final class FramingEngineTests: XCTestCase {

    private let frameSizePt = CGSize(width: 1440, height: 900)
    private let frameSizePx = CGSize(width: 2880, height: 1800)
    private let scale: CGFloat = 2.0

    private func makeEvent(
        windowPt: CGRect,
        targetPt: CGRect,
        pointerPt: CGPoint? = nil,
        siblingsPt: [CGRect] = [],
        gesture: StepGesture = .click,
        timestampMs: Int64 = 1000,
        source: TargetRectSource = .ax,
        role: String = "AXButton",
        label: String = "确定"
    ) -> SOPStepEvent {
        let p = pointerPt ?? CGPoint(x: targetPt.midX, y: targetPt.midY)
        return SOPStepEvent(
            index: 1,
            timestampMs: timestampMs,
            gesture: gesture,
            frameSizePx: frameSizePx,
            scaleFactor: scale,
            windowContext: WindowContext(
                appName: "TestApp",
                bundleId: "com.test.app",
                windowTitle: "Main",
                windowBoundsNorm: CoordinateNormalizer.normalizeLogicalRect(windowPt, frameSizePt: frameSizePt)
            ),
            pointerNorm: CoordinateNormalizer.normalizePoint(p, inDisplayFramePt: CGRect(origin: .zero, size: frameSizePt)),
            targetRectNorm: NormalizedTargetRect(
                rect: CoordinateNormalizer.normalizeLogicalRect(targetPt, frameSizePt: frameSizePt),
                source: source
            ),
            siblingRectsNorm: siblingsPt.map {
                CoordinateNormalizer.normalizeLogicalRect($0, frameSizePt: frameSizePt)
            },
            semantics: ElementSemantics(role: role, rawLabel: label)
        )
    }

    func testMaxZoomInvariantNeverExceeds1_6x() {
        let win = CGRect(x: 100, y: 50, width: 1200, height: 800)
        // Tiny 16x16 icon button — must not zoom past 1.6x (crop width >= 450pt).
        let tinyTarget = CGRect(x: 640, y: 400, width: 16, height: 16)
        let event = makeEvent(windowPt: win, targetPt: tinyTarget)

        for ratio in FilmAspectRatio.allCases {
            let result = FramingEngine.computeFraming(for: event, aspectRatio: ratio)
            XCTAssertLessThanOrEqual(result.zoomFactor, 1.6001, "Zoom must be capped at 1.6x for \(ratio)")
            XCTAssertGreaterThanOrEqual(result.cropRectPt.width, 449.9, "Min crop width must be >= 450pt")
            XCTAssertFalse(result.needsBackdropLetterbox)
        }
    }

    func testSmallSourceWindowPreservesFullWindowWithBackdropLetterbox() {
        // Source window smaller than 450pt minimum crop width.
        let smallWin = CGRect(x: 400, y: 260, width: 320, height: 220)
        let btn = CGRect(x: 520, y: 360, width: 80, height: 30)
        let event = makeEvent(windowPt: smallWin, targetPt: btn)

        let result = FramingEngine.computeFraming(for: event, aspectRatio: .ratio16x10)
        XCTAssertTrue(result.needsBackdropLetterbox)
        XCTAssertLessThanOrEqual(result.zoomFactor, 1.6001)
        XCTAssertEqual(result.cropRectPt.width, smallWin.width, accuracy: 0.5)
        XCTAssertEqual(result.cropRectPt.height, smallWin.height, accuracy: 0.5)
        XCTAssertNil(result.minimap, "Small letterboxed window should not show redundant minimap")
    }

    func testEdgeClampingAnd32ptClearance() {
        let win = CGRect(x: 100, y: 60, width: 1200, height: 780)
        // Button placed 40pt from right edge (not hugging outer edge < 16pt): must stay >= 32pt inside crop.
        let interiorEdgeTarget = CGRect(x: win.maxX - 140, y: win.minY + 42, width: 100, height: 32)
        let event = makeEvent(windowPt: win, targetPt: interiorEdgeTarget)
        let result = FramingEngine.computeFraming(for: event, aspectRatio: .ratio16x10)

        XCTAssertGreaterThanOrEqual(result.cropRectPt.minX, win.minX - 0.5)
        XCTAssertLessThanOrEqual(result.cropRectPt.maxX, win.maxX + 0.5)
        XCTAssertGreaterThanOrEqual(result.cropRectPt.maxX - interiorEdgeTarget.maxX, 31.5)
        XCTAssertGreaterThanOrEqual(interiorEdgeTarget.minY - result.cropRectPt.minY, 31.5)

        // Button hugging outer right edge (<16pt): crop clamps cleanly to outer window border.
        let huggingTarget = CGRect(x: win.maxX - 90, y: win.maxY - 40, width: 82, height: 32)
        let hugEvent = makeEvent(windowPt: win, targetPt: huggingTarget)
        let hugResult = FramingEngine.computeFraming(for: hugEvent, aspectRatio: .ratio16x10)
        XCTAssertEqual(hugResult.cropRectPt.maxX, win.maxX, accuracy: 0.5)
        XCTAssertEqual(hugResult.cropRectPt.maxY, win.maxY, accuracy: 0.5)
    }

    func testSiblingAntiBisectionSnapsWithin20pt() {
        let win = CGRect(x: 100, y: 60, width: 1200, height: 780)
        let target = CGRect(x: 660, y: 400, width: 80, height: 32)

        // Compute baseline crop without siblings so we can place a sibling squarely across its right edge.
        let baseline = FramingEngine.computeFraming(
            for: makeEvent(windowPt: win, targetPt: target),
            aspectRatio: .ratio16x10
        )

        // Place a 20pt wide sibling straddling the baseline right crop edge (10pt inside, 10pt outside).
        let straddlingSibling = CGRect(
            x: baseline.cropRectPt.maxX - 10,
            y: target.minY,
            width: 20,
            height: 32
        )
        XCTAssertEqual(
            FramingEngine.countBisectedSiblings(cropRect: baseline.cropRectPt, siblings: [straddlingSibling]),
            1,
            "Sanity check: baseline crop should bisect the placed sibling"
        )

        let adjusted = FramingEngine.computeFraming(
            for: makeEvent(windowPt: win, targetPt: target, siblingsPt: [straddlingSibling]),
            aspectRatio: .ratio16x10
        )

        XCTAssertEqual(adjusted.bisectedSiblingCount, 0, "Anti-bisection should snap crop edge off the sibling")
        XCTAssertLessThanOrEqual(abs(adjusted.cropRectPt.minX - baseline.cropRectPt.minX), 20.5)
    }

    func testMinimapActivationAndFourCornerAvoidance() {
        let win = CGRect(x: 60, y: 40, width: 1300, height: 820)

        // Focus near top-left -> farthest corner must be bottomRight (highest priority & farthest).
        let tlTarget = CGRect(x: 120, y: 90, width: 90, height: 32)
        let tlRes = FramingEngine.computeFraming(for: makeEvent(windowPt: win, targetPt: tlTarget), aspectRatio: .ratio16x10)
        XCTAssertNotNil(tlRes.minimap, "cropArea / windowArea < 0.45 must enable radar minimap")
        XCTAssertEqual(tlRes.minimap?.corner, .bottomRight)
        XCTAssertEqual(tlRes.minimap?.rectInViewportPt.width ?? 0, 720 * 0.22, accuracy: 0.5)

        // Focus near bottom-right -> farthest corner must be topLeft.
        let brTarget = CGRect(x: 1210, y: 780, width: 90, height: 32)
        let brRes = FramingEngine.computeFraming(for: makeEvent(windowPt: win, targetPt: brTarget), aspectRatio: .ratio16x10)
        XCTAssertEqual(brRes.minimap?.corner, .topLeft)

        // Focus near bottom-left -> farthest corner must be topRight.
        let blTarget = CGRect(x: 110, y: 780, width: 90, height: 32)
        let blRes = FramingEngine.computeFraming(for: makeEvent(windowPt: win, targetPt: blTarget), aspectRatio: .ratio16x10)
        XCTAssertEqual(blRes.minimap?.corner, .topRight)

        // Focus near top-right -> farthest corner must be bottomLeft.
        let trTarget = CGRect(x: 1210, y: 90, width: 90, height: 32)
        let trRes = FramingEngine.computeFraming(for: makeEvent(windowPt: win, targetPt: trTarget), aspectRatio: .ratio16x10)
        XCTAssertEqual(trRes.minimap?.corner, .bottomLeft)

        // Center focus (symmetric distances) -> tie-break priority bottomRight > bottomLeft > topRight > topLeft.
        let centerTarget = CGRect(x: 665, y: 430, width: 90, height: 32)
        let centerRes = FramingEngine.computeFraming(for: makeEvent(windowPt: win, targetPt: centerTarget), aspectRatio: .ratio16x10)
        XCTAssertEqual(centerRes.minimap?.corner, .bottomRight)
    }

    func testGestureConsolidationDoubleClickDragAndActivationNoise() {
        // Drag classification (> 12pt and > 180ms)
        let dragAction = RawPointerAction(
            downTimestampMs: 1000,
            upTimestampMs: 1320,
            downPointPt: CGPoint(x: 200, y: 200),
            upPointPt: CGPoint(x: 340, y: 240)
        )
        XCTAssertEqual(GestureConsolidator.classifyAction(dragAction), .drag)

        // Fast short click is NOT drag
        let quickAction = RawPointerAction(
            downTimestampMs: 1000,
            upTimestampMs: 1080,
            downPointPt: CGPoint(x: 200, y: 200),
            upPointPt: CGPoint(x: 202, y: 201)
        )
        XCTAssertEqual(GestureConsolidator.classifyAction(quickAction), .click)

        // Double-click merge (< 250ms & < 6pt)
        let win = CGRect(x: 100, y: 60, width: 1000, height: 700)
        let target = CGRect(x: 400, y: 300, width: 120, height: 34)
        let click1 = makeEvent(windowPt: win, targetPt: target, pointerPt: CGPoint(x: 450, y: 315), timestampMs: 1000)
        let click2 = makeEvent(windowPt: win, targetPt: target, pointerPt: CGPoint(x: 452, y: 316), timestampMs: 1180)
        let merged = GestureConsolidator.appendAndConsolidate(existing: [click1], incoming: click2)
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].gesture, .doubleClick)

        // Window-activation noise folding (< 500ms empty background click followed by real AX button click)
        let emptyClick = makeEvent(
            windowPt: win,
            targetPt: CGRect(x: 200, y: 200, width: 112, height: 112),
            pointerPt: CGPoint(x: 256, y: 256),
            timestampMs: 2000,
            source: .pointFallback,
            role: "",
            label: ""
        )
        let realButtonClick = makeEvent(
            windowPt: win,
            targetPt: target,
            pointerPt: CGPoint(x: 450, y: 315),
            timestampMs: 2350,
            source: .ax,
            role: "AXButton",
            label: "导出"
        )
        let folded = GestureConsolidator.appendAndConsolidate(
            existing: [emptyClick],
            incoming: realButtonClick,
            collapseActivationNoise: true
        )
        XCTAssertEqual(folded.count, 1)
        XCTAssertEqual(folded[0].semantics.rawLabel, "导出")
        XCTAssertEqual(folded[0].index, 1)
    }

    func testSobelFallbackDetectsSyntheticClosedButtonAndFallsBackOnBlankImage() {
        // 1. Render a 600x400 image with a sharp dark-bordered button at (240, 180, 120, 40).
        let size = CGSize(width: 600, height: 400)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: Int(size.width) * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(CGColor(red: 0.96, green: 0.96, blue: 0.96, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))

        let buttonRect = CGRect(x: 240, y: 180, width: 120, height: 40)
        ctx.setFillColor(CGColor(red: 0.12, green: 0.35, blue: 0.88, alpha: 1))
        ctx.fill(buttonRect)
        ctx.setStrokeColor(CGColor(red: 0.05, green: 0.10, blue: 0.25, alpha: 1))
        ctx.setLineWidth(2)
        ctx.stroke(buttonRect)

        let btnImage = ctx.makeImage()!
        let clickNorm = CGPoint(x: buttonRect.midX / size.width, y: buttonRect.midY / size.height)

        let detected = SobelFallbackDetector.detectTargetRect(
            in: btnImage,
            pointerNorm: clickNorm,
            frameSizePx: size,
            scaleFactor: 1.0
        )
        XCTAssertEqual(detected.source, .cvFallback)
        let detectedPt = CoordinateNormalizer.denormalizeRectToLogical(detected.rect, frameSizePx: size, scaleFactor: 1.0)
        XCTAssertTrue(detectedPt.contains(CGPoint(x: buttonRect.midX, y: buttonRect.midY)))
        XCTAssertEqual(detectedPt.width, buttonRect.width, accuracy: 8.0)
        XCTAssertEqual(detectedPt.height, buttonRect.height, accuracy: 8.0)

        // 2. Flat uniform image must gracefully fall back to 56pt-radius `.pointFallback`.
        let blankCtx = CGContext(
            data: nil,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: Int(size.width) * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        blankCtx.setFillColor(CGColor(red: 0.9, green: 0.9, blue: 0.9, alpha: 1))
        blankCtx.fill(CGRect(origin: .zero, size: size))
        let blankImg = blankCtx.makeImage()!

        let fallback = SobelFallbackDetector.detectTargetRect(
            in: blankImg,
            pointerNorm: CGPoint(x: 0.5, y: 0.5),
            frameSizePx: size,
            scaleFactor: 1.0
        )
        XCTAssertEqual(fallback.source, .pointFallback)
        let fallbackPt = CoordinateNormalizer.denormalizeRectToLogical(fallback.rect, frameSizePx: size, scaleFactor: 1.0)
        XCTAssertEqual(fallbackPt.width, 112.0, accuracy: 2.0)
        XCTAssertEqual(fallbackPt.height, 112.0, accuracy: 2.0)
    }

    func testSobelFallbackDetectsClosedButtonAtRetina2xScaleFactor() {
        let logicalSize = CGSize(width: 600, height: 400)
        let retinaScale: CGFloat = 2.0
        let pxSize = CGSize(width: logicalSize.width * retinaScale, height: logicalSize.height * retinaScale)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        let ctx = CGContext(
            data: nil,
            width: Int(pxSize.width),
            height: Int(pxSize.height),
            bitsPerComponent: 8,
            bytesPerRow: Int(pxSize.width) * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.translateBy(x: 0, y: pxSize.height)
        ctx.scaleBy(x: retinaScale, y: -retinaScale)
        ctx.setFillColor(CGColor(red: 0.96, green: 0.96, blue: 0.96, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: logicalSize))

        let buttonRectPt = CGRect(x: 230, y: 170, width: 140, height: 44)
        ctx.setFillColor(CGColor(red: 0.14, green: 0.42, blue: 0.90, alpha: 1))
        ctx.fill(buttonRectPt)
        ctx.setStrokeColor(CGColor(red: 0.05, green: 0.10, blue: 0.25, alpha: 1))
        ctx.setLineWidth(2)
        ctx.stroke(buttonRectPt)

        let retinaImg = ctx.makeImage()!
        let clickNorm = CGPoint(x: buttonRectPt.midX / logicalSize.width, y: buttonRectPt.midY / logicalSize.height)

        let detected = SobelFallbackDetector.detectTargetRect(
            in: retinaImg,
            pointerNorm: clickNorm,
            frameSizePx: pxSize,
            scaleFactor: retinaScale
        )
        XCTAssertEqual(detected.source, .cvFallback)
        let detectedPt = CoordinateNormalizer.denormalizeRectToLogical(
            detected.rect,
            frameSizePx: pxSize,
            scaleFactor: retinaScale
        )
        XCTAssertTrue(detectedPt.contains(CGPoint(x: buttonRectPt.midX, y: buttonRectPt.midY)))
        XCTAssertEqual(detectedPt.width, buttonRectPt.width, accuracy: 8.0)
        XCTAssertEqual(detectedPt.height, buttonRectPt.height, accuracy: 8.0)
    }

    func testGestureConsolidatorEdgeCasesRightClickNoCollapseAndOutOfOrder() {
        let win = CGRect(x: 100, y: 60, width: 1000, height: 700)
        let target = CGRect(x: 400, y: 300, width: 120, height: 34)

        // 1. Right-clicks within <250ms & <6pt must NEVER merge into doubleClick.
        let r1 = makeEvent(windowPt: win, targetPt: target, pointerPt: CGPoint(x: 450, y: 315), gesture: .rightClick, timestampMs: 1000)
        let r2 = makeEvent(windowPt: win, targetPt: target, pointerPt: CGPoint(x: 451, y: 315), gesture: .rightClick, timestampMs: 1120)
        let rightResult = GestureConsolidator.consolidate(steps: [r1, r2])
        XCTAssertEqual(rightResult.count, 2)
        XCTAssertEqual(rightResult[0].gesture, .rightClick)
        XCTAssertEqual(rightResult[1].gesture, .rightClick)

        // 2. `collapseActivationNoise = false` preserves the activating click and flags `isActivationNoise = true`.
        let emptyClick = makeEvent(
            windowPt: win,
            targetPt: CGRect(x: 200, y: 200, width: 112, height: 112),
            pointerPt: CGPoint(x: 256, y: 256),
            timestampMs: 2000,
            source: .pointFallback,
            role: "",
            label: ""
        )
        let realClick = makeEvent(
            windowPt: win,
            targetPt: target,
            pointerPt: CGPoint(x: 450, y: 315),
            timestampMs: 2300,
            source: .ax,
            role: "AXButton",
            label: "保存"
        )
        let preserved = GestureConsolidator.consolidate(steps: [emptyClick, realClick], collapseActivationNoise: false)
        XCTAssertEqual(preserved.count, 2)
        XCTAssertTrue(preserved[0].isActivationNoise)
        XCTAssertFalse(preserved[1].isActivationNoise)

        // 3. Out-of-order input array sorts chronologically and merges double-click cleanly.
        let c1 = makeEvent(windowPt: win, targetPt: target, pointerPt: CGPoint(x: 450, y: 315), timestampMs: 3000, label: "条目")
        let c2 = makeEvent(windowPt: win, targetPt: target, pointerPt: CGPoint(x: 452, y: 316), timestampMs: 3150, label: "条目")
        let c3 = makeEvent(windowPt: win, targetPt: target, pointerPt: CGPoint(x: 600, y: 400), timestampMs: 4000, label: "下一步")
        let ordered = GestureConsolidator.consolidate(steps: [c3, c2, c1])
        XCTAssertEqual(ordered.count, 2)
        XCTAssertEqual(ordered[0].gesture, .doubleClick)
        XCTAssertEqual(ordered[0].semantics.rawLabel, "条目")
        XCTAssertEqual(ordered[1].semantics.rawLabel, "下一步")
    }

    func testFullScreenViewModeDisablesMinimapAndPreservesWindowBounds() {
        let win = CGRect(x: 40, y: 40, width: 1200, height: 750)
        let target = CGRect(x: 920, y: 120, width: 140, height: 38)
        let event = makeEvent(
            windowPt: win,
            targetPt: target,
            pointerPt: CGPoint(x: 990, y: 139),
            source: .ax,
            role: "AXButton",
            label: "新建"
        )

        let fullByArg = FramingEngine.computeFraming(for: event, aspectRatio: .ratio16x10, viewMode: .full)
        XCTAssertEqual(fullByArg.viewMode, .full)
        XCTAssertNil(fullByArg.minimap)
        XCTAssertEqual(fullByArg.cropRectPt, fullByArg.windowRectPt)
        XCTAssertGreaterThan(fullByArg.targetRectInViewportPt.width, 0)

        var stepOverride = event
        stepOverride.viewModeOverride = .full
        let fullByStep = FramingEngine.computeFraming(for: stepOverride, aspectRatio: .ratio4x3)
        XCTAssertEqual(fullByStep.viewMode, .full)
        XCTAssertNil(fullByStep.minimap)
        XCTAssertTrue(fullByStep.needsBackdropLetterbox)
    }
}

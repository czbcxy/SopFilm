import CoreGraphics
import FramingCore
import XCTest

final class CoordinateNormalizerTests: XCTestCase {

    /// Validates multi-display DPI (Retina 2x, 1x external) and negative-coordinate secondary displays
    /// have round-trip pixel error strictly `< 2px`.
    func testRetina2xPrimaryDisplayAccuracy() {
        let displayFramePt = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let scale: CGFloat = 2.0
        let frameSizePx = CGSize(width: 2880, height: 1800)

        let globalClickPt = CGPoint(x: 1123.5, y: 642.25)
        let normPt = CoordinateNormalizer.normalizePoint(globalClickPt, inDisplayFramePt: displayFramePt)

        XCTAssertGreaterThanOrEqual(normPt.x, 0)
        XCTAssertLessThanOrEqual(normPt.x, 1)
        XCTAssertGreaterThanOrEqual(normPt.y, 0)
        XCTAssertLessThanOrEqual(normPt.y, 1)

        let reconstructedPx = CoordinateNormalizer.denormalizePointToPixels(normPt, frameSizePx: frameSizePx)
        let expectedPx = CGPoint(x: globalClickPt.x * scale, y: globalClickPt.y * scale)

        let pixelError = hypot(reconstructedPx.x - expectedPx.x, reconstructedPx.y - expectedPx.y)
        XCTAssertLessThan(pixelError, 2.0, "Retina 2x pixel error must be < 2px")
    }

    func testExternal1xDisplayAndNegativeOriginSecondaryDisplays() {
        // Case A: 1x external monitor mounted to the LEFT of primary display (negative X, negative Y offset).
        let leftDisplayPt = CGRect(x: -1920, y: -120, width: 1920, height: 1080)
        let leftScale: CGFloat = 1.0
        let leftFramePx = CGSize(width: 1920, height: 1080)

        let leftClickPt = CGPoint(x: -412.5, y: 318.0)
        let leftNorm = CoordinateNormalizer.normalizePoint(leftClickPt, inDisplayFramePt: leftDisplayPt)
        let leftReconPx = CoordinateNormalizer.denormalizePointToPixels(leftNorm, frameSizePx: leftFramePx)
        let leftExpectedPx = CGPoint(
            x: (leftClickPt.x - leftDisplayPt.minX) * leftScale,
            y: (leftClickPt.y - leftDisplayPt.minY) * leftScale
        )
        XCTAssertLessThan(hypot(leftReconPx.x - leftExpectedPx.x, leftReconPx.y - leftExpectedPx.y), 2.0)

        // Round-trip back to global Quartz coordinates.
        let leftGlobalBack = CoordinateNormalizer.denormalizePointToGlobalQuartz(leftNorm, inDisplayFramePt: leftDisplayPt)
        XCTAssertLessThan(hypot(leftGlobalBack.x - leftClickPt.x, leftGlobalBack.y - leftClickPt.y), 0.01)

        // Case B: Retina 2x secondary display mounted ABOVE primary display (negative Y).
        let topDisplayPt = CGRect(x: -200, y: -1080, width: 1920, height: 1080)
        let topScale: CGFloat = 2.0
        let topFramePx = CGSize(width: 3840, height: 2160)

        let globalButtonRectPt = CGRect(x: 120, y: -620, width: 148, height: 36)
        let normRect = CoordinateNormalizer.normalizeRect(globalButtonRectPt, inDisplayFramePt: topDisplayPt)
        let reconRectPx = CoordinateNormalizer.denormalizeRectToPixels(normRect, frameSizePx: topFramePx)

        let expectedRectPx = CGRect(
            x: (globalButtonRectPt.minX - topDisplayPt.minX) * topScale,
            y: (globalButtonRectPt.minY - topDisplayPt.minY) * topScale,
            width: globalButtonRectPt.width * topScale,
            height: globalButtonRectPt.height * topScale
        )

        XCTAssertLessThan(abs(reconRectPx.minX - expectedRectPx.minX), 2.0)
        XCTAssertLessThan(abs(reconRectPx.minY - expectedRectPx.minY), 2.0)
        XCTAssertLessThan(abs(reconRectPx.width - expectedRectPx.width), 2.0)
        XCTAssertLessThan(abs(reconRectPx.height - expectedRectPx.height), 2.0)
    }

    func testVisionBottomLeftToTopLeftConversion() {
        // Vision rect at top-left of image has y near 0.9, height 0.05 -> top-left minY should be 0.05.
        let visionBox = CGRect(x: 0.25, y: 0.90, width: 0.30, height: 0.05)
        let topLeft = CoordinateNormalizer.visionBottomLeftToTopLeft(visionBox)
        XCTAssertEqual(topLeft.minX, 0.25, accuracy: 0.0001)
        XCTAssertEqual(topLeft.minY, 0.05, accuracy: 0.0001)
        XCTAssertEqual(topLeft.width, 0.30, accuracy: 0.0001)
        XCTAssertEqual(topLeft.height, 0.05, accuracy: 0.0001)
    }
}

import CoreGraphics
import Foundation

/// Deterministic coordinate transforms between macOS global Quartz display space
/// (top-left origin on primary display, logical points, supporting negative coordinates on
/// left/above secondary displays and heterogeneous 1x/2x DPI displays) and `[0, 1]`
/// normalized coordinates relative to a captured display's `framePre` top-left corner.
public enum CoordinateNormalizer {

    /// Normalizes a global Quartz point (top-left origin, points) into `[0, 1]` relative to `displayFramePt`.
    public static func normalizePoint(
        _ globalPointPt: CGPoint,
        inDisplayFramePt displayFramePt: CGRect,
        clampToUnit: Bool = true
    ) -> CGPoint {
        guard displayFramePt.width > 0, displayFramePt.height > 0 else {
            return .zero
        }
        let nx = (globalPointPt.x - displayFramePt.minX) / displayFramePt.width
        let ny = (globalPointPt.y - displayFramePt.minY) / displayFramePt.height
        if clampToUnit {
            return CGPoint(
                x: min(max(nx, 0.0), 1.0),
                y: min(max(ny, 0.0), 1.0)
            )
        }
        return CGPoint(x: nx, y: ny)
    }

    /// Normalizes a global Quartz rectangle (top-left origin, points) into `[0, 1]` relative to `displayFramePt`.
    public static func normalizeRect(
        _ globalRectPt: CGRect,
        inDisplayFramePt displayFramePt: CGRect,
        clampToUnit: Bool = true
    ) -> CGRect {
        guard displayFramePt.width > 0, displayFramePt.height > 0 else {
            return .zero
        }
        let standardized = globalRectPt.standardized
        var minX = (standardized.minX - displayFramePt.minX) / displayFramePt.width
        var minY = (standardized.minY - displayFramePt.minY) / displayFramePt.height
        var maxX = (standardized.maxX - displayFramePt.minX) / displayFramePt.width
        var maxY = (standardized.maxY - displayFramePt.minY) / displayFramePt.height

        if clampToUnit {
            minX = min(max(minX, 0.0), 1.0)
            minY = min(max(minY, 0.0), 1.0)
            maxX = min(max(maxX, 0.0), 1.0)
            maxY = min(max(maxY, 0.0), 1.0)
        }

        return CGRect(
            x: minX,
            y: minY,
            width: max(0.0, maxX - minX),
            height: max(0.0, maxY - minY)
        )
    }

    /// Converts a `[0, 1]` normalized point back into pixel coordinates of `framePre`.
    public static func denormalizePointToPixels(
        _ normPoint: CGPoint,
        frameSizePx: CGSize
    ) -> CGPoint {
        CGPoint(
            x: normPoint.x * frameSizePx.width,
            y: normPoint.y * frameSizePx.height
        )
    }

    /// Converts a `[0, 1]` normalized rectangle back into pixel coordinates of `framePre`.
    public static func denormalizeRectToPixels(
        _ normRect: CGRect,
        frameSizePx: CGSize
    ) -> CGRect {
        CGRect(
            x: normRect.minX * frameSizePx.width,
            y: normRect.minY * frameSizePx.height,
            width: normRect.width * frameSizePx.width,
            height: normRect.height * frameSizePx.height
        )
    }

    /// Converts a `[0, 1]` normalized point into logical points of `framePre` (`frameSizePx / scaleFactor`).
    public static func denormalizePointToLogical(
        _ normPoint: CGPoint,
        frameSizePx: CGSize,
        scaleFactor: CGFloat
    ) -> CGPoint {
        let scale = max(scaleFactor, 1.0)
        return CGPoint(
            x: normPoint.x * (frameSizePx.width / scale),
            y: normPoint.y * (frameSizePx.height / scale)
        )
    }

    /// Converts a `[0, 1]` normalized rectangle into logical points of `framePre` (`frameSizePx / scaleFactor`).
    public static func denormalizeRectToLogical(
        _ normRect: CGRect,
        frameSizePx: CGSize,
        scaleFactor: CGFloat
    ) -> CGRect {
        let scale = max(scaleFactor, 1.0)
        let logicalW = frameSizePx.width / scale
        let logicalH = frameSizePx.height / scale
        return CGRect(
            x: normRect.minX * logicalW,
            y: normRect.minY * logicalH,
            width: normRect.width * logicalW,
            height: normRect.height * logicalH
        )
    }

    /// Converts a logical-point rectangle inside `framePre` back to `[0, 1]` normalized coordinates.
    public static func normalizeLogicalRect(
        _ logicalRectPt: CGRect,
        frameSizePt: CGSize,
        clampToUnit: Bool = true
    ) -> CGRect {
        normalizeRect(
            logicalRectPt,
            inDisplayFramePt: CGRect(origin: .zero, size: frameSizePt),
            clampToUnit: clampToUnit
        )
    }

    /// Converts a Vision bottom-left normalized bounding box into top-left `[0, 1]` coordinates.
    public static func visionBottomLeftToTopLeft(_ visionRect: CGRect) -> CGRect {
        let clampedMinX = min(max(visionRect.minX, 0.0), 1.0)
        let clampedMaxX = min(max(visionRect.maxX, 0.0), 1.0)
        let topLeftMinY = min(max(1.0 - visionRect.maxY, 0.0), 1.0)
        let topLeftMaxY = min(max(1.0 - visionRect.minY, 0.0), 1.0)
        return CGRect(
            x: clampedMinX,
            y: topLeftMinY,
            width: max(0.0, clampedMaxX - clampedMinX),
            height: max(0.0, topLeftMaxY - topLeftMinY)
        )
    }

    /// Converts an AppKit bottom-left screen rectangle (where primary display bottom-left is `(0, 0)`)
    /// into Quartz top-left global display coordinates (where primary display top-left is `(0, 0)`).
    public static func appKitRectToQuartz(
        _ appKitRect: CGRect,
        primaryDisplayHeightPt: CGFloat
    ) -> CGRect {
        CGRect(
            x: appKitRect.minX,
            y: primaryDisplayHeightPt - appKitRect.maxY,
            width: appKitRect.width,
            height: appKitRect.height
        )
    }

    /// Converts a normalized `[0, 1]` point back to global Quartz coordinates on a given display.
    public static func denormalizePointToGlobalQuartz(
        _ normPoint: CGPoint,
        inDisplayFramePt displayFramePt: CGRect
    ) -> CGPoint {
        CGPoint(
            x: displayFramePt.minX + normPoint.x * displayFramePt.width,
            y: displayFramePt.minY + normPoint.y * displayFramePt.height
        )
    }
}

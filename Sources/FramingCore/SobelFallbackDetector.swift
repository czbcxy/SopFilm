import CoreGraphics
import Foundation

/// Deterministic Sobel edge-gradient closed-rectangle fallback detector (Tier 3 target acquisition).
/// Operates purely on `CGImage` pixels within a `320×160pt` ROI around the click point.
/// Falls back to a `56pt`-radius (`112×112pt`) standard focus box if no clear closed control exists.
public enum SobelFallbackDetector {

    public static let roiWidthPt: CGFloat = 320.0
    public static let roiHeightPt: CGFloat = 160.0
    public static let fallbackPointRadiusPt: CGFloat = 56.0

    /// Detects a closed control bounding box around `pointerNorm` in `framePre`, or returns
    /// a deterministic `56pt`-radius `.pointFallback` rectangle.
    public static func detectTargetRect(
        in image: CGImage?,
        pointerNorm: CGPoint,
        frameSizePx: CGSize,
        scaleFactor: CGFloat
    ) -> NormalizedTargetRect {
        let scale = max(scaleFactor, 1.0)
        let frameSizePt = CGSize(
            width: frameSizePx.width / scale,
            height: frameSizePx.height / scale
        )
        let pointerPt = CoordinateNormalizer.denormalizePointToLogical(
            pointerNorm,
            frameSizePx: frameSizePx,
            scaleFactor: scale
        )

        if let image,
           let detectedPt = findClosedBoxWithSobel(
               in: image,
               pointerPt: pointerPt,
               frameSizePt: frameSizePt,
               scale: scale
           )
        {
            let normRect = CoordinateNormalizer.normalizeLogicalRect(
                detectedPt,
                frameSizePt: frameSizePt,
                clampToUnit: true
            )
            return NormalizedTargetRect(rect: normRect, source: .cvFallback)
        }

        // Standard 56pt radius fallback focus box.
        let radius = fallbackPointRadiusPt
        let fallbackPt = CGRect(
            x: max(0, pointerPt.x - radius),
            y: max(0, pointerPt.y - radius),
            width: min(radius * 2, frameSizePt.width),
            height: min(radius * 2, frameSizePt.height)
        ).intersection(CGRect(origin: .zero, size: frameSizePt))

        let normRect = CoordinateNormalizer.normalizeLogicalRect(
            fallbackPt,
            frameSizePt: frameSizePt,
            clampToUnit: true
        )
        return NormalizedTargetRect(rect: normRect, source: .pointFallback)
    }

    private static func findClosedBoxWithSobel(
        in image: CGImage,
        pointerPt: CGPoint,
        frameSizePt: CGSize,
        scale: CGFloat
    ) -> CGRect? {
        let fullPt = CGRect(origin: .zero, size: frameSizePt)
        let roiPt = CGRect(
            x: pointerPt.x - roiWidthPt * 0.5,
            y: pointerPt.y - roiHeightPt * 0.5,
            width: roiWidthPt,
            height: roiHeightPt
        ).intersection(fullPt)

        let w = Int(roiPt.width.rounded(.down))
        let h = Int(roiPt.height.rounded(.down))
        guard w >= 24, h >= 24 else { return nil }

        // Crop ROI from CGImage (pixel coordinates, top-left origin).
        let cropPx = CGRect(
            x: (roiPt.minX * scale).rounded(),
            y: (roiPt.minY * scale).rounded(),
            width: (roiPt.width * scale).rounded(),
            height: (roiPt.height * scale).rounded()
        ).intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))

        guard cropPx.width >= 16, cropPx.height >= 16,
              let cropped = image.cropping(to: cropPx)
        else {
            return nil
        }

        // Render ROI into 1x logical grayscale buffer (`w × h`) for deterministic <3ms Sobel scan.
        var gray = [UInt8](repeating: 0, count: w * h)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &gray,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .medium
        // Flip so buffer row 0 corresponds to top of ROI (matching top-left logical coordinates).
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Compute directional Sobel gradients gx (vertical edges) and gy (horizontal edges).
        var gxMag = [Float](repeating: 0, count: w * h)
        var gyMag = [Float](repeating: 0, count: w * h)

        for y in 1..<(h - 1) {
            let rowAbove = (y - 1) * w
            let row = y * w
            let rowBelow = (y + 1) * w
            for x in 1..<(w - 1) {
                let tl = Float(gray[rowAbove + x - 1])
                let tc = Float(gray[rowAbove + x])
                let tr = Float(gray[rowAbove + x + 1])
                let ml = Float(gray[row + x - 1])
                let mr = Float(gray[row + x + 1])
                let bl = Float(gray[rowBelow + x - 1])
                let bc = Float(gray[rowBelow + x])
                let br = Float(gray[rowBelow + x + 1])

                let gx = -tl + tr - 2 * ml + 2 * mr - bl + br
                let gy = -tl - 2 * tc - tr + bl + 2 * bc + br
                gxMag[row + x] = abs(gx)
                gyMag[row + x] = abs(gy)
            }
        }

        let cx = min(max(Int((pointerPt.x - roiPt.minX).rounded()), 4), w - 5)
        let cy = min(max(Int((pointerPt.y - roiPt.minY).rounded()), 4), h - 5)

        let edgeThreshold: Float = 48.0

        // Step 1: Raycast horizontally & vertically from click center within small band to find
        // nearest enclosing vertical (left/right) and horizontal (top/bottom) edges.
        guard let topY = findHorizontalEdge(gyMag: gyMag, w: w, h: h, cx: cx, startY: cy, step: -1, threshold: edgeThreshold),
              let bottomY = findHorizontalEdge(gyMag: gyMag, w: w, h: h, cx: cx, startY: cy, step: 1, threshold: edgeThreshold),
              bottomY - topY >= 14, bottomY - topY <= h - 4
        else {
            return nil
        }

        guard let leftX = findVerticalEdge(gxMag: gxMag, w: w, h: h, cy: cy, topY: topY, bottomY: bottomY, startX: cx, step: -1, threshold: edgeThreshold),
              let rightX = findVerticalEdge(gxMag: gxMag, w: w, h: h, cy: cy, topY: topY, bottomY: bottomY, startX: cx, step: 1, threshold: edgeThreshold),
              rightX - leftX >= 16, rightX - leftX <= w - 4
        else {
            return nil
        }

        // Step 2: Verify edge closure along all 4 sides of candidate rectangle.
        let closureRatio = verifyBoxClosure(
            gxMag: gxMag,
            gyMag: gyMag,
            w: w,
            left: leftX,
            right: rightX,
            top: topY,
            bottom: bottomY,
            threshold: edgeThreshold * 0.75
        )
        guard closureRatio >= 0.55 else {
            return nil
        }

        return CGRect(
            x: roiPt.minX + CGFloat(leftX),
            y: roiPt.minY + CGFloat(topY),
            width: CGFloat(rightX - leftX),
            height: CGFloat(bottomY - topY)
        )
    }

    private static func findHorizontalEdge(
        gyMag: [Float],
        w: Int,
        h: Int,
        cx: Int,
        startY: Int,
        step: Int,
        threshold: Float
    ) -> Int? {
        let bandHalf = min(14, max(6, w / 16))
        let xStart = max(1, cx - bandHalf)
        let xEnd = min(w - 2, cx + bandHalf)
        let bandWidth = Float(xEnd - xStart + 1)

        var y = startY + step * 5
        while y >= 1 && y <= h - 2 {
            var hits: Float = 0
            let row = y * w
            for x in xStart...xEnd {
                if gyMag[row + x] >= threshold {
                    hits += 1
                }
            }
            if hits / bandWidth >= 0.55 {
                return y
            }
            y += step
        }
        return nil
    }

    private static func findVerticalEdge(
        gxMag: [Float],
        w: Int,
        h: Int,
        cy: Int,
        topY: Int,
        bottomY: Int,
        startX: Int,
        step: Int,
        threshold: Float
    ) -> Int? {
        let yStart = max(1, topY + 2)
        let yEnd = min(h - 2, bottomY - 2)
        guard yEnd >= yStart else { return nil }
        let span = Float(yEnd - yStart + 1)

        var x = startX + step * 5
        while x >= 1 && x <= w - 2 {
            var hits: Float = 0
            for y in yStart...yEnd {
                if gxMag[y * w + x] >= threshold {
                    hits += 1
                }
            }
            if hits / span >= 0.55 {
                return x
            }
            x += step
        }
        return nil
    }

    private static func verifyBoxClosure(
        gxMag: [Float],
        gyMag: [Float],
        w: Int,
        left: Int,
        right: Int,
        top: Int,
        bottom: Int,
        threshold: Float
    ) -> Float {
        var totalSamples = 0
        var strongSamples = 0

        // Top & bottom edges
        for x in left...right {
            totalSamples += 2
            if gyMag[top * w + x] >= threshold { strongSamples += 1 }
            if gyMag[bottom * w + x] >= threshold { strongSamples += 1 }
        }
        // Left & right edges
        for y in top...bottom {
            totalSamples += 2
            if gxMag[y * w + left] >= threshold { strongSamples += 1 }
            if gxMag[y * w + right] >= threshold { strongSamples += 1 }
        }

        return totalSamples > 0 ? Float(strongSamples) / Float(totalSamples) : 0
    }
}

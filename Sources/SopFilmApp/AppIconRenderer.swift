import AppKit
import CoreGraphics
import Foundation

/// Renders the signature SopFilm app icon ("暗房胶片 + 聚光焦点环 + 光标") via CoreGraphics
/// and resolves the bundled `AppIcon.icns` when running inside `SopFilm.app`.
public enum AppIconRenderer {

    /// Loads `AppIcon.icns` from `Bundle.main` when running from `SopFilm.app`,
    /// falling back to a crisp CoreGraphics-rendered icon when launched via `swift run`.
    @MainActor
    public static func loadApplicationIcon() -> NSImage? {
        if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let bundled = NSImage(contentsOf: icnsURL)
        {
            return bundled
        }
        return makeNSImage(pixelSize: 512)
    }

    public static func makeNSImage(pixelSize: Int = 512) -> NSImage? {
        guard let cgImage = renderCGImage(pixelSize: pixelSize) else { return nil }
        let points = CGFloat(pixelSize) / 2.0
        return NSImage(cgImage: cgImage, size: NSSize(width: points, height: points))
    }

    /// Renders a square macOS icon image (`pixelSize × pixelSize`) following Apple's HIG icon grid
    /// (safe inset ~10%, continuous rounded squircle, darkroom filmstrip rails, amber spotlight ring, cursor).
    public static func renderCGImage(pixelSize: Int = 1024) -> CGImage? {
        let size = max(pixelSize, 16)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let s = CGFloat(size) / 1024.0
        ctx.scaleBy(x: s, y: s)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high

        // 1. macOS squircle icon body rect (HIG safe inset: 100px each side on 1024px canvas)
        let bodyRect = CGRect(x: 100, y: 100, width: 824, height: 824)
        let bodyRadius: CGFloat = 186
        let bodyPath = CGPath(roundedRect: bodyRect, cornerWidth: bodyRadius, cornerHeight: bodyRadius, transform: nil)

        // Outer soft drop shadow
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -18),
            blur: 34,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.36)
        )
        ctx.addPath(bodyPath)
        ctx.setFillColor(CGColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 1.0))
        ctx.fillPath()
        ctx.restoreGState()

        // Clip interior to squircle body
        ctx.saveGState()
        ctx.addPath(bodyPath)
        ctx.clip()

        // 2. Darkroom silver-gelatin obsidian linear gradient background
        if let bgGradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(red: 0.145, green: 0.176, blue: 0.235, alpha: 1.0), // #252D3C top-left
                CGColor(red: 0.086, green: 0.106, blue: 0.149, alpha: 1.0), // #161B26 center
                CGColor(red: 0.047, green: 0.059, blue: 0.086, alpha: 1.0)  // #0C0F16 bottom-right
            ] as CFArray,
            locations: [0.0, 0.52, 1.0]
        ) {
            ctx.drawLinearGradient(
                bgGradient,
                start: CGPoint(x: 180, y: 924),
                end: CGPoint(x: 860, y: 100),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        // Subtle warm ambient top-center darkroom sheen
        if let topSheen = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(red: 0.96, green: 0.68, blue: 0.22, alpha: 0.12),
                CGColor(red: 0.96, green: 0.68, blue: 0.22, alpha: 0.0)
            ] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawRadialGradient(
                topSheen,
                startCenter: CGPoint(x: 470, y: 780),
                startRadius: 20,
                endCenter: CGPoint(x: 470, y: 780),
                endRadius: 460,
                options: []
            )
        }

        // 3. 35mm Filmstrip sprocket rails (left & right dark tracks + 5 perforations each)
        ctx.setFillColor(CGColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 0.52))
        ctx.fill(CGRect(x: 100, y: 100, width: 108, height: 824))
        ctx.fill(CGRect(x: 816, y: 100, width: 108, height: 824))

        // Hairline metallic track separators
        ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.09))
        ctx.setLineWidth(2)
        ctx.move(to: CGPoint(x: 208, y: 100))
        ctx.addLine(to: CGPoint(x: 208, y: 924))
        ctx.move(to: CGPoint(x: 816, y: 100))
        ctx.addLine(to: CGPoint(x: 816, y: 924))
        ctx.strokePath()

        let sprocketW: CGFloat = 46
        let sprocketH: CGFloat = 68
        let sprocketRadius: CGFloat = 14
        let sprocketYs: [CGFloat] = [212, 344, 476, 608, 740]
        let leftSprocketX: CGFloat = 136
        let rightSprocketX: CGFloat = 842

        for sy in sprocketYs {
            for sx in [leftSprocketX, rightSprocketX] {
                let sRect = CGRect(x: sx, y: sy, width: sprocketW, height: sprocketH)
                let sPath = CGPath(roundedRect: sRect, cornerWidth: sprocketRadius, cornerHeight: sprocketRadius, transform: nil)
                ctx.setFillColor(CGColor(red: 0.92, green: 0.94, blue: 0.98, alpha: 0.16))
                ctx.addPath(sPath)
                ctx.fillPath()
                ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.14))
                ctx.setLineWidth(2)
                ctx.addPath(sPath)
                ctx.strokePath()
            }
        }

        // 4. Central Illuminated Film Frame Stage
        let stageRect = CGRect(x: 236, y: 214, width: 552, height: 596)
        let stagePath = CGPath(roundedRect: stageRect, cornerWidth: 52, cornerHeight: 52, transform: nil)

        ctx.saveGState()
        ctx.addPath(stagePath)
        ctx.clip()

        if let stageGradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(red: 0.133, green: 0.169, blue: 0.231, alpha: 1.0),
                CGColor(red: 0.082, green: 0.106, blue: 0.153, alpha: 1.0)
            ] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawLinearGradient(
                stageGradient,
                start: CGPoint(x: 512, y: 810),
                end: CGPoint(x: 512, y: 214),
                options: []
            )
        }

        // Minimalist UI header strip inside the film frame (gives clear "App UI SOP" context)
        ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.05))
        ctx.fill(CGRect(x: 236, y: 742, width: 552, height: 68))

        // Three subtle macOS traffic dots in top-left of the inner frame
        let dotColors: [CGColor] = [
            CGColor(red: 0.96, green: 0.40, blue: 0.36, alpha: 0.62),
            CGColor(red: 0.98, green: 0.74, blue: 0.24, alpha: 0.62),
            CGColor(red: 0.32, green: 0.80, blue: 0.46, alpha: 0.62)
        ]
        for (idx, dotColor) in dotColors.enumerated() {
            ctx.setFillColor(dotColor)
            ctx.fillEllipse(in: CGRect(x: 278 + CGFloat(idx) * 32, y: 767, width: 16, height: 16))
        }

        // Subtle pill skeleton bars inside frame (cleanly above viewfinder brackets)
        let bar1 = CGPath(roundedRect: CGRect(x: 280, y: 694, width: 210, height: 20), cornerWidth: 10, cornerHeight: 10, transform: nil)
        ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.11))
        ctx.addPath(bar1)
        ctx.fillPath()

        let bar2 = CGPath(roundedRect: CGRect(x: 280, y: 658, width: 310, height: 14), cornerWidth: 7, cornerHeight: 7, transform: nil)
        ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.065))
        ctx.addPath(bar2)
        ctx.fillPath()

        // Warm amber spotlight aura radiating from focus center
        let focusCenter = CGPoint(x: 492, y: 476)
        if let spotlight = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(red: 0.99, green: 0.74, blue: 0.18, alpha: 0.42),
                CGColor(red: 0.96, green: 0.56, blue: 0.05, alpha: 0.18),
                CGColor(red: 0.96, green: 0.56, blue: 0.05, alpha: 0.0)
            ] as CFArray,
            locations: [0.0, 0.45, 1.0]
        ) {
            ctx.drawRadialGradient(
                spotlight,
                startCenter: focusCenter,
                startRadius: 8,
                endCenter: focusCenter,
                endRadius: 260,
                options: []
            )
        }

        ctx.restoreGState() // End stage clip

        // Crisp border around film frame stage
        ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.16))
        ctx.setLineWidth(3)
        ctx.addPath(stagePath)
        ctx.strokePath()

        // 5. Precision Viewfinder L-Brackets (framing the spotlight target)
        let bracketHalf: CGFloat = 166
        let bracketLen: CGFloat = 44
        let bMinX = focusCenter.x - bracketHalf
        let bMaxX = focusCenter.x + bracketHalf
        let bMinY = focusCenter.y - bracketHalf
        let bMaxY = focusCenter.y + bracketHalf

        ctx.saveGState()
        ctx.setStrokeColor(CGColor(red: 0.99, green: 0.80, blue: 0.34, alpha: 0.52))
        ctx.setLineWidth(9)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        // Top-left bracket
        ctx.move(to: CGPoint(x: bMinX, y: bMaxY - bracketLen))
        ctx.addLine(to: CGPoint(x: bMinX, y: bMaxY))
        ctx.addLine(to: CGPoint(x: bMinX + bracketLen, y: bMaxY))
        // Top-right bracket
        ctx.move(to: CGPoint(x: bMaxX - bracketLen, y: bMaxY))
        ctx.addLine(to: CGPoint(x: bMaxX, y: bMaxY))
        ctx.addLine(to: CGPoint(x: bMaxX, y: bMaxY - bracketLen))
        // Bottom-left bracket
        ctx.move(to: CGPoint(x: bMinX, y: bMinY + bracketLen))
        ctx.addLine(to: CGPoint(x: bMinX, y: bMinY))
        ctx.addLine(to: CGPoint(x: bMinX + bracketLen, y: bMinY))
        ctx.strokePath()
        ctx.restoreGState()

        // 6. Signature Amber-Gold Spotlight Focus Rings
        // Outer luminous ring with gradient stroke
        ctx.saveGState()
        let outerR: CGFloat = 142
        let outerRingPath = CGMutablePath()
        outerRingPath.addEllipse(in: CGRect(
            x: focusCenter.x - outerR,
            y: focusCenter.y - outerR,
            width: outerR * 2,
            height: outerR * 2
        ))
        let strokedOuter = outerRingPath.copy(strokingWithWidth: 16, lineCap: .round, lineJoin: .round, miterLimit: 4)
        ctx.setShadow(
            offset: .zero,
            blur: 24,
            color: CGColor(red: 0.96, green: 0.62, blue: 0.04, alpha: 0.68)
        )
        ctx.addPath(strokedOuter)
        ctx.clip()
        if let ringGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(red: 1.00, green: 0.92, blue: 0.60, alpha: 1.0), // #FEEB99
                CGColor(red: 0.98, green: 0.68, blue: 0.09, alpha: 1.0), // #FAAE17
                CGColor(red: 0.89, green: 0.45, blue: 0.04, alpha: 1.0)  // #E3730A
            ] as CFArray,
            locations: [0.0, 0.5, 1.0]
        ) {
            ctx.drawLinearGradient(
                ringGrad,
                start: CGPoint(x: focusCenter.x - outerR, y: focusCenter.y + outerR),
                end: CGPoint(x: focusCenter.x + outerR, y: focusCenter.y - outerR),
                options: []
            )
        }
        ctx.restoreGState()

        // Inner crisp ring
        ctx.saveGState()
        let innerR: CGFloat = 86
        ctx.setStrokeColor(CGColor(red: 1.0, green: 0.94, blue: 0.72, alpha: 0.90))
        ctx.setLineWidth(10)
        ctx.strokeEllipse(in: CGRect(
            x: focusCenter.x - innerR,
            y: focusCenter.y - innerR,
            width: innerR * 2,
            height: innerR * 2
        ))
        ctx.restoreGState()

        // Glowing focal target core dot
        ctx.saveGState()
        let dotR: CGFloat = 24
        ctx.setShadow(
            offset: .zero,
            blur: 18,
            color: CGColor(red: 1.0, green: 0.85, blue: 0.35, alpha: 0.95)
        )
        ctx.setFillColor(CGColor(red: 1.0, green: 0.96, blue: 0.84, alpha: 1.0))
        ctx.fillEllipse(in: CGRect(
            x: focusCenter.x - dotR,
            y: focusCenter.y - dotR,
            width: dotR * 2,
            height: dotR * 2
        ))
        ctx.restoreGState()

        // 7. Crisp High-Contrast Pointer Cursor pointing directly into the spotlight focus center
        // Classic macOS pointer geometry (tip at focusCenter + slight offset, tail extending down-right)
        let tip = CGPoint(x: focusCenter.x + 14, y: focusCenter.y - 12)
        let cursorPath = CGMutablePath()
        cursorPath.move(to: tip)                                             // Pointer tip
        cursorPath.addLine(to: CGPoint(x: tip.x + 2, y: tip.y - 238))        // Left vertical edge
        cursorPath.addLine(to: CGPoint(x: tip.x + 64, y: tip.y - 178))       // Inner left notch
        cursorPath.addLine(to: CGPoint(x: tip.x + 114, y: tip.y - 270))      // Tail left edge
        cursorPath.addLine(to: CGPoint(x: tip.x + 158, y: tip.y - 246))      // Tail bottom bevel
        cursorPath.addLine(to: CGPoint(x: tip.x + 108, y: tip.y - 154))      // Tail right edge
        cursorPath.addLine(to: CGPoint(x: tip.x + 188, y: tip.y - 150))      // Right wing
        cursorPath.closeSubpath()

        // Cursor drop shadow + dark crisp outline + pure-white gradient fill
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -14),
            blur: 24,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.55)
        )
        ctx.addPath(cursorPath)
        ctx.setStrokeColor(CGColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 1.0))
        ctx.setLineWidth(24)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.strokePath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(cursorPath)
        ctx.clip()
        if let cursorGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
                CGColor(red: 0.91, green: 0.93, blue: 0.96, alpha: 1.0)
            ] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawLinearGradient(
                cursorGrad,
                start: tip,
                end: CGPoint(x: tip.x + 160, y: tip.y - 260),
                options: []
            )
        }
        ctx.restoreGState()

        // 8. Subtle glass specular rim highlight along squircle border
        ctx.restoreGState() // End body clip

        ctx.saveGState()
        let rimRect = bodyRect.insetBy(dx: 2, dy: 2)
        let rimPath = CGPath(roundedRect: rimRect, cornerWidth: bodyRadius - 2, cornerHeight: bodyRadius - 2, transform: nil)
        let strokedRim = rimPath.copy(strokingWithWidth: 4, lineCap: .round, lineJoin: .round, miterLimit: 4)
        ctx.addPath(strokedRim)
        ctx.clip()
        if let rimGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.28),
                CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.08),
                CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.03)
            ] as CFArray,
            locations: [0.0, 0.45, 1.0]
        ) {
            ctx.drawLinearGradient(
                rimGrad,
                start: CGPoint(x: 512, y: 924),
                end: CGPoint(x: 512, y: 100),
                options: []
            )
        }
        ctx.restoreGState()

        return ctx.makeImage()
    }
}

import CoreGraphics
import CoreImage
import CoreText
import Foundation
import FramingCore
import ImageIO

/// Configuration options for rendering film frames & posters.
public struct FilmRenderOptions: Equatable, Sendable {
    public var theme: FilmThemeID
    public var aspectRatio: FilmAspectRatio
    public var viewMode: StepViewMode
    public var showCursor: Bool
    public var showWindowChrome: Bool
    /// Pixel scale multiplier (`2.0` for crisp `@2x` output).
    public var scale: CGFloat
    /// Outer poster padding in logical points (`36pt` by specification).
    public var outerPaddingPt: CGFloat
    /// Height of the bottom film slate bar in logical points.
    public var slateBarHeightPt: CGFloat
    /// Gap between viewport card and slate bar.
    public var slateGapPt: CGFloat

    public init(
        theme: FilmThemeID = .darkroomSilver,
        aspectRatio: FilmAspectRatio = .ratio16x10,
        viewMode: StepViewMode = .closeup,
        showCursor: Bool = true,
        showWindowChrome: Bool = true,
        scale: CGFloat = 2.0,
        outerPaddingPt: CGFloat = 36.0,
        slateBarHeightPt: CGFloat = 64.0,
        slateGapPt: CGFloat = 16.0
    ) {
        self.theme = theme
        self.aspectRatio = aspectRatio
        self.viewMode = viewMode
        self.showCursor = showCursor
        self.showWindowChrome = showWindowChrome
        self.scale = scale
        self.outerPaddingPt = outerPaddingPt
        self.slateBarHeightPt = slateBarHeightPt
        self.slateGapPt = slateGapPt
    }

    /// Logical card size in points (`792×602pt` for 16:10, `792×692pt` for 4:3).
    public var cardSizePt: CGSize {
        let vp = aspectRatio.viewportSizePt
        return CGSize(
            width: vp.width + outerPaddingPt * 2,
            height: outerPaddingPt + vp.height + slateGapPt + slateBarHeightPt + outerPaddingPt
        )
    }

    /// Output pixel dimensions of a single rendered card (`@2x`).
    public var cardSizePx: CGSize {
        CGSize(
            width: (cardSizePt.width * scale).rounded(),
            height: (cardSizePt.height * scale).rounded()
        )
    }

    /// Output pixel dimensions of the raw viewport (`1440×900px` for 16:10, `1440×1080px` for 4:3 at `@2x`).
    public var viewportSizePx: CGSize {
        let vp = aspectRatio.viewportSizePt
        return CGSize(
            width: (vp.width * scale).rounded(),
            height: (vp.height * scale).rounded()
        )
    }
}

/// CoreGraphics 5-layer `@2x` film-poster frame renderer.
public final class FilmFrameRenderer: @unchecked Sendable {

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    public init() {}

    /// Renders a single step into a full 5-layer framed film card (`@2x` `CGImage`).
    public func renderFrameCard(
        step: SOPStepEvent,
        totalSteps: Int,
        options: FilmRenderOptions = FilmRenderOptions()
    ) -> CGImage? {
        let effectiveViewMode = step.viewModeOverride ?? options.viewMode
        let framing = FramingEngine.computeFraming(for: step, aspectRatio: options.aspectRatio, viewMode: effectiveViewMode)
        return renderFrameCard(step: step, totalSteps: totalSteps, framing: framing, options: options)
    }

    /// Renders a single step card using a pre-computed `FramingResult`.
    public func renderFrameCard(
        step: SOPStepEvent,
        totalSteps: Int,
        framing: FramingResult,
        options: FilmRenderOptions = FilmRenderOptions()
    ) -> CGImage? {
        let cardPt = options.cardSizePt
        let widthPx = Int(options.cardSizePx.width)
        let heightPx = Int(options.cardSizePx.height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard widthPx > 0, heightPx > 0,
              let ctx = CGContext(
                  data: nil,
                  width: widthPx,
                  height: heightPx,
                  bitsPerComponent: 8,
                  bytesPerRow: widthPx * 4,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return nil
        }

        // Top-left logical coordinate space scaled by `@2x`.
        ctx.translateBy(x: 0, y: CGFloat(heightPx))
        ctx.scaleBy(x: options.scale, y: -options.scale)
        ctx.interpolationQuality = .high

        let palette = FilmThemePalette.palette(for: options.theme)
        let fullRect = CGRect(origin: .zero, size: cardPt)
        let viewportOrigin = CGPoint(x: options.outerPaddingPt, y: options.outerPaddingPt)
        let viewportRect = CGRect(origin: viewportOrigin, size: framing.viewportSizePt)

        // ============================================================
        // LAYER 1: Poster Backing Board (36pt margin, grain, sprockets, dual soft shadows)
        // ============================================================
        drawLayer1BackingBoard(in: ctx, rect: fullRect, viewportRect: viewportRect, palette: palette)

        // Load source image (in-memory first, then disk fallback).
        let sourceImage = Self.loadSourceImage(for: step)

        // ============================================================
        // LAYER 2: Spotlight Vignette Viewport (12pt radius, crop, 14% radial darkening, 1px rim)
        // ============================================================
        ctx.saveGState()
        ctx.translateBy(x: viewportRect.minX, y: viewportRect.minY)
        let localViewport = CGRect(origin: .zero, size: viewportRect.size)

        let effectiveShowCursor = step.showCursorOverride ?? options.showCursor
        let effectiveShowChrome = options.showWindowChrome
        let isCleanFullScreen = (framing.viewMode == .full && !effectiveShowCursor)

        drawLayer2Viewport(
            in: ctx,
            viewportRect: localViewport,
            sourceImage: sourceImage,
            framing: framing,
            palette: palette,
            skipVignette: isCleanFullScreen
        )

        // ============================================================
        // LAYER 4 (Privacy Masks first, beneath focus ring & cursor so target stays sharp)
        // ============================================================
        drawPrivacyMasks(
            in: ctx,
            viewportRect: localViewport,
            sourceImage: sourceImage,
            framing: framing,
            palette: palette
        )

        if effectiveShowChrome {
            drawWindowChrome(in: ctx, viewportRect: localViewport, step: step)
        }

        // ============================================================
        // LAYER 3: Precision Focus Ring + Vector Cursor + Click Ripples + Corner Step Badge
        // ============================================================
        if !isCleanFullScreen {
            drawLayer3FocusAndCursor(
                in: ctx,
                viewportRect: localViewport,
                step: step,
                framing: framing,
                palette: palette,
                showCursor: effectiveShowCursor,
                chromeOffsetPt: effectiveShowChrome ? 26 : 0
            )
        }

        // ============================================================
        // LAYER 4 (Radar PiP Minimap in optimal corner)
        // ============================================================
        if let minimap = framing.minimap {
            drawRadarMinimap(
                in: ctx,
                minimap: minimap,
                sourceImage: sourceImage,
                step: step,
                palette: palette
            )
        }

        // Crisp 1px inner highlight rim on top of viewport clip.
        drawViewportInnerRim(in: ctx, viewportRect: localViewport, palette: palette)
        ctx.restoreGState()

        // ============================================================
        // LAYER 5: Film Slate Bar (01 / 04 counter, step title, app badge, shortcut capsule)
        // ============================================================
        let slateRect = CGRect(
            x: viewportRect.minX,
            y: viewportRect.maxY + options.slateGapPt,
            width: viewportRect.width,
            height: options.slateBarHeightPt
        )
        drawLayer5SlateBar(
            in: ctx,
            rect: slateRect,
            step: step,
            totalSteps: totalSteps,
            palette: palette
        )

        return ctx.makeImage()
    }

    /// Renders just the `720×450pt` / `720×540pt` viewport at `@2x` (`1440×900px` / `1440×1080px`)
    /// for interactive previews or viewport-focused exports.
    public func renderViewportOnly(
        step: SOPStepEvent,
        options: FilmRenderOptions = FilmRenderOptions()
    ) -> CGImage? {
        let effectiveViewMode = step.viewModeOverride ?? options.viewMode
        let framing = FramingEngine.computeFraming(for: step, aspectRatio: options.aspectRatio, viewMode: effectiveViewMode)
        let vpPt = framing.viewportSizePt
        let widthPx = Int((vpPt.width * options.scale).rounded())
        let heightPx = Int((vpPt.height * options.scale).rounded())
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard widthPx > 0, heightPx > 0,
              let ctx = CGContext(
                  data: nil,
                  width: widthPx,
                  height: heightPx,
                  bitsPerComponent: 8,
                  bytesPerRow: widthPx * 4,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return nil
        }

        ctx.translateBy(x: 0, y: CGFloat(heightPx))
        ctx.scaleBy(x: options.scale, y: -options.scale)
        ctx.interpolationQuality = .high

        let palette = FilmThemePalette.palette(for: options.theme)
        let localViewport = CGRect(origin: .zero, size: vpPt)
        let sourceImage = Self.loadSourceImage(for: step)

        drawLayer2Viewport(in: ctx, viewportRect: localViewport, sourceImage: sourceImage, framing: framing, palette: palette)
        drawPrivacyMasks(in: ctx, viewportRect: localViewport, sourceImage: sourceImage, framing: framing, palette: palette)
        drawLayer3FocusAndCursor(in: ctx, viewportRect: localViewport, step: step, framing: framing, palette: palette)
        if let minimap = framing.minimap {
            drawRadarMinimap(in: ctx, minimap: minimap, sourceImage: sourceImage, step: step, palette: palette)
        }
        drawViewportInnerRim(in: ctx, viewportRect: localViewport, palette: palette)

        return ctx.makeImage()
    }

    // MARK: - Layer 1: Poster Backing Board

    private func drawLayer1BackingBoard(
        in ctx: CGContext,
        rect: CGRect,
        viewportRect: CGRect,
        palette: FilmThemePalette
    ) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let colors = [palette.backgroundTop.cgColor, palette.backgroundBottom.cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: rect.minX, y: rect.minY),
                end: CGPoint(x: rect.maxX, y: rect.maxY),
                options: []
            )
        }

        // Subtle Aurora studio ambient glow orbs
        if palette.id == .auroraStudio {
            ctx.saveGState()
            let glowColors = [
                RGBAColor(0.22, 0.74, 0.97, 0.16).cgColor,
                RGBAColor(0.22, 0.74, 0.97, 0.0).cgColor
            ] as CFArray
            if let radial = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0, 1]) {
                ctx.drawRadialGradient(
                    radial,
                    startCenter: CGPoint(x: rect.width * 0.18, y: rect.height * 0.15),
                    startRadius: 10,
                    endCenter: CGPoint(x: rect.width * 0.18, y: rect.height * 0.15),
                    endRadius: 340,
                    options: []
                )
            }
            ctx.restoreGState()
        }

        // Fine monochrome film grain overlay (tiled)
        ctx.saveGState()
        ctx.setAlpha(palette.grainOpacity)
        ctx.setBlendMode(.overlay)
        let tile = FilmThemePalette.grainTileImage
        let tileW: CGFloat = 128
        let tileH: CGFloat = 128
        var y: CGFloat = 0
        while y < rect.height {
            var x: CGFloat = 0
            while x < rect.width {
                ctx.draw(tile, in: CGRect(x: x, y: y, width: tileW, height: tileH))
                x += tileW
            }
            y += tileH
        }
        ctx.restoreGState()

        // Film sprocket holes on darkroom silver theme
        if palette.hasSprocketHoles {
            drawSprocketHoles(in: ctx, cardRect: rect)
        }

        // Dual-layer soft drop shadow behind viewport
        let vpPath = CGPath(roundedRect: viewportRect, cornerWidth: 12, cornerHeight: 12, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: palette.viewportShadow.cgColor)
        ctx.setFillColor(palette.backgroundBottom.cgColor)
        ctx.addPath(vpPath)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: palette.viewportShadow.withAlpha(palette.viewportShadow.a * 0.6).cgColor)
        ctx.setFillColor(palette.backgroundBottom.cgColor)
        ctx.addPath(vpPath)
        ctx.fillPath()
        ctx.restoreGState()
    }

    private func drawSprocketHoles(in ctx: CGContext, cardRect: CGRect) {
        let holeW: CGFloat = 10
        let holeH: CGFloat = 16
        let stepY: CGFloat = 34
        let leftX: CGFloat = 11
        let rightX: CGFloat = cardRect.width - 11 - holeW

        ctx.saveGState()
        ctx.setFillColor(RGBAColor(0.03, 0.03, 0.04, 0.65).cgColor)
        ctx.setStrokeColor(RGBAColor(1.0, 1.0, 1.0, 0.08).cgColor)
        ctx.setLineWidth(0.75)

        var y: CGFloat = 18
        while y + holeH < cardRect.height - 12 {
            for x in [leftX, rightX] {
                let holeRect = CGRect(x: x, y: y, width: holeW, height: holeH)
                let path = CGPath(roundedRect: holeRect, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
                ctx.addPath(path)
                ctx.drawPath(using: .fillStroke)
            }
            y += stepY
        }
        ctx.restoreGState()
    }

    // MARK: - Layer 2: Spotlight Vignette Viewport

    private func drawLayer2Viewport(
        in ctx: CGContext,
        viewportRect: CGRect,
        sourceImage: CGImage?,
        framing: FramingResult,
        palette: FilmThemePalette,
        skipVignette: Bool = false
    ) {
        let clipPath = CGPath(roundedRect: viewportRect, cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.clip()

        // Letterbox studio backdrop when source window < minCropWidth
        ctx.setFillColor(palette.letterboxBackdrop.cgColor)
        ctx.fill(viewportRect)

        if framing.needsBackdropLetterbox {
            // Subtle precision dot grid backdrop
            ctx.setFillColor(palette.letterboxDot.cgColor)
            let spacing: CGFloat = 18
            var y: CGFloat = 9
            while y < viewportRect.height {
                var x: CGFloat = 9
                while x < viewportRect.width {
                    ctx.fillEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                    x += spacing
                }
                y += spacing
            }
        }

        // Draw cropped framePre
        if let sourceImage {
            let cropPx = CGRect(
                x: (framing.cropRectNorm.minX * CGFloat(sourceImage.width)).rounded(),
                y: (framing.cropRectNorm.minY * CGFloat(sourceImage.height)).rounded(),
                width: max((framing.cropRectNorm.width * CGFloat(sourceImage.width)).rounded(), 1),
                height: max((framing.cropRectNorm.height * CGFloat(sourceImage.height)).rounded(), 1)
            ).intersection(CGRect(x: 0, y: 0, width: sourceImage.width, height: sourceImage.height))

            if let cropped = sourceImage.cropping(to: cropPx) {
                if framing.needsBackdropLetterbox {
                    ctx.saveGState()
                    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: RGBAColor(0, 0, 0, 0.25).cgColor)
                    drawImageTopLeft(cropped, in: framing.viewportContentRectPt, ctx: ctx)
                    ctx.restoreGState()
                } else {
                    drawImageTopLeft(cropped, in: framing.viewportContentRectPt, ctx: ctx)
                }
            }
        }

        if !skipVignette {
            // Subtle 14% radial spotlight vignette outside `targetRect.insetBy(dx: -20, dy: -20)`.
            let expandedTarget = framing.targetRectInViewportPt.insetBy(dx: -20, dy: -20)
            let center = CGPoint(x: expandedTarget.midX, y: expandedTarget.midY)
            let innerRadius = max(hypot(expandedTarget.width * 0.5, expandedTarget.height * 0.5), 44)
            let maxCornerDist = max(
                hypot(center.x, center.y),
                max(
                    hypot(viewportRect.width - center.x, center.y),
                    max(
                        hypot(center.x, viewportRect.height - center.y),
                        hypot(viewportRect.width - center.x, viewportRect.height - center.y)
                    )
                )
            )
            let outerRadius = max(maxCornerDist, innerRadius + 80)

            let vignetteColors = [
                RGBAColor(0, 0, 0, 0.0).cgColor,
                RGBAColor(0, 0, 0, 0.0).cgColor,
                RGBAColor(0, 0, 0, 0.14).cgColor
            ] as CFArray
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            if let radial = CGGradient(colorsSpace: colorSpace, colors: vignetteColors, locations: [0.0, 0.15, 1.0]) {
                ctx.drawRadialGradient(
                    radial,
                    startCenter: center,
                    startRadius: innerRadius,
                    endCenter: center,
                    endRadius: outerRadius,
                    options: [.drawsAfterEndLocation]
                )
            }
        }

        ctx.restoreGState()
    }

    private func drawWindowChrome(in ctx: CGContext, viewportRect: CGRect, step: SOPStepEvent) {
        let chromeH: CGFloat = 26
        let clipPath = CGPath(roundedRect: viewportRect, cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.clip()

        ctx.setFillColor(RGBAColor(0.945, 0.961, 0.976, 1.0).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: viewportRect.width, height: chromeH))
        ctx.setFillColor(RGBAColor(0.886, 0.910, 0.941, 1.0).cgColor)
        ctx.fill(CGRect(x: 0, y: chromeH - 1, width: viewportRect.width, height: 1))

        let lightColors = [
            RGBAColor(1.0, 0.373, 0.337, 1.0),
            RGBAColor(1.0, 0.741, 0.180, 1.0),
            RGBAColor(0.153, 0.788, 0.247, 1.0)
        ]
        for (idx, color) in lightColors.enumerated() {
            let cx = 16.0 + CGFloat(idx) * 14.0
            let cy = chromeH * 0.5
            ctx.setFillColor(color.cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - 4.2, y: cy - 4.2, width: 8.4, height: 8.4))
        }

        let rawLabel = step.windowContext.windowTitle.isEmpty ? step.windowContext.appName : step.windowContext.windowTitle
        let label = rawLabel.isEmpty ? "SopFilm Studio" : String(rawLabel.prefix(40))
        let pillW = min(280.0, max(120.0, CGFloat(label.count) * 6.8 + 28.0))
        let pillRect = CGRect(x: (viewportRect.width - pillW) * 0.5, y: 4.5, width: pillW, height: chromeH - 9)
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.setFillColor(RGBAColor(1, 1, 1, 1).cgColor)
        ctx.setStrokeColor(RGBAColor(0.886, 0.910, 0.941, 1.0).cgColor)
        ctx.setLineWidth(1.0)
        ctx.addPath(pillPath)
        ctx.drawPath(using: .fillStroke)

        drawCenteredText(
            label,
            in: pillRect.insetBy(dx: 6, dy: 0),
            size: 9.5,
            weight: .medium,
            color: RGBAColor(0.392, 0.455, 0.545, 1.0).cgColor,
            monospace: true,
            in: ctx
        )
        ctx.restoreGState()
    }

    private func drawViewportInnerRim(in ctx: CGContext, viewportRect: CGRect, palette: FilmThemePalette) {
        let insetRect = viewportRect.insetBy(dx: 0.5, dy: 0.5)
        let path = CGPath(roundedRect: insetRect, cornerWidth: 11.5, cornerHeight: 11.5, transform: nil)
        ctx.saveGState()
        ctx.setStrokeColor(palette.viewportInnerHighlight.cgColor)
        ctx.setLineWidth(1.0)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: - Layer 3: Precision Focus Ring + Vector Cursor + Step Badge

    private func drawLayer3FocusAndCursor(
        in ctx: CGContext,
        viewportRect: CGRect,
        step: SOPStepEvent,
        framing: FramingResult,
        palette: FilmThemePalette,
        showCursor: Bool = true,
        chromeOffsetPt: CGFloat = 0
    ) {
        let clipPath = CGPath(roundedRect: viewportRect, cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.clip()

        let targetRect = framing.targetRectInViewportPt.insetBy(dx: -3, dy: -3)
        let ringCorner = min(10.0, min(targetRect.width, targetRect.height) * 0.28)
        let ringPath = CGPath(roundedRect: targetRect, cornerWidth: ringCorner, cornerHeight: ringCorner, transform: nil)

        // Outer soft glow + crisp 2pt focus stroke
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 12, color: palette.accentGlow.cgColor)
        ctx.setStrokeColor(palette.accent.cgColor)
        ctx.setLineWidth(2.2)
        ctx.addPath(ringPath)
        ctx.strokePath()
        ctx.restoreGState()

        // Inner thin white contrast halo so ring pops on both light and dark UIs
        ctx.saveGState()
        ctx.setStrokeColor(RGBAColor(1, 1, 1, 0.85).cgColor)
        ctx.setLineWidth(0.9)
        let innerPath = CGPath(
            roundedRect: targetRect.insetBy(dx: -1.6, dy: -1.6),
            cornerWidth: ringCorner + 1.5,
            cornerHeight: ringCorner + 1.5,
            transform: nil
        )
        ctx.addPath(innerPath)
        ctx.strokePath()
        ctx.restoreGState()

        // Drag trajectory vector arrow if drag gesture
        if step.gesture == .drag, let dragEnd = framing.dragEndInViewportPt {
            drawDragVectorArrow(from: framing.pointerInViewportPt, to: dragEnd, accent: palette.accent, in: ctx)
        }

        if showCursor {
            // Dual concentric click ripples around pointer
            let p = framing.pointerInViewportPt
            drawClickRipples(at: p, gesture: step.gesture, accent: palette.accent, in: ctx)

            // High-precision vector macOS pointer arrow
            drawVectorCursor(at: p, in: ctx)
        }

        // Crisp step index corner badge anchored near top-left of viewport (shifted below chrome if enabled)
        drawStepCornerBadge(index: step.index, yOffset: chromeOffsetPt, palette: palette, in: ctx)

        ctx.restoreGState()
    }

    private func drawClickRipples(at point: CGPoint, gesture: StepGesture, accent: RGBAColor, in ctx: CGContext) {
        ctx.saveGState()

        // Outer ripple
        let outerR: CGFloat = (gesture == .doubleClick) ? 20 : 16
        ctx.setStrokeColor(accent.withAlpha(0.45).cgColor)
        ctx.setLineWidth(1.5)
        if gesture == .rightClick {
            ctx.setLineDash(phase: 0, lengths: [4, 3])
        }
        ctx.strokeEllipse(in: CGRect(x: point.x - outerR, y: point.y - outerR, width: outerR * 2, height: outerR * 2))

        // Inner ripple
        let innerR: CGFloat = 9
        ctx.setLineDash(phase: 0, lengths: [])
        ctx.setFillColor(accent.withAlpha(0.18).cgColor)
        ctx.setStrokeColor(accent.withAlpha(0.85).cgColor)
        ctx.setLineWidth(1.5)
        let innerRect = CGRect(x: point.x - innerR, y: point.y - innerR, width: innerR * 2, height: innerR * 2)
        ctx.fillEllipse(in: innerRect)
        ctx.strokeEllipse(in: innerRect)

        ctx.restoreGState()
    }

    private func drawVectorCursor(at tip: CGPoint, in ctx: CGContext) {
        // Classic macOS crisp arrow path anchored at tip `(0, 0)`.
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: 0, y: 21))
        path.addLine(to: CGPoint(x: 5.2, y: 16.4))
        path.addLine(to: CGPoint(x: 9.0, y: 24.4))
        path.addLine(to: CGPoint(x: 12.2, y: 22.9))
        path.addLine(to: CGPoint(x: 8.5, y: 15.0))
        path.addLine(to: CGPoint(x: 15.2, y: 14.8))
        path.closeSubpath()

        ctx.saveGState()
        ctx.translateBy(x: tip.x, y: tip.y)
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 5, color: RGBAColor(0, 0, 0, 0.45).cgColor)
        ctx.setFillColor(RGBAColor(0.06, 0.07, 0.09, 1.0).cgColor)
        ctx.setStrokeColor(RGBAColor(1.0, 1.0, 1.0, 1.0).cgColor)
        ctx.setLineWidth(1.7)
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.drawPath(using: .fillStroke)
        ctx.restoreGState()
    }

    private func drawDragVectorArrow(from start: CGPoint, to end: CGPoint, accent: RGBAColor, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(accent.cgColor)
        ctx.setLineWidth(2.2)
        ctx.setLineDash(phase: 0, lengths: [6, 4])
        ctx.move(to: start)
        ctx.addLine(to: end)
        ctx.strokePath()

        ctx.setLineDash(phase: 0, lengths: [])
        ctx.setFillColor(accent.cgColor)
        ctx.fillEllipse(in: CGRect(x: end.x - 5, y: end.y - 5, width: 10, height: 10))
        ctx.restoreGState()
    }

    private func drawStepCornerBadge(index: Int, yOffset: CGFloat = 0, palette: FilmThemePalette, in ctx: CGContext) {
        let badgeRect = CGRect(x: 14, y: 14 + yOffset, width: 34, height: 24)
        let path = CGPath(roundedRect: badgeRect, cornerWidth: 7, cornerHeight: 7, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 6, color: RGBAColor(0, 0, 0, 0.35).cgColor)
        ctx.setFillColor(palette.accent.cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()

        let textColor: CGColor = (palette.id == .darkroomSilver || palette.id == .auroraStudio)
            ? RGBAColor(0.07, 0.08, 0.11, 1.0).cgColor
            : RGBAColor(1, 1, 1, 1).cgColor

        drawCenteredText(
            String(format: "%02d", max(index, 1)),
            in: badgeRect,
            size: 12,
            weight: .bold,
            color: textColor,
            monospace: true,
            in: ctx
        )
    }

    // MARK: - Layer 4: Frosted-Glass Privacy Masks & Radar PiP Minimap

    private func drawPrivacyMasks(
        in ctx: CGContext,
        viewportRect: CGRect,
        sourceImage: CGImage?,
        framing: FramingResult,
        palette: FilmThemePalette
    ) {
        let enabledRegions = framing.sensitiveRegionsInViewport.filter { $0.region.enabled }
        guard !enabledRegions.isEmpty else { return }

        let clipPath = CGPath(roundedRect: viewportRect, cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.clip()

        for item in enabledRegions {
            let rect = item.rectInViewportPt.insetBy(dx: -2, dy: -2).intersection(viewportRect)
            guard rect.width >= 4, rect.height >= 4 else { continue }

            let maskPath = CGPath(roundedRect: rect, cornerWidth: 5, cornerHeight: 5, transform: nil)
            ctx.saveGState()
            ctx.addPath(maskPath)
            ctx.clip()

            // Blur underlying source crop via CoreImage GaussianBlur + Pixellate for real frosted glass.
            if let sourceImage,
               let frosted = makeFrostedCrop(
                   sourceImage: sourceImage,
                   regionNorm: item.region.rect
               )
            {
                drawImageTopLeft(frosted, in: rect, ctx: ctx)
            } else {
                ctx.setFillColor(RGBAColor(0.55, 0.58, 0.64, 0.85).cgColor)
                ctx.fill(rect)
            }

            // Frosted translucent overlay tint
            ctx.setFillColor(RGBAColor(0.95, 0.97, 1.0, 0.28).cgColor)
            ctx.fill(rect)
            ctx.restoreGState()

            // Crisp privacy border
            ctx.saveGState()
            ctx.setStrokeColor(palette.accent.withAlpha(0.55).cgColor)
            ctx.setLineWidth(1.0)
            ctx.addPath(maskPath)
            ctx.strokePath()
            ctx.restoreGState()

            // Compact centered privacy label if box is wide enough
            if rect.width >= 56 && rect.height >= 16 {
                drawCenteredText(
                    "已脱敏 · \(item.region.kind.displayName)",
                    in: rect,
                    size: 9.5,
                    weight: .semibold,
                    color: RGBAColor(0.10, 0.12, 0.16, 0.88).cgColor,
                    monospace: false,
                    in: ctx
                )
            }
        }

        ctx.restoreGState()
    }

    private func makeFrostedCrop(sourceImage: CGImage, regionNorm: CGRect) -> CGImage? {
        let imgW = CGFloat(sourceImage.width)
        let imgH = CGFloat(sourceImage.height)
        let cropPx = CGRect(
            x: (regionNorm.minX * imgW).rounded(),
            y: (regionNorm.minY * imgH).rounded(),
            width: max((regionNorm.width * imgW).rounded(), 4),
            height: max((regionNorm.height * imgH).rounded(), 4)
        ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

        guard let cropped = sourceImage.cropping(to: cropPx) else { return nil }

        let ci = CIImage(cgImage: cropped)
        let clamped = ci.clampedToExtent()
        let pixellated = clamped.applyingFilter("CIPixellate", parameters: [
            kCIInputScaleKey: 10.0
        ])
        let blurred = pixellated.applyingFilter("CIGaussianBlur", parameters: [
            kCIInputRadiusKey: 6.5
        ]).cropped(to: ci.extent)

        return ciContext.createCGImage(blurred, from: ci.extent)
    }

    private func drawRadarMinimap(
        in ctx: CGContext,
        minimap: MinimapPlacement,
        sourceImage: CGImage?,
        step: SOPStepEvent,
        palette: FilmThemePalette
    ) {
        let box = minimap.rectInViewportPt
        let containerPath = CGPath(roundedRect: box, cornerWidth: 8, cornerHeight: 8, transform: nil)

        // Elevated frosted backdrop
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 12, color: RGBAColor(0, 0, 0, 0.35).cgColor)
        ctx.setFillColor(palette.minimapBackdrop.cgColor)
        ctx.addPath(containerPath)
        ctx.fillPath()
        ctx.restoreGState()

        // Clip inner thumbnail area
        let inner = box.insetBy(dx: 4, dy: 4)
        let innerPath = CGPath(roundedRect: inner, cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.saveGState()
        ctx.addPath(innerPath)
        ctx.clip()

        if let sourceImage {
            let winNorm = step.windowContext.windowBoundsNorm
            let winPx = CGRect(
                x: (winNorm.minX * CGFloat(sourceImage.width)).rounded(),
                y: (winNorm.minY * CGFloat(sourceImage.height)).rounded(),
                width: max((winNorm.width * CGFloat(sourceImage.width)).rounded(), 2),
                height: max((winNorm.height * CGFloat(sourceImage.height)).rounded(), 2)
            ).intersection(CGRect(x: 0, y: 0, width: sourceImage.width, height: sourceImage.height))

            if let winCrop = sourceImage.cropping(to: winPx) {
                drawImageTopLeft(winCrop, in: inner, ctx: ctx)
            }
        }

        // Dim outside the highlighted crop rect inside minimap
        let hl = minimap.highlightRectInWindowNorm
        let hlRect = CGRect(
            x: inner.minX + hl.minX * inner.width,
            y: inner.minY + hl.minY * inner.height,
            width: hl.width * inner.width,
            height: hl.height * inner.height
        )

        ctx.setFillColor(RGBAColor(0, 0, 0, 0.32).cgColor)
        ctx.fill(inner)

        // Redraw bright region inside hlRect by clearing shade & stroking crisp locator
        ctx.setFillColor(palette.accent.withAlpha(0.18).cgColor)
        ctx.fill(hlRect)
        ctx.setStrokeColor(palette.accent.cgColor)
        ctx.setLineWidth(1.6)
        ctx.stroke(hlRect)

        ctx.restoreGState()

        // Outer border of minimap frame
        ctx.saveGState()
        ctx.setStrokeColor(palette.minimapBorder.cgColor)
        ctx.setLineWidth(1.0)
        ctx.addPath(containerPath)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: - Layer 5: Film Slate Bar

    private func drawLayer5SlateBar(
        in ctx: CGContext,
        rect: CGRect,
        step: SOPStepEvent,
        totalSteps: Int,
        palette: FilmThemePalette
    ) {
        let slatePath = CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        ctx.saveGState()
        ctx.setFillColor(palette.slateBackground.cgColor)
        ctx.setStrokeColor(palette.slateBorder.cgColor)
        ctx.setLineWidth(1.0)
        ctx.addPath(slatePath)
        ctx.drawPath(using: .fillStroke)
        ctx.restoreGState()

        // Left monospaced counter pill `01 / 04`
        let counterText = CopyGenerator.formatStepCounter(index: step.index, total: totalSteps)
        let counterRect = CGRect(x: rect.minX + 14, y: rect.midY - 14, width: 68, height: 28)
        let counterPath = CGPath(roundedRect: counterRect, cornerWidth: 7, cornerHeight: 7, transform: nil)
        ctx.saveGState()
        ctx.setFillColor(palette.pillBackground.cgColor)
        ctx.addPath(counterPath)
        ctx.fillPath()
        ctx.restoreGState()

        drawCenteredText(
            counterText,
            in: counterRect,
            size: 12.5,
            weight: .bold,
            color: palette.pillText.cgColor,
            monospace: true,
            in: ctx
        )

        // Right-aligned shortcut capsule (if any) & app badge
        var rightEdge = rect.maxX - 14

        if let shortcutText = CopyGenerator.formatShortcutCapsule(step.modifiers) {
            let capW = max(measureTextWidth(shortcutText, size: 11.5, weight: .semibold, monospace: true) + 20, 46)
            let capRect = CGRect(x: rightEdge - capW, y: rect.midY - 13, width: capW, height: 26)
            let capPath = CGPath(roundedRect: capRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
            ctx.saveGState()
            ctx.setFillColor(palette.pillBackground.cgColor)
            ctx.setStrokeColor(palette.accent.withAlpha(0.40).cgColor)
            ctx.setLineWidth(1.0)
            ctx.addPath(capPath)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()

            drawCenteredText(
                shortcutText,
                in: capRect,
                size: 11.5,
                weight: .semibold,
                color: palette.pillText.cgColor,
                monospace: true,
                in: ctx
            )
            rightEdge = capRect.minX - 10
        }

        let appName = step.windowContext.appName.isEmpty ? "macOS" : step.windowContext.appName
        let appBadgeW = min(max(measureTextWidth(appName, size: 11, weight: .medium, monospace: false) + 18, 52), 140)
        let appBadgeRect = CGRect(x: rightEdge - appBadgeW, y: rect.midY - 12, width: appBadgeW, height: 24)
        let appPath = CGPath(roundedRect: appBadgeRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.saveGState()
        ctx.setFillColor(palette.secondaryText.withAlpha(0.12).cgColor)
        ctx.addPath(appPath)
        ctx.fillPath()
        ctx.restoreGState()

        drawCenteredText(
            appName,
            in: appBadgeRect,
            size: 11,
            weight: .medium,
            color: palette.secondaryText.cgColor,
            monospace: false,
            in: ctx
        )

        // Center-left step headline + subtle metadata subtitle
        let titleX = counterRect.maxX + 14
        let headline = step.resolvedTitle
        drawText(
            headline,
            at: CGPoint(x: titleX, y: rect.minY + 13),
            size: 15.5,
            weight: .semibold,
            color: palette.primaryText.cgColor,
            monospace: false,
            in: ctx
        )

        let windowTitle = step.windowContext.windowTitle.isEmpty
            ? step.targetRectNorm.source.displayBadge
            : "\(step.windowContext.windowTitle) · \(step.targetRectNorm.source.displayBadge)"
        drawText(
            windowTitle,
            at: CGPoint(x: titleX, y: rect.minY + 37),
            size: 11,
            weight: .regular,
            color: palette.secondaryText.cgColor,
            monospace: false,
            in: ctx
        )
    }

    // MARK: - Helpers

    public static func loadSourceImage(for step: SOPStepEvent) -> CGImage? {
        if let inMem = step.framePreImage {
            return inMem
        }
        guard !step.framePrePath.isEmpty,
              !step.framePrePath.hasPrefix("demo://"),
              !step.framePrePath.hasPrefix("memory://")
        else {
            return nil
        }
        let url = URL(fileURLWithPath: step.framePrePath)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    private func drawImageTopLeft(_ image: CGImage, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    private enum FontWeight {
        case regular, medium, semibold, bold
    }

    private func makeFont(size: CGFloat, weight: FontWeight, monospace: Bool) -> CTFont {
        if monospace {
            let name = (weight == .bold || weight == .semibold) ? "Menlo-Bold" : "Menlo-Regular"
            return CTFontCreateWithName(name as CFString, size, nil)
        }
        let name: String
        switch weight {
        case .regular: name = "PingFangSC-Regular"
        case .medium: name = "PingFangSC-Medium"
        case .semibold, .bold: name = "PingFangSC-Semibold"
        }
        return CTFontCreateWithName(name as CFString, size, nil)
    }

    private func measureTextWidth(_ string: String, size: CGFloat, weight: FontWeight, monospace: Bool) -> CGFloat {
        let font = makeFont(size: size, weight: weight, monospace: monospace)
        let attrs: [CFString: Any] = [kCTFontAttributeName: font]
        let attrStr = CFAttributedStringCreate(nil, string as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        return CTLineGetBoundsWithOptions(line, []).width
    }

    private func drawText(
        _ string: String,
        at originTopLeft: CGPoint,
        size: CGFloat,
        weight: FontWeight,
        color: CGColor,
        monospace: Bool,
        in ctx: CGContext
    ) {
        let font = makeFont(size: size, weight: weight, monospace: monospace)
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: color
        ]
        let attrStr = CFAttributedStringCreate(nil, string as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        let ascent = CTFontGetAscent(font)

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: originTopLeft.x, y: originTopLeft.y + ascent)
        ctx.scaleBy(x: 1, y: -1)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private func drawCenteredText(
        _ string: String,
        in rect: CGRect,
        size: CGFloat,
        weight: FontWeight,
        color: CGColor,
        monospace: Bool,
        in ctx: CGContext
    ) {
        let font = makeFont(size: size, weight: weight, monospace: monospace)
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: color
        ]
        let attrStr = CFAttributedStringCreate(nil, string as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(line, [])
        let textH = CTFontGetAscent(font) + CTFontGetDescent(font)
        let drawX = rect.midX - bounds.width * 0.5
        let drawY = rect.midY - textH * 0.5

        drawText(string, at: CGPoint(x: drawX, y: drawY), size: size, weight: weight, color: color, monospace: monospace, in: ctx)
    }
}

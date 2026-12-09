import AppKit
import CoreGraphics
import CoreText
import Foundation
import FramingCore
import ImageIO
import UniformTypeIdentifiers

/// Composes multi-step `@2x` vertical long-strip PNG posters (cover header + step cards +
/// restrained watermark footer) and handles PNG encoding & `NSPasteboard` clipboard writing.
public final class FilmLongStripExporter: @unchecked Sendable {

    public static let headerHeightPt: CGFloat = 112.0
    public static let footerHeightPt: CGFloat = 56.0
    public static let frameSpacingPt: CGFloat = 12.0

    private let frameRenderer: FilmFrameRenderer

    public init(frameRenderer: FilmFrameRenderer = FilmFrameRenderer()) {
        self.frameRenderer = frameRenderer
    }

    /// Computes the exact expected pixel dimensions for a stitched multi-step long strip.
    public static func expectedStripSizePx(
        stepCount: Int,
        options: FilmRenderOptions = FilmRenderOptions()
    ) -> CGSize {
        let count = max(stepCount, 0)
        guard count > 0 else { return .zero }
        let cardPt = options.cardSizePt
        let totalHeightPt = headerHeightPt
            + CGFloat(count) * cardPt.height
            + CGFloat(max(count - 1, 0)) * frameSpacingPt
            + footerHeightPt
        return CGSize(
            width: (cardPt.width * options.scale).rounded(),
            height: (totalHeightPt * options.scale).rounded()
        )
    }

    /// Renders a complete multi-step `@2x` vertical long-strip `CGImage`.
    public func renderLongStrip(
        steps: [SOPStepEvent],
        documentTitle: String? = nil,
        options: FilmRenderOptions = FilmRenderOptions()
    ) -> CGImage? {
        guard !steps.isEmpty else { return nil }

        let totalSizePx = Self.expectedStripSizePx(stepCount: steps.count, options: options)
        let widthPx = Int(totalSizePx.width)
        let heightPx = Int(totalSizePx.height)
        let cardPt = options.cardSizePt
        let totalHeightPt = totalSizePx.height / options.scale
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

        // Full strip continuous background
        let bgColors = [palette.backgroundTop.cgColor, palette.backgroundBottom.cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0, 1]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: cardPt.width, y: totalHeightPt),
                options: []
            )
        }

        // 1. Top Film Cover Header
        let resolvedTitle = resolveDocumentTitle(custom: documentTitle, steps: steps)
        drawCoverHeader(
            in: ctx,
            rect: CGRect(x: 0, y: 0, width: cardPt.width, height: Self.headerHeightPt),
            title: resolvedTitle,
            steps: steps,
            palette: palette
        )

        // 2. Vertically stitched step cards
        var currentY = Self.headerHeightPt
        let totalSteps = steps.count
        for (idx, step) in steps.enumerated() {
            var indexedStep = step
            indexedStep.index = idx + 1
            if let cardImage = frameRenderer.renderFrameCard(
                step: indexedStep,
                totalSteps: totalSteps,
                options: options
            ) {
                let targetRect = CGRect(x: 0, y: currentY, width: cardPt.width, height: cardPt.height)
                ctx.saveGState()
                ctx.translateBy(x: targetRect.minX, y: targetRect.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(cardImage, in: CGRect(origin: .zero, size: targetRect.size))
                ctx.restoreGState()
            }
            currentY += cardPt.height + Self.frameSpacingPt
        }

        // 3. Restrained bottom watermark bar (`点哪生哪 · SOP Film`)
        let footerRect = CGRect(
            x: 0,
            y: totalHeightPt - Self.footerHeightPt,
            width: cardPt.width,
            height: Self.footerHeightPt
        )
        drawWatermarkFooter(in: ctx, rect: footerRect, palette: palette)

        return ctx.makeImage()
    }

    /// Renders and encodes the long-strip poster directly into `@2x` PNG `Data` (144 DPI metadata).
    public func exportLongStripPNGData(
        steps: [SOPStepEvent],
        documentTitle: String? = nil,
        options: FilmRenderOptions = FilmRenderOptions()
    ) -> Data? {
        guard let image = renderLongStrip(steps: steps, documentTitle: documentTitle, options: options) else {
            return nil
        }
        return Self.encodePNG(image, dpi: 72.0 * options.scale)
    }

    /// Encodes a `CGImage` into PNG `Data` with optional DPI metadata.
    public static func encodePNG(_ image: CGImage, dpi: CGFloat = 144.0) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        let properties: [CFString: Any] = [
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi
        ]
        CGImageDestinationAddImage(dest, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    /// Writes PNG image data to the macOS system clipboard (`NSPasteboard.general`) so it pastes
    /// crisply into Feishu, Notion, Slack, WeChat, Linear, Keynote, and Preview.
    @MainActor
    @discardableResult
    public static func copyPNGToPasteboard(_ pngData: Data) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let wrotePNG = pasteboard.setData(pngData, forType: .png)
        if let nsImage = NSImage(data: pngData), let tiff = nsImage.tiffRepresentation {
            pasteboard.setData(tiff, forType: .tiff)
        }
        return wrotePNG
    }

    // MARK: - Header & Footer Drawing

    private func resolveDocumentTitle(custom: String?, steps: [SOPStepEvent]) -> String {
        if let custom = custom?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        if let firstApp = steps.first?.windowContext.appName, !firstApp.isEmpty {
            return "\(firstApp) 操作指南"
        }
        return "操作步骤胶片指南"
    }

    private func drawCoverHeader(
        in ctx: CGContext,
        rect: CGRect,
        title: String,
        steps: [SOPStepEvent],
        palette: FilmThemePalette
    ) {
        let padX: CGFloat = 36

        // Subtle accent top bar
        ctx.saveGState()
        ctx.setFillColor(palette.accent.cgColor)
        ctx.fill(CGRect(x: padX, y: 24, width: 32, height: 3.5))
        ctx.restoreGState()

        // Main title
        drawText(
            title,
            at: CGPoint(x: padX, y: 36),
            size: 23,
            weight: .bold,
            color: palette.primaryText.cgColor,
            monospace: false,
            in: ctx
        )

        // Metadata line: step count · app list · date
        let uniqueApps = Array(NSOrderedSet(array: steps.map(\.windowContext.appName).filter { !$0.isEmpty }))
            .compactMap { $0 as? String }
            .prefix(3)
            .joined(separator: " / ")
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm"
        let dateStr = dateFormatter.string(from: Date())
        let meta = "共 \(steps.count) 步\(uniqueApps.isEmpty ? "" : " · \(uniqueApps)") · \(dateStr)"

        drawText(
            meta,
            at: CGPoint(x: padX, y: 72),
            size: 12,
            weight: .medium,
            color: palette.secondaryText.cgColor,
            monospace: false,
            in: ctx
        )

        // Right-aligned film roll tag
        let rollTag = "SOP FILM · @2X"
        let tagRect = CGRect(x: rect.width - padX - 118, y: 38, width: 118, height: 26)
        let tagPath = CGPath(roundedRect: tagRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.saveGState()
        ctx.setFillColor(palette.pillBackground.cgColor)
        ctx.setStrokeColor(palette.accent.withAlpha(0.35).cgColor)
        ctx.setLineWidth(1)
        ctx.addPath(tagPath)
        ctx.drawPath(using: .fillStroke)
        ctx.restoreGState()

        drawCenteredText(
            rollTag,
            in: tagRect,
            size: 10.5,
            weight: .bold,
            color: palette.pillText.cgColor,
            monospace: true,
            in: ctx
        )

        // Hairline divider
        ctx.saveGState()
        ctx.setFillColor(palette.slateBorder.cgColor)
        ctx.fill(CGRect(x: padX, y: rect.height - 1, width: rect.width - padX * 2, height: 1))
        ctx.restoreGState()
    }

    private func drawWatermarkFooter(in ctx: CGContext, rect: CGRect, palette: FilmThemePalette) {
        let padX: CGFloat = 36
        ctx.saveGState()
        ctx.setFillColor(palette.slateBorder.cgColor)
        ctx.fill(CGRect(x: padX, y: rect.minY, width: rect.width - padX * 2, height: 1))
        ctx.restoreGState()

        drawCenteredText(
            "点哪生哪 · SOP Film",
            in: rect,
            size: 11.5,
            weight: .medium,
            color: palette.secondaryText.withAlpha(0.75).cgColor,
            monospace: false,
            in: ctx
        )
    }

    // MARK: - Text Helpers

    private enum FontWeight { case medium, bold }

    private func makeFont(size: CGFloat, weight: FontWeight, monospace: Bool) -> CTFont {
        if monospace {
            return CTFontCreateWithName((weight == .bold ? "Menlo-Bold" : "Menlo-Regular") as CFString, size, nil)
        }
        return CTFontCreateWithName((weight == .bold ? "PingFangSC-Semibold" : "PingFangSC-Medium") as CFString, size, nil)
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
        let attrs: [CFString: Any] = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color]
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
        let attrs: [CFString: Any] = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color]
        let attrStr = CFAttributedStringCreate(nil, string as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(line, [])
        let textH = CTFontGetAscent(font) + CTFontGetDescent(font)
        drawText(
            string,
            at: CGPoint(x: rect.midX - bounds.width * 0.5, y: rect.midY - textH * 0.5),
            size: size,
            weight: weight,
            color: color,
            monospace: monospace,
            in: ctx
        )
    }
}

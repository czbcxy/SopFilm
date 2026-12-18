import CoreGraphics
import Foundation

/// Corner placement for the Radar PiP Minimap, ordered by default tie-break priority.
public enum MinimapCorner: String, Codable, Sendable, CaseIterable {
    case bottomRight
    case bottomLeft
    case topRight
    case topLeft

    /// Priority order specified by design: `bottomRight > bottomLeft > topRight > topLeft`.
    public static let priorityOrder: [MinimapCorner] = [
        .bottomRight,
        .bottomLeft,
        .topRight,
        .topLeft
    ]
}

/// Radar PiP minimap geometry in logical viewport coordinates.
public struct MinimapPlacement: Equatable, Sendable {
    public var corner: MinimapCorner
    public var rectInViewportPt: CGRect
    /// Crop box normalized relative to `windowBoundsNorm` (`[0, 1]`).
    public var highlightRectInWindowNorm: CGRect

    public init(
        corner: MinimapCorner,
        rectInViewportPt: CGRect,
        highlightRectInWindowNorm: CGRect
    ) {
        self.corner = corner
        self.rectInViewportPt = rectInViewportPt
        self.highlightRectInWindowNorm = highlightRectInWindowNorm
    }
}

/// Positioned sensitive region mapped into viewport coordinates.
public struct ViewportSensitiveRegion: Identifiable, Equatable, Sendable {
    public var id: UUID { region.id }
    public var region: SensitiveRegion
    public var rectInViewportPt: CGRect

    public init(region: SensitiveRegion, rectInViewportPt: CGRect) {
        self.region = region
        self.rectInViewportPt = rectInViewportPt
    }
}

/// Complete deterministic output of smart local close-up framing.
public struct FramingResult: Equatable, Sendable {
    public var viewMode: StepViewMode
    public var aspectRatio: FilmAspectRatio
    public var viewportSizePt: CGSize
    public var cropRectNorm: CGRect
    public var cropRectPt: CGRect
    public var windowRectPt: CGRect
    /// Where the cropped image draws inside the viewport (full viewport normally; centered if letterboxed).
    public var viewportContentRectPt: CGRect
    public var zoomFactor: CGFloat
    public var needsBackdropLetterbox: Bool
    public var minimap: MinimapPlacement?
    public var targetRectInViewportPt: CGRect
    public var pointerInViewportPt: CGPoint
    public var dragEndInViewportPt: CGPoint?
    public var sensitiveRegionsInViewport: [ViewportSensitiveRegion]
    /// Number of sibling controls bisected after anti-bisection adjustment (useful for diagnostics/tests).
    public var bisectedSiblingCount: Int

    public init(
        viewMode: StepViewMode = .closeup,
        aspectRatio: FilmAspectRatio,
        viewportSizePt: CGSize,
        cropRectNorm: CGRect,
        cropRectPt: CGRect,
        windowRectPt: CGRect,
        viewportContentRectPt: CGRect,
        zoomFactor: CGFloat,
        needsBackdropLetterbox: Bool,
        minimap: MinimapPlacement?,
        targetRectInViewportPt: CGRect,
        pointerInViewportPt: CGPoint,
        dragEndInViewportPt: CGPoint?,
        sensitiveRegionsInViewport: [ViewportSensitiveRegion],
        bisectedSiblingCount: Int
    ) {
        self.viewMode = viewMode
        self.aspectRatio = aspectRatio
        self.viewportSizePt = viewportSizePt
        self.cropRectNorm = cropRectNorm
        self.cropRectPt = cropRectPt
        self.windowRectPt = windowRectPt
        self.viewportContentRectPt = viewportContentRectPt
        self.zoomFactor = zoomFactor
        self.needsBackdropLetterbox = needsBackdropLetterbox
        self.minimap = minimap
        self.targetRectInViewportPt = targetRectInViewportPt
        self.pointerInViewportPt = pointerInViewportPt
        self.dragEndInViewportPt = dragEndInViewportPt
        self.sensitiveRegionsInViewport = sensitiveRegionsInViewport
        self.bisectedSiblingCount = bisectedSiblingCount
    }
}

/// Pure deterministic smart local close-up framing engine (Barrier 2).
public enum FramingEngine {

    /// Hard cap on magnification so crisp UI fonts never blur (`minCropWidth = 720 / 1.6 = 450pt`).
    public static let maxZoom: CGFloat = 1.6
    /// Minimum target clearance from crop edge when target is not hugging the window outer border.
    public static let edgeClearancePt: CGFloat = 32.0
    /// Distance threshold below which a control is considered hugging the outer window edge.
    public static let outerEdgeHugThresholdPt: CGFloat = 16.0
    /// Maximum adjustment window for sibling anti-bisection snapping.
    public static let siblingSnapRadiusPt: CGFloat = 20.0
    /// Crop-to-window area ratio threshold below which the radar minimap is enabled.
    public static let minimapAreaRatioThreshold: CGFloat = 0.45
    /// Minimap width as a fraction of viewport width (`22%`).
    public static let minimapWidthFraction: CGFloat = 0.22

    /// Computes the deterministic framing layout for an `SOPStepEvent`.
    public static func computeFraming(
        for event: SOPStepEvent,
        aspectRatio: FilmAspectRatio = .ratio16x10,
        viewMode: StepViewMode? = nil
    ) -> FramingResult {
        let effectiveViewMode = viewMode ?? event.viewModeOverride ?? .closeup
        let viewportSize = aspectRatio.viewportSizePt
        let targetAspect = aspectRatio.aspectRatioValue
        let frameSizePt = event.frameSizePt
        let fullFrameRectPt = CGRect(origin: .zero, size: frameSizePt)

        // Convert normalized inputs into logical points of framePre.
        var winRectPt = CoordinateNormalizer.denormalizeRectToLogical(
            event.windowContext.windowBoundsNorm,
            frameSizePx: event.frameSizePx,
            scaleFactor: event.scaleFactor
        ).intersection(fullFrameRectPt)
        if winRectPt.isNull || winRectPt.width < 16 || winRectPt.height < 16 {
            winRectPt = fullFrameRectPt
        }

        let targetRectPt = CoordinateNormalizer.denormalizeRectToLogical(
            event.targetRectNorm.rect,
            frameSizePx: event.frameSizePx,
            scaleFactor: event.scaleFactor
        )
        let pointerPt = CoordinateNormalizer.denormalizePointToLogical(
            event.pointerNorm,
            frameSizePx: event.frameSizePx,
            scaleFactor: event.scaleFactor
        )
        let dragEndPt = event.dragEndNorm.map {
            CoordinateNormalizer.denormalizePointToLogical(
                $0,
                frameSizePx: event.frameSizePx,
                scaleFactor: event.scaleFactor
            )
        }

        // For drag gestures, expand subject bounding box to cover drag start & end points.
        var subjectRectPt = targetRectPt
        if event.gesture == .drag, let endPt = dragEndPt {
            let dragBox = CGRect(
                x: min(pointerPt.x, endPt.x),
                y: min(pointerPt.y, endPt.y),
                width: abs(endPt.x - pointerPt.x),
                height: abs(endPt.y - pointerPt.y)
            ).insetBy(dx: -12, dy: -12)
            subjectRectPt = subjectRectPt.union(dragBox).intersection(winRectPt)
        }

        let siblingRectsPt: [CGRect] = event.siblingRectsNorm.map {
            CoordinateNormalizer.denormalizeRectToLogical(
                $0,
                frameSizePx: event.frameSizePx,
                scaleFactor: event.scaleFactor
            )
        }.filter { sibling in
            sibling.width >= 4 && sibling.height >= 4 && !isEffectivelySameRect(sibling, subjectRectPt)
        }

        let minCropW = viewportSize.width / maxZoom   // 450pt
        let minCropH = viewportSize.height / maxZoom  // 281.25pt (16:10) or 337.5pt (4:3)

        let cropRectPt: CGRect
        let viewportContentRectPt: CGRect
        let zoomFactor: CGFloat
        let needsBackdropLetterbox: Bool
        let finalBisectedCount: Int

        if effectiveViewMode == .full {
            cropRectPt = winRectPt
            let scaleX = viewportSize.width / max(winRectPt.width, 1)
            let scaleY = viewportSize.height / max(winRectPt.height, 1)
            let scale = min(scaleX, scaleY)
            zoomFactor = scale
            let drawnW = winRectPt.width * scale
            let drawnH = winRectPt.height * scale
            viewportContentRectPt = CGRect(
                x: (viewportSize.width - drawnW) * 0.5,
                y: (viewportSize.height - drawnH) * 0.5,
                width: drawnW,
                height: drawnH
            )
            needsBackdropLetterbox = abs(drawnW - viewportSize.width) > 0.5 || abs(drawnH - viewportSize.height) > 0.5
            finalBisectedCount = 0
        } else if winRectPt.width < minCropW || winRectPt.height < minCropH {
            // Source window is smaller than minimum crisp crop dimensions:
            // preserve complete source window and center on studio backdrop.
            cropRectPt = winRectPt
            let scaleX = viewportSize.width / max(winRectPt.width, 1)
            let scaleY = viewportSize.height / max(winRectPt.height, 1)
            let scale = min(min(scaleX, scaleY), maxZoom)
            zoomFactor = scale
            let drawnW = winRectPt.width * scale
            let drawnH = winRectPt.height * scale
            viewportContentRectPt = CGRect(
                x: (viewportSize.width - drawnW) * 0.5,
                y: (viewportSize.height - drawnH) * 0.5,
                width: drawnW,
                height: drawnH
            )
            needsBackdropLetterbox = true
            finalBisectedCount = 0
        } else {
            // Semantic breathing expansion:
            // padX = max(bw * 0.85, 140pt), padY = max(bh * 1.4, 100pt)
            let padX = max(subjectRectPt.width * 0.85, 140.0)
            let padY = max(subjectRectPt.height * 1.4, 100.0)

            var desiredW = max(subjectRectPt.width + 2.0 * padX, minCropW)
            var desiredH = max(subjectRectPt.height + 2.0 * padY, minCropH)

            // Enforce exact viewport aspect ratio while expanding (never shrinking below desired).
            if desiredW / desiredH < targetAspect {
                desiredW = desiredH * targetAspect
            } else {
                desiredH = desiredW / targetAspect
            }

            // Clamp dimensions to fit inside the source window while preserving exact aspect ratio.
            let maxFitW = min(winRectPt.width, winRectPt.height * targetAspect)
            if desiredW > maxFitW {
                desiredW = maxFitW
                desiredH = desiredW / targetAspect
            }
            // Guarantee hard Zoom_max <= 1.6x invariant.
            desiredW = max(desiredW, minCropW)
            desiredH = desiredW / targetAspect

            // Visual gravity anchor: 0.7 * Center(B) + 0.3 * P (or manual focus override).
            let anchorPt: CGPoint
            if let customFocus = event.customFocusNorm {
                anchorPt = CoordinateNormalizer.denormalizePointToLogical(
                    customFocus,
                    frameSizePx: event.frameSizePx,
                    scaleFactor: event.scaleFactor
                )
            } else {
                anchorPt = CGPoint(
                    x: 0.7 * subjectRectPt.midX + 0.3 * pointerPt.x,
                    y: 0.7 * subjectRectPt.midY + 0.3 * pointerPt.y
                )
            }

            // Default align anchor to viewport (0.50, 0.48).
            let originX = anchorPt.x - desiredW * 0.50
            let originY = anchorPt.y - desiredH * 0.48

            var candidate = CGRect(x: originX, y: originY, width: desiredW, height: desiredH)

            // 1. Clamp to window bounds.
            candidate = clampRect(candidate, inside: winRectPt)

            // 2. Enforce 32pt clearance from crop edges when not manually panning
            //    and when control is not hugging the window outer border (<16pt).
            if event.customFocusNorm == nil {
                candidate = enforceTargetClearance(
                    cropRect: candidate,
                    targetRect: subjectRectPt,
                    windowRect: winRectPt
                )
            }

            // 3. Anti-bisection snap against sibling controls within ±20pt.
            if event.customFocusNorm == nil && !siblingRectsPt.isEmpty {
                candidate = avoidSiblingBisection(
                    cropRect: candidate,
                    targetRect: subjectRectPt,
                    windowRect: winRectPt,
                    siblings: siblingRectsPt
                )
            }

            cropRectPt = candidate
            viewportContentRectPt = CGRect(origin: .zero, size: viewportSize)
            zoomFactor = viewportSize.width / max(cropRectPt.width, 1)
            needsBackdropLetterbox = false
            finalBisectedCount = countBisectedSiblings(cropRect: cropRectPt, siblings: siblingRectsPt)
        }

        // Helper mapping logical points of framePre into viewport coordinates.
        func mapPointToViewport(_ pt: CGPoint) -> CGPoint {
            let nx = (pt.x - cropRectPt.minX) / max(cropRectPt.width, 1e-6)
            let ny = (pt.y - cropRectPt.minY) / max(cropRectPt.height, 1e-6)
            return CGPoint(
                x: viewportContentRectPt.minX + nx * viewportContentRectPt.width,
                y: viewportContentRectPt.minY + ny * viewportContentRectPt.height
            )
        }

        func mapRectToViewport(_ rect: CGRect) -> CGRect {
            let p1 = mapPointToViewport(CGPoint(x: rect.minX, y: rect.minY))
            let p2 = mapPointToViewport(CGPoint(x: rect.maxX, y: rect.maxY))
            return CGRect(
                x: min(p1.x, p2.x),
                y: min(p1.y, p2.y),
                width: abs(p2.x - p1.x),
                height: abs(p2.y - p1.y)
            )
        }

        let targetInViewport = mapRectToViewport(targetRectPt)
        let pointerInViewport = mapPointToViewport(pointerPt)
        let dragEndInViewport = dragEndPt.map(mapPointToViewport)

        // Map sensitive regions that intersect the viewport.
        let viewportBounds = CGRect(origin: .zero, size: viewportSize)
        let sensitiveInViewport: [ViewportSensitiveRegion] = event.sensitiveRectsNorm.compactMap { region in
            let regionPt = CoordinateNormalizer.denormalizeRectToLogical(
                region.rect,
                frameSizePx: event.frameSizePx,
                scaleFactor: event.scaleFactor
            )
            let mapped = mapRectToViewport(regionPt)
            let clipped = mapped.intersection(viewportBounds)
            guard !clipped.isNull, clipped.width >= 2, clipped.height >= 2 else {
                return nil
            }
            return ViewportSensitiveRegion(region: region, rectInViewportPt: clipped)
        }

        // Radar PiP Minimap when cropArea / windowArea < 0.45 (skipped in full-screen overview mode).
        let minimap = effectiveViewMode == .full
            ? nil
            : computeMinimap(
                cropRectPt: cropRectPt,
                windowRectPt: winRectPt,
                viewportSize: viewportSize,
                targetInViewport: targetInViewport,
                needsBackdropLetterbox: needsBackdropLetterbox
            )

        let cropRectNorm = CoordinateNormalizer.normalizeLogicalRect(
            cropRectPt,
            frameSizePt: frameSizePt,
            clampToUnit: true
        )

        return FramingResult(
            viewMode: effectiveViewMode,
            aspectRatio: aspectRatio,
            viewportSizePt: viewportSize,
            cropRectNorm: cropRectNorm,
            cropRectPt: cropRectPt,
            windowRectPt: winRectPt,
            viewportContentRectPt: viewportContentRectPt,
            zoomFactor: zoomFactor,
            needsBackdropLetterbox: needsBackdropLetterbox,
            minimap: minimap,
            targetRectInViewportPt: targetInViewport,
            pointerInViewportPt: pointerInViewport,
            dragEndInViewportPt: dragEndInViewport,
            sensitiveRegionsInViewport: sensitiveInViewport,
            bisectedSiblingCount: finalBisectedCount
        )
    }

    /// Computes a new clamped manual focus point in `[0, 1]` `framePre` coordinates after
    /// dragging the preview viewport by `deltaViewportNorm` (natural pan: dragging right shifts
    /// the focus window left).
    public static func nudgedFocusNorm(
        for step: SOPStepEvent,
        aspectRatio: FilmAspectRatio,
        deltaViewportNorm: CGSize
    ) -> CGPoint {
        let framing = computeFraming(for: step, aspectRatio: aspectRatio)
        let baseFocus: CGPoint
        if let existing = step.customFocusNorm {
            baseFocus = existing
        } else {
            // Align with default anchor viewport position (0.50, 0.48) so the first drag step has zero jump.
            baseFocus = CGPoint(
                x: framing.cropRectNorm.minX + framing.cropRectNorm.width * 0.50,
                y: framing.cropRectNorm.minY + framing.cropRectNorm.height * 0.48
            )
        }

        let newX = min(max(baseFocus.x - deltaViewportNorm.width * framing.cropRectNorm.width, 0.0), 1.0)
        let newY = min(max(baseFocus.y - deltaViewportNorm.height * framing.cropRectNorm.height, 0.0), 1.0)
        return CGPoint(x: newX, y: newY)
    }

    // MARK: - Clamping & Clearance

    private static func clampRect(_ rect: CGRect, inside container: CGRect) -> CGRect {
        let minX = container.minX
        let maxX = max(container.minX, container.maxX - rect.width)
        let minY = container.minY
        let maxY = max(container.minY, container.maxY - rect.height)
        return CGRect(
            x: min(max(rect.minX, minX), maxX),
            y: min(max(rect.minY, minY), maxY),
            width: rect.width,
            height: rect.height
        )
    }

    private static func enforceTargetClearance(
        cropRect: CGRect,
        targetRect: CGRect,
        windowRect: CGRect
    ) -> CGRect {
        var x = cropRect.minX
        var y = cropRect.minY
        let w = cropRect.width
        let h = cropRect.height

        let leftDistToWin = targetRect.minX - windowRect.minX
        let rightDistToWin = windowRect.maxX - targetRect.maxX
        let topDistToWin = targetRect.minY - windowRect.minY
        let bottomDistToWin = windowRect.maxY - targetRect.maxY

        // Only enforce 32pt clearance on sides where target isn't hugging outer window edge (<16pt).
        if leftDistToWin >= outerEdgeHugThresholdPt {
            let desiredMaxOriginX = targetRect.minX - edgeClearancePt
            if x > desiredMaxOriginX {
                x = max(windowRect.minX, desiredMaxOriginX)
            }
        }
        if rightDistToWin >= outerEdgeHugThresholdPt {
            let desiredMinOriginX = (targetRect.maxX + edgeClearancePt) - w
            if x < desiredMinOriginX {
                x = min(windowRect.maxX - w, desiredMinOriginX)
            }
        }
        if topDistToWin >= outerEdgeHugThresholdPt {
            let desiredMaxOriginY = targetRect.minY - edgeClearancePt
            if y > desiredMaxOriginY {
                y = max(windowRect.minY, desiredMaxOriginY)
            }
        }
        if bottomDistToWin >= outerEdgeHugThresholdPt {
            let desiredMinOriginY = (targetRect.maxY + edgeClearancePt) - h
            if y < desiredMinOriginY {
                y = min(windowRect.maxY - h, desiredMinOriginY)
            }
        }

        return clampRect(CGRect(x: x, y: y, width: w, height: h), inside: windowRect)
    }

    // MARK: - Sibling Anti-Bisection (±20pt Snap)

    private static func avoidSiblingBisection(
        cropRect: CGRect,
        targetRect: CGRect,
        windowRect: CGRect,
        siblings: [CGRect]
    ) -> CGRect {
        let initialScore = bisectionScore(cropRect: cropRect, siblings: siblings)
        guard initialScore.count > 0 else { return cropRect }

        // Build targeted candidate shifts dx, dy in [-20, +20]pt to snap crop edges to sibling gaps.
        let gap: CGFloat = 4.0
        var candidateDXs: [CGFloat] = [0]
        var candidateDYs: [CGFloat] = [0]

        for sibling in siblings where isBisected(sibling, by: cropRect) {
            // Left edge cuts sibling: shift left to include whole sibling or right to exclude it.
            if cropRect.minX > sibling.minX + 1 && cropRect.minX < sibling.maxX - 1 {
                candidateDXs.append(sibling.minX - gap - cropRect.minX)
                candidateDXs.append(sibling.maxX + gap - cropRect.minX)
            }
            // Right edge cuts sibling.
            if cropRect.maxX > sibling.minX + 1 && cropRect.maxX < sibling.maxX - 1 {
                candidateDXs.append(sibling.maxX + gap - cropRect.maxX)
                candidateDXs.append(sibling.minX - gap - cropRect.maxX)
            }
            // Top edge cuts sibling.
            if cropRect.minY > sibling.minY + 1 && cropRect.minY < sibling.maxY - 1 {
                candidateDYs.append(sibling.minY - gap - cropRect.minY)
                candidateDYs.append(sibling.maxY + gap - cropRect.minY)
            }
            // Bottom edge cuts sibling.
            if cropRect.maxY > sibling.minY + 1 && cropRect.maxY < sibling.maxY - 1 {
                candidateDYs.append(sibling.maxY + gap - cropRect.maxY)
                candidateDYs.append(sibling.minY - gap - cropRect.maxY)
            }
        }

        // Also include coarse boundary offsets within ±20pt.
        candidateDXs.append(contentsOf: [-20, -12, -6, 6, 12, 20])
        candidateDYs.append(contentsOf: [-20, -12, -6, 6, 12, 20])

        let validDXs = deduplicateOffsets(
            candidateDXs.filter { abs($0) <= siblingSnapRadiusPt }
        )
        let validDYs = deduplicateOffsets(
            candidateDYs.filter { abs($0) <= siblingSnapRadiusPt }
        )

        var bestRect = cropRect
        var bestCount = initialScore.count
        var bestPenalty = initialScore.penalty
        var bestShiftCost: CGFloat = 0

        for dx in validDXs {
            for dy in validDYs {
                let shifted = cropRect.offsetBy(dx: dx, dy: dy)
                // Must remain strictly within window bounds (within floating-point epsilon).
                guard shifted.minX >= windowRect.minX - 0.5,
                      shifted.maxX <= windowRect.maxX + 0.5,
                      shifted.minY >= windowRect.minY - 0.5,
                      shifted.maxY <= windowRect.maxY + 0.5
                else {
                    continue
                }

                // Must keep target safely inside clearance bounds.
                guard preservesTargetClearance(cropRect: shifted, targetRect: targetRect, windowRect: windowRect) else {
                    continue
                }

                let score = bisectionScore(cropRect: shifted, siblings: siblings)
                let shiftCost = abs(dx) + abs(dy)

                let isBetter: Bool
                if score.count != bestCount {
                    isBetter = score.count < bestCount
                } else if abs(score.penalty - bestPenalty) > 0.5 {
                    isBetter = score.penalty < bestPenalty
                } else {
                    isBetter = shiftCost < bestShiftCost
                }

                if isBetter {
                    bestRect = clampRect(shifted, inside: windowRect)
                    bestCount = score.count
                    bestPenalty = score.penalty
                    bestShiftCost = shiftCost
                }
            }
        }

        return bestRect
    }

    private static func preservesTargetClearance(
        cropRect: CGRect,
        targetRect: CGRect,
        windowRect: CGRect
    ) -> Bool {
        let minLeft = (targetRect.minX - windowRect.minX >= outerEdgeHugThresholdPt) ? edgeClearancePt : 0
        let minRight = (windowRect.maxX - targetRect.maxX >= outerEdgeHugThresholdPt) ? edgeClearancePt : 0
        let minTop = (targetRect.minY - windowRect.minY >= outerEdgeHugThresholdPt) ? edgeClearancePt : 0
        let minBottom = (windowRect.maxY - targetRect.maxY >= outerEdgeHugThresholdPt) ? edgeClearancePt : 0

        return (targetRect.minX - cropRect.minX) >= minLeft - 0.5
            && (cropRect.maxX - targetRect.maxX) >= minRight - 0.5
            && (targetRect.minY - cropRect.minY) >= minTop - 0.5
            && (cropRect.maxY - targetRect.maxY) >= minBottom - 0.5
    }

    public static func countBisectedSiblings(cropRect: CGRect, siblings: [CGRect]) -> Int {
        siblings.reduce(0) { count, sibling in
            count + (isBisected(sibling, by: cropRect) ? 1 : 0)
        }
    }

    private static func bisectionScore(cropRect: CGRect, siblings: [CGRect]) -> (count: Int, penalty: CGFloat) {
        var count = 0
        var penalty: CGFloat = 0
        for sibling in siblings {
            if isBisected(sibling, by: cropRect) {
                count += 1
                let inter = sibling.intersection(cropRect)
                let area = sibling.width * sibling.height
                let interArea = inter.width * inter.height
                // Worst cut is 50/50 split; measure how close to middle cut it is.
                let ratio = area > 0 ? interArea / area : 0
                penalty += min(ratio, 1.0 - ratio) * 2.0
            }
        }
        return (count, penalty)
    }

    /// Returns true if `cropRect` slices through the interior of `sibling` (partially in, partially out).
    private static func isBisected(_ sibling: CGRect, by cropRect: CGRect) -> Bool {
        let inter = sibling.intersection(cropRect)
        guard !inter.isNull, inter.width > 2.0, inter.height > 2.0 else {
            return false
        }
        // Fully contained inside cropRect -> NOT bisected.
        let fullyContained = sibling.minX >= cropRect.minX - 1.5
            && sibling.maxX <= cropRect.maxX + 1.5
            && sibling.minY >= cropRect.minY - 1.5
            && sibling.maxY <= cropRect.maxY + 1.5
        if fullyContained {
            return false
        }
        // Sibling completely surrounds cropRect (like a container panel) -> not a sibling control cut.
        let surroundsCrop = sibling.minX <= cropRect.minX
            && sibling.maxX >= cropRect.maxX
            && sibling.minY <= cropRect.minY
            && sibling.maxY >= cropRect.maxY
        if surroundsCrop {
            return false
        }
        return true
    }

    private static func deduplicateOffsets(_ values: [CGFloat]) -> [CGFloat] {
        var result: [CGFloat] = []
        for value in values {
            if !result.contains(where: { abs($0 - value) < 0.5 }) {
                result.append(value)
            }
        }
        return result
    }

    private static func isEffectivelySameRect(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 3
            && abs(a.minY - b.minY) < 3
            && abs(a.width - b.width) < 3
            && abs(a.height - b.height) < 3
    }

    // MARK: - Radar PiP Minimap

    private static func computeMinimap(
        cropRectPt: CGRect,
        windowRectPt: CGRect,
        viewportSize: CGSize,
        targetInViewport: CGRect,
        needsBackdropLetterbox: Bool
    ) -> MinimapPlacement? {
        guard !needsBackdropLetterbox else { return nil }
        let windowArea = windowRectPt.width * windowRectPt.height
        let cropArea = cropRectPt.width * cropRectPt.height
        guard windowArea > 0, (cropArea / windowArea) < minimapAreaRatioThreshold else {
            return nil
        }

        let minimapW = viewportSize.width * minimapWidthFraction
        let winAspect = windowRectPt.height / max(windowRectPt.width, 1)
        let minimapH = min(max(minimapW * winAspect, 64.0), viewportSize.height * 0.30)
        let margin: CGFloat = 14.0

        func rect(for corner: MinimapCorner) -> CGRect {
            switch corner {
            case .bottomRight:
                return CGRect(
                    x: viewportSize.width - minimapW - margin,
                    y: viewportSize.height - minimapH - margin,
                    width: minimapW,
                    height: minimapH
                )
            case .bottomLeft:
                return CGRect(
                    x: margin,
                    y: viewportSize.height - minimapH - margin,
                    width: minimapW,
                    height: minimapH
                )
            case .topRight:
                return CGRect(
                    x: viewportSize.width - minimapW - margin,
                    y: margin,
                    width: minimapW,
                    height: minimapH
                )
            case .topLeft:
                return CGRect(
                    x: margin,
                    y: margin,
                    width: minimapW,
                    height: minimapH
                )
            }
        }

        let focusCenter = CGPoint(x: targetInViewport.midX, y: targetInViewport.midY)
        let paddedTarget = targetInViewport.insetBy(dx: -10, dy: -10)

        var chosenCorner: MinimapCorner = .bottomRight
        var chosenRect: CGRect = rect(for: .bottomRight)
        var bestNonOverlapping = false
        var bestDistance: CGFloat = -1

        for corner in MinimapCorner.priorityOrder {
            let candidateRect = rect(for: corner)
            let nonOverlapping = !candidateRect.intersects(paddedTarget)
            let center = CGPoint(x: candidateRect.midX, y: candidateRect.midY)
            let dist = hypot(center.x - focusCenter.x, center.y - focusCenter.y)

            let better: Bool
            if nonOverlapping != bestNonOverlapping {
                better = nonOverlapping
            } else {
                // Strictly greater than `bestDistance + 1.0` preserves priorityOrder on ties.
                better = dist > bestDistance + 1.0
            }

            if better {
                chosenCorner = corner
                chosenRect = candidateRect
                bestNonOverlapping = nonOverlapping
                bestDistance = dist
            }
        }

        let highlightNorm = CGRect(
            x: (cropRectPt.minX - windowRectPt.minX) / max(windowRectPt.width, 1),
            y: (cropRectPt.minY - windowRectPt.minY) / max(windowRectPt.height, 1),
            width: cropRectPt.width / max(windowRectPt.width, 1),
            height: cropRectPt.height / max(windowRectPt.height, 1)
        )

        return MinimapPlacement(
            corner: chosenCorner,
            rectInViewportPt: chosenRect,
            highlightRectInWindowNorm: highlightNorm
        )
    }
}

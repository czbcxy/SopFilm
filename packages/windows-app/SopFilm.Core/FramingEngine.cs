using System;
using System.Collections.Generic;

namespace SopFilm.Core;

public enum MinimapCorner
{
    BottomRight,
    BottomLeft,
    TopRight,
    TopLeft
}

public sealed record MinimapPlacement(
    MinimapCorner Corner,
    RectD RectInViewportPt,
    RectD HighlightRectInWindowNorm);

public sealed record ViewportSensitiveRegion(
    SensitiveRegion Region,
    RectD RectInViewportPt);

public sealed record FramingResult(
    FilmAspectRatio AspectRatio,
    SizeD ViewportSizePt,
    RectD CropRectNorm,
    RectD CropRectPt,
    RectD WindowRectPt,
    RectD ViewportContentRectPt,
    double ZoomFactor,
    bool NeedsBackdropLetterbox,
    MinimapPlacement? Minimap,
    RectD TargetRectInViewportPt,
    PointD PointerInViewportPt,
    PointD? DragEndInViewportPt,
    IReadOnlyList<ViewportSensitiveRegion> SensitiveRegionsInViewport,
    int BisectedSiblingCount);

/// <summary>
/// Pure deterministic smart local close-up framing engine:
/// - 16:10 (720x450pt) and 4:3 (720x540pt)
/// - Hard Zoom_max = 1.6x cap (minCropWidth = 450pt)
/// - 32pt anti-edge-clipping clearance (relaxed when hugging outer border &lt; 16pt)
/// - +/-20pt sibling anti-bisection snapping
/// - Radar PiP minimap when cropArea / windowArea &lt; 0.45 with 4-corner avoidance
/// </summary>
public static class FramingEngine
{
    public const double MaxZoom = 1.6;
    public const double EdgeClearancePt = 32.0;
    public const double OuterEdgeHugThresholdPt = 16.0;
    public const double SiblingSnapRadiusPt = 20.0;
    public const double MinimapAreaRatioThreshold = 0.45;
    public const double MinimapWidthFraction = 0.22;

    public static readonly MinimapCorner[] MinimapPriorityOrder =
    {
        MinimapCorner.BottomRight,
        MinimapCorner.BottomLeft,
        MinimapCorner.TopRight,
        MinimapCorner.TopLeft
    };

    public static FramingResult ComputeFraming(
        SopStepEvent step,
        FilmAspectRatio aspectRatio = FilmAspectRatio.Ratio16x10)
    {
        SizeD viewportSize = aspectRatio.ViewportSizePt();
        double targetAspect = aspectRatio.AspectRatioValue();
        SizeD frameSizePt = step.FrameSizePt;
        RectD fullFrameRectPt = new(0.0, 0.0, frameSizePt.Width, frameSizePt.Height);

        RectD winRectPt = CoordinateNormalizer
            .DenormalizeRectToLogical(step.WindowContext.WindowBoundsNorm, step.FrameSizePx, step.ScaleFactor)
            .Intersect(fullFrameRectPt);
        if (winRectPt.IsEmpty || winRectPt.Width < 16.0 || winRectPt.Height < 16.0)
        {
            winRectPt = fullFrameRectPt;
        }

        RectD targetRectPt = CoordinateNormalizer.DenormalizeRectToLogical(
            step.TargetRectNorm.Rect,
            step.FrameSizePx,
            step.ScaleFactor);
        PointD pointerPt = CoordinateNormalizer.DenormalizePointToLogical(
            step.PointerNorm,
            step.FrameSizePx,
            step.ScaleFactor);
        PointD? dragEndPt = step.DragEndNorm.HasValue
            ? CoordinateNormalizer.DenormalizePointToLogical(step.DragEndNorm.Value, step.FrameSizePx, step.ScaleFactor)
            : null;

        RectD subjectRectPt = targetRectPt;
        if (step.Gesture == StepGesture.Drag && dragEndPt.HasValue)
        {
            PointD endPt = dragEndPt.Value;
            RectD dragBox = new RectD(
                Math.Min(pointerPt.X, endPt.X),
                Math.Min(pointerPt.Y, endPt.Y),
                Math.Abs(endPt.X - pointerPt.X),
                Math.Abs(endPt.Y - pointerPt.Y)).Inset(-12.0, -12.0);
            subjectRectPt = subjectRectPt.Union(dragBox).Intersect(winRectPt);
        }

        List<RectD> siblingRectsPt = new();
        foreach (RectD siblingNorm in step.SiblingRectsNorm)
        {
            RectD sibling = CoordinateNormalizer.DenormalizeRectToLogical(siblingNorm, step.FrameSizePx, step.ScaleFactor);
            if (sibling.Width >= 4.0 && sibling.Height >= 4.0 && !IsEffectivelySameRect(sibling, subjectRectPt))
            {
                siblingRectsPt.Add(sibling);
            }
        }

        double minCropW = viewportSize.Width / MaxZoom;  // 450pt
        double minCropH = viewportSize.Height / MaxZoom; // 281.25pt (16:10) or 337.5pt (4:3)

        RectD cropRectPt;
        RectD viewportContentRectPt;
        double zoomFactor;
        bool needsBackdropLetterbox;
        int finalBisectedCount;

        if (winRectPt.Width < minCropW || winRectPt.Height < minCropH)
        {
            cropRectPt = winRectPt;
            double scaleX = viewportSize.Width / Math.Max(winRectPt.Width, 1.0);
            double scaleY = viewportSize.Height / Math.Max(winRectPt.Height, 1.0);
            double scale = Math.Min(Math.Min(scaleX, scaleY), MaxZoom);
            zoomFactor = scale;
            double drawnW = winRectPt.Width * scale;
            double drawnH = winRectPt.Height * scale;
            viewportContentRectPt = new RectD(
                (viewportSize.Width - drawnW) * 0.5,
                (viewportSize.Height - drawnH) * 0.5,
                drawnW,
                drawnH);
            needsBackdropLetterbox = true;
            finalBisectedCount = 0;
        }
        else
        {
            double padX = Math.Max(subjectRectPt.Width * 0.85, 140.0);
            double padY = Math.Max(subjectRectPt.Height * 1.4, 100.0);

            double desiredW = Math.Max(subjectRectPt.Width + 2.0 * padX, minCropW);
            double desiredH = Math.Max(subjectRectPt.Height + 2.0 * padY, minCropH);

            if (desiredW / desiredH < targetAspect)
            {
                desiredW = desiredH * targetAspect;
            }
            else
            {
                desiredH = desiredW / targetAspect;
            }

            double maxFitW = Math.Min(winRectPt.Width, winRectPt.Height * targetAspect);
            if (desiredW > maxFitW)
            {
                desiredW = maxFitW;
                desiredH = desiredW / targetAspect;
            }

            desiredW = Math.Max(desiredW, minCropW);
            desiredH = desiredW / targetAspect;

            PointD anchorPt = step.CustomFocusNorm.HasValue
                ? CoordinateNormalizer.DenormalizePointToLogical(step.CustomFocusNorm.Value, step.FrameSizePx, step.ScaleFactor)
                : new PointD(
                    0.7 * subjectRectPt.MidX + 0.3 * pointerPt.X,
                    0.7 * subjectRectPt.MidY + 0.3 * pointerPt.Y);

            double originX = anchorPt.X - desiredW * 0.50;
            double originY = anchorPt.Y - desiredH * 0.48;

            RectD candidate = new(originX, originY, desiredW, desiredH);
            candidate = ClampRect(candidate, winRectPt);

            if (!step.CustomFocusNorm.HasValue)
            {
                candidate = EnforceTargetClearance(candidate, subjectRectPt, winRectPt);
            }

            if (!step.CustomFocusNorm.HasValue && siblingRectsPt.Count > 0)
            {
                candidate = AvoidSiblingBisection(candidate, subjectRectPt, winRectPt, siblingRectsPt);
            }

            cropRectPt = candidate;
            viewportContentRectPt = new RectD(0.0, 0.0, viewportSize.Width, viewportSize.Height);
            zoomFactor = viewportSize.Width / Math.Max(cropRectPt.Width, 1.0);
            needsBackdropLetterbox = false;
            finalBisectedCount = CountBisectedSiblings(cropRectPt, siblingRectsPt);
        }

        PointD MapPointToViewport(PointD pt)
        {
            double nx = (pt.X - cropRectPt.MinX) / Math.Max(cropRectPt.Width, 1e-6);
            double ny = (pt.Y - cropRectPt.MinY) / Math.Max(cropRectPt.Height, 1e-6);
            return new PointD(
                viewportContentRectPt.MinX + nx * viewportContentRectPt.Width,
                viewportContentRectPt.MinY + ny * viewportContentRectPt.Height);
        }

        RectD MapRectToViewport(RectD rect)
        {
            PointD p1 = MapPointToViewport(new PointD(rect.MinX, rect.MinY));
            PointD p2 = MapPointToViewport(new PointD(rect.MaxX, rect.MaxY));
            return new RectD(
                Math.Min(p1.X, p2.X),
                Math.Min(p1.Y, p2.Y),
                Math.Abs(p2.X - p1.X),
                Math.Abs(p2.Y - p1.Y));
        }

        RectD targetInViewport = MapRectToViewport(targetRectPt);
        PointD pointerInViewport = MapPointToViewport(pointerPt);
        PointD? dragEndInViewport = dragEndPt.HasValue ? MapPointToViewport(dragEndPt.Value) : null;

        RectD viewportBounds = new(0.0, 0.0, viewportSize.Width, viewportSize.Height);
        List<ViewportSensitiveRegion> sensitiveInViewport = new();
        foreach (SensitiveRegion region in step.SensitiveRectsNorm)
        {
            RectD regionPt = CoordinateNormalizer.DenormalizeRectToLogical(region.Rect, step.FrameSizePx, step.ScaleFactor);
            RectD mapped = MapRectToViewport(regionPt);
            RectD clipped = mapped.Intersect(viewportBounds);
            if (!clipped.IsEmpty && clipped.Width >= 2.0 && clipped.Height >= 2.0)
            {
                sensitiveInViewport.Add(new ViewportSensitiveRegion(region, clipped));
            }
        }

        MinimapPlacement? minimap = ComputeMinimap(
            cropRectPt,
            winRectPt,
            viewportSize,
            targetInViewport,
            needsBackdropLetterbox);

        RectD cropRectNorm = CoordinateNormalizer.NormalizeLogicalRect(cropRectPt, frameSizePt, clampToUnit: true);

        return new FramingResult(
            aspectRatio,
            viewportSize,
            cropRectNorm,
            cropRectPt,
            winRectPt,
            viewportContentRectPt,
            zoomFactor,
            needsBackdropLetterbox,
            minimap,
            targetInViewport,
            pointerInViewport,
            dragEndInViewport,
            sensitiveInViewport,
            finalBisectedCount);
    }

    public static PointD NudgedFocusNorm(SopStepEvent step, FilmAspectRatio aspectRatio, SizeD deltaViewportNorm)
    {
        FramingResult framing = ComputeFraming(step, aspectRatio);
        PointD baseFocus = step.CustomFocusNorm ?? new PointD(
            framing.CropRectNorm.MinX + framing.CropRectNorm.Width * 0.50,
            framing.CropRectNorm.MinY + framing.CropRectNorm.Height * 0.48);

        double newX = Math.Clamp(baseFocus.X - deltaViewportNorm.Width * framing.CropRectNorm.Width, 0.0, 1.0);
        double newY = Math.Clamp(baseFocus.Y - deltaViewportNorm.Height * framing.CropRectNorm.Height, 0.0, 1.0);
        return new PointD(newX, newY);
    }

    public static int CountBisectedSiblings(RectD cropRect, IReadOnlyList<RectD> siblings)
    {
        int count = 0;
        for (int i = 0; i < siblings.Count; i++)
        {
            if (IsBisected(siblings[i], cropRect))
            {
                count++;
            }
        }

        return count;
    }

    private static RectD ClampRect(RectD rect, RectD container)
    {
        double minX = container.MinX;
        double maxX = Math.Max(container.MinX, container.MaxX - rect.Width);
        double minY = container.MinY;
        double maxY = Math.Max(container.MinY, container.MaxY - rect.Height);
        return new RectD(
            Math.Clamp(rect.MinX, minX, maxX),
            Math.Clamp(rect.MinY, minY, maxY),
            rect.Width,
            rect.Height);
    }

    private static RectD EnforceTargetClearance(RectD cropRect, RectD targetRect, RectD windowRect)
    {
        double x = cropRect.MinX;
        double y = cropRect.MinY;
        double w = cropRect.Width;
        double h = cropRect.Height;

        double leftDistToWin = targetRect.MinX - windowRect.MinX;
        double rightDistToWin = windowRect.MaxX - targetRect.MaxX;
        double topDistToWin = targetRect.MinY - windowRect.MinY;
        double bottomDistToWin = windowRect.MaxY - targetRect.MaxY;

        if (leftDistToWin >= OuterEdgeHugThresholdPt)
        {
            double desiredMaxOriginX = targetRect.MinX - EdgeClearancePt;
            if (x > desiredMaxOriginX)
            {
                x = Math.Max(windowRect.MinX, desiredMaxOriginX);
            }
        }

        if (rightDistToWin >= OuterEdgeHugThresholdPt)
        {
            double desiredMinOriginX = (targetRect.MaxX + EdgeClearancePt) - w;
            if (x < desiredMinOriginX)
            {
                x = Math.Min(windowRect.MaxX - w, desiredMinOriginX);
            }
        }

        if (topDistToWin >= OuterEdgeHugThresholdPt)
        {
            double desiredMaxOriginY = targetRect.MinY - EdgeClearancePt;
            if (y > desiredMaxOriginY)
            {
                y = Math.Max(windowRect.MinY, desiredMaxOriginY);
            }
        }

        if (bottomDistToWin >= OuterEdgeHugThresholdPt)
        {
            double desiredMinOriginY = (targetRect.MaxY + EdgeClearancePt) - h;
            if (y < desiredMinOriginY)
            {
                y = Math.Min(windowRect.MaxY - h, desiredMinOriginY);
            }
        }

        return ClampRect(new RectD(x, y, w, h), windowRect);
    }

    private static RectD AvoidSiblingBisection(
        RectD cropRect,
        RectD targetRect,
        RectD windowRect,
        IReadOnlyList<RectD> siblings)
    {
        (int count, double penalty) initialScore = BisectionScore(cropRect, siblings);
        if (initialScore.count == 0)
        {
            return cropRect;
        }

        const double gap = 4.0;
        List<double> candidateDXs = new() { 0.0 };
        List<double> candidateDYs = new() { 0.0 };

        foreach (RectD sibling in siblings)
        {
            if (!IsBisected(sibling, cropRect))
            {
                continue;
            }

            if (cropRect.MinX > sibling.MinX + 1.0 && cropRect.MinX < sibling.MaxX - 1.0)
            {
                candidateDXs.Add(sibling.MinX - gap - cropRect.MinX);
                candidateDXs.Add(sibling.MaxX + gap - cropRect.MinX);
            }

            if (cropRect.MaxX > sibling.MinX + 1.0 && cropRect.MaxX < sibling.MaxX - 1.0)
            {
                candidateDXs.Add(sibling.MaxX + gap - cropRect.MaxX);
                candidateDXs.Add(sibling.MinX - gap - cropRect.MaxX);
            }

            if (cropRect.MinY > sibling.MinY + 1.0 && cropRect.MinY < sibling.MaxY - 1.0)
            {
                candidateDYs.Add(sibling.MinY - gap - cropRect.MinY);
                candidateDYs.Add(sibling.MaxY + gap - cropRect.MinY);
            }

            if (cropRect.MaxY > sibling.MinY + 1.0 && cropRect.MaxY < sibling.MaxY - 1.0)
            {
                candidateDYs.Add(sibling.MaxY + gap - cropRect.MaxY);
                candidateDYs.Add(sibling.MinY - gap - cropRect.MaxY);
            }
        }

        double[] coarse = { -20.0, -12.0, -6.0, 6.0, 12.0, 20.0 };
        candidateDXs.AddRange(coarse);
        candidateDYs.AddRange(coarse);

        List<double> validDXs = DeduplicateOffsets(candidateDXs, SiblingSnapRadiusPt);
        List<double> validDYs = DeduplicateOffsets(candidateDYs, SiblingSnapRadiusPt);

        RectD bestRect = cropRect;
        int bestCount = initialScore.count;
        double bestPenalty = initialScore.penalty;
        double bestShiftCost = 0.0;

        foreach (double dx in validDXs)
        {
            foreach (double dy in validDYs)
            {
                RectD shifted = cropRect.Offset(dx, dy);
                if (shifted.MinX < windowRect.MinX - 0.5
                    || shifted.MaxX > windowRect.MaxX + 0.5
                    || shifted.MinY < windowRect.MinY - 0.5
                    || shifted.MaxY > windowRect.MaxY + 0.5)
                {
                    continue;
                }

                if (!PreservesTargetClearance(shifted, targetRect, windowRect))
                {
                    continue;
                }

                (int count, double penalty) score = BisectionScore(shifted, siblings);
                double shiftCost = Math.Abs(dx) + Math.Abs(dy);

                bool isBetter;
                if (score.count != bestCount)
                {
                    isBetter = score.count < bestCount;
                }
                else if (Math.Abs(score.penalty - bestPenalty) > 0.5)
                {
                    isBetter = score.penalty < bestPenalty;
                }
                else
                {
                    isBetter = shiftCost < bestShiftCost;
                }

                if (isBetter)
                {
                    bestRect = ClampRect(shifted, windowRect);
                    bestCount = score.count;
                    bestPenalty = score.penalty;
                    bestShiftCost = shiftCost;
                }
            }
        }

        return bestRect;
    }

    private static bool PreservesTargetClearance(RectD cropRect, RectD targetRect, RectD windowRect)
    {
        double minLeft = (targetRect.MinX - windowRect.MinX >= OuterEdgeHugThresholdPt) ? EdgeClearancePt : 0.0;
        double minRight = (windowRect.MaxX - targetRect.MaxX >= OuterEdgeHugThresholdPt) ? EdgeClearancePt : 0.0;
        double minTop = (targetRect.MinY - windowRect.MinY >= OuterEdgeHugThresholdPt) ? EdgeClearancePt : 0.0;
        double minBottom = (windowRect.MaxY - targetRect.MaxY >= OuterEdgeHugThresholdPt) ? EdgeClearancePt : 0.0;

        return (targetRect.MinX - cropRect.MinX) >= minLeft - 0.5
            && (cropRect.MaxX - targetRect.MaxX) >= minRight - 0.5
            && (targetRect.MinY - cropRect.MinY) >= minTop - 0.5
            && (cropRect.MaxY - targetRect.MaxY) >= minBottom - 0.5;
    }

    private static (int count, double penalty) BisectionScore(RectD cropRect, IReadOnlyList<RectD> siblings)
    {
        int count = 0;
        double penalty = 0.0;
        foreach (RectD sibling in siblings)
        {
            if (IsBisected(sibling, cropRect))
            {
                count++;
                RectD inter = sibling.Intersect(cropRect);
                double area = sibling.Area;
                double ratio = area > 0.0 ? inter.Area / area : 0.0;
                penalty += Math.Min(ratio, 1.0 - ratio) * 2.0;
            }
        }

        return (count, penalty);
    }

    private static bool IsBisected(RectD sibling, RectD cropRect)
    {
        RectD inter = sibling.Intersect(cropRect);
        if (inter.IsEmpty || inter.Width <= 2.0 || inter.Height <= 2.0)
        {
            return false;
        }

        bool fullyContained = sibling.MinX >= cropRect.MinX - 1.5
            && sibling.MaxX <= cropRect.MaxX + 1.5
            && sibling.MinY >= cropRect.MinY - 1.5
            && sibling.MaxY <= cropRect.MaxY + 1.5;
        if (fullyContained)
        {
            return false;
        }

        bool surroundsCrop = sibling.MinX <= cropRect.MinX
            && sibling.MaxX >= cropRect.MaxX
            && sibling.MinY <= cropRect.MinY
            && sibling.MaxY >= cropRect.MaxY;
        if (surroundsCrop)
        {
            return false;
        }

        return true;
    }

    private static List<double> DeduplicateOffsets(List<double> values, double maxAbs)
    {
        List<double> result = new();
        foreach (double value in values)
        {
            if (Math.Abs(value) > maxAbs)
            {
                continue;
            }

            bool exists = false;
            for (int i = 0; i < result.Count; i++)
            {
                if (Math.Abs(result[i] - value) < 0.5)
                {
                    exists = true;
                    break;
                }
            }

            if (!exists)
            {
                result.Add(value);
            }
        }

        return result;
    }

    private static bool IsEffectivelySameRect(RectD a, RectD b) =>
        Math.Abs(a.MinX - b.MinX) < 3.0
        && Math.Abs(a.MinY - b.MinY) < 3.0
        && Math.Abs(a.Width - b.Width) < 3.0
        && Math.Abs(a.Height - b.Height) < 3.0;

    private static MinimapPlacement? ComputeMinimap(
        RectD cropRectPt,
        RectD windowRectPt,
        SizeD viewportSize,
        RectD targetInViewport,
        bool needsBackdropLetterbox)
    {
        if (needsBackdropLetterbox)
        {
            return null;
        }

        double windowArea = windowRectPt.Area;
        double cropArea = cropRectPt.Area;
        if (windowArea <= 0.0 || (cropArea / windowArea) >= MinimapAreaRatioThreshold)
        {
            return null;
        }

        double minimapW = viewportSize.Width * MinimapWidthFraction;
        double winAspect = windowRectPt.Height / Math.Max(windowRectPt.Width, 1.0);
        double minimapH = Math.Min(Math.Max(minimapW * winAspect, 64.0), viewportSize.Height * 0.30);
        const double margin = 14.0;

        RectD RectForCorner(MinimapCorner corner) => corner switch
        {
            MinimapCorner.BottomRight => new RectD(viewportSize.Width - minimapW - margin, viewportSize.Height - minimapH - margin, minimapW, minimapH),
            MinimapCorner.BottomLeft => new RectD(margin, viewportSize.Height - minimapH - margin, minimapW, minimapH),
            MinimapCorner.TopRight => new RectD(viewportSize.Width - minimapW - margin, margin, minimapW, minimapH),
            MinimapCorner.TopLeft => new RectD(margin, margin, minimapW, minimapH),
            _ => new RectD(viewportSize.Width - minimapW - margin, viewportSize.Height - minimapH - margin, minimapW, minimapH)
        };

        PointD focusCenter = new(targetInViewport.MidX, targetInViewport.MidY);
        RectD paddedTarget = targetInViewport.Inset(-10.0, -10.0);

        MinimapCorner chosenCorner = MinimapCorner.BottomRight;
        RectD chosenRect = RectForCorner(MinimapCorner.BottomRight);
        bool bestNonOverlapping = false;
        double bestDistance = -1.0;

        foreach (MinimapCorner corner in MinimapPriorityOrder)
        {
            RectD candidateRect = RectForCorner(corner);
            bool nonOverlapping = !candidateRect.Intersects(paddedTarget);
            double dx = candidateRect.MidX - focusCenter.X;
            double dy = candidateRect.MidY - focusCenter.Y;
            double dist = Math.Sqrt(dx * dx + dy * dy);

            bool better = nonOverlapping != bestNonOverlapping
                ? nonOverlapping
                : dist > bestDistance + 1.0;

            if (better)
            {
                chosenCorner = corner;
                chosenRect = candidateRect;
                bestNonOverlapping = nonOverlapping;
                bestDistance = dist;
            }
        }

        RectD highlightNorm = new(
            (cropRectPt.MinX - windowRectPt.MinX) / Math.Max(windowRectPt.Width, 1.0),
            (cropRectPt.MinY - windowRectPt.MinY) / Math.Max(windowRectPt.Height, 1.0),
            cropRectPt.Width / Math.Max(windowRectPt.Width, 1.0),
            cropRectPt.Height / Math.Max(windowRectPt.Height, 1.0));

        return new MinimapPlacement(chosenCorner, chosenRect, highlightNorm);
    }
}

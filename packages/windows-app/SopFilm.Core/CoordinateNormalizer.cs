using System;

namespace SopFilm.Core;

/// <summary>
/// Deterministic coordinate transforms between display screen coordinates (including
/// negative secondary monitor origins and heterogeneous DPI scaling) and [0, 1]
/// normalized coordinates relative to the top-left of framePre.
/// </summary>
public static class CoordinateNormalizer
{
    public static PointD NormalizePoint(PointD globalPoint, RectD displayBounds, bool clampToUnit = true)
    {
        if (displayBounds.Width <= 0.0 || displayBounds.Height <= 0.0)
        {
            return PointD.Zero;
        }

        double nx = (globalPoint.X - displayBounds.MinX) / displayBounds.Width;
        double ny = (globalPoint.Y - displayBounds.MinY) / displayBounds.Height;
        if (clampToUnit)
        {
            nx = Math.Clamp(nx, 0.0, 1.0);
            ny = Math.Clamp(ny, 0.0, 1.0);
        }

        return new PointD(nx, ny);
    }

    public static RectD NormalizeRect(RectD globalRect, RectD displayBounds, bool clampToUnit = true)
    {
        if (displayBounds.Width <= 0.0 || displayBounds.Height <= 0.0)
        {
            return RectD.Zero;
        }

        RectD std = globalRect.Standardized();
        if (std.IsEmpty)
        {
            return RectD.Zero;
        }

        double minX = (std.MinX - displayBounds.MinX) / displayBounds.Width;
        double minY = (std.MinY - displayBounds.MinY) / displayBounds.Height;
        double maxX = (std.MaxX - displayBounds.MinX) / displayBounds.Width;
        double maxY = (std.MaxY - displayBounds.MinY) / displayBounds.Height;

        if (clampToUnit)
        {
            minX = Math.Clamp(minX, 0.0, 1.0);
            minY = Math.Clamp(minY, 0.0, 1.0);
            maxX = Math.Clamp(maxX, 0.0, 1.0);
            maxY = Math.Clamp(maxY, 0.0, 1.0);
        }

        return new RectD(minX, minY, Math.Max(0.0, maxX - minX), Math.Max(0.0, maxY - minY));
    }

    public static PointD DenormalizePointToPixels(PointD normPoint, SizeD frameSizePx) =>
        new(normPoint.X * frameSizePx.Width, normPoint.Y * frameSizePx.Height);

    public static RectD DenormalizeRectToPixels(RectD normRect, SizeD frameSizePx) =>
        new(
            normRect.MinX * frameSizePx.Width,
            normRect.MinY * frameSizePx.Height,
            normRect.Width * frameSizePx.Width,
            normRect.Height * frameSizePx.Height);

    public static PointD DenormalizePointToLogical(PointD normPoint, SizeD frameSizePx, double scaleFactor)
    {
        double scale = Math.Max(scaleFactor, 1.0);
        return new PointD(
            normPoint.X * (frameSizePx.Width / scale),
            normPoint.Y * (frameSizePx.Height / scale));
    }

    public static RectD DenormalizeRectToLogical(RectD normRect, SizeD frameSizePx, double scaleFactor)
    {
        double scale = Math.Max(scaleFactor, 1.0);
        double logicalW = frameSizePx.Width / scale;
        double logicalH = frameSizePx.Height / scale;
        return new RectD(
            normRect.MinX * logicalW,
            normRect.MinY * logicalH,
            normRect.Width * logicalW,
            normRect.Height * logicalH);
    }

    public static RectD NormalizeLogicalRect(RectD logicalRectPt, SizeD frameSizePt, bool clampToUnit = true) =>
        NormalizeRect(logicalRectPt, new RectD(0.0, 0.0, frameSizePt.Width, frameSizePt.Height), clampToUnit);
}

using System;

namespace SopFilm.Core;

/// <summary>
/// Platform-independent 2D point in double precision (top-left origin).
/// </summary>
public readonly record struct PointD(double X, double Y)
{
    public static readonly PointD Zero = new(0.0, 0.0);
}

/// <summary>
/// Platform-independent 2D size in double precision.
/// </summary>
public readonly record struct SizeD(double Width, double Height)
{
    public static readonly SizeD Zero = new(0.0, 0.0);
}

/// <summary>
/// Platform-independent 2D rectangle in double precision (top-left origin).
/// </summary>
public readonly record struct RectD(double X, double Y, double Width, double Height)
{
    public static readonly RectD Zero = new(0.0, 0.0, 0.0, 0.0);
    public static readonly RectD Empty = new(double.PositiveInfinity, double.PositiveInfinity, 0.0, 0.0);

    public bool IsEmpty => double.IsPositiveInfinity(X) || double.IsPositiveInfinity(Y) || Width <= 0.0 || Height <= 0.0;

    public double MinX => X;
    public double MinY => Y;
    public double MaxX => X + Width;
    public double MaxY => Y + Height;
    public double MidX => X + Width * 0.5;
    public double MidY => Y + Height * 0.5;
    public double Area => IsEmpty ? 0.0 : Width * Height;

    public RectD Standardized()
    {
        if (double.IsPositiveInfinity(X) || double.IsPositiveInfinity(Y))
        {
            return Empty;
        }

        double x = Width >= 0 ? X : X + Width;
        double y = Height >= 0 ? Y : Y + Height;
        return new RectD(x, y, Math.Abs(Width), Math.Abs(Height));
    }

    public RectD Offset(double dx, double dy) => IsEmpty ? Empty : new RectD(X + dx, Y + dy, Width, Height);

    public RectD Inset(double dx, double dy)
    {
        if (IsEmpty)
        {
            return Empty;
        }

        double newW = Width - 2.0 * dx;
        double newH = Height - 2.0 * dy;
        if (newW < 0.0 || newH < 0.0)
        {
            return Empty;
        }

        return new RectD(X + dx, Y + dy, newW, newH);
    }

    public RectD Intersect(RectD other)
    {
        if (IsEmpty || other.IsEmpty)
        {
            return Empty;
        }

        double minX = Math.Max(MinX, other.MinX);
        double minY = Math.Max(MinY, other.MinY);
        double maxX = Math.Min(MaxX, other.MaxX);
        double maxY = Math.Min(MaxY, other.MaxY);

        if (maxX <= minX || maxY <= minY)
        {
            return Empty;
        }

        return new RectD(minX, minY, maxX - minX, maxY - minY);
    }

    public bool Intersects(RectD other) => !Intersect(other).IsEmpty;

    public RectD Union(RectD other)
    {
        if (IsEmpty)
        {
            return other;
        }

        if (other.IsEmpty)
        {
            return this;
        }

        double minX = Math.Min(MinX, other.MinX);
        double minY = Math.Min(MinY, other.MinY);
        double maxX = Math.Max(MaxX, other.MaxX);
        double maxY = Math.Max(MaxY, other.MaxY);
        return new RectD(minX, minY, maxX - minX, maxY - minY);
    }
}

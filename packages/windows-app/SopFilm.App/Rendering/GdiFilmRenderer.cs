using System;
using System.Globalization;
using System.Linq;
using Gdi = System.Drawing;
using Gdi2D = System.Drawing.Drawing2D;
using GdiImaging = System.Drawing.Imaging;
using GdiText = System.Drawing.Text;
using SopFilm.Core;

namespace SopFilm.App.Rendering;

/// <summary>
/// GDI+ 5-layer @2x film-poster frame renderer matching the 4 curated SopFilm themes:
/// Layer 1: Poster backing board (36pt padding, gradient, film grain, sprocket holes, dual soft shadow)
/// Layer 2: Spotlight vignette viewport (12pt radius, letterbox dot-grid if needed, bicubic crop, 14% vignette)
/// Layer 3: Precision focus ring + drag trajectory + click ripples + crisp vector cursor + step badge
/// Layer 4: Frosted-glass privacy masks + Radar PiP minimap in optimal corner
/// Layer 5: Film slate bar (01 / 04 counter, Chinese step title, app badge, shortcut capsule)
/// </summary>
internal static class GdiFilmRenderer
{
    private static readonly Lazy<Gdi.Bitmap> GrainTile = new(CreateGrainTile);

    public static Gdi.Bitmap RenderFrameCard(
        SopStepEvent step,
        Gdi.Bitmap? sourceImage,
        int totalSteps,
        FilmRenderOptions options,
        FramingResult? precomputedFraming = null)
    {
        FramingResult framing = precomputedFraming ?? FramingEngine.ComputeFraming(step, options.AspectRatio);
        SizeD cardPt = options.CardSizePt;
        int widthPx = Math.Max((int)options.CardSizePx.Width, 1);
        int heightPx = Math.Max((int)options.CardSizePx.Height, 1);

        Gdi.Bitmap canvas = new(widthPx, heightPx, GdiImaging.PixelFormat.Format32bppArgb);
        canvas.SetResolution((float)(72.0 * options.Scale), (float)(72.0 * options.Scale));

        using Gdi.Graphics g = Gdi.Graphics.FromImage(canvas);
        ConfigureHighQuality(g);
        g.ScaleTransform((float)options.Scale, (float)options.Scale);

        FilmThemePalette palette = FilmThemePalette.ForTheme(options.Theme);
        Gdi.RectangleF fullRect = new(0f, 0f, (float)cardPt.Width, (float)cardPt.Height);
        Gdi.RectangleF viewportRect = new(
            (float)options.OuterPaddingPt,
            (float)options.OuterPaddingPt,
            (float)framing.ViewportSizePt.Width,
            (float)framing.ViewportSizePt.Height);

        // LAYER 1: Poster Backing Board
        DrawLayer1BackingBoard(g, fullRect, viewportRect, palette);

        // LAYER 2..4 inside Viewport local space
        Gdi2D.GraphicsState vpState = g.Save();
        g.TranslateTransform(viewportRect.X, viewportRect.Y);
        Gdi.RectangleF localViewport = new(0f, 0f, viewportRect.Width, viewportRect.Height);

        DrawLayer2Viewport(g, localViewport, sourceImage, framing, palette);
        DrawPrivacyMasks(g, localViewport, sourceImage, framing, palette);
        DrawLayer3FocusAndCursor(g, localViewport, step, framing, palette);

        if (framing.Minimap is not null)
        {
            DrawRadarMinimap(g, framing.Minimap, sourceImage, step, palette);
        }

        DrawViewportInnerRim(g, localViewport, palette);
        g.Restore(vpState);

        // LAYER 5: Film Slate Bar
        Gdi.RectangleF slateRect = new(
            viewportRect.X,
            viewportRect.Bottom + (float)options.SlateGapPt,
            viewportRect.Width,
            (float)options.SlateBarHeightPt);
        DrawLayer5SlateBar(g, slateRect, step, totalSteps, palette);

        return canvas;
    }

    internal static void ConfigureHighQuality(Gdi.Graphics g)
    {
        g.SmoothingMode = Gdi2D.SmoothingMode.AntiAlias;
        g.InterpolationMode = Gdi2D.InterpolationMode.HighQualityBicubic;
        g.PixelOffsetMode = Gdi2D.PixelOffsetMode.HighQuality;
        g.CompositingQuality = Gdi2D.CompositingQuality.HighQuality;
        g.TextRenderingHint = GdiText.TextRenderingHint.AntiAliasGridFit;
    }

    private static void DrawLayer1BackingBoard(
        Gdi.Graphics g,
        Gdi.RectangleF rect,
        Gdi.RectangleF viewportRect,
        FilmThemePalette palette)
    {
        using (Gdi2D.LinearGradientBrush grad = new(
            new Gdi.RectangleF(rect.X, rect.Y, Math.Max(rect.Width, 1f), Math.Max(rect.Height, 1f)),
            ToColor(palette.BackgroundTop),
            ToColor(palette.BackgroundBottom),
            45f))
        {
            g.FillRectangle(grad, rect);
        }

        // Aurora ambient glow orb
        if (palette.Id == FilmThemeId.AuroraStudio)
        {
            Gdi.RectangleF orbRect = new(rect.Width * 0.18f - 280f, rect.Height * 0.15f - 280f, 560f, 560f);
            using Gdi2D.GraphicsPath orbPath = new();
            orbPath.AddEllipse(orbRect);
            using Gdi2D.PathGradientBrush pgb = new(orbPath)
            {
                CenterColor = Gdi.Color.FromArgb(42, 56, 189, 248),
                SurroundColors = new[] { Gdi.Color.FromArgb(0, 56, 189, 248) }
            };
            g.FillPath(pgb, orbPath);
        }

        // Subtle tiled monochrome grain
        if (palette.GrainOpacity > 0.005)
        {
            using GdiImaging.ImageAttributes attrs = new();
            GdiImaging.ColorMatrix cm = new()
            {
                Matrix00 = 1f,
                Matrix11 = 1f,
                Matrix22 = 1f,
                Matrix33 = (float)palette.GrainOpacity,
                Matrix44 = 1f
            };
            attrs.SetColorMatrix(cm, GdiImaging.ColorMatrixFlag.Default, GdiImaging.ColorAdjustType.Bitmap);

            Gdi.Bitmap tile = GrainTile.Value;
            const int tileSize = 128;
            for (float y = 0; y < rect.Height; y += tileSize)
            {
                for (float x = 0; x < rect.Width; x += tileSize)
                {
                    g.DrawImage(
                        tile,
                        new Gdi.Rectangle((int)x, (int)y, tileSize, tileSize),
                        0, 0, tile.Width, tile.Height,
                        Gdi.GraphicsUnit.Pixel,
                        attrs);
                }
            }
        }

        // Sprocket holes for Darkroom Silver
        if (palette.HasSprocketHoles)
        {
            DrawSprocketHoles(g, rect);
        }

        // Dual soft shadow behind viewport
        DrawSoftShadow(g, viewportRect, 12f, offsetY: 14f, spread: 14f, palette.ViewportShadow.WithAlpha(palette.ViewportShadow.A * 0.30));
        DrawSoftShadow(g, viewportRect, 12f, offsetY: 5f, spread: 5f, palette.ViewportShadow.WithAlpha(palette.ViewportShadow.A * 0.45));
    }

    private static void DrawSoftShadow(
        Gdi.Graphics g,
        Gdi.RectangleF rect,
        float radius,
        float offsetY,
        float spread,
        RgbaColor shadowColor)
    {
        const int layers = 4;
        for (int i = layers; i >= 1; i--)
        {
            float frac = (float)i / layers;
            float expand = spread * frac;
            Gdi.RectangleF sRect = new(
                rect.X - expand,
                rect.Y + offsetY * frac - expand * 0.3f,
                rect.Width + expand * 2f,
                rect.Height + expand * 1.6f);
            double alpha = shadowColor.A * (1.0 - frac * 0.65) / layers * 1.8;
            using Gdi2D.GraphicsPath path = RoundedRect(sRect, radius + expand * 0.4f);
            using Gdi.SolidBrush brush = new(ToColor(shadowColor.WithAlpha(alpha)));
            g.FillPath(brush, path);
        }
    }

    private static void DrawSprocketHoles(Gdi.Graphics g, Gdi.RectangleF cardRect)
    {
        const float holeW = 10f;
        const float holeH = 16f;
        const float stepY = 34f;
        const float leftX = 11f;
        float rightX = cardRect.Width - 11f - holeW;

        using Gdi.SolidBrush fill = new(Gdi.Color.FromArgb(166, 8, 8, 10));
        using Gdi.Pen stroke = new(Gdi.Color.FromArgb(20, 255, 255, 255), 0.75f);

        for (float y = 18f; y + holeH < cardRect.Height - 12f; y += stepY)
        {
            foreach (float x in new[] { leftX, rightX })
            {
                using Gdi2D.GraphicsPath path = RoundedRect(new Gdi.RectangleF(x, y, holeW, holeH), 2.5f);
                g.FillPath(fill, path);
                g.DrawPath(stroke, path);
            }
        }
    }

    private static void DrawLayer2Viewport(
        Gdi.Graphics g,
        Gdi.RectangleF viewportRect,
        Gdi.Bitmap? sourceImage,
        FramingResult framing,
        FilmThemePalette palette)
    {
        Gdi2D.GraphicsState state = g.Save();
        using Gdi2D.GraphicsPath clipPath = RoundedRect(viewportRect, 12f);
        g.SetClip(clipPath);

        using (Gdi.SolidBrush backdrop = new(ToColor(palette.LetterboxBackdrop)))
        {
            g.FillRectangle(backdrop, viewportRect);
        }

        if (framing.NeedsBackdropLetterbox)
        {
            using Gdi.SolidBrush dotBrush = new(ToColor(palette.LetterboxDot));
            for (float y = 9f; y < viewportRect.Height; y += 18f)
            {
                for (float x = 9f; x < viewportRect.Width; x += 18f)
                {
                    g.FillEllipse(dotBrush, x - 1f, y - 1f, 2f, 2f);
                }
            }
        }

        if (sourceImage is not null && sourceImage.Width > 0 && sourceImage.Height > 0)
        {
            Gdi.RectangleF srcCrop = ClampSourceRect(
                (float)(framing.CropRectNorm.MinX * sourceImage.Width),
                (float)(framing.CropRectNorm.MinY * sourceImage.Height),
                (float)(framing.CropRectNorm.Width * sourceImage.Width),
                (float)(framing.CropRectNorm.Height * sourceImage.Height),
                sourceImage.Width,
                sourceImage.Height);

            Gdi.RectangleF dstRect = ToRectF(framing.ViewportContentRectPt);
            if (framing.NeedsBackdropLetterbox)
            {
                DrawSoftShadow(g, dstRect, 6f, 6f, 8f, new RgbaColor(0, 0, 0, 0.35));
            }

            g.DrawImage(sourceImage, dstRect, srcCrop, Gdi.GraphicsUnit.Pixel);
        }

        // Subtle 14% radial spotlight vignette outside expanded target
        Gdi.RectangleF expandedTarget = ToRectF(framing.TargetRectInViewportPt.Inset(-20.0, -20.0));
        float cx = expandedTarget.X + expandedTarget.Width * 0.5f;
        float cy = expandedTarget.Y + expandedTarget.Height * 0.5f;
        float innerR = Math.Max((float)Math.Sqrt(expandedTarget.Width * expandedTarget.Width * 0.25 + expandedTarget.Height * expandedTarget.Height * 0.25), 44f);
        float maxCorner = Math.Max(
            Dist(cx, cy, 0, 0),
            Math.Max(
                Dist(cx, cy, viewportRect.Width, 0),
                Math.Max(Dist(cx, cy, 0, viewportRect.Height), Dist(cx, cy, viewportRect.Width, viewportRect.Height))));
        float outerR = Math.Max(maxCorner, innerR + 80f);

        using (Gdi2D.GraphicsPath vigPath = new())
        {
            vigPath.AddEllipse(cx - outerR, cy - outerR, outerR * 2f, outerR * 2f);
            using Gdi2D.PathGradientBrush pgb = new(vigPath);
            float innerStop = Math.Clamp(1f - (innerR / outerR), 0.05f, 0.92f);
            Gdi2D.ColorBlend blend = new(3)
            {
                Positions = new[] { 0.0f, innerStop, 1.0f },
                Colors = new[]
                {
                    Gdi.Color.FromArgb(36, 0, 0, 0),
                    Gdi.Color.FromArgb(0, 0, 0, 0),
                    Gdi.Color.FromArgb(0, 0, 0, 0)
                }
            };
            pgb.InterpolationColors = blend;
            g.FillRectangle(pgb, viewportRect);
        }

        g.Restore(state);
    }

    private static void DrawViewportInnerRim(Gdi.Graphics g, Gdi.RectangleF viewportRect, FilmThemePalette palette)
    {
        Gdi.RectangleF inset = new(viewportRect.X + 0.5f, viewportRect.Y + 0.5f, viewportRect.Width - 1f, viewportRect.Height - 1f);
        using Gdi2D.GraphicsPath path = RoundedRect(inset, 11.5f);
        using Gdi.Pen rim = new(ToColor(palette.ViewportInnerHighlight), 1f);
        g.DrawPath(rim, path);
    }

    private static void DrawLayer3FocusAndCursor(
        Gdi.Graphics g,
        Gdi.RectangleF viewportRect,
        SopStepEvent step,
        FramingResult framing,
        FilmThemePalette palette)
    {
        Gdi2D.GraphicsState state = g.Save();
        using Gdi2D.GraphicsPath clipPath = RoundedRect(viewportRect, 12f);
        g.SetClip(clipPath);

        Gdi.RectangleF targetRect = ToRectF(framing.TargetRectInViewportPt.Inset(-3.0, -3.0));
        float corner = Math.Min(10f, Math.Min(targetRect.Width, targetRect.Height) * 0.28f);

        // Outer soft glow rings
        for (int i = 3; i >= 1; i--)
        {
            float pad = i * 2.2f;
            Gdi.RectangleF glowRect = new(targetRect.X - pad, targetRect.Y - pad, targetRect.Width + pad * 2f, targetRect.Height + pad * 2f);
            using Gdi2D.GraphicsPath gp = RoundedRect(glowRect, corner + pad * 0.5f);
            using Gdi.Pen glowPen = new(ToColor(palette.AccentGlow.WithAlpha(palette.AccentGlow.A * (0.45 / i))), 2.5f);
            g.DrawPath(glowPen, gp);
        }

        // White contrast halo
        Gdi.RectangleF haloRect = new(targetRect.X - 1.6f, targetRect.Y - 1.6f, targetRect.Width + 3.2f, targetRect.Height + 3.2f);
        using (Gdi2D.GraphicsPath haloPath = RoundedRect(haloRect, corner + 1.5f))
        using (Gdi.Pen haloPen = new(Gdi.Color.FromArgb(215, 255, 255, 255), 1.0f))
        {
            g.DrawPath(haloPen, haloPath);
        }

        // Crisp 2.2pt accent focus stroke
        using (Gdi2D.GraphicsPath ringPath = RoundedRect(targetRect, corner))
        using (Gdi.Pen ringPen = new(ToColor(palette.Accent), 2.2f))
        {
            g.DrawPath(ringPen, ringPath);
        }

        // Drag trajectory vector arrow
        if (step.Gesture == StepGesture.Drag && framing.DragEndInViewportPt.HasValue)
        {
            DrawDragVectorArrow(g, framing.PointerInViewportPt, framing.DragEndInViewportPt.Value, palette.Accent);
        }

        // Dual concentric click ripples
        DrawClickRipples(g, framing.PointerInViewportPt, step.Gesture, palette.Accent);

        // Crisp vector pointer cursor
        DrawVectorCursor(g, framing.PointerInViewportPt);

        // Corner step index badge
        DrawStepCornerBadge(g, step.Index, palette);

        g.Restore(state);
    }

    private static void DrawClickRipples(Gdi.Graphics g, PointD pt, StepGesture gesture, RgbaColor accent)
    {
        float x = (float)pt.X;
        float y = (float)pt.Y;
        float outerR = gesture == StepGesture.DoubleClick ? 20f : 16f;

        using (Gdi.Pen outerPen = new(ToColor(accent.WithAlpha(0.45)), 1.5f))
        {
            if (gesture == StepGesture.RightClick)
            {
                outerPen.DashPattern = new[] { 4f, 3f };
            }

            g.DrawEllipse(outerPen, x - outerR, y - outerR, outerR * 2f, outerR * 2f);
        }

        const float innerR = 9f;
        using Gdi.SolidBrush innerFill = new(ToColor(accent.WithAlpha(0.18)));
        using Gdi.Pen innerStroke = new(ToColor(accent.WithAlpha(0.85)), 1.5f);
        g.FillEllipse(innerFill, x - innerR, y - innerR, innerR * 2f, innerR * 2f);
        g.DrawEllipse(innerStroke, x - innerR, y - innerR, innerR * 2f, innerR * 2f);
    }

    private static void DrawVectorCursor(Gdi.Graphics g, PointD tip)
    {
        Gdi.PointF[] pts =
        {
            new(0f, 0f),
            new(0f, 21f),
            new(5.2f, 16.4f),
            new(9.0f, 24.4f),
            new(12.2f, 22.9f),
            new(8.5f, 15.0f),
            new(15.2f, 14.8f)
        };

        Gdi2D.GraphicsState state = g.Save();
        g.TranslateTransform((float)tip.X, (float)tip.Y);

        // Soft shadow offset
        Gdi.PointF[] shadowPts = pts.Select(p => new Gdi.PointF(p.X + 1.2f, p.Y + 2.2f)).ToArray();
        using (Gdi.SolidBrush shBrush = new(Gdi.Color.FromArgb(100, 0, 0, 0)))
        {
            g.FillPolygon(shBrush, shadowPts);
        }

        using Gdi.SolidBrush fill = new(Gdi.Color.FromArgb(255, 16, 18, 24));
        using Gdi.Pen outline = new(Gdi.Color.White, 1.7f) { LineJoin = Gdi2D.LineJoin.Round };
        g.FillPolygon(fill, pts);
        g.DrawPolygon(outline, pts);
        g.Restore(state);
    }

    private static void DrawDragVectorArrow(Gdi.Graphics g, PointD start, PointD end, RgbaColor accent)
    {
        using (Gdi.Pen dashPen = new(ToColor(accent), 2.2f) { DashPattern = new[] { 6f, 4f } })
        {
            g.DrawLine(dashPen, (float)start.X, (float)start.Y, (float)end.X, (float)end.Y);
        }

        using Gdi.SolidBrush endDot = new(ToColor(accent));
        g.FillEllipse(endDot, (float)end.X - 5f, (float)end.Y - 5f, 10f, 10f);
    }

    private static void DrawStepCornerBadge(Gdi.Graphics g, int index, FilmThemePalette palette)
    {
        Gdi.RectangleF badgeRect = new(14f, 14f, 34f, 24f);
        DrawSoftShadow(g, badgeRect, 7f, 2f, 4f, new RgbaColor(0, 0, 0, 0.35));

        using (Gdi2D.GraphicsPath path = RoundedRect(badgeRect, 7f))
        using (Gdi.SolidBrush fill = new(ToColor(palette.Accent)))
        {
            g.FillPath(fill, path);
        }

        Gdi.Color textColor = (palette.Id is FilmThemeId.DarkroomSilver or FilmThemeId.AuroraStudio)
            ? Gdi.Color.FromArgb(255, 18, 20, 28)
            : Gdi.Color.White;

        DrawCenteredText(g, string.Create(CultureInfo.InvariantCulture, $"{Math.Max(index, 1):D2}"), badgeRect, 12f, true, textColor, monospace: true);
    }

    private static void DrawPrivacyMasks(
        Gdi.Graphics g,
        Gdi.RectangleF viewportRect,
        Gdi.Bitmap? sourceImage,
        FramingResult framing,
        FilmThemePalette palette)
    {
        var enabled = framing.SensitiveRegionsInViewport.Where(s => s.Region.Enabled).ToList();
        if (enabled.Count == 0)
        {
            return;
        }

        Gdi2D.GraphicsState state = g.Save();
        using Gdi2D.GraphicsPath vpClip = RoundedRect(viewportRect, 12f);
        g.SetClip(vpClip);

        foreach (ViewportSensitiveRegion item in enabled)
        {
            Gdi.RectangleF rect = Gdi.RectangleF.Intersect(
                ToRectF(item.RectInViewportPt.Inset(-2.0, -2.0)),
                viewportRect);
            if (rect.Width < 4f || rect.Height < 4f)
            {
                continue;
            }

            using Gdi2D.GraphicsPath maskPath = RoundedRect(rect, 5f);
            Gdi2D.GraphicsState maskState = g.Save();
            g.SetClip(maskPath, Gdi2D.CombineMode.Intersect);

            if (sourceImage is not null)
            {
                using Gdi.Bitmap? frosted = CreateFrostedCrop(sourceImage, item.Region.Rect);
                if (frosted is not null)
                {
                    g.DrawImage(frosted, rect);
                }
                else
                {
                    using Gdi.SolidBrush fallback = new(Gdi.Color.FromArgb(220, 140, 148, 164));
                    g.FillRectangle(fallback, rect);
                }
            }
            else
            {
                using Gdi.SolidBrush fallback = new(Gdi.Color.FromArgb(220, 140, 148, 164));
                g.FillRectangle(fallback, rect);
            }

            using (Gdi.SolidBrush tint = new(Gdi.Color.FromArgb(92, 242, 247, 255)))
            {
                g.FillRectangle(tint, rect);
            }

            g.Restore(maskState);

            using (Gdi.Pen border = new(ToColor(palette.Accent.WithAlpha(0.55)), 1f))
            {
                g.DrawPath(border, maskPath);
            }

            if (rect.Width >= 56f && rect.Height >= 16f)
            {
                DrawCenteredText(
                    g,
                    $"已脱敏 · {item.Region.Kind.DisplayName()}",
                    rect,
                    9.5f,
                    true,
                    Gdi.Color.FromArgb(225, 25, 30, 42),
                    monospace: false);
            }
        }

        g.Restore(state);
    }

    private static Gdi.Bitmap? CreateFrostedCrop(Gdi.Bitmap sourceImage, RectD regionNorm)
    {
        Gdi.RectangleF src = ClampSourceRect(
            (float)(regionNorm.MinX * sourceImage.Width),
            (float)(regionNorm.MinY * sourceImage.Height),
            (float)(regionNorm.Width * sourceImage.Width),
            (float)(regionNorm.Height * sourceImage.Height),
            sourceImage.Width,
            sourceImage.Height);

        if (src.Width < 2f || src.Height < 2f)
        {
            return null;
        }

        // Downscale aggressively to pixelate, then softly upscale for frosted-glass blur.
        int tinyW = Math.Max((int)(src.Width / 14f), 4);
        int tinyH = Math.Max((int)(src.Height / 14f), 3);
        using Gdi.Bitmap tiny = new(tinyW, tinyH, GdiImaging.PixelFormat.Format32bppArgb);
        using (Gdi.Graphics gt = Gdi.Graphics.FromImage(tiny))
        {
            gt.InterpolationMode = Gdi2D.InterpolationMode.HighQualityBilinear;
            gt.DrawImage(sourceImage, new Gdi.RectangleF(0, 0, tinyW, tinyH), src, Gdi.GraphicsUnit.Pixel);
        }

        int outW = Math.Max((int)Math.Min(src.Width, 320f), 16);
        int outH = Math.Max((int)Math.Min(src.Height, 120f), 12);
        Gdi.Bitmap frosted = new(outW, outH, GdiImaging.PixelFormat.Format32bppArgb);
        using (Gdi.Graphics gf = Gdi.Graphics.FromImage(frosted))
        {
            gf.InterpolationMode = Gdi2D.InterpolationMode.HighQualityBilinear;
            gf.DrawImage(tiny, new Gdi.Rectangle(0, 0, outW, outH));
        }

        return frosted;
    }

    private static void DrawRadarMinimap(
        Gdi.Graphics g,
        MinimapPlacement minimap,
        Gdi.Bitmap? sourceImage,
        SopStepEvent step,
        FilmThemePalette palette)
    {
        Gdi.RectangleF box = ToRectF(minimap.RectInViewportPt);
        DrawSoftShadow(g, box, 8f, 4f, 6f, new RgbaColor(0, 0, 0, 0.35));

        using Gdi2D.GraphicsPath containerPath = RoundedRect(box, 8f);
        using (Gdi.SolidBrush bg = new(ToColor(palette.MinimapBackdrop)))
        {
            g.FillPath(bg, containerPath);
        }

        Gdi.RectangleF inner = new(box.X + 4f, box.Y + 4f, Math.Max(box.Width - 8f, 2f), Math.Max(box.Height - 8f, 2f));
        Gdi2D.GraphicsState state = g.Save();
        using Gdi2D.GraphicsPath innerPath = RoundedRect(inner, 5f);
        g.SetClip(innerPath);

        if (sourceImage is not null)
        {
            RectD winNorm = step.WindowContext.WindowBoundsNorm;
            Gdi.RectangleF winCrop = ClampSourceRect(
                (float)(winNorm.MinX * sourceImage.Width),
                (float)(winNorm.MinY * sourceImage.Height),
                (float)(winNorm.Width * sourceImage.Width),
                (float)(winNorm.Height * sourceImage.Height),
                sourceImage.Width,
                sourceImage.Height);
            g.DrawImage(sourceImage, inner, winCrop, Gdi.GraphicsUnit.Pixel);
        }

        using (Gdi.SolidBrush shade = new(Gdi.Color.FromArgb(82, 0, 0, 0)))
        {
            g.FillRectangle(shade, inner);
        }

        RectD hl = minimap.HighlightRectInWindowNorm;
        Gdi.RectangleF hlRect = new(
            inner.X + (float)(hl.MinX * inner.Width),
            inner.Y + (float)(hl.MinY * inner.Height),
            Math.Max((float)(hl.Width * inner.Width), 2f),
            Math.Max((float)(hl.Height * inner.Height), 2f));

        using (Gdi.SolidBrush hlFill = new(ToColor(palette.Accent.WithAlpha(0.22))))
        {
            g.FillRectangle(hlFill, hlRect);
        }

        using (Gdi.Pen hlStroke = new(ToColor(palette.Accent), 1.6f))
        {
            g.DrawRectangle(hlStroke, hlRect.X, hlRect.Y, hlRect.Width, hlRect.Height);
        }

        g.Restore(state);

        using Gdi.Pen border = new(ToColor(palette.MinimapBorder), 1f);
        g.DrawPath(border, containerPath);
    }

    private static void DrawLayer5SlateBar(
        Gdi.Graphics g,
        Gdi.RectangleF rect,
        SopStepEvent step,
        int totalSteps,
        FilmThemePalette palette)
    {
        using (Gdi2D.GraphicsPath slatePath = RoundedRect(rect, 10f))
        using (Gdi.SolidBrush fill = new(ToColor(palette.SlateBackground)))
        using (Gdi.Pen stroke = new(ToColor(palette.SlateBorder), 1f))
        {
            g.FillPath(fill, slatePath);
            g.DrawPath(stroke, slatePath);
        }

        // Left monospaced counter pill `01 / 04`
        string counterText = CopyGenerator.FormatStepCounter(step.Index, totalSteps);
        Gdi.RectangleF counterRect = new(rect.X + 14f, rect.Y + (rect.Height - 28f) * 0.5f, 68f, 28f);
        using (Gdi2D.GraphicsPath cPath = RoundedRect(counterRect, 7f))
        using (Gdi.SolidBrush cFill = new(ToColor(palette.PillBackground)))
        {
            g.FillPath(cFill, cPath);
        }

        DrawCenteredText(g, counterText, counterRect, 12.5f, true, ToColor(palette.PillText), monospace: true);

        // Right-aligned shortcut capsule & app badge
        float rightEdge = rect.Right - 14f;
        string? shortcut = CopyGenerator.FormatShortcutCapsule(step.Modifiers);
        if (!string.IsNullOrEmpty(shortcut))
        {
            float pillW = Math.Clamp(MeasureTextWidth(g, shortcut, 11f, true, monospace: true) + 20f, 44f, 150f);
            Gdi.RectangleF pillRect = new(rightEdge - pillW, rect.Y + (rect.Height - 24f) * 0.5f, pillW, 24f);
            using Gdi2D.GraphicsPath pPath = RoundedRect(pillRect, 6f);
            using Gdi.SolidBrush pFill = new(ToColor(palette.PillBackground));
            using Gdi.Pen pStroke = new(ToColor(palette.Accent.WithAlpha(0.35)), 0.9f);
            g.FillPath(pFill, pPath);
            g.DrawPath(pStroke, pPath);
            DrawCenteredText(g, shortcut, pillRect, 11f, true, ToColor(palette.PillText), monospace: true);
            rightEdge = pillRect.Left - 8f;
        }

        string appName = step.WindowContext.AppName;
        if (!string.IsNullOrWhiteSpace(appName))
        {
            float appW = Math.Clamp(MeasureTextWidth(g, appName, 11f, false, monospace: false) + 18f, 54f, 150f);
            Gdi.RectangleF appRect = new(rightEdge - appW, rect.Y + (rect.Height - 24f) * 0.5f, appW, 24f);
            using Gdi2D.GraphicsPath aPath = RoundedRect(appRect, 6f);
            using Gdi.Pen aStroke = new(ToColor(palette.SlateBorder), 1f);
            g.DrawPath(aStroke, aPath);
            DrawCenteredText(g, appName, appRect, 11f, false, ToColor(palette.SecondaryText), monospace: false);
            rightEdge = appRect.Left - 10f;
        }

        // Center-left step headline
        float titleLeft = counterRect.Right + 14f;
        float titleWidth = Math.Max(rightEdge - titleLeft, 80f);
        Gdi.RectangleF titleRect = new(titleLeft, rect.Y + 8f, titleWidth, rect.Height - 16f);
        using Gdi.Font titleFont = new("Microsoft YaHei UI", 15.5f, Gdi.FontStyle.Bold, Gdi.GraphicsUnit.Pixel);
        using Gdi.SolidBrush titleBrush = new(ToColor(palette.PrimaryText));
        using Gdi.StringFormat fmt = new()
        {
            Alignment = Gdi.StringAlignment.Near,
            LineAlignment = Gdi.StringAlignment.Center,
            Trimming = Gdi.StringTrimming.EllipsisCharacter,
            FormatFlags = Gdi.StringFormatFlags.NoWrap
        };
        g.DrawString(step.ResolvedTitle, titleFont, titleBrush, titleRect, fmt);
    }

    internal static Gdi.Color ToColor(RgbaColor c) => Gdi.Color.FromArgb(c.AByte, c.RByte, c.GByte, c.BByte);

    internal static Gdi.RectangleF ToRectF(RectD r) => new((float)r.X, (float)r.Y, (float)r.Width, (float)r.Height);

    internal static Gdi2D.GraphicsPath RoundedRect(Gdi.RectangleF rect, float radius)
    {
        Gdi2D.GraphicsPath path = new();
        float d = Math.Min(radius * 2f, Math.Min(rect.Width, rect.Height));
        if (d <= 0.5f)
        {
            path.AddRectangle(rect);
            return path;
        }

        path.AddArc(rect.X, rect.Y, d, d, 180, 90);
        path.AddArc(rect.Right - d, rect.Y, d, d, 270, 90);
        path.AddArc(rect.Right - d, rect.Bottom - d, d, d, 0, 90);
        path.AddArc(rect.X, rect.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }

    internal static void DrawCenteredText(
        Gdi.Graphics g,
        string text,
        Gdi.RectangleF rect,
        float sizePx,
        bool bold,
        Gdi.Color color,
        bool monospace)
    {
        string family = monospace ? "Consolas" : "Microsoft YaHei UI";
        using Gdi.Font font = new(family, sizePx, bold ? Gdi.FontStyle.Bold : Gdi.FontStyle.Regular, Gdi.GraphicsUnit.Pixel);
        using Gdi.SolidBrush brush = new(color);
        using Gdi.StringFormat fmt = new()
        {
            Alignment = Gdi.StringAlignment.Center,
            LineAlignment = Gdi.StringAlignment.Center,
            Trimming = Gdi.StringTrimming.EllipsisCharacter,
            FormatFlags = Gdi.StringFormatFlags.NoWrap
        };
        g.DrawString(text, font, brush, rect, fmt);
    }

    internal static float MeasureTextWidth(Gdi.Graphics g, string text, float sizePx, bool bold, bool monospace)
    {
        string family = monospace ? "Consolas" : "Microsoft YaHei UI";
        using Gdi.Font font = new(family, sizePx, bold ? Gdi.FontStyle.Bold : Gdi.FontStyle.Regular, Gdi.GraphicsUnit.Pixel);
        return g.MeasureString(text, font).Width;
    }

    private static Gdi.RectangleF ClampSourceRect(float x, float y, float w, float h, int imgW, int imgH)
    {
        float cx = Math.Clamp(x, 0f, Math.Max(imgW - 1, 0));
        float cy = Math.Clamp(y, 0f, Math.Max(imgH - 1, 0));
        float cw = Math.Clamp(w, 1f, Math.Max(imgW - cx, 1f));
        float ch = Math.Clamp(h, 1f, Math.Max(imgH - cy, 1f));
        return new Gdi.RectangleF(cx, cy, cw, ch);
    }

    private static float Dist(float x1, float y1, float x2, float y2)
    {
        float dx = x2 - x1;
        float dy = y2 - y1;
        return (float)Math.Sqrt(dx * dx + dy * dy);
    }

    private static Gdi.Bitmap CreateGrainTile()
    {
        const int size = 128;
        Gdi.Bitmap bmp = new(size, size, GdiImaging.PixelFormat.Format32bppArgb);
        ulong state = 0x5EED_F11A_9021_7731UL;
        for (int y = 0; y < size; y++)
        {
            for (int x = 0; x < size; x++)
            {
                state = unchecked(state * 6364136223846793005UL + 1442695040888963407UL);
                int v = (int)((state >> 56) & 0xFF);
                bmp.SetPixel(x, y, Gdi.Color.FromArgb(255, v, v, v));
            }
        }

        return bmp;
    }
}

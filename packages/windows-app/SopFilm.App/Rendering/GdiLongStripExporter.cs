using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using Gdi = System.Drawing;
using Gdi2D = System.Drawing.Drawing2D;
using GdiImaging = System.Drawing.Imaging;
using Wpf = System.Windows;
using WpfImaging = System.Windows.Media.Imaging;
using SopFilm.App.Capture;
using SopFilm.Core;

namespace SopFilm.App.Rendering;

/// <summary>
/// Composes multi-step @2x vertical long-strip PNG posters (cover header + step cards +
/// watermark footer), encodes 144 DPI PNG bytes, writes crisp PNG + Bitmap to Windows
/// Clipboard, and bridges GDI+ frames into SopFilm.Core's single-file InteractiveHtmlExporter.
/// </summary>
internal static class GdiLongStripExporter
{
    public const double HeaderHeightPt = 112.0;
    public const double FooterHeightPt = 56.0;
    public const double FrameSpacingPt = 12.0;

    public static SizeD ExpectedStripSizePx(int stepCount, FilmRenderOptions options)
    {
        if (stepCount <= 0)
        {
            return SizeD.Zero;
        }

        SizeD cardPt = options.CardSizePt;
        double totalHeightPt = HeaderHeightPt
            + stepCount * cardPt.Height
            + Math.Max(stepCount - 1, 0) * FrameSpacingPt
            + FooterHeightPt;
        return new SizeD(
            Math.Round(cardPt.Width * options.Scale),
            Math.Round(totalHeightPt * options.Scale));
    }

    public static Gdi.Bitmap? RenderLongStrip(
        IReadOnlyList<CapturedStepItem> items,
        string? documentTitle,
        FilmRenderOptions options)
    {
        if (items.Count == 0)
        {
            return null;
        }

        SizeD totalPx = ExpectedStripSizePx(items.Count, options);
        int widthPx = Math.Max((int)totalPx.Width, 1);
        int heightPx = Math.Max((int)totalPx.Height, 1);
        SizeD cardPt = options.CardSizePt;
        double totalHeightPt = totalPx.Height / options.Scale;

        Gdi.Bitmap canvas = new(widthPx, heightPx, GdiImaging.PixelFormat.Format32bppArgb);
        canvas.SetResolution((float)(72.0 * options.Scale), (float)(72.0 * options.Scale));

        using Gdi.Graphics g = Gdi.Graphics.FromImage(canvas);
        GdiFilmRenderer.ConfigureHighQuality(g);
        g.ScaleTransform((float)options.Scale, (float)options.Scale);

        FilmThemePalette palette = FilmThemePalette.ForTheme(options.Theme);

        // Full strip background gradient
        using (Gdi2D.LinearGradientBrush bg = new(
            new Gdi.RectangleF(0f, 0f, (float)cardPt.Width, Math.Max((float)totalHeightPt, 1f)),
            GdiFilmRenderer.ToColor(palette.BackgroundTop),
            GdiFilmRenderer.ToColor(palette.BackgroundBottom),
            65f))
        {
            g.FillRectangle(bg, 0f, 0f, (float)cardPt.Width, (float)totalHeightPt);
        }

        // 1. Cover Header
        string resolvedTitle = ResolveDocumentTitle(documentTitle, items);
        DrawCoverHeader(g, new Gdi.RectangleF(0f, 0f, (float)cardPt.Width, (float)HeaderHeightPt), resolvedTitle, items, palette);

        // 2. Step Cards
        double currentY = HeaderHeightPt;
        int totalSteps = items.Count;
        for (int i = 0; i < items.Count; i++)
        {
            items[i].Step.Index = i + 1;
            using Gdi.Bitmap card = GdiFilmRenderer.RenderFrameCard(items[i].Step, items[i].FrameBitmap, totalSteps, options);
            g.DrawImage(card, new Gdi.RectangleF(0f, (float)currentY, (float)cardPt.Width, (float)cardPt.Height));
            currentY += cardPt.Height + FrameSpacingPt;
        }

        // 3. Restrained Watermark Footer
        Gdi.RectangleF footerRect = new(0f, (float)(totalHeightPt - FooterHeightPt), (float)cardPt.Width, (float)FooterHeightPt);
        DrawWatermarkFooter(g, footerRect, palette);

        return canvas;
    }

    public static byte[] EncodePng(Gdi.Bitmap bitmap)
    {
        using MemoryStream ms = new();
        bitmap.Save(ms, GdiImaging.ImageFormat.Png);
        return ms.ToArray();
    }

    public static WpfImaging.BitmapImage ToWpfBitmapImage(Gdi.Bitmap bitmap)
    {
        byte[] pngBytes = EncodePng(bitmap);
        using MemoryStream ms = new(pngBytes);
        WpfImaging.BitmapImage img = new();
        img.BeginInit();
        img.CacheOption = WpfImaging.BitmapCacheOption.OnLoad;
        img.StreamSource = ms;
        img.EndInit();
        img.Freeze();
        return img;
    }

    public static void CopyBitmapToClipboard(Gdi.Bitmap bitmap)
    {
        byte[] pngBytes = EncodePng(bitmap);
        WpfImaging.BitmapImage wpfImage = ToWpfBitmapImage(bitmap);
        Wpf.DataObject data = new();
        data.SetImage(wpfImage);
        data.SetData("PNG", new MemoryStream(pngBytes), autoConvert: false);
        Wpf.Clipboard.SetDataObject(data, true);
    }

    public static string ExportInteractiveHtml(
        IReadOnlyList<CapturedStepItem> items,
        string? documentTitle,
        FilmRenderOptions options)
    {
        List<HtmlStepMedia> mediaList = new(items.Count);
        int total = items.Count;

        for (int i = 0; i < total; i++)
        {
            CapturedStepItem item = items[i];
            item.Step.Index = i + 1;
            FramingResult framing = FramingEngine.ComputeFraming(item.Step, options.AspectRatio);

            using Gdi.Bitmap renderedCard = GdiFilmRenderer.RenderFrameCard(item.Step, item.FrameBitmap, total, options, framing);
            string frameUri = "data:image/png;base64," + Convert.ToBase64String(EncodePng(renderedCard));
            string? contextUri = BuildWindowThumbnailDataUri(item);

            mediaList.Add(new HtmlStepMedia(item.Step, framing, frameUri, contextUri));
        }

        return InteractiveHtmlExporter.ExportHtml(mediaList, documentTitle, options.Theme);
    }

    private static string? BuildWindowThumbnailDataUri(CapturedStepItem item)
    {
        Gdi.Bitmap src = item.FrameBitmap;
        if (src.Width <= 0 || src.Height <= 0)
        {
            return null;
        }

        RectD win = item.Step.WindowContext.WindowBoundsNorm;
        float sx = Math.Clamp((float)(win.MinX * src.Width), 0f, Math.Max(src.Width - 1, 0));
        float sy = Math.Clamp((float)(win.MinY * src.Height), 0f, Math.Max(src.Height - 1, 0));
        float sw = Math.Clamp((float)(win.Width * src.Width), 2f, Math.Max(src.Width - sx, 1f));
        float sh = Math.Clamp((float)(win.Height * src.Height), 2f, Math.Max(src.Height - sy, 1f));

        const float maxW = 360f;
        float ratio = Math.Min(1f, maxW / sw);
        int outW = Math.Max((int)Math.Round(sw * ratio), 1);
        int outH = Math.Max((int)Math.Round(sh * ratio), 1);

        using Gdi.Bitmap thumb = new(outW, outH, GdiImaging.PixelFormat.Format24bppRgb);
        using (Gdi.Graphics g = Gdi.Graphics.FromImage(thumb))
        {
            g.InterpolationMode = Gdi2D.InterpolationMode.HighQualityBicubic;
            g.DrawImage(src, new Gdi.RectangleF(0, 0, outW, outH), new Gdi.RectangleF(sx, sy, sw, sh), Gdi.GraphicsUnit.Pixel);
        }

        using MemoryStream ms = new();
        GdiImaging.ImageCodecInfo? jpegCodec = GdiImaging.ImageCodecInfo
            .GetImageEncoders()
            .FirstOrDefault(c => c.FormatID == GdiImaging.ImageFormat.Jpeg.Guid);
        if (jpegCodec is not null)
        {
            using GdiImaging.EncoderParameters encParams = new(1);
            using GdiImaging.EncoderParameter qualityParam = new(GdiImaging.Encoder.Quality, 78L);
            encParams.Param[0] = qualityParam;
            thumb.Save(ms, jpegCodec, encParams);
        }
        else
        {
            thumb.Save(ms, GdiImaging.ImageFormat.Jpeg);
        }

        return "data:image/jpeg;base64," + Convert.ToBase64String(ms.ToArray());
    }

    private static string ResolveDocumentTitle(string? custom, IReadOnlyList<CapturedStepItem> items)
    {
        string? trimmed = custom?.Trim();
        if (!string.IsNullOrEmpty(trimmed))
        {
            return trimmed;
        }

        if (items.Count > 0 && !string.IsNullOrWhiteSpace(items[0].Step.WindowContext.AppName))
        {
            return $"{items[0].Step.WindowContext.AppName} 操作指南";
        }

        return "操作步骤胶片指南";
    }

    private static void DrawCoverHeader(
        Gdi.Graphics g,
        Gdi.RectangleF rect,
        string title,
        IReadOnlyList<CapturedStepItem> items,
        FilmThemePalette palette)
    {
        const float padX = 36f;

        using (Gdi.SolidBrush accentBar = new(GdiFilmRenderer.ToColor(palette.Accent)))
        {
            g.FillRectangle(accentBar, padX, 24f, 32f, 3.5f);
        }

        using (Gdi.Font titleFont = new("Microsoft YaHei UI", 22f, Gdi.FontStyle.Bold, Gdi.GraphicsUnit.Pixel))
        using (Gdi.SolidBrush titleBrush = new(GdiFilmRenderer.ToColor(palette.PrimaryText)))
        {
            g.DrawString(title, titleFont, titleBrush, padX, 35f);
        }

        string uniqueApps = string.Join(
            " / ",
            items.Select(x => x.Step.WindowContext.AppName)
                 .Where(n => !string.IsNullOrWhiteSpace(n))
                 .Distinct()
                 .Take(3));
        string dateStr = DateTime.Now.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture);
        string meta = $"共 {items.Count} 步{(string.IsNullOrEmpty(uniqueApps) ? string.Empty : $" · {uniqueApps}")} · {dateStr}";

        using (Gdi.Font metaFont = new("Microsoft YaHei UI", 12f, Gdi.FontStyle.Regular, Gdi.GraphicsUnit.Pixel))
        using (Gdi.SolidBrush metaBrush = new(GdiFilmRenderer.ToColor(palette.SecondaryText)))
        {
            g.DrawString(meta, metaFont, metaBrush, padX, 72f);
        }

        Gdi.RectangleF tagRect = new(rect.Width - padX - 118f, 38f, 118f, 26f);
        using (Gdi2D.GraphicsPath tagPath = GdiFilmRenderer.RoundedRect(tagRect, 6f))
        using (Gdi.SolidBrush tagFill = new(GdiFilmRenderer.ToColor(palette.PillBackground)))
        using (Gdi.Pen tagStroke = new(GdiFilmRenderer.ToColor(palette.Accent.WithAlpha(0.35)), 1f))
        {
            g.FillPath(tagFill, tagPath);
            g.DrawPath(tagStroke, tagPath);
        }

        GdiFilmRenderer.DrawCenteredText(g, "SOP FILM · @2X", tagRect, 10.5f, true, GdiFilmRenderer.ToColor(palette.PillText), monospace: true);

        using Gdi.SolidBrush divider = new(GdiFilmRenderer.ToColor(palette.SlateBorder));
        g.FillRectangle(divider, padX, rect.Height - 1f, rect.Width - padX * 2f, 1f);
    }

    private static void DrawWatermarkFooter(Gdi.Graphics g, Gdi.RectangleF rect, FilmThemePalette palette)
    {
        const float padX = 36f;
        using (Gdi.SolidBrush divider = new(GdiFilmRenderer.ToColor(palette.SlateBorder)))
        {
            g.FillRectangle(divider, padX, rect.Y, rect.Width - padX * 2f, 1f);
        }

        GdiFilmRenderer.DrawCenteredText(
            g,
            "点哪生哪 · SOP Film",
            rect,
            11.5f,
            false,
            GdiFilmRenderer.ToColor(palette.SecondaryText.WithAlpha(0.75)),
            monospace: false);
    }
}

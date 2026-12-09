using System;
using System.Collections.Generic;
using System.Text.RegularExpressions;

namespace SopFilm.Core;

public sealed record RecognizedTextBox(string Text, RectD RectNorm);

/// <summary>
/// 100% local deterministic privacy and secret scanner.
/// Detects API keys (sk-, GitHub PAT, AWS AKIA), Bearer tokens, JWTs, emails,
/// internal IPv4:Port, Mainland China 18-digit ID cards, 11-digit mobile phones,
/// bank card numbers, and password fields while protecting the clicked button text.
/// </summary>
public static class SensitiveDetector
{
    private sealed record PatternRule(SensitiveKind Kind, Regex Regex, Func<string, bool>? ExtraValidator = null);

    private static readonly PatternRule[] Rules =
    {
        // OpenAI / Anthropic / Stripe-style sk- keys
        new(SensitiveKind.ApiKey, new Regex(@"(?<![A-Za-z0-9_-])sk-[A-Za-z0-9_-]{12,}(?![A-Za-z0-9_-])", RegexOptions.Compiled)),
        // GitHub Personal Access Tokens
        new(SensitiveKind.ApiKey, new Regex(@"(?<![A-Za-z0-9_])(?:gh[pous]_[A-Za-z0-9]{16,}|github_pat_[A-Za-z0-9_]{20,})(?![A-Za-z0-9_])", RegexOptions.Compiled)),
        // AWS Access Key IDs
        new(SensitiveKind.ApiKey, new Regex(@"(?<![A-Z0-9])AKIA[0-9A-Z]{16}(?![A-Z0-9])", RegexOptions.Compiled)),
        // Bearer tokens
        new(SensitiveKind.Token, new Regex(@"Bearer\s+[A-Za-z0-9._\-]{12,}", RegexOptions.Compiled)),
        // JWTs (header.payload.signature)
        new(SensitiveKind.Token, new Regex(@"(?<![A-Za-z0-9_-])eyJ[A-Za-z0-9_-]{6,}\.eyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}(?![A-Za-z0-9_-])", RegexOptions.Compiled)),
        // Email addresses
        new(SensitiveKind.Email, new Regex(@"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}", RegexOptions.Compiled)),
        // Internal IPv4:Port (10.x, 172.16-31.x, 192.168.x, 127.0.0.1)
        new(SensitiveKind.InternalIp, new Regex(@"(?<!\d)(?:10(?:\.\d{1,3}){3}|172\.(?:1[6-9]|2\d|3[01])(?:\.\d{1,3}){2}|192\.168(?:\.\d{1,3}){2}|127\.0\.0\.1):\d{2,5}(?!\d)", RegexOptions.Compiled)),
        // Mainland China 18-digit ID Card
        new(SensitiveKind.IdCard, new Regex(@"(?<!\d)[1-9]\d{5}(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[\dXx](?!\d)", RegexOptions.Compiled)),
        // Mainland China 11-digit mobile phone (plain or 3-4-4 separated)
        new(SensitiveKind.Phone, new Regex(@"(?<!\d)1[3-9]\d(?:[\s\-]?\d{4}){2}(?!\d)", RegexOptions.Compiled)),
        // Bank card numbers (16-19 digits, optionally space/hyphen grouped)
        new(SensitiveKind.BankCard, new Regex(@"(?<!\d)(?:\d{4}[\s\-]?){3}\d{4,7}(?!\d)", RegexOptions.Compiled), match =>
        {
            int digits = 0;
            for (int i = 0; i < match.Length; i++)
            {
                if (char.IsDigit(match[i]))
                {
                    digits++;
                }
            }

            return digits is >= 16 and <= 19;
        })
    };

    public static (SensitiveKind Kind, string Matched)? ClassifyText(string? text)
    {
        if (string.IsNullOrEmpty(text))
        {
            return null;
        }

        foreach (PatternRule rule in Rules)
        {
            MatchCollection matches = rule.Regex.Matches(text);
            foreach (Match match in matches)
            {
                if (!match.Success)
                {
                    continue;
                }

                string matchedStr = match.Value;
                if (rule.ExtraValidator is not null && !rule.ExtraValidator(matchedStr))
                {
                    continue;
                }

                return (rule.Kind, matchedStr);
            }
        }

        return null;
    }

    public static List<SensitiveRegion> DetectRegions(
        IEnumerable<RecognizedTextBox> textBoxes,
        RectD targetRectNorm,
        bool isSecureField,
        IEnumerable<RectD>? secureFieldRectsNorm = null)
    {
        List<SensitiveRegion> regions = new();

        if (isSecureField && targetRectNorm.Width > 0.0 && targetRectNorm.Height > 0.0)
        {
            regions.Add(new SensitiveRegion(targetRectNorm, SensitiveKind.PasswordField, "••••••••", enabled: true));
        }

        if (secureFieldRectsNorm is not null)
        {
            foreach (RectD secRect in secureFieldRectsNorm)
            {
                if (secRect.Width <= 0.0 || secRect.Height <= 0.0)
                {
                    continue;
                }

                if (!ContainsOverlapping(regions, secRect, 0.6))
                {
                    regions.Add(new SensitiveRegion(secRect, SensitiveKind.PasswordField, "••••••••", enabled: true));
                }
            }
        }

        foreach (RecognizedTextBox box in textBoxes)
        {
            var classified = ClassifyText(box.Text);
            if (!classified.HasValue)
            {
                continue;
            }

            if (!isSecureField && OverlapsClickedTarget(box.RectNorm, targetRectNorm))
            {
                continue;
            }

            RectD padded = PadNormalizedRect(box.RectNorm, 0.003, 0.004);
            if (!ContainsOverlapping(regions, padded, 0.65))
            {
                regions.Add(new SensitiveRegion(
                    padded,
                    classified.Value.Kind,
                    RedactPreview(classified.Value.Matched),
                    enabled: true));
            }
        }

        return regions;
    }

    public static bool OverlapsClickedTarget(RectD ocrRect, RectD targetRect)
    {
        if (targetRect.Width <= 0.0 || targetRect.Height <= 0.0 || ocrRect.Width <= 0.0 || ocrRect.Height <= 0.0)
        {
            return false;
        }

        RectD inter = ocrRect.Intersect(targetRect);
        if (inter.IsEmpty)
        {
            return false;
        }

        double interArea = inter.Area;
        double minArea = Math.Min(ocrRect.Area, targetRect.Area);
        double containment = minArea > 0.0 ? interArea / minArea : 0.0;
        double unionArea = ocrRect.Area + targetRect.Area - interArea;
        double iou = unionArea > 0.0 ? interArea / unionArea : 0.0;

        return containment > 0.45 || iou > 0.35;
    }

    private static bool ContainsOverlapping(List<SensitiveRegion> regions, RectD rect, double threshold)
    {
        for (int i = 0; i < regions.Count; i++)
        {
            if (OverlapRatio(regions[i].Rect, rect) > threshold)
            {
                return true;
            }
        }

        return false;
    }

    private static double OverlapRatio(RectD a, RectD b)
    {
        RectD inter = a.Intersect(b);
        if (inter.IsEmpty)
        {
            return 0.0;
        }

        double minArea = Math.Min(a.Area, b.Area);
        return minArea > 0.0 ? inter.Area / minArea : 0.0;
    }

    private static RectD PadNormalizedRect(RectD rect, double dx, double dy)
    {
        double minX = Math.Max(0.0, rect.MinX - dx);
        double minY = Math.Max(0.0, rect.MinY - dy);
        double maxX = Math.Min(1.0, rect.MaxX + dx);
        double maxY = Math.Min(1.0, rect.MaxY + dy);
        return new RectD(minX, minY, Math.Max(0.0, maxX - minX), Math.Max(0.0, maxY - minY));
    }

    public static string RedactPreview(string raw)
    {
        if (string.IsNullOrEmpty(raw) || raw.Length <= 6)
        {
            return "••••";
        }

        return $"{raw[..3]}•••{raw[^2..]}";
    }
}

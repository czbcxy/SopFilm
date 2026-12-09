using System;
using System.Globalization;

namespace SopFilm.Core;

public readonly record struct RgbaColor(double R, double G, double B, double A = 1.0)
{
    public byte RByte => (byte)Math.Round(Math.Clamp(R, 0.0, 1.0) * 255.0);
    public byte GByte => (byte)Math.Round(Math.Clamp(G, 0.0, 1.0) * 255.0);
    public byte BByte => (byte)Math.Round(Math.Clamp(B, 0.0, 1.0) * 255.0);
    public byte AByte => (byte)Math.Round(Math.Clamp(A, 0.0, 1.0) * 255.0);

    public string CssHex => string.Create(CultureInfo.InvariantCulture, $"#{RByte:X2}{GByte:X2}{BByte:X2}");

    public RgbaColor WithAlpha(double alpha) => new(R, G, B, Math.Clamp(alpha, 0.0, 1.0));
}

public sealed record FilmThemePalette(
    FilmThemeId Id,
    bool IsDark,
    RgbaColor BackgroundTop,
    RgbaColor BackgroundBottom,
    RgbaColor Accent,
    RgbaColor AccentGlow,
    RgbaColor PrimaryText,
    RgbaColor SecondaryText,
    RgbaColor SlateBackground,
    RgbaColor SlateBorder,
    RgbaColor ViewportInnerHighlight,
    RgbaColor ViewportShadow,
    RgbaColor PillBackground,
    RgbaColor PillText,
    RgbaColor LetterboxBackdrop,
    RgbaColor LetterboxDot,
    bool HasSprocketHoles,
    double GrainOpacity,
    RgbaColor MinimapBackdrop,
    RgbaColor MinimapBorder)
{
    public static FilmThemePalette ForTheme(FilmThemeId id) => id switch
    {
        FilmThemeId.DarkroomSilver => new FilmThemePalette(
            Id: FilmThemeId.DarkroomSilver,
            IsDark: true,
            BackgroundTop: new RgbaColor(0.082, 0.086, 0.102, 1.0),
            BackgroundBottom: new RgbaColor(0.118, 0.122, 0.145, 1.0),
            Accent: new RgbaColor(0.961, 0.620, 0.043, 1.0),           // Warm amber #F59E0B
            AccentGlow: new RgbaColor(0.961, 0.620, 0.043, 0.45),
            PrimaryText: new RgbaColor(0.957, 0.957, 0.961, 1.0),
            SecondaryText: new RgbaColor(0.650, 0.665, 0.710, 1.0),
            SlateBackground: new RgbaColor(0.125, 0.130, 0.155, 0.92),
            SlateBorder: new RgbaColor(1.0, 1.0, 1.0, 0.10),
            ViewportInnerHighlight: new RgbaColor(1.0, 1.0, 1.0, 0.22),
            ViewportShadow: new RgbaColor(0.0, 0.0, 0.0, 0.55),
            PillBackground: new RgbaColor(0.961, 0.620, 0.043, 0.18),
            PillText: new RgbaColor(0.988, 0.827, 0.302, 1.0),
            LetterboxBackdrop: new RgbaColor(0.14, 0.15, 0.18, 1.0),
            LetterboxDot: new RgbaColor(1.0, 1.0, 1.0, 0.07),
            HasSprocketHoles: true,
            GrainOpacity: 0.065,
            MinimapBackdrop: new RgbaColor(0.09, 0.10, 0.13, 0.86),
            MinimapBorder: new RgbaColor(1.0, 1.0, 1.0, 0.24)),

        FilmThemeId.FujiWarmWhite => new FilmThemePalette(
            Id: FilmThemeId.FujiWarmWhite,
            IsDark: false,
            BackgroundTop: new RgbaColor(0.969, 0.953, 0.922, 1.0),    // Archival warm #F7F3EB
            BackgroundBottom: new RgbaColor(0.937, 0.910, 0.855, 1.0),
            Accent: new RgbaColor(0.059, 0.463, 0.431, 1.0),           // Fuji teal #0F766E
            AccentGlow: new RgbaColor(0.059, 0.463, 0.431, 0.35),
            PrimaryText: new RgbaColor(0.122, 0.141, 0.129, 1.0),
            SecondaryText: new RgbaColor(0.412, 0.427, 0.400, 1.0),
            SlateBackground: new RgbaColor(0.992, 0.984, 0.968, 0.95),
            SlateBorder: new RgbaColor(0.122, 0.141, 0.129, 0.10),
            ViewportInnerHighlight: new RgbaColor(1.0, 1.0, 1.0, 0.65),
            ViewportShadow: new RgbaColor(0.24, 0.20, 0.14, 0.20),
            PillBackground: new RgbaColor(0.059, 0.463, 0.431, 0.12),
            PillText: new RgbaColor(0.059, 0.463, 0.431, 1.0),
            LetterboxBackdrop: new RgbaColor(0.91, 0.88, 0.83, 1.0),
            LetterboxDot: new RgbaColor(0.18, 0.16, 0.12, 0.08),
            HasSprocketHoles: false,
            GrainOpacity: 0.055,
            MinimapBackdrop: new RgbaColor(0.98, 0.97, 0.94, 0.90),
            MinimapBorder: new RgbaColor(0.059, 0.463, 0.431, 0.32)),

        FilmThemeId.AuroraStudio => new FilmThemePalette(
            Id: FilmThemeId.AuroraStudio,
            IsDark: true,
            BackgroundTop: new RgbaColor(0.067, 0.086, 0.192, 1.0),    // Indigo #111631
            BackgroundBottom: new RgbaColor(0.145, 0.102, 0.294, 1.0), // Violet #251A4B
            Accent: new RgbaColor(0.220, 0.741, 0.973, 1.0),           // Bright cyan #38BDF8
            AccentGlow: new RgbaColor(0.220, 0.741, 0.973, 0.50),
            PrimaryText: new RgbaColor(0.965, 0.980, 1.0, 1.0),
            SecondaryText: new RgbaColor(0.675, 0.745, 0.875, 1.0),
            SlateBackground: new RgbaColor(0.102, 0.122, 0.255, 0.86),
            SlateBorder: new RgbaColor(0.220, 0.741, 0.973, 0.24),
            ViewportInnerHighlight: new RgbaColor(0.65, 0.88, 1.0, 0.30),
            ViewportShadow: new RgbaColor(0.02, 0.03, 0.10, 0.58),
            PillBackground: new RgbaColor(0.220, 0.741, 0.973, 0.18),
            PillText: new RgbaColor(0.490, 0.855, 0.992, 1.0),
            LetterboxBackdrop: new RgbaColor(0.11, 0.13, 0.26, 1.0),
            LetterboxDot: new RgbaColor(0.55, 0.82, 1.0, 0.10),
            HasSprocketHoles: false,
            GrainOpacity: 0.045,
            MinimapBackdrop: new RgbaColor(0.08, 0.10, 0.22, 0.88),
            MinimapBorder: new RgbaColor(0.220, 0.741, 0.973, 0.42)),

        FilmThemeId.MinimalDocWhite => new FilmThemePalette(
            Id: FilmThemeId.MinimalDocWhite,
            IsDark: false,
            BackgroundTop: new RgbaColor(0.976, 0.980, 0.988, 1.0),    // Crisp #F9FAFC
            BackgroundBottom: new RgbaColor(0.945, 0.953, 0.969, 1.0),
            Accent: new RgbaColor(0.067, 0.094, 0.153, 1.0),           // Ink black #111827
            AccentGlow: new RgbaColor(0.145, 0.388, 0.922, 0.28),
            PrimaryText: new RgbaColor(0.067, 0.094, 0.153, 1.0),
            SecondaryText: new RgbaColor(0.392, 0.455, 0.545, 1.0),
            SlateBackground: new RgbaColor(1.0, 1.0, 1.0, 0.98),
            SlateBorder: new RgbaColor(0.067, 0.094, 0.153, 0.14),
            ViewportInnerHighlight: new RgbaColor(0.067, 0.094, 0.153, 0.16),
            ViewportShadow: new RgbaColor(0.067, 0.094, 0.153, 0.14),
            PillBackground: new RgbaColor(0.067, 0.094, 0.153, 0.08),
            PillText: new RgbaColor(0.067, 0.094, 0.153, 1.0),
            LetterboxBackdrop: new RgbaColor(0.93, 0.94, 0.96, 1.0),
            LetterboxDot: new RgbaColor(0.07, 0.09, 0.15, 0.07),
            HasSprocketHoles: false,
            GrainOpacity: 0.025,
            MinimapBackdrop: new RgbaColor(1.0, 1.0, 1.0, 0.94),
            MinimapBorder: new RgbaColor(0.067, 0.094, 0.153, 0.30)),

        _ => ForTheme(FilmThemeId.DarkroomSilver)
    };
}

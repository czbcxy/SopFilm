using System;
using System.Collections.Generic;

namespace SopFilm.Core;

public enum StepGesture
{
    Click,
    DoubleClick,
    RightClick,
    Drag
}

public enum TargetRectSource
{
    Uia,
    Ax,
    Dom,
    CvFallback,
    PointFallback
}

public static class TargetRectSourceExtensions
{
    public static string DisplayBadge(this TargetRectSource source) => source switch
    {
        TargetRectSource.Uia => "UIA 控件树",
        TargetRectSource.Ax => "AX 控件树",
        TargetRectSource.Dom => "DOM 语义",
        TargetRectSource.CvFallback => "边缘拟合",
        TargetRectSource.PointFallback => "焦点框",
        _ => "焦点框"
    };

    public static string RawValue(this StepGesture gesture) => gesture switch
    {
        StepGesture.Click => "click",
        StepGesture.DoubleClick => "doubleClick",
        StepGesture.RightClick => "rightClick",
        StepGesture.Drag => "drag",
        _ => "click"
    };
}

public sealed record NormalizedTargetRect(RectD Rect, TargetRectSource Source);

public sealed record WindowContext(
    string AppName,
    string ProcessName,
    string WindowTitle,
    RectD WindowBoundsNorm);

public sealed record ElementSemantics(
    string Role,
    string RawLabel,
    bool IsSecureField = false);

public enum SensitiveKind
{
    ApiKey,
    Token,
    Email,
    Phone,
    IdCard,
    BankCard,
    InternalIp,
    PasswordField,
    Custom
}

public static class SensitiveKindExtensions
{
    public static string DisplayName(this SensitiveKind kind) => kind switch
    {
        SensitiveKind.ApiKey => "API 密钥",
        SensitiveKind.Token => "认证令牌",
        SensitiveKind.Email => "邮箱地址",
        SensitiveKind.Phone => "手机号",
        SensitiveKind.IdCard => "身份证号",
        SensitiveKind.BankCard => "银行卡号",
        SensitiveKind.InternalIp => "内网地址",
        SensitiveKind.PasswordField => "密码输入框",
        SensitiveKind.Custom => "自定义脱敏",
        _ => "敏感信息"
    };
}

public sealed class SensitiveRegion
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public RectD Rect { get; set; }
    public SensitiveKind Kind { get; set; }
    public string? MatchedPreview { get; set; }
    public bool Enabled { get; set; } = true;

    public SensitiveRegion(RectD rect, SensitiveKind kind, string? matchedPreview = null, bool enabled = true, Guid? id = null)
    {
        Id = id ?? Guid.NewGuid();
        Rect = rect;
        Kind = kind;
        MatchedPreview = matchedPreview;
        Enabled = enabled;
    }
}

public sealed class SopStepEvent
{
    public Guid StepId { get; init; } = Guid.NewGuid();
    public int Index { get; set; } = 1;
    public long TimestampMs { get; set; }
    public StepGesture Gesture { get; set; } = StepGesture.Click;
    public List<string> Modifiers { get; set; } = new();
    public string FramePrePath { get; set; } = string.Empty;
    public SizeD FrameSizePx { get; set; }
    public double ScaleFactor { get; set; } = 2.0;

    public WindowContext WindowContext { get; set; } = new(string.Empty, string.Empty, string.Empty, new RectD(0, 0, 1, 1));
    public PointD PointerNorm { get; set; }
    public PointD? DragEndNorm { get; set; }
    public NormalizedTargetRect TargetRectNorm { get; set; } = new(RectD.Zero, TargetRectSource.PointFallback);
    public List<RectD> SiblingRectsNorm { get; set; } = new();
    public ElementSemantics Semantics { get; set; } = new(string.Empty, string.Empty, false);
    public List<SensitiveRegion> SensitiveRectsNorm { get; set; } = new();

    public string? CustomTitle { get; set; }
    public PointD? CustomFocusNorm { get; set; }
    public bool IsActivationNoise { get; set; }

    public SizeD FrameSizePt
    {
        get
        {
            double scale = Math.Max(ScaleFactor, 1.0);
            return new SizeD(FrameSizePx.Width / scale, FrameSizePx.Height / scale);
        }
    }

    public string ResolvedTitle
    {
        get
        {
            string? trimmed = CustomTitle?.Trim();
            if (!string.IsNullOrEmpty(trimmed))
            {
                return trimmed;
            }

            return CopyGenerator.GenerateTitle(this);
        }
    }
}

public enum FilmAspectRatio
{
    Ratio16x10,
    Ratio4x3
}

public static class FilmAspectRatioExtensions
{
    public static SizeD ViewportSizePt(this FilmAspectRatio ratio) => ratio switch
    {
        FilmAspectRatio.Ratio16x10 => new SizeD(720.0, 450.0),
        FilmAspectRatio.Ratio4x3 => new SizeD(720.0, 540.0),
        _ => new SizeD(720.0, 450.0)
    };

    public static double AspectRatioValue(this FilmAspectRatio ratio)
    {
        SizeD size = ratio.ViewportSizePt();
        return size.Width / size.Height;
    }

    public static string DisplayName(this FilmAspectRatio ratio) => ratio switch
    {
        FilmAspectRatio.Ratio16x10 => "16:10 宽幅",
        FilmAspectRatio.Ratio4x3 => "4:3 竖流",
        _ => "16:10 宽幅"
    };
}

public enum FilmThemeId
{
    DarkroomSilver,
    FujiWarmWhite,
    AuroraStudio,
    MinimalDocWhite
}

public static class FilmThemeIdExtensions
{
    public static string DisplayName(this FilmThemeId id) => id switch
    {
        FilmThemeId.DarkroomSilver => "暗房银盐",
        FilmThemeId.FujiWarmWhite => "富士暖白",
        FilmThemeId.AuroraStudio => "极光工作室",
        FilmThemeId.MinimalDocWhite => "极简文档白",
        _ => "暗房银盐"
    };

    public static string Subtitle(this FilmThemeId id) => id switch
    {
        FilmThemeId.DarkroomSilver => "深炭胶片 · 齿孔琥珀",
        FilmThemeId.FujiWarmWhite => "暖白纸感 · 深青焦点",
        FilmThemeId.AuroraStudio => "极光渐变 · 亮青聚光",
        FilmThemeId.MinimalDocWhite => "纯净文档 · 高对比黑边",
        _ => string.Empty
    };
}

public sealed record FilmRenderOptions(
    FilmThemeId Theme = FilmThemeId.DarkroomSilver,
    FilmAspectRatio AspectRatio = FilmAspectRatio.Ratio16x10,
    double Scale = 2.0,
    double OuterPaddingPt = 36.0,
    double SlateBarHeightPt = 64.0,
    double SlateGapPt = 16.0)
{
    public SizeD CardSizePt
    {
        get
        {
            SizeD vp = AspectRatio.ViewportSizePt();
            return new SizeD(
                vp.Width + OuterPaddingPt * 2.0,
                OuterPaddingPt + vp.Height + SlateGapPt + SlateBarHeightPt + OuterPaddingPt);
        }
    }

    public SizeD CardSizePx
    {
        get
        {
            SizeD pt = CardSizePt;
            return new SizeD(Math.Round(pt.Width * Scale), Math.Round(pt.Height * Scale));
        }
    }

    public SizeD ViewportSizePx
    {
        get
        {
            SizeD vp = AspectRatio.ViewportSizePt();
            return new SizeD(Math.Round(vp.Width * Scale), Math.Round(vp.Height * Scale));
        }
    }
}

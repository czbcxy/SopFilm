using System.Collections.Generic;
using SopFilm.Core;
using Xunit;

namespace SopFilm.Core.Tests;

public sealed class FramingEngineTests
{
    private static readonly SizeD FramePx = new(2560, 1600); // 1280x800pt @ 2x
    private static readonly SizeD FramePt = new(1280, 800);

    private static SopStepEvent MakeStep(
        RectD windowPt,
        RectD targetPt,
        PointD? pointerPt = null,
        List<RectD>? siblingsPt = null,
        StepGesture gesture = StepGesture.Click)
    {
        PointD ptr = pointerPt ?? new PointD(targetPt.MidX, targetPt.MidY);
        List<RectD> sibNorms = new();
        if (siblingsPt is not null)
        {
            foreach (RectD s in siblingsPt)
            {
                sibNorms.Add(CoordinateNormalizer.NormalizeLogicalRect(s, FramePt));
            }
        }

        return new SopStepEvent
        {
            Index = 1,
            TimestampMs = 1700000000000,
            Gesture = gesture,
            FrameSizePx = FramePx,
            ScaleFactor = 2.0,
            WindowContext = new WindowContext(
                "CloudSail Studio",
                "CloudSail.exe",
                "工作流总览",
                CoordinateNormalizer.NormalizeLogicalRect(windowPt, FramePt)),
            PointerNorm = CoordinateNormalizer.NormalizePoint(ptr, new RectD(0, 0, FramePt.Width, FramePt.Height)),
            TargetRectNorm = new NormalizedTargetRect(
                CoordinateNormalizer.NormalizeLogicalRect(targetPt, FramePt),
                TargetRectSource.Uia),
            SiblingRectsNorm = sibNorms,
            Semantics = new ElementSemantics("Button", "提交")
        };
    }

    [Fact]
    public void CoordinateNormalizer_HandlesNegativeSecondaryDisplayOrigin()
    {
        RectD leftDisplay = new(-1920, 0, 1920, 1080);
        PointD pt = CoordinateNormalizer.NormalizePoint(new PointD(-960, 540), leftDisplay);
        Assert.Equal(0.5, pt.X, 4);
        Assert.Equal(0.5, pt.Y, 4);

        RectD r = CoordinateNormalizer.NormalizeRect(new RectD(-1440, 270, 480, 270), leftDisplay);
        Assert.Equal(0.25, r.X, 4);
        Assert.Equal(0.25, r.Y, 4);
        Assert.Equal(0.25, r.Width, 4);
        Assert.Equal(0.25, r.Height, 4);
    }

    [Theory]
    [InlineData(FilmAspectRatio.Ratio16x10, 720.0, 450.0)]
    [InlineData(FilmAspectRatio.Ratio4x3, 720.0, 540.0)]
    public void ComputeFraming_EnforcesExactAspectRatioAndMaxZoomCap(
        FilmAspectRatio ratio,
        double expectedVpW,
        double expectedVpH)
    {
        // Tiny 24x24 icon inside a large 1200x760 window should never exceed 1.6x zoom.
        SopStepEvent step = MakeStep(
            windowPt: new RectD(40, 20, 1200, 760),
            targetPt: new RectD(600, 380, 24, 24));

        FramingResult result = FramingEngine.ComputeFraming(step, ratio);

        Assert.False(result.NeedsBackdropLetterbox);
        Assert.Equal(expectedVpW, result.ViewportSizePt.Width, 3);
        Assert.Equal(expectedVpH, result.ViewportSizePt.Height, 3);
        Assert.True(result.ZoomFactor <= FramingEngine.MaxZoom + 1e-6, $"ZoomFactor was {result.ZoomFactor}");
        Assert.True(result.CropRectPt.Width >= expectedVpW / FramingEngine.MaxZoom - 0.1);
        Assert.Equal(expectedVpW / expectedVpH, result.CropRectPt.Width / result.CropRectPt.Height, 3);
    }

    [Fact]
    public void ComputeFraming_SmallWindowUsesStudioBackdropLetterbox()
    {
        // Small 320x220 dialog is smaller than 450pt minCropWidth -> letterbox centered.
        SopStepEvent step = MakeStep(
            windowPt: new RectD(400, 240, 320, 220),
            targetPt: new RectD(520, 380, 96, 32));

        FramingResult result = FramingEngine.ComputeFraming(step, FilmAspectRatio.Ratio16x10);

        Assert.True(result.NeedsBackdropLetterbox);
        Assert.Null(result.Minimap);
        Assert.True(result.ZoomFactor <= FramingEngine.MaxZoom + 1e-6);
        Assert.True(result.ViewportContentRectPt.MinX > 0.0);
        Assert.True(result.ViewportContentRectPt.MinY > 0.0);
    }

    [Fact]
    public void ComputeFraming_Enforces32PtClearanceWhenNotHuggingWindowEdge()
    {
        // Target is 60pt from left edge of window (>= 16pt hug threshold), so crop must leave >= 32pt clearance.
        SopStepEvent step = MakeStep(
            windowPt: new RectD(80, 40, 1120, 720),
            targetPt: new RectD(140, 240, 110, 36));

        FramingResult result = FramingEngine.ComputeFraming(step, FilmAspectRatio.Ratio16x10);

        double leftClearance = 140.0 - result.CropRectPt.MinX;
        Assert.True(leftClearance >= FramingEngine.EdgeClearancePt - 0.5, $"Left clearance was {leftClearance}");
    }

    [Fact]
    public void ComputeFraming_SnapsWithin20PtToAvoidSiblingBisection()
    {
        // Place a sibling right on the natural left edge of the initial crop to verify +/-20pt snap avoids slicing it.
        RectD window = new(40, 20, 1200, 760);
        RectD target = new(600, 360, 100, 36);
        // Without sibling, crop is centered around midX=650 with width=450 -> [425, 875].
        // Place a sibling spanning [417, 437] so left edge x=425 bisects it right down the middle.
        RectD bisectedSibling = new(417, 360, 20, 36);

        SopStepEvent step = MakeStep(
            windowPt: window,
            targetPt: target,
            siblingsPt: new List<RectD> { bisectedSibling });

        FramingResult result = FramingEngine.ComputeFraming(step, FilmAspectRatio.Ratio16x10);

        Assert.Equal(0, result.BisectedSiblingCount);
    }

    [Fact]
    public void ComputeFraming_MinimapTriggersWhenCropAreaBelow45PercentAndAvoidsTarget()
    {
        // Large 1200x760 window, target near bottom-right -> minimap must NOT pick BottomRight.
        SopStepEvent step = MakeStep(
            windowPt: new RectD(40, 20, 1200, 760),
            targetPt: new RectD(1090, 710, 110, 36));

        FramingResult result = FramingEngine.ComputeFraming(step, FilmAspectRatio.Ratio16x10);

        Assert.NotNull(result.Minimap);
        Assert.NotEqual(MinimapCorner.BottomRight, result.Minimap!.Corner);
        Assert.False(result.Minimap.RectInViewportPt.Intersects(result.TargetRectInViewportPt));
    }

    [Fact]
    public void ComputeFraming_MinimapPrefersTopLeftOrBottomLeftOrBottomRightDeterministically()
    {
        // Target near top-left of large window -> BottomRight is farthest and non-overlapping.
        SopStepEvent step = MakeStep(
            windowPt: new RectD(40, 20, 1200, 760),
            targetPt: new RectD(70, 50, 110, 36));

        FramingResult result = FramingEngine.ComputeFraming(step, FilmAspectRatio.Ratio16x10);

        Assert.NotNull(result.Minimap);
        Assert.Equal(MinimapCorner.BottomRight, result.Minimap!.Corner);
    }
}

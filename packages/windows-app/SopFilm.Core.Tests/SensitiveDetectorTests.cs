using System.Collections.Generic;
using SopFilm.Core;
using Xunit;

namespace SopFilm.Core.Tests;

public sealed class SensitiveDetectorTests
{
    [Theory]
    [InlineData("sk-live-9482aBcDeFgHiJkLmNoPqR", SensitiveKind.ApiKey)]
    [InlineData("ghp_1234567890abcdef1234567890abcdef", SensitiveKind.ApiKey)]
    [InlineData("AKIAIOSFODNN7EXAMPLE", SensitiveKind.ApiKey)]
    [InlineData("Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9", SensitiveKind.Token)]
    [InlineData("eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTYifQ.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c", SensitiveKind.Token)]
    [InlineData("ops-admin@cloudsail.io", SensitiveKind.Email)]
    [InlineData("13812345678", SensitiveKind.Phone)]
    [InlineData("138-1234-5678", SensitiveKind.Phone)]
    [InlineData("11010519900307123X", SensitiveKind.IdCard)]
    [InlineData("192.168.10.42:8080", SensitiveKind.InternalIp)]
    [InlineData("6222 0210 0112 3456 789", SensitiveKind.BankCard)]
    public void ClassifyText_DetectsExpectedSensitiveKind(string input, SensitiveKind expected)
    {
        var result = SensitiveDetector.ClassifyText(input);
        Assert.NotNull(result);
        Assert.Equal(expected, result!.Value.Kind);
    }

    [Theory]
    [InlineData("新建工作流")]
    [InlineData("验证连接")]
    [InlineData("导出为高清长图")]
    [InlineData("v2.4.1-release")]
    public void ClassifyText_IgnoresOrdinaryUiLabels(string input)
    {
        var result = SensitiveDetector.ClassifyText(input);
        Assert.Null(result);
    }

    [Fact]
    public void DetectRegions_MasksBackgroundSecretsAndProtectsClickedButton()
    {
        RectD clickedButton = new(0.50, 0.50, 0.12, 0.05);
        List<RecognizedTextBox> boxes = new()
        {
            // Sensitive text inside the clicked non-secure button should be protected from masking.
            new("support@company.com", new RectD(0.51, 0.51, 0.10, 0.03)),
            // Background API key should be masked.
            new("sk-prod-abcdef1234567890", new RectD(0.20, 0.20, 0.25, 0.03)),
            // Background ID card should be masked.
            new("110105199003071234", new RectD(0.20, 0.28, 0.20, 0.03))
        };

        List<SensitiveRegion> regions = SensitiveDetector.DetectRegions(boxes, clickedButton, isSecureField: false);

        Assert.Equal(2, regions.Count);
        Assert.Contains(regions, r => r.Kind == SensitiveKind.ApiKey && r.Enabled);
        Assert.Contains(regions, r => r.Kind == SensitiveKind.IdCard && r.Enabled);
    }

    [Fact]
    public void DetectRegions_AlwaysMasksSecurePasswordField()
    {
        RectD pwdRect = new(0.30, 0.40, 0.20, 0.04);
        List<SensitiveRegion> regions = SensitiveDetector.DetectRegions(
            new List<RecognizedTextBox>(),
            pwdRect,
            isSecureField: true);

        SensitiveRegion region = Assert.Single(regions);
        Assert.Equal(SensitiveKind.PasswordField, region.Kind);
        Assert.True(region.Enabled);
        Assert.Equal(pwdRect, region.Rect);
    }
}

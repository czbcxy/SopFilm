using SopFilm.Core;
using Xunit;

namespace SopFilm.Core.Tests;

public sealed class CopyGeneratorTests
{
    [Fact]
    public void GenerateTitle_SupportsWindowsUiaAndAxRoles()
    {
        Assert.Equal("点击「新建工作流」按钮", CopyGenerator.GenerateTitle(StepGesture.Click, "Button", "新建工作流", 1));
        Assert.Equal("点击「新建工作流」按钮", CopyGenerator.GenerateTitle(StepGesture.Click, "ControlType.Button", "新建工作流", 1));
        Assert.Equal("点击「提交按钮」", CopyGenerator.GenerateTitle(StepGesture.Click, "Button", "提交按钮", 1));
        Assert.Equal("输入「API Key」", CopyGenerator.GenerateTitle(StepGesture.Click, "Edit", "API Key", 2));
        Assert.Equal("勾选「记住我」", CopyGenerator.GenerateTitle(StepGesture.Click, "CheckBox", "记住我", 3));
        Assert.Equal("双击「导出为高清长图」菜单项", CopyGenerator.GenerateTitle(StepGesture.DoubleClick, "MenuItem", "导出为高清长图", 3));
        Assert.Equal("输入密码内容", CopyGenerator.GenerateTitle(StepGesture.Click, "Edit", "", 4, isSecureField: true));
        Assert.Equal("点击第 5 步位置", CopyGenerator.GenerateTitle(StepGesture.Click, "", "", 5));
    }

    [Fact]
    public void FormatHelpers_ProduceExpectedStrings()
    {
        Assert.Equal("01 / 04", CopyGenerator.FormatStepCounter(1, 4));
        Assert.Equal("Ctrl + Shift + E", CopyGenerator.FormatShortcutCapsule(new[] { "Ctrl", "Shift", "E" }));
        Assert.Null(CopyGenerator.FormatShortcutCapsule(new[] { " ", "" }));
    }
}

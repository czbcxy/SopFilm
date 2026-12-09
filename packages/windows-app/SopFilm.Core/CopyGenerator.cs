using System;
using System.Collections.Generic;
using System.Globalization;

namespace SopFilm.Core;

/// <summary>
/// Deterministic Chinese step headline, shortcut capsule, and step counter formatter.
/// Supports both Windows UIAutomation ControlType names and macOS AX role names.
/// </summary>
public static class CopyGenerator
{
    public static string GenerateTitle(SopStepEvent step) =>
        GenerateTitle(
            step.Gesture,
            step.Semantics.Role,
            step.Semantics.RawLabel,
            step.Index,
            step.Semantics.IsSecureField);

    public static string GenerateTitle(
        StepGesture gesture,
        string? role,
        string? rawLabel,
        int index,
        bool isSecureField = false)
    {
        string cleaned = SanitizeLabel(rawLabel);
        int stepNum = Math.Max(index, 1);
        string normalizedRole = (role ?? string.Empty).Trim();

        if (isSecureField)
        {
            return string.IsNullOrEmpty(cleaned) ? "输入密码内容" : $"输入「{cleaned}」";
        }

        if (string.IsNullOrEmpty(cleaned))
        {
            return gesture switch
            {
                StepGesture.Click => $"点击第 {stepNum} 步位置",
                StepGesture.DoubleClick => $"双击第 {stepNum} 步位置",
                StepGesture.RightClick => $"右键第 {stepNum} 步位置",
                StepGesture.Drag => $"拖动第 {stepNum} 步区域",
                _ => $"点击第 {stepNum} 步位置"
            };
        }

        string noun = RoleNoun(normalizedRole);
        bool shouldAppendNoun = !string.IsNullOrEmpty(noun) && !cleaned.EndsWith(noun, StringComparison.Ordinal);

        return gesture switch
        {
            StepGesture.DoubleClick => shouldAppendNoun ? $"双击「{cleaned}」{noun}" : $"双击「{cleaned}」",
            StepGesture.RightClick => shouldAppendNoun ? $"右键「{cleaned}」{noun}" : $"右键「{cleaned}」",
            StepGesture.Drag => $"拖动「{cleaned}」到目标位置",
            StepGesture.Click => normalizedRole switch
            {
                "AXTextField" or "AXTextArea" or "AXSearchField" or "AXComboBox" or "Edit" or "ControlType.Edit" or "Document" or "ControlType.Document"
                    => $"输入「{cleaned}」",
                "AXCheckBox" or "CheckBox" or "ControlType.CheckBox"
                    => $"勾选「{cleaned}」",
                "AXRadioButton" or "RadioButton" or "ControlType.RadioButton"
                    => $"选择「{cleaned}」",
                "AXTab" or "TabItem" or "ControlType.TabItem"
                    => shouldAppendNoun ? $"切换到「{cleaned}」{noun}" : $"切换到「{cleaned}」",
                "AXPopUpButton" or "ComboBox" or "ControlType.ComboBox" or "SplitButton" or "ControlType.SplitButton"
                    => $"展开「{cleaned}」选项",
                _ => shouldAppendNoun ? $"点击「{cleaned}」{noun}" : $"点击「{cleaned}」"
            },
            _ => $"点击「{cleaned}」"
        };
    }

    public static string? FormatShortcutCapsule(IEnumerable<string>? modifiers)
    {
        if (modifiers is null)
        {
            return null;
        }

        List<string> filtered = new();
        foreach (string item in modifiers)
        {
            string trimmed = (item ?? string.Empty).Trim();
            if (!string.IsNullOrEmpty(trimmed))
            {
                filtered.Add(trimmed);
            }
        }

        return filtered.Count == 0 ? null : string.Join(" + ", filtered);
    }

    public static string FormatStepCounter(int index, int total)
    {
        int current = Math.Max(index, 1);
        int count = Math.Max(total, current);
        return string.Create(CultureInfo.InvariantCulture, $"{current:D2} / {count:D2}");
    }

    private static string SanitizeLabel(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw))
        {
            return string.Empty;
        }

        string collapsed = raw.Replace("\r", " ").Replace("\n", " ").Replace("\t", " ").Trim();
        if (collapsed.Length <= 24)
        {
            return collapsed;
        }

        return collapsed[..24] + "…";
    }

    private static string RoleNoun(string role) => role switch
    {
        "AXButton" or "Button" or "ControlType.Button" => "按钮",
        "AXMenuItem" or "MenuItem" or "ControlType.MenuItem" => "菜单项",
        "AXTab" or "TabItem" or "ControlType.TabItem" => "标签页",
        "AXLink" or "Hyperlink" or "ControlType.Hyperlink" => "链接",
        "AXRow" or "AXCell" or "ListItem" or "ControlType.ListItem" or "DataItem" or "ControlType.DataItem" or "TreeItem" or "ControlType.TreeItem" => "列表项",
        "AXCheckBox" or "CheckBox" or "ControlType.CheckBox" => "复选框",
        "AXPopUpButton" or "AXComboBox" or "ComboBox" or "ControlType.ComboBox" => "下拉项",
        "AXTextField" or "AXTextArea" or "AXSecureTextField" or "Edit" or "ControlType.Edit" => "输入框",
        _ => string.Empty
    };
}

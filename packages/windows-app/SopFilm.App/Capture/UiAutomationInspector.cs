using System;
using System.Collections.Generic;
using System.Windows.Automation;
using SopFilm.Core;

namespace SopFilm.App.Capture;

internal sealed record UiInspectionResult(
    RectD? TargetRectPx,
    TargetRectSource Source,
    ElementSemantics Semantics,
    List<RectD> SiblingRectsPx,
    List<RecognizedTextBox> ExposedTextBoxesPx,
    List<RectD> SecureFieldRectsPx);

/// <summary>
/// Inspects the Windows UIAutomation tree at the clicked physical screen pixel to
/// acquire crisp control bounds, semantic name, ControlType, password-field status,
/// and nearby sibling controls for anti-bisection framing &amp; privacy masking.
/// </summary>
internal static class UiAutomationInspector
{
    private const int MaxSiblingScan = 24;

    public static UiInspectionResult InspectAt(int screenX, int screenY)
    {
        List<RectD> siblings = new();
        List<RecognizedTextBox> exposedTexts = new();
        List<RectD> secureFields = new();

        try
        {
            AutomationElement? element = AutomationElement.FromPoint(new System.Windows.Point(screenX, screenY));
            if (element is null)
            {
                return Fallback(screenX, screenY);
            }

            AutomationElement.AutomationElementInformation info = element.Current;
            RectD? targetRect = ToValidRect(info.BoundingRectangle);

            string controlType = info.ControlType?.ProgrammaticName ?? string.Empty;
            if (controlType.StartsWith("ControlType.", StringComparison.Ordinal))
            {
                controlType = controlType["ControlType.".Length..];
            }

            string label = (info.Name ?? string.Empty).Trim();
            if (string.IsNullOrEmpty(label))
            {
                label = (info.HelpText ?? string.Empty).Trim();
            }

            bool isPassword = info.IsPassword;
            if (isPassword && targetRect.HasValue)
            {
                secureFields.Add(targetRect.Value);
            }

            // Collect immediate sibling controls for anti-bisection & local privacy scanning.
            try
            {
                AutomationElement? parent = TreeWalker.ControlViewWalker.GetParent(element);
                if (parent is not null)
                {
                    AutomationElement? child = TreeWalker.ControlViewWalker.GetFirstChild(parent);
                    int scanned = 0;
                    while (child is not null && scanned < MaxSiblingScan)
                    {
                        scanned++;
                        try
                        {
                            AutomationElement.AutomationElementInformation cInfo = child.Current;
                            RectD? cRect = ToValidRect(cInfo.BoundingRectangle);
                            if (cRect.HasValue && cRect.Value.Width >= 8 && cRect.Value.Height >= 8)
                            {
                                siblings.Add(cRect.Value);
                                if (cInfo.IsPassword)
                                {
                                    secureFields.Add(cRect.Value);
                                }

                                string? textCandidate = ExtractReadableText(child, cInfo);
                                if (!string.IsNullOrWhiteSpace(textCandidate))
                                {
                                    exposedTexts.Add(new RecognizedTextBox(textCandidate, cRect.Value));
                                }
                            }
                        }
                        catch
                        {
                            // Skip inaccessible sibling.
                        }

                        child = TreeWalker.ControlViewWalker.GetNextSibling(child);
                    }
                }
            }
            catch
            {
                // Parent traversal is optional; ignore UIA tree errors.
            }

            if (targetRect.HasValue && targetRect.Value.Width >= 6 && targetRect.Value.Height >= 6)
            {
                return new UiInspectionResult(
                    targetRect.Value,
                    TargetRectSource.Uia,
                    new ElementSemantics(controlType, label, isPassword),
                    siblings,
                    exposedTexts,
                    secureFields);
            }

            return new UiInspectionResult(
                MakeFallbackBox(screenX, screenY),
                TargetRectSource.PointFallback,
                new ElementSemantics(controlType, label, isPassword),
                siblings,
                exposedTexts,
                secureFields);
        }
        catch
        {
            return Fallback(screenX, screenY);
        }
    }

    private static string? ExtractReadableText(AutomationElement element, AutomationElement.AutomationElementInformation info)
    {
        if (info.IsPassword)
        {
            return null;
        }

        if (element.TryGetCurrentPattern(ValuePattern.Pattern, out object? patternObj)
            && patternObj is ValuePattern valuePattern)
        {
            string? val = valuePattern.Current.Value;
            if (!string.IsNullOrWhiteSpace(val))
            {
                return val;
            }
        }

        return string.IsNullOrWhiteSpace(info.Name) ? null : info.Name;
    }

    private static RectD? ToValidRect(System.Windows.Rect rect)
    {
        if (rect.IsEmpty
            || double.IsNaN(rect.X) || double.IsNaN(rect.Y)
            || double.IsNaN(rect.Width) || double.IsNaN(rect.Height)
            || double.IsInfinity(rect.Width) || double.IsInfinity(rect.Height)
            || rect.Width <= 0.0 || rect.Height <= 0.0)
        {
            return null;
        }

        return new RectD(rect.X, rect.Y, rect.Width, rect.Height);
    }

    private static RectD MakeFallbackBox(int x, int y) => new(x - 60.0, y - 22.0, 120.0, 44.0);

    private static UiInspectionResult Fallback(int x, int y) =>
        new(
            MakeFallbackBox(x, y),
            TargetRectSource.PointFallback,
            new ElementSemantics(string.Empty, string.Empty, false),
            new List<RectD>(),
            new List<RecognizedTextBox>(),
            new List<RectD>());
}

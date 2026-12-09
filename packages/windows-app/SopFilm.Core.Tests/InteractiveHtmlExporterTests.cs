using System;
using System.Collections.Generic;
using System.Text.Json;
using System.Text.RegularExpressions;
using SopFilm.Core;
using Xunit;

namespace SopFilm.Core.Tests;

public sealed class InteractiveHtmlExporterTests
{
    [Fact]
    public void ExportHtml_EscapesScriptBreakoutAndHtmlTagsAgainstXss()
    {
        const string malicious = "</script><script>alert('xss')</script><img src=x onerror=alert(1)>";
        SopStepEvent step = new()
        {
            Index = 1,
            FrameSizePx = new SizeD(2560, 1600),
            ScaleFactor = 2.0,
            WindowContext = new WindowContext(
                "App " + malicious,
                "app.exe",
                "Win " + malicious,
                new RectD(0.05, 0.05, 0.90, 0.90)),
            PointerNorm = new PointD(0.5, 0.5),
            TargetRectNorm = new NormalizedTargetRect(new RectD(0.45, 0.45, 0.1, 0.05), TargetRectSource.Uia),
            Semantics = new ElementSemantics("Button", "Safe"),
            CustomTitle = "Step " + malicious + "\u2028\u2029"
        };

        FramingResult framing = FramingEngine.ComputeFraming(step, FilmAspectRatio.Ratio16x10);
        string html = InteractiveHtmlExporter.ExportHtml(
            new List<HtmlStepMedia>
            {
                new(step, framing, "data:image/png;base64,iVBORw0KGgo=", "data:image/jpeg;base64,/9j/4AAQ")
            },
            documentTitle: "Doc " + malicious,
            theme: FilmThemeId.DarkroomSilver);

        // Must have zero external HTTP/HTTPS URLs.
        Assert.DoesNotContain("http://", html, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("https://", html, StringComparison.OrdinalIgnoreCase);

        // Title in HTML must be entity-escaped.
        Assert.Contains("&lt;/script&gt;&lt;script&gt;alert(&#39;xss&#39;)&lt;/script&gt;", html);
        Assert.DoesNotContain("<script>alert('xss')</script>", html);

        // Extract the JSON payload from <script id="sop-film-data"> and verify zero raw '<' or '>' or U+2028/U+2029.
        Match match = Regex.Match(
            html,
            @"<script id=""sop-film-data"" type=""application/json"">(.*?)</script>",
            RegexOptions.Singleline);
        Assert.True(match.Success);

        string jsonBlock = match.Groups[1].Value;
        Assert.DoesNotContain("<", jsonBlock);
        Assert.DoesNotContain(">", jsonBlock);
        Assert.DoesNotContain("\u2028", jsonBlock);
        Assert.DoesNotContain("\u2029", jsonBlock);
        Assert.Contains("\\u003c/script\\u003e", jsonBlock);

        // Ensure JSON parses cleanly back to original string.
        using JsonDocument doc = JsonDocument.Parse(jsonBlock);
        JsonElement first = doc.RootElement[0];
        Assert.Contains("</script><script>alert('xss')</script>", first.GetProperty("title").GetString());
    }
}

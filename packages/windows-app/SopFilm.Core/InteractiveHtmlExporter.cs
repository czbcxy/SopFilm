using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace SopFilm.Core;

public sealed record HtmlStepMedia(
    SopStepEvent Step,
    FramingResult Framing,
    string FrameDataUri,
    string? ContextThumbDataUri = null);

/// <summary>
/// Exports a 100% self-contained offline single-file interactive HTML SOP viewer:
/// - Zero external links/CDNs
/// - Inline CSS, vanilla JS, base64 step frames, and hover global context locator
/// - Escapes &lt;, &gt;, U+2028, U+2029 inside embedded JSON script blocks to prevent XSS
/// </summary>
public static class InteractiveHtmlExporter
{
    private sealed class ExportedStepPayload
    {
        [JsonPropertyName("index")] public int Index { get; init; }
        [JsonPropertyName("total")] public int Total { get; init; }
        [JsonPropertyName("title")] public string Title { get; init; } = string.Empty;
        [JsonPropertyName("appName")] public string AppName { get; init; } = string.Empty;
        [JsonPropertyName("windowTitle")] public string WindowTitle { get; init; } = string.Empty;
        [JsonPropertyName("gesture")] public string Gesture { get; init; } = "click";
        [JsonPropertyName("shortcut")] public string? Shortcut { get; init; }
        [JsonPropertyName("sourceBadge")] public string SourceBadge { get; init; } = string.Empty;
        [JsonPropertyName("zoomLabel")] public string ZoomLabel { get; init; } = "1.00x";
        [JsonPropertyName("frameDataURI")] public string FrameDataUri { get; init; } = string.Empty;
        [JsonPropertyName("contextThumbDataURI")] public string? ContextThumbDataUri { get; init; }
        [JsonPropertyName("highlightX")] public double HighlightX { get; init; }
        [JsonPropertyName("highlightY")] public double HighlightY { get; init; }
        [JsonPropertyName("highlightW")] public double HighlightW { get; init; }
        [JsonPropertyName("highlightH")] public double HighlightH { get; init; }
        [JsonPropertyName("sensitiveCount")] public int SensitiveCount { get; init; }
    }

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        WriteIndented = false
    };

    public static string ExportHtml(
        IReadOnlyList<HtmlStepMedia> items,
        string? documentTitle = null,
        FilmThemeId theme = FilmThemeId.DarkroomSilver)
    {
        FilmThemePalette palette = FilmThemePalette.ForTheme(theme);
        string resolvedTitle = ResolveTitle(documentTitle, items);
        int total = items.Count;

        List<ExportedStepPayload> payloads = new(total);
        for (int i = 0; i < total; i++)
        {
            HtmlStepMedia item = items[i];
            SopStepEvent step = item.Step;
            FramingResult framing = item.Framing;

            RectD winRect = framing.WindowRectPt;
            RectD cropRect = framing.CropRectPt;
            double hlX = (cropRect.MinX - winRect.MinX) / Math.Max(winRect.Width, 1.0);
            double hlY = (cropRect.MinY - winRect.MinY) / Math.Max(winRect.Height, 1.0);
            double hlW = cropRect.Width / Math.Max(winRect.Width, 1.0);
            double hlH = cropRect.Height / Math.Max(winRect.Height, 1.0);

            int enabledMaskCount = step.SensitiveRectsNorm.Count(r => r.Enabled);

            payloads.Add(new ExportedStepPayload
            {
                Index = i + 1,
                Total = total,
                Title = step.ResolvedTitle,
                AppName = step.WindowContext.AppName,
                WindowTitle = step.WindowContext.WindowTitle,
                Gesture = step.Gesture.RawValue(),
                Shortcut = CopyGenerator.FormatShortcutCapsule(step.Modifiers),
                SourceBadge = step.TargetRectNorm.Source.DisplayBadge(),
                ZoomLabel = string.Create(CultureInfo.InvariantCulture, $"{framing.ZoomFactor:F2}x"),
                FrameDataUri = item.FrameDataUri,
                ContextThumbDataUri = item.ContextThumbDataUri,
                HighlightX = hlX,
                HighlightY = hlY,
                HighlightW = hlW,
                HighlightH = hlH,
                SensitiveCount = enabledMaskCount
            });
        }

        string safeJson = EscapeJsonForScriptTag(JsonSerializer.Serialize(payloads, JsonOptions));
        string escapedTitle = EscapeHtml(resolvedTitle);
        string bgTop = palette.BackgroundTop.CssHex;
        string bgBottom = palette.BackgroundBottom.CssHex;
        string accent = palette.Accent.CssHex;
        string primaryText = palette.PrimaryText.CssHex;
        string secondaryText = palette.SecondaryText.CssHex;
        string surface = palette.IsDark ? "rgba(255,255,255,0.06)" : "rgba(15,23,42,0.05)";
        string border = palette.IsDark ? "rgba(255,255,255,0.14)" : "rgba(15,23,42,0.14)";

        return $$"""
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>{{escapedTitle}} — 点哪生哪 · SOP Film</title>
<style>
  :root {
    --bg-top: {{bgTop}};
    --bg-bottom: {{bgBottom}};
    --accent: {{accent}};
    --text-primary: {{primaryText}};
    --text-secondary: {{secondaryText}};
    --surface: {{surface}};
    --border: {{border}};
  }
  * { box-sizing: border-box; }
  html, body {
    margin: 0;
    padding: 0;
    min-height: 100%;
    background: linear-gradient(155deg, var(--bg-top), var(--bg-bottom));
    color: var(--text-primary);
    font-family: "Microsoft YaHei UI", "Segoe UI", -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
    -webkit-font-smoothing: antialiased;
  }
  .shell { max-width: 980px; margin: 0 auto; padding: 28px 20px 64px; }
  .topbar {
    display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between;
    gap: 12px; padding-bottom: 18px; border-bottom: 1px solid var(--border); margin-bottom: 24px;
  }
  .title-block h1 { margin: 0 0 6px; font-size: 22px; letter-spacing: -0.01em; }
  .title-block .meta { font-size: 13px; color: var(--text-secondary); }
  .controls { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
  button.btn {
    appearance: none; border: 1px solid var(--border); background: var(--surface);
    color: var(--text-primary); padding: 7px 13px; border-radius: 8px;
    font-size: 13px; font-weight: 500; cursor: pointer;
    transition: transform 0.12s ease, border-color 0.15s ease, background 0.15s ease;
  }
  button.btn:hover { border-color: var(--accent); transform: translateY(-1px); }
  button.btn.active { background: var(--accent); color: #0b0e14; border-color: var(--accent); font-weight: 600; }
  .stage { position: relative; }
  .step-card {
    background: var(--surface); border: 1px solid var(--border); border-radius: 16px;
    padding: 16px; margin-bottom: 22px; transition: border-color 0.15s ease;
  }
  .step-card:hover { border-color: var(--accent); }
  .step-head {
    display: flex; align-items: center; justify-content: space-between;
    gap: 10px; margin-bottom: 12px; flex-wrap: wrap;
  }
  .step-title-wrap { display: flex; align-items: center; gap: 10px; }
  .step-num {
    font-family: "Cascadia Mono", Consolas, ui-monospace, monospace;
    font-size: 12px; font-weight: 700; padding: 4px 9px; border-radius: 6px;
    background: var(--accent); color: #0b0e14;
  }
  .step-title { font-size: 16px; font-weight: 600; }
  .step-badges { display: flex; align-items: center; gap: 6px; font-size: 12px; color: var(--text-secondary); }
  .badge { border: 1px solid var(--border); padding: 3px 8px; border-radius: 6px; background: var(--surface); }
  .frame-wrap { position: relative; border-radius: 12px; overflow: hidden; cursor: zoom-in; }
  .frame-wrap img.main-frame { display: block; width: 100%; height: auto; border-radius: 12px; }
  .context-popover {
    position: absolute; right: 16px; bottom: 16px; width: 240px;
    background: rgba(12, 15, 22, 0.92); border: 1px solid var(--accent); border-radius: 10px;
    padding: 8px; box-shadow: 0 12px 30px rgba(0, 0, 0, 0.45);
    opacity: 0; pointer-events: none; transform: translateY(6px);
    transition: opacity 0.16s ease, transform 0.16s ease;
  }
  .frame-wrap.show-context .context-popover { opacity: 1; transform: translateY(0); }
  .context-label { font-size: 11px; color: #e2e8f0; margin-bottom: 6px; display: flex; justify-content: space-between; }
  .context-img-box { position: relative; width: 100%; border-radius: 6px; overflow: hidden; }
  .context-img-box img { display: block; width: 100%; height: auto; }
  .context-hl {
    position: absolute; border: 2px solid var(--accent); background: rgba(245, 158, 11, 0.18);
    box-shadow: 0 0 0 9999px rgba(0, 0, 0, 0.35); pointer-events: none;
  }
  .pager-bar { display: flex; align-items: center; justify-content: space-between; gap: 12px; margin-top: 14px; }
  .thumb-strip { display: flex; gap: 8px; overflow-x: auto; padding: 6px 2px; margin-top: 12px; }
  .thumb-item {
    flex: 0 0 auto; width: 112px; border-radius: 8px; border: 2px solid transparent;
    overflow: hidden; cursor: pointer; opacity: 0.7;
    transition: opacity 0.15s ease, border-color 0.15s ease; background: var(--surface);
  }
  .thumb-item.active { border-color: var(--accent); opacity: 1; }
  .thumb-item img { display: block; width: 100%; height: auto; }
  .lightbox {
    position: fixed; inset: 0; background: rgba(5, 8, 15, 0.90); display: none;
    align-items: center; justify-content: center; padding: 24px; z-index: 999; cursor: zoom-out;
  }
  .lightbox.open { display: flex; }
  .lightbox img { max-width: 96vw; max-height: 92vh; border-radius: 12px; box-shadow: 0 24px 64px rgba(0,0,0,0.65); }
  footer { text-align: center; margin-top: 36px; font-size: 12px; color: var(--text-secondary); opacity: 0.85; }
</style>
</head>
<body>
<div class="shell">
  <header class="topbar">
    <div class="title-block">
      <h1>{{escapedTitle}}</h1>
      <div class="meta" id="metaLine">共 {{total}} 步 · 键盘 ← / → 切换 · 点击画面放大特写</div>
    </div>
    <div class="controls">
      <button class="btn active" id="modePagerBtn" type="button">胶片翻页</button>
      <button class="btn" id="modeScrollBtn" type="button">长图滚览</button>
      <button class="btn" id="toggleContextBtn" type="button">全局定位</button>
    </div>
  </header>
  <main id="stage" class="stage"></main>
  <footer>点哪生哪 · SOP Film · 本地离线自包含交互胶片</footer>
</div>
<div class="lightbox" id="lightbox" role="dialog" aria-modal="true">
  <img id="lightboxImg" alt="放大预览" />
</div>
<script id="sop-film-data" type="application/json">{{safeJson}}</script>
<script>
(function() {
  const steps = JSON.parse(document.getElementById('sop-film-data').textContent || '[]');
  const stage = document.getElementById('stage');
  const modePagerBtn = document.getElementById('modePagerBtn');
  const modeScrollBtn = document.getElementById('modeScrollBtn');
  const toggleContextBtn = document.getElementById('toggleContextBtn');
  const lightbox = document.getElementById('lightbox');
  const lightboxImg = document.getElementById('lightboxImg');
  let mode = 'pager';
  let currentIndex = 0;
  let alwaysShowContext = false;

  function pad2(n) { return String(n).padStart(2, '0'); }

  function buildCard(step) {
    const card = document.createElement('section');
    card.className = 'step-card';

    const head = document.createElement('div');
    head.className = 'step-head';

    const titleWrap = document.createElement('div');
    titleWrap.className = 'step-title-wrap';
    const numSpan = document.createElement('span');
    numSpan.className = 'step-num';
    numSpan.textContent = pad2(step.index) + ' / ' + pad2(step.total);
    const titleSpan = document.createElement('span');
    titleSpan.className = 'step-title';
    titleSpan.textContent = step.title;
    titleWrap.appendChild(numSpan);
    titleWrap.appendChild(titleSpan);

    const badges = document.createElement('div');
    badges.className = 'step-badges';
    if (step.appName) {
      const b = document.createElement('span');
      b.className = 'badge';
      b.textContent = step.appName;
      badges.appendChild(b);
    }
    if (step.shortcut) {
      const b = document.createElement('span');
      b.className = 'badge';
      b.textContent = step.shortcut;
      badges.appendChild(b);
    }
    const zoomB = document.createElement('span');
    zoomB.className = 'badge';
    zoomB.textContent = '特写 ' + step.zoomLabel;
    badges.appendChild(zoomB);
    if (step.sensitiveCount > 0) {
      const sB = document.createElement('span');
      sB.className = 'badge';
      sB.textContent = '已脱敏 ' + step.sensitiveCount + ' 处';
      badges.appendChild(sB);
    }

    head.appendChild(titleWrap);
    head.appendChild(badges);
    card.appendChild(head);

    const frameWrap = document.createElement('div');
    frameWrap.className = 'frame-wrap' + (alwaysShowContext ? ' show-context' : '');

    const img = document.createElement('img');
    img.className = 'main-frame';
    img.src = step.frameDataURI;
    img.alt = step.title;
    img.addEventListener('click', () => openLightbox(step.frameDataURI));
    frameWrap.appendChild(img);

    if (step.contextThumbDataURI) {
      frameWrap.addEventListener('mouseenter', () => { if (!alwaysShowContext) frameWrap.classList.add('show-context'); });
      frameWrap.addEventListener('mouseleave', () => { if (!alwaysShowContext) frameWrap.classList.remove('show-context'); });
      const pop = document.createElement('div');
      pop.className = 'context-popover';
      const labelRow = document.createElement('div');
      labelRow.className = 'context-label';
      const lLeft = document.createElement('span');
      lLeft.textContent = '全局窗口定位';
      const lRight = document.createElement('span');
      lRight.textContent = step.zoomLabel;
      labelRow.appendChild(lLeft);
      labelRow.appendChild(lRight);
      const imgBox = document.createElement('div');
      imgBox.className = 'context-img-box';
      const ctxImg = document.createElement('img');
      ctxImg.src = step.contextThumbDataURI;
      ctxImg.alt = '全局定位';
      const hl = document.createElement('div');
      hl.className = 'context-hl';
      hl.style.left = (step.highlightX * 100).toFixed(2) + '%';
      hl.style.top = (step.highlightY * 100).toFixed(2) + '%';
      hl.style.width = (step.highlightW * 100).toFixed(2) + '%';
      hl.style.height = (step.highlightH * 100).toFixed(2) + '%';
      imgBox.appendChild(ctxImg);
      imgBox.appendChild(hl);
      pop.appendChild(labelRow);
      pop.appendChild(imgBox);
      frameWrap.appendChild(pop);
    }

    card.appendChild(frameWrap);
    return card;
  }

  function render() {
    stage.innerHTML = '';
    if (!steps.length) {
      const empty = document.createElement('div');
      empty.className = 'step-card';
      empty.textContent = '暂无步骤数据';
      stage.appendChild(empty);
      return;
    }
    if (mode === 'scroll') {
      steps.forEach((step) => stage.appendChild(buildCard(step)));
      return;
    }
    stage.appendChild(buildCard(steps[currentIndex]));

    const pager = document.createElement('div');
    pager.className = 'pager-bar';
    const prevBtn = document.createElement('button');
    prevBtn.className = 'btn';
    prevBtn.textContent = '← 上一步';
    prevBtn.disabled = currentIndex === 0;
    prevBtn.addEventListener('click', () => go(currentIndex - 1));
    const indicator = document.createElement('div');
    indicator.style.fontSize = '13px';
    indicator.style.color = 'var(--text-secondary)';
    indicator.textContent = '第 ' + (currentIndex + 1) + ' 步，共 ' + steps.length + ' 步';
    const nextBtn = document.createElement('button');
    nextBtn.className = 'btn';
    nextBtn.textContent = '下一步 →';
    nextBtn.disabled = currentIndex >= steps.length - 1;
    nextBtn.addEventListener('click', () => go(currentIndex + 1));
    pager.appendChild(prevBtn);
    pager.appendChild(indicator);
    pager.appendChild(nextBtn);
    stage.appendChild(pager);

    const strip = document.createElement('div');
    strip.className = 'thumb-strip';
    steps.forEach((s, idx) => {
      const t = document.createElement('div');
      t.className = 'thumb-item' + (idx === currentIndex ? ' active' : '');
      const ti = document.createElement('img');
      ti.src = s.frameDataURI;
      ti.alt = 'Step ' + (idx + 1);
      t.appendChild(ti);
      t.addEventListener('click', () => go(idx));
      strip.appendChild(t);
    });
    stage.appendChild(strip);
  }

  function go(index) {
    if (index < 0 || index >= steps.length) return;
    currentIndex = index;
    render();
  }
  function openLightbox(src) { lightboxImg.src = src; lightbox.classList.add('open'); }
  function closeLightbox() { lightbox.classList.remove('open'); }
  lightbox.addEventListener('click', closeLightbox);

  modePagerBtn.addEventListener('click', () => {
    mode = 'pager'; modePagerBtn.classList.add('active'); modeScrollBtn.classList.remove('active'); render();
  });
  modeScrollBtn.addEventListener('click', () => {
    mode = 'scroll'; modeScrollBtn.classList.add('active'); modePagerBtn.classList.remove('active'); render();
  });
  toggleContextBtn.addEventListener('click', () => {
    alwaysShowContext = !alwaysShowContext; toggleContextBtn.classList.toggle('active', alwaysShowContext); render();
  });
  window.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') { closeLightbox(); return; }
    if (mode !== 'pager') return;
    if (e.key === 'ArrowLeft') go(currentIndex - 1);
    if (e.key === 'ArrowRight' || e.key === ' ') { e.preventDefault(); go(currentIndex + 1); }
  });
  render();
})();
</script>
</body>
</html>
""";
    }

    public static string EscapeJsonForScriptTag(string json) =>
        json
            .Replace("<", "\\u003c", StringComparison.Ordinal)
            .Replace(">", "\\u003e", StringComparison.Ordinal)
            .Replace("&", "\\u0026", StringComparison.Ordinal)
            .Replace("\u2028", "\\u2028", StringComparison.Ordinal)
            .Replace("\u2029", "\\u2029", StringComparison.Ordinal);

    public static string EscapeHtml(string text) =>
        text
            .Replace("&", "&amp;", StringComparison.Ordinal)
            .Replace("<", "&lt;", StringComparison.Ordinal)
            .Replace(">", "&gt;", StringComparison.Ordinal)
            .Replace("\"", "&quot;", StringComparison.Ordinal)
            .Replace("'", "&#39;", StringComparison.Ordinal);

    private static string ResolveTitle(string? custom, IReadOnlyList<HtmlStepMedia> items)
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

        return "SOP 胶片操作指南";
    }
}

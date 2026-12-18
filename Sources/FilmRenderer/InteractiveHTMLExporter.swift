import CoreGraphics
import Foundation
import FramingCore
import ImageIO
import UniformTypeIdentifiers

/// Exports a 100% self-contained single-file interactive HTML SOP film viewer:
/// - Zero external links/CDNs (`http://` / `https://`)
/// - All CSS, vanilla JS, base64 `@2x` rendered step frames, and base64 full-window context thumbnails inline
/// - Supports Pager (翻页) & Vertical Scroll (长图滚览) modes, keyboard navigation (`←`/`→`/`Esc`),
///   hover/toggle global context overlay (全局定位), and click-to-zoom lightbox magnification.
public final class InteractiveHTMLExporter: @unchecked Sendable {

    private let frameRenderer: FilmFrameRenderer

    public init(frameRenderer: FilmFrameRenderer = FilmFrameRenderer()) {
        self.frameRenderer = frameRenderer
    }

    private struct ExportedStepPayload: Encodable {
        let index: Int
        let total: Int
        let title: String
        let appName: String
        let windowTitle: String
        let gesture: String
        let shortcut: String?
        let sourceBadge: String
        let zoomLabel: String
        let frameDataURI: String
        let contextThumbDataURI: String?
        let highlightX: Double
        let highlightY: Double
        let highlightW: Double
        let highlightH: Double
        let sensitiveCount: Int
    }

    /// Generates the complete self-contained HTML string.
    public func exportHTML(
        steps: [SOPStepEvent],
        documentTitle: String? = nil,
        options: FilmRenderOptions = FilmRenderOptions()
    ) -> String {
        let palette = FilmThemePalette.palette(for: options.theme)
        let resolvedTitle = resolveTitle(custom: documentTitle, steps: steps)
        let total = steps.count

        var payloads: [ExportedStepPayload] = []
        payloads.reserveCapacity(steps.count)

        for (idx, rawStep) in steps.enumerated() {
            var step = rawStep
            step.index = idx + 1
            let effectiveViewMode = step.viewModeOverride ?? options.viewMode
            let framing = FramingEngine.computeFraming(for: step, aspectRatio: options.aspectRatio, viewMode: effectiveViewMode)

            let frameDataURI: String
            if let rendered = frameRenderer.renderFrameCard(
                step: step,
                totalSteps: total,
                framing: framing,
                options: options
            ), let png = FilmLongStripExporter.encodePNG(rendered, dpi: 72.0 * options.scale) {
                frameDataURI = "data:image/png;base64,\(png.base64EncodedString())"
            } else {
                frameDataURI = ""
            }

            // Build compact full-window context thumbnail for hover global locator.
            let contextURI = makeWindowThumbnailDataURI(step: step)
            let winRect = framing.windowRectPt
            let cropRect = framing.cropRectPt
            let hlX = Double((cropRect.minX - winRect.minX) / max(winRect.width, 1))
            let hlY = Double((cropRect.minY - winRect.minY) / max(winRect.height, 1))
            let hlW = Double(cropRect.width / max(winRect.width, 1))
            let hlH = Double(cropRect.height / max(winRect.height, 1))

            let enabledMaskCount = step.sensitiveRectsNorm.filter(\.enabled).count

            payloads.append(
                ExportedStepPayload(
                    index: idx + 1,
                    total: total,
                    title: step.resolvedTitle,
                    appName: step.windowContext.appName,
                    windowTitle: step.windowContext.windowTitle,
                    gesture: step.gesture.rawValue,
                    shortcut: CopyGenerator.formatShortcutCapsule(step.modifiers),
                    sourceBadge: step.targetRectNorm.source.displayBadge,
                    zoomLabel: String(format: "%.2fx", framing.zoomFactor),
                    frameDataURI: frameDataURI,
                    contextThumbDataURI: contextURI,
                    highlightX: hlX,
                    highlightY: hlY,
                    highlightW: hlW,
                    highlightH: hlH,
                    sensitiveCount: enabledMaskCount
                )
            )
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let jsonBytes = (try? encoder.encode(payloads)) ?? Data("[]".utf8)
        let jsonString = String(decoding: jsonBytes, as: UTF8.self)
            .replacingOccurrences(of: "<", with: "\\u003c")
            .replacingOccurrences(of: ">", with: "\\u003e")
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")

        let escapedTitle = escapeHTML(resolvedTitle)
        let bgTop = palette.backgroundTop.cssHex
        let bgBottom = palette.backgroundBottom.cssHex
        let accent = palette.accent.cssHex
        let primaryText = palette.primaryText.cssHex
        let secondaryText = palette.secondaryText.cssHex
        let surface = palette.isDark ? "rgba(255,255,255,0.06)" : "rgba(15,23,42,0.05)"
        let border = palette.isDark ? "rgba(255,255,255,0.14)" : "rgba(15,23,42,0.14)"

        return """
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>\(escapedTitle) — 点哪生哪 · SOP Film</title>
<style>
  :root {
    --bg-top: \(bgTop);
    --bg-bottom: \(bgBottom);
    --accent: \(accent);
    --text-primary: \(primaryText);
    --text-secondary: \(secondaryText);
    --surface: \(surface);
    --border: \(border);
  }
  * { box-sizing: border-box; }
  html, body {
    margin: 0;
    padding: 0;
    min-height: 100%;
    background: linear-gradient(155deg, var(--bg-top), var(--bg-bottom));
    color: var(--text-primary);
    font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", sans-serif;
    -webkit-font-smoothing: antialiased;
  }
  .shell {
    max-width: 980px;
    margin: 0 auto;
    padding: 28px 20px 64px;
  }
  .topbar {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    padding-bottom: 18px;
    border-bottom: 1px solid var(--border);
    margin-bottom: 24px;
  }
  .title-block h1 {
    margin: 0 0 6px;
    font-size: 22px;
    letter-spacing: -0.01em;
  }
  .title-block .meta {
    font-size: 13px;
    color: var(--text-secondary);
  }
  .controls {
    display: flex;
    align-items: center;
    gap: 8px;
    flex-wrap: wrap;
  }
  button.btn {
    appearance: none;
    border: 1px solid var(--border);
    background: var(--surface);
    color: var(--text-primary);
    padding: 7px 13px;
    border-radius: 8px;
    font-size: 13px;
    font-weight: 500;
    cursor: pointer;
    transition: transform 0.12s ease, border-color 0.15s ease, background 0.15s ease;
  }
  button.btn:hover {
    border-color: var(--accent);
    transform: translateY(-1px);
  }
  button.btn.active {
    background: var(--accent);
    color: #0b0e14;
    border-color: var(--accent);
    font-weight: 600;
  }
  .stage {
    position: relative;
  }
  .step-card {
    background: var(--surface);
    border: 1px solid var(--border);
    border-radius: 16px;
    padding: 16px;
    margin-bottom: 22px;
    transition: border-color 0.15s ease;
  }
  .step-card:hover {
    border-color: var(--accent);
  }
  .step-head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
    margin-bottom: 12px;
    flex-wrap: wrap;
  }
  .step-title-wrap {
    display: flex;
    align-items: center;
    gap: 10px;
  }
  .step-num {
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 12px;
    font-weight: 700;
    padding: 4px 9px;
    border-radius: 6px;
    background: var(--accent);
    color: #0b0e14;
  }
  .step-title {
    font-size: 16px;
    font-weight: 600;
  }
  .step-badges {
    display: flex;
    align-items: center;
    gap: 6px;
    font-size: 12px;
    color: var(--text-secondary);
  }
  .badge {
    border: 1px solid var(--border);
    padding: 3px 8px;
    border-radius: 6px;
    background: var(--surface);
  }
  .frame-wrap {
    position: relative;
    border-radius: 12px;
    overflow: hidden;
    cursor: zoom-in;
  }
  .frame-wrap img.main-frame {
    display: block;
    width: 100%;
    height: auto;
    border-radius: 12px;
  }
  .context-popover {
    position: absolute;
    right: 16px;
    bottom: 16px;
    width: 240px;
    background: rgba(12, 15, 22, 0.92);
    border: 1px solid var(--accent);
    border-radius: 10px;
    padding: 8px;
    box-shadow: 0 12px 30px rgba(0, 0, 0, 0.45);
    opacity: 0;
    pointer-events: none;
    transform: translateY(6px);
    transition: opacity 0.16s ease, transform 0.16s ease;
  }
  .frame-wrap.show-context .context-popover,
  .context-trigger:hover + .context-popover {
    opacity: 1;
    transform: translateY(0);
  }
  .context-label {
    font-size: 11px;
    color: #e2e8f0;
    margin-bottom: 6px;
    display: flex;
    justify-content: space-between;
  }
  .context-img-box {
    position: relative;
    width: 100%;
    border-radius: 6px;
    overflow: hidden;
  }
  .context-img-box img {
    display: block;
    width: 100%;
    height: auto;
  }
  .context-hl {
    position: absolute;
    border: 2px solid var(--accent);
    background: rgba(245, 158, 11, 0.18);
    box-shadow: 0 0 0 9999px rgba(0, 0, 0, 0.35);
    pointer-events: none;
  }
  .pager-bar {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    margin-top: 14px;
  }
  .thumb-strip {
    display: flex;
    gap: 8px;
    overflow-x: auto;
    padding: 6px 2px;
    margin-top: 12px;
  }
  .thumb-item {
    flex: 0 0 auto;
    width: 112px;
    border-radius: 8px;
    border: 2px solid transparent;
    overflow: hidden;
    cursor: pointer;
    opacity: 0.7;
    transition: opacity 0.15s ease, border-color 0.15s ease;
    background: var(--surface);
  }
  .thumb-item.active {
    border-color: var(--accent);
    opacity: 1;
  }
  .thumb-item img {
    display: block;
    width: 100%;
    height: auto;
  }
  .lightbox {
    position: fixed;
    inset: 0;
    background: rgba(5, 8, 15, 0.90);
    display: none;
    align-items: center;
    justify-content: center;
    padding: 24px;
    z-index: 999;
    cursor: zoom-out;
  }
  .lightbox.open { display: flex; }
  .lightbox img {
    max-width: 96vw;
    max-height: 92vh;
    border-radius: 12px;
    box-shadow: 0 24px 64px rgba(0,0,0,0.65);
  }
  footer {
    text-align: center;
    margin-top: 36px;
    font-size: 12px;
    color: var(--text-secondary);
    opacity: 0.85;
  }
</style>
</head>
<body>
<div class="shell">
  <header class="topbar">
    <div class="title-block">
      <h1>\(escapedTitle)</h1>
      <div class="meta" id="metaLine">共 \(total) 步 · 键盘 ← / → 切换 · 点击画面放大特写</div>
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

<script id="sop-film-data" type="application/json">\(jsonString)</script>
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
    titleWrap.innerHTML = `<span class="step-num">${pad2(step.index)} / ${pad2(step.total)}</span>`
      + `<span class="step-title"></span>`;
    titleWrap.querySelector('.step-title').textContent = step.title;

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
    zoomB.textContent = `特写 ${step.zoomLabel}`;
    badges.appendChild(zoomB);
    if (step.sensitiveCount > 0) {
      const sB = document.createElement('span');
      sB.className = 'badge';
      sB.textContent = `已脱敏 ${step.sensitiveCount} 处`;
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
      frameWrap.addEventListener('mouseenter', () => {
        if (!alwaysShowContext) frameWrap.classList.add('show-context');
      });
      frameWrap.addEventListener('mouseleave', () => {
        if (!alwaysShowContext) frameWrap.classList.remove('show-context');
      });

      const pop = document.createElement('div');
      pop.className = 'context-popover';
      pop.innerHTML = `<div class="context-label"><span>全局窗口定位</span><span>${step.zoomLabel}</span></div>`
        + `<div class="context-img-box"><img src="${step.contextThumbDataURI}" alt="全局定位" />`
        + `<div class="context-hl" style="left:${(step.highlightX*100).toFixed(2)}%;top:${(step.highlightY*100).toFixed(2)}%;width:${(step.highlightW*100).toFixed(2)}%;height:${(step.highlightH*100).toFixed(2)}%;"></div></div>`;
      frameWrap.appendChild(pop);
    }

    card.appendChild(frameWrap);
    return card;
  }

  function render() {
    stage.innerHTML = '';
    if (!steps.length) {
      stage.innerHTML = '<div class="step-card">暂无步骤数据</div>';
      return;
    }

    if (mode === 'scroll') {
      steps.forEach((step) => stage.appendChild(buildCard(step)));
      return;
    }

    const activeStep = steps[currentIndex];
    stage.appendChild(buildCard(activeStep));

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
    indicator.textContent = `第 ${currentIndex + 1} 步，共 ${steps.length} 步`;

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
      ti.alt = `Step ${idx + 1}`;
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

  function openLightbox(src) {
    lightboxImg.src = src;
    lightbox.classList.add('open');
  }

  function closeLightbox() {
    lightbox.classList.remove('open');
  }

  lightbox.addEventListener('click', closeLightbox);

  modePagerBtn.addEventListener('click', () => {
    mode = 'pager';
    modePagerBtn.classList.add('active');
    modeScrollBtn.classList.remove('active');
    render();
  });

  modeScrollBtn.addEventListener('click', () => {
    mode = 'scroll';
    modeScrollBtn.classList.add('active');
    modePagerBtn.classList.remove('active');
    render();
  });

  toggleContextBtn.addEventListener('click', () => {
    alwaysShowContext = !alwaysShowContext;
    toggleContextBtn.classList.toggle('active', alwaysShowContext);
    render();
  });

  window.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') { closeLightbox(); return; }
    if (mode !== 'pager') return;
    if (e.key === 'ArrowLeft') go(currentIndex - 1);
    if (e.key === 'ArrowRight' || e.key === ' ') {
      e.preventDefault();
      go(currentIndex + 1);
    }
  });

  render();
})();
</script>
</body>
</html>
"""
    }

    private func makeWindowThumbnailDataURI(step: SOPStepEvent) -> String? {
        guard let src = FilmFrameRenderer.loadSourceImage(for: step) else { return nil }
        let winNorm = step.windowContext.windowBoundsNorm
        let cropPx = CGRect(
            x: (winNorm.minX * CGFloat(src.width)).rounded(),
            y: (winNorm.minY * CGFloat(src.height)).rounded(),
            width: max((winNorm.width * CGFloat(src.width)).rounded(), 2),
            height: max((winNorm.height * CGFloat(src.height)).rounded(), 2)
        ).intersection(CGRect(x: 0, y: 0, width: src.width, height: src.height))

        guard let cropped = src.cropping(to: cropPx) else { return nil }

        // Downscale thumbnail to max width 360px for crisp yet compact HTML size.
        let maxW: CGFloat = 360
        let ratio = min(1.0, maxW / CGFloat(cropped.width))
        let outW = max(Int((CGFloat(cropped.width) * ratio).rounded()), 1)
        let outH = max(Int((CGFloat(cropped.height) * ratio).rounded()), 1)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: outW * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: outW, height: outH))
        guard let thumb = ctx.makeImage(),
              let jpegData = encodeJPEG(thumb, quality: 0.78)
        else {
            return nil
        }
        return "data:image/jpeg;base64,\(jpegData.base64EncodedString())"
    }

    private func encodeJPEG(_ image: CGImage, quality: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    private func resolveTitle(custom: String?, steps: [SOPStepEvent]) -> String {
        if let custom = custom?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        if let app = steps.first?.windowContext.appName, !app.isEmpty {
            return "\(app) 操作指南"
        }
        return "SOP 胶片操作指南"
    }

    private func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}

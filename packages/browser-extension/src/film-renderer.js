/**
 * HTML5 / Offscreen Canvas 5-layer @2x film-poster renderer, long-strip PNG stitcher,
 * zero-external-link single-file interactive HTML exporter, and 4-step high-fidelity SaaS demo generator.
 */

import {
  computeFraming,
  escapeHTML,
  formatShortcutCapsule,
  formatStepCounter,
  getAspectSpec,
  makeRect,
  normalizeRect,
  resolveStepTitle,
  SENSITIVE_KIND_LABELS,
  serializeSafeEmbeddedJSON,
  TARGET_SOURCE_LABELS,
} from './framing-core.js';

// ============================================================
// 4 Studio Film Themes (Visual Parity with macOS FilmTheme.swift)
// ============================================================

export const FILM_THEMES = {
  darkroomSilver: {
    id: 'darkroomSilver',
    name: '暗房银盐',
    subtitle: '胶片齿孔 · 暖琥珀焦点',
    isDark: true,
    backgroundTop: '#15161A',
    backgroundBottom: '#1E1F25',
    accent: '#F59E0B',
    accentRGB: [245, 158, 11],
    accentGlow: 'rgba(245, 158, 11, 0.45)',
    primaryText: '#F4F4F5',
    secondaryText: '#A6AAB5',
    slateBackground: 'rgba(32, 33, 40, 0.92)',
    slateBorder: 'rgba(255, 255, 255, 0.10)',
    viewportInnerHighlight: 'rgba(255, 255, 255, 0.22)',
    viewportShadow: 'rgba(0, 0, 0, 0.55)',
    viewportShadowSoft: 'rgba(0, 0, 0, 0.33)',
    pillBackground: 'rgba(245, 158, 11, 0.18)',
    pillText: '#FCD34D',
    letterboxBackdrop: '#24262E',
    letterboxDot: 'rgba(255, 255, 255, 0.07)',
    hasSprocketHoles: true,
    grainOpacity: 0.065,
    minimapBackdrop: 'rgba(23, 25, 33, 0.86)',
    minimapBorder: 'rgba(255, 255, 255, 0.24)',
    badgeText: '#12141C',
  },
  fujiWarmWhite: {
    id: 'fujiWarmWhite',
    name: '富士暖白',
    subtitle: '温润纸感 · 富士深青',
    isDark: false,
    backgroundTop: '#F7F3EB',
    backgroundBottom: '#EFE8DA',
    accent: '#0F766E',
    accentRGB: [15, 118, 110],
    accentGlow: 'rgba(15, 118, 110, 0.35)',
    primaryText: '#1F2421',
    secondaryText: '#696D66',
    slateBackground: 'rgba(253, 251, 247, 0.95)',
    slateBorder: 'rgba(31, 36, 33, 0.10)',
    viewportInnerHighlight: 'rgba(255, 255, 255, 0.65)',
    viewportShadow: 'rgba(61, 51, 36, 0.20)',
    viewportShadowSoft: 'rgba(61, 51, 36, 0.12)',
    pillBackground: 'rgba(15, 118, 110, 0.12)',
    pillText: '#0F766E',
    letterboxBackdrop: '#E8E0D4',
    letterboxDot: 'rgba(46, 41, 31, 0.08)',
    hasSprocketHoles: false,
    grainOpacity: 0.055,
    minimapBackdrop: 'rgba(250, 247, 240, 0.90)',
    minimapBorder: 'rgba(15, 118, 110, 0.32)',
    badgeText: '#FFFFFF',
  },
  auroraStudio: {
    id: 'auroraStudio',
    name: '极光工作室',
    subtitle: '深靛紫光 · 亮青焦点',
    isDark: true,
    backgroundTop: '#111631',
    backgroundBottom: '#251A4B',
    accent: '#38BDF8',
    accentRGB: [56, 189, 248],
    accentGlow: 'rgba(56, 189, 248, 0.50)',
    primaryText: '#F6FAFF',
    secondaryText: '#ACBEDF',
    slateBackground: 'rgba(26, 31, 65, 0.86)',
    slateBorder: 'rgba(56, 189, 248, 0.24)',
    viewportInnerHighlight: 'rgba(166, 224, 255, 0.30)',
    viewportShadow: 'rgba(5, 8, 26, 0.58)',
    viewportShadowSoft: 'rgba(5, 8, 26, 0.35)',
    pillBackground: 'rgba(56, 189, 248, 0.18)',
    pillText: '#7DDAFD',
    letterboxBackdrop: '#1C2142',
    letterboxDot: 'rgba(140, 209, 255, 0.10)',
    hasSprocketHoles: false,
    grainOpacity: 0.045,
    minimapBackdrop: 'rgba(20, 26, 56, 0.88)',
    minimapBorder: 'rgba(56, 189, 248, 0.42)',
    badgeText: '#12141C',
  },
  minimalDocWhite: {
    id: 'minimalDocWhite',
    name: '极简文档白',
    subtitle: '飞书/Notion 文档原生适配',
    isDark: false,
    backgroundTop: '#F9FAFC',
    backgroundBottom: '#F1F3F7',
    accent: '#111827',
    accentRGB: [17, 24, 39],
    accentGlow: 'rgba(37, 99, 235, 0.28)',
    primaryText: '#111827',
    secondaryText: '#64748B',
    slateBackground: 'rgba(255, 255, 255, 0.98)',
    slateBorder: 'rgba(17, 24, 39, 0.14)',
    viewportInnerHighlight: 'rgba(17, 24, 39, 0.16)',
    viewportShadow: 'rgba(17, 24, 39, 0.14)',
    viewportShadowSoft: 'rgba(17, 24, 39, 0.08)',
    pillBackground: 'rgba(17, 24, 39, 0.08)',
    pillText: '#111827',
    letterboxBackdrop: '#EDF0F5',
    letterboxDot: 'rgba(18, 23, 38, 0.07)',
    hasSprocketHoles: false,
    grainOpacity: 0.025,
    minimapBackdrop: 'rgba(255, 255, 255, 0.94)',
    minimapBorder: 'rgba(17, 24, 39, 0.30)',
    badgeText: '#FFFFFF',
  },
};

export const THEME_ORDER = ['darkroomSilver', 'fujiWarmWhite', 'auroraStudio', 'minimalDocWhite'];

export function getThemePalette(themeId = 'darkroomSilver') {
  return FILM_THEMES[themeId] || FILM_THEMES.darkroomSilver;
}

export const DEFAULT_RENDER_OPTIONS = {
  theme: 'darkroomSilver',
  aspectRatio: '16:10',
  viewMode: 'closeup',
  showCursor: true,
  showWindowChrome: true,
  scale: 2.0,
  outerPaddingPt: 36.0,
  slateBarHeightPt: 64.0,
  slateGapPt: 16.0,
};

export const STRIP_LAYOUT = {
  headerHeightPt: 112.0,
  footerHeightPt: 56.0,
  frameSpacingPt: 12.0,
};

export function resolveRenderOptions(options = {}) {
  return { ...DEFAULT_RENDER_OPTIONS, ...options };
}

export function getCardSizePt(options = {}) {
  const opt = resolveRenderOptions(options);
  const vp = getAspectSpec(opt.aspectRatio);
  return {
    width: vp.viewportWidthPt + opt.outerPaddingPt * 2,
    height: opt.outerPaddingPt + vp.viewportHeightPt + opt.slateGapPt + opt.slateBarHeightPt + opt.outerPaddingPt,
  };
}

export function getExpectedStripSizePx(stepCount, options = {}) {
  const count = Math.max(Number(stepCount) || 0, 0);
  if (count === 0) return { width: 0, height: 0 };
  const opt = resolveRenderOptions(options);
  const cardPt = getCardSizePt(opt);
  const totalHeightPt =
    STRIP_LAYOUT.headerHeightPt +
    count * cardPt.height +
    Math.max(count - 1, 0) * STRIP_LAYOUT.frameSpacingPt +
    STRIP_LAYOUT.footerHeightPt;
  return {
    width: Math.round(cardPt.width * opt.scale),
    height: Math.round(totalHeightPt * opt.scale),
  };
}

// ============================================================
// Canvas Helpers (Browser HTMLCanvasElement / OffscreenCanvas)
// ============================================================

const SANS_FONT = '-apple-system, BlinkMacSystemFont, "PingFang SC", "Microsoft YaHei", "Segoe UI", sans-serif';
const MONO_FONT = 'ui-monospace, SFMono-Regular, Menlo, Consolas, monospace';

function createDefaultCanvas(width, height) {
  if (typeof document !== 'undefined' && typeof document.createElement === 'function') {
    const c = document.createElement('canvas');
    c.width = width;
    c.height = height;
    return c;
  }
  if (typeof OffscreenCanvas !== 'undefined') {
    return new OffscreenCanvas(width, height);
  }
  throw new Error('No Canvas implementation available in this environment.');
}

function roundedRectPath(ctx, x, y, w, h, r) {
  const rad = Math.max(0, Math.min(r, w * 0.5, h * 0.5));
  ctx.beginPath();
  ctx.moveTo(x + rad, y);
  ctx.arcTo(x + w, y, x + w, y + h, rad);
  ctx.arcTo(x + w, y + h, x, y + h, rad);
  ctx.arcTo(x, y + h, x, y, rad);
  ctx.arcTo(x, y, x + w, y, rad);
  ctx.closePath();
}

function rgbaOf(rgb, alpha) {
  return `rgba(${rgb[0]}, ${rgb[1]}, ${rgb[2]}, ${alpha})`;
}

let cachedGrainCanvas = null;
function getGrainTileCanvas(createCanvas = createDefaultCanvas) {
  if (cachedGrainCanvas) return cachedGrainCanvas;
  const size = 128;
  const c = createCanvas(size, size);
  const ctx = c.getContext('2d');
  const imgData = ctx.createImageData(size, size);
  const data = imgData.data;
  let state = 0x5eedf11a;
  for (let i = 0; i < size * size; i++) {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    const v = (state >>> 24) & 0xff;
    const base = i * 4;
    data[base] = v;
    data[base + 1] = v;
    data[base + 2] = v;
    data[base + 3] = 255;
  }
  ctx.putImageData(imgData, 0, 0);
  cachedGrainCanvas = c;
  return c;
}

const imageCache = new Map();
export function loadImageFromDataUrl(dataUrl) {
  if (!dataUrl) return Promise.resolve(null);
  if (imageCache.has(dataUrl)) return imageCache.get(dataUrl);
  const promise = new Promise((resolve) => {
    if (typeof Image === 'undefined') {
      resolve(null);
      return;
    }
    const img = new Image();
    img.onload = () => resolve(img);
    img.onerror = () => resolve(null);
    img.src = dataUrl;
  });
  imageCache.set(dataUrl, promise);
  return promise;
}

function truncateText(ctx, text, maxWidth) {
  const str = String(text || '');
  if (ctx.measureText(str).width <= maxWidth) return str;
  const ellipsis = '…';
  let lo = 0;
  let hi = str.length;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (ctx.measureText(str.slice(0, mid) + ellipsis).width <= maxWidth) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return str.slice(0, lo) + ellipsis;
}

function drawCenteredText(ctx, text, rect, { size, weight = '600', color, monospace = false }) {
  ctx.save();
  ctx.font = `${weight} ${size}px ${monospace ? MONO_FONT : SANS_FONT}`;
  ctx.fillStyle = color;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(text, rect.x + rect.width * 0.5, rect.y + rect.height * 0.5 + 0.5);
  ctx.restore();
}

// ============================================================
// 5-Layer @2x Frame Card Renderer
// ============================================================

function drawLayer1BackingBoard(ctx, cardPt, viewportRect, palette, createCanvas) {
  // Linear gradient background
  const grad = ctx.createLinearGradient(0, 0, cardPt.width, cardPt.height);
  grad.addColorStop(0, palette.backgroundTop);
  grad.addColorStop(1, palette.backgroundBottom);
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, cardPt.width, cardPt.height);

  // Aurora ambient glow orb
  if (palette.id === 'auroraStudio') {
    ctx.save();
    const cx = cardPt.width * 0.18;
    const cy = cardPt.height * 0.15;
    const radial = ctx.createRadialGradient(cx, cy, 10, cx, cy, 340);
    radial.addColorStop(0, 'rgba(56, 189, 248, 0.16)');
    radial.addColorStop(1, 'rgba(56, 189, 248, 0)');
    ctx.fillStyle = radial;
    ctx.fillRect(0, 0, cardPt.width, cardPt.height);
    ctx.restore();
  }

  // Fine monochrome film grain overlay
  try {
    ctx.save();
    ctx.globalAlpha = palette.grainOpacity;
    ctx.globalCompositeOperation = 'overlay';
    const tile = getGrainTileCanvas(createCanvas);
    const pattern = ctx.createPattern(tile, 'repeat');
    if (pattern) {
      ctx.fillStyle = pattern;
      ctx.fillRect(0, 0, cardPt.width, cardPt.height);
    }
    ctx.restore();
  } catch {
    // Gracefully skip grain if pattern unsupported
  }

  // Film sprocket holes on Darkroom Silver
  if (palette.hasSprocketHoles) {
    const holeW = 10;
    const holeH = 16;
    const stepY = 34;
    const leftX = 11;
    const rightX = cardPt.width - 11 - holeW;
    ctx.save();
    ctx.fillStyle = 'rgba(8, 8, 10, 0.65)';
    ctx.strokeStyle = 'rgba(255, 255, 255, 0.08)';
    ctx.lineWidth = 0.75;
    for (let y = 18; y + holeH < cardPt.height - 12; y += stepY) {
      for (const x of [leftX, rightX]) {
        roundedRectPath(ctx, x, y, holeW, holeH, 2.5);
        ctx.fill();
        ctx.stroke();
      }
    }
    ctx.restore();
  }

  // Dual-layer soft drop shadow behind viewport
  ctx.save();
  ctx.shadowColor = palette.viewportShadow;
  ctx.shadowBlur = 34;
  ctx.shadowOffsetX = 0;
  ctx.shadowOffsetY = 18;
  ctx.fillStyle = palette.backgroundBottom;
  roundedRectPath(ctx, viewportRect.x, viewportRect.y, viewportRect.width, viewportRect.height, 12);
  ctx.fill();
  ctx.restore();

  ctx.save();
  ctx.shadowColor = palette.viewportShadowSoft;
  ctx.shadowBlur = 10;
  ctx.shadowOffsetX = 0;
  ctx.shadowOffsetY = 4;
  ctx.fillStyle = palette.backgroundBottom;
  roundedRectPath(ctx, viewportRect.x, viewportRect.y, viewportRect.width, viewportRect.height, 12);
  ctx.fill();
  ctx.restore();
}

function drawLayer2Viewport(ctx, viewportRect, sourceImg, framing, palette, skipVignette = false) {
  ctx.save();
  roundedRectPath(ctx, 0, 0, viewportRect.width, viewportRect.height, 12);
  ctx.clip();

  // Studio backdrop
  ctx.fillStyle = palette.letterboxBackdrop;
  ctx.fillRect(0, 0, viewportRect.width, viewportRect.height);

  if (framing.needsBackdropLetterbox) {
    ctx.fillStyle = palette.letterboxDot;
    const spacing = 18;
    for (let y = 9; y < viewportRect.height; y += spacing) {
      for (let x = 9; x < viewportRect.width; x += spacing) {
        ctx.beginPath();
        ctx.arc(x, y, 1, 0, Math.PI * 2);
        ctx.fill();
      }
    }
  }

  if (sourceImg && sourceImg.width > 0 && sourceImg.height > 0) {
    const sx = Math.max(0, Math.round(framing.cropRectNorm.x * sourceImg.width));
    const sy = Math.max(0, Math.round(framing.cropRectNorm.y * sourceImg.height));
    const sw = Math.max(1, Math.min(sourceImg.width - sx, Math.round(framing.cropRectNorm.width * sourceImg.width)));
    const sh = Math.max(1, Math.min(sourceImg.height - sy, Math.round(framing.cropRectNorm.height * sourceImg.height)));
    const dst = framing.viewportContentRectPt;

    ctx.save();
    ctx.imageSmoothingEnabled = true;
    ctx.imageSmoothingQuality = 'high';
    if (framing.needsBackdropLetterbox) {
      ctx.shadowColor = 'rgba(0, 0, 0, 0.25)';
      ctx.shadowBlur = 18;
      ctx.shadowOffsetY = 8;
    }
    ctx.drawImage(sourceImg, sx, sy, sw, sh, dst.x, dst.y, dst.width, dst.height);
    ctx.restore();
  }

  if (!skipVignette) {
    // Subtle 14% radial spotlight vignette outside target
    const t = framing.targetRectInViewportPt;
    const cx = t.x + t.width * 0.5;
    const cy = t.y + t.height * 0.5;
    const innerR = Math.max(Math.hypot((t.width + 40) * 0.5, (t.height + 40) * 0.5), 44);
    const maxCorner = Math.max(
      Math.hypot(cx, cy),
      Math.hypot(viewportRect.width - cx, cy),
      Math.hypot(cx, viewportRect.height - cy),
      Math.hypot(viewportRect.width - cx, viewportRect.height - cy)
    );
    const outerR = Math.max(maxCorner, innerR + 80);
    const vignette = ctx.createRadialGradient(cx, cy, innerR, cx, cy, outerR);
    vignette.addColorStop(0, 'rgba(0, 0, 0, 0)');
    vignette.addColorStop(0.15, 'rgba(0, 0, 0, 0)');
    vignette.addColorStop(1, 'rgba(0, 0, 0, 0.14)');
    ctx.fillStyle = vignette;
    ctx.fillRect(0, 0, viewportRect.width, viewportRect.height);
  }

  ctx.restore();
}

function drawPrivacyMasks(ctx, viewportRect, sourceImg, framing, palette, createCanvas) {
  const enabled = (framing.sensitiveRegionsInViewport || []).filter((item) => item.region.enabled !== false);
  if (enabled.length === 0) return;

  ctx.save();
  roundedRectPath(ctx, 0, 0, viewportRect.width, viewportRect.height, 12);
  ctx.clip();

  for (const item of enabled) {
    const raw = item.rectInViewportPt;
    const x = Math.max(0, raw.x - 2);
    const y = Math.max(0, raw.y - 2);
    const w = Math.min(viewportRect.width - x, raw.width + 4);
    const h = Math.min(viewportRect.height - y, raw.height + 4);
    if (w < 4 || h < 4) continue;

    ctx.save();
    roundedRectPath(ctx, x, y, w, h, 5);
    ctx.clip();

    // True pixelated + frosted glass redaction derived from source pixels (zero original glyph readability)
    if (sourceImg && sourceImg.width > 0 && sourceImg.height > 0) {
      const rNorm = item.region.rect;
      const sx = Math.max(0, Math.round(rNorm.x * sourceImg.width));
      const sy = Math.max(0, Math.round(rNorm.y * sourceImg.height));
      const sw = Math.max(4, Math.min(sourceImg.width - sx, Math.round(rNorm.width * sourceImg.width)));
      const sh = Math.max(4, Math.min(sourceImg.height - sy, Math.round(rNorm.height * sourceImg.height)));

      // Downsample aggressively (pixellate) then stretch smoothly with blur
      const tinyW = Math.max(3, Math.round(w / 10));
      const tinyH = Math.max(2, Math.round(h / 8));
      const tiny = createCanvas(tinyW, tinyH);
      const tctx = tiny.getContext('2d');
      tctx.drawImage(sourceImg, sx, sy, sw, sh, 0, 0, tinyW, tinyH);

      ctx.save();
      if ('filter' in ctx) ctx.filter = 'blur(4px)';
      ctx.imageSmoothingEnabled = true;
      ctx.drawImage(tiny, 0, 0, tinyW, tinyH, x - 4, y - 4, w + 8, h + 8);
      ctx.restore();
    } else {
      ctx.fillStyle = 'rgba(140, 148, 163, 0.88)';
      ctx.fillRect(x, y, w, h);
    }

    // Frosted translucent overlay tint
    ctx.fillStyle = 'rgba(242, 247, 255, 0.56)';
    ctx.fillRect(x, y, w, h);
    ctx.restore();

    // Crisp accent privacy border
    ctx.save();
    ctx.strokeStyle = rgbaOf(palette.accentRGB, 0.6);
    ctx.lineWidth = 1.0;
    roundedRectPath(ctx, x, y, w, h, 5);
    ctx.stroke();
    ctx.restore();

    if (w >= 58 && h >= 16) {
      const kindLabel = SENSITIVE_KIND_LABELS[item.region.kind] || '敏感信息';
      drawCenteredText(ctx, `已脱敏 · ${kindLabel}`, makeRect(x, y, w, h), {
        size: 9.5,
        weight: '600',
        color: 'rgba(18, 22, 32, 0.88)',
      });
    }
  }

  ctx.restore();
}

function drawLayer3FocusAndCursor(ctx, viewportRect, step, framing, palette, showCursor = true, chromeOffsetPt = 0) {
  ctx.save();
  roundedRectPath(ctx, 0, 0, viewportRect.width, viewportRect.height, 12);
  ctx.clip();

  const tr = framing.targetRectInViewportPt;
  const rx = tr.x - 3;
  const ry = tr.y - 3;
  const rw = tr.width + 6;
  const rh = tr.height + 6;
  const ringCorner = Math.min(10, Math.min(rw, rh) * 0.28);

  // Outer glow + crisp 2.2pt focus stroke
  ctx.save();
  ctx.shadowColor = palette.accentGlow;
  ctx.shadowBlur = 12;
  ctx.strokeStyle = palette.accent;
  ctx.lineWidth = 2.2;
  roundedRectPath(ctx, rx, ry, rw, rh, ringCorner);
  ctx.stroke();
  ctx.restore();

  // Inner/outer thin white contrast halo so ring pops on both light and dark UIs
  ctx.save();
  ctx.strokeStyle = 'rgba(255, 255, 255, 0.85)';
  ctx.lineWidth = 0.9;
  roundedRectPath(ctx, rx - 1.6, ry - 1.6, rw + 3.2, rh + 3.2, ringCorner + 1.5);
  ctx.stroke();
  ctx.restore();

  // Drag trajectory arrow if drag gesture
  const p = framing.pointerInViewportPt;
  if (step.gesture === 'drag' && framing.dragEndInViewportPt) {
    const end = framing.dragEndInViewportPt;
    ctx.save();
    ctx.strokeStyle = palette.accent;
    ctx.lineWidth = 2.2;
    ctx.setLineDash([6, 4]);
    ctx.beginPath();
    ctx.moveTo(p.x, p.y);
    ctx.lineTo(end.x, end.y);
    ctx.stroke();
    ctx.setLineDash([]);
    ctx.fillStyle = palette.accent;
    ctx.beginPath();
    ctx.arc(end.x, end.y, 5, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
  }

  if (showCursor) {
    // Dual concentric click ripples
    ctx.save();
    const outerR = step.gesture === 'doubleClick' ? 20 : 16;
    ctx.strokeStyle = rgbaOf(palette.accentRGB, 0.45);
    ctx.lineWidth = 1.5;
    if (step.gesture === 'rightClick') ctx.setLineDash([4, 3]);
    ctx.beginPath();
    ctx.arc(p.x, p.y, outerR, 0, Math.PI * 2);
    ctx.stroke();

    ctx.setLineDash([]);
    ctx.fillStyle = rgbaOf(palette.accentRGB, 0.18);
    ctx.strokeStyle = rgbaOf(palette.accentRGB, 0.85);
    ctx.lineWidth = 1.5;
    ctx.beginPath();
    ctx.arc(p.x, p.y, 9, 0, Math.PI * 2);
    ctx.fill();
    ctx.stroke();
    ctx.restore();

    // Crisp vector cursor arrow anchored at pointer tip
    ctx.save();
    ctx.translate(p.x, p.y);
    ctx.shadowColor = 'rgba(0, 0, 0, 0.45)';
    ctx.shadowBlur = 5;
    ctx.shadowOffsetY = 2;
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.lineTo(0, 21);
    ctx.lineTo(5.2, 16.4);
    ctx.lineTo(9.0, 24.4);
    ctx.lineTo(12.2, 22.9);
    ctx.lineTo(8.5, 15.0);
    ctx.lineTo(15.2, 14.8);
    ctx.closePath();
    ctx.fillStyle = '#0F1217';
    ctx.strokeStyle = '#FFFFFF';
    ctx.lineWidth = 1.7;
    ctx.lineJoin = 'round';
    ctx.fill();
    ctx.stroke();
    ctx.restore();
  }

  // Top-left step index badge (shifted below window chrome when enabled)
  const badgeRect = makeRect(14, 14 + chromeOffsetPt, 34, 24);
  ctx.save();
  ctx.shadowColor = 'rgba(0, 0, 0, 0.35)';
  ctx.shadowBlur = 6;
  ctx.shadowOffsetY = 2;
  ctx.fillStyle = palette.accent;
  roundedRectPath(ctx, badgeRect.x, badgeRect.y, badgeRect.width, badgeRect.height, 7);
  ctx.fill();
  ctx.restore();

  drawCenteredText(ctx, String(Math.max(step.index || 1, 1)).padStart(2, '0'), badgeRect, {
    size: 12,
    weight: '700',
    color: palette.badgeText,
    monospace: true,
  });

  ctx.restore();
}

function drawRadarMinimap(ctx, minimap, sourceImg, step, palette) {
  const box = minimap.rectInViewportPt;

  ctx.save();
  ctx.shadowColor = 'rgba(0, 0, 0, 0.35)';
  ctx.shadowBlur = 12;
  ctx.shadowOffsetY = 4;
  ctx.fillStyle = palette.minimapBackdrop;
  roundedRectPath(ctx, box.x, box.y, box.width, box.height, 8);
  ctx.fill();
  ctx.restore();

  const inner = makeRect(box.x + 4, box.y + 4, box.width - 8, box.height - 8);
  ctx.save();
  roundedRectPath(ctx, inner.x, inner.y, inner.width, inner.height, 5);
  ctx.clip();

  if (sourceImg && sourceImg.width > 0 && sourceImg.height > 0) {
    const winNorm = step.windowContext?.windowBoundsNorm || makeRect(0, 0, 1, 1);
    const sx = Math.max(0, Math.round(winNorm.x * sourceImg.width));
    const sy = Math.max(0, Math.round(winNorm.y * sourceImg.height));
    const sw = Math.max(2, Math.min(sourceImg.width - sx, Math.round(winNorm.width * sourceImg.width)));
    const sh = Math.max(2, Math.min(sourceImg.height - sy, Math.round(winNorm.height * sourceImg.height)));
    ctx.drawImage(sourceImg, sx, sy, sw, sh, inner.x, inner.y, inner.width, inner.height);
  }

  // Dim outside highlighted crop box
  ctx.fillStyle = 'rgba(0, 0, 0, 0.32)';
  ctx.fillRect(inner.x, inner.y, inner.width, inner.height);

  const hl = minimap.highlightRectInWindowNorm;
  const hlRect = makeRect(
    inner.x + hl.x * inner.width,
    inner.y + hl.y * inner.height,
    hl.width * inner.width,
    hl.height * inner.height
  );

  ctx.fillStyle = rgbaOf(palette.accentRGB, 0.22);
  ctx.fillRect(hlRect.x, hlRect.y, hlRect.width, hlRect.height);
  ctx.strokeStyle = palette.accent;
  ctx.lineWidth = 1.6;
  ctx.strokeRect(hlRect.x, hlRect.y, hlRect.width, hlRect.height);
  ctx.restore();

  ctx.save();
  ctx.strokeStyle = palette.minimapBorder;
  ctx.lineWidth = 1.0;
  roundedRectPath(ctx, box.x, box.y, box.width, box.height, 8);
  ctx.stroke();
  ctx.restore();
}

function resolveChromeAddress(step) {
  const rawUrl = step.windowContext?.url || '';
  if (rawUrl) {
    try {
      const parsed = new URL(rawUrl);
      const path = parsed.pathname === '/' ? '' : parsed.pathname;
      return `${parsed.host}${path}`.slice(0, 48);
    } catch {
      // Fallback to windowTitle/appName
    }
  }
  const title = step.windowContext?.windowTitle || step.windowContext?.appName || 'app.sopfilm.local';
  return String(title).slice(0, 42);
}

function drawWindowChrome(ctx, viewportRect, step) {
  const chromeH = 26;
  ctx.save();
  roundedRectPath(ctx, 0, 0, viewportRect.width, viewportRect.height, 12);
  ctx.clip();

  // Minimalist macOS light window bar
  ctx.fillStyle = '#F1F5F9';
  ctx.fillRect(0, 0, viewportRect.width, chromeH);
  ctx.fillStyle = '#E2E8F0';
  ctx.fillRect(0, chromeH - 1, viewportRect.width, 1);

  // Traffic lights
  const lights = ['#FF5F56', '#FFBD2E', '#27C93F'];
  lights.forEach((color, idx) => {
    ctx.beginPath();
    ctx.arc(16 + idx * 14, chromeH * 0.5, 4.2, 0, Math.PI * 2);
    ctx.fillStyle = color;
    ctx.fill();
  });

  // Centered URL / title pill
  const label = resolveChromeAddress(step);
  ctx.font = `500 9.5px ${MONO_FONT}`;
  const textW = Math.min(280, Math.max(120, ctx.measureText(label).width + 28));
  const pillRect = makeRect((viewportRect.width - textW) * 0.5, 4.5, textW, chromeH - 9);
  ctx.fillStyle = '#FFFFFF';
  ctx.strokeStyle = '#E2E8F0';
  ctx.lineWidth = 1;
  roundedRectPath(ctx, pillRect.x, pillRect.y, pillRect.width, pillRect.height, 5);
  ctx.fill();
  ctx.stroke();

  drawCenteredText(ctx, truncateText(ctx, label, textW - 14), pillRect, {
    size: 9.5,
    weight: '500',
    color: '#64748B',
    monospace: true,
  });

  ctx.restore();
}

function drawViewportInnerRim(ctx, viewportRect, palette) {
  ctx.save();
  ctx.strokeStyle = palette.viewportInnerHighlight;
  ctx.lineWidth = 1.0;
  roundedRectPath(ctx, 0.5, 0.5, viewportRect.width - 1, viewportRect.height - 1, 11.5);
  ctx.stroke();
  ctx.restore();
}

function drawLayer5SlateBar(ctx, rect, step, totalSteps, palette) {
  ctx.save();
  ctx.fillStyle = palette.slateBackground;
  ctx.strokeStyle = palette.slateBorder;
  ctx.lineWidth = 1.0;
  roundedRectPath(ctx, rect.x, rect.y, rect.width, rect.height, 10);
  ctx.fill();
  ctx.stroke();
  ctx.restore();

  // Left monospaced counter pill `01 / 04`
  const counterText = formatStepCounter(step.index, totalSteps);
  const counterRect = makeRect(rect.x + 14, rect.y + (rect.height - 28) * 0.5, 68, 28);
  ctx.save();
  ctx.fillStyle = palette.pillBackground;
  roundedRectPath(ctx, counterRect.x, counterRect.y, counterRect.width, counterRect.height, 7);
  ctx.fill();
  ctx.restore();

  drawCenteredText(ctx, counterText, counterRect, {
    size: 12.5,
    weight: '700',
    color: palette.pillText,
    monospace: true,
  });

  // Right-aligned app badge + shortcut capsule
  let rightEdge = rect.x + rect.width - 14;
  const appName = (step.windowContext?.appName || '').trim();
  if (appName) {
    ctx.save();
    ctx.font = `500 11.5px ${SANS_FONT}`;
    const textW = Math.min(ctx.measureText(appName).width, 130);
    const badgeW = textW + 18;
    const badgeRect = makeRect(rightEdge - badgeW, rect.y + (rect.height - 24) * 0.5, badgeW, 24);
    ctx.fillStyle = palette.isDark ? 'rgba(255,255,255,0.06)' : 'rgba(15,23,42,0.05)';
    ctx.strokeStyle = palette.slateBorder;
    ctx.lineWidth = 1;
    roundedRectPath(ctx, badgeRect.x, badgeRect.y, badgeRect.width, badgeRect.height, 6);
    ctx.fill();
    ctx.stroke();
    ctx.fillStyle = palette.secondaryText;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(truncateText(ctx, appName, 130), badgeRect.x + badgeRect.width * 0.5, badgeRect.y + badgeRect.height * 0.5 + 0.5);
    ctx.restore();
    rightEdge = badgeRect.x - 8;
  }

  const shortcut = formatShortcutCapsule(step.modifiers);
  if (shortcut) {
    ctx.save();
    ctx.font = `700 11px ${MONO_FONT}`;
    const textW = ctx.measureText(shortcut).width;
    const pillW = textW + 16;
    const pillRect = makeRect(rightEdge - pillW, rect.y + (rect.height - 24) * 0.5, pillW, 24);
    ctx.fillStyle = palette.pillBackground;
    ctx.strokeStyle = rgbaOf(palette.accentRGB, 0.35);
    ctx.lineWidth = 1;
    roundedRectPath(ctx, pillRect.x, pillRect.y, pillRect.width, pillRect.height, 6);
    ctx.fill();
    ctx.stroke();
    ctx.fillStyle = palette.pillText;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(shortcut, pillRect.x + pillRect.width * 0.5, pillRect.y + pillRect.height * 0.5 + 0.5);
    ctx.restore();
    rightEdge = pillRect.x - 10;
  }

  // Center-left bold Chinese step headline
  const titleX = counterRect.x + counterRect.width + 14;
  const maxTitleW = Math.max(80, rightEdge - titleX - 8);
  const titleText = resolveStepTitle(step);
  ctx.save();
  ctx.font = `600 16px ${SANS_FONT}`;
  ctx.fillStyle = palette.primaryText;
  ctx.textAlign = 'left';
  ctx.textBaseline = 'middle';
  ctx.fillText(truncateText(ctx, titleText, maxTitleW), titleX, rect.y + rect.height * 0.5 + 0.5);
  ctx.restore();
}

/**
 * Renders a single step into a full 5-layer @2x film card Canvas.
 */
export async function renderFrameCard(step, totalSteps, options = {}, { createCanvas = createDefaultCanvas } = {}) {
  const opt = resolveRenderOptions(options);
  const effectiveViewMode = step.viewMode === 'full' || step.viewMode === 'closeup' ? step.viewMode : opt.viewMode;
  const framing = computeFraming(step, opt.aspectRatio, { viewMode: effectiveViewMode });
  const cardPt = getCardSizePt(opt);
  const widthPx = Math.round(cardPt.width * opt.scale);
  const heightPx = Math.round(cardPt.height * opt.scale);

  const canvas = createCanvas(widthPx, heightPx);
  const ctx = canvas.getContext('2d');
  ctx.scale(opt.scale, opt.scale);

  const palette = getThemePalette(opt.theme);
  const viewportRect = makeRect(
    opt.outerPaddingPt,
    opt.outerPaddingPt,
    framing.viewportSizePt.width,
    framing.viewportSizePt.height
  );

  drawLayer1BackingBoard(ctx, cardPt, viewportRect, palette, createCanvas);

  const sourceImg = step.sourceImage || (await loadImageFromDataUrl(step.frameDataUrl));

  ctx.save();
  ctx.translate(viewportRect.x, viewportRect.y);
  const localViewport = makeRect(0, 0, viewportRect.width, viewportRect.height);

  const effectiveShowCursor = typeof step.showCursor === 'boolean' ? step.showCursor : opt.showCursor !== false;
  const effectiveShowChrome = typeof step.showWindowChrome === 'boolean' ? step.showWindowChrome : opt.showWindowChrome !== false;
  const isCleanFullScreen = framing.viewMode === 'full' && !effectiveShowCursor;
  drawLayer2Viewport(ctx, localViewport, sourceImg, framing, palette, isCleanFullScreen);
  drawPrivacyMasks(ctx, localViewport, sourceImg, framing, palette, createCanvas);
  if (effectiveShowChrome) {
    drawWindowChrome(ctx, localViewport, step);
  }
  if (!isCleanFullScreen) {
    drawLayer3FocusAndCursor(ctx, localViewport, step, framing, palette, effectiveShowCursor, effectiveShowChrome ? 26 : 0);
  }

  if (framing.minimap) {
    drawRadarMinimap(ctx, framing.minimap, sourceImg, step, palette);
  }
  drawViewportInnerRim(ctx, localViewport, palette);
  ctx.restore();

  const slateRect = makeRect(
    viewportRect.x,
    viewportRect.y + viewportRect.height + opt.slateGapPt,
    viewportRect.width,
    opt.slateBarHeightPt
  );
  drawLayer5SlateBar(ctx, slateRect, step, totalSteps, palette);

  return { canvas, framing, cardPt, widthPx, heightPx };
}

// ============================================================
// Long-Strip @2x PNG Stitcher
// ============================================================

export function resolveDocumentTitle(customTitle, steps = []) {
  const trimmed = String(customTitle || '').trim();
  if (trimmed) return trimmed;
  const firstApp = steps[0]?.windowContext?.appName;
  if (firstApp && String(firstApp).trim()) {
    return `${String(firstApp).trim()} 操作指南`;
  }
  return 'SOP 胶片操作指南';
}

function formatNowTimestamp() {
  const d = new Date();
  const pad = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

export async function renderLongStrip(steps, documentTitle = '', options = {}, { createCanvas = createDefaultCanvas } = {}) {
  if (!Array.isArray(steps) || steps.length === 0) return null;
  const opt = resolveRenderOptions(options);
  const totalSizePx = getExpectedStripSizePx(steps.length, opt);
  const cardPt = getCardSizePt(opt);
  const totalHeightPt = totalSizePx.height / opt.scale;
  const palette = getThemePalette(opt.theme);

  const canvas = createCanvas(totalSizePx.width, totalSizePx.height);
  const ctx = canvas.getContext('2d');
  ctx.scale(opt.scale, opt.scale);

  // Full continuous backdrop
  const bg = ctx.createLinearGradient(0, 0, cardPt.width, totalHeightPt);
  bg.addColorStop(0, palette.backgroundTop);
  bg.addColorStop(1, palette.backgroundBottom);
  ctx.fillStyle = bg;
  ctx.fillRect(0, 0, cardPt.width, totalHeightPt);

  // 1. Cover Header
  const padX = 36;
  const title = resolveDocumentTitle(documentTitle, steps);
  ctx.fillStyle = palette.accent;
  ctx.fillRect(padX, 24, 32, 3.5);

  ctx.save();
  ctx.font = `700 23px ${SANS_FONT}`;
  ctx.fillStyle = palette.primaryText;
  ctx.textAlign = 'left';
  ctx.textBaseline = 'top';
  ctx.fillText(truncateText(ctx, title, cardPt.width - padX * 2 - 132), padX, 36);
  ctx.restore();

  const uniqueApps = [...new Set(steps.map((s) => s.windowContext?.appName).filter(Boolean))].slice(0, 3).join(' / ');
  const metaText = `共 ${steps.length} 步${uniqueApps ? ` · ${uniqueApps}` : ''} · ${formatNowTimestamp()}`;
  ctx.save();
  ctx.font = `500 12px ${SANS_FONT}`;
  ctx.fillStyle = palette.secondaryText;
  ctx.textAlign = 'left';
  ctx.textBaseline = 'top';
  ctx.fillText(metaText, padX, 72);
  ctx.restore();

  const tagRect = makeRect(cardPt.width - padX - 118, 38, 118, 26);
  ctx.save();
  ctx.fillStyle = palette.pillBackground;
  ctx.strokeStyle = rgbaOf(palette.accentRGB, 0.35);
  ctx.lineWidth = 1;
  roundedRectPath(ctx, tagRect.x, tagRect.y, tagRect.width, tagRect.height, 6);
  ctx.fill();
  ctx.stroke();
  ctx.restore();
  drawCenteredText(ctx, 'SOP FILM · @2X', tagRect, {
    size: 10.5,
    weight: '700',
    color: palette.pillText,
    monospace: true,
  });

  ctx.fillStyle = palette.slateBorder;
  ctx.fillRect(padX, STRIP_LAYOUT.headerHeightPt - 1, cardPt.width - padX * 2, 1);

  // 2. Vertically stitched step cards
  let currentY = STRIP_LAYOUT.headerHeightPt;
  for (let i = 0; i < steps.length; i++) {
    const indexedStep = { ...steps[i], index: i + 1 };
    const { canvas: cardCanvas } = await renderFrameCard(indexedStep, steps.length, opt, { createCanvas });
    ctx.drawImage(cardCanvas, 0, 0, cardCanvas.width, cardCanvas.height, 0, currentY, cardPt.width, cardPt.height);
    currentY += cardPt.height + STRIP_LAYOUT.frameSpacingPt;
  }

  // 3. Restrained watermark footer
  const footerY = totalHeightPt - STRIP_LAYOUT.footerHeightPt;
  ctx.fillStyle = palette.slateBorder;
  ctx.fillRect(padX, footerY, cardPt.width - padX * 2, 1);
  drawCenteredText(ctx, '点哪生哪 · SOP Film', makeRect(0, footerY, cardPt.width, STRIP_LAYOUT.footerHeightPt), {
    size: 11.5,
    weight: '500',
    color: palette.secondaryText,
  });

  return { canvas, widthPx: totalSizePx.width, heightPx: totalSizePx.height };
}

export function canvasToBlob(canvas, type = 'image/png', quality = 0.92) {
  if (typeof canvas.convertToBlob === 'function') {
    return canvas.convertToBlob({ type, quality });
  }
  return new Promise((resolve, reject) => {
    canvas.toBlob((blob) => {
      if (blob) resolve(blob);
      else reject(new Error('Canvas toBlob returned null'));
    }, type, quality);
  });
}

// ============================================================
// Zero-External-Link Single-File Interactive HTML Exporter
// ============================================================

/**
 * Pure deterministic HTML builder (zero external links, strict XSS JSON `<` -> `\u003c` escaping).
 * Directly unit-testable in Node.js without a browser DOM.
 */
export function buildInteractiveHTML({ steps = [], renderedFrames = [], documentTitle = '', options = {} }) {
  const opt = resolveRenderOptions(options);
  const palette = getThemePalette(opt.theme);
  const resolvedTitle = resolveDocumentTitle(documentTitle, steps);
  const total = steps.length;

  const payloads = steps.map((rawStep, idx) => {
    const step = { ...rawStep, index: idx + 1 };
    const effectiveViewMode = step.viewMode === 'full' || step.viewMode === 'closeup' ? step.viewMode : opt.viewMode;
    const framing = computeFraming(step, opt.aspectRatio, { viewMode: effectiveViewMode });
    const rendered = renderedFrames[idx] || {};
    const winRect = framing.windowRectPt;
    const cropRect = framing.cropRectPt;
    const enabledMaskCount = (step.sensitiveRectsNorm || []).filter((r) => r.enabled !== false).length;

    return {
      index: idx + 1,
      total,
      title: resolveStepTitle(step),
      appName: step.windowContext?.appName || '',
      windowTitle: step.windowContext?.windowTitle || '',
      gesture: step.gesture || 'click',
      shortcut: formatShortcutCapsule(step.modifiers),
      sourceBadge: TARGET_SOURCE_LABELS[step.targetRectNorm?.source] || 'DOM 语义',
      viewMode: framing.viewMode,
      zoomLabel: framing.viewMode === 'full' ? '完整大屏' : `${framing.zoomFactor.toFixed(2)}x`,
      frameDataURI: rendered.frameDataURI || '',
      contextThumbDataURI: rendered.contextThumbDataURI || null,
      highlightX: (cropRect.x - winRect.x) / Math.max(winRect.width, 1),
      highlightY: (cropRect.y - winRect.y) / Math.max(winRect.height, 1),
      highlightW: cropRect.width / Math.max(winRect.width, 1),
      highlightH: cropRect.height / Math.max(winRect.height, 1),
      sensitiveCount: enabledMaskCount,
    };
  });

  const safeJson = serializeSafeEmbeddedJSON(payloads);
  const escapedTitle = escapeHTML(resolvedTitle);
  const surface = palette.isDark ? 'rgba(255,255,255,0.06)' : 'rgba(15,23,42,0.05)';
  const border = palette.isDark ? 'rgba(255,255,255,0.14)' : 'rgba(15,23,42,0.14)';

  return `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>${escapedTitle} — 点哪生哪 · SOP Film</title>
<style>
  :root {
    --bg-top: ${palette.backgroundTop};
    --bg-bottom: ${palette.backgroundBottom};
    --accent: ${palette.accent};
    --accent-badge-text: ${palette.badgeText};
    --text-primary: ${palette.primaryText};
    --text-secondary: ${palette.secondaryText};
    --surface: ${surface};
    --border: ${border};
  }
  * { box-sizing: border-box; }
  html, body {
    margin: 0;
    padding: 0;
    min-height: 100%;
    background: linear-gradient(155deg, var(--bg-top), var(--bg-bottom));
    color: var(--text-primary);
    font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Microsoft YaHei", "Segoe UI", sans-serif;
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
    color: var(--text-primary); padding: 7px 13px; border-radius: 8px; font-size: 13px;
    font-weight: 500; cursor: pointer; transition: transform 0.12s ease, border-color 0.15s ease, background 0.15s ease;
  }
  button.btn:hover:not(:disabled) { border-color: var(--accent); transform: translateY(-1px); }
  button.btn:disabled { opacity: 0.45; cursor: not-allowed; }
  button.btn.active { background: var(--accent); color: var(--accent-badge-text); border-color: var(--accent); font-weight: 600; }
  .step-card {
    background: var(--surface); border: 1px solid var(--border); border-radius: 16px;
    padding: 16px; margin-bottom: 22px; transition: border-color 0.15s ease;
  }
  .step-card:hover { border-color: var(--accent); }
  .step-head { display: flex; align-items: center; justify-content: space-between; gap: 10px; margin-bottom: 12px; flex-wrap: wrap; }
  .step-title-wrap { display: flex; align-items: center; gap: 10px; }
  .step-num {
    font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
    font-size: 12px; font-weight: 700; padding: 4px 9px; border-radius: 6px;
    background: var(--accent); color: var(--accent-badge-text);
  }
  .step-title { font-size: 16px; font-weight: 600; }
  .step-badges { display: flex; align-items: center; gap: 6px; font-size: 12px; color: var(--text-secondary); flex-wrap: wrap; }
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
    overflow: hidden; cursor: pointer; opacity: 0.72; transition: opacity 0.15s ease, border-color 0.15s ease;
    background: var(--surface);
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
      <h1>${escapedTitle}</h1>
      <div class="meta">共 ${total} 步 · 键盘 ← / → 切换 · 点击画面放大特写</div>
    </div>
    <div class="controls">
      <button class="btn active" id="modePagerBtn" type="button">胶片翻页</button>
      <button class="btn" id="modeScrollBtn" type="button">长图滚览</button>
      <button class="btn" id="toggleContextBtn" type="button">全局定位</button>
    </div>
  </header>
  <main id="stage"></main>
  <footer>点哪生哪 · SOP Film · 本地离线单文件交互胶片</footer>
</div>
<div class="lightbox" id="lightbox" role="dialog" aria-modal="true">
  <img id="lightboxImg" alt="放大预览" />
</div>
<script id="sop-film-data" type="application/json">${safeJson}</script>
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
      const b = document.createElement('span'); b.className = 'badge'; b.textContent = step.appName; badges.appendChild(b);
    }
    if (step.shortcut) {
      const b = document.createElement('span'); b.className = 'badge'; b.textContent = step.shortcut; badges.appendChild(b);
    }
    const zB = document.createElement('span'); zB.className = 'badge'; zB.textContent = step.viewMode === 'full' ? '完整大屏' : ('特写 ' + step.zoomLabel); badges.appendChild(zB);
    if (step.sensitiveCount > 0) {
      const sB = document.createElement('span'); sB.className = 'badge'; sB.textContent = '已脱敏 ' + step.sensitiveCount + ' 处'; badges.appendChild(sB);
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
    img.addEventListener('click', function() { openLightbox(step.frameDataURI); });
    frameWrap.appendChild(img);

    if (step.contextThumbDataURI) {
      frameWrap.addEventListener('mouseenter', function() { if (!alwaysShowContext) frameWrap.classList.add('show-context'); });
      frameWrap.addEventListener('mouseleave', function() { if (!alwaysShowContext) frameWrap.classList.remove('show-context'); });
      const pop = document.createElement('div');
      pop.className = 'context-popover';
      const lbl = document.createElement('div');
      lbl.className = 'context-label';
      const l1 = document.createElement('span'); l1.textContent = '全局页面定位';
      const l2 = document.createElement('span'); l2.textContent = step.zoomLabel;
      lbl.appendChild(l1); lbl.appendChild(l2);
      const box = document.createElement('div');
      box.className = 'context-img-box';
      const cImg = document.createElement('img');
      cImg.src = step.contextThumbDataURI;
      cImg.alt = '全局定位';
      const hl = document.createElement('div');
      hl.className = 'context-hl';
      hl.style.left = (step.highlightX * 100).toFixed(2) + '%';
      hl.style.top = (step.highlightY * 100).toFixed(2) + '%';
      hl.style.width = (step.highlightW * 100).toFixed(2) + '%';
      hl.style.height = (step.highlightH * 100).toFixed(2) + '%';
      box.appendChild(cImg); box.appendChild(hl);
      pop.appendChild(lbl); pop.appendChild(box);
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
      steps.forEach(function(step) { stage.appendChild(buildCard(step)); });
      return;
    }
    stage.appendChild(buildCard(steps[currentIndex]));

    const pager = document.createElement('div');
    pager.className = 'pager-bar';
    const prevBtn = document.createElement('button');
    prevBtn.className = 'btn';
    prevBtn.textContent = '← 上一步';
    prevBtn.disabled = currentIndex === 0;
    prevBtn.addEventListener('click', function() { go(currentIndex - 1); });

    const indicator = document.createElement('div');
    indicator.style.fontSize = '13px';
    indicator.style.color = 'var(--text-secondary)';
    indicator.textContent = '第 ' + (currentIndex + 1) + ' 步，共 ' + steps.length + ' 步';

    const nextBtn = document.createElement('button');
    nextBtn.className = 'btn';
    nextBtn.textContent = '下一步 →';
    nextBtn.disabled = currentIndex >= steps.length - 1;
    nextBtn.addEventListener('click', function() { go(currentIndex + 1); });

    pager.appendChild(prevBtn); pager.appendChild(indicator); pager.appendChild(nextBtn);
    stage.appendChild(pager);

    const strip = document.createElement('div');
    strip.className = 'thumb-strip';
    steps.forEach(function(s, idx) {
      const t = document.createElement('div');
      t.className = 'thumb-item' + (idx === currentIndex ? ' active' : '');
      const ti = document.createElement('img');
      ti.src = s.frameDataURI;
      ti.alt = 'Step ' + (idx + 1);
      t.appendChild(ti);
      t.addEventListener('click', function() { go(idx); });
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

  modePagerBtn.addEventListener('click', function() {
    mode = 'pager'; modePagerBtn.classList.add('active'); modeScrollBtn.classList.remove('active'); render();
  });
  modeScrollBtn.addEventListener('click', function() {
    mode = 'scroll'; modeScrollBtn.classList.add('active'); modePagerBtn.classList.remove('active'); render();
  });
  toggleContextBtn.addEventListener('click', function() {
    alwaysShowContext = !alwaysShowContext; toggleContextBtn.classList.toggle('active', alwaysShowContext); render();
  });

  window.addEventListener('keydown', function(e) {
    if (e.key === 'Escape') { closeLightbox(); return; }
    if (mode !== 'pager') return;
    if (e.key === 'ArrowLeft') go(currentIndex - 1);
    if (e.key === 'ArrowRight' || e.key === ' ') { e.preventDefault(); go(currentIndex + 1); }
  });
  render();
})();
</script>
</body>
</html>`;
}

async function makeContextThumbDataURI(step, createCanvas = createDefaultCanvas) {
  const src = step.sourceImage || (await loadImageFromDataUrl(step.frameDataUrl));
  if (!src || !src.width || !src.height) return null;
  const maxW = 360;
  const ratio = Math.min(1, maxW / src.width);
  const outW = Math.max(1, Math.round(src.width * ratio));
  const outH = Math.max(1, Math.round(src.height * ratio));
  const c = createCanvas(outW, outH);
  const ctx = c.getContext('2d');
  ctx.imageSmoothingEnabled = true;
  ctx.imageSmoothingQuality = 'high';
  ctx.drawImage(src, 0, 0, outW, outH);
  return typeof c.toDataURL === 'function' ? c.toDataURL('image/jpeg', 0.78) : null;
}

export async function exportInteractiveHTML(steps, documentTitle = '', options = {}, { createCanvas = createDefaultCanvas } = {}) {
  const renderedFrames = [];
  for (let i = 0; i < steps.length; i++) {
    const indexedStep = { ...steps[i], index: i + 1 };
    const { canvas } = await renderFrameCard(indexedStep, steps.length, options, { createCanvas });
    const frameDataURI = typeof canvas.toDataURL === 'function' ? canvas.toDataURL('image/png') : '';
    const contextThumbDataURI = await makeContextThumbDataURI(indexedStep, createCanvas);
    renderedFrames.push({ frameDataURI, contextThumbDataURI });
  }
  return buildInteractiveHTML({ steps, renderedFrames, documentTitle, options });
}

// ============================================================
// Built-in 4-Step High-Fidelity SaaS Demo Film Generator
// ============================================================

function drawMockSaaSFrame(scenario, createCanvas = createDefaultCanvas) {
  const logicalW = 1280;
  const logicalH = 800;
  const scale = 2;
  const c = createCanvas(logicalW * scale, logicalH * scale);
  const ctx = c.getContext('2d');
  ctx.scale(scale, scale);

  // Clean SaaS browser viewport background
  ctx.fillStyle = '#F8FAFC';
  ctx.fillRect(0, 0, logicalW, logicalH);

  // Left sidebar navigation
  ctx.fillStyle = '#0F172A';
  ctx.fillRect(0, 0, 224, logicalH);

  // Brand mark in sidebar
  ctx.fillStyle = '#F59E0B';
  roundedRectPath(ctx, 20, 22, 28, 28, 7);
  ctx.fill();
  ctx.fillStyle = '#0F172A';
  ctx.font = `700 14px ${SANS_FONT}`;
  ctx.fillText('CS', 25, 41);

  ctx.fillStyle = '#F8FAFC';
  ctx.font = `700 15px ${SANS_FONT}`;
  ctx.fillText('CloudSail SaaS', 58, 41);

  const navItems = [
    { label: '工作流总览', active: scenario === 'dashboard' },
    { label: '密钥与环境变量', active: scenario === 'credentials' },
    { label: '自动化导出配置', active: scenario === 'exportMenu' },
    { label: '发布与团队权限', active: scenario === 'publish' },
    { label: '审计日志', active: false },
    { label: '计费中心', active: false },
  ];
  navItems.forEach((item, i) => {
    const ny = 82 + i * 42;
    if (item.active) {
      ctx.fillStyle = 'rgba(245, 158, 11, 0.16)';
      roundedRectPath(ctx, 14, ny, 196, 34, 8);
      ctx.fill();
      ctx.fillStyle = '#FCD34D';
    } else {
      ctx.fillStyle = '#94A3B8';
    }
    ctx.font = `500 13px ${SANS_FONT}`;
    ctx.fillText(item.label, 30, ny + 22);
  });

  // Top Header Bar
  ctx.fillStyle = '#FFFFFF';
  ctx.fillRect(224, 0, logicalW - 224, 68);
  ctx.fillStyle = '#E2E8F0';
  ctx.fillRect(224, 67, logicalW - 224, 1);

  const pageTitles = {
    dashboard: '工作流总览 · 生产环境',
    credentials: '密钥与环境变量 · 生产环境',
    exportMenu: '自动化导出配置 · 生产环境',
    publish: '发布确认 · 生产环境',
  };
  ctx.fillStyle = '#0F172A';
  ctx.font = `700 18px ${SANS_FONT}`;
  ctx.fillText(pageTitles[scenario], 256, 40);

  // Helper to draw SaaS buttons
  function drawButton(x, y, w, h, label, variant = 'secondary') {
    ctx.save();
    if (variant === 'primary') {
      ctx.fillStyle = '#2563EB';
      roundedRectPath(ctx, x, y, w, h, 8);
      ctx.fill();
      ctx.fillStyle = '#FFFFFF';
    } else if (variant === 'success') {
      ctx.fillStyle = '#0F766E';
      roundedRectPath(ctx, x, y, w, h, 8);
      ctx.fill();
      ctx.fillStyle = '#FFFFFF';
    } else {
      ctx.fillStyle = '#FFFFFF';
      ctx.strokeStyle = '#CBD5E1';
      ctx.lineWidth = 1;
      roundedRectPath(ctx, x, y, w, h, 8);
      ctx.fill();
      ctx.stroke();
      ctx.fillStyle = '#334155';
    }
    ctx.font = `600 13px ${SANS_FONT}`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(label, x + w * 0.5, y + h * 0.5 + 0.5);
    ctx.restore();
  }

  // Scenario-specific content
  if (scenario === 'dashboard') {
    drawButton(892, 17, 94, 34, '筛选标签', 'secondary');
    drawButton(1000, 17, 102, 34, '导入模板', 'secondary');
    drawButton(1116, 17, 128, 34, '+ 新建工作流', 'primary');

    // KPI metric cards
    const kpis = [
      { title: '活跃工作流', value: '28', delta: '+4 本周', x: 256 },
      { title: '今日触发次数', value: '14,820', delta: '99.94% 成功', x: 588 },
      { title: '平均响应延迟', value: '142 ms', delta: '-18ms 较昨日', x: 920 },
    ];
    for (const k of kpis) {
      ctx.fillStyle = '#FFFFFF';
      ctx.strokeStyle = '#E2E8F0';
      roundedRectPath(ctx, k.x, 96, 312, 124, 12);
      ctx.fill();
      ctx.stroke();
      ctx.fillStyle = '#64748B';
      ctx.font = `500 13px ${SANS_FONT}`;
      ctx.fillText(k.title, k.x + 20, 126);
      ctx.fillStyle = '#0F172A';
      ctx.font = `700 30px ${SANS_FONT}`;
      ctx.fillText(k.value, k.x + 20, 168);
      ctx.fillStyle = '#0F766E';
      ctx.font = `500 12px ${SANS_FONT}`;
      ctx.fillText(k.delta, k.x + 20, 198);
    }

    // Table card
    ctx.fillStyle = '#FFFFFF';
    ctx.strokeStyle = '#E2E8F0';
    roundedRectPath(ctx, 256, 246, 976, 480, 12);
    ctx.fill();
    ctx.stroke();
    ctx.fillStyle = '#0F172A';
    ctx.font = `600 15px ${SANS_FONT}`;
    ctx.fillText('最近运行流水线', 280, 282);
    const rows = [
      ['订单风控同步', '生产集群 A', '运行中', '2 分钟前'],
      ['客户工单自动分派', '生产集群 B', '运行中', '11 分钟前'],
      ['每日营收对账日报', '定时调度', '已完成', '今日 08:00'],
      ['企业微信告警聚合', '生产集群 A', '运行中', '刚刚'],
    ];
    rows.forEach((row, i) => {
      const ry = 316 + i * 74;
      ctx.fillStyle = '#F8FAFC';
      roundedRectPath(ctx, 276, ry, 936, 56, 8);
      ctx.fill();
      ctx.fillStyle = '#0F172A';
      ctx.font = `600 14px ${SANS_FONT}`;
      ctx.fillText(row[0], 296, ry + 33);
      ctx.fillStyle = '#64748B';
      ctx.font = `400 13px ${SANS_FONT}`;
      ctx.fillText(row[1], 560, ry + 33);
      ctx.fillStyle = '#0F766E';
      ctx.fillText(row[2], 780, ry + 33);
      ctx.fillStyle = '#94A3B8';
      ctx.fillText(row[3], 990, ry + 33);
    });
  } else if (scenario === 'credentials') {
    // Card with sensitive credentials surrounding the Verify button
    ctx.fillStyle = '#FFFFFF';
    ctx.strokeStyle = '#E2E8F0';
    roundedRectPath(ctx, 280, 108, 860, 410, 14);
    ctx.fill();
    ctx.stroke();

    ctx.fillStyle = '#0F172A';
    ctx.font = `700 16px ${SANS_FONT}`;
    ctx.fillText('Webhook 与 API 凭证配置', 316, 150);
    ctx.fillStyle = '#64748B';
    ctx.font = `400 13px ${SANS_FONT}`;
    ctx.fillText('敏感密钥与联系人信息将在生成 SOP 胶片时自动磨砂脱敏', 316, 174);

    const fields = [
      { label: 'API Secret Key', value: 'sk-prod-9482aBcDeFgHiJkLmNoPqR', y: 204 },
      { label: '运维告警邮箱', value: 'ops-admin@cloudsail-corp.io', y: 270, extra: '138 0013 5678' },
      { label: '内网回调网关', value: '192.168.10.42:8080', y: 336 },
    ];
    for (const f of fields) {
      ctx.fillStyle = '#334155';
      ctx.font = `600 13px ${SANS_FONT}`;
      ctx.fillText(f.label, 316, f.y + 22);

      ctx.fillStyle = '#F8FAFC';
      ctx.strokeStyle = '#CBD5E1';
      roundedRectPath(ctx, 456, f.y, 336, 36, 8);
      ctx.fill();
      ctx.stroke();

      ctx.fillStyle = '#0F172A';
      ctx.font = `500 13px ${MONO_FONT}`;
      ctx.fillText(f.value, 470, f.y + 23);

      if (f.extra) {
        ctx.fillStyle = '#F8FAFC';
        ctx.strokeStyle = '#CBD5E1';
        roundedRectPath(ctx, 808, f.y, 172, 36, 8);
        ctx.fill();
        ctx.stroke();
        ctx.fillStyle = '#0F172A';
        ctx.fillText(f.extra, 822, f.y + 23);
      }
    }

    drawButton(648, 412, 124, 38, '验证连接', 'primary');
    drawButton(788, 412, 112, 38, '重置密钥', 'secondary');
  } else if (scenario === 'exportMenu') {
    ctx.fillStyle = '#FFFFFF';
    ctx.strokeStyle = '#E2E8F0';
    roundedRectPath(ctx, 320, 120, 620, 520, 14);
    ctx.fill();
    ctx.stroke();

    ctx.fillStyle = '#0F172A';
    ctx.font = `700 17px ${SANS_FONT}`;
    ctx.fillText('选择 SOP 文档导出格式', 356, 166);

    const options = [
      { title: '复制 Markdown 文本大纲', desc: '仅保留纯文字步骤清单', y: 206, selected: false },
      { title: '导出为高清长图', desc: '自动智能构图 · @2x Retina PNG，适合飞书/企微/Notion', y: 286, selected: true },
      { title: '导出单文件交互式 HTML', desc: '零外链离线分享，支持键盘翻页与全局定位小窗', y: 366, selected: false },
      { title: '同步至企业知识库', desc: '通过 Webhook 推送至团队空间', y: 446, selected: false },
    ];
    for (const o of options) {
      ctx.fillStyle = o.selected ? '#EFF6FF' : '#F8FAFC';
      ctx.strokeStyle = o.selected ? '#3B82F6' : '#E2E8F0';
      ctx.lineWidth = o.selected ? 1.5 : 1;
      roundedRectPath(ctx, 356, o.y, 548, 64, 10);
      ctx.fill();
      ctx.stroke();
      ctx.fillStyle = '#0F172A';
      ctx.font = `600 14px ${SANS_FONT}`;
      ctx.fillText(o.title, 376, o.y + 26);
      ctx.fillStyle = '#64748B';
      ctx.font = `400 12px ${SANS_FONT}`;
      ctx.fillText(o.desc, 376, o.y + 47);
    }
  } else if (scenario === 'publish') {
    ctx.fillStyle = '#FFFFFF';
    ctx.strokeStyle = '#E2E8F0';
    roundedRectPath(ctx, 256, 98, 992, 676, 14);
    ctx.fill();
    ctx.stroke();

    ctx.fillStyle = '#0F172A';
    ctx.font = `700 18px ${SANS_FONT}`;
    ctx.fillText('发布前检查清单', 292, 146);

    const checks = [
      '✓ 所有 4 个核心操作节点均已自动完成 1.6x 局部特写构图',
      '✓ 4 处敏感凭证（API 密钥 / 邮箱 / 手机号 / 内网 IP）已启用磨砂脱敏',
      '✓ 已通过防贴边与相邻控件防腰斩校验',
      '✓ 兼容 Windows & macOS 的 Chrome / Edge 离线回放',
    ];
    checks.forEach((line, idx) => {
      const cy = 192 + idx * 54;
      ctx.fillStyle = '#F0FDF4';
      ctx.strokeStyle = '#BBF7D0';
      roundedRectPath(ctx, 292, cy, 920, 42, 8);
      ctx.fill();
      ctx.stroke();
      ctx.fillStyle = '#166534';
      ctx.font = `500 13.5px ${SANS_FONT}`;
      ctx.fillText(line, 312, cy + 26);
    });

    // Bottom action bar hugging bottom-right
    ctx.fillStyle = '#E2E8F0';
    ctx.fillRect(256, 692, 992, 1);
    drawButton(292, 714, 142, 38, '保存为草稿', 'secondary');
    drawButton(954, 714, 112, 38, '返回上一步', 'secondary');
    drawButton(1082, 714, 142, 38, '发布并分享', 'success');
  }

  return typeof c.toDataURL === 'function' ? c.toDataURL('image/png') : '';
}

export function generateDemoSteps({ createCanvas = createDefaultCanvas } = {}) {
  const frameSizePt = { width: 1280, height: 800 };
  const scaleFactor = 2.0;
  const frameSizePx = { width: 2560, height: 1600 };
  const fullWinNorm = makeRect(0, 0, 1, 1);
  const normR = (x, y, w, h) => normalizeRect(makeRect(x, y, w, h), frameSizePt);
  const normP = (x, y) => ({ x: x / frameSizePt.width, y: y / frameSizePt.height });
  const baseTs = Date.now() - 8000;

  return [
    {
      stepId: 'demo-step-1',
      index: 1,
      timestampMs: baseTs,
      gesture: 'click',
      modifiers: ['Alt', 'N'],
      frameDataUrl: drawMockSaaSFrame('dashboard', createCanvas),
      frameSizePx,
      scaleFactor,
      windowContext: {
        appName: 'CloudSail SaaS',
        url: 'https://console.cloudsail.example/workflows',
        windowTitle: '工作流总览 · 生产环境',
        windowBoundsNorm: fullWinNorm,
      },
      pointerNorm: normP(1188, 36),
      targetRectNorm: { rect: normR(1116, 17, 128, 34), source: 'dom' },
      siblingRectsNorm: [
        normR(892, 17, 94, 34),
        normR(1000, 17, 102, 34),
        normR(920, 96, 312, 124),
      ],
      semantics: { role: 'button', rawLabel: '新建工作流', isSecureField: false },
      sensitiveRectsNorm: [],
      customTitle: null,
      customFocusNorm: null,
    },
    {
      stepId: 'demo-step-2',
      index: 2,
      timestampMs: baseTs + 2200,
      gesture: 'click',
      modifiers: [],
      frameDataUrl: drawMockSaaSFrame('credentials', createCanvas),
      frameSizePx,
      scaleFactor,
      windowContext: {
        appName: 'CloudSail SaaS',
        url: 'https://console.cloudsail.example/settings/credentials',
        windowTitle: '密钥与环境变量 · 生产环境',
        windowBoundsNorm: fullWinNorm,
      },
      pointerNorm: normP(716, 432),
      targetRectNorm: { rect: normR(648, 412, 124, 38), source: 'dom' },
      siblingRectsNorm: [
        normR(788, 412, 112, 38),
        normR(456, 204, 336, 36),
        normR(456, 270, 336, 36),
        normR(456, 336, 336, 36),
      ],
      semantics: { role: 'button', rawLabel: '验证连接', isSecureField: false },
      sensitiveRectsNorm: [
        { id: 'demo_s1', rect: normR(464, 209, 310, 26), kind: 'apiKey', matchedPreview: 'sk-•••qR', enabled: true },
        { id: 'demo_s2', rect: normR(464, 275, 250, 26), kind: 'email', matchedPreview: 'ops•••io', enabled: true },
        { id: 'demo_s3', rect: normR(816, 275, 148, 26), kind: 'phone', matchedPreview: '138•••78', enabled: true },
        { id: 'demo_s4', rect: normR(464, 341, 184, 26), kind: 'internalIP', matchedPreview: '192•••80', enabled: true },
      ],
      customTitle: null,
      customFocusNorm: null,
    },
    {
      stepId: 'demo-step-3',
      index: 3,
      timestampMs: baseTs + 4500,
      gesture: 'doubleClick',
      modifiers: ['Ctrl', 'Shift', 'E'],
      frameDataUrl: drawMockSaaSFrame('exportMenu', createCanvas),
      frameSizePx,
      scaleFactor,
      windowContext: {
        appName: 'CloudSail SaaS',
        url: 'https://console.cloudsail.example/export',
        windowTitle: '自动化导出配置 · 生产环境',
        windowBoundsNorm: fullWinNorm,
      },
      pointerNorm: normP(540, 318),
      targetRectNorm: { rect: normR(356, 286, 548, 64), source: 'dom' },
      siblingRectsNorm: [
        normR(356, 206, 548, 64),
        normR(356, 366, 548, 64),
        normR(356, 446, 548, 64),
      ],
      semantics: { role: 'menuitem', rawLabel: '导出为高清长图', isSecureField: false },
      sensitiveRectsNorm: [],
      customTitle: null,
      customFocusNorm: null,
    },
    {
      stepId: 'demo-step-4',
      index: 4,
      timestampMs: baseTs + 6800,
      gesture: 'click',
      modifiers: ['Ctrl', 'Enter'],
      frameDataUrl: drawMockSaaSFrame('publish', createCanvas),
      frameSizePx,
      scaleFactor,
      windowContext: {
        appName: 'CloudSail SaaS',
        url: 'https://console.cloudsail.example/publish',
        windowTitle: '发布确认 · 生产环境',
        windowBoundsNorm: fullWinNorm,
      },
      pointerNorm: normP(1158, 734),
      targetRectNorm: { rect: normR(1082, 714, 142, 38), source: 'dom' },
      siblingRectsNorm: [
        normR(954, 714, 112, 38),
        normR(292, 714, 142, 38),
      ],
      semantics: { role: 'button', rawLabel: '发布并分享', isSecureField: false },
      sensitiveRectsNorm: [],
      customTitle: null,
      customFocusNorm: null,
    },
  ];
}

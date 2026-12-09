#!/usr/bin/env node
/**
 * Pure Node.js PNG icon generator for 点哪生哪 · SOP 胶片 (Chrome / Edge MV3).
 * Generates 16x16, 48x48, and 128x128 antialiased RGBA PNG icons sharing the
 * darkroom film + amber focus ring + vector cursor visual identity.
 */

import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ICONS_DIR = path.resolve(__dirname, '..', 'icons');

// CRC32 table for PNG chunk integrity
const CRC_TABLE = new Uint32Array(256);
for (let n = 0; n < 256; n++) {
  let c = n;
  for (let k = 0; k < 8; k++) {
    c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
  }
  CRC_TABLE[n] = c >>> 0;
}

function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) {
    c = CRC_TABLE[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
  }
  return (c ^ 0xffffffff) >>> 0;
}

function makeChunk(type, data) {
  const typeBuf = Buffer.from(type, 'ascii');
  const lenBuf = Buffer.alloc(4);
  lenBuf.writeUInt32BE(data.length, 0);
  const crcInput = Buffer.concat([typeBuf, data]);
  const crcBuf = Buffer.alloc(4);
  crcBuf.writeUInt32BE(crc32(crcInput), 0);
  return Buffer.concat([lenBuf, typeBuf, data, crcBuf]);
}

function encodePNG(width, height, rgba) {
  const sig = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 6; // RGBA
  ihdr[10] = 0;
  ihdr[11] = 0;
  ihdr[12] = 0;

  const stride = width * 4;
  const raw = Buffer.alloc((stride + 1) * height);
  for (let y = 0; y < height; y++) {
    const rowStart = y * (stride + 1);
    raw[rowStart] = 0; // filter type None
    rgba.copy(raw, rowStart + 1, y * stride, (y + 1) * stride);
  }

  const compressed = zlib.deflateSync(raw, { level: 9 });
  return Buffer.concat([
    sig,
    makeChunk('IHDR', ihdr),
    makeChunk('IDAT', compressed),
    makeChunk('IEND', Buffer.alloc(0)),
  ]);
}

// Signed distance to a rounded rectangle centered at (cx, cy) with half-sizes (hx, hy) and radius r
function sdRoundedBox(px, py, cx, cy, hx, hy, r) {
  const qx = Math.abs(px - cx) - (hx - r);
  const qy = Math.abs(py - cy) - (hy - r);
  const mx = Math.max(qx, 0);
  const my = Math.max(qy, 0);
  return Math.hypot(mx, my) + Math.min(Math.max(qx, qy), 0) - r;
}

// Point-in-polygon + distance to polygon boundary (for vector cursor arrow)
function pointToSegmentDist(px, py, ax, ay, bx, by) {
  const vx = bx - ax;
  const vy = by - ay;
  const wx = px - ax;
  const wy = py - ay;
  const len2 = vx * vx + vy * vy;
  const t = len2 > 0 ? Math.max(0, Math.min(1, (wx * vx + wy * vy) / len2)) : 0;
  const cx = ax + t * vx;
  const cy = ay + t * vy;
  return Math.hypot(px - cx, py - cy);
}

function sdPolygon(px, py, verts) {
  let minDist = Infinity;
  let inside = false;
  for (let i = 0, j = verts.length - 1; i < verts.length; j = i++) {
    const [xi, yi] = verts[i];
    const [xj, yj] = verts[j];
    const d = pointToSegmentDist(px, py, xi, yi, xj, yj);
    if (d < minDist) minDist = d;
    const intersect = ((yi > py) !== (yj > py)) &&
      (px < ((xj - xi) * (py - yi)) / (yj - yi + 1e-12) + xi);
    if (intersect) inside = !inside;
  }
  return inside ? -minDist : minDist;
}

function clamp01(v) {
  return v < 0 ? 0 : (v > 1 ? 1 : v);
}

function smoothstep(edge0, edge1, x) {
  const t = clamp01((x - edge0) / (edge1 - edge0));
  return t * t * (3 - 2 * t);
}

function blendOver(dst, r, g, b, a) {
  const sa = clamp01(a);
  if (sa <= 0) return;
  const da = dst[3];
  const outA = sa + da * (1 - sa);
  if (outA <= 1e-6) return;
  dst[0] = (r * sa + dst[0] * da * (1 - sa)) / outA;
  dst[1] = (g * sa + dst[1] * da * (1 - sa)) / outA;
  dst[2] = (b * sa + dst[2] * da * (1 - sa)) / outA;
  dst[3] = outA;
}

// Cursor arrow vertices in normalized [0, 1] icon coordinates
const CURSOR_VERTS = [
  [0.50, 0.48],
  [0.50, 0.78],
  [0.575, 0.715],
  [0.635, 0.835],
  [0.688, 0.808],
  [0.628, 0.690],
  [0.728, 0.685],
];

function sampleIconPixel(nx, ny, size) {
  const col = [0, 0, 0, 0];
  const aa = 1.15 / size;

  // 1. Darkroom squircle backing card
  const dCard = sdRoundedBox(nx, ny, 0.5, 0.5, 0.455, 0.455, 0.18);
  const cardAlpha = 1 - smoothstep(-aa, aa, dCard);
  if (cardAlpha > 0) {
    const grad = clamp01((nx * 0.35 + ny * 0.85));
    // Darkroom silver charcoal gradient (#15161A -> #1E2026)
    const r = 21 + (34 - 21) * grad;
    const g = 22 + (36 - 22) * grad;
    const b = 26 + (44 - 26) * grad;
    blendOver(col, r, g, b, cardAlpha);

    // Subtle warm radial ambient glow in center-left behind focus ring
    const dGlow = Math.hypot(nx - 0.46, ny - 0.46);
    const ambient = Math.exp(-dGlow * dGlow * 10.5) * 0.22;
    blendOver(col, 245, 158, 11, ambient * cardAlpha);

    // Subtle top-left glass rim highlight
    const rimMask = (1 - smoothstep(0, 0.025, Math.abs(dCard + 0.012))) * cardAlpha;
    if (rimMask > 0) {
      blendOver(col, 255, 255, 255, rimMask * 0.18);
    }

    // 2. Film sprocket perforations on left & right (visible for >= 32px)
    if (size >= 32) {
      const sprocketYs = [0.24, 0.413, 0.587, 0.76];
      const sprocketXs = [0.125, 0.875];
      for (const sx of sprocketXs) {
        for (const sy of sprocketYs) {
          const dHole = sdRoundedBox(nx, ny, sx, sy, 0.032, 0.050, 0.015);
          const holeA = (1 - smoothstep(-aa, aa, dHole)) * cardAlpha;
          if (holeA > 0) {
            blendOver(col, 8, 9, 12, holeA * 0.78);
          }
          const holeRim = (1 - smoothstep(0, 0.012, Math.abs(dHole))) * cardAlpha;
          if (holeRim > 0) {
            blendOver(col, 255, 255, 255, holeRim * 0.09);
          }
        }
      }
    }

    // 3. Inner miniature film viewport frame
    const dFrame = sdRoundedBox(nx, ny, 0.5, 0.5, 0.295, 0.265, 0.065);
    const frameFill = (1 - smoothstep(-aa, aa, dFrame)) * cardAlpha;
    if (frameFill > 0) {
      blendOver(col, 32, 36, 46, frameFill * 0.75);
    }
    const frameBorder = (1 - smoothstep(0, 0.012, Math.abs(dFrame))) * cardAlpha;
    if (frameBorder > 0) {
      blendOver(col, 255, 255, 255, frameBorder * 0.14);
    }

    // 4. Luminous Warm Amber Focus Ring (#F59E0B) + soft glow
    const ringCX = 0.46;
    const ringCY = 0.46;
    const dRingShape = sdRoundedBox(nx, ny, ringCX, ringCY, 0.165, 0.135, 0.055);
    const ringDist = Math.abs(dRingShape);
    const ringHalfWidth = size <= 16 ? 0.042 : 0.026;

    // Soft amber halo
    const ringGlow = Math.exp(-(ringDist * ringDist) / (0.065 * 0.065)) * 0.42 * cardAlpha;
    if (ringGlow > 0.002) {
      blendOver(col, 245, 158, 11, ringGlow);
    }

    // Crisp amber focus ring stroke
    const ringStroke = (1 - smoothstep(ringHalfWidth - aa, ringHalfWidth + aa, ringDist)) * cardAlpha;
    if (ringStroke > 0) {
      blendOver(col, 245, 158, 11, ringStroke);
    }

    // Subtle inner click ripple dot at cursor tip
    const tipDist = Math.hypot(nx - 0.50, ny - 0.48);
    const rippleStroke = (1 - smoothstep(0.015, 0.028, Math.abs(tipDist - 0.075))) * cardAlpha;
    if (rippleStroke > 0) {
      blendOver(col, 251, 191, 36, rippleStroke * 0.55);
    }
  }

  // 5. High-precision vector cursor arrow (drop shadow + white outline + charcoal fill)
  const dShadow = sdPolygon(nx - 0.012, ny - 0.022, CURSOR_VERTS);
  const shadowAlpha = (1 - smoothstep(-0.01, 0.045, dShadow)) * 0.42;
  if (shadowAlpha > 0.002) {
    blendOver(col, 0, 0, 0, shadowAlpha);
  }

  const dCursor = sdPolygon(nx, ny, CURSOR_VERTS);
  const outlineW = size <= 16 ? 0.036 : 0.024;
  const cursorOutline = 1 - smoothstep(outlineW - aa, outlineW + aa, dCursor);
  if (cursorOutline > 0) {
    blendOver(col, 255, 255, 255, cursorOutline);
  }
  const cursorFill = 1 - smoothstep(-aa, aa, dCursor);
  if (cursorFill > 0) {
    blendOver(col, 15, 17, 23, cursorFill);
  }

  return col;
}

function renderIcon(size) {
  const rgba = Buffer.alloc(size * size * 4);
  const ss = size <= 48 ? 4 : 3; // supersampling grid (4x4 = 16 samples/px for small icons)
  const invSS2 = 1 / (ss * ss);

  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      let r = 0;
      let g = 0;
      let b = 0;
      let a = 0;
      for (let sy = 0; sy < ss; sy++) {
        for (let sx = 0; sx < ss; sx++) {
          const nx = (x + (sx + 0.5) / ss) / size;
          const ny = (y + (sy + 0.5) / ss) / size;
          const s = sampleIconPixel(nx, ny, size);
          // Premultiply for accurate supersampling blend
          r += s[0] * s[3];
          g += s[1] * s[3];
          b += s[2] * s[3];
          a += s[3];
        }
      }
      a *= invSS2;
      const idx = (y * size + x) * 4;
      if (a > 1e-6) {
        rgba[idx] = Math.round(clamp01((r * invSS2) / a / 255) * 255);
        rgba[idx + 1] = Math.round(clamp01((g * invSS2) / a / 255) * 255);
        rgba[idx + 2] = Math.round(clamp01((b * invSS2) / a / 255) * 255);
        rgba[idx + 3] = Math.round(clamp01(a) * 255);
      }
    }
  }
  return encodePNG(size, size, rgba);
}

export function generateAllIcons(outputDir = ICONS_DIR) {
  fs.mkdirSync(outputDir, { recursive: true });
  const sizes = [16, 48, 128];
  const outputs = [];
  for (const size of sizes) {
    const filePath = path.join(outputDir, `icon${size}.png`);
    const png = renderIcon(size);
    fs.writeFileSync(filePath, png);
    outputs.push({ size, filePath, bytes: png.length });
  }
  return outputs;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const results = generateAllIcons();
  for (const item of results) {
    console.log(`Generated ${path.relative(process.cwd(), item.filePath)} (${item.size}x${item.size}, ${item.bytes} bytes)`);
  }
}

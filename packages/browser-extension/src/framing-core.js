/**
 * Pure deterministic framing, Chinese step copy, privacy redaction, and safe HTML/JSON escaping core.
 * Shared across Chrome/Edge MV3 service worker, workbench UI, and Node.js unit tests.
 */

export const ASPECT_RATIOS = {
  '16:10': {
    id: '16:10',
    label: '16:10',
    viewportWidthPt: 720,
    viewportHeightPt: 450,
    ratio: 720 / 450,
  },
  '4:3': {
    id: '4:3',
    label: '4:3',
    viewportWidthPt: 720,
    viewportHeightPt: 540,
    ratio: 720 / 540,
  },
};

export const MAX_ZOOM = 1.6;
export const EDGE_CLEARANCE_PT = 32.0;
export const OUTER_EDGE_HUG_THRESHOLD_PT = 16.0;
export const SIBLING_SNAP_RADIUS_PT = 20.0;
export const MINIMAP_AREA_RATIO_THRESHOLD = 0.45;
export const MINIMAP_WIDTH_FRACTION = 0.22;
export const MINIMAP_CORNER_PRIORITY = ['bottomRight', 'bottomLeft', 'topRight', 'topLeft'];

export const SENSITIVE_KIND_LABELS = {
  apiKey: 'API 密钥',
  token: '认证令牌',
  email: '邮箱地址',
  phone: '手机号',
  idCard: '身份证号',
  bankCard: '银行卡号',
  internalIP: '内网地址',
  passwordField: '密码输入框',
  custom: '自定义脱敏',
};

export const TARGET_SOURCE_LABELS = {
  dom: 'DOM 语义',
  ax: 'AX 控件树',
  cvFallback: '边缘拟合',
  pointFallback: '焦点框',
};

// ============================================================
// Geometry Primitives
// ============================================================

export function makeRect(x = 0, y = 0, width = 0, height = 0) {
  return {
    x: Number.isFinite(x) ? x : 0,
    y: Number.isFinite(y) ? y : 0,
    width: Number.isFinite(width) ? Math.max(0, width) : 0,
    height: Number.isFinite(height) ? Math.max(0, height) : 0,
  };
}

export function rectMaxX(r) { return r.x + r.width; }
export function rectMaxY(r) { return r.y + r.height; }
export function rectMidX(r) { return r.x + r.width * 0.5; }
export function rectMidY(r) { return r.y + r.height * 0.5; }

export function rectIntersection(a, b) {
  if (!a || !b) return null;
  const x1 = Math.max(a.x, b.x);
  const y1 = Math.max(a.y, b.y);
  const x2 = Math.min(a.x + a.width, b.x + b.width);
  const y2 = Math.min(a.y + a.height, b.y + b.height);
  if (x2 <= x1 || y2 <= y1) return null;
  return { x: x1, y: y1, width: x2 - x1, height: y2 - y1 };
}

export function rectsIntersect(a, b) {
  return rectIntersection(a, b) !== null;
}

export function rectUnion(a, b) {
  if (!a) return b;
  if (!b) return a;
  const x1 = Math.min(a.x, b.x);
  const y1 = Math.min(a.y, b.y);
  const x2 = Math.max(a.x + a.width, b.x + b.width);
  const y2 = Math.max(a.y + a.height, b.y + b.height);
  return { x: x1, y: y1, width: x2 - x1, height: y2 - y1 };
}

export function rectInset(r, dx, dy) {
  return {
    x: r.x + dx,
    y: r.y + dy,
    width: Math.max(0, r.width - dx * 2),
    height: Math.max(0, r.height - dy * 2),
  };
}

export function rectOffset(r, dx, dy) {
  return { x: r.x + dx, y: r.y + dy, width: r.width, height: r.height };
}

export function clamp01(v) {
  if (!Number.isFinite(v)) return 0;
  return v < 0 ? 0 : (v > 1 ? 1 : v);
}

export function normalizeRect(rectPt, frameSizePt, clampToUnit = true) {
  const fw = Math.max(frameSizePt.width, 1e-6);
  const fh = Math.max(frameSizePt.height, 1e-6);
  let x1 = rectPt.x / fw;
  let y1 = rectPt.y / fh;
  let x2 = (rectPt.x + rectPt.width) / fw;
  let y2 = (rectPt.y + rectPt.height) / fh;
  if (clampToUnit) {
    x1 = clamp01(x1);
    y1 = clamp01(y1);
    x2 = clamp01(x2);
    y2 = clamp01(y2);
  }
  return makeRect(x1, y1, Math.max(0, x2 - x1), Math.max(0, y2 - y1));
}

export function denormalizeRectToLogical(rectNorm, frameSizePx, scaleFactor = 2) {
  const scale = Math.max(scaleFactor || 1, 1);
  const fw = (frameSizePx?.width || 1280 * scale) / scale;
  const fh = (frameSizePx?.height || 800 * scale) / scale;
  const r = rectNorm || makeRect(0, 0, 0, 0);
  return makeRect(r.x * fw, r.y * fh, r.width * fw, r.height * fh);
}

export function denormalizePointToLogical(ptNorm, frameSizePx, scaleFactor = 2) {
  const scale = Math.max(scaleFactor || 1, 1);
  const fw = (frameSizePx?.width || 1280 * scale) / scale;
  const fh = (frameSizePx?.height || 800 * scale) / scale;
  return {
    x: (ptNorm?.x ?? 0.5) * fw,
    y: (ptNorm?.y ?? 0.5) * fh,
  };
}

function clampRectInside(rect, container) {
  const minX = container.x;
  const maxX = Math.max(container.x, rectMaxX(container) - rect.width);
  const minY = container.y;
  const maxY = Math.max(container.y, rectMaxY(container) - rect.height);
  return {
    x: Math.min(Math.max(rect.x, minX), maxX),
    y: Math.min(Math.max(rect.y, minY), maxY),
    width: rect.width,
    height: rect.height,
  };
}

function isEffectivelySameRect(a, b) {
  return (
    Math.abs(a.x - b.x) < 3 &&
    Math.abs(a.y - b.y) < 3 &&
    Math.abs(a.width - b.width) < 3 &&
    Math.abs(a.height - b.height) < 3
  );
}

// ============================================================
// Smart Local Close-up Framing Engine
// ============================================================

export function getAspectSpec(aspectRatio = '16:10') {
  return ASPECT_RATIOS[aspectRatio] || ASPECT_RATIOS['16:10'];
}

export function isSiblingBisected(sibling, cropRect) {
  const inter = rectIntersection(sibling, cropRect);
  if (!inter || inter.width <= 2.0 || inter.height <= 2.0) {
    return false;
  }
  const fullyContained =
    sibling.x >= cropRect.x - 1.5 &&
    rectMaxX(sibling) <= rectMaxX(cropRect) + 1.5 &&
    sibling.y >= cropRect.y - 1.5 &&
    rectMaxY(sibling) <= rectMaxY(cropRect) + 1.5;
  if (fullyContained) return false;

  const surroundsCrop =
    sibling.x <= cropRect.x &&
    rectMaxX(sibling) >= rectMaxX(cropRect) &&
    sibling.y <= cropRect.y &&
    rectMaxY(sibling) >= rectMaxY(cropRect);
  if (surroundsCrop) return false;

  return true;
}

export function countBisectedSiblings(cropRect, siblings = []) {
  let count = 0;
  for (const sibling of siblings) {
    if (isSiblingBisected(sibling, cropRect)) count += 1;
  }
  return count;
}

function bisectionScore(cropRect, siblings) {
  let count = 0;
  let penalty = 0;
  for (const sibling of siblings) {
    if (isSiblingBisected(sibling, cropRect)) {
      count += 1;
      const inter = rectIntersection(sibling, cropRect);
      const area = sibling.width * sibling.height;
      const interArea = inter ? inter.width * inter.height : 0;
      const ratio = area > 0 ? interArea / area : 0;
      penalty += Math.min(ratio, 1.0 - ratio) * 2.0;
    }
  }
  return { count, penalty };
}

function enforceTargetClearance(cropRect, targetRect, windowRect) {
  let { x, y, width: w, height: h } = cropRect;

  const leftDistToWin = targetRect.x - windowRect.x;
  const rightDistToWin = rectMaxX(windowRect) - rectMaxX(targetRect);
  const topDistToWin = targetRect.y - windowRect.y;
  const bottomDistToWin = rectMaxY(windowRect) - rectMaxY(targetRect);

  if (leftDistToWin >= OUTER_EDGE_HUG_THRESHOLD_PT) {
    const desiredMaxOriginX = targetRect.x - EDGE_CLEARANCE_PT;
    if (x > desiredMaxOriginX) {
      x = Math.max(windowRect.x, desiredMaxOriginX);
    }
  }
  if (rightDistToWin >= OUTER_EDGE_HUG_THRESHOLD_PT) {
    const desiredMinOriginX = rectMaxX(targetRect) + EDGE_CLEARANCE_PT - w;
    if (x < desiredMinOriginX) {
      x = Math.min(rectMaxX(windowRect) - w, desiredMinOriginX);
    }
  }
  if (topDistToWin >= OUTER_EDGE_HUG_THRESHOLD_PT) {
    const desiredMaxOriginY = targetRect.y - EDGE_CLEARANCE_PT;
    if (y > desiredMaxOriginY) {
      y = Math.max(windowRect.y, desiredMaxOriginY);
    }
  }
  if (bottomDistToWin >= OUTER_EDGE_HUG_THRESHOLD_PT) {
    const desiredMinOriginY = rectMaxY(targetRect) + EDGE_CLEARANCE_PT - h;
    if (y < desiredMinOriginY) {
      y = Math.min(rectMaxY(windowRect) - h, desiredMinOriginY);
    }
  }

  return clampRectInside({ x, y, width: w, height: h }, windowRect);
}

function preservesTargetClearance(cropRect, targetRect, windowRect) {
  const minLeft = targetRect.x - windowRect.x >= OUTER_EDGE_HUG_THRESHOLD_PT ? EDGE_CLEARANCE_PT : 0;
  const minRight = rectMaxX(windowRect) - rectMaxX(targetRect) >= OUTER_EDGE_HUG_THRESHOLD_PT ? EDGE_CLEARANCE_PT : 0;
  const minTop = targetRect.y - windowRect.y >= OUTER_EDGE_HUG_THRESHOLD_PT ? EDGE_CLEARANCE_PT : 0;
  const minBottom = rectMaxY(windowRect) - rectMaxY(targetRect) >= OUTER_EDGE_HUG_THRESHOLD_PT ? EDGE_CLEARANCE_PT : 0;

  return (
    targetRect.x - cropRect.x >= minLeft - 0.5 &&
    rectMaxX(cropRect) - rectMaxX(targetRect) >= minRight - 0.5 &&
    targetRect.y - cropRect.y >= minTop - 0.5 &&
    rectMaxY(cropRect) - rectMaxY(targetRect) >= minBottom - 0.5
  );
}

function deduplicateOffsets(values) {
  const result = [];
  for (const v of values) {
    if (!result.some((existing) => Math.abs(existing - v) < 0.5)) {
      result.push(v);
    }
  }
  return result;
}

function avoidSiblingBisection(cropRect, targetRect, windowRect, siblings) {
  const initialScore = bisectionScore(cropRect, siblings);
  if (initialScore.count === 0) return cropRect;

  const gap = 4.0;
  const candidateDXs = [0];
  const candidateDYs = [0];

  for (const sibling of siblings) {
    if (!isSiblingBisected(sibling, cropRect)) continue;
    const sMinX = sibling.x;
    const sMaxX = rectMaxX(sibling);
    const sMinY = sibling.y;
    const sMaxY = rectMaxY(sibling);
    const cMinX = cropRect.x;
    const cMaxX = rectMaxX(cropRect);
    const cMinY = cropRect.y;
    const cMaxY = rectMaxY(cropRect);

    if (cMinX > sMinX + 1 && cMinX < sMaxX - 1) {
      candidateDXs.push(sMinX - gap - cMinX);
      candidateDXs.push(sMaxX + gap - cMinX);
    }
    if (cMaxX > sMinX + 1 && cMaxX < sMaxX - 1) {
      candidateDXs.push(sMaxX + gap - cMaxX);
      candidateDXs.push(sMinX - gap - cMaxX);
    }
    if (cMinY > sMinY + 1 && cMinY < sMaxY - 1) {
      candidateDYs.push(sMinY - gap - cMinY);
      candidateDYs.push(sMaxY + gap - cMinY);
    }
    if (cMaxY > sMinY + 1 && cMaxY < sMaxY - 1) {
      candidateDYs.push(sMaxY + gap - cMaxY);
      candidateDYs.push(sMinY - gap - cMaxY);
    }
  }

  candidateDXs.push(-20, -12, -6, 6, 12, 20);
  candidateDYs.push(-20, -12, -6, 6, 12, 20);

  const validDXs = deduplicateOffsets(candidateDXs.filter((d) => Math.abs(d) <= SIBLING_SNAP_RADIUS_PT));
  const validDYs = deduplicateOffsets(candidateDYs.filter((d) => Math.abs(d) <= SIBLING_SNAP_RADIUS_PT));

  let bestRect = cropRect;
  let bestCount = initialScore.count;
  let bestPenalty = initialScore.penalty;
  let bestShiftCost = 0;

  for (const dx of validDXs) {
    for (const dy of validDYs) {
      const shifted = rectOffset(cropRect, dx, dy);
      if (
        shifted.x < windowRect.x - 0.5 ||
        rectMaxX(shifted) > rectMaxX(windowRect) + 0.5 ||
        shifted.y < windowRect.y - 0.5 ||
        rectMaxY(shifted) > rectMaxY(windowRect) + 0.5
      ) {
        continue;
      }

      if (!preservesTargetClearance(shifted, targetRect, windowRect)) {
        continue;
      }

      const score = bisectionScore(shifted, siblings);
      const shiftCost = Math.abs(dx) + Math.abs(dy);

      let isBetter = false;
      if (score.count !== bestCount) {
        isBetter = score.count < bestCount;
      } else if (Math.abs(score.penalty - bestPenalty) > 0.5) {
        isBetter = score.penalty < bestPenalty;
      } else {
        isBetter = shiftCost < bestShiftCost;
      }

      if (isBetter) {
        bestRect = clampRectInside(shifted, windowRect);
        bestCount = score.count;
        bestPenalty = score.penalty;
        bestShiftCost = shiftCost;
      }
    }
  }

  return bestRect;
}

function computeMinimap(cropRectPt, windowRectPt, viewportSizePt, targetInViewport, needsBackdropLetterbox) {
  if (needsBackdropLetterbox) return null;
  const windowArea = windowRectPt.width * windowRectPt.height;
  const cropArea = cropRectPt.width * cropRectPt.height;
  if (windowArea <= 0 || cropArea / windowArea >= MINIMAP_AREA_RATIO_THRESHOLD) {
    return null;
  }

  const minimapW = viewportSizePt.width * MINIMAP_WIDTH_FRACTION;
  const winAspect = windowRectPt.height / Math.max(windowRectPt.width, 1);
  const minimapH = Math.min(Math.max(minimapW * winAspect, 64.0), viewportSizePt.height * 0.30);
  const margin = 14.0;

  function rectForCorner(corner) {
    switch (corner) {
      case 'bottomRight':
        return makeRect(viewportSizePt.width - minimapW - margin, viewportSizePt.height - minimapH - margin, minimapW, minimapH);
      case 'bottomLeft':
        return makeRect(margin, viewportSizePt.height - minimapH - margin, minimapW, minimapH);
      case 'topRight':
        return makeRect(viewportSizePt.width - minimapW - margin, margin, minimapW, minimapH);
      case 'topLeft':
      default:
        return makeRect(margin, margin, minimapW, minimapH);
    }
  }

  const focusCenter = { x: rectMidX(targetInViewport), y: rectMidY(targetInViewport) };
  const paddedTarget = rectInset(targetInViewport, -10, -10);

  let chosenCorner = 'bottomRight';
  let chosenRect = rectForCorner('bottomRight');
  let bestNonOverlapping = false;
  let bestDistance = -1;

  for (const corner of MINIMAP_CORNER_PRIORITY) {
    const candidateRect = rectForCorner(corner);
    const nonOverlapping = !rectsIntersect(candidateRect, paddedTarget);
    const dist = Math.hypot(rectMidX(candidateRect) - focusCenter.x, rectMidY(candidateRect) - focusCenter.y);

    let better = false;
    if (nonOverlapping !== bestNonOverlapping) {
      better = nonOverlapping;
    } else {
      better = dist > bestDistance + 1.0;
    }

    if (better) {
      chosenCorner = corner;
      chosenRect = candidateRect;
      bestNonOverlapping = nonOverlapping;
      bestDistance = dist;
    }
  }

  const highlightRectInWindowNorm = makeRect(
    (cropRectPt.x - windowRectPt.x) / Math.max(windowRectPt.width, 1),
    (cropRectPt.y - windowRectPt.y) / Math.max(windowRectPt.height, 1),
    cropRectPt.width / Math.max(windowRectPt.width, 1),
    cropRectPt.height / Math.max(windowRectPt.height, 1)
  );

  return {
    corner: chosenCorner,
    rectInViewportPt: chosenRect,
    highlightRectInWindowNorm,
  };
}

/**
 * Computes deterministic close-up (or full-screen overview) framing layout for an SOPStepEvent.
 */
export function computeFraming(event, aspectRatio = '16:10', options = {}) {
  const viewMode = (options.viewMode || event.viewMode) === 'full' ? 'full' : 'closeup';
  const aspectSpec = getAspectSpec(aspectRatio);
  const viewportSizePt = { width: aspectSpec.viewportWidthPt, height: aspectSpec.viewportHeightPt };
  const targetAspect = aspectSpec.ratio;
  const scaleFactor = Math.max(event.scaleFactor || 2.0, 1.0);
  const frameSizePx = event.frameSizePx || { width: 2560, height: 1600 };
  const frameSizePt = { width: frameSizePx.width / scaleFactor, height: frameSizePx.height / scaleFactor };
  const fullFrameRectPt = makeRect(0, 0, frameSizePt.width, frameSizePt.height);

  const rawWinBounds = event.windowContext?.windowBoundsNorm || makeRect(0, 0, 1, 1);
  let winRectPt = rectIntersection(
    denormalizeRectToLogical(rawWinBounds, frameSizePx, scaleFactor),
    fullFrameRectPt
  );
  if (!winRectPt || winRectPt.width < 16 || winRectPt.height < 16) {
    winRectPt = fullFrameRectPt;
  }

  const rawTargetRect = event.targetRectNorm?.rect || makeRect(0.45, 0.45, 0.1, 0.05);
  const targetRectPt = denormalizeRectToLogical(rawTargetRect, frameSizePx, scaleFactor);
  const pointerPt = denormalizePointToLogical(event.pointerNorm, frameSizePx, scaleFactor);
  const dragEndPt = event.dragEndNorm
    ? denormalizePointToLogical(event.dragEndNorm, frameSizePx, scaleFactor)
    : null;

  let subjectRectPt = targetRectPt;
  if (event.gesture === 'drag' && dragEndPt) {
    const dragBox = rectInset(
      makeRect(
        Math.min(pointerPt.x, dragEndPt.x),
        Math.min(pointerPt.y, dragEndPt.y),
        Math.abs(dragEndPt.x - pointerPt.x),
        Math.abs(dragEndPt.y - pointerPt.y)
      ),
      -12,
      -12
    );
    const merged = rectIntersection(rectUnion(subjectRectPt, dragBox), winRectPt);
    if (merged) subjectRectPt = merged;
  }

  const siblingRectsPt = (event.siblingRectsNorm || [])
    .map((r) => denormalizeRectToLogical(r, frameSizePx, scaleFactor))
    .filter((sibling) => sibling.width >= 4 && sibling.height >= 4 && !isEffectivelySameRect(sibling, subjectRectPt));

  const minCropW = viewportSizePt.width / MAX_ZOOM;   // 450pt
  const minCropH = viewportSizePt.height / MAX_ZOOM;  // 281.25pt (16:10) or 337.5pt (4:3)

  let cropRectPt;
  let viewportContentRectPt;
  let zoomFactor;
  let needsBackdropLetterbox;
  let bisectedSiblingCount;

  if (viewMode === 'full') {
    cropRectPt = winRectPt;
    const scaleX = viewportSizePt.width / Math.max(winRectPt.width, 1);
    const scaleY = viewportSizePt.height / Math.max(winRectPt.height, 1);
    const scale = Math.min(scaleX, scaleY);
    zoomFactor = scale;
    const drawnW = winRectPt.width * scale;
    const drawnH = winRectPt.height * scale;
    viewportContentRectPt = makeRect(
      (viewportSizePt.width - drawnW) * 0.5,
      (viewportSizePt.height - drawnH) * 0.5,
      drawnW,
      drawnH
    );
    needsBackdropLetterbox =
      Math.abs(drawnW - viewportSizePt.width) > 0.5 ||
      Math.abs(drawnH - viewportSizePt.height) > 0.5;
    bisectedSiblingCount = 0;
  } else if (winRectPt.width < minCropW || winRectPt.height < minCropH) {
    cropRectPt = winRectPt;
    const scaleX = viewportSizePt.width / Math.max(winRectPt.width, 1);
    const scaleY = viewportSizePt.height / Math.max(winRectPt.height, 1);
    const scale = Math.min(Math.min(scaleX, scaleY), MAX_ZOOM);
    zoomFactor = scale;
    const drawnW = winRectPt.width * scale;
    const drawnH = winRectPt.height * scale;
    viewportContentRectPt = makeRect(
      (viewportSizePt.width - drawnW) * 0.5,
      (viewportSizePt.height - drawnH) * 0.5,
      drawnW,
      drawnH
    );
    needsBackdropLetterbox = true;
    bisectedSiblingCount = 0;
  } else {
    const padX = Math.max(subjectRectPt.width * 0.85, 140.0);
    const padY = Math.max(subjectRectPt.height * 1.4, 100.0);

    let desiredW = Math.max(subjectRectPt.width + 2.0 * padX, minCropW);
    let desiredH = Math.max(subjectRectPt.height + 2.0 * padY, minCropH);

    if (desiredW / desiredH < targetAspect) {
      desiredW = desiredH * targetAspect;
    } else {
      desiredH = desiredW / targetAspect;
    }

    const maxFitW = Math.min(winRectPt.width, winRectPt.height * targetAspect);
    if (desiredW > maxFitW) {
      desiredW = maxFitW;
      desiredH = desiredW / targetAspect;
    }

    desiredW = Math.max(desiredW, minCropW);
    desiredH = desiredW / targetAspect;

    const anchorPt = event.customFocusNorm
      ? denormalizePointToLogical(event.customFocusNorm, frameSizePx, scaleFactor)
      : {
          x: 0.7 * rectMidX(subjectRectPt) + 0.3 * pointerPt.x,
          y: 0.7 * rectMidY(subjectRectPt) + 0.3 * pointerPt.y,
        };

    let candidate = makeRect(anchorPt.x - desiredW * 0.50, anchorPt.y - desiredH * 0.48, desiredW, desiredH);
    candidate = clampRectInside(candidate, winRectPt);

    if (!event.customFocusNorm) {
      candidate = enforceTargetClearance(candidate, subjectRectPt, winRectPt);
    }

    if (!event.customFocusNorm && siblingRectsPt.length > 0) {
      candidate = avoidSiblingBisection(candidate, subjectRectPt, winRectPt, siblingRectsPt);
    }

    cropRectPt = candidate;
    viewportContentRectPt = makeRect(0, 0, viewportSizePt.width, viewportSizePt.height);
    zoomFactor = viewportSizePt.width / Math.max(cropRectPt.width, 1);
    needsBackdropLetterbox = false;
    bisectedSiblingCount = countBisectedSiblings(cropRectPt, siblingRectsPt);
  }

  function mapPointToViewport(pt) {
    const nx = (pt.x - cropRectPt.x) / Math.max(cropRectPt.width, 1e-6);
    const ny = (pt.y - cropRectPt.y) / Math.max(cropRectPt.height, 1e-6);
    return {
      x: viewportContentRectPt.x + nx * viewportContentRectPt.width,
      y: viewportContentRectPt.y + ny * viewportContentRectPt.height,
    };
  }

  function mapRectToViewport(rect) {
    const p1 = mapPointToViewport({ x: rect.x, y: rect.y });
    const p2 = mapPointToViewport({ x: rectMaxX(rect), y: rectMaxY(rect) });
    return makeRect(
      Math.min(p1.x, p2.x),
      Math.min(p1.y, p2.y),
      Math.abs(p2.x - p1.x),
      Math.abs(p2.y - p1.y)
    );
  }

  const targetRectInViewportPt = mapRectToViewport(targetRectPt);
  const pointerInViewportPt = mapPointToViewport(pointerPt);
  const dragEndInViewportPt = dragEndPt ? mapPointToViewport(dragEndPt) : null;

  const viewportBounds = makeRect(0, 0, viewportSizePt.width, viewportSizePt.height);
  const sensitiveRegionsInViewport = [];
  for (const region of event.sensitiveRectsNorm || []) {
    const regionPt = denormalizeRectToLogical(region.rect, frameSizePx, scaleFactor);
    const mapped = mapRectToViewport(regionPt);
    const clipped = rectIntersection(mapped, viewportBounds);
    if (clipped && clipped.width >= 2 && clipped.height >= 2) {
      sensitiveRegionsInViewport.push({ region, rectInViewportPt: clipped });
    }
  }

  const minimap =
    viewMode === 'full'
      ? null
      : computeMinimap(
          cropRectPt,
          winRectPt,
          viewportSizePt,
          targetRectInViewportPt,
          needsBackdropLetterbox
        );

  const cropRectNorm = normalizeRect(cropRectPt, frameSizePt, true);

  return {
    viewMode,
    aspectRatio: aspectSpec.id,
    viewportSizePt,
    cropRectNorm,
    cropRectPt,
    windowRectPt: winRectPt,
    viewportContentRectPt,
    zoomFactor,
    needsBackdropLetterbox,
    minimap,
    targetRectInViewportPt,
    pointerInViewportPt,
    dragEndInViewportPt,
    sensitiveRegionsInViewport,
    bisectedSiblingCount,
  };
}

export function nudgedFocusNorm(step, aspectRatio, deltaViewportNorm) {
  const framing = computeFraming(step, aspectRatio);
  const baseFocus = step.customFocusNorm || {
    x: framing.cropRectNorm.x + framing.cropRectNorm.width * 0.50,
    y: framing.cropRectNorm.y + framing.cropRectNorm.height * 0.48,
  };
  return {
    x: clamp01(baseFocus.x - (deltaViewportNorm.width || 0) * framing.cropRectNorm.width),
    y: clamp01(baseFocus.y - (deltaViewportNorm.height || 0) * framing.cropRectNorm.height),
  };
}

// ============================================================
// Deterministic Chinese Step Copy Generator
// ============================================================

function sanitizeLabel(raw) {
  const collapsed = String(raw || '')
    .replace(/[\r\n\t]+/g, ' ')
    .replace(/\s{2,}/g, ' ')
    .trim();
  if (collapsed.length <= 24) return collapsed;
  return `${collapsed.slice(0, 24)}…`;
}

function normalizeSemanticRole(role) {
  const r = String(role || '').trim();
  if (!r) return '';
  if (r.startsWith('AX')) return r;
  const lower = r.toLowerCase();
  switch (lower) {
    case 'button':
    case 'submit':
      return 'AXButton';
    case 'a':
    case 'link':
      return 'AXLink';
    case 'input':
    case 'textbox':
    case 'text':
    case 'email':
    case 'url':
    case 'tel':
    case 'number':
      return 'AXTextField';
    case 'textarea':
      return 'AXTextArea';
    case 'search':
    case 'searchbox':
      return 'AXSearchField';
    case 'password':
      return 'AXSecureTextField';
    case 'checkbox':
    case 'switch':
      return 'AXCheckBox';
    case 'radio':
      return 'AXRadioButton';
    case 'tab':
      return 'AXTab';
    case 'menuitem':
    case 'menuitemcheckbox':
    case 'menuitemradio':
      return 'AXMenuItem';
    case 'select':
    case 'combobox':
    case 'listbox':
      return 'AXPopUpButton';
    case 'row':
    case 'cell':
    case 'option':
    case 'listitem':
      return 'AXRow';
    default:
      return lower;
  }
}

function roleNoun(normRole) {
  switch (normRole) {
    case 'AXButton': return '按钮';
    case 'AXMenuItem': return '菜单项';
    case 'AXTab': return '标签页';
    case 'AXLink': return '链接';
    case 'AXRow':
    case 'AXCell': return '列表项';
    case 'AXCheckBox': return '复选框';
    case 'AXPopUpButton':
    case 'AXComboBox': return '下拉项';
    case 'AXTextField':
    case 'AXTextArea':
    case 'AXSearchField':
    case 'AXSecureTextField': return '输入框';
    default: return '';
  }
}

export function generateStepTitle(input) {
  const gesture = input?.gesture || 'click';
  const role = input?.semantics ? input.semantics.role : (input?.role || '');
  const rawLabel = input?.semantics ? input.semantics.rawLabel : (input?.rawLabel || '');
  const isSecureField = Boolean(input?.semantics ? input.semantics.isSecureField : input?.isSecureField);
  const stepNum = Math.max(Number(input?.index) || 1, 1);

  const cleaned = sanitizeLabel(rawLabel);

  if (isSecureField) {
    return cleaned ? `输入「${cleaned}」` : '输入密码内容';
  }

  if (!cleaned) {
    switch (gesture) {
      case 'doubleClick': return `双击第 ${stepNum} 步位置`;
      case 'rightClick': return `右键第 ${stepNum} 步位置`;
      case 'drag': return `拖动第 ${stepNum} 步区域`;
      case 'click':
      default: return `点击第 ${stepNum} 步位置`;
    }
  }

  const normRole = normalizeSemanticRole(role);
  const noun = roleNoun(normRole);
  const shouldAppendNoun = Boolean(noun) && !cleaned.endsWith(noun);

  switch (gesture) {
    case 'doubleClick':
      return shouldAppendNoun ? `双击「${cleaned}」${noun}` : `双击「${cleaned}」`;
    case 'rightClick':
      return shouldAppendNoun ? `右键「${cleaned}」${noun}` : `右键「${cleaned}」`;
    case 'drag':
      return `拖动「${cleaned}」到目标位置`;
    case 'click':
    default:
      switch (normRole) {
        case 'AXTextField':
        case 'AXTextArea':
        case 'AXSearchField':
        case 'AXComboBox':
          return `输入「${cleaned}」`;
        case 'AXCheckBox':
          return `勾选「${cleaned}」`;
        case 'AXRadioButton':
          return `选择「${cleaned}」`;
        case 'AXTab':
          return shouldAppendNoun ? `切换到「${cleaned}」${noun}` : `切换到「${cleaned}」`;
        case 'AXPopUpButton':
          return `展开「${cleaned}」选项`;
        default:
          return shouldAppendNoun ? `点击「${cleaned}」${noun}` : `点击「${cleaned}」`;
      }
  }
}

export function resolveStepTitle(step) {
  const custom = typeof step?.customTitle === 'string' ? step.customTitle.trim() : '';
  if (custom) return custom;
  return generateStepTitle(step);
}

export function formatShortcutCapsule(modifiers) {
  if (!Array.isArray(modifiers)) return null;
  const filtered = modifiers.map((m) => String(m || '').trim()).filter(Boolean);
  return filtered.length ? filtered.join(' + ') : null;
}

export function formatStepCounter(index, total) {
  const cur = String(Math.max(Number(index) || 1, 1)).padStart(2, '0');
  const cnt = String(Math.max(Number(total) || 1, Number(index) || 1)).padStart(2, '0');
  return `${cur} / ${cnt}`;
}

// ============================================================
// On-Device Privacy & Secret Redaction Engine
// ============================================================

const SENSITIVE_RULES = [
  // OpenAI / Anthropic / Stripe sk- keys
  { kind: 'apiKey', regex: /(?<![A-Za-z0-9_-])sk-[A-Za-z0-9_-]{12,}(?![A-Za-z0-9_-])/g },
  // GitHub PATs (ghp_, gho_, ghu_, ghs_, github_pat_)
  { kind: 'apiKey', regex: /(?<![A-Za-z0-9_])(?:gh[pous]_[A-Za-z0-9]{16,}|github_pat_[A-Za-z0-9_]{20,})(?![A-Za-z0-9_])/g },
  // AWS Access Key IDs
  { kind: 'apiKey', regex: /(?<![A-Z0-9])AKIA[0-9A-Z]{16}(?![A-Z0-9])/g },
  // Bearer tokens
  { kind: 'token', regex: /Bearer\s+[A-Za-z0-9._\-]{12,}/g },
  // JWT tokens (header.payload.signature)
  { kind: 'token', regex: /(?<![A-Za-z0-9_-])eyJ[A-Za-z0-9_-]{6,}\.eyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}(?![A-Za-z0-9_-])/g },
  // Email addresses
  { kind: 'email', regex: /[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/g },
  // Internal IPv4:Port (10.x, 172.16-31.x, 192.168.x, 127.0.0.1)
  {
    kind: 'internalIP',
    regex: /(?<!\d)(?:10(?:\.\d{1,3}){3}|172\.(?:1[6-9]|2\d|3[01])(?:\.\d{1,3}){2}|192\.168(?:\.\d{1,3}){2}|127\.0\.0\.1):\d{2,5}(?!\d)/g,
  },
  // Mainland China 18-digit ID Card
  {
    kind: 'idCard',
    regex: /(?<!\d)[1-9]\d{5}(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[\dXx](?!\d)/g,
  },
  // Mainland China 11-digit mobile phone (plain or 3-4-4 separated)
  {
    kind: 'phone',
    regex: /(?<!\d)1[3-9]\d(?:[\s\-]?\d{4}){2}(?!\d)/g,
  },
  // Bank card numbers (16-19 digits, optionally grouped)
  {
    kind: 'bankCard',
    regex: /(?<!\d)(?:\d{4}[\s\-]?){3}\d{4,7}(?!\d)/g,
    validator: (match) => {
      const digits = match.replace(/\D/g, '');
      return digits.length >= 16 && digits.length <= 19;
    },
  },
];

export function classifySensitiveText(text) {
  const str = String(text || '');
  if (!str) return null;
  for (const rule of SENSITIVE_RULES) {
    rule.regex.lastIndex = 0;
    let m;
    while ((m = rule.regex.exec(str)) !== null) {
      const matched = m[0];
      if (rule.validator && !rule.validator(matched)) {
        continue;
      }
      return { kind: rule.kind, matched };
    }
  }
  return null;
}

export function overlapsClickedTarget(textRect, targetRect) {
  if (!textRect || !targetRect) return false;
  if (targetRect.width <= 0 || targetRect.height <= 0 || textRect.width <= 0 || textRect.height <= 0) {
    return false;
  }
  const inter = rectIntersection(textRect, targetRect);
  if (!inter) return false;
  const interArea = inter.width * inter.height;
  const minArea = Math.min(textRect.width * textRect.height, targetRect.width * targetRect.height);
  const containment = minArea > 0 ? interArea / minArea : 0;
  const unionArea = textRect.width * textRect.height + targetRect.width * targetRect.height - interArea;
  const iou = unionArea > 0 ? interArea / unionArea : 0;
  return containment > 0.45 || iou > 0.35;
}

function overlapRatio(a, b) {
  const inter = rectIntersection(a, b);
  if (!inter) return 0;
  const interArea = inter.width * inter.height;
  const minArea = Math.min(a.width * a.height, b.width * b.height);
  return minArea > 0 ? interArea / minArea : 0;
}

function padNormalizedRect(rect, dx, dy) {
  const minX = clamp01(rect.x - dx);
  const minY = clamp01(rect.y - dy);
  const maxX = clamp01(rectMaxX(rect) + dx);
  const maxY = clamp01(rectMaxY(rect) + dy);
  return makeRect(minX, minY, Math.max(0, maxX - minX), Math.max(0, maxY - minY));
}

export function redactPreview(raw) {
  const str = String(raw || '');
  if (str.length <= 6) return '••••';
  return `${str.slice(0, 3)}•••${str.slice(-2)}`;
}

let _regionSeq = 1;
function makeRegionId(prefix = 'sr') {
  _regionSeq += 1;
  return `${prefix}_${Date.now().toString(36)}_${_regionSeq}`;
}

export function detectSensitiveRegions({
  textBoxes = [],
  targetRectNorm = makeRect(0, 0, 0, 0),
  isSecureField = false,
  secureFieldRectsNorm = [],
} = {}) {
  const regions = [];

  if (isSecureField && targetRectNorm.width > 0 && targetRectNorm.height > 0) {
    regions.push({
      id: makeRegionId('pwd'),
      rect: makeRect(targetRectNorm.x, targetRectNorm.y, targetRectNorm.width, targetRectNorm.height),
      kind: 'passwordField',
      matchedPreview: '••••••••',
      enabled: true,
    });
  }

  for (const secRect of secureFieldRectsNorm || []) {
    if (!secRect || secRect.width <= 0 || secRect.height <= 0) continue;
    if (!regions.some((r) => overlapRatio(r.rect, secRect) > 0.6)) {
      regions.push({
        id: makeRegionId('pwd'),
        rect: makeRect(secRect.x, secRect.y, secRect.width, secRect.height),
        kind: 'passwordField',
        matchedPreview: '••••••••',
        enabled: true,
      });
    }
  }

  for (const box of textBoxes || []) {
    if (!box || !box.text || !box.rectNorm) continue;
    const classified = classifySensitiveText(box.text);
    if (!classified) continue;

    // Never mask the primary clicked button's own text unless it's a secure field.
    if (!isSecureField && overlapsClickedTarget(box.rectNorm, targetRectNorm)) {
      continue;
    }

    const padded = padNormalizedRect(box.rectNorm, 0.003, 0.004);
    if (!regions.some((r) => overlapRatio(r.rect, padded) > 0.65)) {
      regions.push({
        id: makeRegionId(classified.kind),
        rect: padded,
        kind: classified.kind,
        matchedPreview: redactPreview(classified.matched),
        enabled: true,
      });
    }
  }

  return regions;
}

// ============================================================
// Safe HTML & Embedded JSON Escaping (XSS Prevention)
// ============================================================

export function escapeHTML(text) {
  return String(text ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

/**
 * Serializes JSON safely for embedding inside `<script type="application/json">`.
 * Strictly escapes `<` -> `\u003c`, `>` -> `\u003e`, and line/paragraph separators
 * so untrusted page titles or DOM labels can never break out of `<script>` tags.
 */
export function serializeSafeEmbeddedJSON(data) {
  return JSON.stringify(data)
    .replace(/</g, '\\u003c')
    .replace(/>/g, '\\u003e')
    .replace(/\u2028/g, '\\u2028')
    .replace(/\u2029/g, '\\u2029');
}

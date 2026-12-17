import test from 'node:test';
import assert from 'node:assert/strict';

import {
  ASPECT_RATIOS,
  classifySensitiveText,
  computeFraming,
  countBisectedSiblings,
  detectSensitiveRegions,
  EDGE_CLEARANCE_PT,
  formatShortcutCapsule,
  formatStepCounter,
  generateStepTitle,
  makeRect,
  MAX_ZOOM,
  MINIMAP_AREA_RATIO_THRESHOLD,
  normalizeRect,
  nudgedFocusNorm,
} from '../src/framing-core.js';

function makeEvent({
  frameSizePt = { width: 1280, height: 800 },
  scaleFactor = 2.0,
  windowRectPt = makeRect(0, 0, 1280, 800),
  targetRectPt = makeRect(580, 380, 120, 36),
  pointerPt = null,
  siblingRectsPt = [],
  gesture = 'click',
  role = 'button',
  rawLabel = '保存设置',
  isSecureField = false,
  sensitiveRectsNorm = [],
  customFocusNorm = null,
} = {}) {
  const frameSizePx = {
    width: Math.round(frameSizePt.width * scaleFactor),
    height: Math.round(frameSizePt.height * scaleFactor),
  };
  const ptr = pointerPt || {
    x: targetRectPt.x + targetRectPt.width * 0.5,
    y: targetRectPt.y + targetRectPt.height * 0.5,
  };
  return {
    stepId: 'test-step',
    index: 1,
    timestampMs: 1700000000000,
    gesture,
    modifiers: [],
    frameSizePx,
    scaleFactor,
    windowContext: {
      appName: 'CloudSail',
      windowTitle: 'Dashboard',
      windowBoundsNorm: normalizeRect(windowRectPt, frameSizePt),
    },
    pointerNorm: { x: ptr.x / frameSizePt.width, y: ptr.y / frameSizePt.height },
    targetRectNorm: { rect: normalizeRect(targetRectPt, frameSizePt), source: 'dom' },
    siblingRectsNorm: siblingRectsPt.map((r) => normalizeRect(r, frameSizePt)),
    semantics: { role, rawLabel, isSecureField },
    sensitiveRectsNorm,
    customFocusNorm,
  };
}

test('computeFraming enforces 16:10 and 4:3 aspect ratios and hard Zoom_max <= 1.6x cap', () => {
  const tinyTargetEvent = makeEvent({
    targetRectPt: makeRect(620, 390, 24, 24),
  });

  for (const ratioKey of ['16:10', '4:3']) {
    const res = computeFraming(tinyTargetEvent, ratioKey);
    const spec = ASPECT_RATIOS[ratioKey];

    assert.equal(res.viewportSizePt.width, spec.viewportWidthPt);
    assert.equal(res.viewportSizePt.height, spec.viewportHeightPt);
    assert.equal(res.needsBackdropLetterbox, false);
    assert.ok(res.zoomFactor <= MAX_ZOOM + 1e-6, `Expected zoomFactor <= ${MAX_ZOOM}, got ${res.zoomFactor}`);
    assert.ok(res.cropRectPt.width >= spec.viewportWidthPt / MAX_ZOOM - 0.01);

    const cropAspect = res.cropRectPt.width / res.cropRectPt.height;
    assert.ok(Math.abs(cropAspect - spec.ratio) < 0.01, `Crop aspect ${cropAspect} should match ${spec.ratio}`);
  }
});

test('computeFraming switches to studio letterbox backdrop for windows smaller than minCrop', () => {
  const smallWinEvent = makeEvent({
    windowRectPt: makeRect(400, 220, 320, 240),
    targetRectPt: makeRect(480, 300, 96, 34),
  });
  const res = computeFraming(smallWinEvent, '16:10');
  assert.equal(res.needsBackdropLetterbox, true);
  assert.equal(res.minimap, null);
  assert.ok(res.zoomFactor <= MAX_ZOOM + 1e-6);
  assert.ok(res.viewportContentRectPt.x > 0 || res.viewportContentRectPt.y > 0);
});

test('computeFraming enforces 32pt edge clearance for interior targets and respects outer-edge hugging', () => {
  // Target near left edge but >= 16pt from window border -> should preserve >= 32pt clearance
  const interiorNearEdge = makeEvent({
    windowRectPt: makeRect(0, 0, 1280, 800),
    targetRectPt: makeRect(44, 380, 110, 34),
    pointerPt: { x: 60, y: 397 },
  });
  const resInterior = computeFraming(interiorNearEdge, '16:10');
  assert.ok(resInterior.cropRectPt.x >= 0);
  assert.ok(
    interiorNearEdge.targetRectNorm.rect.x * 1280 - resInterior.cropRectPt.x >= EDGE_CLEARANCE_PT - 0.5,
    'Interior target should maintain >= 32pt clearance from crop left edge'
  );

  // Target hugging bottom-right outer edge (< 16pt from window boundary) -> must clamp cleanly inside window
  const huggingEdge = makeEvent({
    windowRectPt: makeRect(0, 0, 1280, 800),
    targetRectPt: makeRect(1140, 756, 130, 36),
  });
  const resHug = computeFraming(huggingEdge, '16:10');
  assert.ok(resHug.cropRectPt.x + resHug.cropRectPt.width <= 1280 + 0.5);
  assert.ok(resHug.cropRectPt.y + resHug.cropRectPt.height <= 800 + 0.5);
  assert.ok(resHug.targetRectInViewportPt.x + resHug.targetRectInViewportPt.width <= resHug.viewportSizePt.width + 0.5);
});

test('computeFraming anti-bisection snaps crop box within ±20pt to avoid slicing sibling controls', () => {
  // Compute baseline crop without siblings first, then place a sibling right across the crop right edge
  const baseEvent = makeEvent({
    windowRectPt: makeRect(0, 0, 1280, 800),
    targetRectPt: makeRect(540, 380, 100, 34),
  });
  const baseFraming = computeFraming(baseEvent, '16:10');
  const cropRight = baseFraming.cropRectPt.x + baseFraming.cropRectPt.width;

  // Sibling sticks 8pt past crop right edge — shifting crop right by +12pt includes it cleanly without bisecting!
  const slicedSibling = makeRect(cropRight - 40, 380, 48, 34);
  assert.equal(countBisectedSiblings(baseFraming.cropRectPt, [slicedSibling]), 1);

  const eventWithSibling = makeEvent({
    windowRectPt: makeRect(0, 0, 1280, 800),
    targetRectPt: makeRect(540, 380, 100, 34),
    siblingRectsPt: [slicedSibling],
  });
  const snapped = computeFraming(eventWithSibling, '16:10');
  assert.equal(snapped.bisectedSiblingCount, 0, 'Anti-bisection snap should eliminate sibling cut');
  assert.ok(Math.abs(snapped.cropRectPt.x - baseFraming.cropRectPt.x) <= 20.5);
});

test('computeFraming places Radar PiP Minimap in non-overlapping furthest corner with tie-break priority', () => {
  // Large 1440x900 window + small target -> cropArea / windowArea < 0.45 -> triggers minimap
  const topLeftTarget = makeEvent({
    frameSizePt: { width: 1440, height: 900 },
    windowRectPt: makeRect(0, 0, 1440, 900),
    targetRectPt: makeRect(80, 60, 100, 34),
  });
  const resTL = computeFraming(topLeftTarget, '16:10');
  assert.ok(resTL.minimap, 'Minimap should appear when crop area ratio < 0.45');
  assert.ok(
    (resTL.cropRectPt.width * resTL.cropRectPt.height) / (1440 * 900) < MINIMAP_AREA_RATIO_THRESHOLD
  );
  assert.equal(resTL.minimap.corner, 'bottomRight');

  // Target in bottom-right corner -> minimap must avoid bottomRight and move to topLeft
  const bottomRightTarget = makeEvent({
    frameSizePt: { width: 1440, height: 900 },
    windowRectPt: makeRect(0, 0, 1440, 900),
    targetRectPt: makeRect(1280, 820, 120, 36),
  });
  const resBR = computeFraming(bottomRightTarget, '16:10');
  assert.ok(resBR.minimap);
  assert.equal(resBR.minimap.corner, 'topLeft');

  // Target in bottom-left corner -> minimap should move to topRight
  const bottomLeftTarget = makeEvent({
    frameSizePt: { width: 1440, height: 900 },
    windowRectPt: makeRect(0, 0, 1440, 900),
    targetRectPt: makeRect(40, 820, 120, 36),
  });
  const resBL = computeFraming(bottomLeftTarget, '16:10');
  assert.ok(resBL.minimap);
  assert.equal(resBL.minimap.corner, 'topRight');

  // Target in top-right corner -> minimap should move to bottomLeft
  const topRightTarget = makeEvent({
    frameSizePt: { width: 1440, height: 900 },
    windowRectPt: makeRect(0, 0, 1440, 900),
    targetRectPt: makeRect(1280, 40, 120, 36),
  });
  const resTR = computeFraming(topRightTarget, '16:10');
  assert.ok(resTR.minimap);
  assert.equal(resTR.minimap.corner, 'bottomLeft');
});

test('nudgedFocusNorm smoothly shifts focus within [0, 1]', () => {
  const step = makeEvent();
  const nudged = nudgedFocusNorm(step, '16:10', { width: 0.2, height: -0.1 });
  assert.ok(nudged.x >= 0 && nudged.x <= 1);
  assert.ok(nudged.y >= 0 && nudged.y <= 1);
});

test('generateStepTitle produces deterministic Chinese SOP copy for web & AX roles', () => {
  assert.equal(generateStepTitle({ gesture: 'click', role: 'button', rawLabel: '新建工作流' }), '点击「新建工作流」按钮');
  assert.equal(generateStepTitle({ gesture: 'click', role: 'button', rawLabel: '保存按钮' }), '点击「保存按钮」');
  assert.equal(generateStepTitle({ gesture: 'click', role: 'input', rawLabel: '项目名称' }), '输入「项目名称」');
  assert.equal(generateStepTitle({ gesture: 'click', role: 'checkbox', rawLabel: '启用自动同步' }), '勾选「启用自动同步」');
  assert.equal(generateStepTitle({ gesture: 'click', role: 'tab', rawLabel: '环境变量' }), '切换到「环境变量」标签页');
  assert.equal(generateStepTitle({ gesture: 'click', role: 'select', rawLabel: '部署区域' }), '展开「部署区域」选项');
  assert.equal(generateStepTitle({ gesture: 'doubleClick', role: 'menuitem', rawLabel: '导出高清长图' }), '双击「导出高清长图」菜单项');
  assert.equal(generateStepTitle({ gesture: 'rightClick', role: 'link', rawLabel: '查看文档' }), '右键「查看文档」链接');
  assert.equal(generateStepTitle({ gesture: 'drag', role: 'div', rawLabel: '审批节点' }), '拖动「审批节点」到目标位置');
  assert.equal(generateStepTitle({ gesture: 'click', role: 'password', rawLabel: '', isSecureField: true }), '输入密码内容');
  assert.equal(generateStepTitle({ gesture: 'click', role: '', rawLabel: '', index: 3 }), '点击第 3 步位置');

  assert.equal(formatShortcutCapsule(['Ctrl', 'Shift', 'E']), 'Ctrl + Shift + E');
  assert.equal(formatShortcutCapsule([]), null);
  assert.equal(formatStepCounter(2, 12), '02 / 12');
});

test('classifySensitiveText detects API keys, tokens, emails, China phones, ID cards, bank cards, and internal IPs', () => {
  assert.equal(classifySensitiveText('Key: sk-proj-9482aBcDeFgHiJkLmNoPqR')?.kind, 'apiKey');
  assert.equal(classifySensitiveText('ghp_1234567890abcdef1234567890')?.kind, 'apiKey');
  assert.equal(classifySensitiveText('AKIAIOSFODNN7EXAMPLE')?.kind, 'apiKey');
  assert.equal(classifySensitiveText('Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.abcdef123456')?.kind, 'token');
  assert.equal(classifySensitiveText('eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTYifQ.sig123456789')?.kind, 'token');
  assert.equal(classifySensitiveText('ops-admin@cloudsail.io')?.kind, 'email');
  assert.equal(classifySensitiveText('联系手机：138-0013-5678')?.kind, 'phone');
  assert.equal(classifySensitiveText('13912345678')?.kind, 'phone');
  assert.equal(classifySensitiveText('身份证 11010519900307123X')?.kind, 'idCard');
  assert.equal(classifySensitiveText('6222 0210 0111 2222 333')?.kind, 'bankCard');
  assert.equal(classifySensitiveText('http://192.168.10.42:8080/api')?.kind, 'internalIP');
  assert.equal(classifySensitiveText('普通按钮文本 新建工作流'), null);
});

test('detectSensitiveRegions masks secrets & password fields while protecting primary clicked button text', () => {
  const targetRect = makeRect(0.5, 0.5, 0.12, 0.05);
  const regions = detectSensitiveRegions({
    targetRectNorm: targetRect,
    isSecureField: false,
    secureFieldRectsNorm: [makeRect(0.2, 0.3, 0.2, 0.04)],
    textBoxes: [
      // Overlaps clicked button -> MUST be protected from false-positive masking
      { text: 'support@example.com', rectNorm: makeRect(0.505, 0.505, 0.11, 0.04) },
      // Separate API key -> MUST be masked
      { text: 'sk-live-abcdef1234567890', rectNorm: makeRect(0.2, 0.2, 0.25, 0.03) },
      // Separate phone -> MUST be masked
      { text: '138 0013 5678', rectNorm: makeRect(0.2, 0.4, 0.15, 0.03) },
    ],
  });

  const kinds = regions.map((r) => r.kind).sort();
  assert.deepEqual(kinds, ['apiKey', 'passwordField', 'phone']);
  assert.ok(regions.every((r) => r.enabled === true));

  // When clicked target itself IS a password field, it MUST be masked
  const pwdRegions = detectSensitiveRegions({
    targetRectNorm: targetRect,
    isSecureField: true,
    textBoxes: [],
  });
  assert.equal(pwdRegions.length, 1);
  assert.equal(pwdRegions[0].kind, 'passwordField');
});

test('computeFraming supports full-screen overview mode without minimap', () => {
  const step = makeEvent({
    targetRectPt: makeRect(830, 110, 150, 36),
    sensitiveRectsNorm: [
      { kind: 'email', matchedPreview: 'ops@example.com', rect: makeRect(0.2, 0.3, 0.15, 0.03), enabled: true },
    ],
  });

  const fullByOpt = computeFraming(step, '16:10', { viewMode: 'full' });
  assert.equal(fullByOpt.viewMode, 'full');
  assert.equal(fullByOpt.minimap, null);
  assert.deepEqual(fullByOpt.cropRectPt, fullByOpt.windowRectPt);
  assert.equal(fullByOpt.sensitiveRegionsInViewport.length, 1);

  const fullByStep = computeFraming({ ...step, viewMode: 'full' }, '4:3');
  assert.equal(fullByStep.viewMode, 'full');
  assert.equal(fullByStep.minimap, null);
  assert.equal(fullByStep.needsBackdropLetterbox, true);
  assert.ok(fullByStep.targetRectInViewportPt.width > 0);
});

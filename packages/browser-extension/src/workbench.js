/**
 * Studio Workbench controller for 点哪生哪 · SOP 胶片.
 * Opens immediately on stop-recording (or with built-in 4-step high-fidelity SaaS demo film).
 * Features:
 * - Full stitched film overview + instant click-to-inspect single-step refinement
 * - 4 themes (暗房银盐 / 富士暖白 / 极光工作室 / 极简文档白) + 16:10 & 4:3 aspect switch
 * - Copy @2x long strip PNG directly to clipboard, download PNG, export zero-external-link interactive HTML
 * - Inline step title editing, frame reorder/delete, per-region privacy redaction toggles
 */

import {
  generateStepTitle,
  resolveStepTitle,
  SENSITIVE_KIND_LABELS,
  TARGET_SOURCE_LABELS,
} from './framing-core.js';
import {
  canvasToBlob,
  DEFAULT_RENDER_OPTIONS,
  exportInteractiveHTML,
  FILM_THEMES,
  generateDemoSteps,
  getCardSizePt,
  getThemePalette,
  renderFrameCard,
  renderLongStrip,
  resolveDocumentTitle,
  THEME_ORDER,
} from './film-renderer.js';

const STORAGE_KEYS = {
  steps: 'sopFilmCapturedSteps',
  meta: 'sopFilmSessionMeta',
};

const CORNER_LABELS = {
  bottomRight: '右下角',
  bottomLeft: '左下角',
  topRight: '右上角',
  topLeft: '左上角',
};

const state = {
  steps: [],
  documentTitle: '',
  shell: 'linear',
  theme: 'darkroomSilver',
  aspectRatio: '16:10',
  viewMode: 'closeup',
  showCursor: true,
  showWindowChrome: true,
  selectedIndex: 0,
  isDemo: false,
  renderedDataUrls: [],
  renderedFramings: [],
  renderVersion: 0,
};

// DOM references
const docTitleInput = document.getElementById('docTitleInput');
const statusPillText = document.getElementById('statusPillText');
const shellGroup = document.getElementById('shellGroup');
const themeGroup = document.getElementById('themeGroup');
const aspectGroup = document.getElementById('aspectGroup');
const viewModeGroup = document.getElementById('viewModeGroup');
const globalCursorBtn = document.getElementById('globalCursorBtn');
const chromeToggle = document.getElementById('chromeToggle');
const stepFullToggle = document.getElementById('stepFullToggle');
const stepCursorToggle = document.getElementById('stepCursorToggle');
const railCountLabel = document.getElementById('railCountLabel');
const railList = document.getElementById('railList');
const loadDemoBtn = document.getElementById('loadDemoBtn');
const exportHtmlBtn = document.getElementById('exportHtmlBtn');
const downloadPngBtn = document.getElementById('downloadPngBtn');
const copyLongStripBtn = document.getElementById('copyLongStripBtn');

const stageSummary = document.getElementById('stageSummary');
const demoBadge = document.getElementById('demoBadge');
const stripOverview = document.getElementById('stripOverview');
const stripAccent = document.getElementById('stripAccent');
const stripTitle = document.getElementById('stripTitle');
const stripMeta = document.getElementById('stripMeta');
const stripTag = document.getElementById('stripTag');
const framesList = document.getElementById('framesList');
const stripFooter = document.getElementById('stripFooter');

const inspStepHeading = document.getElementById('inspStepHeading');
const inspCounter = document.getElementById('inspCounter');
const inspPreviewImg = document.getElementById('inspPreviewImg');
const inspMetrics = document.getElementById('inspMetrics');
const stepTitleInput = document.getElementById('stepTitleInput');
const resetTitleBtn = document.getElementById('resetTitleBtn');
const redactCountLabel = document.getElementById('redactCountLabel');
const redactList = document.getElementById('redactList');
const redactBulkActions = document.getElementById('redactBulkActions');
const enableAllRedactBtn = document.getElementById('enableAllRedactBtn');
const disableAllRedactBtn = document.getElementById('disableAllRedactBtn');
const moveUpBtn = document.getElementById('moveUpBtn');
const moveDownBtn = document.getElementById('moveDownBtn');
const deleteStepBtn = document.getElementById('deleteStepBtn');
const toastEl = document.getElementById('toast');

let toastTimer = null;
function showToast(msg) {
  toastEl.textContent = msg;
  toastEl.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toastEl.classList.remove('show'), 2600);
}

function getRenderOptions() {
  return {
    theme: state.theme,
    aspectRatio: state.aspectRatio,
    viewMode: state.viewMode,
    showCursor: state.showCursor,
    showWindowChrome: state.showWindowChrome,
    scale: 2.0,
  };
}

function buildThemeButtons() {
  themeGroup.innerHTML = '';
  for (const id of THEME_ORDER) {
    const t = FILM_THEMES[id];
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'seg-btn' + (id === state.theme ? ' active' : '');
    btn.dataset.theme = id;
    btn.title = t.subtitle;
    const dot = document.createElement('span');
    dot.className = 'swatch';
    dot.style.background = t.accent;
    btn.appendChild(dot);
    btn.appendChild(document.createTextNode(t.name));
    btn.addEventListener('click', () => {
      if (state.theme === id) return;
      state.theme = id;
      updateControlHighlight();
      renderAll();
    });
    themeGroup.appendChild(btn);
  }
}

function updateControlHighlight() {
  document.body.classList.toggle('scifi-mode', state.shell === 'scifi');
  for (const btn of shellGroup.querySelectorAll('.seg-btn')) {
    btn.classList.toggle('active', btn.dataset.shell === state.shell);
  }
  for (const btn of themeGroup.querySelectorAll('.seg-btn')) {
    btn.classList.toggle('active', btn.dataset.theme === state.theme);
  }
  for (const btn of aspectGroup.querySelectorAll('.seg-btn')) {
    btn.classList.toggle('active', btn.dataset.aspect === state.aspectRatio);
  }
  for (const btn of viewModeGroup.querySelectorAll('.seg-btn')) {
    btn.classList.toggle('active', btn.dataset.viewMode === state.viewMode);
  }
  globalCursorBtn.classList.toggle('active', state.showCursor);
  globalCursorBtn.textContent = state.showCursor ? '显示鼠标' : '已隐藏鼠标';
  chromeToggle.checked = state.showWindowChrome;
}

function applyOverviewPalette() {
  const p = getThemePalette(state.theme);
  stripOverview.style.background = `linear-gradient(155deg, ${p.backgroundTop}, ${p.backgroundBottom})`;
  stripOverview.style.color = p.primaryText;
  stripAccent.style.background = p.accent;
  stripTag.style.background = p.pillBackground;
  stripTag.style.color = p.pillText;
  stripTag.style.border = `1px solid ${p.accent}`;
  stripFooter.style.color = p.secondaryText;

  const title = resolveDocumentTitle(state.documentTitle, state.steps);
  stripTitle.textContent = title;
  const apps = [...new Set(state.steps.map((s) => s.windowContext?.appName).filter(Boolean))].slice(0, 3).join(' / ');
  stripMeta.textContent = `共 ${state.steps.length} 步${apps ? ` · ${apps}` : ''} · ${p.name} · ${state.aspectRatio}`;
  stripMeta.style.color = p.secondaryText;
  demoBadge.style.display = state.isDemo ? 'inline-flex' : 'none';
}

async function persistStepsIfReal() {
  if (state.isDemo || typeof chrome === 'undefined' || !chrome.storage?.local) return;
  try {
    await chrome.storage.local.set({
      [STORAGE_KEYS.steps]: state.steps,
      [STORAGE_KEYS.meta]: { documentTitle: state.documentTitle, updatedAt: Date.now() },
    });
  } catch {
    // Ignore storage quota warnings on edit
  }
}

async function renderAll() {
  const myVersion = ++state.renderVersion;
  applyOverviewPalette();

  const hasSteps = state.steps.length > 0;
  copyLongStripBtn.disabled = !hasSteps;
  downloadPngBtn.disabled = !hasSteps;
  exportHtmlBtn.disabled = !hasSteps;
  statusPillText.textContent = `READY · ${String(state.steps.length).padStart(2, '0')} FRAMES`;
  railCountLabel.textContent = `胶片分镜 (${state.steps.length})`;

  if (!hasSteps) {
    framesList.innerHTML = '<div class="empty-state">暂无录制步骤。可点击右上角「示例预览」体验，或在目标网页打开插件录制。</div>';
    railList.innerHTML = '<div style="padding:14px;font-size:12px;color:var(--muted);">暂无分镜</div>';
    state.renderedDataUrls = [];
    state.renderedFramings = [];
    renderInspector();
    return;
  }

  state.selectedIndex = Math.max(0, Math.min(state.selectedIndex, state.steps.length - 1));
  const opts = getRenderOptions();
  const nextUrls = [];
  const nextFramings = [];

  for (let i = 0; i < state.steps.length; i++) {
    const step = { ...state.steps[i], index: i + 1 };
    state.steps[i].index = i + 1;
    const { canvas, framing } = await renderFrameCard(step, state.steps.length, opts);
    if (myVersion !== state.renderVersion) return;
    nextUrls.push(canvas.toDataURL('image/png'));
    nextFramings.push(framing);
  }

  state.renderedDataUrls = nextUrls;
  state.renderedFramings = nextFramings;

  framesList.innerHTML = '';
  railList.innerHTML = '';
  state.renderedDataUrls.forEach((url, idx) => {
    const slot = buildFrameSlot(url, idx);
    framesList.appendChild(slot);
    railList.appendChild(buildRailItem(url, idx));
  });

  stageSummary.textContent = `TIP: 点击左下角小地图可直接切换为大屏视图 · 共 ${state.steps.length} 帧`;
  renderInspector();
}

function buildRailItem(url, idx) {
  const item = document.createElement('div');
  item.className = 'rail-item' + (idx === state.selectedIndex ? ' active' : '');
  item.dataset.index = String(idx);

  const img = document.createElement('img');
  img.className = 'rail-thumb';
  img.src = url;
  img.alt = resolveStepTitle(state.steps[idx]);

  const meta = document.createElement('div');
  meta.className = 'rail-meta';
  const badge = document.createElement('span');
  badge.className = 'rail-idx';
  badge.textContent = String(idx + 1).padStart(2, '0');
  const title = document.createElement('span');
  title.className = 'rail-title';
  title.textContent = resolveStepTitle(state.steps[idx]);
  meta.appendChild(badge);
  meta.appendChild(title);

  item.appendChild(img);
  item.appendChild(meta);
  item.addEventListener('click', () => {
    state.selectedIndex = idx;
    syncSelectedSlots();
    renderInspector();
    const targetSlot = framesList.querySelector(`.frame-slot[data-index="${idx}"]`);
    targetSlot?.scrollIntoView({ behavior: 'smooth', block: 'center' });
  });
  return item;
}

function getEffectiveStepViewMode(step) {
  if (!step) return state.viewMode;
  return step.viewMode === 'full' || step.viewMode === 'closeup' ? step.viewMode : state.viewMode;
}

async function toggleStepViewMode(idx, targetMode) {
  const step = state.steps[idx];
  if (!step) return;
  step.viewMode = targetMode;
  state.selectedIndex = idx;
  await reRenderSingleStep(idx);
  syncSelectedSlots();
  renderInspector();
  await persistStepsIfReal();
  showToast(targetMode === 'full' ? `第 ${idx + 1} 帧已切换为完整大屏` : `第 ${idx + 1} 帧已切回智能特写`);
}

function getEffectiveStepShowCursor(step) {
  if (!step) return state.showCursor;
  return typeof step.showCursor === 'boolean' ? step.showCursor : state.showCursor;
}

async function toggleStepShowCursor(idx, nextShowCursor) {
  const step = state.steps[idx];
  if (!step) return;
  step.showCursor = Boolean(nextShowCursor);
  state.selectedIndex = idx;
  await reRenderSingleStep(idx);
  syncSelectedSlots();
  renderInspector();
  await persistStepsIfReal();
  showToast(step.showCursor ? `第 ${idx + 1} 帧已显示鼠标` : `第 ${idx + 1} 帧已去掉鼠标`);
}

function attachSlotInteractiveControls(slot, idx) {
  slot.querySelectorAll('.minimap-hotspot, .view-switch-pill, .frame-full-actions').forEach((el) => el.remove());

  const step = state.steps[idx];
  const framing = state.renderedFramings[idx];
  if (!step || !framing) return;

  const effectiveMode = getEffectiveStepViewMode(step);
  if (effectiveMode === 'full') {
    const actions = document.createElement('div');
    actions.className = 'frame-full-actions';

    const pill = document.createElement('button');
    pill.type = 'button';
    pill.className = 'view-switch-pill';
    pill.textContent = '完整大屏 · 切回特写';
    pill.addEventListener('click', (e) => {
      e.stopPropagation();
      toggleStepViewMode(idx, 'closeup');
    });

    const cursorVisible = getEffectiveStepShowCursor(step);
    const cursorPill = document.createElement('button');
    cursorPill.type = 'button';
    cursorPill.className = 'view-switch-pill' + (cursorVisible ? ' muted' : '');
    cursorPill.textContent = cursorVisible ? '去掉鼠标' : '已去掉鼠标 · 恢复';
    cursorPill.addEventListener('click', (e) => {
      e.stopPropagation();
      toggleStepShowCursor(idx, !cursorVisible);
    });

    actions.appendChild(pill);
    actions.appendChild(cursorPill);
    slot.appendChild(actions);
    return;
  }

  if (framing.minimap?.rectInViewportPt) {
    const cardPt = getCardSizePt(getRenderOptions());
    const pad = DEFAULT_RENDER_OPTIONS.outerPaddingPt;
    const box = framing.minimap.rectInViewportPt;
    const hotspot = document.createElement('div');
    hotspot.className = 'minimap-hotspot';
    hotspot.title = '点击切换为完整大屏';
    hotspot.style.left = `${(((pad + box.x) / cardPt.width) * 100).toFixed(3)}%`;
    hotspot.style.top = `${(((pad + box.y) / cardPt.height) * 100).toFixed(3)}%`;
    hotspot.style.width = `${((box.width / cardPt.width) * 100).toFixed(3)}%`;
    hotspot.style.height = `${((box.height / cardPt.height) * 100).toFixed(3)}%`;

    const tip = document.createElement('span');
    tip.className = 'minimap-hotspot-tip';
    tip.textContent = '点击切换显示大屏';
    hotspot.appendChild(tip);

    hotspot.addEventListener('click', (e) => {
      e.stopPropagation();
      toggleStepViewMode(idx, 'full');
    });
    slot.appendChild(hotspot);
  }
}

function buildFrameSlot(url, idx) {
  const slot = document.createElement('div');
  slot.className = 'frame-slot' + (idx === state.selectedIndex ? ' selected' : '');
  slot.dataset.index = String(idx);

  const img = document.createElement('img');
  img.src = url;
  img.alt = resolveStepTitle(state.steps[idx]);

  const tag = document.createElement('div');
  tag.className = 'frame-overlay-tag';
  tag.textContent = idx === state.selectedIndex ? `第 ${idx + 1} 帧 · 精修中` : `点击精修第 ${idx + 1} 帧`;

  slot.appendChild(img);
  slot.appendChild(tag);
  attachSlotInteractiveControls(slot, idx);
  slot.addEventListener('click', () => {
    state.selectedIndex = idx;
    syncSelectedSlots();
    renderInspector();
  });
  return slot;
}

async function reRenderSingleStep(idx) {
  if (idx < 0 || idx >= state.steps.length) return;
  const step = { ...state.steps[idx], index: idx + 1 };
  const { canvas, framing } = await renderFrameCard(step, state.steps.length, getRenderOptions());
  const url = canvas.toDataURL('image/png');
  state.renderedDataUrls[idx] = url;
  state.renderedFramings[idx] = framing;

  const slot = framesList.querySelector(`.frame-slot[data-index="${idx}"]`);
  const slotImg = slot?.querySelector('img');
  if (slotImg) slotImg.src = url;
  if (slot) attachSlotInteractiveControls(slot, idx);

  const railImg = railList.querySelector(`.rail-item[data-index="${idx}"] .rail-thumb`);
  const railTitle = railList.querySelector(`.rail-item[data-index="${idx}"] .rail-title`);
  if (railImg) railImg.src = url;
  if (railTitle) railTitle.textContent = resolveStepTitle(state.steps[idx]);

  if (idx === state.selectedIndex) {
    inspPreviewImg.src = url;
  }
}

function syncSelectedSlots() {
  const slots = framesList.querySelectorAll('.frame-slot');
  slots.forEach((slot) => {
    const i = Number(slot.dataset.index);
    const active = i === state.selectedIndex;
    slot.classList.toggle('selected', active);
    const tag = slot.querySelector('.frame-overlay-tag');
    if (tag) tag.textContent = active ? `第 ${i + 1} 帧 · 精修中` : `点击精修第 ${i + 1} 帧`;
  });
  const railItems = railList.querySelectorAll('.rail-item');
  railItems.forEach((item) => {
    item.classList.toggle('active', Number(item.dataset.index) === state.selectedIndex);
  });
}

function renderInspector() {
  const step = state.steps[state.selectedIndex];
  const framing = state.renderedFramings[state.selectedIndex];
  const previewUrl = state.renderedDataUrls[state.selectedIndex];

  if (!step) {
    inspStepHeading.textContent = '单步精修';
    inspCounter.textContent = '-- / --';
    inspPreviewImg.removeAttribute('src');
    inspMetrics.innerHTML = '';
    stepTitleInput.value = '';
    stepTitleInput.disabled = true;
    redactCountLabel.textContent = '0 处';
    redactList.innerHTML = '<div style="font-size:12px;color:var(--muted);">暂无选中帧</div>';
    redactBulkActions.style.display = 'none';
    moveUpBtn.disabled = true;
    moveDownBtn.disabled = true;
    deleteStepBtn.disabled = true;
    stepFullToggle.disabled = true;
    stepCursorToggle.disabled = true;
    return;
  }

  stepTitleInput.disabled = false;
  inspStepHeading.textContent = `第 ${state.selectedIndex + 1} 帧精修`;
  inspCounter.textContent = `${String(state.selectedIndex + 1).padStart(2, '0')} / ${String(state.steps.length).padStart(2, '0')}`;
  if (previewUrl) inspPreviewImg.src = previewUrl;

  stepTitleInput.value = resolveStepTitle(step);

  // Telemetry metrics rows
  inspMetrics.innerHTML = '';
  const effectiveMode = getEffectiveStepViewMode(step);
  const cursorVisible = getEffectiveStepShowCursor(step);
  stepFullToggle.disabled = false;
  stepFullToggle.checked = effectiveMode === 'full';
  stepCursorToggle.disabled = false;
  stepCursorToggle.checked = cursorVisible;

  const telemetryRows = [
    ['ZOOM_FACTOR', effectiveMode === 'full' ? '1.00x (FULL)' : `${(framing?.zoomFactor || 1).toFixed(2)}x`],
    ['TARGET', TARGET_SOURCE_LABELS[step.targetRectNorm?.source] || 'DOM 语义'],
    ['PRIVACY', '100% LOCAL'],
  ];
  for (const [lbl, val] of telemetryRows) {
    const row = document.createElement('div');
    row.className = 'insp-row';
    const k = document.createElement('span');
    k.className = 'mono-label';
    k.textContent = lbl;
    const v = document.createElement('span');
    v.style.fontFamily = 'var(--mono)';
    v.style.fontSize = '11.5px';
    if (lbl === 'PRIVACY') v.style.color = 'var(--green)';
    v.textContent = val;
    row.appendChild(k);
    row.appendChild(v);
    inspMetrics.appendChild(row);
  }

  // Sensitive regions toggles
  const regions = step.sensitiveRectsNorm || [];
  const enabledCount = regions.filter((r) => r.enabled !== false).length;
  redactCountLabel.textContent = `${enabledCount} / ${regions.length} 处生效`;
  redactList.innerHTML = '';

  if (regions.length === 0) {
    redactList.innerHTML = '<div style="font-size:12px;color:var(--muted);">本帧未检测到密钥、密码框、手机号或邮箱等敏感信息。</div>';
    redactBulkActions.style.display = 'none';
  } else {
    redactBulkActions.style.display = 'flex';
    regions.forEach((region) => {
      const row = document.createElement('label');
      row.className = 'redact-item';

      const info = document.createElement('div');
      const kindEl = document.createElement('div');
      kindEl.className = 'redact-kind';
      kindEl.textContent = SENSITIVE_KIND_LABELS[region.kind] || '敏感信息';
      const prevEl = document.createElement('div');
      prevEl.className = 'redact-preview';
      prevEl.textContent = region.matchedPreview || '••••••';
      info.appendChild(kindEl);
      info.appendChild(prevEl);

      const chk = document.createElement('input');
      chk.type = 'checkbox';
      chk.className = 'toggle';
      chk.checked = region.enabled !== false;
      chk.addEventListener('change', async () => {
        region.enabled = chk.checked;
        await reRenderSingleStep(state.selectedIndex);
        renderInspector();
        await persistStepsIfReal();
      });

      row.appendChild(info);
      row.appendChild(chk);
      redactList.appendChild(row);
    });
  }

  moveUpBtn.disabled = state.selectedIndex === 0;
  moveDownBtn.disabled = state.selectedIndex >= state.steps.length - 1;
  deleteStepBtn.disabled = state.steps.length === 0;
}

function safeFileSlug(title) {
  return String(title || 'sop-film')
    .trim()
    .replace(/[\\/:*?"<>|]+/g, '-')
    .replace(/\s+/g, '-')
    .slice(0, 48) || 'sop-film';
}

function triggerDownload(blob, filename) {
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 5000);
}

// ============================================================
// Toolbar & Inspector Event Bindings
// ============================================================

docTitleInput.addEventListener('input', () => {
  state.documentTitle = docTitleInput.value;
  applyOverviewPalette();
  persistStepsIfReal();
});

aspectGroup.addEventListener('click', (e) => {
  const btn = e.target.closest('.seg-btn');
  if (!btn || !btn.dataset.aspect) return;
  if (state.aspectRatio === btn.dataset.aspect) return;
  state.aspectRatio = btn.dataset.aspect;
  updateControlHighlight();
  renderAll();
});

viewModeGroup.addEventListener('click', async (e) => {
  const btn = e.target.closest('.seg-btn');
  if (!btn || !btn.dataset.viewMode) return;
  const nextMode = btn.dataset.viewMode === 'full' ? 'full' : 'closeup';
  state.viewMode = nextMode;
  state.steps.forEach((s) => {
    delete s.viewMode;
  });
  updateControlHighlight();
  await renderAll();
  await persistStepsIfReal();
  showToast(nextMode === 'full' ? '已切换为全部只显示大屏' : '已切换为全部智能特写');
});

shellGroup.addEventListener('click', (e) => {
  const btn = e.target.closest('.seg-btn');
  if (!btn || !btn.dataset.shell) return;
  if (state.shell === btn.dataset.shell) return;
  state.shell = btn.dataset.shell;
  updateControlHighlight();
  showToast(state.shell === 'scifi' ? '已切换为航天控制台风格' : '已切换为 Linear 极简暗黑风格');
});

chromeToggle.addEventListener('change', async () => {
  state.showWindowChrome = chromeToggle.checked;
  await renderAll();
  showToast(state.showWindowChrome ? '已开启极简窗口顶栏装帧' : '已关闭窗口顶栏装帧');
});

stepFullToggle.addEventListener('change', () => {
  toggleStepViewMode(state.selectedIndex, stepFullToggle.checked ? 'full' : 'closeup');
});

globalCursorBtn.addEventListener('click', async () => {
  state.showCursor = !state.showCursor;
  state.steps.forEach((s) => {
    delete s.showCursor;
  });
  updateControlHighlight();
  await renderAll();
  await persistStepsIfReal();
  showToast(state.showCursor ? '已恢复显示全部鼠标指针' : '已隐藏全部鼠标指针与波纹');
});

stepCursorToggle.addEventListener('change', () => {
  toggleStepShowCursor(state.selectedIndex, stepCursorToggle.checked);
});

stepTitleInput.addEventListener('input', async () => {
  const step = state.steps[state.selectedIndex];
  if (!step) return;
  step.customTitle = stepTitleInput.value;
  await reRenderSingleStep(state.selectedIndex);
  await persistStepsIfReal();
});

resetTitleBtn.addEventListener('click', async () => {
  const step = state.steps[state.selectedIndex];
  if (!step) return;
  step.customTitle = null;
  stepTitleInput.value = generateStepTitle(step);
  await reRenderSingleStep(state.selectedIndex);
  await persistStepsIfReal();
  showToast('已恢复自动生成的中文步骤文案');
});

enableAllRedactBtn.addEventListener('click', async () => {
  const step = state.steps[state.selectedIndex];
  if (!step) return;
  (step.sensitiveRectsNorm || []).forEach((r) => { r.enabled = true; });
  await reRenderSingleStep(state.selectedIndex);
  renderInspector();
  await persistStepsIfReal();
});

disableAllRedactBtn.addEventListener('click', async () => {
  const step = state.steps[state.selectedIndex];
  if (!step) return;
  (step.sensitiveRectsNorm || []).forEach((r) => { r.enabled = false; });
  await reRenderSingleStep(state.selectedIndex);
  renderInspector();
  await persistStepsIfReal();
});

moveUpBtn.addEventListener('click', async () => {
  const i = state.selectedIndex;
  if (i <= 0) return;
  [state.steps[i - 1], state.steps[i]] = [state.steps[i], state.steps[i - 1]];
  state.selectedIndex = i - 1;
  await renderAll();
  await persistStepsIfReal();
});

moveDownBtn.addEventListener('click', async () => {
  const i = state.selectedIndex;
  if (i >= state.steps.length - 1) return;
  [state.steps[i], state.steps[i + 1]] = [state.steps[i + 1], state.steps[i]];
  state.selectedIndex = i + 1;
  await renderAll();
  await persistStepsIfReal();
});

deleteStepBtn.addEventListener('click', async () => {
  if (!state.steps.length) return;
  state.steps.splice(state.selectedIndex, 1);
  state.selectedIndex = Math.max(0, Math.min(state.selectedIndex, state.steps.length - 1));
  await renderAll();
  await persistStepsIfReal();
  showToast('已删除该帧并重新编号');
});

loadDemoBtn.addEventListener('click', async () => {
  loadDemoFilm();
  showToast('已加载 4 步高保真 SaaS 示例胶片');
});

copyLongStripBtn.addEventListener('click', async () => {
  if (!state.steps.length) return;
  const origText = copyLongStripBtn.textContent;
  copyLongStripBtn.disabled = true;
  copyLongStripBtn.textContent = '正在拼版…';
  try {
    const strip = await renderLongStrip(state.steps, state.documentTitle, getRenderOptions());
    const blob = await canvasToBlob(strip.canvas, 'image/png');
    await navigator.clipboard.write([new ClipboardItem({ 'image/png': blob })]);
    showToast(`已复制 @2x 长图（${strip.widthPx}×${strip.heightPx}px），可直接粘贴到飞书/Notion/企微`);
  } catch (err) {
    showToast(`剪贴板写入受限（${err?.message || '请检查权限'}），建议点击「下载 PNG 长图」`);
  } finally {
    copyLongStripBtn.disabled = false;
    copyLongStripBtn.textContent = origText;
  }
});

downloadPngBtn.addEventListener('click', async () => {
  if (!state.steps.length) return;
  const origText = downloadPngBtn.textContent;
  downloadPngBtn.disabled = true;
  downloadPngBtn.textContent = '正在导出…';
  try {
    const strip = await renderLongStrip(state.steps, state.documentTitle, getRenderOptions());
    const blob = await canvasToBlob(strip.canvas, 'image/png');
    const title = resolveDocumentTitle(state.documentTitle, state.steps);
    triggerDownload(blob, `${safeFileSlug(title)}.png`);
    showToast(`已导出高清长图 PNG（${strip.widthPx}×${strip.heightPx}px）`);
  } finally {
    downloadPngBtn.disabled = false;
    downloadPngBtn.textContent = origText;
  }
});

exportHtmlBtn.addEventListener('click', async () => {
  if (!state.steps.length) return;
  const origText = exportHtmlBtn.textContent;
  exportHtmlBtn.disabled = true;
  exportHtmlBtn.textContent = '正在封装 HTML…';
  try {
    const html = await exportInteractiveHTML(state.steps, state.documentTitle, getRenderOptions());
    const blob = new Blob([html], { type: 'text/html;charset=utf-8' });
    const title = resolveDocumentTitle(state.documentTitle, state.steps);
    triggerDownload(blob, `${safeFileSlug(title)}.html`);
    showToast('已导出零外链单文件交互式 HTML，离线双击即可浏览');
  } finally {
    exportHtmlBtn.disabled = false;
    exportHtmlBtn.textContent = origText;
  }
});

// ============================================================
// Initialization
// ============================================================

function loadDemoFilm() {
  state.isDemo = true;
  state.steps = generateDemoSteps();
  state.documentTitle = 'CloudSail SaaS 工作流配置与安全发布指南';
  state.selectedIndex = 0;
  docTitleInput.value = state.documentTitle;
  renderAll();
}

async function init() {
  buildThemeButtons();
  updateControlHighlight();

  const params = new URLSearchParams(window.location.search);
  const forceDemo = params.get('demo') === '1';

  if (!forceDemo && typeof chrome !== 'undefined' && chrome.storage?.local) {
    try {
      const data = await chrome.storage.local.get([STORAGE_KEYS.steps, STORAGE_KEYS.meta]);
      const savedSteps = Array.isArray(data[STORAGE_KEYS.steps]) ? data[STORAGE_KEYS.steps] : [];
      if (savedSteps.length > 0) {
        state.isDemo = false;
        state.steps = savedSteps;
        state.documentTitle = data[STORAGE_KEYS.meta]?.documentTitle || resolveDocumentTitle('', savedSteps);
        state.selectedIndex = 0;
        docTitleInput.value = state.documentTitle;
        await renderAll();
        return;
      }
    } catch {
      // Fallback to demo film
    }
  }

  loadDemoFilm();
}

init();

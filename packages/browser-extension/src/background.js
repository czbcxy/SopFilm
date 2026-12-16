/**
 * Chrome / Edge Manifest V3 Service Worker for 点哪生哪 · SOP 胶片.
 * Coordinates recording lifecycle, captureVisibleTab frame acquisition, local regex privacy detection,
 * action badge status ("REC" / frame count), multi-page re-injection, and opening workbench.html.
 */

import { detectSensitiveRegions } from './framing-core.js';

const STORAGE_KEYS = {
  session: 'sopFilmRecordingState',
  steps: 'sopFilmCapturedSteps',
  meta: 'sopFilmSessionMeta',
};

const RESTRICTED_PREFIXES = [
  'chrome://',
  'edge://',
  'about:',
  'chrome-extension://',
  'edge-extension://',
  'devtools://',
  'view-source:',
  'https://chrome.google.com/webstore',
  'https://chromewebstore.google.com',
  'https://microsoftedge.microsoft.com/addons',
];

function isCapturableUrl(url) {
  if (!url || typeof url !== 'string') return false;
  return !RESTRICTED_PREFIXES.some((prefix) => url.startsWith(prefix));
}

async function loadState() {
  const data = await chrome.storage.local.get([STORAGE_KEYS.session, STORAGE_KEYS.steps, STORAGE_KEYS.meta]);
  const session = data[STORAGE_KEYS.session] || {
    isRecording: false,
    recordingTabId: null,
    recordingWindowId: null,
  };
  const steps = Array.isArray(data[STORAGE_KEYS.steps]) ? data[STORAGE_KEYS.steps] : [];
  const meta = data[STORAGE_KEYS.meta] || { documentTitle: '', updatedAt: 0 };
  return { session, steps, meta };
}

async function saveSession(session) {
  await chrome.storage.local.set({ [STORAGE_KEYS.session]: session });
}

async function saveSteps(steps, meta = null) {
  const patch = { [STORAGE_KEYS.steps]: steps };
  if (meta) patch[STORAGE_KEYS.meta] = meta;
  await chrome.storage.local.set(patch);
}

async function setBadge(isRecording, count = 0) {
  if (!isRecording) {
    await chrome.action.setBadgeText({ text: '' });
    return;
  }
  const text = count > 0 ? String(count) : 'REC';
  const color = count > 0 ? '#F59E0B' : '#EF4444';
  await chrome.action.setBadgeText({ text });
  await chrome.action.setBadgeBackgroundColor({ color });
  if (chrome.action.setBadgeTextColor) {
    await chrome.action.setBadgeTextColor({ color: count > 0 ? '#111319' : '#FFFFFF' });
  }
}

async function injectAndShowHud(tabId, count = 0) {
  await chrome.scripting.executeScript({
    target: { tabId },
    files: ['src/content.js'],
  });
  await chrome.tabs.sendMessage(tabId, { type: 'HUD_START', count });
}

async function openWorkbenchTab({ demo = false } = {}) {
  const targetUrl = chrome.runtime.getURL(demo ? 'src/workbench.html?demo=1' : 'src/workbench.html');
  const basePrefix = chrome.runtime.getURL('src/workbench.html');
  const existing = await chrome.tabs.query({ url: `${basePrefix}*` });
  if (existing && existing.length > 0 && existing[0].id) {
    const tab = existing[0];
    await chrome.tabs.update(tab.id, { active: true, url: targetUrl });
    if (tab.windowId) {
      await chrome.windows.update(tab.windowId, { focused: true });
    }
    return tab;
  }
  return chrome.tabs.create({ url: targetUrl });
}

async function handleStartRecording() {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  if (!tab || !tab.id) {
    return { ok: false, error: '未找到当前活动标签页，请切换到要录制的网页后再试。' };
  }
  if (!isCapturableUrl(tab.url)) {
    return {
      ok: false,
      error: '浏览器内置页面（chrome:// / edge:// / 扩展商店）受安全限制无法录制，请打开任意普通网页或 SaaS 后台再试。',
    };
  }

  try {
    await injectAndShowHud(tab.id, 0);
  } catch (err) {
    return {
      ok: false,
      error: `无法注入录制脚本：${err?.message || '请刷新当前页面后重试。'}`,
    };
  }

  const session = {
    isRecording: true,
    recordingTabId: tab.id,
    recordingWindowId: tab.windowId,
  };
  await saveSession(session);
  await saveSteps([], {
    documentTitle: tab.title ? `${tab.title.slice(0, 28)} 操作指南` : '',
    updatedAt: Date.now(),
  });
  await setBadge(true, 0);
  return { ok: true, isRecording: true, stepCount: 0 };
}

async function handleCaptureStep(payload, sender) {
  const { session, steps, meta } = await loadState();
  if (!session.isRecording) {
    return { ok: false, error: 'Not recording' };
  }
  const tabId = sender?.tab?.id ?? session.recordingTabId;
  const windowId = sender?.tab?.windowId ?? session.recordingWindowId;
  if (!windowId) {
    return { ok: false, error: 'Missing windowId' };
  }

  let frameDataUrl;
  try {
    frameDataUrl = await chrome.tabs.captureVisibleTab(windowId, { format: 'png' });
  } catch (err) {
    return { ok: false, error: err?.message || 'captureVisibleTab failed' };
  }

  const sensitiveRectsNorm = detectSensitiveRegions({
    textBoxes: payload.textBoxes || [],
    targetRectNorm: payload.targetRectNorm?.rect,
    isSecureField: Boolean(payload.semantics?.isSecureField),
    secureFieldRectsNorm: payload.secureFieldRectsNorm || [],
  });

  const nextIndex = steps.length + 1;
  const step = {
    stepId: `step_${Date.now().toString(36)}_${nextIndex}`,
    index: nextIndex,
    timestampMs: payload.timestampMs || Date.now(),
    gesture: payload.gesture || 'click',
    modifiers: Array.isArray(payload.modifiers) ? payload.modifiers : [],
    frameDataUrl,
    frameSizePx: payload.frameSizePx || { width: 2560, height: 1600 },
    scaleFactor: payload.scaleFactor || 2.0,
    windowContext: payload.windowContext || {
      appName: 'Web App',
      url: sender?.tab?.url || '',
      windowTitle: sender?.tab?.title || '',
      windowBoundsNorm: { x: 0, y: 0, width: 1, height: 1 },
    },
    pointerNorm: payload.pointerNorm || { x: 0.5, y: 0.5 },
    targetRectNorm: payload.targetRectNorm || {
      rect: { x: 0.45, y: 0.45, width: 0.1, height: 0.05 },
      source: 'pointFallback',
    },
    siblingRectsNorm: Array.isArray(payload.siblingRectsNorm) ? payload.siblingRectsNorm : [],
    semantics: payload.semantics || { role: '', rawLabel: '', isSecureField: false },
    sensitiveRectsNorm,
    customTitle: null,
    customFocusNorm: null,
  };

  const nextSteps = [...steps, step];
  const nextMeta = {
    ...meta,
    documentTitle: meta.documentTitle || `${step.windowContext.appName || '网页'} 操作指南`,
    updatedAt: Date.now(),
  };
  await saveSteps(nextSteps, nextMeta);
  await setBadge(true, nextSteps.length);

  if (tabId !== session.recordingTabId || windowId !== session.recordingWindowId) {
    await saveSession({ ...session, recordingTabId: tabId, recordingWindowId: windowId });
  }

  return { ok: true, count: nextSteps.length };
}

async function handleStopAndOpenWorkbench() {
  const { session, steps } = await loadState();
  if (session.recordingTabId) {
    try {
      await chrome.tabs.sendMessage(session.recordingTabId, { type: 'HUD_STOP' });
    } catch {
      // Tab may have closed or navigated away
    }
  }
  await saveSession({ isRecording: false, recordingTabId: null, recordingWindowId: null });
  await setBadge(false, 0);
  await openWorkbenchTab({ demo: steps.length === 0 });
  return { ok: true, stepCount: steps.length };
}

// Re-inject HUD seamlessly when the recorded tab navigates to another page inside a SaaS app
chrome.tabs.onUpdated.addListener(async (tabId, changeInfo, tab) => {
  if (changeInfo.status !== 'complete') return;
  const { session, steps } = await loadState();
  if (!session.isRecording || session.recordingTabId !== tabId) return;
  if (!isCapturableUrl(tab?.url)) return;
  try {
    const parsed = new URL(tab.url);
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return;
    const originPattern = `${parsed.origin}/*`;
    const granted = await chrome.permissions.contains({ origins: [originPattern] });
    if (!granted) {
      // Gracefully skip re-injection when optional origin permission has not been granted
      return;
    }
    await injectAndShowHud(tabId, steps.length);
  } catch {
    // Ignore transient navigation injection failures
  }
});

chrome.tabs.onRemoved.addListener(async (tabId) => {
  const { session, steps } = await loadState();
  if (!session.isRecording || session.recordingTabId !== tabId) return;
  await saveSession({ isRecording: false, recordingTabId: null, recordingWindowId: null });
  await setBadge(false, 0);
  if (steps.length > 0) {
    await openWorkbenchTab({ demo: false });
  }
});

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (!msg || !msg.type) return;

  (async () => {
    switch (msg.type) {
      case 'GET_STATUS': {
        const { session, steps } = await loadState();
        sendResponse({
          ok: true,
          isRecording: session.isRecording,
          recordingTabId: session.recordingTabId,
          stepCount: steps.length,
        });
        break;
      }
      case 'START_RECORDING': {
        sendResponse(await handleStartRecording());
        break;
      }
      case 'CAPTURE_STEP': {
        sendResponse(await handleCaptureStep(msg.payload || {}, sender));
        break;
      }
      case 'STOP_AND_OPEN_WORKBENCH': {
        sendResponse(await handleStopAndOpenWorkbench());
        break;
      }
      case 'OPEN_WORKBENCH': {
        await openWorkbenchTab({ demo: Boolean(msg.demo) });
        sendResponse({ ok: true });
        break;
      }
      default:
        sendResponse({ ok: false, error: `Unknown message type: ${msg.type}` });
    }
  })().catch((err) => {
    sendResponse({ ok: false, error: err?.message || String(err) });
  });

  return true; // keep message channel open for async response
});

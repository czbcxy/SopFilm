/**
 * Content script injected into the active tab while recording SOP Film steps.
 * - Captures pointerdown / mousedown in capture phase with devicePixelRatio normalization
 * - Resolves semantic interactive DOM element (button/a/input/[role=button]/...) & sibling DOMRects
 * - Detects password inputs & visible sensitive text bounding boxes locally
 * - Renders a non-focus-stealing bottom-right Shadow DOM capsule HUD ("已抓 N 帧 +1" & "出片")
 * - Auto-hides HUD before captureVisibleTab so HUD never leaks into screenshots
 */
(() => {
  if (window.__SOP_FILM_RECORDER__) {
    return;
  }

  const HUD_HOST_ID = 'sop-film-hud-host';
  const FAST_SENSITIVE_HINT = /(@|sk-[A-Za-z0-9_-]{6,}|gh[pous]_[A-Za-z0-9]{8,}|github_pat_|AKIA[0-9A-Z]{8,}|Bearer\s|eyJ[A-Za-z0-9_-]{6,}|\d{4}[\s\-]?\d{4}|\d{7,})/;
  const INTERACTIVE_SELECTOR = [
    'button',
    'a[href]',
    'input',
    'textarea',
    'select',
    'summary',
    '[role="button"]',
    '[role="link"]',
    '[role="tab"]',
    '[role="menuitem"]',
    '[role="menuitemcheckbox"]',
    '[role="menuitemradio"]',
    '[role="checkbox"]',
    '[role="radio"]',
    '[role="switch"]',
    '[role="option"]',
    '[role="combobox"]',
    '[role="textbox"]',
    '[role="searchbox"]',
    '[contenteditable="true"]',
  ].join(',');

  const state = {
    active: false,
    stepCount: 0,
    capturing: false,
    lastCaptureTs: 0,
    lastCaptureX: -1,
    lastCaptureY: -1,
    hudHost: null,
    hudCountEl: null,
    hudPlusEl: null,
    hudStatusEl: null,
    hideTimer: null,
  };

  function clamp01(v) {
    return v < 0 ? 0 : (v > 1 ? 1 : v);
  }

  function isHudNode(node) {
    if (!node) return false;
    if (node.id === HUD_HOST_ID) return true;
    if (node instanceof Element && node.closest && node.closest(`#${HUD_HOST_ID}`)) return true;
    const root = node.getRootNode ? node.getRootNode() : null;
    if (root && root.host && root.host.id === HUD_HOST_ID) return true;
    return false;
  }

  function deepElementFromPoint(x, y) {
    let el = document.elementFromPoint(x, y);
    let guard = 0;
    while (el && el.shadowRoot && guard < 6) {
      if (el.id === HUD_HOST_ID) return el;
      const inner = el.shadowRoot.elementFromPoint(x, y);
      if (!inner || inner === el) break;
      el = inner;
      guard += 1;
    }
    return el;
  }

  function isReasonableTargetRect(rect, vw, vh) {
    if (!rect || rect.width < 6 || rect.height < 6) return false;
    if (rect.width > vw * 0.78 && rect.height > vh * 0.68) return false;
    if (rect.right <= 0 || rect.bottom <= 0 || rect.left >= vw || rect.top >= vh) return false;
    return true;
  }

  function findSemanticTarget(startEl, vw, vh) {
    let cur = startEl;
    let fallbackClickable = null;
    let depth = 0;

    while (cur && cur !== document.body && cur !== document.documentElement && depth < 8) {
      if (cur.nodeType !== Node.ELEMENT_NODE) {
        cur = cur.parentElement;
        depth += 1;
        continue;
      }
      const rect = cur.getBoundingClientRect();
      if (isReasonableTargetRect(rect, vw, vh)) {
        if (cur.matches && cur.matches(INTERACTIVE_SELECTOR)) {
          return cur;
        }
        if (cur.tagName === 'LABEL' && cur.control) {
          return cur;
        }
        if (!fallbackClickable) {
          const style = window.getComputedStyle(cur);
          if (style.cursor === 'pointer' || cur.hasAttribute('tabindex') || cur.onclick) {
            fallbackClickable = cur;
          }
        }
      }
      cur = cur.parentElement;
      depth += 1;
    }

    if (fallbackClickable) return fallbackClickable;
    if (startEl && startEl.nodeType === Node.ELEMENT_NODE) {
      const r = startEl.getBoundingClientRect();
      if (isReasonableTargetRect(r, vw, vh)) return startEl;
    }
    return null;
  }

  function isPasswordElement(el) {
    if (!el || el.nodeType !== Node.ELEMENT_NODE) return false;
    if (el.tagName === 'INPUT') {
      const t = (el.getAttribute('type') || el.type || '').toLowerCase();
      if (t === 'password') return true;
      const ac = (el.getAttribute('autocomplete') || '').toLowerCase();
      if (ac.includes('password')) return true;
    }
    return false;
  }

  function extractRole(el) {
    if (!el) return '';
    const ariaRole = el.getAttribute('role');
    if (ariaRole) return ariaRole.toLowerCase();
    const tag = el.tagName.toLowerCase();
    if (tag === 'input') {
      const t = (el.getAttribute('type') || 'text').toLowerCase();
      if (t === 'button' || t === 'submit' || t === 'reset') return 'button';
      if (t === 'checkbox') return 'checkbox';
      if (t === 'radio') return 'radio';
      if (t === 'password') return 'password';
      if (t === 'search') return 'search';
      return 'input';
    }
    return tag;
  }

  function cleanSingleLine(text) {
    if (!text) return '';
    const lines = String(text)
      .split(/[\r\n]+/)
      .map((s) => s.replace(/\s+/g, ' ').trim())
      .filter(Boolean);
    if (!lines.length) return '';
    return lines[0].slice(0, 48);
  }

  function extractLabel(el, isSecure) {
    if (!el) return '';
    const ariaLabel = cleanSingleLine(el.getAttribute('aria-label'));
    if (ariaLabel) return ariaLabel;

    const labelledBy = el.getAttribute('aria-labelledby');
    if (labelledBy) {
      const ref = document.getElementById(labelledBy.split(/\s+/)[0]);
      const txt = cleanSingleLine(ref?.innerText || ref?.textContent);
      if (txt) return txt;
    }

    if (el.id) {
      try {
        const lbl = document.querySelector(`label[for="${CSS.escape(el.id)}"]`);
        const txt = cleanSingleLine(lbl?.innerText || lbl?.textContent);
        if (txt) return txt;
      } catch {
        // Ignore invalid CSS selector
      }
    }

    const parentLabel = el.closest ? el.closest('label') : null;
    if (parentLabel && parentLabel !== el) {
      const txt = cleanSingleLine(parentLabel.innerText);
      if (txt) return txt;
    }

    const placeholder = cleanSingleLine(el.getAttribute('placeholder'));
    if (placeholder) return placeholder;

    const title = cleanSingleLine(el.getAttribute('title'));
    if (title) return title;

    const alt = cleanSingleLine(el.getAttribute('alt'));
    if (alt) return alt;

    if (!isSecure) {
      const tag = el.tagName.toLowerCase();
      if (tag === 'input' && (el.type === 'button' || el.type === 'submit')) {
        const v = cleanSingleLine(el.value);
        if (v) return v;
      }
      const text = cleanSingleLine(el.innerText || el.textContent);
      if (text) return text;
    }

    const nameAttr = cleanSingleLine(el.getAttribute('name'));
    return nameAttr || '';
  }

  function toNormRect(rect, vw, vh) {
    const x1 = clamp01(rect.left / vw);
    const y1 = clamp01(rect.top / vh);
    const x2 = clamp01(rect.right / vw);
    const y2 = clamp01(rect.bottom / vh);
    return {
      x: x1,
      y: y1,
      width: Math.max(0, x2 - x1),
      height: Math.max(0, y2 - y1),
    };
  }

  function collectSiblingRects(targetEl, vw, vh) {
    if (!targetEl || !targetEl.parentElement) return [];
    let container = targetEl.parentElement;
    if (container.children.length <= 1 && container.parentElement && container.parentElement !== document.body) {
      container = container.parentElement;
    }

    const rects = [];
    const seen = new Set([targetEl]);
    const candidates = container.querySelectorAll(INTERACTIVE_SELECTOR);
    const list = candidates.length >= 2 ? candidates : container.children;

    for (const child of list) {
      if (rects.length >= 24) break;
      if (seen.has(child) || isHudNode(child)) continue;
      seen.add(child);
      if (child.contains(targetEl) || targetEl.contains(child)) continue;
      const r = child.getBoundingClientRect();
      if (r.width < 8 || r.height < 8) continue;
      if (r.width > vw * 0.65 || r.height > vh * 0.55) continue;
      if (r.right <= 0 || r.bottom <= 0 || r.left >= vw || r.top >= vh) continue;
      rects.push(toNormRect(r, vw, vh));
    }
    return rects;
  }

  function scanViewportPrivacy(vw, vh) {
    const secureFieldRectsNorm = [];
    const textBoxes = [];

    // 1. All visible password inputs
    const pwInputs = document.querySelectorAll('input[type="password"], input[autocomplete*="password"]');
    for (const inp of pwInputs) {
      if (isHudNode(inp)) continue;
      const r = inp.getBoundingClientRect();
      if (r.width >= 8 && r.height >= 8 && r.right > 0 && r.bottom > 0 && r.left < vw && r.top < vh) {
        secureFieldRectsNorm.push(toNormRect(r, vw, vh));
      }
    }

    // 2. Visible input / textarea values that might contain secrets / PII
    const inputs = document.querySelectorAll('input:not([type="password"]):not([type="hidden"]):not([type="checkbox"]):not([type="radio"]), textarea');
    for (const inp of inputs) {
      if (textBoxes.length >= 60) break;
      if (isHudNode(inp)) continue;
      const val = String(inp.value || '');
      if (val.length < 6 || !FAST_SENSITIVE_HINT.test(val)) continue;
      const r = inp.getBoundingClientRect();
      if (r.width >= 8 && r.height >= 8 && r.right > 0 && r.bottom > 0 && r.left < vw && r.top < vh) {
        textBoxes.push({ text: val.slice(0, 200), rectNorm: toNormRect(r, vw, vh) });
      }
    }

    // 3. Visible DOM text nodes containing sensitive hints
    try {
      const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
      let node;
      let visited = 0;
      const range = document.createRange();
      while ((node = walker.nextNode()) && visited < 700 && textBoxes.length < 80) {
        visited += 1;
        const txt = node.nodeValue;
        if (!txt || txt.length < 6 || !FAST_SENSITIVE_HINT.test(txt)) continue;
        const parent = node.parentElement;
        if (!parent || isHudNode(parent)) continue;
        const tag = parent.tagName;
        if (tag === 'SCRIPT' || tag === 'STYLE' || tag === 'NOSCRIPT') continue;
        range.selectNodeContents(node);
        const r = range.getBoundingClientRect();
        if (r.width >= 8 && r.height >= 8 && r.right > 0 && r.bottom > 0 && r.left < vw && r.top < vh) {
          textBoxes.push({ text: txt.trim().slice(0, 200), rectNorm: toNormRect(r, vw, vh) });
        }
      }
      range.detach?.();
    } catch {
      // Ignore DOM TreeWalker exceptions on exotic documents
    }

    return { secureFieldRectsNorm, textBoxes };
  }

  function collectModifiers(e) {
    const isMac = /mac/i.test(navigator.platform || navigator.userAgent || '');
    const mods = [];
    if (e.metaKey) mods.push(isMac ? '⌘' : 'Win');
    if (e.ctrlKey) mods.push(isMac ? '⌃' : 'Ctrl');
    if (e.altKey) mods.push(isMac ? '⌥' : 'Alt');
    if (e.shiftKey) mods.push(isMac ? '⇧' : 'Shift');
    return mods;
  }

  function extractSiteName() {
    try {
      const appMeta = document.querySelector('meta[property="og:site_name"], meta[name="application-name"]');
      const metaVal = appMeta?.getAttribute('content')?.trim();
      if (metaVal && metaVal.length <= 28) return metaVal;
      const host = window.location.hostname.replace(/^www\./, '');
      return host || 'Web App';
    } catch {
      return 'Web App';
    }
  }

  // ============================================================
  // Floating Non-Focus-Stealing Recording Capsule HUD (Shadow DOM)
  // ============================================================

  function ensureHud() {
    if (state.hudHost && document.documentElement.contains(state.hudHost)) {
      return;
    }

    const host = document.createElement('div');
    host.id = HUD_HOST_ID;
    host.setAttribute('data-sop-film-hud', 'true');
    host.style.cssText = [
      'position: fixed !important',
      'right: 20px !important',
      'bottom: 20px !important',
      'z-index: 2147483647 !important',
      'pointer-events: none !important',
      'user-select: none !important',
      'font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Microsoft YaHei", sans-serif !important',
    ].join(';');

    const shadow = host.attachShadow({ mode: 'open' });
    shadow.innerHTML = `
      <style>
        .pill {
          pointer-events: auto;
          display: inline-flex;
          align-items: center;
          gap: 10px;
          padding: 7px 9px 7px 14px;
          border-radius: 999px;
          background: rgba(11, 13, 17, 0.94);
          border: 1px solid rgba(255, 255, 255, 0.16);
          box-shadow: 0 14px 34px rgba(0, 0, 0, 0.48), inset 0 1px 0 rgba(255, 255, 255, 0.08);
          color: #F3F4F6;
          font-size: 12.5px;
          line-height: 1;
          backdrop-filter: blur(14px);
          -webkit-backdrop-filter: blur(14px);
        }
        .dot {
          width: 9px;
          height: 9px;
          border-radius: 50%;
          background: #EF4444;
          box-shadow: 0 0 0 3px rgba(239, 68, 68, 0.25);
          animation: sopPulse 1.4s ease-in-out infinite;
          flex-shrink: 0;
        }
        @keyframes sopPulse {
          0%, 100% { transform: scale(1); opacity: 1; }
          50% { transform: scale(1.18); opacity: 0.72; }
        }
        .count-wrap {
          display: inline-flex;
          align-items: center;
          gap: 6px;
          font-weight: 600;
          letter-spacing: 0.01em;
          white-space: nowrap;
        }
        .plus-one {
          display: inline-flex;
          align-items: center;
          justify-content: center;
          padding: 2px 6px;
          border-radius: 999px;
          background: rgba(245, 158, 11, 0.24);
          color: #FCD34D;
          font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
          font-size: 11px;
          font-weight: 700;
          opacity: 0;
          transform: translateY(3px) scale(0.9);
          transition: opacity 0.18s ease, transform 0.18s ease;
        }
        .plus-one.show {
          opacity: 1;
          transform: translateY(0) scale(1);
        }
        .stop-btn {
          appearance: none;
          border: none;
          border-radius: 999px;
          padding: 7px 13px;
          background: #F59E0B;
          color: #111319;
          font-size: 12.5px;
          font-weight: 700;
          cursor: pointer;
          transition: filter 0.12s ease, transform 0.12s ease;
          white-space: nowrap;
        }
        .stop-btn:hover {
          filter: brightness(1.08);
          transform: translateY(-0.5px);
        }
      </style>
      <div class="pill" part="pill">
        <span class="dot" aria-hidden="true"></span>
        <span class="count-wrap">
          <span id="sopCount">已抓 0 帧</span>
          <span id="sopPlus" class="plus-one">+1</span>
        </span>
        <button id="sopStopBtn" class="stop-btn" type="button" tabindex="-1">出片</button>
      </div>
    `;

    const stopBtn = shadow.getElementById('sopStopBtn');
    const preventFocus = (e) => {
      e.preventDefault();
      e.stopPropagation();
    };
    stopBtn.addEventListener('pointerdown', preventFocus);
    stopBtn.addEventListener('mousedown', preventFocus);
    stopBtn.addEventListener('click', (e) => {
      e.preventDefault();
      e.stopPropagation();
      chrome.runtime.sendMessage({ type: 'STOP_AND_OPEN_WORKBENCH' });
    });

    (document.documentElement || document.body).appendChild(host);
    state.hudHost = host;
    state.hudCountEl = shadow.getElementById('sopCount');
    state.hudPlusEl = shadow.getElementById('sopPlus');
  }

  function updateHudCount(count, flashPlus = false) {
    state.stepCount = count;
    if (state.hudCountEl) {
      state.hudCountEl.textContent = `已抓 ${count} 帧`;
    }
    if (flashPlus && state.hudPlusEl) {
      state.hudPlusEl.classList.add('show');
      setTimeout(() => state.hudPlusEl?.classList.remove('show'), 900);
    }
  }

  function hideHudForScreenshot() {
    if (!state.hudHost) return;
    state.hudHost.style.setProperty('visibility', 'hidden', 'important');
    state.hudHost.style.setProperty('opacity', '0', 'important');
    clearTimeout(state.hideTimer);
    state.hideTimer = setTimeout(restoreHudAfterScreenshot, 700);
  }

  function restoreHudAfterScreenshot() {
    clearTimeout(state.hideTimer);
    if (!state.hudHost || !state.active) return;
    state.hudHost.style.setProperty('visibility', 'visible', 'important');
    state.hudHost.style.setProperty('opacity', '1', 'important');
  }

  function removeHud() {
    clearTimeout(state.hideTimer);
    if (state.hudHost && state.hudHost.parentNode) {
      state.hudHost.parentNode.removeChild(state.hudHost);
    }
    state.hudHost = null;
    state.hudCountEl = null;
    state.hudPlusEl = null;
  }

  // ============================================================
  // Capture-Phase Click Listener
  // ============================================================

  function handlePointerOrMouseDown(e) {
    if (!state.active || state.capturing) return;
    if (!e.isTrusted) return;
    if (e.button !== 0 && e.button !== 2) return;
    if (isHudNode(e.target)) return;

    const now = Date.now();
    // Deduplicate pointerdown + mousedown fired for the same click
    if (now - state.lastCaptureTs < 140 && Math.hypot(e.clientX - state.lastCaptureX, e.clientY - state.lastCaptureY) < 8) {
      return;
    }
    state.lastCaptureTs = now;
    state.lastCaptureX = e.clientX;
    state.lastCaptureY = e.clientY;

    const vw = Math.max(window.innerWidth, 1);
    const vh = Math.max(window.innerHeight, 1);
    const dpr = Math.max(window.devicePixelRatio || 1, 1);

    const hitEl = deepElementFromPoint(e.clientX, e.clientY);
    if (isHudNode(hitEl)) return;

    const targetEl = findSemanticTarget(hitEl, vw, vh);
    const isSecure = isPasswordElement(targetEl) || isPasswordElement(hitEl);
    const role = extractRole(targetEl || hitEl);
    const rawLabel = extractLabel(targetEl || hitEl, isSecure);

    let targetRectNorm;
    if (targetEl) {
      targetRectNorm = { rect: toNormRect(targetEl.getBoundingClientRect(), vw, vh), source: 'dom' };
    } else {
      const fw = 88;
      const fh = 36;
      targetRectNorm = {
        rect: toNormRect(
          { left: e.clientX - fw * 0.5, top: e.clientY - fh * 0.5, right: e.clientX + fw * 0.5, bottom: e.clientY + fh * 0.5 },
          vw,
          vh
        ),
        source: 'pointFallback',
      };
    }

    const siblingRectsNorm = collectSiblingRects(targetEl, vw, vh);
    const { secureFieldRectsNorm, textBoxes } = scanViewportPrivacy(vw, vh);

    const gesture = e.button === 2 ? 'rightClick' : (e.detail >= 2 ? 'doubleClick' : 'click');
    const modifiers = collectModifiers(e);

    const payload = {
      timestampMs: now,
      gesture,
      modifiers,
      scaleFactor: dpr,
      viewportCss: { width: vw, height: vh },
      frameSizePx: { width: Math.round(vw * dpr), height: Math.round(vh * dpr) },
      windowContext: {
        appName: extractSiteName(),
        url: window.location.href,
        windowTitle: document.title || extractSiteName(),
        windowBoundsNorm: { x: 0, y: 0, width: 1, height: 1 },
      },
      pointerNorm: { x: clamp01(e.clientX / vw), y: clamp01(e.clientY / vh) },
      targetRectNorm,
      siblingRectsNorm,
      semantics: { role, rawLabel, isSecureField: isSecure },
      secureFieldRectsNorm,
      textBoxes,
    };

    // Immediately hide our HUD before captureVisibleTab so HUD never enters the film frame
    state.capturing = true;
    hideHudForScreenshot();

    requestAnimationFrame(() => {
      chrome.runtime.sendMessage({ type: 'CAPTURE_STEP', payload }, (resp) => {
        state.capturing = false;
        restoreHudAfterScreenshot();
        if (chrome.runtime.lastError) return;
        if (resp && resp.ok && typeof resp.count === 'number') {
          updateHudCount(resp.count, true);
        }
      });
    });
  }

  function startRecordingUI(count = 0) {
    state.active = true;
    ensureHud();
    updateHudCount(count, false);
    restoreHudAfterScreenshot();
  }

  function stopRecordingUI() {
    state.active = false;
    state.capturing = false;
    removeHud();
  }

  window.addEventListener('pointerdown', handlePointerOrMouseDown, { capture: true, passive: true });
  window.addEventListener('mousedown', handlePointerOrMouseDown, { capture: true, passive: true });

  chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
    if (!msg || !msg.type) return;
    if (msg.type === 'HUD_START') {
      startRecordingUI(msg.count || 0);
      sendResponse({ ok: true });
    } else if (msg.type === 'HUD_STOP') {
      stopRecordingUI();
      sendResponse({ ok: true });
    } else if (msg.type === 'HUD_UPDATE_COUNT') {
      updateHudCount(msg.count || 0, Boolean(msg.flash));
      sendResponse({ ok: true });
    }
  });

  window.__SOP_FILM_RECORDER__ = { startRecordingUI, stopRecordingUI };
})();

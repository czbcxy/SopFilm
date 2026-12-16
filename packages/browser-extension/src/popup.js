/**
 * Minimal popup controller for 点哪生哪 · SOP 胶片.
 */
(() => {
  const statusPill = document.getElementById('statusPill');
  const statusText = document.getElementById('statusText');
  const primaryBtn = document.getElementById('primaryBtn');
  const workbenchBtn = document.getElementById('workbenchBtn');
  const errorBox = document.getElementById('errorBox');

  let isRecording = false;
  let stepCount = 0;

  function showError(msg) {
    if (!msg) {
      errorBox.textContent = '';
      errorBox.classList.remove('show');
      return;
    }
    errorBox.textContent = msg;
    errorBox.classList.add('show');
  }

  function renderUI() {
    if (isRecording) {
      statusPill.classList.add('recording');
      statusText.textContent = `已抓 ${stepCount} 帧`;
      primaryBtn.className = 'btn btn-danger';
      primaryBtn.textContent = stepCount > 0 ? `停止并出片（${stepCount} 帧）` : '停止录制并打开工作台';
    } else {
      statusPill.classList.remove('recording');
      statusText.textContent = stepCount > 0 ? `上次 ${stepCount} 帧` : '待命';
      primaryBtn.className = 'btn btn-primary';
      primaryBtn.textContent = '开始录制当前网页';
    }
  }

  async function refreshStatus() {
    try {
      const resp = await chrome.runtime.sendMessage({ type: 'GET_STATUS' });
      if (resp && resp.ok) {
        isRecording = Boolean(resp.isRecording);
        stepCount = Number(resp.stepCount) || 0;
        renderUI();
      }
    } catch {
      renderUI();
    }
  }

  async function ensureSiteOriginPermission() {
    try {
      const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
      if (!tab?.url) return;
      const parsed = new URL(tab.url);
      if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return;
      const originPattern = `${parsed.origin}/*`;
      const hasPermission = await chrome.permissions.contains({ origins: [originPattern] });
      if (!hasPermission) {
        await chrome.permissions.request({ origins: [originPattern] });
      }
    } catch {
      // Even if user denies optional cross-page permission, activeTab still supports single-page recording
    }
  }

  primaryBtn.addEventListener('click', async () => {
    showError('');
    primaryBtn.disabled = true;
    try {
      if (isRecording) {
        const resp = await chrome.runtime.sendMessage({ type: 'STOP_AND_OPEN_WORKBENCH' });
        if (resp && resp.ok) {
          window.close();
          return;
        }
        showError(resp?.error || '停止录制失败，请重试。');
      } else {
        await ensureSiteOriginPermission();
        const resp = await chrome.runtime.sendMessage({ type: 'START_RECORDING' });
        if (resp && resp.ok) {
          window.close();
          return;
        }
        showError(resp?.error || '无法启动录制，请切换到普通网页标签页重试。');
      }
    } catch (err) {
      showError(err?.message || '扩展通信异常，请重新加载扩展。');
    } finally {
      primaryBtn.disabled = false;
      await refreshStatus();
    }
  });

  workbenchBtn.addEventListener('click', async () => {
    showError('');
    try {
      await chrome.runtime.sendMessage({ type: 'OPEN_WORKBENCH', demo: stepCount === 0 });
      window.close();
    } catch (err) {
      showError(err?.message || '打开工作台失败。');
    }
  });

  refreshStatus();
})();

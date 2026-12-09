import test from 'node:test';
import assert from 'node:assert/strict';

import {
  escapeHTML,
  makeRect,
  serializeSafeEmbeddedJSON,
} from '../src/framing-core.js';
import {
  buildInteractiveHTML,
  FILM_THEMES,
  getCardSizePt,
  getExpectedStripSizePx,
  THEME_ORDER,
} from '../src/film-renderer.js';

function makeSampleStep(overrides = {}) {
  return {
    stepId: 's1',
    index: 1,
    timestampMs: 1700000000000,
    gesture: 'click',
    modifiers: ['Ctrl', 'S'],
    frameSizePx: { width: 2560, height: 1600 },
    scaleFactor: 2.0,
    windowContext: {
      appName: 'CloudSail',
      windowTitle: 'Settings',
      windowBoundsNorm: makeRect(0, 0, 1, 1),
    },
    pointerNorm: { x: 0.5, y: 0.5 },
    targetRectNorm: { rect: makeRect(0.45, 0.46, 0.1, 0.05), source: 'dom' },
    siblingRectsNorm: [],
    semantics: { role: 'button', rawLabel: '保存配置', isSecureField: false },
    sensitiveRectsNorm: [
      { id: 'r1', rect: makeRect(0.1, 0.1, 0.2, 0.04), kind: 'apiKey', matchedPreview: 'sk-•••99', enabled: true },
    ],
    customTitle: null,
    ...overrides,
  };
}

test('serializeSafeEmbeddedJSON escapes <, >, U+2028, and U+2029 to prevent script breakout XSS', () => {
  const malicious = {
    title: '</script><script>alert("xss")</script><!--',
    note: 'line\u2028sep\u2029end',
  };
  const serialized = serializeSafeEmbeddedJSON(malicious);

  assert.equal(serialized.includes('<'), false, 'Serialized JSON must not contain raw "<"');
  assert.equal(serialized.includes('>'), false, 'Serialized JSON must not contain raw ">"');
  assert.equal(serialized.includes('</script>'), false);
  assert.ok(serialized.includes('\\u003c/script\\u003e'));
  assert.equal(serialized.includes('\u2028'), false);
  assert.equal(serialized.includes('\u2029'), false);

  // Must still parse back to the exact original object
  assert.deepEqual(JSON.parse(serialized), malicious);
});

test('escapeHTML escapes all dangerous HTML characters', () => {
  assert.equal(
    escapeHTML(`<img src=x onerror="alert('1')">&`),
    '&lt;img src=x onerror=&quot;alert(&#39;1&#39;)&quot;&gt;&amp;'
  );
});

test('buildInteractiveHTML outputs zero external links and safely escapes untrusted XSS payloads', () => {
  const xssTitle = '生产发布 </script><script>alert(1)</script> 指南';
  const xssLabel = '"><img src=x onerror=alert(2)>保存';
  const steps = [makeSampleStep({ semantics: { role: 'button', rawLabel: xssLabel, isSecureField: false } })];

  const html = buildInteractiveHTML({
    steps,
    renderedFrames: [
      {
        frameDataURI: 'data:image/png;base64,iVBORw0KGgo=',
        contextThumbDataURI: 'data:image/jpeg;base64,/9j/4AAQ',
      },
    ],
    documentTitle: xssTitle,
    options: { theme: 'darkroomSilver', aspectRatio: '16:10' },
  });

  // 1. Strictly zero external http:// or https:// links
  assert.equal(/https?:\/\//i.test(html), false, 'Exported interactive HTML must contain zero external HTTP(S) URLs');

  // 2. Embedded JSON block must never contain unescaped < or </script>
  const match = html.match(/<script id="sop-film-data" type="application\/json">([\s\S]*?)<\/script>/);
  assert.ok(match, 'Should contain sop-film-data JSON script element');
  const rawJsonBlock = match[1];
  assert.equal(rawJsonBlock.includes('<'), false, 'Embedded JSON block must escape every "<" as \\u003c');
  assert.equal(rawJsonBlock.includes('</script>'), false);

  const parsed = JSON.parse(rawJsonBlock);
  assert.equal(parsed.length, 1);
  assert.equal(parsed[0].sensitiveCount, 1);
  assert.ok(parsed[0].title.includes(xssLabel.slice(0, 20)));

  // 3. Title in <title> and <h1> must be HTML-escaped
  assert.equal(html.includes('<script>alert(1)</script>'), false);
  assert.ok(html.includes('&lt;/script&gt;&lt;script&gt;alert(1)&lt;/script&gt;'));
});

test('All 4 studio film themes are defined and emit valid theme CSS tokens', () => {
  assert.deepEqual(THEME_ORDER, ['darkroomSilver', 'fujiWarmWhite', 'auroraStudio', 'minimalDocWhite']);
  const expectedNames = ['暗房银盐', '富士暖白', '极光工作室', '极简文档白'];
  const actualNames = THEME_ORDER.map((id) => FILM_THEMES[id].name);
  assert.deepEqual(actualNames, expectedNames);

  for (const themeId of THEME_ORDER) {
    const html = buildInteractiveHTML({
      steps: [makeSampleStep()],
      renderedFrames: [{ frameDataURI: 'data:image/png;base64,AA==' }],
      options: { theme: themeId, aspectRatio: '16:10' },
    });
    assert.ok(html.includes(`--accent: ${FILM_THEMES[themeId].accent};`));
    assert.ok(html.includes(`--bg-top: ${FILM_THEMES[themeId].backgroundTop};`));
  }
});

test('Card and long-strip @2x pixel dimension math matches desktop specification', () => {
  const card16x10 = getCardSizePt({ aspectRatio: '16:10' });
  assert.deepEqual(card16x10, { width: 792, height: 602 });

  const card4x3 = getCardSizePt({ aspectRatio: '4:3' });
  assert.deepEqual(card4x3, { width: 792, height: 692 });

  // 4 steps at @2x: width = 792*2 = 1584; height = (112 + 4*602 + 3*12 + 56)*2 = 2612*2 = 5224
  assert.deepEqual(getExpectedStripSizePx(4, { aspectRatio: '16:10', scale: 2 }), {
    width: 1584,
    height: 5224,
  });
  assert.deepEqual(getExpectedStripSizePx(0), { width: 0, height: 0 });
});

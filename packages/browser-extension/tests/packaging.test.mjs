import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const EXT_DIR = path.resolve(__dirname, '..');
const REPO_ROOT = path.resolve(EXT_DIR, '..', '..');

function readPngDimensions(filePath) {
  const buf = fs.readFileSync(filePath);
  const pngSig = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  assert.ok(buf.subarray(0, 8).equals(pngSig), `${path.basename(filePath)} must have valid PNG signature`);
  assert.equal(buf.subarray(12, 16).toString('ascii'), 'IHDR');
  return {
    width: buf.readUInt32BE(16),
    height: buf.readUInt32BE(20),
  };
}

test('manifest.json conforms to Chrome/Edge Manifest V3 specification and permissions', () => {
  const manifestPath = path.join(EXT_DIR, 'manifest.json');
  const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));

  assert.equal(manifest.manifest_version, 3);
  assert.ok(manifest.name && manifest.version);
  assert.equal(manifest.background?.service_worker, 'src/background.js');
  assert.equal(manifest.background?.type, 'module');
  assert.equal(manifest.action?.default_popup, 'src/popup.html');

  for (const perm of ['activeTab', 'scripting', 'storage', 'unlimitedStorage']) {
    assert.ok(manifest.permissions.includes(perm), `Missing MV3 permission: ${perm}`);
  }
  assert.equal(manifest.host_permissions, undefined, 'host_permissions must not be declared statically');
  assert.ok(
    Array.isArray(manifest.optional_host_permissions) && manifest.optional_host_permissions.length > 0,
    'optional_host_permissions must declare on-demand origins'
  );

  for (const size of ['16', '48', '128']) {
    assert.equal(manifest.icons?.[size], `icons/icon${size}.png`);
    assert.equal(manifest.action?.default_icon?.[size], `icons/icon${size}.png`);
  }
});

test('Generated PNG icons exist with exact 16x16, 48x48, and 128x128 dimensions', () => {
  for (const size of [16, 48, 128]) {
    const iconPath = path.join(EXT_DIR, 'icons', `icon${size}.png`);
    assert.ok(fs.existsSync(iconPath), `Missing icon file: ${iconPath}`);
    const dims = readPngDimensions(iconPath);
    assert.deepEqual(dims, { width: size, height: size });
  }
});

test('All required extension source files, HTML pages, README, and build script exist with valid JS syntax', () => {
  const jsFiles = [
    'src/framing-core.js',
    'src/film-renderer.js',
    'src/content.js',
    'src/background.js',
    'src/popup.js',
    'src/workbench.js',
  ];
  for (const rel of jsFiles) {
    const abs = path.join(EXT_DIR, rel);
    assert.ok(fs.existsSync(abs), `Missing JS file: ${rel}`);
    // Validate JS syntax via node --check
    execFileSync(process.execPath, ['--check', abs], { stdio: 'pipe' });
  }

  for (const rel of ['src/popup.html', 'src/workbench.html', 'README.md']) {
    const abs = path.join(EXT_DIR, rel);
    assert.ok(fs.existsSync(abs), `Missing file: ${rel}`);
  }

  // Ensure popup.html & workbench.html have no inline <script> blocks (MV3 CSP strictness)
  for (const htmlRel of ['src/popup.html', 'src/workbench.html']) {
    const html = fs.readFileSync(path.join(EXT_DIR, htmlRel), 'utf8');
    const inlineScripts = [...html.matchAll(/<script(?![^>]*\bsrc=)[^>]*>([\s\S]*?)<\/script>/gi)];
    assert.equal(inlineScripts.length, 0, `${htmlRel} must not contain inline <script> tags under MV3 CSP`);
  }

  const buildScript = path.join(REPO_ROOT, 'scripts', 'build-extension.sh');
  assert.ok(fs.existsSync(buildScript), 'Missing scripts/build-extension.sh');
});

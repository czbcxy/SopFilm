#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXT_SRC="$ROOT_DIR/packages/browser-extension"
DIST_DIR="$ROOT_DIR/dist"
OUT_DIR="$DIST_DIR/sop-film-chrome-extension"
OUT_ZIP="$DIST_DIR/sop-film-chrome-extension.zip"

echo "==> [1/4] Generating / verifying PNG icons (16, 48, 128)..."
node "$EXT_SRC/scripts/generate-icons.mjs"

echo "==> [2/4] Validating manifest.json and required runtime assets..."
node -e '
const fs = require("node:fs");
const path = require("node:path");
const extDir = process.argv[1];
const manifestPath = path.join(extDir, "manifest.json");
const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));

if (manifest.manifest_version !== 3) {
  throw new Error("manifest_version must be 3");
}
const requiredPerms = ["activeTab", "scripting", "storage", "unlimitedStorage"];
for (const perm of requiredPerms) {
  if (!Array.isArray(manifest.permissions) || !manifest.permissions.includes(perm)) {
    throw new Error(`Missing required permission: ${perm}`);
  }
}
const requiredFiles = [
  "manifest.json",
  manifest.background?.service_worker,
  manifest.action?.default_popup,
  "src/content.js",
  "src/framing-core.js",
  "src/film-renderer.js",
  "src/popup.js",
  "src/workbench.html",
  "src/workbench.js",
  ...Object.values(manifest.icons || {}),
  ...Object.values(manifest.action?.default_icon || {}),
].filter(Boolean);

for (const rel of new Set(requiredFiles)) {
  const abs = path.join(extDir, rel);
  if (!fs.existsSync(abs)) {
    throw new Error(`Missing referenced file: ${rel}`);
  }
}
console.log(`Validated manifest v${manifest.version} and ${new Set(requiredFiles).size} required runtime files.`);
' "$EXT_SRC"

echo "==> [3/4] Assembling unpacked Chrome/Edge extension at $OUT_DIR..."
rm -rf "$OUT_DIR" "$OUT_ZIP"
mkdir -p "$OUT_DIR/icons" "$OUT_DIR/src"

cp "$EXT_SRC/manifest.json" "$OUT_DIR/manifest.json"
cp "$EXT_SRC/icons/icon16.png" "$EXT_SRC/icons/icon48.png" "$EXT_SRC/icons/icon128.png" "$OUT_DIR/icons/"
cp \
  "$EXT_SRC/src/framing-core.js" \
  "$EXT_SRC/src/film-renderer.js" \
  "$EXT_SRC/src/content.js" \
  "$EXT_SRC/src/background.js" \
  "$EXT_SRC/src/popup.html" \
  "$EXT_SRC/src/popup.js" \
  "$EXT_SRC/src/workbench.html" \
  "$EXT_SRC/src/workbench.js" \
  "$OUT_DIR/src/"

echo "==> [4/4] Packaging zip archive at $OUT_ZIP..."
(
  cd "$OUT_DIR"
  zip -rq "$OUT_ZIP" manifest.json icons src
)

echo "==> Verifying zip archive integrity..."
unzip -tq "$OUT_ZIP"
unzip -l "$OUT_ZIP"

echo ""
echo "✅ Successfully built Chrome / Edge MV3 extension:"
echo "   Unpacked dir : $OUT_DIR"
echo "   Zip package  : $OUT_ZIP"

#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="SopFilm"
EXECUTABLE_NAME="SopFilmApp"
BUNDLE_ID="com.sopfilm.app"
VERSION="0.1.0"
BUILD_NUMBER="1"

DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "==> Building ${EXECUTABLE_NAME} (release)..."
swift build -c release --product "$EXECUTABLE_NAME"

BIN_DIR="$(swift build -c release --show-bin-path)"
BIN_PATH="$BIN_DIR/$EXECUTABLE_NAME"

if [[ ! -f "$BIN_PATH" ]]; then
  echo "ERROR: Release binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Assembling ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

ICON_SOURCE="$ROOT_DIR/Resources/AppIcon.icns"
if [[ ! -f "$ICON_SOURCE" ]]; then
  echo "==> AppIcon.icns not found at $ICON_SOURCE; generating..."
  "$ROOT_DIR/scripts/generate-icon.sh" "$ICON_SOURCE"
fi
cp "$ICON_SOURCE" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>点哪生哪 SOP 胶片</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.productivity</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>SopFilm 需要屏幕录制权限以在您点击的瞬间捕获高清操作画面，所有画面均在本地处理。</string>
    <key>NSAccessibilityUsageDescription</key>
    <string>SopFilm 需要辅助功能权限以只读方式感知点击事件并精准识别控件边界，实现智能局部特写构图。</string>
</dict>
</plist>
EOF

echo "==> Validating Info.plist..."
plutil -lint "$CONTENTS_DIR/Info.plist"

SIGN_ID="${SIGN_IDENTITY:-}"
if [[ -z "$SIGN_ID" ]]; then
  AVAILABLE_CERTS="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  if echo "$AVAILABLE_CERTS" | grep -qE "Developer ID Application|Apple Development"; then
    echo "NOTE: Local signing certificate(s) detected via 'security find-identity -v -p codesigning'."
    echo "      Using ad-hoc signing by default; set SIGN_IDENTITY=\"<cert name>\" to sign with a local certificate for stable TCC permissions."
  fi
  SIGN_ID="-"
fi

echo "==> Code signing ${APP_BUNDLE} (identity: ${SIGN_ID})..."
codesign --force --deep --sign "$SIGN_ID" "$APP_BUNDLE"

echo "==> Verifying code signature & architecture..."
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
file "$MACOS_DIR/$APP_NAME"

echo "==> Successfully built: $APP_BUNDLE"

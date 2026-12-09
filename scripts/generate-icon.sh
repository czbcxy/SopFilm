#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

OUTPUT_ICNS="${1:-$ROOT_DIR/Resources/AppIcon.icns}"
PREVIEW_PNG="${2:-}"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/sopfilm-icon.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

MASTER_PNG="$TMP_DIR/AppIcon-1024.png"
ICONSET_DIR="$TMP_DIR/AppIcon.iconset"
DRIVER_SWIFT="$TMP_DIR/main.swift"
DRIVER_BIN="$TMP_DIR/render_icon"

mkdir -p "$(dirname "$OUTPUT_ICNS")" "$ICONSET_DIR"

cat > "$DRIVER_SWIFT" <<'EOF'
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: render_icon <output-png-path>\n", stderr)
    exit(1)
}
let outURL = URL(fileURLWithPath: CommandLine.arguments[1])
guard let image = AppIconRenderer.renderCGImage(pixelSize: 1024) else {
    fputs("ERROR: Failed to render 1024x1024 CGImage\n", stderr)
    exit(1)
}
guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fputs("ERROR: Failed to create PNG destination\n", stderr)
    exit(1)
}
CGImageDestinationAddImage(dest, image, nil)
guard CGImageDestinationFinalize(dest) else {
    fputs("ERROR: Failed to write PNG file\n", stderr)
    exit(1)
}
EOF

echo "==> Rendering 1024x1024 SopFilm master icon..."
swiftc -O \
  "$ROOT_DIR/Sources/SopFilmApp/AppIconRenderer.swift" \
  "$DRIVER_SWIFT" \
  -framework AppKit \
  -framework CoreGraphics \
  -framework ImageIO \
  -framework UniformTypeIdentifiers \
  -o "$DRIVER_BIN"

"$DRIVER_BIN" "$MASTER_PNG"

if [[ -n "$PREVIEW_PNG" ]]; then
  cp "$MASTER_PNG" "$PREVIEW_PNG"
fi

echo "==> Generating multi-resolution iconset via sips..."
sips -z 16 16     "$MASTER_PNG" --out "$ICONSET_DIR/icon_16x16.png"      >/dev/null
sips -z 32 32     "$MASTER_PNG" --out "$ICONSET_DIR/icon_16x16@2x.png"   >/dev/null
sips -z 32 32     "$MASTER_PNG" --out "$ICONSET_DIR/icon_32x32.png"      >/dev/null
sips -z 64 64     "$MASTER_PNG" --out "$ICONSET_DIR/icon_32x32@2x.png"   >/dev/null
sips -z 128 128   "$MASTER_PNG" --out "$ICONSET_DIR/icon_128x128.png"    >/dev/null
sips -z 256 256   "$MASTER_PNG" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
sips -z 256 256   "$MASTER_PNG" --out "$ICONSET_DIR/icon_256x256.png"    >/dev/null
sips -z 512 512   "$MASTER_PNG" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
sips -z 512 512   "$MASTER_PNG" --out "$ICONSET_DIR/icon_512x512.png"    >/dev/null
cp "$MASTER_PNG"                      "$ICONSET_DIR/icon_512x512@2x.png"

echo "==> Packing ${OUTPUT_ICNS} via iconutil..."
iconutil -c icns "$ICONSET_DIR" -o "$OUTPUT_ICNS"

ls -lh "$OUTPUT_ICNS"
echo "==> Done: ${OUTPUT_ICNS}"

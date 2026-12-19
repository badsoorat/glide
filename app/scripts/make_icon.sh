#!/usr/bin/env bash
# Build Glide's AppIcon.icns from app/Resources/AppIcon.svg.
# Renders the SVG at 1024 px with headless Google Chrome (no window opens),
# scales it to every macOS icon size with sips, then packs it with iconutil.
# Usage: app/scripts/make_icon.sh [output.icns]
set -euo pipefail
cd "$(dirname "$0")/.."
SVG="$PWD/Resources/AppIcon.svg"
OUT="${1:-Resources/AppIcon.icns}"
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
ICONSET="$TMP/AppIcon.iconset"
mkdir -p "$ICONSET"

"$CHROME" --headless=new --user-data-dir="$TMP/profile" --hide-scrollbars \
  --default-background-color=00000000 --window-size=1024,1024 \
  --screenshot="$TMP/1024.png" "file://$SVG" >/dev/null 2>&1

for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$TMP/1024.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$TMP/1024.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done

iconutil -c icns "$ICONSET" -o "$OUT"
echo "wrote $OUT"

#!/bin/bash
# Renders scripts/icon.swift into Resources/AppIcon.icns and assets/icon.png.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
swift scripts/icon.swift "$tmp/icon.png"
mkdir -p "$tmp/AppIcon.iconset" Resources assets
for s in 16 32 128 256 512; do
  sips -z $s $s "$tmp/icon.png" --out "$tmp/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$tmp/icon.png" --out "$tmp/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$tmp/AppIcon.iconset" -o Resources/AppIcon.icns
sips -z 256 256 "$tmp/icon.png" --out assets/icon.png >/dev/null
echo "Wrote Resources/AppIcon.icns and assets/icon.png"

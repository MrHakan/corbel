#!/bin/bash
# Corbel installer:  curl -fsSL https://raw.githubusercontent.com/MrHakan/corbel/main/install.sh | bash
set -euo pipefail
REPO="MrHakan/corbel"
DEST="${CORBEL_DEST:-/Applications}"
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
echo "→ Downloading the latest Corbel release…"
curl -fsSL "https://github.com/$REPO/releases/latest/download/Corbel.zip" -o "$tmp/Corbel.zip"
curl -fsSL "https://github.com/$REPO/releases/latest/download/Corbel.zip.sha256" -o "$tmp/Corbel.zip.sha256"
(cd "$tmp" && shasum -a 256 -c Corbel.zip.sha256 >/dev/null) || { echo "Checksum mismatch, nothing was installed." >&2; exit 1; }
ditto -x -k "$tmp/Corbel.zip" "$tmp"

osascript -e 'quit app id "io.github.mrhakan.corbel"' >/dev/null 2>&1 || true
rm -rf "$DEST/Corbel.app"
mv "$tmp/Corbel.app" "$DEST/Corbel.app"
xattr -dr com.apple.quarantine "$DEST/Corbel.app" 2>/dev/null || true
open -g "$DEST/Corbel.app"
echo "✓ Installed $DEST/Corbel.app. Move the pointer to the notch, or press ⌃⌥N."

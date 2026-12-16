#!/bin/bash
# Быстрая установка MyNotch одной командой:
#   curl -fsSL https://mynotch.vercel.app/install.sh | bash
set -euo pipefail
SITE_ZIP="${MYNOTCH_ZIP_URL:-https://mynotch.vercel.app/downloads/MyNotch.zip}"
FALLBACK_ZIP="https://github.com/LookForExcuses/mynotch/releases/latest/download/MyNotch.zip"
DEST="/Applications"
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

if [ "$(uname -m)" != "arm64" ]; then
  echo "MyNotch работает на Mac с процессорами Apple Silicon (M1, M2, M3, M4)."
  exit 1
fi

echo "→ Скачиваю MyNotch v0.5.0..."
if ! curl -fsSL "$SITE_ZIP" -o "$TMP/MyNotch.zip" 2>/dev/null; then
  curl -fsSL "$FALLBACK_ZIP" -o "$TMP/MyNotch.zip"
fi

ditto -x -k "$TMP/MyNotch.zip" "$TMP"
pkill -x MyNotch 2>/dev/null || true
rm -rf "$DEST/MyNotch.app"
mv "$TMP/MyNotch.app" "$DEST/"
xattr -dr com.apple.quarantine "$DEST/MyNotch.app" 2>/dev/null || true
open "$DEST/MyNotch.app"
echo "✓ Готово: $DEST/MyNotch.app запущен."
echo "  Наведите курсор на вырез экрана или нажмите Option+Command+N."

#!/bin/bash
# Установка MyNotch одной командой:
#   curl -fsSL https://raw.githubusercontent.com/LookForExcuses/mynotch/main/install.sh | bash
set -euo pipefail
REPO="LookForExcuses/mynotch"
DEST="/Applications"
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

if [ "$(uname -m)" != "arm64" ]; then echo "MyNotch собран для Mac на Apple Silicon (M1 и новее)."; exit 1; fi

echo "→ Скачиваю последнюю версию…"
curl -fsSL "https://github.com/$REPO/releases/latest/download/MyNotch.zip" -o "$TMP/MyNotch.zip"
ditto -x -k "$TMP/MyNotch.zip" "$TMP"
pkill -x MyNotch 2>/dev/null || true
rm -rf "$DEST/MyNotch.app"
mv "$TMP/MyNotch.app" "$DEST/"
xattr -dr com.apple.quarantine "$DEST/MyNotch.app" 2>/dev/null || true
open "$DEST/MyNotch.app"
echo "✓ Установлено в $DEST/MyNotch.app. Наведите курсор на вырез."
echo "  Автозапуск и подписки: правый клик по острову → Настройки."

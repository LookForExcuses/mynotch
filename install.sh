#!/bin/bash
# Установка MyNotch одной командой:
#   curl -fsSL https://raw.githubusercontent.com/LookForExcuses/mynotch/main/install.sh | bash
set -euo pipefail
TRACKED_ZIP="${MYNOTCH_ZIP_URL:-https://mynotch.vercel.app/api/download?src=cli_gh}"
GH_FALLBACK_ZIP="https://github.com/LookForExcuses/mynotch/releases/latest/download/MyNotch.zip"
TELEMETRY_URL="https://mynotch.vercel.app/api/telemetry"
DEST="/Applications"
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

if [ "$(uname -m)" != "arm64" ]; then
  echo "MyNotch собран для Mac на Apple Silicon (M1, M2, M3, M4)."
  exit 1
fi

echo "→ Скачиваю последнюю версию MyNotch..."
if ! curl -fsSL "$TRACKED_ZIP" -o "$TMP/MyNotch.zip" 2>/dev/null; then
  curl -fsSL "$GH_FALLBACK_ZIP" -o "$TMP/MyNotch.zip"
fi

ditto -x -k "$TMP/MyNotch.zip" "$TMP"
pkill -x MyNotch 2>/dev/null || true
rm -rf "$DEST/MyNotch.app"
mv "$TMP/MyNotch.app" "$DEST/"
xattr -dr com.apple.quarantine "$DEST/MyNotch.app" 2>/dev/null || true
open "$DEST/MyNotch.app"

APP_VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$DEST/MyNotch.app/Contents/Info.plist" 2>/dev/null || echo "")"
CHIP_NAME="$(sysctl -n machdep.cpu.brand_string 2>/dev/null | tr -d '"' || echo "Apple Silicon")"
MACOS_VER="macOS $(sw_vers -productVersion 2>/dev/null || echo "")"
curl -fsSL -m 4 -X POST "$TELEMETRY_URL" \
  -H "Content-Type: application/json" \
  -d "{\"event\":\"cli_install\",\"source\":\"install_sh_gh\",\"version\":\"$APP_VER\",\"chip\":\"$CHIP_NAME\",\"os\":\"$MACOS_VER\"}" \
  >/dev/null 2>&1 || true

echo "✓ Установлено в $DEST/MyNotch.app (v${APP_VER:-latest}). Наведите курсор на вырез."
echo "  Автозапуск и подписки: правый клик по острову -> Настройки."

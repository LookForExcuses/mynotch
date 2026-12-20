#!/bin/bash
# Быстрая установка MyNotch одной командой:
#   curl -fsSL https://mynotch.vercel.app/install.sh | bash
set -euo pipefail
TRACKED_ZIP="${MYNOTCH_ZIP_URL:-https://mynotch.vercel.app/api/download?src=cli}"
CDN_FALLBACK_ZIP="https://mynotch.vercel.app/downloads/MyNotch.zip"
GH_FALLBACK_ZIP="https://github.com/LookForExcuses/mynotch/releases/latest/download/MyNotch.zip"
TELEMETRY_URL="https://mynotch.vercel.app/api/telemetry"
DEST="/Applications"
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

if [ "$(uname -m)" != "arm64" ]; then
  echo "MyNotch работает на Mac с процессорами Apple Silicon (M1, M2, M3, M4)."
  exit 1
fi

echo "→ Скачиваю последнюю версию MyNotch..."
if ! curl -fsSL "$TRACKED_ZIP" -o "$TMP/MyNotch.zip" 2>/dev/null; then
  if ! curl -fsSL "$CDN_FALLBACK_ZIP" -o "$TMP/MyNotch.zip" 2>/dev/null; then
    curl -fsSL "$GH_FALLBACK_ZIP" -o "$TMP/MyNotch.zip"
  fi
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
  -d "{\"event\":\"cli_install\",\"source\":\"install_sh\",\"version\":\"$APP_VER\",\"chip\":\"$CHIP_NAME\",\"os\":\"$MACOS_VER\"}" \
  >/dev/null 2>&1 || true

echo "✓ Готово: $DEST/MyNotch.app (v${APP_VER:-latest}) запущен."
echo "  Наведите курсор на вырез экрана или нажмите Option+Command+N."

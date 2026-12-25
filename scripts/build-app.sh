#!/bin/bash
# Собирает MyNotch.app и MyNotch.zip в папке dist/. Нужны только Command Line Tools (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-1.2.0}"
swift build -c release --product MyNotch
APP="dist/MyNotch.app"
rm -rf dist && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp assets/AppIcon.icns "$APP/Contents/Resources/"
cp .build/release/MyNotch "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>MyNotch</string>
<key>CFBundleIdentifier</key><string>io.github.lookforexcuses.mynotch</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleExecutable</key><string>MyNotch</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>${VERSION}</string>
<key>CFBundleVersion</key><string>${VERSION}</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Показывать трек Spotify, Apple Music и VOX в острове</string>
<key>NSCalendarsUsageDescription</key><string>Синхронизировать ближайшие встречи из Календаря с островом</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Синхронизировать ближайшие встречи из Календаря с островом</string>
<key>NSAudioCaptureUsageDescription</key><string>Анализировать ритм системного звука для живого эквалайзера на острове (звук никуда не записывается и не передаётся)</string>
<key>NSMicrophoneUsageDescription</key><string>Определять паузы вашего голоса для умной прокрутки телесуфлёра под камерой (звук никуда не записывается и не передаётся)</string>
<key>NSCameraUsageDescription</key><string>Показывать быстрое зеркало с фронтальной камеры только при открытии панели зеркала или телесуфлёра в острове (видео не записывается)</string>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP"
(cd dist && ditto -c -k --keepParent MyNotch.app MyNotch.zip)
echo "Готово: dist/MyNotch.app, dist/MyNotch.zip"

#!/bin/bash
# Compile Souffleur et crée Souffleur.app dans ce dossier.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="Souffleur.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Souffleur "$APP/Contents/MacOS/Souffleur"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Souffleur</string>
  <key>CFBundleDisplayName</key><string>Souffleur</string>
  <key>CFBundleIdentifier</key><string>local.souffleur</string>
  <key>CFBundleExecutable</key><string>Souffleur</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Souffleur écoute votre voix pour faire défiler le texte quand vous parlez. Rien n'est enregistré.</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP"
echo "OK → $(pwd)/$APP"

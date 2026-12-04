#!/bin/sh
# Builds dist/Mac Motion.app
set -eu
cd "$(dirname "$0")/.."

swift build -c release

APP="dist/Mac Motion.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/MacMotion" "$APP/Contents/MacOS/MacMotion"

swift scripts/make-icon.swift .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Mac Motion</string>
  <key>CFBundleIdentifier</key><string>dev.ablt.macmotion</string>
  <key>CFBundleExecutable</key><string>MacMotion</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.3</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>NSHumanReadableCopyright</key><string>Built by hajorda</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

# Ad-hoc by default. A Developer ID identity also needs the hardened runtime to be notarized.
if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
else
  codesign --force --sign - "$APP"
fi
echo "Built $APP"

# `sh scripts/build-app.sh --install` also copies the app to /Applications (best for "Launch at login").
if [ "${1:-}" = "--install" ]; then
  rm -rf "/Applications/Mac Motion.app"
  cp -R "$APP" /Applications/
  echo "Installed /Applications/Mac Motion.app"
fi

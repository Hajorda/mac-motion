#!/bin/sh
# Builds dist/Mac-Motion.dmg, a disk image with a drag-to-Applications window.
#
# Without an Apple Developer ID the app is only ad-hoc signed, and macOS asks people to
# approve it on first launch. With one, set both of these to sign and notarize:
#   SIGN_IDENTITY="Developer ID Application: …"  NOTARY_PROFILE=<notarytool keychain profile>
set -eu
cd "$(dirname "$0")/.."

NAME="Mac Motion"
DMG="dist/Mac-Motion.dmg"
VOLUME="/Volumes/$NAME"

if [ -e "$VOLUME" ]; then
  echo "Eject \"$VOLUME\" first." >&2
  exit 1
fi

sh scripts/build-app.sh

NOTARIZE=""
if [ -n "${SIGN_IDENTITY:-}" ] && [ -n "${NOTARY_PROFILE:-}" ]; then NOTARIZE=1; fi

WORK="$(mktemp -d)"
DEVICE=""
cleanup() {
  [ -z "$DEVICE" ] || hdiutil detach "$DEVICE" -force -quiet || true
  rm -rf "$WORK"
}
trap cleanup EXIT

notarize() {
  xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait
}

# The app gets its own ticket, so it still opens offline after being copied out of the image.
if [ -n "$NOTARIZE" ]; then
  ditto -c -k --keepParent "dist/$NAME.app" "$WORK/app.zip"
  notarize "$WORK/app.zip"
  xcrun stapler staple "dist/$NAME.app"
fi

swift scripts/make-dmg-background.swift "$WORK/art" ${NOTARIZE:-unsigned}
mkdir -p "$WORK/root/.background"
cp -R "dist/$NAME.app" "$WORK/root/"
ln -s /Applications "$WORK/root/Applications"
tiffutil -cathidpicheck "$WORK/art/background.png" "$WORK/art/background@2x.png" \
  -out "$WORK/root/.background/background.tiff" >/dev/null

hdiutil create -quiet -srcfolder "$WORK/root" -volname "$NAME" -fs HFS+ -format UDRW "$WORK/rw.dmg"
DEVICE="$(hdiutil attach "$WORK/rw.dmg" -readwrite -noverify -noautoopen | awk '/^\/dev\// { print $1; exit }')"

# Finder arranges the window. macOS may ask once to let this terminal control Finder.
# The window is 28 points taller than the background to make room for the title bar.
if ! osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set bounds of container window to {200, 120, 840, 568}
    set options to icon view options of container window
    set arrangement of options to not arranged
    set icon size of options to 112
    set text size of options to 13
    set background picture of options to file ".background:background.tiff"
    set position of item "$NAME.app" of container window to {170, 200}
    set position of item "Applications" of container window to {470, 200}
    -- Only people who show hidden files see this folder; keep it off the artwork.
    try
      set position of item ".background" of container window to {800, 200}
    end try
    update without registering applications
    delay 1
    close
    -- Finder only saves the window size reliably after reopening and resizing it.
    open
    delay 1
    set bounds of container window to {200, 120, 830, 558}
    delay 1
    set bounds of container window to {200, 120, 840, 568}
    delay 2
    close
  end tell
end tell
APPLESCRIPT
then
  echo "Could not arrange the window; allow Finder control in Privacy & Security ▸ Automation." >&2
  exit 1
fi

sync
rm -rf "$VOLUME/.fseventsd"
hdiutil detach "$DEVICE" -quiet
DEVICE=""

rm -f "$DMG"
hdiutil convert -quiet "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$DMG"

if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
  if [ -n "$NOTARIZE" ]; then
    notarize "$DMG"
    xcrun stapler staple "$DMG"
  fi
fi

echo "Built $DMG"
shasum -a 256 "$DMG"

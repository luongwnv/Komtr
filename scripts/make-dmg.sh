#!/bin/zsh
set -e
cd "$(dirname "$0")/.."
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" build/Komtr.app/Contents/Info.plist)
NAME="Komtr"
DMG="build/$NAME-$VERSION.dmg"
STAGE=$(mktemp -d)
RW="$STAGE/rw.dmg"

mkdir -p "$STAGE/src/.background"
cp -R build/Komtr.app "$STAGE/src/"
ln -s /Applications "$STAGE/src/Applications"
tiffutil -cathidpicheck scripts/dmg/background.png scripts/dmg/background@2x.png -out "$STAGE/src/.background/background.tiff" >/dev/null

hdiutil create -quiet -srcfolder "$STAGE/src" -volname "$NAME" -fs HFS+ -format UDRW -size 40m "$RW"
DEV=$(hdiutil attach -readwrite -noverify -noautoopen "$RW" | awk '/Apple_HFS/ {print $1}')
MOUNT="/Volumes/$NAME"
sleep 1

osascript <<APPLESCRIPT || echo "Finder layout skipped"
tell application "Finder"
  tell disk "$NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    try
      set sidebar width of container window to 0
    end try
    set bounds of container window to {200, 120, 860, 520}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "Komtr.app" of container window to {170, 215}
    set position of item "Applications" of container window to {490, 215}
    update without registering applications
    delay 1
    set bounds of container window to {200, 120, 860, 520}
    delay 1
    close
  end tell
end tell
APPLESCRIPT

SetFile -a C "$MOUNT" 2>/dev/null || true
sync
hdiutil detach -quiet "$DEV"
rm -f "$DMG"
hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG"
rm -rf "$STAGE"
echo "Built $DMG"

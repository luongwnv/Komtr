#!/bin/zsh
set -e
cd "$(dirname "$0")/.."
CONFIG=${1:-release}
swift build -c $CONFIG
APP=build/Kompter.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp .build/$CONFIG/Kompter $APP/Contents/MacOS/Kompter
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns $APP/Contents/Resources/
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Kompter</string>
  <key>CFBundleDisplayName</key><string>Kompter</string>
  <key>CFBundleIdentifier</key><string>dev.lit.kompter</string>
  <key>CFBundleExecutable</key><string>Kompter</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSAppleEventsUsageDescription</key><string>Kompter asks Finder to move the apps you remove to the Trash.</string>
</dict>
</plist>
PLIST
codesign --force --deep --sign - $APP >/dev/null 2>&1 || true
echo "Built $APP"

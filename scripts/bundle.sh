#!/bin/zsh
set -e
setopt null_glob
cd "$(dirname "$0")/.."
CONFIG=${1:-release}
if [ "$CONFIG" = "release" ]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN=.build/apple/Products/Release/Komtr
else
  swift build -c $CONFIG
  BIN=.build/$CONFIG/Komtr
fi
APP=build/Komtr.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp $BIN $APP/Contents/MacOS/Komtr
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns $APP/Contents/Resources/
mkdir -p $APP/Contents/Resources/en.lproj
for d in Resources/*.lproj; do cp -R "$d" $APP/Contents/Resources/; done
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Komtr</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key>
  <array><string>en</string><string>vi</string><string>zh-Hans</string><string>zh-Hant</string><string>ja</string><string>ko</string><string>es</string><string>fr</string><string>de</string><string>pt-BR</string><string>ru</string></array>
  <key>CFBundleDisplayName</key><string>Komtr</string>
  <key>CFBundleIdentifier</key><string>dev.lit.komtr</string>
  <key>CFBundleExecutable</key><string>Komtr</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSAppleEventsUsageDescription</key><string>Komtr asks Finder to move the apps you remove to the Trash.</string>
</dict>
</plist>
PLIST
codesign --force --deep --sign - $APP >/dev/null 2>&1 || true
echo "Built $APP"

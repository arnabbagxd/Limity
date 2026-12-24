#!/bin/bash
# Builds the app into "build" inside this folder. Never installs anything.
set -euo pipefail
cd "$(dirname "$0")"
source ./env.sh
swift build --disable-sandbox -j 3 -c release --product Limits
binary="$(swift build --disable-sandbox -c release --show-bin-path)/Limits"

name="Limity" # Also appName in Shell.swift
version="2.2" # The only place it is set. build-dmg.sh reads it from the built app.
# PostHog's public key: it can only send events, not read them. Build with LIMITY_USAGE_KEY= to send nothing.
usage_key="${LIMITY_USAGE_KEY-phc_BY8KXHZoWfYOhTpiyCexS5gg1sdVAHhF7WysMNMM1Cz}"
app="build/$name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/$name"
# The linker writes the oldest supported macOS as the SDK version. macOS then draws the old look instead of glass,
# so record the SDK this was really built with.
sdk="$(xcrun --sdk "$SDKROOT" --show-sdk-version)"
xcrun vtool -set-build-version macos 14.0 "$sdk" -replace -output "$app/Contents/MacOS/$name" "$app/Contents/MacOS/$name"
cp ../LICENSE THIRD_PARTY.md "$app/Contents/Resources/"
cp -R Extension "$app/Contents/Resources/"
icon=""
if [ -f Assets/AppIcon.icns ]; then
    cp Assets/AppIcon.icns "$app/Contents/Resources/"
    icon="<key>CFBundleIconFile</key><string>AppIcon</string>"
fi
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.limity</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleDisplayName</key><string>$name</string>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>LimityUsageKey</key><string>$usage_key</string>
$icon
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --identifier local.limity "$app"
codesign --verify --strict --verbose=2 "$app"
echo "Built $PWD/$app"

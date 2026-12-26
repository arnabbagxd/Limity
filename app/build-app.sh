#!/bin/bash
# Builds the app into "build" inside this folder. Never installs anything.
#
#   ARCHS="arm64 x86_64"   Which Macs it runs on. Only this Mac's kind when unset. build-dmg.sh builds for both.
#   SIGN_IDENTITY="Developer ID Application: …"   Signs it for Apple's check. Unset, it only works without a warning on this Mac.
#   TEST_BUILD=4   Shows "3.0, test build 4" in Settings. Set by install-test.sh, never for a release.
set -euo pipefail
cd "$(dirname "$0")"
source ./env.sh
binaries=() jobs=()
for arch in ${ARCHS:-$(uname -m)}; do
    # Each kind has its own folder, so they can build at the same time.
    options=(--disable-sandbox -c release --arch "$arch" --scratch-path ".build/$arch")
    binaries+=("$(swift build "${options[@]}" --show-bin-path)/Limits")
    swift build "${options[@]}" -j 3 --product Limits & jobs+=($!)
done
for job in "${jobs[@]}"; do wait "$job"; done

name="Limity" # Also appName in Shell.swift
version="3.0.1" # The only place it is set. build-dmg.sh reads it from the built app.
# PostHog's public key: it can only send events, not read them. Build with LIMITY_USAGE_KEY= to send nothing.
usage_key="${LIMITY_USAGE_KEY-phc_BY8KXHZoWfYOhTpiyCexS5gg1sdVAHhF7WysMNMM1Cz}"
if [ -n "${TEST_BUILD:-}" ]; then usage_key=""; fi # Our own test builds don't count as people
app="build/$name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/$name"
# The linker writes the oldest supported macOS as the SDK version. macOS then draws the old look instead of glass,
# so record the SDK this was really built with.
sdk="$(xcrun --sdk "$SDKROOT" --show-sdk-version)"
# vtool can crash on the linker's own signature. The app is signed again below.
codesign --remove-signature "$app/Contents/MacOS/$name"
xcrun vtool -set-build-version macos 14.0 "$sdk" -replace -output "$app/Contents/MacOS/$name" "$app/Contents/MacOS/$name"
cp ../LICENSE THIRD_PARTY.md "$app/Contents/Resources/"
cp -R Extension "$app/Contents/Resources/"
test=""
if [ -n "${TEST_BUILD:-}" ]; then test="<key>LimityTestBuild</key><integer>$TEST_BUILD</integer>"; fi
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
<key>CFBundleVersion</key><string>${TEST_BUILD:-1}</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>LimityUsageKey</key><string>$usage_key</string>
$icon
$test
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
if [ -n "${SIGN_IDENTITY:-}" ]; then
    # Apple only checks apps with the hardened runtime and a timestamp.
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" --identifier local.limity "$app"
else
    codesign --force --sign - --identifier local.limity "$app"
fi
codesign --verify --strict --verbose=2 "$app"
echo "Built $PWD/$app"

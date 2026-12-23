#!/bin/bash
# Draws Assets/AppIcon.icns from AppIconArt. Run it again after changing the drawing.
set -euo pipefail
cd "$(dirname "$0")/.."
source ./env.sh
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/AppIcon.iconset" Assets
v2=Sources/LimitsKit/V2
swiftc -swift-version 6 -parse-as-library -target "$(uname -m)-apple-macos14" -o "$work/make-icon" \
    scripts/make-icon.swift "$v2/MarkIcon.swift" "$v2/CatPose.swift" "$v2/MarkSVG.swift"
"$work/make-icon" "$work/AppIcon.iconset"
# At 16 and 32 pixels macOS doesn't see the shape as an app icon and puts a dark frame around it.
# Without those pictures it scales a bigger one down, which stays orange.
rm "$work/AppIcon.iconset/"{icon_16x16,icon_16x16@2x,icon_32x32}.png
iconutil -c icns "$work/AppIcon.iconset" -o Assets/AppIcon.icns
echo "Wrote Assets/AppIcon.icns"

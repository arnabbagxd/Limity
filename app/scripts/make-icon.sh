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
iconutil -c icns "$work/AppIcon.iconset" -o Assets/AppIcon.icns
echo "Wrote Assets/AppIcon.icns"

#!/bin/bash
# Builds the app, then packs it into "build/Limity-<version>.dmg" with the designed installer window.
# It runs on Apple silicon and Intel. With SIGN_IDENTITY (see build-app.sh) and NOTARY_PROFILE set, Apple checks it too, and
# macOS opens it without a warning. Make the profile once with "xcrun notarytool store-credentials".
# Finder saves the window layout, so macOS may ask once to let your terminal control Finder.
set -euo pipefail
cd "$(dirname "$0")"
if [ -n "${NOTARY_PROFILE:-}" ] && [ -z "${SIGN_IDENTITY:-}" ]; then
    echo "NOTARY_PROFILE needs SIGN_IDENTITY too. Apple only checks signed apps." >&2
    exit 1
fi
# Two releases must never share a number, or nobody is offered the second one.
next="$(sed -n 's/^version="\([^"]*\)".*/\1/p' build-app.sh)"
[ -n "$next" ] || { echo "Could not read the version from build-app.sh." >&2; exit 1; }
found=0
git ls-remote --exit-code --tags https://github.com/arnabbagxd/Limity "refs/tags/v$next" >/dev/null || found=$?
case "$found" in
    0) echo "Version $next is already released. Raise version in build-app.sh first." >&2; exit 1 ;;
    2) ;; # Not released yet
    *) echo "Could not ask GitHub which versions are released. Check the connection and run this again." >&2; exit 1 ;;
esac
unset TEST_BUILD
ARCHS="${ARCHS:-arm64 x86_64}" ./build-app.sh

name="Limity" # Also in build-app.sh
app="build/$name.app"
version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
dmg="build/$name-$version.dmg"
volume="/Volumes/$name"
if [ -e "$volume" ]; then
    echo "A disk named $name is already open. Eject it in Finder, then run this again." >&2
    exit 1
fi

work="$(mktemp -d)"
device=""
cleanup() {
    if [ -n "$device" ]; then hdiutil detach "$device" -force -quiet || true; fi
    rm -rf "$work"
}
trap cleanup EXIT

mkdir -p "$work/files/.background"
ditto "$app" "$work/files/$name.app"
ln -s /Applications "$work/files/Applications"
# One picture holding both sizes, so it stays sharp on Retina screens. The 2x file needs 144 dpi for that.
cp Assets/dmg/background.png "$work/1x.png"
cp "Assets/dmg/background@2x.png" "$work/2x.png"
sips -s dpiWidth 72 -s dpiHeight 72 "$work/1x.png" >/dev/null
sips -s dpiWidth 144 -s dpiHeight 144 "$work/2x.png" >/dev/null
tiffutil -cathidpicheck "$work/1x.png" "$work/2x.png" -out "$work/files/.background/background.tiff"

hdiutil create -quiet -srcfolder "$work/files" -volname "$name" -fs HFS+ -format UDRW "$work/draft.dmg"
device="$(hdiutil attach -readwrite -noverify -noautoopen "$work/draft.dmg" | awk '/^\/dev\// {print $1; exit}')"

# Sizes and positions come from "Build measurements" on the DMG installer page in Figma.
# The window is 720 by 440 plus the title bar.
title_bar=32
osascript - "$name" "$title_bar" <<'APPLESCRIPT'
on run {diskName, titleBar}
    -- Finder drops the icon size and background the first time a new disk is opened, so do it twice.
    repeat 2 times
        tell application "Finder"
            tell disk diskName
                open
                delay 1
                set win to container window
                set current view of win to icon view
                set toolbar visible of win to false
                set statusbar visible of win to false
                set bounds of win to {240, 160, 960, 600 + (titleBar as integer)}
                set opts to icon view options of win
                set arrangement of opts to not arranged
                set icon size of opts to 112
                set text size of opts to 13
                set label position of opts to bottom
                set background picture of opts to file ".background:background.tiff"
                set position of item (diskName & ".app") to {210, 160}
                set position of item "Applications" to {510, 160}
                update without registering applications
                delay 2
                close
            end tell
        end tell
        delay 1
    end repeat
end run
APPLESCRIPT

# Finder writes the layout a moment after the window closes. Stop if the background never got saved.
saved() { grep -aq backgroundImageAlias "$volume/.DS_Store" 2>/dev/null; }
for _ in $(seq 20); do saved && break; sleep 0.5; done
saved || { echo "Finder did not save the window layout. Run this again." >&2; exit 1; }
sync
rm -rf "$volume/.fseventsd" "$volume/.Trashes"
for _ in $(seq 10); do hdiutil detach "$device" -quiet && { device=""; break; }; sleep 1; done
[ -z "$device" ] || { echo "Could not close the draft disk." >&2; exit 1; }

rm -f "$dmg"
hdiutil convert -quiet "$work/draft.dmg" -format UDZO -imagekey zlib-level=9 -o "$dmg"
hdiutil verify -quiet "$dmg"
if [ -n "${SIGN_IDENTITY:-}" ]; then codesign --timestamp --sign "$SIGN_IDENTITY" "$dmg"; fi
if [ -n "${NOTARY_PROFILE:-}" ]; then
    xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$dmg" # Fails when Apple said no, so a refused installer is never released
    spctl --assess --type open --context context:primary-signature --verbose "$dmg"
fi
cp "$dmg" "build/$name.dmg" # Same file under a fixed name, for the README's Download button
echo "Built $PWD/$dmg"

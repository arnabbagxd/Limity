#!/bin/bash
# Builds the app and puts it in Applications on this Mac, with a new test build number every time.
# Settings, history and sign-ins stay. The app and data from before are kept in "build/previous".
set -euo pipefail
cd "$(dirname "$0")"
name="Limity" # Also in build-app.sh
here="/Applications/$name.app"
data="$HOME/Library/Application Support/$name"
old=build/previous
if [ -L "$here" ]; then echo "$here comes from Homebrew. Remove that link first." >&2; exit 1; fi

# Higher than the last one built here and the one installed now, also when that came from another folder.
last="$(cat build/test-build 2>/dev/null || echo 0)"
installed="$(plutil -extract LimityTestBuild raw "$here/Contents/Info.plist" 2>/dev/null || echo 0)"
[[ "$last" =~ ^[0-9]+$ ]] || last=0
[[ "$installed" =~ ^[0-9]+$ ]] || installed=0
number=$(( (last > installed ? last : installed) + 1 ))
TEST_BUILD="$number" ./build-app.sh
echo "$number" > build/test-build

running() { pgrep -f "$here/Contents/MacOS/$name" >/dev/null; }
if running; then
    osascript -e 'tell application id "local.limity" to quit'
    for _ in $(seq 20); do running || break; sleep 0.5; done
    if running; then echo "$name did not quit, so nothing was installed." >&2; exit 1; fi
fi
rm -rf "$old"
mkdir -p "$old"
for file in history.json status.json; do if [ -f "$data/$file" ]; then cp "$data/$file" "$old/"; fi; done
defaults export local.limity "$old/settings.plist"
if [ -e "$here" ]; then mv "$here" "$old/$name.app"; fi
if ! ditto "build/$name.app" "$here" || ! codesign --verify --strict "$here"; then
    rm -rf "$here"
    if [ -e "$old/$name.app" ]; then mv "$old/$name.app" "$here"; fi
    echo "Installing failed. The app from before is back." >&2
    exit 1
fi
open "$here"
echo "Installed. Settings should say: $name $(plutil -extract CFBundleShortVersionString raw "$here/Contents/Info.plist"), test build $number"

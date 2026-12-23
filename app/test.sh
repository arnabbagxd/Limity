#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source ./env.sh
developer="$(xcode-select -p)"
# Xcode finds its testing framework by itself.
if [[ "$developer" != */CommandLineTools ]]; then exec swift test "$@" --disable-sandbox; fi
# The CLT driver passes this framework directory as an import directory.
frameworks="$developer/Library/Developer/Frameworks"
swift test "$@" --disable-sandbox --cache-path .build/cache --config-path .build/config --security-path .build/security -Xswiftc "-F$frameworks" -Xswiftc -plugin-path -Xswiftc "$developer/usr/lib/swift/host/plugins/testing" -Xlinker -rpath -Xlinker "$frameworks"

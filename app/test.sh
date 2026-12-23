#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source ./env.sh
# The CLT driver passes this framework directory as an import directory.
frameworks="$(xcode-select -p)/Library/Developer/Frameworks"
swift test "$@" --disable-sandbox --cache-path .build/cache --config-path .build/config --security-path .build/security -Xswiftc "-F$frameworks" -Xswiftc -plugin-path -Xswiftc "$(xcode-select -p)/usr/lib/swift/host/plugins/testing" -Xlinker -rpath -Xlinker "$frameworks"

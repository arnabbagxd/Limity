# Source this before swift commands.
# The 27.x SDK needs a SwiftUI plugin that only ships with Xcode, so with only the Command Line Tools use the newest 26 if there is one.
if [ -z "${SDKROOT:-}" ]; then
    SDKROOT="$(find /Library/Developer/CommandLineTools/SDKs -maxdepth 1 -name 'MacOSX26.*.sdk' 2>/dev/null | sort -V | tail -1 || true)"
    if [[ "$(xcode-select -p)" != */CommandLineTools ]] || [ ! -d "$SDKROOT" ]; then
        SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
    fi
fi
export SDKROOT
export CLANG_MODULE_CACHE_PATH="$PWD/.build/mc"

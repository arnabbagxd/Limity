# Source this before swift commands.
# The 27.x SDK needs a SwiftUI plugin that only ships with Xcode, so with only the Command Line Tools use 26.5 if it's there.
if [ -z "${SDKROOT:-}" ]; then
    SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
    if [[ "$(xcode-select -p)" != */CommandLineTools ]] || [ ! -d "$SDKROOT" ]; then
        SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
    fi
fi
export SDKROOT
export CLANG_MODULE_CACHE_PATH="$PWD/.build/mc"

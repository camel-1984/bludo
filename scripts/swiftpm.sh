#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift_path=$(xcrun --find swift)
manifest_api="$(dirname "$swift_path")/../lib/swift/pm/ManifestAPI"
public_interface="$manifest_api/PackageDescription.swiftmodule/arm64-apple-macos.swiftinterface"
private_interface="$manifest_api/PackageDescription.swiftmodule/arm64-apple-macos.private.swiftinterface"

if [[ -z "${SWIFTPM_CUSTOM_LIBS_DIR:-}" && -f "$public_interface" && -f "$private_interface" ]] &&
    [[ "$(sed -n '2p' "$public_interface")" != "$(sed -n '2p' "$private_interface")" ]]; then
    export SWIFTPM_CUSTOM_LIBS_DIR="$PWD/.build/bludo-toolchain"
    mkdir -p "$SWIFTPM_CUSTOM_LIBS_DIR/ManifestAPI"
    rsync -a --exclude='*.private.swiftinterface' "$manifest_api/" "$SWIFTPM_CUSTOM_LIBS_DIR/ManifestAPI/"
fi

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/.build/clang-cache}"
export SWIFTPM_MODULECACHE_OVERRIDE="${SWIFTPM_MODULECACHE_OVERRIDE:-$PWD/.build/manifest-clean-cache}"

if [[ -z "${SDKROOT:-}" && ( "${1:-}" == build || "${1:-}" == test ) ]] &&
    stable_sdk=$(xcrun --sdk macosx26.5 --show-sdk-path 2>/dev/null); then
    export SDKROOT="$stable_sdk"
    testing_macros="$(dirname "$swift_path")/../lib/swift/host/plugins/testing/libTestingMacros.dylib"
    if [[ "$1" == test && -f "$testing_macros" ]]; then
        set -- "$@" -Xswiftc -load-plugin-library -Xswiftc "$testing_macros"
    fi
fi

exec "$swift_path" "$@"

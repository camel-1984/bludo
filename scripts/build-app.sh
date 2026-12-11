#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
bash scripts/swiftpm.sh build -c release
bin_dir=$(bash scripts/swiftpm.sh build -c release --show-bin-path)
mkdir -p dist
stage=$(mktemp -d dist/.build-bludo.XXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/Блюдо.app"
bundle="dist/Блюдо.app"
iconset="$stage/Bludo.iconset"
icon="assets/BludoIcon.png"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$iconset"
install -m 755 "$bin_dir/Bludo" "$app/Contents/MacOS/Bludo"
cp scripts/Info.plist "$app/Contents/Info.plist"
ditto assets/fonts "$app/Contents/Resources/Fonts"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$icon" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    retina_size=$((size * 2))
    sips -z "$retina_size" "$retina_size" "$icon" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns -o "$app/Contents/Resources/Bludo.icns" "$iconset"
plutil -lint "$app/Contents/Info.plist"
codesign --sign - --options runtime --entitlements scripts/Entitlements.plist "$app"
codesign --verify --deep --strict "$app"

if [[ -e "$bundle" ]]; then
    mv "$bundle" "$stage/previous.app"
fi
if ! mv "$app" "$bundle"; then
    if [[ -e "$stage/previous.app" ]]; then
        mv "$stage/previous.app" "$bundle"
    fi
    exit 1
fi
printf '%s/%s\n' "$PWD" "$bundle"

#!/bin/sh
# Regenerate the app icon from the card portrait using macOS tools.
set -eu
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
icons="$work/INFReader.iconset"
mkdir "$icons"
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        pixels=$((size * scale))
        suffix=
        if [ "$scale" = 2 ]; then suffix=@2x; fi
        sips -z "$pixels" "$pixels" INFReader.png \
            --out "$icons/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
iconutil -c icns "$icons" -o INFReader.icns

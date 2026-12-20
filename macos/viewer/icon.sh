#!/bin/sh
# Optional regeneration from the SVG master with librsvg and Swift.
set -eu
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
icons="$work/INFReader.iconset"
mkdir "$icons"
sed '/<g id="detail"/,/<\/g>/d' INFReader.svg > "$work/small.svg"
for size in 16 32 128 256 512; do
    source=INFReader.svg
    if [ "$size" = 16 ]; then source="$work/small.svg"; fi
    rsvg-convert -w "$size" "$source" -o "$icons/icon_${size}x${size}.png"
    rsvg-convert -w "$((size*2))" "$source" -o "$icons/icon_${size}x${size}@2x.png"
done
/usr/bin/swift -module-cache-path "$work/modules" - "$icons" <<'SWIFT'
import Foundation
func record(_ type: String, _ payload: Data) -> Data {
    var length = UInt32(payload.count + 8).bigEndian
    return Data(type.utf8) + withUnsafeBytes(of: &length) { Data($0) } + payload
}
var icons = Data()
for (size, regular, retina) in [(16,"icp4","ic11"), (32,"icp5","ic12"),
                                (128,"ic07","ic13"), (256,"ic08","ic14"), (512,"ic09","ic10")] {
    for (suffix, tag) in [("", regular), ("@2x", retina)] {
        let path = CommandLine.arguments[1] + "/icon_\(size)x\(size)\(suffix).png"
        icons += record(tag, try Data(contentsOf: URL(fileURLWithPath: path)))
    }
}
try record("icns", icons).write(to: URL(fileURLWithPath: "INFReader.icns"))
SWIFT

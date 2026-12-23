#!/bin/sh
set -eu
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
bin=${CREXX_BIN:-$(dirname "$(command -v rxforge)")}
host=$(cd "$bin/.." && pwd)
src=${CREXX_SRC:-$(sed -n 's/^CMAKE_HOME_DIRECTORY:INTERNAL=//p' "$host/CMakeCache.txt")}
export PATH="$host/bin:$PATH"
case ${1:-sim} in
    sim) build=build/sim; sdk=iphonesimulator; target=arm64-apple-ios17.0-simulator ;;
    device) build=build/device; sdk=iphoneos; target=arm64-apple-ios17.0 ;;
    *) echo "Usage: sh ipad/build.sh [sim|device]" >&2; exit 1 ;;
esac
app=$build/crxview.app
cmake -S ipad -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$sdk" \
    -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 \
    -DCREXX_SOURCE_DIR="$src" -DCREXX_HOST_BUILD_DIR="$host"
cmake --build "$build" --target rxlean_lib
mkdir -p "$app"
make rxipfc BUILD=macos/build
macos/build/bin/rxipfc --utf8 README.ipf "$app/README.inf"
cp ipad/Info.plist "$app/"
xcrun actool ipad/Assets.xcassets --compile "$app" --app-icon AppIcon \
    --platform "$sdk" --target-device iphone --target-device ipad --minimum-deployment-target 17.0 \
    --output-partial-info-plist "$build/icons.plist"
/usr/libexec/PlistBuddy -c "Merge $build/icons.plist" "$app/Info.plist"
xcrun --sdk "$sdk" swiftc -target "$target" \
    -sdk "$(xcrun --sdk "$sdk" --show-sdk-path)" \
    -module-cache-path "$build/modules" -import-objc-header crexx/inf.h \
    macos/viewer/Book.swift macos/viewer/Bitmap.swift macos/viewer/Page.swift macos/viewer/MarkdownPage.swift macos/viewer/DjVuPage.swift ipad/Reader.swift "$build/mobile/crexx-vm/librxlean.a" \
    -framework Network -framework Security -framework CoreFoundation -liconv -lz \
    -o "$app/crxview"
codesign --force --sign - "$app"

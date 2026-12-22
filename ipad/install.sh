#!/bin/sh
set -eu
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
team=${1:?Usage: sh ipad/install.sh TEAM_ID [IPAD_UDID]}
sh ipad/build.sh device
cmake -S ipad/xcode -B build/ipad-xcode -G Xcode -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 -DTEAM="$team"
project=build/ipad-xcode/crxview.xcodeproj
if [ "$#" -eq 1 ]; then
    open -a Xcode "$project"
    exit
fi
xcodebuild -project "$project" -scheme crxview -configuration Debug \
    -destination "platform=iOS,id=$2" -allowProvisioningUpdates \
    -allowProvisioningDeviceRegistration CONFIGURATION_BUILD_DIR="$PWD/build/signed" build
xcrun devicectl device install app --device "$2" build/signed/crxview.app
xcrun devicectl device process launch --device "$2" org.crexx.crxview.ipadtest

#!/bin/sh
set -eu
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
id=${1:?Pass an iPad simulator UDID from xcrun simctl list devices available}
bundle=org.crexx.crxview.ipadtest
xcrun simctl bootstatus "$id" -b
xcrun simctl install "$id" build/sim/crxview.app
data=$(xcrun simctl get_app_container "$id" "$bundle" data)
result="$data/Documents/result.txt"
python3 crexx/pdf_fixture.py build/sim
python3 crexx/djvu_fixture.py build/sim
cp build/sim/crxview.app/README.inf "$data/Documents/copy.inf"
cp build/sim/pages.pdf build/sim/bundle.djvu build/sim/single.djv "$data/Documents/"
# Discard the previous test output so a launch failure cannot pass.
: > "$result"
xcrun simctl launch --terminate-running-process "$id" "$bundle" --smoke-test
for attempt in $(seq 1 30); do
    if test -s "$result"; then
        grep -Fx '11 topics' "$result"
        grep -Fx 'Welcome to crxview' "$result"
        grep -F 'Use the sidebar to select a topic.' "$result"
        exit 0
    fi
    sleep 1
done
echo "Timed out waiting for the first INF page" >&2
exit 1

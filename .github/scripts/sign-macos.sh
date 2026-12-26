#!/bin/bash
# Run only on a fresh release runner. Never execute the downloaded binaries here.
set -euo pipefail
: "${DEVELOPER_ID_P12:?}" "${DEVELOPER_ID_PASSWORD:?}" "${ASC_KEY_P8:?}" "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}"
umask 077
work=$(mktemp -d "$RUNNER_TEMP/crxview.XXXXXXXX")
keychain="$work/signing.keychain-db"
# An identity can be visible to find-identity with an explicit path
# while codesign still cannot resolve its private key.
security list-keychains -d user > "$work/search-list"
original=()
while IFS= read -r path; do
    original+=("$path")
done < <(sed -E 's/^[[:space:]]*"//; s/"[[:space:]]*$//' "$work/search-list")
cleanup() {
    security delete-keychain "$keychain" >/dev/null 2>&1 || true
    if (( ${#original[@]} )); then
        security list-keychains -d user -s "${original[@]}" || echo "Could not restore search list" >&2
    fi
    rm -rf "$work"
}
trap cleanup EXIT
case "${MAC_ARCH:-arm64}" in
    arm64|x86_64) name="crxview-macos-${MAC_ARCH:-arm64}" ;;
    *) echo "Unexpected macOS architecture" >&2; exit 1 ;;
esac
ditto -x -k "build/packages/$name.zip" "$work/stage"
stage="$work/stage/$name"
app="$stage/crxview.app"
test -d "$app"
if [[ -n "$(find "$stage" -type l -print -quit)" ]]; then
    echo "Unexpected symlink in release package" >&2
    exit 1
fi

printf '%s' "$DEVELOPER_ID_P12" | base64 -D > "$work/identity.p12"
printf '%s' "$ASC_KEY_P8" | base64 -D > "$work/AuthKey.p8"
unset DEVELOPER_ID_P12 ASC_KEY_P8
password=$(openssl rand -hex 32)
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security list-keychains -d user -s "$keychain" ${original[@]+"${original[@]}"}
echo "Importing signing identity"
security import "$work/identity.p12" -k "$keychain" -P "$DEVELOPER_ID_PASSWORD" -T /usr/bin/codesign
unset DEVELOPER_ID_PASSWORD
echo "Configuring private key access"
security set-key-partition-list -S apple-tool:,apple:,codesign: -t private -k "$password" "$keychain" >/dev/null
echo "Finding Developer ID Application identity"
identity=$(security find-identity -v -p codesigning "$keychain" | awk '/"Developer ID Application:/{print $2}')
[[ "$identity" =~ ^[[:xdigit:]]{40}$ ]] || { echo "Expected one Developer ID Application identity" >&2; exit 1; }

for binary in "$stage/bin/"{rxipfc,inf2ipf,md2ipf,book2md} "$app"; do
    echo "Signing ${binary##*/}"
    codesign --force --sign "$identity" --timestamp --options runtime "$binary"
    codesign --verify --strict --verbose=2 "$binary"
done
ditto -c -k --keepParent "$stage" "$work/submission.zip"
xcrun notarytool submit "$work/submission.zip" --wait --output-format json \
    --key "$work/AuthKey.p8" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" | tee "$work/result.json"
if [[ "$(plutil -extract status raw "$work/result.json")" != Accepted ]]; then
    echo "Apple did not accept the notarization submission" >&2
    exit 1
fi
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose "$app"
ditto -c -k --keepParent "$stage" "build/packages/$name-signed.zip"
ditto -x -k "build/packages/$name-signed.zip" "$work/verify"
release="$work/verify/$name"
for binary in "$release/bin/"{rxipfc,inf2ipf,md2ipf,book2md} "$release/crxview.app"; do
    codesign --verify --strict --verbose=2 "$binary"
done
xcrun stapler validate "$release/crxview.app"

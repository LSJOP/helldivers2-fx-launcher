#!/usr/bin/env bash
# Bind the installer to the signed update ZIP before promoting a draft.
set -euo pipefail
directory="${1:?Release asset directory required}"
tag="${2:?Stable tag required}"
root="$(cd "$(dirname "$0")/.." && pwd -P)"
zip="$directory/HD2FXNative-$tag-arm64.zip"
dmg="$directory/HD2FXNative-$tag-macOS-arm64.dmg"
scratch="$(mktemp -d)"
mount="$scratch/mount"
mounted=0
cleanup() {
    if [[ "$mounted" == 1 ]]; then hdiutil detach "$mount" >&2 || return; fi
    rm -rf "$scratch"
}
trap cleanup EXIT

bash "$root/native-app/script/package_update_zip.sh" --verify "$zip"
ditto -x -k "$zip" "$scratch/zip"
hdiutil verify "$dmg"
mkdir "$mount"
hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$dmg"
mounted=1
for app in "$scratch/zip/HD2FXNative.app" "$mount/HD2FXNative.app"; do
    "$root/native-app/script/check_release_bundle.sh" "$app"
    test -d "$app/Contents/Resources/Deployment/RF-FEX"
    test -d "$app/Contents/Resources/Deployment/Proton-JE"
    signature="$(codesign -dv --verbose=4 "$app" 2>&1)"
    grep -q '^Signature=adhoc' <<< "$signature"
    grep '^CDHash=' <<< "$signature"
    cdhash="$(sed -n 's/^CDHash=//p' <<< "$signature")"
    if [[ -z "${previous_hash:-}" ]]; then previous_hash="$cdhash"; fi
    test "$cdhash" = "$previous_hash"
done

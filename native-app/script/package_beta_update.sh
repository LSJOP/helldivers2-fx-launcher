#!/usr/bin/env bash
# Operator-only signing of a Beta ZIP; do not point at the Stable signer.
set -euo pipefail
app="${1:?Usage: package_beta_update.sh APP NEW_ARTIFACT_DIR EXISTING_BETA_KEY}"
out="${2:?missing artifact directory}"
key="${3:?missing existing Beta signing key}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
[[ "$app" = /* && "$out" = /* && "$key" = /* && ! -e "$out" ]]
"$root/script/check_release_bundle.sh" "$app"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
work="$(cd "$work" && pwd -P)"
plist="$app/Contents/Info.plist"
tag="$("/usr/libexec/PlistBuddy" -c 'Print :HD2BetaReleaseVersion' "$plist")"
[[ "$tag" =~ ^[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*$ ]]
/usr/bin/python3 -I -B - "$key" "$root" "$out" <<'PY'
import pathlib, sys
key, native, output = map(pathlib.Path, sys.argv[1:])
assert key.resolve() == key and key.is_file()
assert native.resolve().parent not in key.parents and key.parent != output.resolve()
PY
[[ "$("/usr/libexec/PlistBuddy" -c 'Print :HD2UpdateChannel' "$plist")" == beta ]]
[[ "$("/usr/libexec/PlistBuddy" -c 'Print :HD2UpdateDistributionReady' "$plist")" == YES ]]
xcrun swiftc "$root/script/update_signing.swift" -o "$work/signer"
public="$("$work/signer" public "$key")"
[[ -n "$public" && "$public" == "$("/usr/libexec/PlistBuddy" -c 'Print :SUPublicEDKey' "$plist")" ]]
xcrun swiftc "$root/UpdateHelper/ArchivePathPolicy.swift" "$root/UpdateHelper/UpdateZIPPreflight.swift" \
    "$root/Services/UpdateReleaseService.swift" "$root/script/verify_beta_update.swift" -o "$work/verify-beta"
base="HELLDIVERS2-FX-Launcher-v$tag-arm64-update.zip"
mkdir "$work/artifacts"
args=()
if (( $# != 3 )); then
    [[ $# == 5 && "$4" == /* && "$5" =~ ^[0-9a-f]{64}$ ]]
    args+=(--verified-archive "$4" "$5")
fi
if [[ -n "${HD2_BETA_PREVIOUS_DIR:-}" ]]; then
    args+=(--previous "$HD2_BETA_PREVIOUS_DIR" --previous-verifier "$work/verify-beta")
fi
# ditto creates symlinks with the inherited umask on extraction. Use the
# same mode as the ordinary update client only in this private artifact tree.
# The signing seed and operator still use their restrictive outer umask.
(
    umask 022
    /usr/bin/python3 -B "$root/script/package_beta_components.py" "$app" "$work/artifacts" \
        ${args[@]+"${args[@]}"} --minimum-build "${HD2_BETA_MINIMUM_BASE_BUILD:-1}"
)
"$work/signer" sign "$key" "$work/artifacts/beta-update-manifest.json" > "$work/artifacts/beta-update-manifest.sig"
"$work/verify-beta" "$public" "$work/artifacts/beta-update-manifest.json" "$work/artifacts/beta-update-manifest.sig" "$work/artifacts/$base"
mkdir "$out"
cp "$work/artifacts/"* "$out/"
(cd "$out"; shasum -a 256 ./*.zip beta-update-manifest.{json,sig} > BETA-UPDATE-SHA256SUMS.txt
 shasum -a 256 -c BETA-UPDATE-SHA256SUMS.txt)

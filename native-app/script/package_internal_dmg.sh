#!/usr/bin/env bash
# Build and test an internal installer from a clean Git snapshot.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
output="${1:?usage: package_internal_dmg.sh NEW_ABSOLUTE_OUTPUT_DIR [VERSION] [BUILD]}"
version="${2:-1.0.0}"
build="${3:-$(date -u +%Y%m%d%H%M%S)}"
[[ "$output" = /* && "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[1-9][0-9]*$ ]]
[[ -z "$(git -C "$root" status --porcelain)" ]] || { echo 'Build from a clean Git snapshot.' >&2; exit 2; }

product='HELLDIVERS 2 FX Launcher'
release_version="$version"
channel_settings=(HD2_UPDATE_DISTRIBUTION_READY=NO HD2_UPDATE_ENABLED=NO)
if [[ -n "${HD2_PACKAGE_BETA_VERSION:-}" ]]; then
    release_version="$HD2_PACKAGE_BETA_VERSION"
    [[ "$release_version" == "$version"-beta.* && "$release_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*$ ]]
    product+=' Beta'
    channel_settings=("HD2_LAUNCHER_PRODUCT_SUFFIX= Beta" HD2_LAUNCHER_BUNDLE_ID=com.lsjop.helldivers2fx.native.phase1.beta
        HD2_UPDATE_CHANNEL=beta HD2_UPDATE_PREVIEW_READY=NO HD2_UPDATE_FEED_URL= "HD2_UPDATE_PUBLIC_KEY=${HD2_PACKAGE_BETA_PUBLIC_KEY:-}" "HD2_BETA_RELEASE_VERSION=$release_version")
    if [[ -n "${HD2_PACKAGE_BETA_PUBLIC_KEY:-}" ]]; then
        /usr/bin/python3 -I -B - "$root/Config/Updates.xcconfig" "$HD2_PACKAGE_BETA_PUBLIC_KEY" <<'PYKEY'
import base64, pathlib, re, sys
tracked = pathlib.Path(sys.argv[1]).read_text()
stable = re.search(r'^HD2_UPDATE_PUBLIC_KEY = (.+)$', tracked, re.M).group(1)
key = base64.b64decode(sys.argv[2], validate=True)
assert len(key) == 32 and key != base64.b64decode(stable, validate=True)
PYKEY
        channel_settings+=(HD2_UPDATE_DISTRIBUTION_READY=YES HD2_UPDATE_ENABLED=YES)
    else
        channel_settings+=(HD2_UPDATE_DISTRIBUTION_READY=NO HD2_UPDATE_ENABLED=NO)
    fi
fi

mkdir "$output"
report="$output/RELEASE-REPORT.txt"
mount_point=""
app_pid=""
finish() {
    local result=$?
    if [[ -n "$app_pid" ]]; then kill -TERM "$app_pid" 2>/dev/null || true; fi
    if [[ -n "$mount_point" ]]; then hdiutil detach "$mount_point" >> "$output/install-test.log" 2>&1 || true; fi
    printf 'Automated build and install exit status: %s\n' "$result" >> "$report"
}
trap finish EXIT
log() { printf '%s\n' "$*" | tee -a "$report"; }

log "Internal acceptance candidate | Version $release_version ($build) | arm64"
log "Source: $(git -C "$root" rev-parse HEAD)"
log 'Signing: ad hoc. Apple notarization is not performed.'
log 'Live game, installation and update acceptance must be recorded separately.'
sign_settings=(CODE_SIGNING_ALLOWED=NO)

package_settings=()
if [[ -n "${HD2_PACKAGE_CACHE:-}" ]]; then
    package_settings=(-clonedSourcePackagesDirPath "$HD2_PACKAGE_CACHE" -disableAutomaticPackageResolution)
fi
xcodebuild -project "$root/HELLDIVERS 2 FX Launcher.xcodeproj" -scheme "HELLDIVERS 2 FX Launcher" \
    -configuration Release -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$output/DerivedData" CONFIGURATION_BUILD_DIR="$output/Products" \
    "MARKETING_VERSION=$version" "CURRENT_PROJECT_VERSION=$build" \
    ${package_settings[@]+"${package_settings[@]}"} "${sign_settings[@]}" ${channel_settings[@]+"${channel_settings[@]}"} build > "$output/build.log" 2>&1 || {
    status=$?
    tail -n 100 "$output/build.log" >&2
    exit "$status"
}
app="$output/Products/$product.app"
if [[ -n "${HD2_PACKAGE_BETA_VERSION:-}" ]]; then
    /bin/bash "$root/script/run_visual_effect_checks.sh" "$output/Products" > "$output/visual-effects-checks.log" 2>&1 \
        || { cat "$output/visual-effects-checks.log" >&2; exit 1; }
    /usr/bin/python3 -I -B "$root/script/prepare_beta_bundle.py" "$app"
    if [[ "$release_version" == 1.6.1-beta.8 ]]; then
        /usr/bin/python3 -I -B "$root/../script/metalfx_release_gate.py" \
            --stage-signed-beta8 "$app/Contents/Resources"
    fi
    # Assemble both reviewed public Stable payloads in the unsigned Beta app.
    # A missing, revoked or altered input never produces a thin public Beta.
    component_args=(--resources "$app/Contents/Resources" --source-output "$output"
                    --provenance "$output/component-input-provenance.json")
    if [[ -n "${HD2_PREVIOUS_STABLE_TAG:-}" ]]; then component_args+=(--tag "$HD2_PREVIOUS_STABLE_TAG"); fi
    if [[ -n "${HD2_RELEASE_COMPONENT_CACHE:-}" ]]; then component_args+=(--cache "$HD2_RELEASE_COMPONENT_CACHE"); fi
    if [[ "${HD2_RELEASE_COMPONENT_OFFLINE:-0}" == 1 ]]; then component_args+=(--offline); fi
    /usr/bin/python3 -I -B "$root/script/shared_release_components.py" "${component_args[@]}"         > "$output/component-assembly.log" 2>&1 || { cat "$output/component-assembly.log" >&2; exit 1; }
    /bin/cp "$root/../THIRD_PARTY_NOTICES.md" "$output/THIRD_PARTY_NOTICES.md"
fi
codesign --force --deep --sign - "$app"
codesign -dv --verbose=4 "$app" > "$output/signature.log" 2>&1
grep -q '^Signature=adhoc' "$output/signature.log"

check_app() {
    local bundle="$1" executable="$1/Contents/MacOS/$product" plist="$1/Contents/Info.plist"
    "$root/script/check_release_bundle.sh" "$bundle"
    /usr/bin/python3 -I -B "$root/script/check_release_secrets.py" --path "$bundle"
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")" = "$version" ]]
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")" = "$build" ]]
    for framework in SwiftUI AppKit; do
        otool -L "$executable" | grep "/$framework.framework/" >/dev/null
    done
    if find "$bundle" \( -name '*.dSYM' -o -name '*.swift' -o -name '*.log' -o -name '*.xcdebugger' \) -print | grep .; then
        echo 'Unexpected development files in the app bundle.' >&2
        return 1
    fi
}
check_app "$app" > "$output/bundle-validation.log" 2>&1
log 'Release bundle verified. Native Swift Core is bundled. Python Core files are excluded.'

mkdir "$output/image-content" "$output/Installed"
app_name="$(basename "$app")"
ditto "$app" "$output/image-content/$app_name"
ln -s /Applications "$output/image-content/Applications"
dmg="$output/HELLDIVERS2-FX-Launcher-v$release_version-arm64.dmg"
hdiutil create -srcfolder "$output/image-content" -volname "$product" \
    -format UDZO -ov "$dmg" > "$output/image.log" 2>&1
log 'Ad hoc DMG. Gatekeeper and actual installation require separate acceptance.'

(cd "$output" && shasum -a 256 "$(basename "$dmg")" > "$(basename "$dmg").sha256")
(cd "$output" && shasum -a 256 -c "$(basename "$dmg").sha256") >> "$output/install-test.log"
hdiutil verify "$dmg" >> "$output/install-test.log" 2>&1

mkdir "$output/mount"
if diskutil image attach --help >/dev/null 2>&1; then
    diskutil image attach --readOnly --nobrowse --mountPoint "$output/mount" "$dmg" >> "$output/install-test.log" 2>&1
else
    hdiutil attach -readonly -nobrowse -mountpoint "$output/mount" "$dmg" >> "$output/install-test.log" 2>&1
fi
mount_point="$output/mount"
[[ "$(readlink "$mount_point/Applications")" = /Applications ]]
installed="$output/Installed/$app_name"
ditto "$mount_point/$app_name" "$installed"
check_app "$installed" >> "$output/install-test.log" 2>&1
hdiutil detach "$mount_point" >> "$output/install-test.log" 2>&1
mount_point=""
log 'DMG checksum, mount, Applications link, install copy, signature and executable resources verified.'

if [[ "${HD2_SKIP_INTERNAL_LAUNCH:-}" == 1 ]]; then
    log 'Installer checked without a GUI launch.'
    exit 0
fi

# Launch the installed copy after unmounting. A fresh instance distinguishes it
# from any existing launcher. Check its full executable path, not just its name.
open -n "$installed"
sleep 5
app_pid="$(ps -axo pid=,command= | awk -v app="$installed/Contents/MacOS/$product" '
    { pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, ""); if ($0==app) print pid }
')"
[[ "$app_pid" =~ ^[0-9]+$ ]]
kill -0 "$app_pid"
log 'Installed Release process started from the independent copy after DMG detach.'
log "Installer: $dmg"

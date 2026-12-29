#!/usr/bin/env bash
# Package an isolated, update-disabled App on a hosted runner.
set -euo pipefail
output="${1:?Expected a new absolute output directory}"
product="$(sed -n 's/^HD2_LAUNCHER_PRODUCT_BASE = //p' native-app/Config/Updates.xcconfig)"
[[ -n "$product" ]]

if [[ "${2:-internal}" == stable-candidate ]]; then
    if ! grep -qx 'HD2_UPDATE_DISTRIBUTION_READY = YES' native-app/Config/Updates.xcconfig; then
        echo 'Stable update packaging requires an accepted legacy upgrade path.' >&2
        exit 2
    fi
    prior_tag="${HD2_PREVIOUS_STABLE_TAG:?Expected a previously published Stable tag}"
    work="$(mktemp -d)"
    work="$(cd "$work" && pwd -P)"
    trap 'rm -rf "$work"' EXIT
    mkdir "$work/previous"
    gh release download "$prior_tag" --repo LSJOP/helldivers2-fx-launcher \
        --pattern 'update-manifest-v3.*' --dir "$work/previous"

    if ! bash native-app/script/build_local_release.sh "$work/build"; then
        cp "$work/build/release-build.txt" "${RUNNER_TEMP:-/tmp}/hd2-candidate-build.txt"
        exit 1
    fi
    app="$work/build/Products/$product.app"
    component_args=(--embed-metalfx --resources "$app/Contents/Resources" --manifest-dir "$work/previous" --tag "$prior_tag")
    if [[ -n "${HD2_RELEASE_COMPONENT_CACHE:-}" ]]; then component_args+=(--cache "$HD2_RELEASE_COMPONENT_CACHE"); fi
    python3 -I -B native-app/script/shared_release_components.py "${component_args[@]}"
    codesign --force --deep --sign - "$app"
    python3 native-app/script/package_component_update.py "$app" "$output" \
        --minimum-base-build 2026112501 --previous "$work/previous" --dmg --prepare-only
    cp THIRD_PARTY_NOTICES.md "$output/"
    python3 script/component_size_report.py "$app" "$output" \
        --repository LSJOP/helldivers2-fx-launcher --baseline-tag "$prior_tag"
    (cd "$output" && shasum -a 256 THIRD_PARTY_NOTICES.md >> SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)
    exit 0
fi

version="$(sed -n 's/^MARKETING_VERSION = //p' native-app/Config/Updates.xcconfig)"
build="$(sed -n 's/^CURRENT_PROJECT_VERSION = //p' native-app/Config/Updates.xcconfig)"
release_version="$version"
mode="${2:-internal}"
if [[ "$mode" == beta ]]; then
    release_version="$(sed -n 's/^HD2_BETA_RELEASE_VERSION = //p' native-app/Config/Updates.xcconfig)"
    [[ "$release_version" == "$version"-beta.* && "$release_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*$ ]]
    export HD2_PACKAGE_BETA_VERSION="$release_version"
    product+=' Beta'
elif [[ "$mode" != internal ]]; then
    echo "Unrecognized package mode" >&2; exit 2
fi
HD2_SKIP_INTERNAL_LAUNCH=1 bash native-app/script/package_internal_dmg.sh "$output" "$version" "$build"
bash native-app/script/package_update_zip.sh "$output/Products/$product.app" "$output/HELLDIVERS2-FX-Launcher-v$release_version-arm64.zip"
baseline_args=(--repository LSJOP/helldivers2-fx-launcher)
if [[ "$mode" == beta ]]; then
    baseline_args+=(--candidate-beta-tag "v$release_version" --component-inputs "$output/component-input-provenance.json")
fi
python3 script/component_size_report.py "$output/Products/$product.app" "$output" "${baseline_args[@]}"
git rev-parse HEAD > "$output/SOURCE-COMMIT.txt"
(
    cd "$output"
    files=(./*.dmg ./*.zip)
    if [[ "$mode" == beta ]]; then
        files+=(./*corresponding-source.tar.xz ./THIRD_PARTY_NOTICES.md ./component-input-provenance.json)
    fi
    shasum -a 256 "${files[@]}" > SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt
)

#!/usr/bin/env bash
# Package an isolated, update-disabled App on a hosted runner.
set -euo pipefail
output="${1:?Expected a new absolute output directory}"
product="$(sed -n 's/^PRODUCT_NAME = //p' native-app/Config/Updates.xcconfig)"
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
    python3 - "$app" "$work/previous" "$work" <<'PYMODULES'
import json
import plistlib
from pathlib import Path
import shutil
import subprocess
import sys

sys.path.insert(0, str(Path("native-app/script").resolve()))
from package_component_update import DESTINATIONS, digest, inventory, published_asset, reusable_assets

app, previous, work = map(Path, sys.argv[1:])
with (app / "Contents/Info.plist").open("rb") as stream:
    info = plistlib.load(stream)
modules = reusable_assets(previous, info)
if set(modules) != set(DESTINATIONS):
    raise SystemExit("Previous Stable does not carry both approved modules")
for name, relative in DESTINATIONS.items():
    module = modules[name]
    if module["path"] != relative:
        raise SystemExit("Unexpected module path")
    filename = f"{name}-{module['treeSHA256']}.zip"
    artifact = published_asset(module["artifact"], filename)
    archive = work / filename
    subprocess.run(["curl", "--fail", "--silent", "--show-error", "--location",
                    "--proto", "=https", "--max-time", "150", "--retry", "2",
                    "--output", str(archive), artifact["url"]], check=True)
    if archive.stat().st_size != artifact["length"] or digest(archive) != artifact["sha256"]:
        raise SystemExit("Previous Stable module bytes differ from the signed manifest")
    stage = work / name
    stage.mkdir()
    subprocess.run(["ditto", "-x", "-k", str(archive), str(stage)], check=True)
    source = stage / "HD2FXNative.app" / relative
    if inventory(source) != (module["treeSHA256"], artifact["expandedBytes"]):
        raise SystemExit("Previous Stable module inventory is invalid")
    target = app / relative
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(source, target)
PYMODULES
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
if [[ "$mode" == beta ]]; then baseline_args+=(--candidate-beta-tag "v$release_version"); fi
python3 script/component_size_report.py "$output/Products/$product.app" "$output" "${baseline_args[@]}"
git rev-parse HEAD > "$output/SOURCE-COMMIT.txt"
(cd "$output" && shasum -a 256 ./*.dmg ./*.zip > SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)

#!/usr/bin/env bash
# Package an isolated, update-disabled App on a hosted runner.
set -euo pipefail
output="${1:?Expected a new absolute output directory}"
settings="$(xcodebuild -showBuildSettings -project native-app/HD2FXNative.xcodeproj \
    -scheme HD2FXNative -configuration Release -destination 'platform=macOS,arch=arm64' \
    -clonedSourcePackagesDirPath "$HD2_PACKAGE_CACHE" -disableAutomaticPackageResolution -json)"
read -r version build <<< "$(python3 -c '
import json, sys
settings = next(item["buildSettings"] for item in json.load(sys.stdin) if item["target"] == "HD2FXNative")
print(settings["MARKETING_VERSION"], settings["CURRENT_PROJECT_VERSION"])
' <<< "$settings")"
HD2_SKIP_INTERNAL_LAUNCH=1 bash native-app/script/package_internal_dmg.sh "$output" "$version" "$build"
bash native-app/script/package_update_zip.sh "$output/Products/HD2FXNative.app" "$output/HD2FXNative-v$version-arm64.zip"
git rev-parse HEAD > "$output/SOURCE-COMMIT.txt"
(cd "$output" && shasum -a 256 ./*.dmg ./*.zip > SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)

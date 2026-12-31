#!/usr/bin/env bash
# Optimized local Release, ad hoc signed. No distribution/notarization claim.
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
base_product="$(/usr/bin/python3 -IB "$ROOT_DIR/script/product_identity.py")"
OUTPUT_DIR="${1:?usage: build_local_release.sh <new-absolute-output-directory>}"
[[ "$OUTPUT_DIR" = /* ]] || { echo 'Absolute output directory required' >&2; exit 2; }
[[ -z "$(git -C "$ROOT_DIR" status --porcelain)" ]] || { echo 'Clean committed snapshot required' >&2; exit 2; }
mkdir "$OUTPUT_DIR" # Never reuse another build or its DerivedData.
git -C "$ROOT_DIR" rev-parse HEAD > "$OUTPUT_DIR/SOURCE-COMMIT.txt"
package_settings=()
if [[ -n "${HD2_PACKAGE_CACHE:-}" ]]; then
    package_settings=(-clonedSourcePackagesDirPath "$HD2_PACKAGE_CACHE" -disableAutomaticPackageResolution)
fi
/usr/bin/xcodebuild -project "$ROOT_DIR/$base_product.xcodeproj" -scheme "$base_product" \
  -configuration Release -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$OUTPUT_DIR/DerivedData" CONFIGURATION_BUILD_DIR="$OUTPUT_DIR/Products" \
  ${package_settings[@]+"${package_settings[@]}"} CODE_SIGNING_ALLOWED=NO build > "$OUTPUT_DIR/release-build.txt" 2>&1
APP="$OUTPUT_DIR/Products/$base_product.app"
# A Stable candidate adds its published modules before signing the complete app.
if [[ "${2:-}" == --assemble-stable ]]; then
  shift 2
  /usr/bin/python3 -I -B "$ROOT_DIR/script/shared_release_components.py" --resources "$APP/Contents/Resources" "$@"
fi
/usr/bin/codesign --force --deep --sign - "$APP" > "$OUTPUT_DIR/signing.txt" 2>&1
"$ROOT_DIR/script/check_release_bundle.sh" "$APP" > "$OUTPUT_DIR/release-validation.txt" 2>&1
/usr/bin/shasum -a 256 "$APP/Contents/MacOS/$base_product" > "$OUTPUT_DIR/executable-sha256.txt"
echo "$APP"

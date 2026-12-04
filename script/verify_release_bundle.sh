#!/usr/bin/env bash
# Bind the installer to the signed update ZIP before promoting a draft.
set -euo pipefail
directory="${1:?Release asset directory required}"
tag="${2:?Stable tag required}"
commit="${3:?Source commit required}"
root="$(cd "$(dirname "$0")/.." && pwd -P)"
zip="$directory/HD2FXNative-$tag-arm64.zip"
dmg="$directory/$(cd "$root/script" && python3 -c 'from sync_stable_release import dmg_name; import sys; print(dmg_name(sys.argv[1]))' "$tag")"
mounted_app="HD2FXNative.app"
if [[ "${dmg##*/}" == HELLDIVERS2-FX-Launcher-* ]]; then
    mounted_app="HELLDIVERS 2 FX Launcher.app"
fi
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
if diskutil image attach --help >/dev/null 2>&1; then
    diskutil image attach --readOnly --nobrowse --mountPoint "$mount" "$dmg"
else
    hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$dmg"
fi
mounted=1
for app in "$scratch/zip/HD2FXNative.app" "$mount/$mounted_app"; do
    "$root/native-app/script/check_release_bundle.sh" "$app" --legacy-release
    python3 - "$app/Contents/Resources/BuildMetadata.json" "$commit" <<'PYMETA'
import json, sys
with open(sys.argv[1]) as stream:
    if json.load(stream)["commit"] != sys.argv[2]:
        raise SystemExit("App build metadata does not match the tagged source")
PYMETA
    test -d "$app/Contents/Resources/Deployment/RF-FEX"
    test -d "$app/Contents/Resources/Deployment/Proton-JE"
    signature="$(codesign -dv --verbose=4 "$app" 2>&1)"
    grep -q '^Signature=adhoc' <<< "$signature"
    grep '^CDHash=' <<< "$signature"
    cdhash="$(sed -n 's/^CDHash=//p' <<< "$signature")"
    if [[ -z "${previous_hash:-}" ]]; then previous_hash="$cdhash"; fi
    if [[ "$app" == "$mount/$mounted_app" && "$cdhash" != "$previous_hash" ]]; then
        python3 - "$root" "$scratch" "$app" <<'PYVARIANT'
import plistlib
from pathlib import Path
import shutil
import subprocess
import sys

root, scratch, canonical = map(Path, sys.argv[1:])
sys.path.insert(0, str(root / "native-app/script"))
from package_component_update import inventory

legacy = scratch / "zip/HD2FXNative.app"
old = plistlib.loads((legacy / "Contents/Info.plist").read_bytes())
new = plistlib.loads((canonical / "Contents/Info.plist").read_bytes())
if (old.pop("HD2LegacyNameMigration", None) is not True
        or old.pop("CFBundleExecutable", None) != "HD2FXNative"
        or new.pop("CFBundleExecutable", None) != "HELLDIVERS 2 FX Launcher"
        or old != new):
    raise SystemExit("DMG and update ZIP have different sealed metadata")
executables = []
for app, executable in ((legacy, "HD2FXNative"), (canonical, "HELLDIVERS 2 FX Launcher")):
    relative = "Contents/MacOS/" + executable
    copy = scratch / executable
    shutil.copyfile(app / relative, copy)
    subprocess.run(["/usr/bin/codesign", "--remove-signature", str(copy)], check=True)
    # Re-sign disposable copies with the same identifier so codesign
    # normalizes Mach-O space allocated for the former signature.
    subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", "--identifier",
                    "com.lsjop.helldivers2fx.release-verification", str(copy)], check=True)
    executables.append((copy.read_bytes(), inventory(app, (relative, "Contents/Info.plist", "Contents/_CodeSignature"))))
if executables[0] != executables[1]:
    raise SystemExit("DMG and update ZIP have different code or resources")
PYVARIANT
    fi
done

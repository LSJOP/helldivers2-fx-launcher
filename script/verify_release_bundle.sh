#!/usr/bin/env bash
# Bind the read-only DMG and update payloads to a single, unmodified signed product.
set -euo pipefail
directory="${1:?Release asset directory required}"
tag="${2:?Stable tag required}"
commit="${3:?Source commit required}"
root="$(cd "$(dirname "$0")/.." && pwd -P)"
tools="$root/native-app/script"
product="$(python3 -IB "$tools/product_identity.py")"
names="$(python3 -IB - "$tools" "$tag" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
from product_identity import ASSET, canonical, stable_zip
tag = sys.argv[2]
if canonical(tag):
    print("product", stable_zip(tag), stable_zip(tag, core=True), stable_zip(tag, migration=True), f"{ASSET}-{tag}-arm64.dmg")
else:
    from pathlib import Path
    sys.path.insert(0, str(Path(sys.argv[1]).parents[1] / "script"))
    from sync_stable_release import dmg_name
    print("history", stable_zip(tag), "-", "-", dmg_name(tag))
PY
)"
read -r layout full core migration image <<< "$names"
scratch="$(mktemp -d)"
mount="$scratch/mount"
mounted=0
cleanup() {
    if [[ "$mounted" == 1 ]]; then hdiutil detach "$mount" >&2 || return; fi
    rm -rf "$scratch"
}
trap cleanup EXIT
if [[ "$layout" == product ]]; then
    bash "$tools/package_update_zip.sh" --verify-set "$directory/$full" "$directory/$core" "$directory/$migration"
else
    bash "$tools/package_update_zip.sh" --verify-history "$directory/$full"
fi
ditto -x -k "$directory/$full" "$scratch/zip"
hdiutil verify "$directory/$image"
mkdir "$mount"
if diskutil image attach --help >/dev/null 2>&1; then
    diskutil image attach --readOnly --nobrowse --mountPoint "$mount" "$directory/$image"
else
    hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$directory/$image"
fi
mounted=1
if [[ "$layout" == history ]]; then
    # Read-only verification for previously published products. Never a packaging input.
    python3 -IB - "$tools" "$scratch/zip" "$mount" "$tag" "$commit" <<'PY'
import json, plistlib, subprocess, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from product_identity import APP, BUNDLE_ID, LEGACY, LEGACY_ROOT, PRODUCT
from package_component_update import inventory
zipdir, mounted = map(Path, sys.argv[2:4])
tag, commit = sys.argv[4:]
snapshots = []
for parent in (zipdir, mounted):
    app, = parent.glob("*.app")
    if app.name not in (APP, LEGACY_ROOT) or app.is_symlink():
        raise ValueError("Unexpected history root")
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    exe = info.pop("CFBundleExecutable")
    info.pop("HD2LegacyNameMigration", None)
    if (exe not in (PRODUCT, LEGACY) or info["CFBundleShortVersionString"] != tag[1:]
            or info["CFBundleIdentifier"] != BUNDLE_ID
            or json.loads((app / "Contents/Resources/BuildMetadata.json").read_bytes())["commit"] != commit):
        raise ValueError("Historical App does not match the tagged release")
    relative = "Contents/MacOS/" + exe
    uuid = subprocess.check_output(["xcrun", "dwarfdump", "--uuid", app / relative]).split()[1]
    snapshots.append((info, uuid, inventory(app, (relative, "Contents/Info.plist", "Contents/_CodeSignature"))))
if snapshots[0] != snapshots[1]:
    raise ValueError("Different historical products in ZIP and DMG")
PY
    exit 0
fi
[[ "$(readlink "$mount/Applications")" == /Applications ]]
"$tools/check_release_bundle.sh" "$scratch/zip/$product.app"
python3 -IB "$root/native-app/checks/bundle_name_checks.py" --app "$mount/$product.app"
codesign --verify --deep --strict "$mount/$product.app"
python3 -IB - "$tools" "$directory" "$scratch/zip" "$mount" "$tag" "$commit" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from package_component_update import verify_delivery
verify_delivery(*map(Path, sys.argv[2:5]), *sys.argv[5:])
PY

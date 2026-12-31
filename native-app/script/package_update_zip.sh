#!/bin/bash
# Package an already signed App using the v1.0.1 update archive rules.
set -euo pipefail
mode=package
if [[ "${1:-}" == --verify || "${1:-}" == --verify-set || "${1:-}" == --verify-history ]]; then
    mode="$1"
    shift
fi
app="${1:?usage: package_update_zip.sh APP OUTPUT.zip}"
root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ "$mode" == package ]]; then
    archive="${2:?usage: package_update_zip.sh APP OUTPUT.zip}"
    [[ -d "$app" && "$archive" = /* && ! -e "$archive" ]]
    "$root/script/check_release_bundle.sh" "$app"
fi
temporary="$(mktemp -d "${TMPDIR:-/tmp}/hd2-zip-preflight.XXXXXX")"
trap 'rm -rf "$temporary"' EXIT
cat > "$temporary/check.swift" <<'SWIFT'
import Foundation
@main struct Check {
    static func main() throws {
        let root: String
        switch CommandLine.arguments.last {
        case "--migration": root = ComponentUpdate.legacyRoot
        case "--beta": root = NativeReleaseService.betaRoot
        default: root = ComponentUpdate.rootName
        }
        try UpdateZIPPreflight.validate(URL(fileURLWithPath: CommandLine.arguments[1]), expectedRoot: root)
    }
}
SWIFT
xcrun swiftc "$root/UpdateHelper/ArchivePathPolicy.swift" "$root/UpdateHelper/UpdateZIPPreflight.swift" \
    "$root/Services/UpdateReleaseService.swift" "$temporary/check.swift" -o "$temporary/check"
if [[ "$mode" == --verify-set ]]; then
    [[ "$#" == 3 ]]
    "$temporary/check" "$1"
    "$temporary/check" "$2"
    "$temporary/check" "$3" --migration
    exit 0
elif [[ "$mode" == --verify-history ]]; then
    "$temporary/check" "$1" --migration
    exit 0
elif [[ "$mode" == --verify ]]; then
    "$temporary/check" "$app"
    exit 0
fi
ditto -c -k --norsrc --keepParent "$app" "$archive"
kind=--stable
if [[ "$app" == *" Beta.app" ]]; then kind=--beta; fi
if ! "$temporary/check" "$archive" "$kind"; then
    rm -f "$archive"
    echo 'Update ZIP rejected by archive safety policy.' >&2
    exit 1
fi

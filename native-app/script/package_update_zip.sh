#!/bin/bash
# Package an already signed App using the v1.0.1 update archive rules.
set -euo pipefail
mode=package
if [[ "${1:-}" == --verify ]]; then
    mode=verify
    shift
fi
app="${1:?usage: package_update_zip.sh APP OUTPUT.zip}"
root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ "$mode" == package ]]; then
    archive="${2:?usage: package_update_zip.sh APP OUTPUT.zip}"
    [[ -d "$app" && "$archive" = /* && ! -e "$archive" ]]
    case "$(basename "$app")" in
        'HELLDIVERS 2 FX Launcher.app'|'HELLDIVERS 2 FX Launcher Beta.app') "$root/script/check_release_bundle.sh" "$app" ;;
        HD2FXNative.app) "$root/script/check_release_bundle.sh" "$app" --legacy-release ;;
        *) exit 2 ;;
    esac
fi
temporary="$(mktemp -d "${TMPDIR:-/tmp}/hd2-zip-preflight.XXXXXX")"
trap 'rm -rf "$temporary"' EXIT
cat > "$temporary/check.swift" <<'SWIFT'
import Foundation
@main struct Check {
    static func main() throws {
        let root = CommandLine.arguments.count == 3 ? CommandLine.arguments[2] : "HD2FXNative.app"
        try UpdateZIPPreflight.validate(URL(fileURLWithPath: CommandLine.arguments[1]), expectedRoot: root)
    }
}
SWIFT
xcrun swiftc "$root/UpdateHelper/ArchivePathPolicy.swift" "$root/UpdateHelper/UpdateZIPPreflight.swift" \
    "$root/Services/UpdateReleaseService.swift" "$temporary/check.swift" -o "$temporary/check"
if [[ "$mode" == verify ]]; then
    "$temporary/check" "$app"
    exit 0
fi
ditto -c -k --norsrc --keepParent "$app" "$archive"
if ! "$temporary/check" "$archive" "$(basename "$app")"; then
    rm -f "$archive"
    echo 'Update ZIP rejected by archive safety policy.' >&2
    exit 1
fi

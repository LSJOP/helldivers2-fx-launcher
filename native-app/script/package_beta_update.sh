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
base="HELLDIVERS2-FX-Launcher-v$tag-arm64-update.zip"
bash "$root/script/package_update_zip.sh" "$app" "$work/$base"
"$work/signer" sign "$key" "$work/$base" > "$work/archive.sig"
commit="$(git -C "$root" rev-parse HEAD)"
/usr/bin/python3 -I -B - "$plist" "$work/$base" "$commit" <<'PY'
import hashlib, json, pathlib, plistlib, re, sys
plist, archive, commit = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3]
info = plistlib.loads(plist.read_bytes())
metadata = json.loads((plist.parent / "Resources/BuildMetadata.json").read_bytes())
assert re.fullmatch(r"[0-9a-f]{40}", commit) and metadata["commit"] == commit and not metadata["source_dirty"]
assert archive.stat().st_size <= 536870912
sha = hashlib.sha256()
with archive.open("rb") as f:
    for chunk in iter(lambda: f.read(1048576), b""):
        sha.update(chunk)
m = dict(schema=2, bundleID=info["CFBundleIdentifier"], channel="beta", platform="macOS",
         architecture="arm64", minimumSystemVersion=info["LSMinimumSystemVersion"],
         version=info["HD2BetaReleaseVersion"], build=int(info["CFBundleVersion"]),
         archive=archive.name, length=archive.stat().st_size, sha256=sha.hexdigest(),
         archiveEdSignature=(archive.parent / "archive.sig").read_text().strip(), sourceCommit=commit)
(archive.parent / "beta-update-manifest.json").write_text(json.dumps(m, sort_keys=True) + "\n")
PY
"$work/signer" sign "$key" "$work/beta-update-manifest.json" > "$work/beta-update-manifest.sig"
cat > "$work/VerifyBeta.swift" <<'SWIFT'
import Foundation
import CryptoKit

@main struct VerifyBeta {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 5, NativeReleaseService.validBetaPublicKey(args[1]),
              let bytes = Data(base64Encoded: args[1]) else { throw NativeUpdateFailure.unconfigured }
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: bytes)
        let manifest = try Data(contentsOf: URL(fileURLWithPath: args[2]))
        let encoded = try String(contentsOfFile: args[3], encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let signature = Data(base64Encoded: encoded), key.isValidSignature(signature, for: manifest)
        else { throw NativeUpdateFailure.signature }
        let update = try JSONDecoder().decode(NativeUpdateManifest.self, from: manifest)
        guard update.schema == 2, update.channel == "beta", update.bundleID == NativeReleaseService.betaBundleID,
              NativeReleaseService.isBetaVersion(update.version),
              URL(fileURLWithPath: args[4]).lastPathComponent == update.archive
        else { throw NativeUpdateFailure.integrity }
        try NativeReleaseService.verifyArchive(update, publicKey: bytes, archive: URL(fileURLWithPath: args[4]))
    }
}
SWIFT
xcrun swiftc "$root/UpdateHelper/ArchivePathPolicy.swift" "$root/UpdateHelper/UpdateZIPPreflight.swift" \
    "$root/Services/UpdateReleaseService.swift" "$work/VerifyBeta.swift" -o "$work/verify-beta"
"$work/verify-beta" "$public" "$work/beta-update-manifest.json" "$work/beta-update-manifest.sig" "$work/$base"
mkdir "$out"
cp "$work/$base" "$work/beta-update-manifest.json" "$work/beta-update-manifest.sig" "$out/"
(cd "$out"; shasum -a 256 "$base" beta-update-manifest.{json,sig} > BETA-UPDATE-SHA256SUMS.txt
 shasum -a 256 -c BETA-UPDATE-SHA256SUMS.txt)

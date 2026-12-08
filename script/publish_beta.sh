#!/usr/bin/env bash
# Publish the independently signed exact Beta build. The Stable channel is untouched.
set -euo pipefail
[[ "$GITHUB_EVENT_NAME" == workflow_dispatch && "$GITHUB_REF" == refs/heads/dev/dot ]]
[[ "$BETA_FINAL_ARTIFACT_ACCEPTED" == true && "$BETA_CANDIDATE_RUN_ID" =~ ^[1-9][0-9]*$ ]]
[[ "$BETA_ACCEPTED_DMG_SHA256" =~ ^[0-9a-f]{64}$ && "$BETA_ACCEPTED_MANIFEST_SHA256" =~ ^[0-9a-f]{64}$ ]]
[[ "$GITHUB_REPOSITORY" == LSJOP/helldivers2-fx-launcher && "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ ]]
BETA_VERSION="$(sed -n 's/^HD2_BETA_RELEASE_VERSION = //p' native-app/Config/Updates.xcconfig)"
[[ "$BETA_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*$ ]]
[[ "HD2_BETA_RELEASE_VERSION = $BETA_VERSION" == "$(grep '^HD2_BETA_RELEASE_VERSION = ' native-app/Config/Updates.xcconfig)" ]]
[[ "$(git rev-parse HEAD)" == "$GITHUB_SHA" ]]
[[ "$(gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/dev/dot" --jq '.object.sha')" == "$GITHUB_SHA" ]]
tag="v$BETA_VERSION"
repo="$GITHUB_REPOSITORY"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Fail closed on authorization/network failures instead of treating them as absence.
absent() {
    if gh api "$1" >/dev/null 2>"$tmp/api-error"; then return 1; fi
    if grep -q 'HTTP 404' "$tmp/api-error"; then return 0; fi
    cat "$tmp/api-error" >&2
    exit 1
}
if ! absent "repos/$repo/releases/tags/$tag" || ! absent "repos/$repo/git/ref/tags/$tag"; then
    echo "Beta $tag already has a release or tag; leaving it untouched."
    exit 0
fi

package="$tmp/package"
signed="$tmp/signed"
gh api "repos/$repo/actions/runs/$BETA_CANDIDATE_RUN_ID" >"$tmp/candidate-run.json"
python3 script/verify_beta_acceptance.py run "$tmp/candidate-run.json" "$BETA_CANDIDATE_RUN_ID" "$GITHUB_SHA"
gh run download "$BETA_CANDIDATE_RUN_ID" --repo "$repo" --name internal-arm64-package --dir "$package"
gh run download "$BETA_CANDIDATE_RUN_ID" --repo "$repo" --name signed-beta-update --dir "$signed"
dmg="HELLDIVERS2-FX-Launcher-$tag-arm64.dmg"
build="$(sed -n 's/^CURRENT_PROJECT_VERSION = //p' native-app/Config/Updates.xcconfig)"
[[ "$build" =~ ^[1-9][0-9]*$ ]]
python3 script/verify_beta_acceptance.py files "$package/$dmg" "$BETA_ACCEPTED_DMG_SHA256"     "$signed/beta-update-manifest.json" "$BETA_ACCEPTED_MANIFEST_SHA256"
python3 script/verify_beta_publication.py "$signed" "$package" native-app/Config/BetaUpdatePublicKey.txt   "$tag" "$GITHUB_SHA" "$build" >"$tmp/signed-asset-names.txt"
[[ -s "$package/beta-update-boundary.txt" ]]
# Derive the public notes from the exact version's reviewed bilingual changelogs.
python3 - "$tag" "$tmp/changes.md" <<'PYNOTES'
from pathlib import Path
import re
import sys

heading = re.compile(r"(?m)^### " + re.escape(sys.argv[1]) + r"[ \t]*$")
sections = []
for filename, title in (("CHANGELOG.zh-CN.md", "简体中文"), ("CHANGELOG.md", "English")):
    book = Path(filename).read_text(encoding="utf-8")
    matches = list(heading.finditer(book))
    if len(matches) != 1:
        raise SystemExit(f"{filename}: expected exactly one {sys.argv[1]} section")
    section = re.split(r"(?m)^#{1,3} ", book[matches[0].end():], maxsplit=1)[0].strip()
    if not section.startswith("- "):
        raise SystemExit(f"{filename}: empty Beta notes")
    sections.append(f"## {title}\n\n{section}")
Path(sys.argv[2]).write_text("\n\n".join(sections) + "\n", encoding="utf-8")
PYNOTES
publish="$tmp/publish"
mkdir "$publish"
cp "$package/$dmg" "$package/SOURCE-COMMIT.txt" "$package/component-size-report.json"    "$package/THIRD_PARTY_NOTICES.md" "$package/proton-je-11.0-20261014-3-corresponding-source.tar.xz"    "$package/component-input-provenance.json" "$publish/"
while IFS= read -r name; do
    [[ "$name" =~ ^[[:alnum:]][[:alnum:]_.-]*$ ]]
    cp "$signed/$name" "$publish/"
done <"$tmp/signed-asset-names.txt"
cp "$signed/BETA-UPDATE-SHA256SUMS.txt" "$publish/"
cd "$publish"
python3 - <<'PYREPORT'
from pathlib import Path
import json
p = Path("component-size-report.json")
size = json.loads(p.read_bytes())
manifest = json.loads(Path("beta-update-manifest.json").read_bytes())
name, full = manifest["archive"], manifest["length"]
assert Path(name).stat().st_size == full
size["artifacts"][name] = {"bytes": full, "expandedBytes": manifest["components"]["targetBytes"]}
size["publishedSignedUpdate"] = {
    "fullArchive": name, "fullArchiveBytes": full,
    "coreArchiveBytes": manifest["components"]["core"]["length"],
    "moduleArchiveBytes": {row["id"]: row["artifact"]["length"] for row in manifest["components"]["modules"]},
    "unchangedInstalledModulesTransferBytes": 0,
}
size["current"]["fullUpdateZIPBytes"] = full
for name_, baseline in size.get("baselines", {}).items():
    if name_ in size.get("deltasByBaseline", {}):
        value = baseline.get("fullUpdateZIPBytes")
        size["deltasByBaseline"][name_]["fullUpdateZIPBytes"] = full - value if isinstance(value,int) else None
if "baseline" in size and "baselineDeltas" in size:
    value = size["baseline"].get("fullUpdateZIPBytes")
    size["baselineDeltas"]["fullUpdateZIPBytes"] = full - value if isinstance(value,int) else None
p.write_text(json.dumps(size, indent=2) + "\n")
PYREPORT
files=(./*)
sha256sum "${files[@]}" > SHA256SUMS.txt
sha256sum --check --strict SHA256SUMS.txt
cat > notes.md <<NOTES
这是独立安装的 Apple Silicon Beta 测试版，不覆盖 Stable。本包通过云端编译、测试及 DMG 挂载检查。具体本地验证范围见下方版本说明。
此 Beta 的应用为 ad-hoc 签名，未经 Apple 公证；更新资源另经独立 Beta Ed25519 签名。Beta.4 和更早版本没有该公钥，需用 DMG 手动升级一次；之后的受信任 Beta 可检查并安装同通道的更高版本。不影响 Stable。

Independent Apple Silicon Beta; it does not replace Stable. Cloud build, fixtures and DMG mounting were checked. See the release notes below for the scope of any local verification.
The App is ad-hoc signed and not Apple notarized. Update assets use an independent Beta Ed25519 signature. Beta.4 and earlier need a one-time manual DMG install to establish trust; a trusted Beta can install newer compatible Beta updates only. The Stable feed is unchanged.

$(cat "$tmp/changes.md")

Source: $GITHUB_SHA
Build and signing: https://github.com/$repo/actions/runs/$BETA_CANDIDATE_RUN_ID
Accepted artifact publication: https://github.com/$repo/actions/runs/$GITHUB_RUN_ID
NOTES

# Check the branch again after downloads and verification to reject stale candidates.
[[ "$(gh api "repos/$repo/git/ref/heads/dev/dot" --jq '.object.sha')" == "$GITHUB_SHA" ]]
# Create the immutable tag explicitly at the verified commit; no update/force path.
gh api --method POST "repos/$repo/git/refs" -f "ref=refs/tags/$tag" -f "sha=$GITHUB_SHA" >/dev/null
# Upload while draft to avoid exposing a partial public release.
gh release create "$tag" "${files[@]}" SHA256SUMS.txt \
    --repo "$repo" --verify-tag --draft --prerelease --latest=false --title "$tag Beta" --notes-file notes.md
gh release edit "$tag" --repo "$repo" --draft=false --prerelease=true --latest=false
gh release view "$tag" --repo "$repo" --json isPrerelease,isDraft,url \
    --jq 'if .isPrerelease and (.isDraft|not) then .url else error("Beta release status mismatch") end'

#!/usr/bin/env bash
# Publish a tested Beta with manual installation without touching the Stable channel.
set -euo pipefail
[[ "$GITHUB_EVENT_NAME" == push && "$GITHUB_REF" == refs/heads/dev/dot ]]
[[ "$GITHUB_REPOSITORY" == LSJOP/helldivers2-fx-launcher && "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ ]]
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

gh run download "$GITHUB_RUN_ID" --repo "$repo" --name internal-arm64-package --dir "$tmp"
dmg="HELLDIVERS2-FX-Launcher-$tag-arm64.dmg"
zip="HELLDIVERS2-FX-Launcher-$tag-arm64.zip"
# Derive the public notes from the exact version's reviewed bilingual changelogs.
python3 - "$tag" "$tmp/changes.md" <<'PYNOTES'
from pathlib import Path
import re
import sys

heading = re.compile(r"(?m)^### " + re.escape(sys.argv[1]) + r"[ \t]*$")
sections = []
for filename, title in (("CHANGELOG.zh-CN.md", "更新内容"), ("CHANGELOG.md", "Changes")):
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
cd "$tmp"
[[ "$(cat SOURCE-COMMIT.txt)" == "$GITHUB_SHA" ]]
[[ -s "$dmg" && -s "$zip" && -s component-size-report.json && -s beta-update-boundary.txt ]]
python3 - "$dmg" "$zip" <<'PY'
from pathlib import Path
import re
import sys

lines = Path("SHA256SUMS.txt").read_text().splitlines()
files = []
for line in lines:
    match = re.fullmatch(r"[0-9a-f]{64} [ *]\./([^/]+)", line)
    assert match, line
    files.append(match.group(1))
assert sorted(files) == sorted(sys.argv[1:])
PY
sha256sum --check --strict SHA256SUMS.txt
cat > notes.md <<NOTES
这是独立安装的 Apple Silicon Beta 测试版，不覆盖 Stable。本包通过云端编译、测试及 DMG 挂载检查。具体本地验证范围见下方版本说明。
此 Beta 为 ad-hoc 签名，未经 Apple 公证。请使用 DMG 手动安装；ZIP 仅为手动分发包。本版可检查 Beta 更新，但不支持应用内安装；不影响 Stable 更新。

Independent Apple Silicon Beta; it does not replace Stable. Cloud build, fixtures and DMG mounting were checked. See the release notes below for the scope of any local verification.
Ad-hoc signed, not Apple notarized. Install manually via DMG; the ZIP is a manual distribution archive. This build checks for Beta releases but cannot install updates in-app. The Stable update feed is unchanged.

$(cat changes.md)

Source: $GITHUB_SHA
CI: https://github.com/$repo/actions/runs/$GITHUB_RUN_ID
NOTES

# Create the immutable tag explicitly at the verified commit; no update/force path.
gh api --method POST "repos/$repo/git/refs" -f "ref=refs/tags/$tag" -f "sha=$GITHUB_SHA" >/dev/null
# Upload while draft to avoid exposing a partial public release.
gh release create "$tag" "$dmg" "$zip" SHA256SUMS.txt SOURCE-COMMIT.txt component-size-report.json \
    --repo "$repo" --verify-tag --draft --prerelease --latest=false --title "$tag Beta" --notes-file notes.md
gh release edit "$tag" --repo "$repo" --draft=false --prerelease=true --latest=false
gh release view "$tag" --repo "$repo" --json isPrerelease,isDraft,url \
    --jq 'if .isPrerelease and (.isDraft|not) then .url else error("Beta release status mismatch") end'

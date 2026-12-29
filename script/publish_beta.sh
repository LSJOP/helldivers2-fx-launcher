#!/usr/bin/env bash
# Publish the independently signed exact Beta build. The Stable channel is untouched.
set -euo pipefail
[[ "$GITHUB_EVENT_NAME" == workflow_dispatch && "$GITHUB_REF" == refs/heads/dev/dot ]]
[[ "$BETA_FINAL_ARTIFACT_ACCEPTED" == true && "$BETA_CANDIDATE_RUN_ID" =~ ^[1-9][0-9]*$ ]]
[[ "$BETA_ACCEPTED_DMG_SHA256" =~ ^[0-9a-f]{64}$ && "$BETA_ACCEPTED_MANIFEST_SHA256" =~ ^[0-9a-f]{64}$ ]]
[[ "$GITHUB_REPOSITORY" == LSJOP/helldivers2-fx-launcher && "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ ]]
if grep -Eq '^HD2_BETA_STAGE_ONLY[[:space:]]*=[[:space:]]*YES[[:space:]]*$' native-app/Config/Updates.xcconfig; then
    echo "Staged Beta source is not eligible for release publication" >&2
    exit 1
fi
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
python3 script/verify_beta_acceptance.py run "$tmp/candidate-run.json" "$BETA_CANDIDATE_RUN_ID" "$GITHUB_SHA" "$BETA_VERSION"
gh run download "$BETA_CANDIDATE_RUN_ID" --repo "$repo" --name internal-arm64-package --dir "$package"
gh run download "$BETA_CANDIDATE_RUN_ID" --repo "$repo" --name signed-beta-update --dir "$signed"
dmg="HELLDIVERS2-FX-Launcher-$tag-arm64.dmg"
build="$(sed -n 's/^CURRENT_PROJECT_VERSION = //p' native-app/Config/Updates.xcconfig)"
[[ "$build" =~ ^[1-9][0-9]*$ ]]
python3 script/verify_beta_acceptance.py files "$package/$dmg" "$BETA_ACCEPTED_DMG_SHA256"     "$signed/beta-update-manifest.json" "$BETA_ACCEPTED_MANIFEST_SHA256"
python3 script/verify_beta_publication.py "$signed" "$package" native-app/Config/BetaUpdatePublicKey.txt   "$tag" "$GITHUB_SHA" "$build" >"$tmp/signed-asset-names.txt"
[[ -s "$package/beta-update-boundary.txt" ]]
# Use the one reviewed bilingual summary already bound to the verified manifest.
python3 native-app/script/beta_release_notes.py "$tag" "$signed/beta-update-manifest.json" "$tmp/changes.md"
publish="$tmp/publish"
mkdir "$publish"
cp "$package/$dmg" "$package/SOURCE-COMMIT.txt" "$package/component-size-report.json"    "$package/THIRD_PARTY_NOTICES.md" "$package/proton-je-11.0-20261014-3-corresponding-source.tar.xz"    "$package/component-input-provenance.json" "$publish/"
while IFS= read -r name; do
    [[ "$name" =~ ^[[:alnum:]][[:alnum:]_.-]*$ ]]
    cp "$signed/$name" "$publish/"
done <"$tmp/signed-asset-names.txt"
cp "$signed/BETA-UPDATE-SHA256SUMS.txt" "$publish/"
# Optional, reviewed screenshots from the exact release commit. Keep these
# independent from the OTA payload and identify fixture statistics explicitly.
shots_dir="docs/images/reviews/$tag"
screenshots=""
if [[ -f "$shots_dir/wings-game-performance.jpg" && -f "$shots_dir/wings-theme-controls.jpg" ]]; then
    cp "$shots_dir/wings-game-performance.jpg" "$shots_dir/wings-theme-controls.jpg" "$publish/"
    screenshots="湮灭之翼实窗 / Wings of Annihilation (Mac UI review; fixture FPS): [Game Performance](https://github.com/$repo/blob/$GITHUB_SHA/$shots_dir/wings-game-performance.jpg) · [Theme controls](https://github.com/$repo/blob/$GITHUB_SHA/$shots_dir/wings-theme-controls.jpg)"
fi
if [[ "$tag" == v1.6.1-beta.15 ]]; then
  proton_source="$(python3 -I -B -c 'import sys; sys.path.insert(0, "script"); import metalfx_release_gate as gate; print(gate.build_binding()["reviewedSource"]["commit"])')"
fi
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
此 Beta 的应用为 ad-hoc 签名，未经 Apple 公证；更新资源另经独立 Beta Ed25519 签名。没有内置 Beta 公钥的旧构建需用 DMG 手动升级一次；已内置该公钥的 Beta 可检查并安装同通道的更高版本。不影响 Stable。

Independent Apple Silicon Beta; it does not replace Stable. Cloud build, fixtures and DMG mounting were checked. See the release notes below for the scope of any local verification.
The App is ad-hoc signed and not Apple notarized. Update assets use an independent Beta Ed25519 signature. Older builds without the pinned Beta public key need a one-time manual DMG install. Builds with the key can check for and install newer compatible Beta updates. The Stable feed is unchanged.

$(cat "$tmp/changes.md")

$screenshots

完整更新日志：[简体中文](https://github.com/$repo/blob/$GITHUB_SHA/CHANGELOG.zh-CN.md) · [English changelog](https://github.com/$repo/blob/$GITHUB_SHA/CHANGELOG.md)

Source: $GITHUB_SHA
Build and signing: https://github.com/$repo/actions/runs/$BETA_CANDIDATE_RUN_ID
Accepted artifact publication: https://github.com/$repo/actions/runs/$GITHUB_RUN_ID
NOTES

if [[ "$tag" == v1.6.1-beta.15 ]]; then
  # Verify the delivery, unchanged host and current Metal source revisions.
  for source in "$proton_source" 127635eec3ec4494da3af9442dc71f20f45cb4ee 6feee1f35b7f6264d1d69ad39fcc17ecc6083676; do
    gh api "repos/LSJOP/Proton-FX/commits/$source" --jq .sha | grep -qx "$source"
  done
  cat >> notes.md <<FXFG_UNIFIED

### MetalFX 部署和限制 / Deployment and limits

启动器内置 Proton-FX Compatible 0.3.3-beta.2 和 FXFG 0.1.0-beta.5，无需单独下载。打开帧率详情中的 MetalFX 开关后，启动器会选择 Proton-FX 与 DX11/DXMT。若当前游戏需要切换环境，请退出游戏后从启动器再次启动。关闭插帧会保留 DX11/DXMT。

The launcher includes Proton-FX Compatible 0.3.3-beta.2 and FXFG 0.1.0-beta.5 in one package. Turn on MetalFX in frame rate details to select Proton-FX and DX11/DXMT. If the running game needs a different configuration, exit the game and launch it again through the launcher. Turning MetalFX off keeps DX11/DXMT.

首次访问外置磁盘时，macOS 可能会请求授权。实验性画质优先模式在快速转镜或近距离遮挡时仍可能出现块状伪影。退出游戏时仍可能出现已知的 DXMT 错误提示。

macOS may request permission the first time you access an external drive. Experimental Quality mode may show block artifacts during fast camera movement or close occlusion. The known DXMT error may still appear when you quit the game.

[Metal 源码 / Metal source](https://github.com/LSJOP/Proton-FX/tree/6feee1f35b7f6264d1d69ad39fcc17ecc6083676) · [主机源码 / Host source](https://github.com/LSJOP/Proton-FX/tree/127635eec3ec4494da3af9442dc71f20f45cb4ee) · [安装器、调度器与组件清单 / Installer, dispatcher and component lock](https://github.com/LSJOP/Proton-FX/tree/$proton_source) · [Wine 源码 / Wine source](https://github.com/LSJOP/Proton-FX/releases/download/v0.3.2/wine-source-v0.3.2.tar.gz) · [渲染组件源码 / Renderer source](https://github.com/fxgl/steamac/releases/download/v1.10.1/FX-Steam-Launcher-1.10.1-gpl-sources.tar)
FXFG_UNIFIED
fi

if [[ "$tag" == v1.6.1-beta.10 ]]; then
  # The unchanged Guest libraries still use the Beta.8 corresponding source.
  gh api repos/LSJOP/Proton-FX/commits/576e13fa6d348b135d2394432a4163eeb1976be0 --jq .sha | grep -qx 576e13fa6d348b135d2394432a4163eeb1976be0
  cat >> notes.md <<'FXFG_HOST'

### MetalFX 部署和限制 / Deployment and limits

安装或升级时请先退出游戏，再选择 Proton-FX。启动器内置 [Compatible 0.3.3-beta.1 统一包](https://github.com/LSJOP/Proton-FX/releases/tag/compatible-v0.3.3-beta.1)，自动迁移 0.3.2 和旧组件选择。无需另装 FXFG。原有回滚资料保留。帧率详情中的 MetalFX 默认关闭，首次开启使用性能优先。实验画质模式在快速转镜及遮挡时仍可能出现块状伪影。

Close the game before selecting Proton-FX to install or upgrade. The launcher includes Compatible 0.3.3-beta.1 and migrates 0.3.2 and legacy component selections. No separate FXFG download is needed. Rollback data is retained. MetalFX starts off in the frame rate details and defaults to Performance when enabled. Experimental Quality can still show block artifacts during fast pans or occlusion.

首次开启会校验 FX 1.12.1 和组件清单。安装器复用完整的 Compatible 组件，缺失或损坏时进行修复。替换后的校验若失败，会恢复原目录。关闭插帧保留 DX11/DXMT。仍可能出现瞬时零回执、目标时间预测偏差和 DXMT 退出异常。

First use checks FX 1.12.1 and the component inventory. The installer reuses intact Compatible files, repairs missing or damaged components and restores the previous directory if verification fails after replacement. Switching off frame generation keeps DX11/DXMT. Occasional zero display timestamps, timing prediction errors and the known DXMT exit issue remain.

[Metal 源码 / Metal source](https://github.com/LSJOP/Proton-FX/tree/6feee1f35b7f6264d1d69ad39fcc17ecc6083676) · [主机源码 / Host source](https://github.com/LSJOP/Proton-FX/tree/576e13fa6d348b135d2394432a4163eeb1976be0) · [安装器与组件清单 / Installer and component lock](https://github.com/LSJOP/Proton-FX/tree/fa2c5d4b7e10d06ff1c4a19ed46f55e9a79e829e) · [Wine 源码 / Wine source](https://github.com/LSJOP/Proton-FX/releases/download/v0.3.2/wine-source-v0.3.2.tar.gz) · [渲染组件源码 / Renderer source](https://github.com/fxgl/steamac/releases/download/v1.10.1/FX-Steam-Launcher-1.10.1-gpl-sources.tar)
FXFG_HOST
fi

if [[ "$tag" == v1.6.1-beta.8 || "$tag" == v1.6.1-beta.10 || "$tag" == v1.6.1-beta.11 || "$tag" == v1.6.1-beta.12 || "$tag" == v1.6.1-beta.13 || "$tag" == v1.6.1-beta.14 || "$tag" == v1.6.1-beta.15 ]]; then
  # Keep corresponding source available at the same publication as the binaries.
  cat >> notes.md <<'FXFG_SOURCE'

### FXFG 对应源码与许可证 / Corresponding source and notices

[Guest 对应源码 / Guest corresponding source archive](https://github.com/LSJOP/Proton-FX/archive/c358f4f3b7ac226256607bd49eefa5ca17aee169.tar.gz) · [源码与通知说明 / Source and notices](https://github.com/LSJOP/Proton-FX/tree/c358f4f3b7ac226256607bd49eefa5ca17aee169)
FXFG_SOURCE
fi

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

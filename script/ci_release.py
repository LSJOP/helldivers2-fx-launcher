"""Verify Stable assets on macOS, then publish only the verified draft."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from sync_stable_release import (
    BASE, REPO, ROOT, TAG, release_for, run, sha256_file, updated_readme,
    validate_release, verify_public_asset,
)


def version_order(tag):
    match = TAG.fullmatch(tag)
    if not match:
        raise ValueError("Expected a stable vMAJOR.MINOR.PATCH tag")
    return tuple(map(int, match.groups()))


def pinned_commit(tag):
    commit = run("git", "rev-parse", f"refs/tags/{tag}^{{commit}}")
    subprocess.run(["git", "merge-base", "--is-ancestor", commit, "HEAD"], cwd=ROOT, check=True)
    return commit


def release_snapshot(release):
    fields = ("id", "name", "state", "size", "digest", "browser_download_url")
    return {
        "id": release["id"], "tag": release["tag_name"], "draft": release["draft"],
        "updated": release["updated_at"],
        "assets": sorted([asset[key] for key in fields] for asset in release["assets"]),
    }


def published_manifest(release, directory):
    asset = "update-manifest.json"
    run("gh", "release", "download", release["tag_name"], "--repo", REPO, "--pattern", asset,
        "--dir", str(directory))
    path = directory / asset
    digest = "sha256:" + sha256_file(path)
    if [entry["digest"] for entry in release["assets"] if entry["name"] == asset] != [digest]:
        raise ValueError("Latest manifest does not match its GitHub asset digest")
    return json.loads(path.read_bytes())


def readme_changes(version, build, commit):
    dmg = f"HD2FXNative-v{version}-macOS-arm64.dmg"
    return {
        path: updated_readme(path.read_text(), version, build, dmg, commit)
        for path in (ROOT / "README.md", ROOT / "README.zh-CN.md")
    }


def verify_release():
    tag = os.environ["RELEASE_TAG"]
    version = version_order(tag)
    mode = os.environ["RELEASE_MODE"]
    commit = pinned_commit(tag)
    if os.environ.get("TAG_EVENT_SHA") and run("git", "rev-parse", os.environ["TAG_EVENT_SHA"] + "^{commit}") != commit:
        raise ValueError("Tag changed after dispatch")
    try:
        release = release_for(tag)
    except subprocess.CalledProcessError as error:
        raise SystemExit(f"Stable release data for {tag} is unavailable. If its signed draft was not ready "
                         "at tag push, dispatch publish on main after the upload.") from error
    if release["tag_name"] != tag or release["prerelease"]:
        raise ValueError("Expected the requested Stable release")
    latest = release_for(None)
    if mode == "sync" and latest["tag_name"] != tag:
        print("Published release is outside Latest. README sync skipped.")
        return
    if mode == "publish" and not release["draft"]:
        if latest["tag_name"] != tag:
            raise ValueError("Refusing to republish an existing Stable release")
        print("This release is already published. Verifying and resuming README sync.")
    publishing = mode == "publish" and release["draft"]
    if publishing and version <= version_order(latest["tag_name"]):
        raise ValueError("The new Stable version must increase")

    with tempfile.TemporaryDirectory(prefix="hd2-stable-ci-") as temp:
        directory = Path(temp)
        source_config = "native-app/Config/Updates.xcconfig"
        latest_commit = pinned_commit(latest["tag_name"])
        extract_key = r"(?m)^HD2_UPDATE_PUBLIC_KEY\s*=\s*(\S+)\s*$"
        key = re.search(extract_key, run("git", "show", f"{commit}:{source_config}"))[1]
        latest_key = re.search(extract_key, run("git", "show", f"{latest_commit}:{source_config}"))[1]
        if key != latest_key:
            raise ValueError("The tagged update key differs from the current Stable trust root")

        required_patterns = ("*.zip", "*.dmg", "update-manifest*", "SHA256SUMS.txt", "THIRD_PARTY_NOTICES.md")
        arguments = [argument for pattern in required_patterns for argument in ("--pattern", pattern)]
        run("gh", "release", "download", tag, "--repo", REPO, "--dir", temp, *arguments)
        value, build, _ = validate_release(release, directory)
        # Today's full releases carry corresponding source. Reuse their inputs to
        # exercise the draft-only distribution gates without touching publication.
        has_source = any(asset["name"].endswith("-corresponding-source.tar.xz") for asset in release["assets"])
        verify_inventory(release, directory, commit, strict=publishing or
                         (mode == "verify" and (release["draft"] or has_source)))
        if publishing:
            prior = directory / "previous"
            prior.mkdir()
            old = published_manifest(latest, prior)
            if int(build) <= int(old["build"]):
                raise ValueError("Stable build number must increase")
        component_manifest = directory / "update-manifest-v3.json"
        if not component_manifest.exists():
            component_manifest = directory / "update-manifest.json"
        components = json.loads(component_manifest.read_bytes()).get("components", {})
        for module in components.get("modules", []):
            url = module["artifact"]["url"]
            if not url.startswith(f"{BASE}/download/{tag}/"):
                verify_public_asset(url)
        changes = readme_changes(value, build, commit)
        if not release["draft"]:
            check_urls(release)
            if mode == "verify" and latest["tag_name"] == tag and any(
                path.read_text() != updated for path, updated in changes.items()
            ):
                raise ValueError("Latest README download fields are out of date")

    for check in ("script/check_docs.py", "native-app/script/check_readme_screenshots.py",
                  "native-app/script/check_localization.py"):
        arguments = ["--allow-pending-tag"] if check == "script/check_docs.py" and not publishing else []
        subprocess.run([sys.executable, check, *arguments], cwd=ROOT, check=True)
    print(f"Verified {tag} build {build} and Ed25519 update signatures")
    if mode != "verify":
        receipt = dict(snapshot=release_snapshot(release), commit=commit, build=build, latest=latest["tag_name"])
        with open(os.environ["GITHUB_OUTPUT"], "a") as output:
            print("receipt=" + json.dumps(receipt, separators=(",", ":")), file=output)


def verify_inventory(release, directory, commit, strict):
    assets = {asset["name"]: asset for asset in release["assets"]}
    sums = {}
    for line in (directory / "SHA256SUMS.txt").read_text().splitlines():
        match = re.fullmatch(r"([a-f0-9]{64})\s+\*?(?:\./)?([A-Za-z0-9_.-]+)", line)
        if not match or match[2] in sums:
            raise ValueError("Invalid checksum inventory")
        sums[match[2]] = match[1]
    for name, digest in sums.items():
        if assets[name]["digest"] != "sha256:" + digest:
            raise ValueError(f"GitHub asset digest differs from checksum inventory for {name}")
    if strict and set(sums) != set(assets) - {"SHA256SUMS.txt"}:
        raise ValueError("The draft checksum inventory must cover every asset")
    for name, asset in assets.items():
        downloaded = directory / name
        if downloaded.is_file() and ("sha256:" + sha256_file(downloaded) != asset["digest"]
                                     or downloaded.stat().st_size != asset["size"]):
            raise ValueError(f"Downloaded asset differs from GitHub digest for {name}")
    if strict:
        approval_path = "native-app/Resources/distribution-approvals-v1.json"
        approvals = json.loads(run("git", "show", f"{commit}:{approval_path}"))
        verify_distribution(release["tag_name"], directory, assets, approvals, commit)


def verify_distribution(tag, directory, assets, approvals, commit):
    required = {"update-manifest-v3.json", "update-manifest-v3.sig", "THIRD_PARTY_NOTICES.md"}
    proton = next(item for item in approvals["components"] if item["id"] == "proton-je")
    source = proton["correspondingSourceArchive"]
    required.add(source)
    if not required.issubset(assets):
        raise ValueError("Missing approved distribution materials")
    if (assets[source]["size"] != proton["correspondingSourceBytes"]
            or assets[source]["digest"] != "sha256:" + proton["correspondingSourceSHA256"]):
        raise ValueError("Corresponding source differs from the approved inventory")
    notices = run("git", "show", f"{commit}:THIRD_PARTY_NOTICES.md")
    if (directory / "THIRD_PARTY_NOTICES.md").read_text().strip() != notices:
        raise ValueError("Release notices differ from the tagged source")
    subprocess.run(["bash", str(ROOT / "script/verify_release_bundle.sh"), str(directory), tag, commit], check=True)


def check_urls(release):
    for asset in release["assets"]:
        url = f"{BASE}/download/{release['tag_name']}/{asset['name']}"
        if asset["state"] != "uploaded" or asset["browser_download_url"] != url:
            raise ValueError("Invalid published asset state or URL")
        verify_public_asset(url)


def apply_release():
    receipt = json.loads(os.environ["RECEIPT"])
    snapshot = receipt["snapshot"]
    tag = snapshot["tag"]
    version_order(tag)
    release = release_for(tag)
    if receipt["commit"] != pinned_commit(tag):
        raise ValueError("The tag changed after verification")
    if snapshot != release_snapshot(release) or release["prerelease"]:
        raise ValueError("Release changed after verification. Rerun the whole workflow.")
    changes = readme_changes(tag[1:], receipt["build"], receipt["commit"])
    if release["draft"]:
        latest = release_for(None)["tag_name"]
        if (os.environ["RELEASE_MODE"] != "publish" or latest != receipt["latest"]
                or version_order(tag) <= version_order(latest)):
            raise ValueError("Stable publication prerequisites changed")
        release_id = snapshot["id"]
        release = json.loads(run("gh", "api", "--method", "PATCH", f"repos/{REPO}/releases/{release_id}",
                                 "-F", "draft=false", "-f", "make_latest=true"))
        if release["draft"] or release_snapshot(release)["assets"] != snapshot["assets"]:
            raise ValueError("Published assets differ from verified draft")
    if release_for(None)["tag_name"] != tag:
        raise ValueError("README sync requires the verified release to be Latest")
    check_urls(release)
    for path, updated in changes.items():
        if path.read_text() != updated:
            path.write_text(updated)
    subprocess.run([sys.executable, "script/check_docs.py", "--allow-pending-tag"], cwd=ROOT, check=True)
    print(f"Published Stable release {tag} and its public download links verified")


if __name__ == "__main__":
    if sys.argv[1:] == ["verify"]:
        verify_release()
    elif sys.argv[1:] == ["apply"]:
        apply_release()
    else:
        raise SystemExit("Choose verify or apply")

#!/usr/bin/env python3
"""Create schema-3 artifacts from an already signed target App in private staging."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BUNDLE_ID = "com.lsjop.helldivers2fx.native.phase1"
REPOSITORY = "https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/"
MAX_BYTES = 2_147_483_648
DESTINATIONS = {
    "rf-fex": "Contents/Resources/Deployment/RF-FEX",
    "proton-je": "Contents/Resources/Deployment/Proton-JE",
}


def digest(path):
    with path.open("rb") as source:
        sha = hashlib.sha256()
        for chunk in iter(lambda: source.read(1_048_576), b""):
            sha.update(chunk)
        return sha.hexdigest()


def inventory(directory, ignored=()):
    records = []
    size = 0
    for path in directory.rglob("*"):
        name = path.relative_to(directory).as_posix()
        if any(name == item or name.startswith(item + "/") for item in ignored):
            continue
        info = path.lstat()
        if stat.S_ISLNK(info.st_mode):
            target = os.readlink(path)
            size += len(target.encode())
            payload = "l\0" + target
        elif stat.S_ISDIR(info.st_mode):
            payload = "d"
        elif stat.S_ISREG(info.st_mode):
            size += info.st_size
            payload = f"f\0{info.st_size}\0{digest(path)}"
        else:
            raise ValueError("Unexpected file type in target")
        if size > MAX_BYTES or info.st_mode & 0o7000:
            raise ValueError("Invalid target inventory")
        records.append((name.encode(), f"{name}\0{info.st_mode & 0o777}\0{payload}\0".encode()))
    if not records or len(records) >= 19_999:
        raise ValueError("Invalid target entry count")
    sha = hashlib.sha256()
    for _, record in sorted(records):
        sha.update(record)
    return sha.hexdigest(), size


def zip_app(app, destination):
    subprocess.run(["/usr/bin/ditto", "-c", "-k", "--norsrc", "--keepParent", str(app), str(destination)], check=True)
    if not 0 < destination.stat().st_size <= MAX_BYTES:
        raise ValueError("Archive length exceeds protocol limit")
    with zipfile.ZipFile(destination) as packed:
        if sum(item.file_size for item in packed.infolist()) > MAX_BYTES:
            raise ValueError("Expanded archive exceeds protocol limit")


def asset(path, tag):
    with zipfile.ZipFile(path) as packed:
        expanded = sum(item.file_size for item in packed.infolist())
    return dict(url=f"{REPOSITORY}{tag}/{path.name}", length=path.stat().st_size,
                sha256=digest(path), expandedBytes=expanded)


def reusable_assets(previous, info):
    if previous is None:
        return {}
    stem = "update-manifest-v3" if (previous / "update-manifest-v3.json").is_file() else "update-manifest"
    manifest_path = previous / (stem + ".json")
    if manifest_path.stat().st_size > 65_536:
        raise ValueError("Previous manifest exceeds the protocol limit")
    old = json.loads(manifest_path.read_bytes())
    subprocess.run(["/usr/bin/swift", str(ROOT.parent / "script/verify_stable_signatures.swift"),
                    str(previous), info["SUPublicEDKey"], old["archive"], stem], check=True)
    if old["schema"] != 3 or old["bundleID"] != info["CFBundleIdentifier"]:
        raise ValueError("Incompatible previous component catalogue")
    return {item["id"]: item for item in old["components"]["modules"]}


def published_asset(item, expected_name):
    source = item["url"]
    match = re.fullmatch(re.escape(REPOSITORY) +
                         r"(v[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?)/" + re.escape(expected_name), source)
    if not match or not 0 < item["length"] <= MAX_BYTES:
        raise ValueError("Invalid previous component URL or length")
    release = json.loads(subprocess.check_output(["gh", "api",
        "repos/LSJOP/helldivers2-fx-launcher/releases/tags/" + match[1]], text=True))
    matches = [entry for entry in release["assets"] if entry["name"] == expected_name]
    if (release["tag_name"] != match[1] or release["draft"] or len(matches) != 1
            or matches[0]["browser_download_url"] != source or matches[0]["size"] != item["length"]
            or matches[0]["state"] != "uploaded" or matches[0].get("digest") != "sha256:" + item["sha256"]):
        raise ValueError("Referenced previous component bytes are unavailable")
    return item


def sign(output, stem, key, info, archive):
    operator = ROOT / "script/update_signing.swift"
    public_key = subprocess.check_output(["/usr/bin/swift", str(operator), "public", str(key)], text=True).strip()
    if public_key != info.get("SUPublicEDKey"):
        raise ValueError("Signing key does not match the App trust root")
    signature = subprocess.check_output(["/usr/bin/swift", str(operator), "sign", str(key),
                                         str(output / (stem + ".json"))], text=True)
    (output / (stem + ".sig")).write_text(signature)
    subprocess.run(["/usr/bin/swift", str(ROOT.parent / "script/verify_stable_signatures.swift"),
                    str(output), public_key, archive.name, stem], check=True)


def sign_manifests(directory, manifest, info, key, legacy=True):
    full = directory / manifest["archive"]
    stem = "update-manifest-v3" if legacy else "update-manifest"
    sign(directory, stem, key, info, full)
    if legacy and manifest["channel"] == "stable" and manifest["length"] <= 536_870_912:
        old = {name: value for name, value in manifest.items() if name != "components"}
        old["schema"] = 2
        old["archiveEdSignature"] = subprocess.check_output(
            ["/usr/bin/swift", str(ROOT / "script/update_signing.swift"), "sign", str(key), str(full)],
            text=True).strip()
        (directory / "update-manifest.json").write_text(json.dumps(old, sort_keys=True, separators=(",", ":")) + "\n")
        sign(directory, "update-manifest", key, info, full)


def finalize(directory, key):
    versioned = directory / "update-manifest-v3.json"
    manifest = json.loads(versioned.read_bytes())
    commit = subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True).strip()
    if (manifest["schema"] != 3 or manifest["bundleID"] != BUNDLE_ID or manifest["sourceCommit"] != commit
            or manifest["channel"] != "stable" or not re.fullmatch(r"\d+\.\d+\.\d+", manifest["version"])
            or manifest["archive"] != f'HD2FXNative-v{manifest["version"]}-arm64.zip'):
        raise ValueError("Unsigned preparation must match the exact Stable source checkout")
    full = directory / manifest["archive"]
    if full.stat().st_size != manifest["length"] or digest(full) != manifest["sha256"]:
        raise ValueError("Prepared archive differs from its manifest")
    public = re.search(r"(?m)^HD2_UPDATE_PUBLIC_KEY\s*=\s*(\S+)\s*$",
                       (ROOT / "Config/Updates.xcconfig").read_text())[1]
    subprocess.run(["bash", str(ROOT.parent / "script/verify_release_bundle.sh"), str(directory),
                    "v" + manifest["version"], commit], check=True)
    sign_manifests(directory, manifest, {"SUPublicEDKey": public}, key)
    artifacts = sorted(path for path in directory.iterdir() if path.is_file() and path.name != "SHA256SUMS.txt")
    (directory / "SHA256SUMS.txt").write_text("".join(f"{digest(path)}  {path.name}\n" for path in artifacts))


def create_dmg(app, output, tag):
    image = output / f"HELLDIVERS2-FX-Launcher-{tag}-arm64.dmg"
    with tempfile.TemporaryDirectory(dir=output) as staging:
        folder = Path(staging)
        subprocess.run(["/usr/bin/ditto", str(app), str(folder / "HELLDIVERS 2 FX Launcher.app")], check=True)
        (folder / "Applications").symlink_to("/Applications")
        subprocess.run(["/usr/bin/hdiutil", "create", "-srcfolder", str(folder), "-format", "UDZO",
                        "-volname", "HELLDIVERS 2 FX Launcher", str(image)], check=True)
    return image


def bridge(app, output, minimum, signing_key, make_dmg):
    with (app / "Contents/Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    version = info["CFBundleShortVersionString"]
    build = int(info["CFBundleVersion"])
    if (app.resolve() != app or app.name != "HD2FXNative.app" or not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version)
            or not 0 < minimum < build or info.get("CFBundleIdentifier") != BUNDLE_ID or not signing_key):
        raise ValueError("A signed stable transition App and the pinned signing key are required")
    subprocess.run([str(ROOT / "script/check_release_bundle.sh"), str(app)], check=True)
    resources = app / "Contents/Resources"
    retired = resources / "Deployment/SteamLinuxRuntime_4"
    if retired.exists() or retired.is_symlink():
        raise ValueError("Steam-managed Runtime cannot be packaged as an App update")
    with (resources / "BuildMetadata.json").open() as f:
        meta = json.load(f)
    commit = subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True).strip()
    if (meta["commit"] != commit or meta["version"] != version or str(meta["build"]) != str(build)
            or meta["configuration"] != "Release" or meta["source_dirty"]):
        raise ValueError("App build does not match the clean release source")
    tag = "v" + version
    output.mkdir(mode=0o700)
    try:
        archive = output / f"HD2FXNative-{tag}-arm64.zip"
        subprocess.run([str(ROOT / "script/package_update_zip.sh"), str(app), str(archive)], check=True)
        archive_asset = asset(archive, tag)
        if archive_asset["length"] > 536_870_912:
            raise ValueError("Transition archive exceeds the legacy client limit")
        core = output / f"HD2FXNative-{tag}-core-arm64.zip"
        shutil.copyfile(archive, core)
        tree, size = inventory(app)
        with tempfile.TemporaryDirectory(dir=output) as tmp:
            subprocess.run(["/usr/bin/ditto", "-x", "-k", str(core), tmp], check=True)
            assembled = Path(tmp) / app.name
            if inventory(assembled) != (tree, size):
                raise ValueError("Core round trip does not match the target")
            subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(assembled)], check=True)
        if archive_asset["expandedBytes"] != size:
            raise ValueError("Transition archive expansion differs from the target")
        manifest = dict(schema=2, bundleID=BUNDLE_ID, version=version, build=build, channel="stable",
                        platform="macOS", architecture="arm64", minimumSystemVersion=info["LSMinimumSystemVersion"],
                        archive=archive.name, length=archive_asset["length"], sha256=archive_asset["sha256"],
                        sourceCommit=commit)
        signature = subprocess.check_output(["/usr/bin/swift", str(ROOT / "script/update_signing.swift"),
                                             "sign", str(signing_key), str(archive)], text=True).strip()
        (output / "update-manifest.json").write_text(json.dumps(dict(manifest, archiveEdSignature=signature),
                                                                sort_keys=True, separators=(",", ":")) + "\n")
        sign(output, "update-manifest", signing_key, info, archive)
        manifest.update(schema=3, components=dict(protocolVersion=1, minimumBaseBuild=minimum,
                        targetTreeSHA256=tree, targetBytes=size, core=asset(core, tag), modules=[]))
        (output / "update-manifest-v3.json").write_text(json.dumps(manifest, sort_keys=True, separators=(",", ":")) + "\n")
        sign(output, "update-manifest-v3", signing_key, info, archive)
        if make_dmg:
            create_dmg(app, output, tag)
        artifacts = sorted(path for path in output.iterdir() if path.is_file())
        (output / "SHA256SUMS.txt").write_text("".join(f"{digest(path)}  {path.name}\n" for path in artifacts))
        for path in artifacts:
            print(path.name, path.stat().st_size)
    except BaseException:
        shutil.rmtree(output)
        raise


def run(app, output, minimum, local_test, previous=None, dmg=False, signing_key=None, prepare_only=False):
    if local_test:
        return package(app, output, minimum, True, previous, app if dmg else None, signing_key, prepare_only)
    if app.name != "HELLDIVERS 2 FX Launcher.app" or app.resolve() != app or output.exists():
        raise ValueError("A canonical signed App and a new output directory are required")
    subprocess.run([str(ROOT / "script/check_release_bundle.sh"), str(app)], check=True)
    with tempfile.TemporaryDirectory() as stage:
        legacy = Path(stage).resolve() / "HD2FXNative.app"
        make_legacy_variant(app, legacy)
        return package(legacy, output, minimum, False, previous, app if dmg else None, signing_key, prepare_only)


def make_legacy_variant(app, legacy):
    subprocess.run(["/usr/bin/ditto", str(app), str(legacy)], check=True)
    plist = legacy / "Contents/Info.plist"
    info = plistlib.loads(plist.read_bytes())
    if info["CFBundleExecutable"] != "HELLDIVERS 2 FX Launcher" or "HD2LegacyNameMigration" in info:
        raise ValueError("Unexpected canonical bundle identity")
    executable = legacy / "Contents/MacOS" / info["CFBundleExecutable"]
    executable.rename(executable.with_name("HD2FXNative"))
    info.update(CFBundleExecutable="HD2FXNative", HD2LegacyNameMigration=True)
    plist.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
    subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", str(legacy)], check=True)


def package(app, output, minimum, local_test, previous, dmg_app, signing_key, prepare_only):
    if app.name != "HD2FXNative.app" or app.resolve() != app or output.exists():
        raise ValueError("An absolute signed App path and a new output directory are required")
    with (app / "Contents/Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    resources = app / "Contents/Resources"
    retired = resources / "Deployment/SteamLinuxRuntime_4"
    if retired.exists() or retired.is_symlink():
        raise ValueError("Steam-managed Runtime cannot be packaged as an App update")
    if local_test:
        if (info.get("CFBundleIdentifier") != BUNDLE_ID + ".update-test"
            or not re.fullmatch(r"\d+\.\d+\.\d+-update-test\.[1-9]\d*", info["CFBundleShortVersionString"])
            or not output.resolve().is_relative_to(ROOT / "build")
            or any(os.environ.get(name) for name in ("CI", "GITHUB_ACTIONS"))):
            raise ValueError("Private fixtures require the isolated local test identity and ignored build directory")
    else:
        subprocess.run([str(ROOT / "script/check_release_bundle.sh"), str(app), "--legacy-release"], check=True)
        if not signing_key and not prepare_only:
            raise ValueError("Public component updates require the pinned signing key")
    subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    arch = subprocess.check_output(["/usr/bin/lipo", "-archs", str(app / "Contents/MacOS/HD2FXNative")], text=True).strip()
    if arch != "arm64":
        raise ValueError("Expected an arm64 target")
    version = info["CFBundleShortVersionString"]
    if not re.fullmatch(r"\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?", version):
        raise ValueError("Malformed target version")
    build = int(info["CFBundleVersion"])
    if not 0 < minimum < build:
        raise ValueError("Invalid minimum base build")
    tag = "v" + version
    target_hash, target_size = inventory(app)
    catalogue = json.loads((resources / "deployment-components-v1.json").read_text())
    versions = {item["name"]: item["version"] for item in catalogue["bundleArchives"]}
    rf_manifest = resources / "rf-fex-package-v1.json"
    if local_test and not rf_manifest.exists():
        rf_manifest = resources / "Deployment/RF-FEX.manifest.json"
    versions["rf-fex"] = json.loads(rf_manifest.read_text())["version"]
    versions["proton-je"] = versions["Proton-JE"]

    if local_test and previous:
        raise ValueError("Local fixtures cannot reference public assets")
    previous_modules = reusable_assets(previous, info)
    output.mkdir(mode=0o700)
    try:
        full = output / f"HD2FXNative-{tag}-arm64.zip"
        zip_app(app, full)
        full_asset = asset(full, tag)
        if not local_test and full_asset["length"] > 536_870_912:
            raise ValueError("Full update ZIP exceeds the legacy client limit")
        if full_asset["expandedBytes"] != target_size:
            raise ValueError("Full ZIP inventory does not match the signed target")
        with tempfile.TemporaryDirectory(dir=output) as temporary:
            work = Path(temporary)
            core = work / "core" / app.name
            shutil.copytree(app, core, symlinks=True)
            modules = []
            for identifier, relative in DESTINATIONS.items():
                component = app / relative
                tree, unpacked = inventory(component)
                part = work / identifier / app.name
                (part / relative).parent.mkdir(parents=True)
                shutil.move(core / relative, part / relative)
                filename = output / f"{identifier}-{tree}.zip"
                previous_item = previous_modules.get(identifier)
                if previous_item and previous_item["treeSHA256"] == tree:
                    packed = published_asset(previous_item["artifact"], filename.name)
                else:
                    zip_app(part, filename)
                    packed = asset(filename, tag)
                if packed["expandedBytes"] != unpacked:
                    raise ValueError("Component ZIP inventory does not match the signed target")
                modules.append(dict(id=identifier, version=versions[identifier], path=relative,
                                    treeSHA256=tree, artifact=packed))
            core_zip = output / f"HD2FXNative-{tag}-core-arm64.zip"
            zip_app(core, core_zip)
        core_asset = asset(core_zip, tag)
        if core_asset["expandedBytes"] + sum(item["artifact"]["expandedBytes"] for item in modules) != target_size:
            raise ValueError("Core ZIP inventory does not match the signed target")
        with tempfile.TemporaryDirectory(dir=output) as temporary:
            work = Path(temporary)
            assembled = work / app.name
            subprocess.run(["/usr/bin/ditto", "-x", "-k", str(core_zip), str(work)], check=True)
            for item in modules:
                relative = item["path"]
                archive = output / item["artifact"]["url"].rsplit("/", 1)[-1]
                if archive.is_file():
                    stage = work / item["id"]
                    stage.mkdir()
                    subprocess.run(["/usr/bin/ditto", "-x", "-k", str(archive), str(stage)], check=True)
                    installed_part = stage / app.name / relative
                    if inventory(installed_part)[0] != item["treeSHA256"]:
                        raise ValueError("Round-trip component inventory mismatch")
                    shutil.move(installed_part, assembled / relative)
                else:
                    shutil.copytree(app / relative, assembled / relative, symlinks=True)
            if inventory(assembled) != (target_hash, target_size):
                raise ValueError("Round-trip target inventory mismatch")
            subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(assembled)], check=True)
        commit = subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True).strip()
        manifest = dict(schema=3, bundleID=info["CFBundleIdentifier"], version=version, build=build,
                        channel="preview" if "-" in version else "stable", platform="macOS", architecture=arch,
                        minimumSystemVersion=info["LSMinimumSystemVersion"], archive=full.name,
                        length=full_asset["length"], sha256=full_asset["sha256"], sourceCommit=commit,
                        components=dict(protocolVersion=1, minimumBaseBuild=minimum, targetTreeSHA256=target_hash,
                                        targetBytes=target_size, core=core_asset, modules=modules))
        stem = "update-manifest-v3" if not local_test else "update-manifest"
        (output / (stem + ".json")).write_text(json.dumps(manifest, sort_keys=True, separators=(",", ":")) + "\n")
        if signing_key:
            sign_manifests(output, manifest, info, signing_key, legacy=not local_test)
        print(f"App {target_size} bytes, Full ZIP {full.stat().st_size} bytes, Core ZIP {core_zip.stat().st_size} bytes")
        if dmg_app:
            image = create_dmg(dmg_app, output, tag)
            print(f"DMG {image.stat().st_size} bytes")
        artifacts = sorted(path for path in output.iterdir() if path.is_file())
        (output / "SHA256SUMS.txt").write_text("".join(f"{digest(path)}  {path.name}\n" for path in artifacts))
    except BaseException:
        shutil.rmtree(output)
        raise


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "--finalize":
        finalize(Path(sys.argv[2]).absolute(), Path(sys.argv[3]).absolute())
        raise SystemExit(0)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--minimum-base-build", type=int, required=True)
    parser.add_argument("--local-test", action="store_true")
    parser.add_argument("--previous", type=Path, help="Previously signed manifest and signature directory")
    parser.add_argument("--dmg", action="store_true")
    parser.add_argument("--signing-key", type=Path, help="Reviewed existing operator key matching the App trust root")
    parser.add_argument("--prepare-only", action="store_true", help="Prepare unsigned assets for the operator signer")
    parser.add_argument("--bridge", action="store_true", help="Publish two signed manifest schemas without private modules")
    args = parser.parse_args()
    if args.prepare_only and (args.local_test or args.bridge or args.signing_key):
        parser.error("Unsigned preparation is a separate production packaging step")
    if args.bridge:
        if args.local_test or args.previous:
            parser.error("A release bridge cannot use local test or previous component inputs")
        bridge(args.app.absolute(), args.output.absolute(), args.minimum_base_build, args.signing_key, args.dmg)
        raise SystemExit(0)
    run(args.app.absolute(), args.output.absolute(), args.minimum_base_build, args.local_test,
        args.previous, args.dmg, args.signing_key, args.prepare_only)

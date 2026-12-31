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
sys.path.insert(0, str(ROOT / "script"))
from product_identity import (APP, ASSET, BUNDLE_ID, COMPONENT_STEM, LEGACY_ROOT, PRODUCT,
                              canonical, require_names, stable_zip)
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


def reusable_assets(previous, info, stem=None):
    if previous is None:
        return {}
    stem = stem or next((item for item in (COMPONENT_STEM, "update-manifest-v3") if
                 (previous / (item + ".json")).exists() or (previous / (item + ".sig")).exists()), "update-manifest")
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


def sign_manifests(directory, manifest, info, key, migration=True):
    full = directory / manifest["archive"]
    stem = COMPONENT_STEM if migration else "update-manifest"
    sign(directory, stem, key, info, full)
    if migration:
        full = directory / stable_zip("v" + manifest["version"], migration=True)
        if not 0 < full.stat().st_size <= 536_870_912:
            raise ValueError("Migration ZIP exceeds the published client's limit")
        old = {name: value for name, value in manifest.items() if name != "components"}
        old.update(schema=2, archive=full.name, length=full.stat().st_size, sha256=digest(full))
        old["archiveEdSignature"] = subprocess.check_output(
            ["/usr/bin/swift", str(ROOT / "script/update_signing.swift"), "sign", str(key), str(full)],
            text=True).strip()
        (directory / "update-manifest.json").write_text(json.dumps(old, sort_keys=True, separators=(",", ":")) + "\n")
        sign(directory, "update-manifest", key, info, full)


def archive_contents(path, root):
    """Only compare preflighted archives. Bind path, kind, mode and every byte."""
    records = {}
    with zipfile.ZipFile(path) as packed:
        for item in packed.infolist():
            name, sep, relative = item.filename.partition("/")
            if name != root or not sep or relative in records:
                raise ValueError("Unexpected ZIP root or duplicate entry")
            sha = hashlib.sha256()
            with packed.open(item) as stream:
                for chunk in iter(lambda: stream.read(1_048_576), b""):
                    sha.update(chunk)
            if relative:
                records[relative] = (item.external_attr >> 16, item.file_size, sha.hexdigest())
        info = plistlib.loads(packed.read(root + "/Contents/Info.plist"))
        if require_names(info) != PRODUCT or info.get("CFBundleIdentifier") != BUNDLE_ID:
            raise ValueError("Unexpected archive identity")
    return records


def verify_delivery(directory, extracted, mounted, tag, commit):
    manifest = json.loads((directory / (COMPONENT_STEM + ".json")).read_bytes())
    target = manifest["components"]
    core = target["core"]
    full = directory / stable_zip(tag)
    delta = directory / stable_zip(tag, core=True)
    migration = directory / stable_zip(tag, migration=True)
    for parent in (mounted, extracted):
        if list(parent.glob("*.app")) != [parent / APP]:
            raise ValueError("Expected exactly one canonical App")
        app = parent / APP
        info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
        metadata = json.loads((app / "Contents/Resources/BuildMetadata.json").read_bytes())
        if (require_names(info) != PRODUCT or info["CFBundleIdentifier"] != manifest["bundleID"]
                or info["CFBundleShortVersionString"] != tag[1:] or info["CFBundleVersion"] != str(manifest["build"])
                or info["SUPublicEDKey"] != re.search(r"(?m)^HD2_UPDATE_PUBLIC_KEY = (.+)$",
                                                       (ROOT / "Config/Updates.xcconfig").read_text())[1]
                or metadata["commit"] != commit or inventory(app) != (target["targetTreeSHA256"], target["targetBytes"])):
            raise ValueError("DMG or full ZIP differs from the exact signed target")
    if (manifest["archive"] != full.name or manifest["sha256"] != digest(full)
            or manifest["length"] != full.stat().st_size or manifest["sourceCommit"] != commit
            or manifest["version"] != tag[1:] or core != asset(delta, tag)
            or {m["id"]: m["path"] for m in target["modules"]} != DESTINATIONS
            or len(target["modules"]) != len(DESTINATIONS)):
        raise ValueError("Inconsistent target or Core manifest")
    for module in target["modules"]:
        tree, size = inventory(extracted / APP / module["path"])
        if tree != module["treeSHA256"] or size != module["artifact"]["expandedBytes"]:
            raise ValueError("Component does not belong to the signed target")
    files = archive_contents(full, APP)
    if files != archive_contents(migration, LEGACY_ROOT):
        raise ValueError("The migration ZIP changed signed contents")
    expected = {key: value for key, value in files.items()
                if not any(key == part or key.startswith(part + "/") for part in DESTINATIONS.values())}
    if expected != archive_contents(delta, APP):
        raise ValueError("Core must contain the same product minus only signed deployment modules")
    print("PASS: one signed product across DMG, complete, Core and migration ZIPs")


def finalize(directory, key):
    versioned = directory / (COMPONENT_STEM + ".json")
    manifest = json.loads(versioned.read_bytes())
    commit = subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True).strip()
    if (manifest["schema"] != 3 or manifest["bundleID"] != BUNDLE_ID or manifest["sourceCommit"] != commit
            or manifest["channel"] != "stable" or not re.fullmatch(r"\d+\.\d+\.\d+", manifest["version"])
            or not canonical("v" + manifest["version"])
            or manifest["archive"] != stable_zip("v" + manifest["version"])
            or any(directory.glob("update-manifest-v3.*"))):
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
    image = output / f"{ASSET}-{tag}-arm64.dmg"
    with tempfile.TemporaryDirectory(dir=output) as staging:
        folder = Path(staging)
        subprocess.run(["/usr/bin/ditto", str(app), str(folder / APP)], check=True)
        (folder / "Applications").symlink_to("/Applications")
        subprocess.run(["/usr/bin/hdiutil", "create", "-srcfolder", str(folder), "-format", "UDZO",
                        "-volname", PRODUCT, str(image)], check=True)
    return image


def migration_zip(full, destination):
    """The 1.6.5 preflight requires an old ZIP prefix. Never create a second App."""
    with zipfile.ZipFile(full) as source, zipfile.ZipFile(destination, "x", allowZip64=False) as archive:
        for item in source.infolist():
            root, sep, relative = item.filename.partition("/")
            if root != APP or not sep:
                raise ValueError("Unexpected full archive root")
            # Preserve signed bytes, symlinks and POSIX modes. Do not copy path extra fields.
            alias = zipfile.ZipInfo(LEGACY_ROOT + "/" + relative, item.date_time)
            alias.external_attr = item.external_attr
            alias.compress_type = item.compress_type
            with source.open(item) as reader, archive.open(alias, "w") as writer:
                shutil.copyfileobj(reader, writer, 1_048_576)
    if not 0 < destination.stat().st_size <= 536_870_912:
        raise ValueError("Migration ZIP exceeds the published client's limit")


def run(app, output, minimum, local_test, previous=None, dmg=False, signing_key=None, prepare_only=False):
    if app.name != APP or app.resolve() != app or output.exists():
        raise ValueError("An absolute signed App path and a new output directory are required")
    with (app / "Contents/Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    if require_names(info) != PRODUCT:
        raise ValueError("Expected a canonical Stable product")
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
        subprocess.run([str(ROOT / "script/check_release_bundle.sh"), str(app)], check=True)
        if not signing_key and not prepare_only:
            raise ValueError("Public component updates require the pinned signing key")
    subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    arch = subprocess.check_output(["/usr/bin/lipo", "-archs", str(app / "Contents/MacOS" / PRODUCT)], text=True).strip()
    if arch != "arm64":
        raise ValueError("Expected an arm64 target")
    version = info["CFBundleShortVersionString"]
    if not re.fullmatch(r"\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?", version):
        raise ValueError("Malformed target version")
    build = int(info["CFBundleVersion"])
    if not 0 < minimum < build:
        raise ValueError("Invalid minimum base build")
    tag = "v" + version
    if not local_test and not canonical(tag):
        raise ValueError("Stable packaging requires a product-name release")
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
        full = output / f"{ASSET}-{tag}-arm64.zip"
        zip_app(app, full)
        full_asset = asset(full, tag)
        if not local_test:
            migration_zip(full, output / stable_zip(tag, migration=True))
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
            core_zip = output / f"{ASSET}-{tag}-core-arm64.zip"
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
        stem = COMPONENT_STEM if not local_test else "update-manifest"
        (output / (stem + ".json")).write_text(json.dumps(manifest, sort_keys=True, separators=(",", ":")) + "\n")
        if signing_key:
            sign_manifests(output, manifest, info, signing_key, migration=not local_test)
        print(f"App {target_size} bytes, Full ZIP {full.stat().st_size} bytes, Core ZIP {core_zip.stat().st_size} bytes")
        if dmg:
            image = create_dmg(app, output, tag)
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
    args = parser.parse_args()
    if args.prepare_only and (args.local_test or args.signing_key):
        parser.error("Unsigned preparation is a separate production packaging step")
    run(args.app.absolute(), args.output.absolute(), args.minimum_base_build, args.local_test,
        args.previous, args.dmg, args.signing_key, args.prepare_only)

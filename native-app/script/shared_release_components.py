#!/usr/bin/env python3
"""Assemble the exact published Stable deployment modules for a new build."""
import argparse
import json
import os
import plistlib
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import unicodedata
import zipfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from package_component_update import (BUNDLE_ID, DESTINATIONS, MAX_BYTES, REPOSITORY, digest,
                                      inventory, reusable_assets)

REPO = "LSJOP/helldivers2-fx-launcher"
TAG = re.compile(r"v[0-9]+\.[0-9]+\.[0-9]+")
HASH = re.compile(r"[0-9a-f]{64}")
STEM = "update-manifest-v3"
NATIVE = HERE.parent
RESOURCES = NATIVE / "Resources"


def release(tag=None):
    endpoint = f"repos/{REPO}/releases/" + ("tags/" + tag if tag else "latest")
    value = json.loads(subprocess.check_output(["gh", "api", endpoint], timeout=40))
    if (value.get("draft") is not False or value.get("prerelease") is not False
            or not TAG.fullmatch(value.get("tag_name", "")) or (tag and value["tag_name"] != tag)):
        raise ValueError("Published Stable component donor not found")
    return value


def expect_public_asset(donor, name, bytes_, sha):
    assets = [asset for asset in donor["assets"] if asset["name"] == name]
    url = f"{REPOSITORY}{donor['tag_name']}/{name}"
    if (len(assets) != 1 or assets[0].get("state") != "uploaded"
            or assets[0].get("browser_download_url") != url or assets[0].get("size") != bytes_
            or assets[0].get("digest") != "sha256:" + sha):
        raise ValueError("Published asset identity differs from the pinned input: " + name)
    return url


def safe_dir(path):
    if not path.is_absolute() or path.resolve() != path or not path.is_dir():
        raise ValueError("Expected a canonical, non-symlink directory")
    return path


def checked_file(path, length, sha):
    if (not path.is_symlink() and path.is_file() and path.stat().st_size == length
            and digest(path) == sha):
        return path
    raise ValueError("Missing or altered shared-release asset: " + path.name)


def dl(tag, name, directory):
    subprocess.run(["gh", "release", "download", tag, "--repo", REPO, "--pattern", name,
                    "--dir", str(directory)], timeout=600, check=True)


def archive_path(cache, temporary, url, length, sha, offline):
    if not HASH.fullmatch(sha) or not 0 < length <= MAX_BYTES:
        raise ValueError("Invalid release asset bounds")
    pattern = re.escape(REPOSITORY) + r"(v[0-9]+\.[0-9]+\.[0-9]+)/([A-Za-z0-9._-]+)"
    match = re.fullmatch(pattern, url)
    if not match:
        raise ValueError("Not an approved public Stable asset URL")
    tag, name = match.groups()
    target = cache / name
    if target.exists() or target.is_symlink():
        return checked_file(target, length, sha), "cache"
    if offline:
        raise ValueError("Offline component cache is incomplete: " + name)
    try:
        dl(tag, name, temporary)
        candidate = checked_file(temporary / name, length, sha)
        # Authenticate before publishing; if another writer wins, verify it.
        try:
            os.link(candidate, target)
        except FileExistsError:
            checked_file(target, length, sha)
        except OSError:
            return candidate, "download"
        return target, "download"
    except subprocess.SubprocessError as exc:
        raise ValueError("Unable to retrieve pinned release asset: " + name) from exc


def signed_modules(previous, tag):
    for path, limit in ((previous / (STEM + ".json"), 65536), (previous / (STEM + ".sig"), 128)):
        if path.is_symlink() or not path.is_file() or not 0 < path.stat().st_size <= limit:
            raise ValueError("Stable signed catalogue is incomplete")
    manifest_path = previous / (STEM + ".json")
    public = re.search(r"(?m)^HD2_UPDATE_PUBLIC_KEY\s*=\s*(\S+)\s*$",
                       (NATIVE / "Config/Updates.xcconfig").read_text())[1]
    # Read only the checked-in Stable public trust root; never the target's Beta
    # identity/key or an environment override. Uses the existing Ed25519 verifier.
    modules = reusable_assets(previous, {"CFBundleIdentifier": BUNDLE_ID, "SUPublicEDKey": public})
    value = json.loads(manifest_path.read_bytes())
    if (value.get("channel") != "stable" or value.get("architecture") != "arm64"
            or value.get("version") != tag[1:] or value.get("archive") != f"HD2FXNative-{tag}-arm64.zip"
            or len(value["components"]["modules"]) != len(DESTINATIONS) or set(modules) != set(DESTINATIONS)):
        raise ValueError("Both signed Stable arm64 deployment modules are required")
    return modules


def preflight(path, relative, maximum):
    if not 0 < maximum <= MAX_BYTES:
        raise ValueError("Invalid declared module expansion")
    prefix = "HD2FXNative.app/" + relative
    ancestors = {str(parent) for parent in Path(prefix).parents} - {"."}
    seen = set()
    total = 0
    with zipfile.ZipFile(path) as packed:
        members = packed.infolist()
        if not 0 < len(members) < 19_999:
            raise ValueError("Invalid module entry count")
        for item in members:
            name = item.filename.removesuffix("/")
            mode = item.external_attr >> 16
            kind = stat.S_IFMT(mode)
            safe_name = all(part not in ("", ".", "..") for part in name.split("/"))
            canonical = unicodedata.normalize("NFC", name).casefold()
            if (canonical in seen or not safe_name or "\\" in name or any(ord(c) < 32 for c in name)
                    or not (name == prefix or name.startswith(prefix + "/") or (name in ancestors and item.is_dir()))
                    or kind not in {stat.S_IFDIR, stat.S_IFREG} or mode & 0o7000
                    or item.is_dir() != (kind == stat.S_IFDIR) or (item.is_dir() and item.file_size)):
                raise ValueError("Module contains a noncanonical path, alias, symlink, or file type")
            seen.add(canonical)
            total += item.file_size
            if total > maximum:
                raise ValueError("Module exceeds signed expansion byte count")
    if total != maximum:
        raise ValueError("Module ZIP expanded byte count does not match the signed inventory")


def approve_source(app_resources):
    entries = json.loads((RESOURCES / "distribution-approvals-v1.json").read_bytes())["components"]
    je = next(item for item in entries if item["id"] == "proton-je")
    source_lock = RESOURCES / je["sourceLock"]
    lock_value = json.loads(source_lock.read_bytes())
    catalogue = json.loads((RESOURCES / "deployment-components-v1.json").read_bytes())["bundleArchives"]
    selected = [x for x in catalogue if x["name"] == "Proton-JE"]
    if (len(selected) != 1 or selected[0]["bytes"] != je["bytes"] or selected[0]["sha256"] != je["sha256"]
            or selected[0]["bundlePath"] != "Deployment/Proton-JE/" + je["archive"]
            or je["distributionRights"] != "APPROVED_WITH_NOTICES_AND_CORRESPONDING_SOURCE"
            or digest(source_lock) != je["sourceLockSHA256"]
            or lock_value["binarySHA256"] != je["sha256"]
            or not re.fullmatch(r"proton-je-[0-9A-Za-z.-]+-corresponding-source\.tar\.xz",
                                je["correspondingSourceArchive"])
            or (app_resources and digest(app_resources / "THIRD_PARTY_NOTICES.md") != digest(NATIVE.parent / "THIRD_PARTY_NOTICES.md"))):
        raise ValueError("Corresponding source and notice pins do not match the approved binary")
    return je


# Pin the Core archive from the signed Beta.15 manifest. Only its immutable
# FXFG directory is included in Stable Core. No Beta executable, updater,
# identity, preferences or installation paths are imported.
FXFG_TAG = "v1.6.1-beta.15"
FXFG_CORE = f"HELLDIVERS2-FX-Launcher-{FXFG_TAG}-core-arm64.zip"
FXFG_BYTES = 48_339_944
FXFG_SHA = "9a61ee95c6bbc8440446917e80a9589e7300819791847ca13a5c3bd750a9588a"
FXFG_MANIFEST = "56c43bcdb00154857e9017dca99362d3b284eabd4186b7ad3b070dcb8bcc028c"


def embed_metalfx(resources, downloads, work, offline):
    target = resources / "FXFG"
    status = resources / "metalfx-component-status-v1.json"
    info = plistlib.loads((resources.parent / "Info.plist").read_bytes())
    if (info["CFBundleIdentifier"] != BUNDLE_ID or info["HD2UpdateChannel"] != "stable"
            or os.path.lexists(target) or os.path.lexists(status)):
        raise ValueError("Expected a clean Stable application")
    source = downloads / FXFG_CORE
    if not offline:
        donor = json.loads(subprocess.check_output(
            ["gh", "api", f"repos/{REPO}/releases/tags/{FXFG_TAG}"], timeout=40))
        if donor["draft"] or not donor["prerelease"] or donor["tag_name"] != FXFG_TAG:
            raise ValueError("Invalid MetalFX donor")
        expect_public_asset(donor, FXFG_CORE, FXFG_BYTES, FXFG_SHA)
        if not os.path.lexists(source):
            dl(FXFG_TAG, FXFG_CORE, work)
            source = work / FXFG_CORE
    checked_file(source, FXFG_BYTES, FXFG_SHA)
    prefix = "HELLDIVERS 2 FX Launcher Beta.app/Contents/Resources/"
    tree = work / "FXFG"
    tree.mkdir()
    with zipfile.ZipFile(source) as archive:
        declaration = json.loads(archive.read(prefix + status.name))
        if (declaration["manifestSHA256"] != FXFG_MANIFEST or declaration["openGates"]
                or declaration["approvedComponent"] != "0.1.0-beta.5"
                or declaration["availability"] != "ready" or len(declaration["payloads"]) != 34
                or declaration["launcherBinding"] != dict(version=FXFG_TAG[1:], build="2026122904",
                                                          payloadVersion=FXFG_TAG[1:], payloadBuild="2026122904")):
            raise ValueError("Unexpected MetalFX input binding")
        files = ["manifest.json", *("payload/" + p for p in declaration["payloads"])]
        members = [z for z in archive.infolist() if z.filename.startswith(prefix + "FXFG/") and not z.is_dir()]
        if sorted(z.filename for z in members) != sorted(prefix + "FXFG/" + p for p in files):
            raise ValueError("Unexpected MetalFX contents")
        for z in members:
            name = z.filename[len(prefix + "FXFG/"):]
            if (not re.fullmatch(r"[A-Za-z0-9_./+-]+", name) or name.startswith("/")
                    or any(item in {"", ".", ".."} for item in name.split("/"))
                    or not stat.S_ISREG(z.external_attr >> 16) or not 0 < z.file_size <= 32 * 1024 * 1024):
                raise ValueError("Invalid embedded component file")
            out = tree / name
            out.parent.mkdir(parents=True, exist_ok=True)
            with archive.open(z) as src, out.open("xb") as dst:
                shutil.copyfileobj(src, dst)
            out.chmod((z.external_attr >> 16) & 0o755)
    version, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    declaration["launcherBinding"].update(version=version, build=build)
    encoded = (json.dumps(declaration, indent=2) + "\n").encode()
    # Validate the release lock, Guest deployment and all 34 payloads with
    # the same Swift code used by the installed launcher, before signing.
    check = work / "verify-embedded"
    subprocess.run(["xcrun", "swiftc", "-swift-version", "6", str(NATIVE / "Core/FXFGComponent.swift"),
                    str(NATIVE / "checks/FXFGBundledReleaseCheck.swift"), "-o", str(check)], check=True)
    proof = json.loads(subprocess.check_output([str(check), str(tree), version, build], input=encoded))
    if proof["manifestSHA256"] != FXFG_MANIFEST or proof["payloads"] != sorted(declaration["payloads"]):
        raise ValueError("Embedded component does not match the pinned release")
    tree.rename(target)
    with status.open("xb") as output:
        output.write(encoded)
    print("Verified", proof["version"], "and Compatible 0.3.3-beta.2 in Stable Core", proof["manifestSHA256"])


def assemble(args):
    if args.offline and (not args.tag or not args.cache):
        raise ValueError("Offline mode requires an exact Stable tag and existing cache")
    if args.tag and not TAG.fullmatch(args.tag):
        raise ValueError("Expected exact Stable tag")
    resources = safe_dir(args.resources)
    if os.path.lexists(resources / "Deployment"):
        raise ValueError("Refusing to overwrite existing built Deployment resources")
    donor = None if args.offline else release(args.tag)
    tag = args.tag or donor["tag_name"]
    with tempfile.TemporaryDirectory(prefix=".verified-deployment-", dir=resources) as work:
        work = Path(work)
        if args.cache:
            if not args.offline:
                # No shell command expansion or repository-controlled cache path.
                if not args.cache.is_absolute() or args.cache.resolve() != args.cache:
                    raise ValueError("Unsafe external component cache path")
                args.cache.mkdir(parents=True, exist_ok=True, mode=0o700)
            cache = safe_dir(args.cache)
        else:
            cache = work / "cache"
            cache.mkdir(mode=0o700)
        downloads = cache / "downloads"
        if not args.offline:
            downloads.mkdir(exist_ok=True, mode=0o700)
        safe_dir(downloads)
        previous = args.manifest_dir or cache / ("stable-" + tag)
        modules = None
        if not previous.exists() and not args.offline:
            with tempfile.TemporaryDirectory(prefix=".signed-metadata-", dir=cache) as folder:
                incoming = Path(folder)
                for ext in (".json", ".sig"):
                    dl(tag, STEM + ext, incoming)
                parsed = signed_modules(incoming, tag)
                try:
                    incoming.rename(previous)
                    modules = parsed
                except OSError:
                    if not previous.is_dir():
                        raise
        safe_dir(previous)
        if modules is None:
            modules = signed_modules(previous, tag)
        evidence = {"stableTag": tag, "offlineVerifiedCache": args.offline, "modules": {}}
        donors = {tag: donor} if donor else {}
        stage = work / "assembled"
        stage.mkdir()
        for key, dest in DESTINATIONS.items():
            module = modules[key]
            if module.get("path") != dest or not HASH.fullmatch(module.get("treeSHA256", "")):
                raise ValueError("Unexpected Stable module destination")
            item = module["artifact"]
            name = f"{key}-{module['treeSHA256']}.zip"
            url_match = re.fullmatch(re.escape(REPOSITORY) + r"(v[0-9]+\.[0-9]+\.[0-9]+)/" +
                                     re.escape(name), item["url"])
            if not url_match:
                raise ValueError("Module URL does not identify its pinned public Stable tree")
            if not args.offline:
                if url_match[1] not in donors:
                    donors[url_match[1]] = release(url_match[1])
                expect_public_asset(donors[url_match[1]], name, item["length"], item["sha256"])
            archive, source = archive_path(downloads, work, item["url"], item["length"], item["sha256"], args.offline)
            preflight(archive, dest, item["expandedBytes"])
            extract = work / key
            extract.mkdir()
            subprocess.run(["/usr/bin/ditto", "-x", "-k", str(archive), str(extract)], check=True)
            raw = extract / "HD2FXNative.app" / dest
            if not raw.is_dir() or raw.is_symlink() or inventory(raw) != (module["treeSHA256"], item["expandedBytes"]):
                raise ValueError("Stable module extracted tree does not match its signed identity")
            target = stage / Path(dest).relative_to("Contents/Resources")
            target.parent.mkdir(exist_ok=True)
            raw.rename(target)
            evidence["modules"][key] = {"url": item["url"], "archiveBytes": item["length"],
                                         "sha256": item["sha256"], "treeSHA256": module["treeSHA256"],
                                         "bundleBytes": item["expandedBytes"], "input": source}
        subprocess.run([sys.executable, "-I", "-B", str(HERE / "rf_fex_bundle.py"), "verify-package",
                        "--manifest", str(resources / "rf-fex-package-v1.json"), "--payload",
                        str(stage / "Deployment/RF-FEX")], check=True)
        subprocess.run([sys.executable, "-I", "-B", str(HERE / "deployment_archives.py"), "verify",
                        "--catalogue", str(RESOURCES / "deployment-components-v1.json"),
                        "--destination", str(stage)], check=True)
        if args.source_output:
            je = approve_source(resources)
            name, length, sha = (je["correspondingSourceArchive"], je["correspondingSourceBytes"],
                                 je["correspondingSourceSHA256"])
            url = f"{REPOSITORY}{tag}/{name}" if args.offline else expect_public_asset(donor, name, length, sha)
            archive, input_type = archive_path(downloads, work, url, length, sha, args.offline)
            source_output = safe_dir(args.source_output) / name
            if os.path.lexists(source_output):
                raise ValueError("Corresponding-source output already exists")
            shutil.copyfile(archive, source_output)
            checked_file(source_output, length, sha)
            evidence["protonJECorrespondingSource"] = {"url": url, "bytes": length, "sha256": sha, "input": input_type}
        if getattr(args, "embed_metalfx", False):
            embed_metalfx(resources, downloads, work, args.offline)
        (stage / "Deployment").rename(resources / "Deployment")
        if args.provenance:
            args.provenance.write_text(json.dumps(evidence, indent=2) + "\n")
        print(json.dumps(evidence, sort_keys=True))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--resources", required=True, type=Path)
    parser.add_argument("--tag")
    parser.add_argument("--manifest-dir", type=Path)
    parser.add_argument("--cache", type=Path)
    parser.add_argument("--embed-metalfx", action="store_true")
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--source-output", type=Path)
    parser.add_argument("--provenance", type=Path)
    args = parser.parse_args()
    try:
        assemble(args)
    except (OSError, ValueError, KeyError, zipfile.BadZipFile, subprocess.SubprocessError) as error:
        parser.exit(1, f"Shared deployment input rejected: {error}\n")


if __name__ == "__main__":
    main()

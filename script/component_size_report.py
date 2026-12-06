#!/usr/bin/env python3
"""Measure existing native package artifacts without rebuilding or extracting them."""
import argparse
from collections import defaultdict
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import stat
import subprocess
import zipfile

RESOURCE = "Contents/Resources"
SCOPE = ("A", "B", "C", "unknown")
MIB = 1048576


def read_json(path):
    try:
        return json.loads(path.read_bytes())
    except (OSError, ValueError):
        return {}


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(MIB), b""):
            digest.update(chunk)
    return digest.hexdigest()


def inventory(app):
    for path in sorted(app.rglob("*")):
        info = path.lstat()
        relative = path.relative_to(app).as_posix()
        if stat.S_ISREG(info.st_mode):
            yield relative, info.st_size, (info.st_dev, info.st_ino), path
        elif stat.S_ISLNK(info.st_mode):
            yield relative, len(os.fsencode(os.readlink(path))), (info.st_dev, info.st_ino), None


def unique_bytes(entries, seen=None):
    if seen is None:
        seen = set()
    size = 0
    for _, length, inode, _ in entries:
        if inode not in seen:
            seen.add(inode)
            size += length
    return size


def catalogue(resources):
    """Current runtime trees are shared by the base environment configuration."""
    base = read_json(resources / "environment-profile-v1.json")
    profiles = [base["id"]] if isinstance(base.get("id"), str) else []
    profiles += [item["id"] for item in base.get("fxVariants", [])
                 if isinstance(item, dict) and isinstance(item.get("id"), str)]
    profiles = sorted(set(profiles))
    # Profile aliases do not represent separately bundled payloads. Optional
    # scoped declarations allow a later payload to declare B/C explicitly.
    components = [
        dict(id="rf-fex", name="RF FEX", path="Deployment/RF-FEX",
             version=read_json(resources / "rf-fex-package-v1.json").get("version"),
             architecture="aarch64", profiles=profiles, installedTree=True),
        dict(id="launch", name="Host launch helpers", path="launch", version=None,
             architecture="arm64 executable and shell wrapper", profiles=profiles),
    ]
    for item in read_json(resources / "deployment-components-v1.json").get("bundleArchives", []):
        path = item.get("bundlePath")
        if not isinstance(path, str) or not path.startswith("Deployment/"):
            continue
        components.append(dict(id=item["name"].lower(), name=item["name"], path=path,
                               version=item.get("version"), architecture=item.get("architecture"),
                               profiles=item.get("profiles", profiles), reviewedBytes=item.get("bytes"),
                               reviewedSHA256=item.get("sha256"), reviewedExpandedBytes=item.get("unpackedBytes"),
                               reason=item.get("scopeReason"), nativeReplacement=item.get("nativeReplacement"),
                               furtherReuse=item.get("furtherReuse")))
    return profiles, components


def artifacts(directory):
    result = {}
    for path in sorted(directory.iterdir()):
        if not path.is_file() or path.suffix not in {".dmg", ".zip"}:
            continue
        item = result[path.name] = {"bytes": path.stat().st_size}
        if path.suffix == ".zip":
            with zipfile.ZipFile(path) as packed:
                item["expandedBytes"] = sum(member.file_size for member in packed.infolist())
    return result


def stable_baseline(repo, tag=None):
    """Use public GitHub asset sizes and the published component manifest."""
    command = ["gh", "release", "view"] + ([tag] if tag else [])
    try:
        release = json.loads(subprocess.run(command + ["--repo", repo, "--json", "tagName,assets"],
                                            capture_output=True, text=True, timeout=20, check=True).stdout)
    except (OSError, ValueError, subprocess.SubprocessError):
        return {"tag": tag, "available": False}
    tag = release.get("tagName", tag)
    assets = {item["name"]: item["size"] for item in release.get("assets", [])}
    target = "update-manifest-v3.json" if "update-manifest-v3.json" in assets else "update-manifest.json"
    manifest = {}
    if 0 < assets.get(target, 0) <= 65536:
        try:
            manifest = json.loads(subprocess.run(
                ["gh", "release", "download", tag, "--repo", repo, "--pattern", target, "--output", "-"],
                capture_output=True, text=True, timeout=20, check=True).stdout)
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
    components = manifest.get("components", {})
    return dict(tag=tag, available=True, source="public GitHub Release and its update manifest",
                dmgBytes=next((size for name, size in assets.items() if name.endswith("-arm64.dmg")), None),
                fullUpdateZIPBytes=assets.get(manifest.get("archive"),
                    next((size for name, size in assets.items()
                          if re.fullmatch(r"(HD2FXNative|HELLDIVERS2-FX-Launcher)-v[.0-9]+-arm64.zip", name)), None)),
                appBundleLogicalBytes=components.get("targetBytes"),
                comparableDeploymentModulesBytes={
                    item["id"]: item["artifact"]["expandedBytes"] for item in components.get("modules", [])
                })


def measure(app, output, baseline=None):
    profiles, components = catalogue(app / RESOURCE)
    entries = list(inventory(app))
    seen = set()
    sums = dict.fromkeys(SCOPE, 0)
    rows = []
    declared = set()
    archive_digests = {}
    comparable = {}
    for spec in components:
        item = dict(spec)
        relative = f"{RESOURCE}/{item.pop('path')}"
        files = [x for x in entries if x[0] == relative or x[0].startswith(relative + "/")]
        declared.update(x[0] for x in files)
        if not files:
            continue
        applicable = item.get("profiles")
        count = len(set(applicable or []))
        if not profiles or not count or not set(applicable).issubset(profiles):
            category = "unknown"
        elif count == len(profiles):
            category = "A"
        elif count == 1:
            category = "C"
        else:
            category = "B"
        item.update(bundlePath=relative, bundleBytes=unique_bytes(files, seen), category=category,
                    deployedExpandedBytes=unique_bytes(files) if item.pop("installedTree", False) else None,
                    expandedBytesEvidence="measured bundled deployment tree" if item["id"] == "rf-fex" else None)
        approved_bytes = item.pop("reviewedBytes", None)
        approved_digest = item.pop("reviewedSHA256", None)
        approved_expanded = item.pop("reviewedExpandedBytes", None)
        if len(files) == 1 and files[0][3] is not None and approved_digest:
            digest = sha256(files[0][3])
            archive_digests[files[0][2]] = digest
            if files[0][1] == approved_bytes and digest == approved_digest:
                item.update(deployedExpandedBytes=approved_expanded,
                            expandedBytesEvidence="existing deployment inventory; SHA-256 matched the packaged archive")
        if item["id"] in {"rf-fex", "proton-je"}:
            comparable[item["id"]] = item["bundleBytes"]
        sums[category] += item["bundleBytes"]
        rows.append(item)

    # Unknown is intentionally not unreferenced: a future runtime may consume
    # a payload before it is declared in the packaging catalogue.
    extras = [x for x in entries if x[0].startswith(f"{RESOURCE}/Deployment/") and x[0] not in declared]
    unidentified = unique_bytes(extras, seen)
    sums["unknown"] += unidentified
    # Only compare archives with another candidate of the exact same size.
    # Different content or an alias of the same inode is not redundant bytes.
    archive_entries = defaultdict(list)
    for item in entries:
        if (item[0].startswith(f"{RESOURCE}/Deployment/") and item[3] is not None
                and item[0].endswith((".zip", ".tgz", ".tar", ".tar.gz", ".tar.xz", ".tar.zst"))):
            archive_entries[item[1]].append(item)
    duplicate_bytes = 0
    for group in archive_entries.values():
        if len(group) < 2:
            continue
        distinct = set()
        matched = set()
        for _, size, inode, path in group:
            if inode in distinct:
                continue
            distinct.add(inode)
            digest = archive_digests.get(inode) or sha256(path)
            if digest in matched:
                duplicate_bytes += size
            matched.add(digest)
    total = sum(sums.values())
    payload_non_universal = sums["B"] + sums["C"] if not sums["unknown"] else None
    artifacts_inventory = artifacts(output)
    plist = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    current = dict(
        dmgBytes=next((value["bytes"] for path, value in artifacts_inventory.items() if path.endswith(".dmg")), None),
        fullUpdateZIPBytes=next((value["bytes"] for path, value in artifacts_inventory.items()
                                 if path.lower().endswith("-arm64.zip") and "-core-" not in path), None),
        # Match the signed update manifest's entry-based inventory. Bundle and
        # payload physical byte counters deduplicate filesystem hard links instead.
        appBundleLogicalBytes=sum(item[1] for item in entries),
        appBundleUniqueFileBytes=unique_bytes(entries),
    )
    baseline = baseline or {"available": False}
    def difference(name):
        before, after = baseline.get(name), current[name]
        return None if before is None or after is None else after - before
    old_modules = baseline.get("comparableDeploymentModulesBytes", {})
    # Exact same module set is required; internal candidates deliberately omit
    # release-only payloads and their absences must not be presented as savings.
    comparable_delta = (sum(comparable.values()) - sum(old_modules.values())
                        if comparable and comparable.keys() == old_modules.keys() else None)
    return dict(
        schema=1, criteria="App/package byte measurements; unique bundle bytes deduplicate hard links, not APFS allocated blocks",
        bundleVersion=plist["CFBundleShortVersionString"], build=plist["CFBundleVersion"], profiles=profiles,
        current=current, artifacts=artifacts_inventory, components=rows, componentBundleBytes=total,
        profileScopeBundleBytes=sums, nonUniversalBytes=payload_non_universal,
        nonUniversalPercent=(round(100 * payload_non_universal / total, 4)
                             if payload_non_universal is not None and total else None),
        duplicateArchiveBytes=duplicate_bytes,
        duplicateScope="identical bundled Deployment archives only, excluding filesystem hard links",
        unreferencedBytes=None if extras else 0, unclassifiedDeploymentPaths=[x[0] for x in extras],
        additionalProfilePayloadBytes=payload_non_universal, sharedDeploymentModulesBytes=comparable,
        baseline=baseline, baselineDeltas=dict(
            **{key: difference(key) for key in ("dmgBytes", "fullUpdateZIPBytes", "appBundleLogicalBytes")},
            comparableDeploymentModulesBytes=comparable_delta))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("artifacts", type=Path)
    parser.add_argument("--baseline-tag")
    parser.add_argument("--repository")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    baseline = stable_baseline(args.repository, args.baseline_tag) if args.repository else None
    data = measure(args.app, args.artifacts, baseline)
    output = args.output or args.artifacts / "component-size-report.json"
    output.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    for key, value in data["current"].items():
        if value is not None:
            print(f"{key}: {value} bytes ({value / MIB:.2f} MiB)")
    print("Profile bytes:", json.dumps(data["profileScopeBundleBytes"]))
    print(f"Report: {output}")


if __name__ == "__main__":
    main()

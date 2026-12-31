#!/usr/bin/env python3
"""Independent publication gate for exact independently-signed Beta assets."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "native-app/script"))
import beta_release_notes as notes
from product_identity import PRODUCT

REPO = "LSJOP/helldivers2-fx-launcher"
SEMVER = re.compile(r"v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)-beta\.([1-9][0-9]*)")
HASH = re.compile(r"[a-f0-9]{64}")
NAME = re.compile(r"[A-Za-z0-9._-]+")
SOURCES = "proton-je-11.0-20261014-3-corresponding-source.tar.xz"
DEST = {"rf-fex":"RF-FEX", "proton-je":"Proton-JE"}


def sha(path):
    # Avoid depending on hashlib.file_digest on older developer Python.
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def sums(path):
    result = {}
    for line in path.read_text(encoding="ascii").splitlines():
        m = re.fullmatch(r"([0-9a-f]{64}) [ *](?:\./)?([A-Za-z0-9._-]+)", line)
        require(m is not None, "Invalid checksum line")
        digest, name = m.groups()
        require(name not in result and not name.startswith("."), "Duplicate/unsafe filename")
        result[name] = digest
    return result


def checked(path, length, digest, max_size=536870912):
    require(not path.is_symlink() and path.is_file() and path.stat().st_size == length
            and 0 < length <= max_size and bool(HASH.fullmatch(digest)) and sha(path) == digest,
            "Published artifact integrity mismatch: " + path.name)


def approved_module_url(value):
    url = urlsplit(value)
    pieces = url.path.split("/")
    require(url.scheme == "https" and url.netloc == "github.com" and not url.query and not url.fragment
            and len(pieces) == 7 and "/".join(pieces[1:5]) == REPO + "/releases/download"
            and SEMVER.fullmatch(pieces[5]) is not None and NAME.fullmatch(pieces[6]) is not None,
            "Module URL must belong to the Beta channel")
    return pieces[5], pieces[6]


def public_asset(tag, name, size, digest):
    response = json.loads(subprocess.check_output(["gh","api", f"repos/{REPO}/releases/tags/{tag}"],timeout=40))
    require(response.get("prerelease") is True and response.get("draft") is False
            and response.get("tag_name") == tag,
            "Reused module is not from a published Beta")
    matches = [a for a in response.get("assets",[]) if a.get("name") == name]
    require(len(matches) == 1 and matches[0].get("state") == "uploaded" and matches[0].get("size") == size
            and matches[0].get("digest") == "sha256:" + digest
            and matches[0].get("browser_download_url") == f"https://github.com/{REPO}/releases/download/{tag}/{name}",
            "Referenced prior module changed")


def verify_manifest(signed, pub):
    names = ("beta-update-manifest.json","beta-update-manifest.sig")
    raw = base64.b64decode(pub.read_bytes().strip(), validate=True)
    signature = base64.b64decode((signed/names[1]).read_bytes().strip(), validate=True)
    require(len(raw) == 32 and len(signature) == 64, "Invalid independent key or signature")
    with tempfile.TemporaryDirectory(prefix="verify-beta-") as tmp:
        spki = Path(tmp)/"ed25519-public.der"
        sig = Path(tmp)/"signature"
        spki.write_bytes(bytes.fromhex("302a300506032b6570032100")+raw)
        sig.write_bytes(signature)
        subprocess.run(["openssl","pkeyutl","-verify","-rawin","-pubin","-keyform","DER",
                        "-inkey",str(spki),"-sigfile",str(sig),"-in",str(signed/names[0])],
                       check=True, stdout=subprocess.DEVNULL)
    return json.loads((signed/names[0]).read_bytes())


def verify(signed, package, key, tag, commit, build):
    require(SEMVER.fullmatch(tag) is not None and re.fullmatch(r"[a-f0-9]{40}",commit) is not None,
            "Invalid exact release selection")
    signed_sums = sums(signed/"BETA-UPDATE-SHA256SUMS.txt")
    for name, digest in signed_sums.items():
        path = signed/name
        require(path.is_file() and not path.is_symlink() and path.stat().st_size <= 536870912
                and sha(path) == digest, "Signed artifact checksum mismatch: " + name)
    m = verify_manifest(signed, key)
    require(m["schema"] == 3 and m["version"] == tag[1:] and m["build"] == build and m["sourceCommit"] == commit
            and m["bundleID"] == "com.lsjop.helldivers2fx.native.phase1.beta"
            and m["channel"] == "beta" and m["platform"] == "macOS" and m["architecture"] == "arm64",
            "Signed metadata not bound to exact Beta release")
    expected = {"beta-update-manifest.json","beta-update-manifest.sig"}
    full = f"HELLDIVERS2-FX-Launcher-{tag}-arm64-update.zip"
    require(m["archive"] == full, "Non-canonical full archive")
    checked(signed/full,m["length"],m["sha256"])
    expected.add(full)
    data = m["components"]
    require(data["protocolVersion"] == 1 and 0 < data["minimumBaseBuild"] < build
            and bool(HASH.fullmatch(data["targetTreeSHA256"])), "Invalid modular protocol")
    core = data["core"]
    core_tag, core_name = approved_module_url(core["url"])
    require(core_tag == tag and core_name == f"HELLDIVERS2-FX-Launcher-{tag}-core-arm64.zip",
            "Core archive not bound to this Beta")
    checked(signed/core_name,core["length"],core["sha256"])
    if notes.indexed(tag):
        require(m.get("releaseHighlights") == notes.reviewed_highlights(tag, build=build),
                "Signed Beta release summary differs from bundled notes")
        notes.verify_packaged(ROOT, tag, build, [(signed / name, PRODUCT + " Beta.app")
                                                 for name in (full, core_name)])
    expected.add(core_name)
    require(len(data["modules"]) == 2 and {item["id"] for item in data["modules"]} == set(DEST),
            "Signed Beta missing required modules")
    expanded = core["expandedBytes"]
    for item in data["modules"]:
        key_ = item["id"]
        require(item["path"] == "Contents/Resources/Deployment/"+DEST[key_]
                and bool(HASH.fullmatch(item["treeSHA256"])), "Invalid module destination")
        spec = item["artifact"]
        origin, name = approved_module_url(spec["url"])
        require(name == f"beta-{key_}-{item['treeSHA256']}.zip", "Untrusted module name")
        expanded += spec["expandedBytes"]
        if origin == tag:
            checked(signed/name,spec["length"],spec["sha256"])
            expected.add(name)
        else:
            require(tuple(map(int, SEMVER.fullmatch(origin).groups())) <
                    tuple(map(int, SEMVER.fullmatch(tag).groups())) and bool(HASH.fullmatch(spec["sha256"]))
                    and 0 < spec["length"] <= 536870912, "Non-historical module reference")
            public_asset(origin,name,spec["length"],spec["sha256"])
    require(0 < expanded == data["targetBytes"] <= 536870912 and set(signed_sums) == expected,
            "Signed manifest and uploaded asset list disagree")
    package_sums = sums(package/"SHA256SUMS.txt")
    dmg = f"HELLDIVERS2-FX-Launcher-{tag}-arm64.dmg"
    manual = f"HELLDIVERS2-FX-Launcher-{tag}-arm64.zip"
    required = {dmg,manual,SOURCES,"THIRD_PARTY_NOTICES.md","component-input-provenance.json"}
    require(set(package_sums) == required, "Verified package lacks exact component/source evidence")
    require(package_sums[manual] == m["sha256"], "Full update must match the tested arm64 ZIP")
    for name in sorted(required):
        p = package/name
        require(p.is_file() and not p.is_symlink() and 0 < p.stat().st_size <= 536870912,"Invalid package inventory")
        checked(p,p.stat().st_size,package_sums[name])
    require((package/"SOURCE-COMMIT.txt").read_text().strip() == commit,"Package commit mismatch")
    provenance = json.loads((package/"component-input-provenance.json").read_text())
    require(set(provenance["modules"]) == set(DEST), "Missing verified shared component provenance")
    for module in data["modules"]:
        origin = provenance["modules"][module["id"]]
        require(origin["treeSHA256"] == module["treeSHA256"] and
                origin["bundleBytes"] == module["artifact"]["expandedBytes"],
                "Beta payload differs from signed shared Stable component")
    origin_source = provenance["protonJECorrespondingSource"]
    checked(package/SOURCES,origin_source["bytes"],origin_source["sha256"])
    require(json.loads((package/"component-size-report.json").read_text())["profileScopeBundleBytes"]["A"] >=
            sum(module["bundleBytes"] for module in provenance["modules"].values()),
            "Bundled component report misses verified common payloads")
    return sorted(expected)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("signed",type=Path)
    parser.add_argument("package",type=Path)
    parser.add_argument("public_key",type=Path)
    parser.add_argument("tag")
    parser.add_argument("commit")
    parser.add_argument("build",type=int)
    args = parser.parse_args()
    print("\n".join(verify(args.signed,args.package,args.public_key,args.tag,args.commit,args.build)))

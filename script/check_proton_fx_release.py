"""Validate the public Proton-FX Compatible release without credentials or execution."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tarfile
import tempfile
from urllib.error import HTTPError
from urllib.request import Request, urlopen

API = "https://api.github.com/repos/LSJOP/Proton-FX/releases/latest"
RELEASES = "https://github.com/LSJOP/Proton-FX/releases"
SIGNERS = Path(__file__).with_name("proton-fx-release-signers")
TOOL = "proton-fx-compatible-reclaim"


def read(url, limit):
    with urlopen(Request(url, headers={"User-Agent": "Helldivers2FXLauncher-release-check"}), timeout=45) as response:
        data = response.read(limit + 1)
    if len(data) > limit:
        raise ValueError("Proton-FX asset exceeds its size bound")
    return data


def verify():
    try:
        release = json.loads(read(API, 512 * 1024))
    except HTTPError as error:
        if error.code not in (403, 429):
            raise
        with urlopen(f"{RELEASES}/latest", timeout=30) as response:
            target = response.geturl()
        prefix = f"{RELEASES}/tag/"
        if not target.startswith(prefix):
            raise ValueError("GitHub Latest did not resolve to Proton-FX")
        release = None
        tag = target.removeprefix(prefix)
    else:
        tag = release["tag_name"]
    if not re.fullmatch(r"v(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)", tag):
        raise ValueError("Expected a numbered Proton-FX Stable tag")
    if release and (release["draft"] or release["prerelease"]):
        raise ValueError("Expected a published Proton-FX Stable release")
    version = tag[1:]
    package = f"proton-fx-{version}-compatible-installer"
    package_file = package + ".tar.gz"
    source_file = f"wine-source-{tag}.tar.gz"
    files = {
        "SHA256SUMS": 8192, "SHA256SUMS.sig": 8192, "build-manifest.json": 128 * 1024,
        package_file: 8 * 1024 * 1024,
    }
    assets = release["assets"] if release else []
    metadata = {}
    for name in (*files, source_file):
        url = f"{RELEASES}/download/{tag}/{name}"
        if not release:
            metadata[name] = {"browser_download_url": url}
            continue
        matches = [asset for asset in assets if asset["name"] == name and asset["state"] == "uploaded"]
        if len(matches) != 1 or matches[0]["browser_download_url"] != url or matches[0]["size"] <= 0:
            raise ValueError(f"Missing public Proton-FX asset {name}")
        metadata[name] = matches[0]
    with tempfile.TemporaryDirectory(prefix="proton-fx-release-") as directory:
        stage = Path(directory)
        for name, limit in files.items():
            asset = metadata[name]
            data = read(asset["browser_download_url"], limit)
            if release and len(data) != asset["size"]:
                raise ValueError(f"Incorrect Proton-FX asset length for {name}")
            (stage / name).write_bytes(data)
        sums = (stage / "SHA256SUMS").read_bytes()
        subprocess.run(["ssh-keygen", "-Y", "verify", "-f", SIGNERS, "-I", "proton-fx",
                        "-n", "proton-fx-release", "-s", stage / "SHA256SUMS.sig"],
                       input=sums, check=True)
        signed = {}
        for line in sums.decode("ascii").splitlines():
            match = re.fullmatch(r"([0-9a-f]{64})  ([A-Za-z0-9._-]+)", line)
            if not match or match[2] in signed:
                raise ValueError("Invalid signed Proton-FX checksum list")
            signed[match[2]] = match[1]
        if signed.keys() != {package_file, source_file, "build-manifest.json"}:
            raise ValueError("Unexpected signed Proton-FX assets")
        for name, digest in signed.items():
            if release and metadata[name].get("digest") != "sha256:" + digest:
                raise ValueError(f"Proton-FX public asset digest differs for {name}")
            if name == source_file and release:
                continue
            data = (stage / name).read_bytes() if name != source_file else read(metadata[name]["browser_download_url"], 128 * 1024 * 1024)
            if hashlib.sha256(data).hexdigest() != digest:
                raise ValueError(f"Proton-FX downloaded asset digest differs for {name}")
        manifest_bytes = (stage / "build-manifest.json").read_bytes()
        manifest = json.loads(manifest_bytes)
        if (manifest["git_tag"], manifest["version"], manifest["route"],
                manifest["tools"]["compatible"]["id"]) != (tag, version, "compatible", TOOL):
            raise ValueError("Proton-FX manifest does not identify the supported Compatible tool")
        with tarfile.open(stage / package_file, "r:gz") as archive:
            member = archive.getmember(f"{package}/build-manifest.json")
            if not member.isfile() or member.size != len(manifest_bytes):
                raise ValueError("Unexpected Proton-FX installer manifest")
            with archive.extractfile(member) as embedded:
                if embedded.read() != manifest_bytes:
                    raise ValueError("Proton-FX installer manifest differs from release")
    print(f"Verified public Proton-FX Compatible {tag}")


if __name__ == "__main__":
    try:
        verify()
    except (HTTPError, OSError, ValueError, KeyError, subprocess.CalledProcessError, tarfile.TarError) as error:
        raise SystemExit(f"Proton-FX public release check failed: {error}")

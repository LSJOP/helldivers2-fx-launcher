"""Stage the same minimal, content-pinned Compatible installer for both channels."""
import argparse
import hashlib
import io
import os
from pathlib import Path
import re
import subprocess
import tarfile
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
REVISION = "c0cf6bb7ad0ec3a958b8a98d5428a8b9c2108c79"
SOURCE = f"Proton-FX-{REVISION}"
BASE = "proton-fx-0.3.2-compatible-installer"
BASE_SHA = "58fac505c1ac3bbe2f2c2af61a615953a895d41fcf60ab0e85346449208008f9"
MODULE_SHA = "bfa778ffa5ff328a1c2e57aaffdea23e0f60c1f7c7e53b5ca0378a95377679c4"
FILES = ("VERSION", "LICENSE", "THIRD_PARTY_NOTICES.md", "manifests/compatible.json",
         "scripts/launcher_compatible.py", "scripts/assemble_compatible.py", "scripts/dev_steam.py",
         "scripts/manage_compatible.py", "scripts/protonfx_version.py", "scripts/compatible_profile.py",
         "scripts/run-proton-fx")


def inputs(directory, offline):
    for name, limit in [(SOURCE + ".zip", 4 << 20), (BASE + ".tar.gz", 1 << 20),
                        ("SHA256SUMS", 8192), ("SHA256SUMS.sig", 8192)]:
        item = directory / name
        if not offline:
            url = (f"https://codeload.github.com/LSJOP/Proton-FX/zip/{REVISION}" if name == SOURCE + ".zip"
                   else f"https://github.com/LSJOP/Proton-FX/releases/download/v0.3.2/{name}")
            subprocess.run(["curl", "-qfsSL", "--proto", "=https", "--max-filesize", str(limit),
                            "--max-time", "90", "--retry", "2", "-o", item, url], check=True)
        if item.is_symlink() or not item.is_file() or not 0 < item.stat().st_size <= limit:
            raise ValueError(f"Invalid Compatible input: {name}")
    sums = (directory / "SHA256SUMS").read_bytes()
    subprocess.run(["ssh-keygen", "-Y", "verify", "-f", ROOT / "script/proton-fx-release-signers",
                    "-I", "proton-fx", "-n", "proton-fx-release", "-s", directory / "SHA256SUMS.sig"],
                   input=sums, check=True)
    package = (directory / (BASE + ".tar.gz")).read_bytes()
    if (sums.splitlines().count(f"{BASE_SHA}  {BASE}.tar.gz".encode()) != 1 or
            hashlib.sha256(package).hexdigest() != BASE_SHA):
        raise ValueError("Invalid signed Wine source package")
    with tarfile.open(fileobj=io.BytesIO(package), mode="r:gz") as archive:
        payload = {name: archive.extractfile(f"{BASE}/{name}").read() for name in ("ntdll.so", "Wine-COPYING.LIB", "wine-source.txt")}
    if hashlib.sha256(payload["ntdll.so"]).hexdigest() != MODULE_SHA:
        raise ValueError("Wine module mismatch")
    with zipfile.ZipFile(directory / (SOURCE + ".zip")) as src:
        for name in FILES:
            entry = src.getinfo(f"{SOURCE}/{name}")
            if not 0 < entry.file_size <= 256 * 1024:
                raise ValueError("Oversized source input")
            payload[Path(name).name] = src.read(entry)
    return payload


def bundle(payload):
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w", compression=zipfile.ZIP_STORED) as archive:
        for name, content in sorted(payload.items()):
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            archive.writestr(info, content)
    return data.getvalue()


def verify(data):
    source = (ROOT / "native-app/Core/CompatibleInstaller.swift").read_text()
    pin, = re.findall(r'static let packageSHA256 = "([a-f0-9]{64})"', source)
    if hashlib.sha256(data).hexdigest() != pin:
        raise ValueError("Unexpected Compatible installer contents")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("resources", type=Path)
    parser.add_argument("--stage", action="store_true")
    args = parser.parse_args()
    folder = args.resources
    dest = folder / "Compatible.zip"
    if not folder.is_dir() or folder.is_symlink() or os.path.lexists(folder / "FXFG"):
        raise ValueError("Unsafe or mixed graphics package")
    if args.stage:
        with tempfile.TemporaryDirectory() as tmp:
            cache = os.environ.get("HD2_COMPATIBLE_CACHE")
            data = bundle(inputs(Path(cache or tmp), bool(cache)))
            verify(data)
            with dest.open("xb") as out:
                out.write(data)
    if not dest.is_file() or dest.is_symlink() or dest.stat().st_size > 1 << 20:
        raise ValueError("Missing Compatible installer")
    verify(dest.read_bytes())
    print("Verified Compatible installer", REVISION)


if __name__ == "__main__":
    main()

"""Build the original, opt-in MDL add-ons. No third-party binary input."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import struct
import tempfile
import uuid
import zipfile

APP = Path(__file__).resolve().parents[1]
CATALOG = APP / "Resources/mod-catalog.json"
# Stingray path IDs for mods/hd2fx/<key>, type "lua". The paths are
# assigned here, never by user manifests or network responses.
IDS = {"session": 0xc375894af20bfbf3, "supplies": 0xfb7a8dfae18363c2, "hudkit": 0x0e16c93b5bc3635f}
KIND = 0xa14e8dfa2cd117e2
PATCH = "9ba626afa44a3aa3.patch_0"


def package(entry):
    key = entry["id"]
    if key not in IDS:
        raise ValueError("Unapproved built-in source")
    return addon_package(entry, APP / "Mods" / (key + ".lua"), IDS[key])


def addon_package(entry, path, resource_id):
    """Encode an original add-on. Only stage() chooses what ships in the app."""
    name = "mods/hd2fx/" + entry["id"]
    if path.resolve() != path or not path.is_file():
        raise ValueError("Unapproved built-in source")
    source = path.read_bytes()
    if (not source.startswith(("-- HD2-Addon: " + name + "\n").encode()) or b"\0" in source or
            len(source) > 64 * 1024 or ('version = "' + entry["version"] + '"').encode() not in source):
        raise ValueError("Unexpected add-on declaration or version")
    # A single uncompressed Lua text resource. 72 byte header, 32 byte type
    # record, 80 byte resource record and 16 byte aligned payload.
    data = bytearray((200 + len(source) + 15) // 16 * 16)
    struct.pack_into("<III", data, 0, 0xf0000011, 1, 1)
    struct.pack_into("<Q", data, 32, len(data))
    struct.pack_into("<QIIII", data, 80, KIND, 1, 0, 16, 16)
    struct.pack_into("<3Q", data, 104, resource_id, KIND, 192)
    struct.pack_into("<5I", data, 160, 8 + len(source), 0, 0, 16, 16)
    struct.pack_into("<II", data, 192, len(source), 2)
    data[200:200 + len(source)] = source
    manifest = dict(Version=1, Guid=str(uuid.uuid5(uuid.NAMESPACE_URL, "hd2fx:" + name)),
                    Name=entry["name"], Author="HD2FX", ModVersion=entry["version"],
                    Options=[dict(Name=entry["name"], Include=["Addon"])])
    files = []
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as out:
        # STORE and fixed metadata make the ZIP independent of the compressor and clock.
        for member, raw in [(PATCH, data), (PATCH + ".gpu_resources", b""), (PATCH + ".stream", b""),
                            ("manifest.json", json.dumps(manifest, sort_keys=True).encode())]:
            member_path = member
            if member != "manifest.json":
                member_path = "Addon/" + member
                files.append(dict(source=member_path, key=member, sha=hashlib.sha256(raw).hexdigest(),
                                  bytes=len(raw)))
            info = zipfile.ZipInfo(member_path)
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            out.writestr(info, raw)
    return buf.getvalue(), files


def stage(resources, verify):
    catalog = json.loads(CATALOG.read_bytes())
    entries = [e for e in catalog["items"] if e["role"] in ("builtin", "builtinSupport")]
    if {e["id"] for e in entries} != set(IDS) or len(entries) != len(IDS):
        raise ValueError("Unexpected built-in inventory")
    folder = resources / "Featured"
    if folder.is_symlink() or not resources.is_dir():
        raise ValueError("Invalid app resource directory")
    if not verify:
        folder.mkdir(exist_ok=True)
    total = 0
    for entry in entries:
        raw, files = package(entry)
        total += len(raw)
        if (len(raw) >= 5_000_000 or entry.get("archiveBytes") != len(raw)
                or entry["packageSHA"] != hashlib.sha256(raw).hexdigest()
                or files != entry["files"] or entry["license"] != "project" or entry.get("download")):
            raise ValueError("Built-in package differs from the reviewed catalog: " + entry["id"])
        target = folder / (entry["id"] + ".zip")
        if target.is_symlink():
            raise ValueError("Unexpected symlink")
        if not verify:
            with tempfile.NamedTemporaryFile(dir=folder, delete=False) as out:
                out.write(raw)
                os.fchmod(out.fileno(), 0o644)
            os.replace(out.name, target)
        if not target.is_file() or target.stat().st_nlink != 1 or target.read_bytes() != raw:
            raise ValueError("Unexpected bundled archive")
    if total > 20_000_000 or set(p.name for p in folder.iterdir()) != {k + ".zip" for k in IDS}:
        raise ValueError("Unexpected bundled inventory")
    print("Featured", len(entries), "verified", total, "bytes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("resources", type=Path)
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    stage(args.resources, args.verify)

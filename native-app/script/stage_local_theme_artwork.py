#!/usr/bin/env python3
"""Copy only the checked V2 visual-review assets into an isolated macOS DEBUG app."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import struct
import tempfile
import zipfile

BUNDLE_PREFIX = "com.lsjop.helldivers2fx.native.readme."
OVERLAY = "HD2LocalThemeArtworkV2"
DEBUG_PROOF = (b"--readme-screenshots", b"UI PREVIEW REFUSED", OVERLAY.encode())
MAX_MANIFEST = 64 * 1024
# The paths, byte counts and SHA-256 values were recorded from the supplied V2
# manifest. Treating its untrusted copy as the sole source of truth would also
# accept an altered payload with a freshly recomputed manifest.
ASSETS = {
    "01_Annihilation/hero_battle.png":
        (1_880_174, "64189a575bc2b6a45496366e6b413298563873d6ab1d6548eb0b41c3c13244dc", (2172, 724)),
    "01_Annihilation/sidebar_battle.png":
        (1_705_697, "a4679810a6952294bb6134dc139a9dc04cc8c27270f62c54577884edc83f745b", (724, 2172)),
    "01_Annihilation/footer_battle.png":
        (2_318_101, "549d390ce81816bd327d0884bd2fa31eaf8e73a379363ad5492dd77a0456a16f", (2172, 724)),
    "01_Annihilation/hud_grid.svg":
        (766, "b75d8af320ef572b82895b315800aa7bfc97f1d7506b9f4b027ae13142d31b3a", None),
    "02_ThemePreviews/super_earth.png":
        (1_942_947, "8086caf20a891e4dd335c613427e9ee09cf7375e9dc8c21f0195b06af7aeed5f", (2172, 724)),
    "02_ThemePreviews/annihilation.png":
        (1_944_527, "3d0f0d73b7db03583b69e4e8afd191cac5d4dd8db910d204647a14e765818834", (2172, 724)),
    "04_Shared_Source/super_earth_emblem.png":
        (41_041, "5e2300ba32592eb1b9274f3147e70aa21e0ee3537ff2686b06b6d426b4071ca1", None),
    "04_Shared_Source/fx_badge.png":
        (25_874, "5b66081b3641305677ef4cd2400ce3f2b2f89d51984e633aa0906569a6a409d7", None),
}
BRAND_DIMENSIONS = {"super_earth_emblem.png": (210, 195), "fx_badge.png": (325, 80)}
# Owner's later standalone attachments; roles follow the rendered content, not
# the incoming names. They supersede only the previous private hero and footer.
FINAL_REVIEW_IMAGES = {
    "hero_battle.png":
        (2_242_423, "b13094c787acc452bf9c26a0c0e4e2db27a239291e59ad629298a951e0740862", (2048, 682)),
    "footer_battle.png":
        (1_913_716, "de7372993c02d3f4bbb063faf326d496fc475100af968537b56444225c575b9f", (2048, 682)),
}
REFERENCE = "03_References/target_render.png"
REFERENCE_PIN = (2_855_678, "4e5de4ab3ca44519b9f28081810d6f1ca2bb2b1d68ec12e9b198cce79814c21e", (1586, 992))


def fail(msg):
    raise ValueError(msg)


def regular(path, kind):
    if path.is_symlink() or not (path.is_dir() if kind == "directory" else path.is_file()):
        fail(f"Expected a real {kind}: {path.name}")
    return path


def validate_app(app):
    if app.suffix != ".app":
        fail("Expected an .app bundle")
    app = regular(app, "directory").resolve()
    # Only scratch review artifacts are eligible. Never mutate /Applications,
    # the user's normal app, a release staging path, or tracked source assets.
    scratch = (Path("/tmp").resolve(), Path(tempfile.gettempdir()).resolve())
    if not any(app.is_relative_to(p) for p in scratch):
        fail("Refusing to modify a bundle outside macOS temporary storage")
    contents = regular(app / "Contents", "directory")
    info = plistlib.loads(regular(contents / "Info.plist", "file").read_bytes())
    if (not str(info.get("CFBundleIdentifier", "")).startswith(BUNDLE_PREFIX)
            or info.get("HD2UpdateServiceEnabled") != "NO"):
        fail("Require the isolated review Bundle ID and disabled updater")
    name = info.get("CFBundleExecutable")
    if not isinstance(name, str) or not name or name in (".", "..") or "/" in name:
        fail("Unsafe bundle executable name")
    macos = regular(contents / "MacOS", "directory")
    entry = regular(macos / name, "file")
    dylib = macos / (name + ".debug.dylib")
    binary = entry.read_bytes()
    if dylib.name.encode() in binary:
        binary = regular(dylib, "file").read_bytes()
    if not all(marker in binary for marker in DEBUG_PROOF):
        fail("This binary does not contain the DEBUG-only artwork and review guards")
    return regular(contents / "Resources", "directory")


def checked_entry(z, manifest, path, expected):
    item = manifest.get(path)
    byte_count, digest, dimensions = expected
    if not item or item.get("bytes") != byte_count or item.get("sha256") != digest:
        fail(f"Manifest pin mismatch for {path}")
    if z.getinfo(path).file_size != byte_count:
        fail(f"Archive size mismatch for {path}")
    data = z.read(path)
    if len(data) != byte_count or hashlib.sha256(data).hexdigest() != digest:
        fail(f"Archive hash mismatch for {path}")
    if path.endswith(".png"):
        if data[:16] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR":
            fail(f"Invalid PNG header for {path}")
        found = struct.unpack(">II", data[16:24])
        pinned_dimensions = dimensions or BRAND_DIMENSIONS.get(Path(path).name)
        if found != pinned_dimensions or (dimensions and item.get("pixels") != {
                "width": dimensions[0], "height": dimensions[1]}):
            fail(f"Unexpected native dimensions for {path}")
    return data


def validated_files(archive, with_reference=False):
    with zipfile.ZipFile(regular(archive, "file")) as z:
        names = z.namelist()
        if len(names) != len(set(names)):
            fail("Ambiguous duplicate ZIP member")
        if not 1 <= z.getinfo("manifest.json").file_size <= MAX_MANIFEST:
            fail("Invalid artwork manifest size")
        data = json.loads(z.read("manifest.json"))
        if data.get("version") != "Beta.9 artwork V2" or not isinstance(data.get("files"), list):
            fail("Unrecognized artwork manifest")
        entries = data["files"]
        manifest = {entry["path"]: entry for entry in entries}
        if len(entries) != len(manifest):
            fail("Ambiguous duplicate artwork manifest entry")
        payload = {Path(k).name: checked_entry(z, manifest, k, v) for k, v in ASSETS.items()}
        reference = checked_entry(z, manifest, REFERENCE, REFERENCE_PIN) if with_reference else None
    return payload, reference


def checked_standalone(path, expected):
    byte_count, digest, dimensions = expected
    if regular(path, "file").stat().st_size != byte_count:
        fail("Standalone artwork size mismatch")
    data = path.read_bytes()
    if (len(data) != byte_count or hashlib.sha256(data).hexdigest() != digest
            or data[:16] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR"
            or struct.unpack(">II", data[16:24]) != dimensions):
        fail("Standalone artwork digest or dimensions mismatch")
    return data


def stage(archive, app, reference_out=None, *, flag_hero=None, fleet_footer=None):
    resources = validate_app(app)
    dest = resources / OVERLAY
    payload, reference = validated_files(archive, reference_out is not None)
    if (flag_hero is None) != (fleet_footer is None):
        fail("Supply both standalone images for the final private review")
    if flag_hero is not None:
        for role, source in {"hero_battle.png": flag_hero, "footer_battle.png": fleet_footer}.items():
            payload[role] = checked_standalone(source, FINAL_REVIEW_IMAGES[role])
    if reference_out is not None:
        ref_parent = regular(reference_out.parent, "directory").resolve()
        scratch = (Path("/tmp").resolve(), Path(tempfile.gettempdir()).resolve())
        if (reference_out.suffix.lower() != ".png" or not any(ref_parent.is_relative_to(p) for p in scratch)
                or ref_parent.is_relative_to(resources.parent.parent)
                or reference_out.exists() or reference_out.is_symlink()):
            fail("Reference must be a new PNG in temporary storage outside the App")
    if dest.exists() or dest.is_symlink():
        regular(dest, "directory")
        if {p.name for p in dest.iterdir()} != set(payload) or any(
                regular(dest / n, "file").read_bytes() != data for n, data in payload.items()):
            fail("Refusing to overwrite a different artwork directory")
    else:
        # Validate the whole pack first; install with one same-filesystem rename.
        with tempfile.TemporaryDirectory(prefix=".theme-review-", dir=resources) as tmp:
            pending = Path(tmp) / OVERLAY
            pending.mkdir(mode=0o700)
            for filename, data in payload.items():
                with (pending / filename).open("xb") as f:
                    f.write(data)
            os.rename(pending, dest)
    if reference_out is not None:
        with reference_out.open("xb") as f:
            f.write(reference)
    return {"review_only": True, "files": {k: len(v) for k, v in sorted(payload.items())},
            "total_resource_bytes": sum(map(len, payload.values()))}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("zip", type=Path)
    parser.add_argument("debug_app", type=Path)
    parser.add_argument("--reference-out", type=Path, help="Optional target rendering PNG outside the app")
    parser.add_argument("--flag-hero", type=Path, help="Pinned standalone flag battlefield PNG")
    parser.add_argument("--fleet-footer", type=Path, help="Pinned standalone flying-saucer fleet PNG")
    args = parser.parse_args()
    try:
        print(json.dumps(stage(args.zip, args.debug_app, args.reference_out, flag_hero=args.flag_hero,
                               fleet_footer=args.fleet_footer), indent=2))
    except (ValueError, OSError, KeyError, TypeError, zipfile.BadZipFile) as error:
        parser.exit(1, f"Artwork staging refused: {error}\n")

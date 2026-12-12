#!/usr/bin/env python3
"""Stage reviewed art for distribution or the isolated FXFG acceptance App."""
import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import shutil
import tempfile

STABLE_ID = "com.lsjop.helldivers2fx.native.phase1"
BETA_ID = STABLE_ID + ".beta"
ACCEPTANCE_ID = BETA_ID + ".fxfg-dev-acceptance"
ART = "BetaThemeArtworkV1"
PRIVATE = "HD2LocalThemeArtworkV2"
NATIVE = Path(__file__).resolve().parents[1]
PINS = {
    "hero_battle.png": (2_242_423, "b13094c787acc452bf9c26a0c0e4e2db27a239291e59ad629298a951e0740862"),
    "sidebar_battle.png": (1_705_697, "a4679810a6952294bb6134dc139a9dc04cc8c27270f62c54577884edc83f745b"),
    "footer_battle.png": (1_913_716, "de7372993c02d3f4bbb063faf326d496fc475100af968537b56444225c575b9f"),
    "hud_grid.svg": (766, "b75d8af320ef572b82895b315800aa7bfc97f1d7506b9f4b027ae13142d31b3a"),
    "super_earth.png": (1_942_947, "8086caf20a891e4dd335c613427e9ee09cf7375e9dc8c21f0195b06af7aeed5f"),
    "annihilation.png": (1_944_527, "3d0f0d73b7db03583b69e4e8afd191cac5d4dd8db910d204647a14e765818834"),
}
# Same PNG bytes as the 0908 review. Use existing artwork catalog entries
# in the release rather than ship duplicate copies of the two marks.
BRANDS = {
    "SidebarFXBadge.imageset/fx_badge.png":
        (25_874, "5b66081b3641305677ef4cd2400ce3f2b2f89d51984e633aa0906569a6a409d7"),
    "SidebarSuperEarthEmblem.imageset/super_earth_emblem.png":
        (41_041, "5e2300ba32592eb1b9274f3147e70aa21e0ee3537ff2686b06b6d426b4071ca1"),
}


def exists(path):
    return path.exists() or path.is_symlink()


def verified_bytes(path, pin):
    if (path.is_symlink() or not path.is_file() or path.stat().st_size != pin[0]):
        raise ValueError(f"Missing or invalid themed artwork: {path.name}")
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != pin[1]:
        raise ValueError(f"Themed artwork hash mismatch: {path.name}")
    return data


def validate(folder):
    if folder.is_symlink() or not folder.is_dir() or {p.name for p in folder.iterdir()} != set(PINS):
        raise ValueError(f"Unexpected or missing files in {ART}")
    return {name: verified_bytes(folder / name, pin) for name, pin in PINS.items()}


def is_release_identity(bundle_id, channel):
    return (bundle_id, channel) in {(STABLE_ID, "stable"), (BETA_ID, "beta")}


def stage(resources, env, native=NATIVE):
    if resources.is_symlink() or not resources.is_dir():
        raise ValueError("Expected an existing app resources directory")
    target = resources / ART
    bundle_id = env.get("PRODUCT_BUNDLE_IDENTIFIER")
    channel = env.get("HD2_UPDATE_CHANNEL")
    release = env.get("CONFIGURATION") == "Release"
    internal = "FXFG_INTERNAL_ACCEPTANCE" in env.get("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "").split()
    acceptance = (internal and env.get("CONFIGURATION") == "Debug" and bundle_id == ACCEPTANCE_ID
                  and channel == "beta" and env.get("HD2_UPDATE_ENABLED") == "NO")
    if (release or acceptance) and exists(resources / PRIVATE):
        raise ValueError("A private review pack must never enter a distribution or FXFG acceptance bundle")
    if not acceptance and (internal or bundle_id == ACCEPTANCE_ID):
        raise ValueError("Mismatched FXFG acceptance artwork identity")
    if not acceptance and not (release and is_release_identity(bundle_id, channel)):
        # Remove stale public assets from unrecognized and ordinary Debug builds.
        if exists(target):
            if target.is_symlink() or not target.is_dir():
                raise ValueError("Unexpected Beta artwork staging path")
            shutil.rmtree(target)
        return
    payload = validate(native / ART)
    for name, pin in BRANDS.items():
        verified_bytes(native / "Assets.xcassets" / name, pin)
    if exists(target):
        if target.is_symlink() or not target.is_dir():
            raise ValueError("Unexpected Beta artwork staging path")
        shutil.rmtree(target)
    with tempfile.TemporaryDirectory(prefix=".beta-theme-", dir=resources) as td:
        ready = Path(td) / ART
        ready.mkdir()
        for name, data in payload.items():
            (ready / name).write_bytes(data)
        ready.rename(target)
    print(f"Verified and staged {len(payload)} reviewed art files ({sum(map(len, payload.values()))} bytes)")


def verify_app(app):
    contents = app / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    resources = contents / "Resources"
    if not is_release_identity(info.get("CFBundleIdentifier"), info.get("HD2UpdateChannel")):
        raise ValueError("Expected the matching Stable or Beta distribution identity")
    if exists(resources / PRIVATE):
        raise ValueError("Packaged release unexpectedly contains a private review pack")
    data = validate(resources / ART)
    print(f"Verified {len(data)} deployed release art files ({sum(map(len, data.values()))} bytes)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--resources", type=Path, help="Stage for this Xcode build identity")
    group.add_argument("--verify-app", type=Path, help="Verify the final installation copy")
    args = parser.parse_args()
    try:
        if args.verify_app is not None:
            verify_app(args.verify_app)
        else:
            stage(args.resources, os.environ)
    except (OSError, ValueError) as exc:
        parser.exit(1, f"Release artwork gate: {exc}\n")

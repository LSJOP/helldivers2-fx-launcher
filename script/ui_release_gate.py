#!/usr/bin/env python3
"""Check a built Beta, not just the source tree. Never launches or signs the App.

For local comparisons add --screenshot FILE for each real window capture. The
JSON binds those files to this App; it does not assert visual or audio review.
Use --internal-acceptance only on the isolated Debug candidate, never in CI.
"""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys

NATIVE = Path(__file__).resolve().parents[1] / "native-app"
sys.path.insert(0, str(NATIVE / "script"))
import stage_beta_theme_artwork as art
sys.path.pop(0)

# 090eeb1 artwork promoted to Stable f68107e, plus the Beta.7 controls (5c741ca).
# LocalThemeArtwork returns an empty set if either compiled sidebar mark is missing.
IMAGES = {
    "SidebarFXBadge", "SidebarSuperEarthEmblem", "SidebarArtworkEnglish",
    "SidebarLauncherLogoEnglish", "SidebarSoldiers", "SuperEarthBridgeHeader",
    "AnnihilationBridgeHeader", "SuperEarthCityCinematic", "HelldiverHero",
    "Beta9RedHero", "Beta9RedSidebar", "Beta9RedFooter",
    "Beta9ThemePreviewGold", "Beta9ThemePreviewRed",
}
SOUNDS = {"ui_" + cue + ".wav" for cue in (
    "startup", "click", "navigation", "select", "theme_switch", "game_launch", "success", "failure")}
# SHA-256 over sorted NUL-terminated filenames followed by their raw SHA-256s.
SOUND_SET_SHA256 = "4d685bbb2e0cbabadb49547683c92a58f85274ad9854d9588826c8f023019887"
LANGUAGES = {"en", "zh-CN", "zh-TW", "ja", "ko", "ru", "es", "de", "fr", "pt-BR"}
LABELS = {
    "ui.theme.title", "ui.theme.superEarth", "ui.theme.annihilation",
    "ui.theme.effects.borderBrightness", "ui.theme.effects.borderSpeed",
    "ui.theme.effects.particleDensity", "ui.theme.effects.particleSpeed",
    "ui.theme.effects.particleSize", "ui.theme.effects.reset",
    "ui.graphics.title", "ui.graphics.tool", "ui.dashboard.graphics.field",
    "ui.fxfg.mode", "ui.fxfg.performance", "ui.fxfg.quality", "ui.fxfg.state.unconfirmed",
    "ui.fps.title", "ui.fxfg.toggle", "ui.audio.enabled", "ui.audio.volume",
}


def digest(path):
    if path.is_symlink() or not path.is_file() or not path.stat().st_size:
        raise ValueError("Missing or invalid file: " + path.name)
    return hashlib.sha256(path.read_bytes()).hexdigest()


def check_resources(resources):
    if art.exists(resources / art.PRIVATE):
        raise ValueError("Unexpected private review overlay")
    art.validate(resources / art.ART)
    catalog = resources / "Assets.car"
    if catalog.is_symlink() or not catalog.is_file():
        raise ValueError("Missing or invalid compiled asset catalog")
    records = json.loads(subprocess.check_output(
        ["/usr/bin/xcrun", "assetutil", "--info", str(catalog)]))
    missing = IMAGES - {row.get("Name") for row in records if row.get("AssetType") == "Image"}
    if missing:
        raise ValueError("Missing compiled UI images: " + ", ".join(sorted(missing)))

    # InterfaceSoundChecks.swift pins and decodes these eight V3 source clips.
    # Pin the installed set too: a correct source set can be staged wrongly.
    sounds = resources / "Beta9InterfaceSounds"
    if sounds.is_symlink() or not sounds.is_dir() or {p.name for p in sounds.iterdir()} != SOUNDS:
        raise ValueError("Expected exactly eight interface sounds")
    audio = hashlib.sha256()
    for name in sorted(SOUNDS):
        audio.update(name.encode() + b"\0" + bytes.fromhex(digest(sounds / name)))
    if audio.hexdigest() != SOUND_SET_SHA256:
        raise ValueError("Incorrect interface sound set (expected approved V3)")
    locales = resources / "native-locales.json"
    if locales.is_symlink():
        raise ValueError("Unexpected localization link")
    labels = json.loads(locales.read_bytes())
    for language in LANGUAGES:
        for key in LABELS:
            value = labels.get(language, {}).get(key)
            if not isinstance(value, str) or not value.strip():
                raise ValueError(f"Missing UI label: {language} {key}")


def check_app(app, internal, screenshots, report, expected_commit=None, expected_beta=None):
    contents = app / "Contents"
    resources = contents / "Resources"
    if any(p.is_symlink() for p in (app, contents, resources, contents / "MacOS",
                                    contents / "Info.plist", resources / "BuildMetadata.json")):
        raise ValueError("Expected a regular App bundle and metadata")
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    meta = json.loads((resources / "BuildMetadata.json").read_bytes())
    identifier = info["CFBundleIdentifier"]
    report.update(bundle_id=identifier, beta_version=info["HD2BetaReleaseVersion"],
                  metadata={k: meta[k] for k in ("commit", "version", "build", "configuration",
                                                "source_dirty", "built_at")},
                  visual_review="not_evaluated")
    name = info["CFBundleExecutable"]
    if Path(name).name != name:
        raise ValueError("Invalid executable name")
    executable = contents / "MacOS" / name
    binaries = [executable]
    debug_image = executable.with_name(name + ".debug.dylib")
    if art.exists(debug_image):
        binaries.append(debug_image)  # Xcode Debug commonly uses a tiny launcher stub.
    report["code_sha256"] = {file.name: digest(file) for file in binaries}
    if screenshots:
        report["app_path"] = str(app.resolve())
        report["captures"] = [{"name": path.name, "sha256": digest(path)} for path in screenshots]
    if (info["HD2UpdateChannel"] != "beta" or meta["version"] != info["CFBundleShortVersionString"]
            or meta["build"] != info["CFBundleVersion"] or not re.fullmatch(r"[0-9a-f]{40}", meta["commit"])
            or not re.fullmatch(re.escape(meta["version"]) + r"-beta\.[1-9][0-9]*", info["HD2BetaReleaseVersion"])):
        raise ValueError("Expected matching Beta identity and build metadata")
    if expected_commit is not None and meta["commit"] != expected_commit:
        raise ValueError("App commit differs from reviewed source")
    if expected_beta is not None and info["HD2BetaReleaseVersion"] != expected_beta:
        raise ValueError("Unexpected Beta version")
    if internal:
        if (identifier != art.ACCEPTANCE_ID or meta["configuration"] != "Debug"
                or info.get("HD2UpdateServiceEnabled") != "NO"):
            raise ValueError("Expected the isolated, update-disabled FXFG acceptance App")
    elif (identifier != art.BETA_ID or meta["configuration"] != "Release"
          or meta["source_dirty"] is not False or len(binaries) != 1):
        raise ValueError("Expected a clean Beta Release, not an internal acceptance build")
    check_resources(resources)
    report.update(public_art=len(art.PINS), required_images=len(IMAGES),
                  sounds=len(SOUNDS), locales=len(LANGUAGES))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--internal-acceptance", action="store_true")
    parser.add_argument("--expected-commit")
    parser.add_argument("--expected-beta")
    parser.add_argument("--screenshot", type=Path, action="append", default=[])
    args = parser.parse_args()
    result = {"ui_bundle": "FAIL", "scope": "internal" if args.internal_acceptance else "release"}
    try:
        check_app(args.app, args.internal_acceptance, args.screenshot, result,
                  args.expected_commit, args.expected_beta)
    except (OSError, ValueError, KeyError, TypeError, AttributeError, plistlib.InvalidFileException,
            subprocess.CalledProcessError) as error:
        result["error"] = str(error)
    else:
        result["ui_bundle"] = "PASS"
    print(json.dumps(result, ensure_ascii=False, sort_keys=True))
    sys.exit(0 if result["ui_bundle"] == "PASS" else 1)

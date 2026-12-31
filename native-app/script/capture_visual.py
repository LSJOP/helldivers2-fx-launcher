#!/usr/bin/env python3
"""Capture only signed, isolated Stable windows. Never writes to the reference set."""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import plistlib
import subprocess as sp
import sys
import tempfile
import time

NATIVE = Path(__file__).resolve().parents[1]
ROOT = NATIVE.parent
PRIVATE = ROOT / "evidence"
PAGES = ("dashboard", "performance", "mods", "logs", "settings")
THEMES = ("superEarth", "annihilation")
IDENTITY = "com.lsjop.helldivers2fx.native.phase1"
PRODUCT = "HELLDIVERS 2 FX Launcher"
POLICY = r"""
(version 1)
(allow default)
(deny network-outbound (remote ip "*:*"))
(deny mach-lookup (global-name "com.apple.cfprefsd.agent") (global-name "com.apple.cfprefsd.daemon"))
(deny process-exec (require-not (require-any (literal (param "EXE")) (literal "/bin/ps"))))
(deny file-write* (subpath "/Applications") (subpath (param "APP")))
(deny file-read-data file-write* (require-all
    (require-any (subpath "/Users") (subpath "/Volumes") (subpath "/System/Volumes/Data/Volumes"))
    (require-not (require-any (subpath (param "HOME")) (subpath (param "APP"))))))
(deny file-read* file-write* (regex #"\.[iI][mM][gG]$") (regex #"^/dev/r?disk[0-9]")
    (subpath (param "KEYS")) (subpath (param "SSH")) (subpath (param "FXDATA"))
    (subpath (param "STABLE")) (subpath (param "BETA")))
"""


def require(condition, message):
    if not condition:
        raise ValueError(message)


def inspect_app(app):
    require(app == app.resolve() and app.is_relative_to(PRIVATE.resolve())
            and app.name == PRODUCT + ".app", "Use a dedicated, extracted App under ignored evidence/")
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    meta = json.loads((app / "Contents/Resources/BuildMetadata.json").read_bytes())
    require(info["CFBundleIdentifier"] == IDENTITY and info["HD2UpdateChannel"] == "stable"
            and meta["configuration"] == "Release" and meta["source_dirty"] is False
            and info["CFBundleShortVersionString"] == meta["version"] and info["CFBundleVersion"] == meta["build"]
            and info["CFBundleExecutable"] == PRODUCT, "Not a clean Stable build")
    sp.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    sp.run([sys.executable, "-IB", str(NATIVE / "checks/bundle_name_checks.py"), "--app", str(app)], check=True)
    sp.run([sys.executable, "-IB", str(NATIVE / "script/stage_beta_theme_artwork.py"), "--verify-app", str(app)], check=True)
    return {k: meta[k] for k in ("version", "build", "commit", "configuration")}


def launch(app, home, theme, log):
    # Run the executable directly. Forbid FX and helper processes in the child
    # and descendants. Keep preferences and the entire profile out of the play account.
    exe = app / "Contents/MacOS" / PRODUCT
    for sub in ("Library/Preferences", "Library/Application Support", "Library/Caches", "tmp"):
        (home / sub).mkdir(parents=True)
    profile = Path.home()
    support = profile / "Library/Application Support"
    params = dict(APP=app, EXE=exe, HOME=home, KEYS=profile / "Library/Keychains", SSH=profile / ".ssh",
                  FXDATA=support / "es.fxgam.steamac", STABLE=support / IDENTITY, BETA=support / (IDENTITY + ".beta"))
    args = ["/usr/bin/sandbox-exec"]
    for key, val in params.items():
        args.extend(["-D", key + "=" + str(val)])
    args.extend(["-p", POLICY, str(exe), "-AppleLanguages", "(zh-Hans)", "-NativeLanguage", "zh-CN",
                 "-NativeInterfaceTheme", theme, "-NativeAppearance", "dark", "-NativeAutomaticUpdateChecks", "NO",
                 "-NativeRememberedRuntimeRoot", "", "-NativeDefaultFXPath", "", "-NativeCredentialAutoLoadDisabled", "YES",
                 "-ApplePersistenceIgnoreState", "YES", "-NSQuitAlwaysKeepsWindows", "NO"])
    env = {k: os.environ[k] for k in ("USER", "LOGNAME", "LANG", "SHELL", "__CF_USER_TEXT_ENCODING") if k in os.environ}
    env.update(HOME=str(home), CFFIXED_USER_HOME=str(home), TMPDIR=str(home / "tmp") + "/",
               PATH="/usr/bin:/bin:/usr/sbin:/sbin")
    return sp.Popen(args, cwd=home, env=env, stdout=log, stderr=log)


def capture(app, meta, output, helper, theme, pages, mod_tabs=False):
    def control(action, arg="none"):
        require(child.poll() is None, "Capture App exited")
        return sp.check_output([str(helper), str(child.pid), str(app / "Contents/MacOS" / PRODUCT), action, str(arg)],
                               text=True, timeout=15)

    def take(page):
        info = json.loads(control("inspect"))
        require("总览" in info["headings"], "Unexpected language or window")
        name = theme + "-" + page + ".jpg"
        image = output / name
        require(child.poll() is None and not image.exists(), "Unsafe capture path or ended process")
        sp.run(["/usr/sbin/screencapture", "-x", "-o", "-l", str(info["window"]), "-t", "jpg", str(image)],
               check=True, timeout=10)
        dimensions = sp.check_output(["/usr/bin/sips", "-g", "pixelWidth", "-g", "pixelHeight", str(image)], text=True)
        pixels = [int(line.split()[-1]) for line in dimensions.splitlines() if line.strip().startswith("pixel")]
        require(pixels == [2360, 1700], "Screenshots require the reference display scale (2x)")
        return dict(file=name, page=page, theme=theme, frames=info["frames"],
                    capturedAt=datetime.datetime.now(datetime.timezone.utc).isoformat(),
                    sha256=hashlib.sha256(image.read_bytes()).hexdigest())

    # A removable volume redirects Foundation's atomic saves to its shared
    # .TemporaryItems, outside the profile boundary. Keep the private profile
    # on the system volume so normal storage works without expanding access.
    with tempfile.TemporaryDirectory(prefix="hd2fx-visual-", dir="/private/tmp") as temp, \
            (output / (theme + ".log")).open("x") as log:
        child = launch(app, Path(temp), theme, log)
        records = []
        try:
            time.sleep(2.7)
            control("resize")
            time.sleep(0.65)
            dismissed = control("ordinary").strip()
            if dismissed:
                print(theme, "dismissed", dismissed, "in the disposable profile")
                time.sleep(0.65)
            for page in pages:
                control("navigate", page)
                time.sleep(1.1)
                if page == "logs":
                    control("logs")
                    time.sleep(0.4)
                records.append(take(page))
                if mod_tabs and page == "mods":
                    # Additional shots are evidence only. Keep them separate
                    # from the approved five-page reference and its manifest.
                    reference = records[-1]["frames"]
                    keys = ("toolbar", "tab", "sites", "scan", "more", "environment")
                    extra = []
                    for tab in ("installed", "local"):
                        control("mod-tab", tab)
                        time.sleep(0.55)
                        shot = take("mods-" + tab)
                        frames = shot["frames"]
                        for suffix in keys:
                            key = "mods." + suffix
                            require(key in reference and key in frames and
                                    all(abs(x-y) < 0.5 for x, y in zip(reference[key], frames[key])),
                                    f"{theme} {tab} moved {key}")
                        require(("mods.dropArea" in frames) == (tab == "local") and
                                ("mods.category" in frames) == (tab == "installed"),
                                f"Unexpected MOD content in {tab}")
                        extra.append(shot)
                    (output / (theme + "-mod-tabs.json")).write_text(json.dumps(extra, indent=2) + "\n")
        finally:
            # Only the private child of this invocation.
            if child.poll() is None:
                child.terminate()
                child.wait(timeout=10)
        return records


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--themes", nargs="+", choices=THEMES, default=THEMES)
    parser.add_argument("--pages", nargs="+", choices=PAGES, default=PAGES)
    parser.add_argument("--mod-tabs", action="store_true", help="Also capture and compare the three MOD toolbar layouts")
    args = parser.parse_args()
    os.umask(0o077)
    app = args.app.absolute()
    output = args.output.absolute()
    require(output == output.resolve() and output.is_relative_to(PRIVATE.resolve())
            and not output.is_relative_to(app) and not output.exists(), "Select a fresh path under evidence/")
    meta = inspect_app(app)
    output.mkdir(parents=True)
    helper = output / "visual-window"
    sp.run(["/usr/bin/xcrun", "swiftc", str(NATIVE / "checks/VisualCapture.swift"), "-o", str(helper)], check=True)
    sp.run([str(helper), "--access"], check=True)
    manifest = dict(schema=1, app=meta, language="zh-CN", appearance="dark", window=[1180, 850], scale=2,
                    state="fresh isolated profile, FX disconnected, network disabled, logs filtered to Host FX", captures=[])
    for theme in args.themes:
        require(sp.run(["/usr/bin/pgrep", "-x", "steamac-vm"], stdout=sp.DEVNULL).returncode == 1,
                "Postpone window capture while FX is active")
        results = capture(app, meta, output, helper, theme, args.pages, args.mod_tabs)
        manifest["captures"].extend(results)
        (output / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
        print(theme, [item["page"] for item in results])


if __name__ == "__main__":
    main()

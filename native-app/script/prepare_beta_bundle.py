#!/usr/bin/env python3
"""Decorate only a newly built, dedicated Beta bundle, before codesigning."""
import plistlib
import subprocess
import sys
from pathlib import Path

app = Path(sys.argv[1])
info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
assert app.name == "HELLDIVERS 2 FX Launcher Beta.app"
assert info["CFBundleIdentifier"] == "com.lsjop.helldivers2fx.native.phase1.beta"
assert info["HD2UpdateChannel"] == "beta"
resources = app / "Contents/Resources"
paths = sorted(resources.glob("*.lproj/InfoPlist.strings"))
assert len(paths) == len(info["CFBundleLocalizations"])
for path in paths:
    data = plistlib.loads(subprocess.check_output(
        ["/usr/bin/plutil", "-convert", "xml1", "-o", "-", str(path)]
    ))
    for key in ("CFBundleName", "CFBundleDisplayName"):
        assert data[key] and not data[key].endswith(" Beta")
        data[key] += " Beta"
    path.write_bytes(plistlib.dumps(data, fmt=plistlib.FMT_BINARY))

subprocess.run(["/usr/bin/xcrun", "swift", str(Path(__file__).with_name("badge_beta_icon.swift")),
                str(resources / "AppIcon.icns")], check=True)

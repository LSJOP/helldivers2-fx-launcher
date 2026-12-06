import hashlib
import json
import os
from pathlib import Path
import plistlib
import tempfile
from unittest import TestCase
import zipfile

from component_size_report import measure


class ComponentSizeReportTests(TestCase):
    def test_measures_artifact_bytes_and_component_evidence(self):
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            app = root / "Game.app"
            resources = app / "Contents/Resources"
            fx = resources / "Deployment/RF-FEX"
            fx.mkdir(parents=True)
            (fx / "binary").write_bytes(b"12345")
            os.link(fx / "binary", fx / "alias")
            proton = resources / "Deployment/Proton-JE"
            proton.mkdir()
            archive = proton / "payload.tar.xz"
            archive.write_bytes(b"compressed")
            (resources / "environment-profile-v1.json").write_text(json.dumps({
                "id": "shared", "fx": ["1.9.17", "1.10.1"],
                "fxVariants": [{"id": "alternate"}],
            }))
            (resources / "deployment-components-v1.json").write_text(json.dumps({
                "bundleArchives": [{
                    "name": "Proton-JE", "version": "test", "architecture": "x86_64",
                    "bundlePath": "Deployment/Proton-JE/payload.tar.xz",
                    "bytes": archive.stat().st_size, "sha256": hashlib.sha256(b"compressed").hexdigest(),
                    "unpackedBytes": 123, "profiles": ["shared"], "scopeReason": "fixture",
                }],
            }))
            (app / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleShortVersionString": "1.6.0", "CFBundleVersion": "2026120601",
            }))
            (root / "Game-arm64.dmg").write_bytes(b"image")
            with zipfile.ZipFile(root / "Game-arm64.zip", "w") as packed:
                packed.writestr("hello", "world")
            baseline = {"dmgBytes": 3, "comparableDeploymentModulesBytes": {"rf-fex": 3, "proton-je": 6}}
            report = measure(app, root, baseline)
            self.assertEqual(report["current"]["dmgBytes"], 5)
            self.assertEqual(report["artifacts"]["Game-arm64.zip"]["expandedBytes"], 5)
            self.assertEqual(report["profileScopeBundleBytes"], {"A": 5, "B": 0, "C": 10, "unknown": 0})
            self.assertEqual(report["components"][1]["deployedExpandedBytes"], 123)
            self.assertEqual(report["baselineDeltas"]["comparableDeploymentModulesBytes"], 6)
            self.assertEqual(report["baselineDeltas"]["dmgBytes"], 2)
            self.assertEqual(report["current"]["appBundleLogicalBytes"] -
                             report["current"]["appBundleUniqueFileBytes"], 5)
            archive_alias = archive.with_name("alias.tar.xz")
            os.link(archive, archive_alias)
            self.assertEqual(measure(app, root)["duplicateArchiveBytes"], 0)
            duplicate = archive.with_name("duplicate.tar.xz")
            duplicate.write_bytes(archive.read_bytes())
            self.assertEqual(measure(app, root)["duplicateArchiveBytes"], archive.stat().st_size)
            archive_alias.unlink()
            duplicate.unlink()
            archive.write_bytes(b"mismatchxx")
            (fx.parent / "unlisted").write_bytes(b"unknown")
            report = measure(app, root)
            self.assertIsNone(report["components"][1]["deployedExpandedBytes"])
            self.assertEqual(report["profileScopeBundleBytes"]["unknown"], 7)
            self.assertIsNone(report["nonUniversalBytes"])
            self.assertIsNone(report["unreferencedBytes"])
            self.assertIsNone(report["baselineDeltas"]["comparableDeploymentModulesBytes"])

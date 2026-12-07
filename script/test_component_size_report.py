import hashlib
import json
import os
from pathlib import Path
import plistlib
import tempfile
from unittest import TestCase
from unittest.mock import patch
from types import SimpleNamespace
import zipfile

from component_size_report import beta_baseline, measure, previous_beta_tag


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
            report = measure(app, root, baseline, {"tag": "v1.6.0-beta.3", "dmgBytes": 4,
                "nonUniversalBytes": 8, "profileScopeBundleBytes": {"A": 4, "B": 0, "C": 8, "unknown": 0}})
            self.assertEqual(report["current"]["dmgBytes"], 5)
            self.assertEqual(report["artifacts"]["Game-arm64.zip"]["expandedBytes"], 5)
            self.assertEqual(report["profileScopeBundleBytes"], {"A": 5, "B": 0, "C": 10, "unknown": 0})
            self.assertEqual(report["components"][1]["deployedExpandedBytes"], 123)
            self.assertEqual(report["baselineDeltas"]["comparableDeploymentModulesBytes"], 6)
            self.assertEqual(report["baselineDeltas"]["dmgBytes"], 2)
            self.assertEqual(report["deltasByBaseline"]["previousBeta"]["dmgBytes"], 1)
            self.assertEqual(report["deltasByBaseline"]["previousBeta"]["nonUniversalBytes"], 2)
            self.assertEqual(report["deltasByBaseline"]["previousBeta"]["profileScopeBundleBytes"]["C"], 2)
            self.assertIsNone(report["deltasByBaseline"]["previousBeta"]["appBundleLogicalBytes"])
            self.assertIsNone(report["deltasByBaseline"]["stable"]["nonUniversalBytes"])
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

    def test_selects_previous_numeric_published_beta_only(self):
        releases = [{"tagName": tag, "isDraft": draft, "isPrerelease": pre} for tag, draft, pre in (
            ("v1.6.0-beta.15", False, True), ("v1.6.0-beta.11", False, True),
            ("v1.6.0-beta.10", False, True), ("v1.6.0-beta.9", False, True),
            ("v1.6.0-beta.10", True, False), ("v1.7.0-beta.1", False, True),
            ("v1.6.0", False, False))]
        self.assertEqual(previous_beta_tag(releases, "v1.6.0-beta.11"), "v1.6.0-beta.10")
        self.assertIsNone(previous_beta_tag(releases, "v1.6.0-beta.8"))

    def test_verifies_beta_report_asset_digest_version_and_asset_metadata(self):
        tag = "v1.6.0-beta.3"
        report = {"schema": 1, "bundleVersion": "1.6.0", "current": {
            "dmgBytes": 100, "fullUpdateZIPBytes": 90, "appBundleLogicalBytes": 120},
            "componentBundleBytes": 80, "profileScopeBundleBytes": {"A": 80, "B": 0, "C": 0, "unknown": 0}}
        payload = json.dumps(report).encode()
        release = {"tagName": tag, "isDraft": False, "isPrerelease": True, "assets": [
            {"name": f"HELLDIVERS2-FX-Launcher-{tag}-arm64.dmg", "size": 100},
            {"name": f"HELLDIVERS2-FX-Launcher-{tag}-arm64.zip", "size": 90},
            {"name": "component-size-report.json", "size": len(payload), "digest": "sha256:" + hashlib.sha256(payload).hexdigest()},
        ]}
        with patch("component_size_report.gh_json", side_effect=[[release], release]), patch(
                "component_size_report.subprocess.run", return_value=SimpleNamespace(stdout=payload)):
            result = beta_baseline("owner/repo", "v1.6.0-beta.4")
        self.assertEqual(result["appBundleLogicalBytes"], 120)
        self.assertEqual(result["componentBundleBytes"], 80)
        for modified in (payload[:-1], payload.replace(b"120", b"121")):
            with patch("component_size_report.gh_json", side_effect=[[release], release]), patch(
                    "component_size_report.subprocess.run", return_value=SimpleNamespace(stdout=modified)):
                result = beta_baseline("owner/repo", "v1.6.0-beta.4")
            self.assertEqual(result["dmgBytes"], 100)
            self.assertNotIn("appBundleLogicalBytes", result)

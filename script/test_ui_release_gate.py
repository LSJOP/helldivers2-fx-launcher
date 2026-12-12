"""Source-level regressions and isolated package faults. No GUI, keys or FX."""
import json
from pathlib import Path
import plistlib
import re
import shutil
import tempfile
import unittest
from unittest.mock import patch

import ui_release_gate as gate


class UIContract(unittest.TestCase):
    def test_approved_layout_and_controls_still_connected(self):
        # Keep the visible controls, not a hash of Swift files that also integrate FXFG.
        required = {
            "Views/DashboardView.swift": (
                "DashboardCards(", "left: $leftDetail, right: $rightDetail",
                "DashboardDetailPanel(showFirst: leftDetail == .graphics)",
                "DashboardDetailPanel(showFirst: rightDetail == .network)",
                "DashboardFrameRateDetail(", "InterfaceThemeCard(state: state)",
                "state.selectCompatibilityTool(", "state.selectGraphicsMode(",
                "GraphicsMode.dx11, .dx12", "graphics.proton-fx-actions",
                "state.requestMetalFX(", "dashboard.metalfx-request", "dashboard.metalfx-status"),
            "Views/SidebarView.swift": (
                'LocalThemeArtwork.image("sidebar_battle.png")',
                'LocalThemeArtwork.image("fx_badge.png")',
                'LocalThemeArtwork.image("super_earth_emblem.png")'),
            "Views/SettingsView.swift": (
                "settings.language", "settings.appearance", "state.setInterfaceSounds",
                "state.setInterfaceVolume", "ConnectionSettingsView(", "SoftwareUpdateView(",
                "ConfigurationBackupView(", "BuildIdentityView("),
            "App/DesignSystem/TacticalTheme.swift": (
                "ForEach(InterfaceTheme.allCases)", "state.resetVisualEffectTuning",
                "tuningSlider(.borderBrightness)", "tuningSlider(.borderSpeed)",
                "tuningSlider(.particleDensity)", "tuningSlider(.particleSpeed)",
                "tuningSlider(.particleSize)"),
        }
        for file, controls in required.items():
            source = (gate.NATIVE / file).read_text()
            source = re.sub(r"//[^\n]*|/\*.*?\*/", "", source, flags=re.S)
            compact = "".join(source.split())
            for control in controls:
                with self.subTest(file=file, control=control):
                    self.assertTrue("".join(control.split()) in compact, control)

    def test_internal_loader_uses_public_art_before_debug_fallback(self):
        source = (gate.NATIVE / "App/DesignSystem/TacticalColors.swift").read_text()
        # Staging alone is insufficient: the runtime must also select the public pack.
        _, marker, tail = source.partition("#if FXFG_INTERNAL_ACCEPTANCE")
        self.assertTrue(marker)
        branch, debug, _ = tail.partition("#elseif DEBUG")
        self.assertTrue(debug)
        self.assertIn('".beta.fxfg-dev-acceptance"', branch)
        self.assertIn('"HD2UpdateChannel") as? String == "beta"', branch)
        self.assertIn('"HD2UpdateServiceEnabled") as? String == "NO"', branch)
        self.assertIn(f'directoryName = "{gate.art.ART}"', branch)
        self.assertNotIn(gate.art.PRIVATE, branch)
        self.assertIn("#if DEBUG && !FXFG_INTERNAL_ACCEPTANCE", tail)

    def test_distribution_does_not_accept_the_internal_mode(self):
        shell = (gate.NATIVE / "script/check_release_bundle.sh").read_text()
        self.assertIn('script/ui_release_gate.py" --app "$APP"', shell)
        self.assertNotIn("--internal-acceptance", shell)


class InstalledUI(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.app = Path(tmp.name) / "Fixture.app"
        contents = self.app / "Contents"
        self.resources = contents / "Resources"
        self.resources.mkdir(parents=True)
        (contents / "MacOS").mkdir()
        (contents / "MacOS/Fixture").write_bytes(b"fixture only")
        self.info = dict(CFBundleIdentifier=gate.art.BETA_ID, CFBundleExecutable="Fixture",
                         CFBundleShortVersionString="1.6.1", CFBundleVersion="123",
                         HD2BetaReleaseVersion="1.6.1-beta.8", HD2UpdateChannel="beta")
        self.metadata = dict(version="1.6.1", build="123", commit="a" * 40,
                             configuration="Release", source_dirty=False, built_at="2026-12-13T00:00:00Z")
        shutil.copytree(gate.NATIVE / gate.art.ART, self.resources / gate.art.ART)
        source = gate.NATIVE / "Resources"
        shutil.copytree(source / "Beta9InterfaceSounds", self.resources / "Beta9InterfaceSounds")
        shutil.copyfile(source / "native-locales.json", self.resources / "native-locales.json")
        (self.resources / "Assets.car").write_bytes(b"fixture only")
        self.images = set(gate.IMAGES)

    def verify(self, internal=False, **kwargs):
        (self.resources.parent / "Info.plist").write_bytes(plistlib.dumps(self.info))
        (self.resources / "BuildMetadata.json").write_text(json.dumps(self.metadata))
        records = [{"Name": name, "AssetType": "Image"} for name in self.images]
        with patch.object(gate.subprocess, "check_output", return_value=json.dumps(records)):
            report = {}
            gate.check_app(self.app, internal, [], report, **kwargs)
            self.assertEqual(report["visual_review"], "not_evaluated")

    def test_mismatched_ci_identity_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "commit"):
            self.verify(expected_commit="b" * 40)
        with self.assertRaisesRegex(ValueError, "Unexpected Beta version"):
            self.verify(expected_beta="1.6.1-beta.7")

    def test_current_release_and_missing_public_art(self):
        self.verify()
        (self.resources / gate.art.ART / "hero_battle.png").unlink()
        with self.assertRaisesRegex(ValueError, gate.art.ART):
            self.verify()

    def test_missing_compiled_sidebar_badge_and_private_overlay(self):
        self.images.remove("SidebarFXBadge")
        with self.assertRaisesRegex(ValueError, "SidebarFXBadge"):
            self.verify()
        (self.resources / gate.art.PRIVATE).mkdir()
        with self.assertRaisesRegex(ValueError, "overlay"):
            self.verify()

    def test_incomplete_catalog_and_changed_audio(self):
        catalog = self.resources / "native-locales.json"
        labels = json.loads(catalog.read_bytes())
        del labels["zh-CN"]["ui.graphics.tool"]
        catalog.write_text(json.dumps(labels))
        with self.assertRaisesRegex(ValueError, "ui.graphics.tool"):
            self.verify()
        (self.resources / "Beta9InterfaceSounds/ui_startup.wav").write_bytes(b"stale")
        with self.assertRaisesRegex(ValueError, "interface sound set"):
            self.verify()

    def test_debug_and_release_modes_cannot_substitute_for_each_other(self):
        with self.assertRaisesRegex(ValueError, "isolated"):
            self.verify(internal=True)
        self.info.update(CFBundleIdentifier=gate.art.ACCEPTANCE_ID,
                         HD2UpdateServiceEnabled="NO")
        self.metadata.update(configuration="Debug", source_dirty=True)
        self.verify(internal=True)
        with self.assertRaisesRegex(ValueError, "clean Beta Release"):
            self.verify()
        self.info.update(HD2UpdateServiceEnabled="YES")
        with self.assertRaisesRegex(ValueError, "isolated"):
            self.verify(internal=True)

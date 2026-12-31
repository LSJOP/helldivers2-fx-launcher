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
import visual_baseline as baseline


class UIContract(unittest.TestCase):
    def test_protected_geometry_and_authorized_moves(self):
        manifest = json.loads((baseline.BASE / "manifest.json").read_bytes())
        for page in ("settings", "mods", "dashboard"):
            old = next(row["frames"] for row in manifest["captures"] if row["page"] == page)
            current = dict(old)
            if page == "settings":
                for theme in baseline.THEMES:
                    key = "settings.theme." + theme
                    x, y, w, h = old[key]
                    current[key] = [x, y - 37.5, w, h]
                current["settings.visualEffects"] = [276, 721, 868, 189]
                current["settings.interfaceAudio"] = [276, 935, 868, 116]
                baseline.comparison(page, old, current, consolidated=True)
                current[key] = [x, y, w, 64]
                with self.assertRaisesRegex(ValueError, "Changed preview"):
                    baseline.comparison(page, old, current, consolidated=True)
            elif page == "mods":
                for i, name in enumerate(("category", "platform", "filter", "sort")):
                    current["mods." + name] = [463 + i * 145, 382.5, 128, 32]
                for i, name in enumerate(("ping", "session")):
                    current["mods.cover." + name] = [260 + 457 * i, 545.5, 443, 86]
                boxes = baseline.comparison(page, old, current, consolidated=True)
                self.assertEqual(boxes[-1]["candidate"][1] - boxes[-1]["reference"][1], 52)
                current["mods.cover.session"][1] += 100
                with self.assertRaisesRegex(ValueError, "Misaligned"):
                    baseline.comparison(page, old, current, consolidated=True)
            else:
                current["settings.visualEffects"] = [276, 721, 868, 189]
                with self.assertRaisesRegex(ValueError, "leaked"):
                    baseline.comparison(page, old, current, consolidated=True)

    def test_approved_layout_and_controls_still_connected(self):
        # Keep the visible controls, not a hash of Swift files.
        required = {
            "Models/Navigation.swift": ("case dashboard, performance, mods, logs, settings", "ui.mod.title"),
            "Views/ContentView.swift": ("case .mods: ModManagerView(",),
            "Views/ModManagerView.swift": (
                ".dropDestination(for: URL.self)", "manager.pick()", "ModShelf(", "InstalledMods(",
                "mods.category", "mods.filter", "mods.import", "mods.search", "mods.sites",
                "mods.toolbar", "mods.tab", "mods.more", "mods.environment", "mods.dropArea", "ModBatchPreview("),
            "Views/ModBatchPreview.swift": (
                "mods.selectAll", "mods.selectNone", "mods.apply", "manager.installBatch(", "manager.chooseVariant("),
            "Views/ModBrowserControls.swift": ("mods.scan",),
            "Views/ModShelf.swift": ("mods.prerequisites", "manager.needsDownload(entry)"),
            "Views/InstalledMods.swift": (
                "manager.run(enabled ? .enable : .disable", "manager.review(.remove", "mods.components", "mods.repair."),
            "Views/ModFeedback.swift": ("manager.run(.install", "mods.recover", "mods.confirm"),
            "Views/DashboardView.swift": (
                "DashboardCards(", "left: $leftDetail, right: $rightDetail",
                "DashboardDetailPanel(showFirst: leftDetail == .graphics)",
                "DashboardDetailPanel(showFirst: rightDetail == .network)",
                "DashboardFrameRateDetail(", "launchControls", "fxControl", "cityBanner",
                "state.selectGraphicsMode(",
                "GraphicsMode.dx11, .dx12", "dashboard.graphics-status",
                "DisplayControls(state: state, tasks: tasks, colors: c)",
                '.accessibilityElement(children: .contain)\n        .accessibilityIdentifier("dashboard.graphics-configuration")',
                "record.gameWindow", "record.spatialOutput"),
            "Views/DisplayControls.swift": (
                "@ObservedObject var state: AppState", "@ObservedObject var tasks: TaskManager",
                "state.canEditDisplay && !row.restoring", ".disabled(tasks.busy)",
                "DisplayPlan.allCases", "graphics.resolution", "graphics.render-scale", "graphics.spatial",
                "state.editDisplay(", "set: state.requestMetalFX", "dashboard.metalfx-request",
                "state.focusOfficialFX()", "dashboard.official-fx", "graphics.display-status"),
            "Views/SidebarView.swift": (
                'LocalThemeArtwork.image("sidebar_battle.png")',
                'LocalThemeArtwork.image("fx_badge.png")',
                'LocalThemeArtwork.image("super_earth_emblem.png")'),
            "Views/SettingsView.swift": (
                "settings.language", "settings.appearance", "InterfaceThemeSection(state: state)",
                "VisualEffectControls(state: state)", "SoundControls(state: state)",
                "ConnectionSettingsView(", "SoftwareUpdateView(",
                "ConfigurationBackupView(", "BuildIdentityView("),
            "App/DesignSystem/TacticalTheme.swift": (
                "ForEach(InterfaceTheme.allCases)", "state.resetVisualEffectTuning",
                "settings.interfaceAudio", "state.setInterfaceSounds", "state.setInterfaceVolume",
                "settings.soundTheme", "settings.soundPreview",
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

    def test_public_art_is_shared_with_isolated_reviews(self):
        source = (gate.NATIVE / "App/DesignSystem/TacticalColors.swift").read_text()
        self.assertNotIn("FXFG_INTERNAL_ACCEPTANCE", source)
        self.assertNotIn(".beta.fxfg-dev-acceptance", source)
        self.assertIn(f'return decode(resources.appendingPathComponent("{gate.art.ART}"', source)
        self.assertIn('LauncherDistribution.isBeta && channel == "beta"', source)
        self.assertIn(f'let privateArt = resources.appendingPathComponent("{gate.art.PRIVATE}"', source)
        self.assertIn("guard product || review", source)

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
        shutil.copytree(source / "InterfaceSounds", self.resources / "InterfaceSounds")
        shutil.copyfile(source / "native-locales.json", self.resources / "native-locales.json")
        (self.resources / "Assets.car").write_bytes(b"fixture only")
        self.images = set(gate.IMAGES)

    def verify(self, **kwargs):
        (self.resources.parent / "Info.plist").write_bytes(plistlib.dumps(self.info))
        (self.resources / "BuildMetadata.json").write_text(json.dumps(self.metadata))
        records = [{"Name": name, "AssetType": "Image"} for name in self.images]
        with patch.object(gate.subprocess, "check_output", return_value=json.dumps(records)):
            report = {}
            gate.check_app(self.app, [], report, **kwargs)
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

    def test_stale_audio_and_linked_theme_are_rejected(self):
        old = self.resources / "Beta9InterfaceSounds"
        old.mkdir()
        with self.assertRaisesRegex(ValueError, "interface sound set"):
            self.verify()
        old.rmdir()
        folder = self.resources / "InterfaceSounds/hologram"
        saved = self.resources / "original"
        folder.rename(saved)
        folder.symlink_to(saved, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, "interface sound set"):
            self.verify()

    def test_incomplete_catalog_and_changed_audio(self):
        catalog = self.resources / "native-locales.json"
        original = catalog.read_bytes()
        labels = json.loads(original)
        del labels["zh-CN"]["ui.fx.upgrade"]
        catalog.write_text(json.dumps(labels))
        with self.assertRaisesRegex(ValueError, "ui.fx.upgrade"):
            self.verify()
        catalog.write_bytes(original)
        (self.resources / "InterfaceSounds/command/startup.wav").write_bytes(b"stale")
        with self.assertRaisesRegex(ValueError, "interface sound set"):
            self.verify()

    def test_debug_artifacts_and_former_internal_identity_cannot_substitute_for_release(self):
        for change in ({"configuration": "Debug"}, {"source_dirty": True}):
            with self.subTest(change=change), patch.dict(self.metadata, change):
                with self.assertRaisesRegex(ValueError, "clean Beta Release"):
                    self.verify()
        self.info.update(CFBundleIdentifier=gate.art.BETA_ID + ".fxfg-dev-acceptance",
                         HD2UpdateServiceEnabled="NO")
        with self.assertRaisesRegex(ValueError, "clean Beta Release"):
            self.verify()

"""Verify exact staged release art, channel isolation and negative package gates."""
from pathlib import Path
import importlib.util
import plistlib
import tempfile
import unittest

PATH = Path(__file__).resolve().parents[1] / "script" / "stage_beta_theme_artwork.py"
SPEC = importlib.util.spec_from_file_location("stage_beta_theme_artwork", PATH)
art = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(art)

BETA = {"CONFIGURATION": "Release", "PRODUCT_BUNDLE_IDENTIFIER": art.BETA_ID,
        "HD2_UPDATE_CHANNEL": "beta"}
class BetaThemeStaging(unittest.TestCase):
    def app_fixture(self, path, bundle_id=None, channel="beta"):
        app = Path(path) / "Launcher.app"
        resources = app / "Contents" / "Resources"
        resources.mkdir(parents=True)
        (resources.parent / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": bundle_id or art.BETA_ID, "HD2UpdateChannel": channel,
        }))
        return app, resources

    def test_exact_target_includes_only_approved_six_and_resolves_brand_pins(self):
        with tempfile.TemporaryDirectory() as path:
            app, resources = self.app_fixture(path)
            art.stage(resources, BETA)
            art.verify_app(app)
            dest = resources / art.ART
            self.assertEqual(set(p.name for p in dest.iterdir()), set(art.PINS))
            self.assertEqual(sum(p.stat().st_size for p in dest.iterdir()), 9_750_076)
            self.assertFalse((resources / art.PRIVATE).exists())

    def test_stable_release_stages_the_same_public_art(self):
        with tempfile.TemporaryDirectory() as path:
            app, resources = self.app_fixture(path, bundle_id=art.STABLE_ID, channel="stable")
            art.stage(resources, {**BETA, "PRODUCT_BUNDLE_IDENTIFIER": art.STABLE_ID,
                                  "HD2_UPDATE_CHANNEL": "stable"})
            art.verify_app(app)
            self.assertFalse((resources / art.PRIVATE).exists())

    def test_non_distribution_debug_identity_cannot_stage_production_artwork(self):
        with tempfile.TemporaryDirectory() as path:
            identity = art.BETA_ID + ".fxfg-dev-acceptance"
            app, resources = self.app_fixture(path, bundle_id=identity)
            art.stage(resources, {**BETA, "PRODUCT_BUNDLE_IDENTIFIER": identity, "CONFIGURATION": "Debug"})
            self.assertFalse((resources / art.ART).exists())
            with self.assertRaisesRegex(ValueError, "matching Stable or Beta"):
                art.verify_app(app)

    def test_product_and_isolated_debug_have_identical_public_art(self):
        for identifier in (art.STABLE_ID, "com.lsjop.helldivers2fx.native.readme.visual"):
            with self.subTest(identifier=identifier), tempfile.TemporaryDirectory() as path:
                _, resources = self.app_fixture(path, bundle_id=identifier, channel="stable")
                config = {"CONFIGURATION": "Debug", "PRODUCT_BUNDLE_IDENTIFIER": identifier,
                          "HD2_UPDATE_CHANNEL": "stable", "HD2_UPDATE_ENABLED": "NO"}
                art.stage(resources, config)
                self.assertEqual(art.validate(resources / art.ART), art.validate(art.NATIVE / art.ART))
                self.assertFalse((resources / art.PRIVATE).exists())
                if identifier != art.STABLE_ID:
                    art.stage(resources, {**config, "HD2_UPDATE_ENABLED": "YES"})
                    self.assertFalse((resources / art.ART).exists())

    def test_changed_beta_payload_and_any_release_private_overlay_are_refused(self):
        with tempfile.TemporaryDirectory() as path:
            app, resources = self.app_fixture(path)
            art.stage(resources, BETA)
            p = resources / art.ART / "hud_grid.svg"
            p.write_bytes(p.read_bytes()[:-1] + b"X")
            with self.assertRaisesRegex(ValueError, "hash mismatch"):
                art.verify_app(app)
            (resources / art.PRIVATE).mkdir()
            with self.assertRaisesRegex(ValueError, "private review"):
                art.stage(resources, BETA)
            with self.assertRaisesRegex(ValueError, "private review"):
                art.verify_app(app)

    def test_wrong_channel_and_beta_debug_do_not_stage_or_retain_public_art(self):
        for delta in ({"PRODUCT_BUNDLE_IDENTIFIER": "com.lsjop.helldivers2fx.native.phase1"},
                      {"HD2_UPDATE_CHANNEL": "stable"}, {"CONFIGURATION": "Debug"}):
            with tempfile.TemporaryDirectory() as path:
                _, resources = self.app_fixture(path)
                dest = resources / art.ART
                dest.mkdir()
                art.stage(resources, {**BETA, **delta})
                self.assertFalse(dest.exists())

    def test_wrong_installed_channel_is_refused(self):
        with tempfile.TemporaryDirectory() as path:
            app, resources = self.app_fixture(path, channel="stable")
            art.stage(resources, BETA)
            with self.assertRaisesRegex(ValueError, "matching Stable or Beta"):
                art.verify_app(app)


if __name__ == "__main__":
    unittest.main()

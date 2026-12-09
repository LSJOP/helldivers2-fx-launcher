"""Isolated stager guard regression; no candidate bytes or user paths in Git."""
from pathlib import Path
import hashlib
import importlib.util
import json
import plistlib
import struct
import tempfile
import unittest
from unittest.mock import patch
import zipfile

PATH = Path(__file__).resolve().parents[1] / "script" / "stage_local_theme_artwork.py"
SPEC = importlib.util.spec_from_file_location("stage_local_theme_artwork", PATH)
stage = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(stage)


class ReviewStageTests(unittest.TestCase):
    def setup_fixture(self, base, *, updater="NO", bundle_id=None, debug=True, altered=False):
        app = base / "Review.app"
        info = {
            "CFBundleIdentifier": bundle_id or stage.BUNDLE_PREFIX + "fixture",
            "HD2UpdateServiceEnabled": updater,
            "CFBundleExecutable": "Fixture",
        }
        (app / "Contents" / "Resources").mkdir(parents=True)
        (app / "Contents" / "MacOS").mkdir()
        (app / "Contents" / "Info.plist").write_bytes(plistlib.dumps(info))
        (app / "Contents" / "MacOS" / "Fixture").write_bytes(
            b"\0".join(stage.DEBUG_PROOF) if debug else b"release")
        name = "path/hero_battle.png"
        header = b"\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR" + struct.pack(">II", 6, 2)
        data = header + b"fixture only"
        pin = (len(data), hashlib.sha256(data).hexdigest(), (6, 2))
        zip_path = base / "review.zip"
        uploaded = data[:-1] + b"X" if altered else data
        with zipfile.ZipFile(zip_path, "w") as z:
            z.writestr(name, uploaded)
            z.writestr("../ignored.txt", b"never written")
            z.writestr("03_References/excluded.png", b"never written")
            z.writestr("manifest.json", json.dumps({"version": "Beta.9 artwork V2", "files": [
                {"path": name, "bytes": pin[0], "sha256": pin[1], "pixels": {"width": 6, "height": 2}},
            ]}))
        return app, zip_path, name, pin, data

    def test_allowlisted_bytes_and_idempotence(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            app, z, name, pin, asset = self.setup_fixture(base)
            dest = app / "Contents" / "Resources" / stage.OVERLAY
            with patch.object(stage, "ASSETS", {name: pin}):
                self.assertEqual(stage.stage(z, app), stage.stage(z, app))
                self.assertEqual([p.name for p in dest.iterdir()], ["hero_battle.png"])
                self.assertEqual((dest / "hero_battle.png").read_bytes(), asset)
                self.assertFalse((base / "ignored.txt").exists())

    def test_standalone_pair_is_pinned_role_specific_and_keeps_other_entries(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            app, z, name, pin, heritage = self.setup_fixture(base)
            unrelated = "path/sidebar_battle.png"
            with zipfile.ZipFile(z, "w") as f:
                f.writestr(name, heritage)
                f.writestr(unrelated, heritage)
                entries = [{"path": n, "bytes": pin[0], "sha256": pin[1], "pixels": {"width": 6, "height": 2}}
                           for n in (name, unrelated)]
                f.writestr("manifest.json", json.dumps({"version": "Beta.9 artwork V2", "files": entries}))
            hero, footer = base / "sender-first.png", base / "sender-second.png"
            hero.write_bytes(heritage[:-1] + b"H")
            footer.write_bytes(heritage[:-1] + b"F")

            def png_pin(path):
                return path.stat().st_size, hashlib.sha256(path.read_bytes()).hexdigest(), (6, 2)

            with patch.object(stage, "ASSETS", {name: pin, unrelated: pin}), patch.object(
                    stage, "FINAL_REVIEW_IMAGES", {"hero_battle.png": png_pin(hero), "footer_battle.png": png_pin(footer)}):
                with self.assertRaises(ValueError):
                    stage.stage(z, app, flag_hero=hero)
                with self.assertRaises(ValueError):
                    stage.stage(z, app, flag_hero=footer, fleet_footer=hero)
                dest = app / "Contents" / "Resources" / stage.OVERLAY
                self.assertFalse(dest.exists())
                stage.stage(z, app, flag_hero=hero, fleet_footer=footer)
                self.assertEqual((dest / "hero_battle.png").read_bytes(), hero.read_bytes())
                self.assertEqual((dest / "footer_battle.png").read_bytes(), footer.read_bytes())
                self.assertEqual((dest / "sidebar_battle.png").read_bytes(), heritage)

    def test_declines_unsafe_bundles_and_altered_payload(self):
        for opts in ({"updater": "YES"}, {"bundle_id": "com.vendor.stable"}, {"debug": False}, {"altered": True}):
            with self.subTest(opts=opts), tempfile.TemporaryDirectory() as tmp:
                app, z, name, pin, _ = self.setup_fixture(Path(tmp), **opts)
                with patch.object(stage, "ASSETS", {name: pin}), self.assertRaises(ValueError):
                    stage.stage(z, app)
                self.assertFalse((app / "Contents" / "Resources" / stage.OVERLAY).exists())

    def test_declines_existing_symlink_or_unexpected_assets(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            app, z, name, pin, _ = self.setup_fixture(base)
            dest = app / "Contents" / "Resources" / stage.OVERLAY
            target = base / "not-the-bundle"
            target.mkdir()
            dest.symlink_to(target)
            with patch.object(stage, "ASSETS", {name: pin}):
                with self.assertRaises(ValueError):
                    stage.stage(z, app)
                self.assertEqual(list(target.iterdir()), [])
                dest.unlink()
                dest.mkdir()
                previous = dest / "unrelated.png"
                previous.write_bytes(b"existing")
                with self.assertRaises(ValueError):
                    stage.stage(z, app)
                self.assertEqual(previous.read_bytes(), b"existing")


if __name__ == "__main__":
    unittest.main()

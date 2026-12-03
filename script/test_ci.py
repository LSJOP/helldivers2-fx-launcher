import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path

from ci_release import release_snapshot, verify_inventory, version_order
from ci_scope import scope
from sync_stable_release import release_for, REPO


class CIScopeTests(unittest.TestCase):
    def test_docs_skip_macos_and_ui_skips_full_fixtures(self):
        self.assertEqual(scope(["docs/NATIVE_UPDATES.md", "native-app/README.md"]), ("none", True))
        self.assertEqual(scope(["native-app/Views/DashboardView.swift"]), ("ui", False))
        self.assertEqual(scope(["native-app/Views/DashboardView.swift", "native-app/Core/Model.swift"]), ("full", False))

    def test_workflow_or_build_changes_run_full_checks(self):
        self.assertEqual(scope([".github/workflows/native-ci.yml"]), ("full", True))
        self.assertEqual(scope(["native-app/Helldivers2FXLauncher.xcodeproj/project.pbxproj"]), ("full", True))
        self.assertEqual(scope(["AGENTS.md"]), ("none", True))


class ReleaseGateTests(unittest.TestCase):
    def test_release_order_is_numeric_and_stable_only(self):
        self.assertGreater(version_order("v1.10.0"), version_order("v1.9.9"))
        with self.assertRaises(ValueError):
            version_order("v1.10.0-preview")

    @patch("sync_stable_release.run", side_effect=["123", '{"id": 123, "draft": true}'])
    def test_resolve_draft_by_release_id(self, run):
        self.assertTrue(release_for("v1.2.3")["draft"])
        run.assert_called_with("gh", "api", f"repos/{REPO}/releases/123")

    def test_assets_cannot_change_after_verification(self):
        asset = dict(id=1, name="native.zip", state="uploaded", size=2,
                     digest="sha256:" + "0" * 64, browser_download_url="https://example.com/native.zip")
        release = dict(id=2, tag_name="v1.2.3", draft=True, updated_at="today", assets=[asset])
        before = release_snapshot(release)
        asset["id"] = 3
        self.assertNotEqual(before, release_snapshot(release))

    def test_draft_checksum_inventory_must_cover_all_assets(self):
        release = dict(assets=[{"name": "SHA256SUMS.txt"}, {"name": "unlisted.zip"}])
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            (directory / "SHA256SUMS.txt").write_text("")
            with self.assertRaisesRegex(ValueError, "must cover every asset"):
                verify_inventory(release, directory, "commit", strict=True)


if __name__ == "__main__":
    unittest.main()

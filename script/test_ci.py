import tempfile
import unittest
from unittest.mock import Mock, patch
from pathlib import Path

from ci_release import migration_label, release_snapshot, upload_argument, verify_inventory, version_order
from ci_scope import ACTIONS_MAINTENANCE_PATHS, beta_candidate_scope, beta_stage_only, main as route_ci, scope
from ci_reuse_dot import artifact_ready, reporting_only, select_push, verified_macos, verified_source_only_macos
from sync_stable_release import release_for, REPO


class CIScopeTests(unittest.TestCase):
    def test_docs_skip_macos_and_ui_skips_full_fixtures(self):
        self.assertEqual(scope(["docs/NATIVE_UPDATES.md", "native-app/README.md"]), ("none", True))
        self.assertEqual(scope(["README.md", "docs/images/bridge.png", "CHANGELOG.zh-CN.md"]), ("none", True))
        self.assertEqual(scope(["native-app/Assets.xcassets/Bridge.imageset/Contents.json"]), ("ui", False))
        self.assertEqual(scope(["native-app/Views/DashboardView.swift"]), ("ui", False))
        self.assertEqual(scope(["native-app/Views/DashboardView.swift", "native-app/Core/Model.swift"]), ("full", False))

    def test_scoped_fixtures_cover_mixed_changes(self):
        graphics = "native-app/Resources/graphics-mode-guest.txt"
        updates = "native-app/UpdateHelper/UpdateZIPPreflight.swift"
        self.assertEqual(scope([graphics]), ("graphics", False))
        self.assertEqual(scope([updates]), ("updates", False))
        self.assertEqual(scope([graphics, updates]), ("full", False))

    def test_name_migration_uses_update_checks_and_keeps_unrelated_changes_out(self):
        files = ["native-app/checks/bundle_name_checks.py", "native-app/Services/UpdateReleaseService.swift",
                 "native-app/script/product_identity.py", "native-app/UpdateHelper/UpdateInstaller.swift",
                 "script/ci_package.sh", "native-app/Resources/native-locales.json"]
        self.assertEqual(scope(files), ("updates", True))
        for other in ("native-app/Core/FXSupport.swift", "native-app/Views/DashboardView.swift",
                      ".github/workflows/native-ci.yml", "script/stage_compatible.py"):
            self.assertEqual(scope(files + [other])[0], "full")

    def test_stable_dashboard_sound_scope(self):
        dashboard = ["native-app/App/DesignSystem/InterfaceSound.swift", "native-app/Stores/AppState.swift",
                     "native-app/Resources/InterfaceSounds/command/card.wav", "native-app/Views/SettingsView.swift",
                     "native-app/Views/LogsView.swift",
                     "native-app/Resources/Beta9InterfaceSounds/ui_select.wav"]
        self.assertEqual(scope(dashboard), ("graphics", False))
        self.assertEqual(scope(dashboard + ["native-app/UpdateHelper/UpdateInstaller.swift"]), ("full", False))

    def test_graphics_candidate_does_not_require_a_beta_ancestor(self):
        display = ["native-app/Core/GameDisplay.swift", "native-app/Views/DisplayControls.swift",
                   "native-app/Config/Updates.xcconfig"]
        self.assertEqual(scope(display), ("graphics", True))
        self.assertEqual(scope(display + ["native-app/Services/UpdateReleaseService.swift"]), ("full", True))
        self.assertEqual(scope(display + ["script/ci_package.sh"]), ("full", True))

    @patch("ci_scope.subprocess.check_output", return_value=b"native-app/Core/GameDisplay.swift\0")
    @patch("ci_scope.subprocess.run")
    def test_paused_beta_metadata_accepts_a_new_stable_version(self, run, output_paths):
        config = "MARKETING_VERSION = 1.6.6\nHD2_BETA_RELEASE_VERSION = 1.6.4-beta.17\nHD2_BETA_STAGE_ONLY = YES\n"
        with tempfile.TemporaryDirectory() as root:
            output = Path(root) / "routing"
            env = dict(EVENT="push", BASE="a" * 40, GITHUB_REF="refs/heads/dev/dot", GITHUB_OUTPUT=str(output))
            run.side_effect = [Mock(returncode=0), None]
            with patch.dict("os.environ", env, clear=True), patch("ci_scope.Path.read_text", return_value=config):
                route_ci()
            self.assertIn("internal=false", output.read_text().splitlines())
            self.assertIn("beta_version=", output.read_text().splitlines())

    def test_beta_stage_flag_cannot_silently_allow_invalid_intent(self):
        self.assertTrue(beta_stage_only("HD2_BETA_STAGE_ONLY = YES"))
        self.assertFalse(beta_stage_only("HD2_BETA_STAGE_ONLY = NO"))
        self.assertFalse(beta_stage_only("MARKETING_VERSION = 1.5.1"))
        with self.assertRaises(SystemExit):
            beta_stage_only("HD2_BETA_STAGE_ONLY = YE")
        with self.assertRaises(SystemExit):
            beta_stage_only("HD2_BETA_STAGE_ONLY = NO\nHD2_BETA_STAGE_ONLY = YES")

    def test_workflow_or_build_changes_run_full_checks(self):
        self.assertEqual(scope([".github/workflows/native-ci.yml"]), ("full", True))
        self.assertEqual(scope(["native-app/Config/Updates.xcconfig"]), ("updates", True))
        self.assertEqual(scope(["AGENTS.md"]), ("none", True))


    def test_beta_ci_policy_push_only(self):
        policy = [".github/workflows/native-ci.yml", "script/ci_scope.py", "script/test_ci.py"]
        self.assertEqual(scope(policy, beta_ci_push=True), ("none", True))
        self.assertEqual(scope(policy), ("full", True))
        intent = ["native-app/checks/launch_intent_checks.py"]
        self.assertEqual(scope(intent, beta_ci_push=True), ("none", True))
        self.assertEqual(scope(intent + ["native-app/Core/CompatibleInstaller.swift"], beta_ci_push=True), ("graphics", False))
        for extra in ["native-app/Core/App.swift", "native-app/Resources/environment-profile-v1.json",
                      "script/ci_package.sh", "native-app/Config/Updates.xcconfig"]:
            self.assertEqual(scope(policy + [extra], beta_ci_push=True), ("full", True))

    def test_same_repo_maintenance_pr_keeps_docs_checks_without_building_the_app(self):
        paths = sorted(ACTIONS_MAINTENANCE_PATHS)
        self.assertEqual(scope(paths, actions_maintenance_pr=True), ("none", True))
        self.assertEqual(scope(paths), ("full", True))
        for extra in ["native-app/Core/Model.swift", "script/ci_package.sh",
                      ".github/workflows/native-release-check.yml", ".github/workflows/tools.yml"]:
            self.assertEqual(scope(paths + [extra], actions_maintenance_pr=True), ("full", True), extra)

    @patch("ci_scope.subprocess.run")
    @patch("ci_scope.subprocess.check_output", side_effect=[
        "v1.6.0-beta.4\nv1.6.0-beta.3\nv1.5.1\n",
        b"native-app/Core/NativeCoreService.swift\0native-app/Resources/native-locales.json\0",
    ])
    def test_beta_localization_followup_still_checks_prior_native_changes(self, output, run):
        self.assertEqual(beta_candidate_scope("ui", False, "1.6.0-beta.4"), ("full", False))
        run.assert_called_once_with(["git", "diff", "--check", "v1.6.0-beta.3", "HEAD"], check=True)

    @patch("ci_scope.subprocess.check_output", return_value=b"native-app/Views/DashboardView.swift\0")
    @patch("ci_scope.subprocess.run")
    def test_beta_push_checks_diff_and_dispatch_retains_full_candidate_scope(self, run, output_paths):
        config = "MARKETING_VERSION = 1.6.4\nHD2_BETA_RELEASE_VERSION = 1.6.4-beta.17\n"
        for event, expected in (("push", "ui"), ("workflow_dispatch", "full")):
            with self.subTest(event=event), tempfile.TemporaryDirectory() as directory:
                output = Path(directory) / "output"
                env = dict(EVENT=event, BASE="a" * 40, GITHUB_REF="refs/heads/dev/dot", GITHUB_OUTPUT=str(output))
                run.side_effect = [Mock(returncode=0), None, Mock(returncode=1)]  # Known base, clean diff, no tag.
                with patch.dict("os.environ", env, clear=True), patch("ci_scope.Path.read_text", return_value=config), \
                        patch("ci_scope.beta_candidate_scope", return_value=("full", True)) as candidate:
                    route_ci()
                self.assertIn(f"native={expected}", output.read_text().splitlines())
                self.assertIn("internal=" + ("false" if event == "push" else "true"), output.read_text().splitlines())
                self.assertIn("candidate=false", output.read_text().splitlines())
                self.assertEqual(candidate.call_count, int(event == "workflow_dispatch"))


class DotReuseTests(unittest.TestCase):
    def test_only_exact_push_and_available_candidate(self):
        base = dict(event="push", head_branch="dev/dot", head_sha="a", status="completed")
        cancelled = dict(base, conclusion="cancelled")
        wrong = dict(base, event="pull_request", conclusion="success")
        correct = dict(base, conclusion="success")
        self.assertIs(select_push([cancelled, wrong, correct], "a"), correct)
        self.assertIsNone(select_push([correct], "b"))
        self.assertFalse(artifact_ready([dict(name="internal-arm64-package", expired=True, size_in_bytes=1)]))
        self.assertTrue(artifact_ready([dict(name="internal-arm64-package", expired=False, size_in_bytes=1)]))

    def test_only_reporting_paths_can_reuse_the_parent_native_build(self):
        self.assertTrue(reporting_only(["docs/reports/a.md", "docs/DEVELOPMENT_TASKS.md", "README.md"]))
        for path in ["AGENTS.md", "CHANGELOG.md", "native-app/Config/Updates.xcconfig",
                     "script/ci_package.sh", ".github/workflows/native-ci.yml"]:
            self.assertFalse(reporting_only(["docs/reports/a.md", path]), path)
        self.assertFalse(reporting_only([]))

    def test_mac_build_and_packaging_must_both_pass(self):
        job = dict(name="arm64 build and fixtures", conclusion="success",
                   steps=[dict(name="Build and verify internal DMG, ZIP and SHA-256", conclusion="skipped"),
                          dict(name="Run affected fixtures", conclusion="success")])
        self.assertFalse(verified_macos([job]))
        self.assertTrue(verified_source_only_macos([job]))
        job["steps"][0]["conclusion"] = "success"
        self.assertTrue(verified_macos([job]))
        job["conclusion"] = "failure"
        self.assertFalse(verified_macos([job]))


class ReleaseGateTests(unittest.TestCase):
    def test_migration_wire_name_has_a_product_label(self):
        legacy = Path("HD2FXNative-v1.6.6-arm64.zip")
        wire, label = upload_argument(legacy, "v1.6.6").split("#")
        self.assertEqual(wire, str(legacy))
        self.assertEqual(label, migration_label("v1.6.6"))
        self.assertTrue(label.startswith("HELLDIVERS 2 FX Launcher v1.6.6"))
        self.assertNotIn("HD2FXNative", label)
        full = Path("HELLDIVERS2-FX-Launcher-v1.6.6-arm64.zip")
        self.assertEqual(upload_argument(full, "v1.6.6"), str(full))
        previous = Path("HD2FXNative-v1.6.5-arm64.zip")
        self.assertEqual(upload_argument(previous, "v1.6.5"), str(previous))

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
        asset["label"] = "changed"
        self.assertNotEqual(before, release_snapshot(release))
        del asset["label"]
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

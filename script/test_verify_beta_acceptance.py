from pathlib import Path
import tempfile
import unittest

from verify_beta_acceptance import verify_files, verify_run
from verify_beta_publication import REPO, sha


class BetaFinalArtifactGateTests(unittest.TestCase):
    def setUp(self):
        self.commit = "c" * 40
        self.meta = dict(id=123, head_sha=self.commit, head_branch="dev/dot", event="workflow_dispatch",
                         path=".github/workflows/native-ci.yml", status="completed", conclusion="success",
                         repository={"full_name": REPO}, head_repository={"full_name": REPO})

    def test_only_the_exact_successful_package_dispatch_qualifies(self):
        verify_run(self.meta, "123", self.commit, "1.6.4-beta.17")
        for field, wrong in (
            ("id", 124), ("head_sha", "b" * 40), ("head_branch", "dev/core"), ("event", "push"),
            ("event", "pull_request"), ("path", ".github/workflows/other.yml"), ("status", "in_progress"),
            ("conclusion", "failure"), ("repository", {"full_name": "fork/launcher"}),
            ("head_repository", {"full_name": "fork/launcher"}), ("head_repository", None),
        ):
            with self.subTest(field=field, wrong=wrong):
                with self.assertRaises(ValueError):
                    verify_run(dict(self.meta, **{field: wrong}), "123", self.commit, "1.6.4-beta.17")

    def test_rejects_wrong_channel_and_malformed_versions(self):
        for release in ("1.6.5", "1.6.5-beta.0", "1.6.4-beta.17-dev"):
            with self.subTest(release=release), self.assertRaises(ValueError):
                verify_run(self.meta, "123", self.commit, release)

    def test_signer_requires_tested_app_and_verified_compatible_input(self):
        workflow = (Path(__file__).resolve().parents[1] / ".github/workflows/native-ci.yml").read_text()
        signer = workflow.split("\n  sign-beta:", 1)[1].split("\n  publish-beta:", 1)[0]
        for required in ("github.event_name == 'workflow_dispatch' && inputs.package",
                         "inputs.beta_run_id == ''", "environment: beta-release-signing",
                         "needs.macos.outputs.beta_isolation_verified == 'true'"):
            self.assertIn(required, signer)
        self.assertIn('gh release list', signer)
        self.assertIn('test -s "$HD2_BETA_PREVIOUS_DIR/beta-update-manifest.sig"', signer)
        self.assertIn('Cannot verify the published Beta upgrade baseline', signer)
        self.assertIn("needs.checks.outputs.beta_version != ''", signer)
        self.assertNotIn("github.event_name == 'push'", signer)
        self.assertIn("steps.tested_app.outputs.sha256", signer)
        self.assertIn('"$TESTED_ZIP_SHA256"', signer)
        self.assertLess(signer.index('codesign --verify --deep --strict "$app"'),
                        signer.index('script/stage_compatible.py "$app/Contents/Resources"'))
        self.assertLess(signer.index('script/stage_compatible.py "$app/Contents/Resources"'),
                        signer.index("BETA_SIGNING_KEY_BASE64:"))
        self.assertIn("inputs.beta_accepted && !inputs.package", workflow)
        beta_package = "needs.checks.outputs.beta_version != '' && github.event_name == 'workflow_dispatch' && inputs.package"
        self.assertIn("PACKAGE_INTERNAL: ${{ (" + beta_package + ")", workflow)

    def test_malformed_run_selector_and_commit_fail_closed(self):
        for run_id, commit in (("0123", self.commit), ("123/other", self.commit),
                               ("123", self.commit.upper()), ("123", "HEAD")):
            with self.assertRaises(ValueError):
                verify_run(self.meta, run_id, commit, "1.6.4-beta.17")

    def test_accepted_bytes_not_substituted_after_review(self):
        with tempfile.TemporaryDirectory() as directory:
            dmg = Path(directory) / "beta.dmg"
            manifest = Path(directory) / "beta-update-manifest.json"
            dmg.write_bytes(b"accepted DMG")
            manifest.write_bytes(b'{"accepted":true}')
            dmg_digest, manifest_digest = sha(dmg), sha(manifest)
            verify_files(dmg, dmg_digest, manifest, manifest_digest)
            for path in (dmg, manifest):
                exact = path.read_bytes()
                path.write_bytes(b"wrong")
                with self.assertRaises(ValueError):
                    verify_files(dmg, dmg_digest, manifest, manifest_digest)
                path.write_bytes(exact)
            link = dmg.with_name("symlink.dmg")
            link.symlink_to(dmg)
            with self.assertRaises(ValueError):
                verify_files(link, dmg_digest, manifest, manifest_digest)
            with self.assertRaises(ValueError):
                verify_files(dmg, dmg_digest.upper(), manifest, manifest_digest)


if __name__ == "__main__":
    unittest.main()

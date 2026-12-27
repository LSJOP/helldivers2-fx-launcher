from pathlib import Path
import tempfile
import unittest

from verify_beta_acceptance import verify_files, verify_run
from verify_beta_publication import REPO, sha


class BetaFinalArtifactGateTests(unittest.TestCase):
    def setUp(self):
        self.commit = "c" * 40
        self.meta = dict(id=123, head_sha=self.commit, head_branch="dev/dot", event="push",
                         path=".github/workflows/native-ci.yml", status="completed", conclusion="success",
                         repository={"full_name": REPO}, head_repository={"full_name": REPO})

    def test_only_the_exact_successful_native_push_qualifies(self):
        verify_run(self.meta, "123", self.commit, "1.6.1-beta.7")
        for field, wrong in (
            ("id", 124), ("head_sha", "b" * 40), ("head_branch", "dev/core"), ("event", "workflow_dispatch"),
            ("event", "pull_request"), ("path", ".github/workflows/other.yml"), ("status", "in_progress"),
            ("conclusion", "failure"), ("repository", {"full_name": "fork/launcher"}),
            ("head_repository", {"full_name": "fork/launcher"}), ("head_repository", None),
        ):
            with self.subTest(field=field, wrong=wrong):
                with self.assertRaises(ValueError):
                    verify_run(dict(self.meta, **{field: wrong}), "123", self.commit, "1.6.1-beta.7")

    def test_beta11_requires_exact_successful_package_dispatch(self):
        accepted = dict(self.meta, event="workflow_dispatch")
        verify_run(accepted, "123", self.commit, "1.6.1-beta.8")
        verify_run(accepted, "123", self.commit, "1.6.1-beta.10")
        verify_run(accepted, "123", self.commit, "1.6.1-beta.11")
        for bad, release in ((self.meta, "1.6.1-beta.10"),
                             (self.meta, "1.6.1-beta.11"),
                             (dict(accepted, head_sha="b"*40), "1.6.1-beta.11"),
                             (dict(accepted, conclusion="failure"), "1.6.1-beta.11"),
                             (accepted, "1.6.1-beta.9"),
                             (dict(accepted, head_sha="b"*40), "1.6.1-beta.10"),
                             (dict(accepted, conclusion="failure"), "1.6.1-beta.10"),
                             (accepted, "1.6.1")):
            with self.assertRaises(ValueError):
                verify_run(bad, "123", self.commit, release)

    def test_beta11_signer_requires_verified_package_intake(self):
        workflow = (Path(__file__).resolve().parents[1] / ".github/workflows/native-ci.yml").read_text()
        signer = workflow.split("\n  sign-beta:", 1)[1].split("\n  publish-beta:", 1)[0]
        for required in ("needs.macos.outputs.proton_input_verified == 'true'",
                         "github.event_name == 'workflow_dispatch' && inputs.package",
                         "inputs.beta_run_id == ''", "environment: beta-release-signing",
                         "needs.macos.outputs.beta_isolation_verified == 'true'"):
            self.assertIn(required, signer)
        self.assertIn("proton_input_verified: ${{ steps.proton_intake.outputs.verified }}", workflow)
        self.assertIn('if [[ "$BETA_VERSION" == 1.6.1-beta.11 ]]; then previous=v1.6.1-beta.10; fi', workflow)
        self.assertIn('test -s "$HD2_BETA_PREVIOUS_DIR/beta-update-manifest.sig"', signer)
        self.assertIn('Cannot verify the published Beta.10 upgrade baseline', signer)
        self.assertIn("needs.checks.outputs.beta_version != '1.6.1-beta.11'", signer)
        self.assertIn("script/fxfg_ci_intake.py", workflow)
        self.assertLess(signer.index('codesign --verify --deep --strict "$app"'),
                        signer.index('script/metalfx_release_gate.py "$app/Contents/Resources"'))
        self.assertLess(signer.index('script/metalfx_release_gate.py "$app/Contents/Resources"'),
                        signer.index("BETA_SIGNING_KEY_BASE64:"))
        for former in ("fxfg_run_id", "fxfg_run_sha", "fxfg_artifact_id", "fxfg_artifact_sha256"):
            self.assertNotIn(former, workflow)
        self.assertIn("inputs.beta_accepted && !inputs.package", workflow)
        beta11_package = "needs.checks.outputs.beta_version == '1.6.1-beta.11' && github.event_name == 'workflow_dispatch' && inputs.package"
        self.assertIn("PACKAGE_INTERNAL: ${{ (" + beta11_package + ")", workflow)

    def test_malformed_run_selector_and_commit_fail_closed(self):
        for run_id, commit in (("0123", self.commit), ("123/other", self.commit),
                               ("123", self.commit.upper()), ("123", "HEAD")):
            with self.assertRaises(ValueError):
                verify_run(self.meta, run_id, commit, "1.6.1-beta.7")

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

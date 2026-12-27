"""Offline dispatch, archive and origin tests; not a production signature."""
import hashlib
import io
import json
from pathlib import Path
import stat
import tempfile
import unittest
import zipfile
from unittest.mock import Mock, patch

import fxfg_ci_intake as intake
import metalfx_release_gate as gate

from fxfg_ci_intake import ARTIFACT, check_metadata, extract


class Intake(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.target = self.root / "staged"
        self.target.mkdir()

    def make_archive(self, members):
        source = self.root / "input.zip"
        with zipfile.ZipFile(source, "w") as out:
            for path, data in members:
                out.writestr(path, data)
        return source, hashlib.sha256(source.read_bytes()).hexdigest()

    def test_supported_layout_and_exact_digest(self):
        source, digest = self.make_archive([("receipt.json", b"fixture"), ("payload/runtime", b"test")])
        with self.assertRaisesRegex(ValueError, "digest"):
            extract(source, self.target, "f"*64)
        self.assertEqual(list(self.target.iterdir()), [])
        extract(source, self.target, digest)
        self.assertEqual((self.target / "payload/runtime").read_bytes(), b"test")

    def test_rejects_unexpected_path_and_case_alias(self):
        for members in ([("payload/../../elsewhere", b"x")],
                        [("payload/Okay", b"x"), ("payload/okay", b"y")],
                        [("extra", b"x")]):
            with self.subTest(members=members), tempfile.TemporaryDirectory() as fresh:
                source, digest = self.make_archive([("receipt.json", b"test")] + members)
                with self.assertRaisesRegex(ValueError, "Unsafe"):
                    extract(source, Path(fresh), digest)

    def test_rejects_symlink(self):
        member = zipfile.ZipInfo("payload/link")
        member.create_system = 3
        member.external_attr = (stat.S_IFLNK | 0o777) << 16
        source, digest = self.make_archive([("receipt.json", b"test"), (member, b"../receipt.json")])
        with self.assertRaisesRegex(ValueError, "Unsafe"):
            extract(source, self.target, digest)

    def test_unified_zip_pin_before_network(self):
        digest = "1" * 64
        for pin, source in (("", intake.SOURCE), ("2" * 64, intake.SOURCE), (digest, "a" * 40)):
            with self.subTest(pin=pin, source=source), patch.object(intake, "COMPATIBLE_ZIP_SHA256", pin), \
                    patch.object(intake.subprocess, "check_output") as api:
                with self.assertRaisesRegex(ValueError, "Compatible release archive"):
                    intake.fetch("11", "22", source, digest)
                api.assert_not_called()

    def test_pins_exact_metadata(self):
        digest, sha = "a" * 64, "b" * 40
        data = {"id": 19, "name": ARTIFACT, "expired": False, "size_in_bytes": 20,
                "digest": "sha256:" + digest, "workflow_run": {"id": 22, "head_sha": sha}}
        check_metadata(data, "19", "22", sha, digest)
        for mutation in ({"expired": True}, {"name": "other"}, {"digest": "sha256:" + "b"*64},
                         {"workflow_run": {"id": 22, "head_sha": "c"*40}}, {"id": 20}):
            with self.subTest(mutation=mutation), self.assertRaises(ValueError):
                check_metadata({**data, **mutation}, "19", "22", sha, digest)

    def test_fetch_binds_verified_source_to_signed_export_run(self):
        archive, digest = self.make_archive([("receipt.json", b"fixture"), ("payload/runtime", b"test")])
        sha = intake.SOURCE
        meta = {"id": 19, "name": ARTIFACT, "expired": False, "size_in_bytes": archive.stat().st_size,
                "digest": "sha256:" + digest, "workflow_run": {"id": 22, "head_sha": sha}}
        owner = {"full_name": intake.REPOSITORY}
        run = {"id": 22, "head_sha": sha, "head_branch": "dev/fxfg", "event": "workflow_dispatch",
               "path": ".github/workflows/checks.yml", "repository": owner, "head_repository": owner,
               "status": "completed", "conclusion": "success"}
        out = self.root.resolve() / "private" / "FXFG"

        def fetch():
            intake.fetch("19", "22", sha, digest)

        with patch.object(intake, "COMPATIBLE_ZIP_SHA256", digest), patch.object(intake, "PRIVATE_INPUT", out), \
                patch.object(intake.subprocess, "check_output") as api, \
                patch.object(intake.subprocess, "Popen") as download, patch.object(intake, "verify_signed_bundle") as verify:
            for change in ({"id": 23}, {"head_branch": "main"}, {"event": "push"}, {"path": "other.yml"},
                           {"repository": {}}, {"head_repository": None}, {"status": "queued"}, {"conclusion": "failure"}):
                api.side_effect = [json.dumps(meta), json.dumps({**run, **change})]
                with self.subTest(change=change), self.assertRaisesRegex(ValueError, "pinned successful run"):
                    fetch()
            download.assert_not_called()
            for source in ("a" * 40, sha):
                api.side_effect = [json.dumps(meta), json.dumps(run)]
                proc = Mock(stdout=io.BytesIO(archive.read_bytes()))
                proc.wait.return_value = 0
                download.return_value = proc
                verify.return_value = {"version": intake.COMPONENT_VERSION, "sourceCommit": source,
                                       "releaseIntent": gate.INTENT, "appVersion": gate.BETA_VERSION, "appBuild": gate.APP_BUILD}
                if source != sha:
                    with self.assertRaisesRegex(ValueError, "source differs"):
                        fetch()
                    self.assertFalse(out.exists())
                else:
                    with patch("builtins.print"):
                        fetch()
                    self.assertEqual((out / "payload/runtime").read_bytes(), b"test")


if __name__ == "__main__":
    unittest.main()

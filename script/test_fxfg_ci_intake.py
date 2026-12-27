"""Offline CI origin, artifact and manifest intake tests."""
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
        source, digest = self.make_archive([("manifest.json", b"fixture"), ("payload/runtime", b"test")])
        with self.assertRaisesRegex(ValueError, "digest"):
            extract(source, self.target, "f"*64)
        self.assertEqual(list(self.target.iterdir()), [])
        extract(source, self.target, digest)
        self.assertEqual((self.target / "payload/runtime").read_bytes(), b"test")

    def test_rejects_unexpected_path_and_case_alias(self):
        for members in ([("payload/../../elsewhere", b"x")],
                        [("payload/Okay", b"x"), ("payload/okay", b"y")],
                        [("extra", b"x")], [("receipt.json", b"obsolete")]):
            with self.subTest(members=members), tempfile.TemporaryDirectory() as fresh:
                source, digest = self.make_archive([("manifest.json", b"test")] + members)
                with self.assertRaisesRegex(ValueError, "Unsafe"):
                    extract(source, Path(fresh), digest)

    def test_rejects_symlink(self):
        member = zipfile.ZipInfo("payload/link")
        member.create_system = 3
        member.external_attr = (stat.S_IFLNK | 0o777) << 16
        source, digest = self.make_archive([("manifest.json", b"test"), (member, b"../manifest.json")])
        with self.assertRaisesRegex(ValueError, "Unsafe"):
            extract(source, self.target, digest)

    def fixture(self):
        archive, digest = self.make_archive([("manifest.json", b"fixture"), ("payload/runtime", b"test")])
        sha = "b"*40
        binding = gate.read_declaration(gate.TRUSTED)
        binding["reviewedSource"]["commit"] = sha
        binding["manifestSHA256"] = hashlib.sha256(b"fixture").hexdigest()
        binding["buildInput"] = dict(runID=22, jobID=33, artifactID=19, artifactSHA256=digest)
        owner = dict(full_name=intake.REPOSITORY, id=11)
        origin = dict(id=22, head_sha=sha, head_branch="dev/fxfg", repository_id=11, head_repository_id=11)
        meta = dict(id=19, name=ARTIFACT, expired=False, size_in_bytes=archive.stat().st_size,
                    digest="sha256:" + digest, workflow_run=origin)
        run = dict(id=22, head_sha=sha, head_branch="dev/fxfg", event="push",
                   path=".github/workflows/checks.yml", repository=owner, head_repository=owner,
                   run_attempt=1, status="completed", conclusion="success")
        steps = [dict(name=verb + " Proton-FX Compatible", status="completed", conclusion="success")
                 for verb in ("Assemble", "Upload")]
        job = dict(id=33, run_id=22, run_attempt=1, head_sha=sha, name="compatible-beta",
                   status="completed", conclusion="success", steps=steps)
        return binding, archive, meta, run, job

    def test_no_partial_or_invalid_binding_can_reach_network(self):
        binding, *_ = self.fixture()
        path = self.root / gate.DECLARATION
        ci = binding["buildInput"]
        for change in ({"manifestSHA256": None}, {"manifestSHA256": "g"*64},
                       {"reviewedSource": {"commit": "a"*40, "repository": "fork"}},
                       {"reviewedSource": {**binding["reviewedSource"], "commit": "not-a-sha"}},
                       *[{"buildInput": {**ci, field: None}} for field in ci],
                       {"buildInput": dict(ci, artifactID=True)}, {"buildInput": dict(ci, jobID=-1)}):
            path.write_text(json.dumps({**binding, **change}))
            with self.subTest(change=change), patch.object(gate, "TRUSTED", path), \
                    patch.object(intake.subprocess, "check_output") as api:
                with self.assertRaisesRegex(ValueError, "build binding"):
                    intake.fetch()
                api.assert_not_called()

    def test_pins_origin_artifact_run_job_attempt_and_assembly(self):
        binding, _, meta, run, job = self.fixture()
        check_metadata(meta, run, job, binding)
        for mutation in ({"expired": True}, {"name": "other"}, {"digest": "sha256:" + "b"*64},
                         {"workflow_run": {**meta["workflow_run"], "head_sha": "c"*40}},
                         {"workflow_run": {**meta["workflow_run"], "head_repository_id": 12}}, {"id": 20}):
            with self.subTest(artifact=mutation), self.assertRaises(ValueError):
                check_metadata({**meta, **mutation}, run, job, binding)
        for change in ({"id": 23}, {"head_branch": "main"}, {"event": "workflow_dispatch"}, {"path": "other.yml"},
                       {"repository": {}}, {"head_repository": None}, {"status": "queued"}, {"conclusion": "failure"}):
            with self.subTest(run=change), self.assertRaises(ValueError):
                check_metadata(meta, {**run, **change}, job, binding)
        for change in ({"name": "other"}, {"id": 34}, {"run_id": 111}, {"head_sha": "a"*40}, {"run_attempt": 2},
                       {"conclusion": "skipped"}, {"steps": []},
                       {"steps": [job["steps"][0], {**job["steps"][1], "conclusion": "failure"}]}):
            with self.subTest(job=change), self.assertRaises(ValueError):
                check_metadata(meta, run, {**job, **change}, binding)

    def test_automatic_fetch_only_installs_a_verified_snapshot(self):
        binding, archive, meta, run, job = self.fixture()
        out = self.root.resolve() / "private" / "FXFG"
        path = self.root / gate.DECLARATION
        path.write_text(json.dumps(binding))
        with patch.object(gate, "TRUSTED", path), patch.object(intake, "PRIVATE_INPUT", out), \
                patch.object(intake.subprocess, "check_output") as api, \
                patch.object(intake.subprocess, "Popen") as download, patch.object(intake, "verify_bundle") as verify:
            api.side_effect = [json.dumps(o) for o in (meta, run, {**job, "conclusion": "failure"})]
            with self.assertRaisesRegex(ValueError, "job"):
                intake.fetch()
            download.assert_not_called()
            for failure in (ValueError("bad tree"), None):
                api.side_effect = [json.dumps(o) for o in (meta, run, job)]
                proc = Mock(stdout=io.BytesIO(archive.read_bytes()))
                proc.wait.return_value = 0
                download.return_value = proc
                verify.side_effect = failure
                if failure:
                    with self.assertRaisesRegex(ValueError, "bad tree"):
                        intake.fetch()
                    self.assertFalse(out.exists())
                else:
                    with patch("builtins.print"):
                        intake.fetch()
                    self.assertEqual(verify.call_args.args[1], binding)
                    self.assertEqual((out / "payload/runtime").read_bytes(), b"test")
                    self.assertEqual((out / "manifest.json").read_bytes(), b"fixture")


if __name__ == "__main__":
    unittest.main()

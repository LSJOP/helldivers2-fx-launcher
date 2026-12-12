"""Offline dispatch, archive and origin tests; not a production signature."""
import hashlib
from pathlib import Path
import stat
import tempfile
import unittest
import zipfile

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

    def test_pins_exact_metadata(self):
        digest, sha = "a" * 64, "b" * 40
        data = {"id": 19, "name": ARTIFACT, "expired": False, "size_in_bytes": 20,
                "digest": "sha256:" + digest, "workflow_run": {"id": 22, "head_sha": sha}}
        check_metadata(data, "19", "22", sha, digest)
        for mutation in ({"expired": True}, {"name": "other"}, {"digest": "sha256:" + "b"*64},
                         {"workflow_run": {"id": 22, "head_sha": "c"*40}}, {"id": 20}):
            with self.subTest(mutation=mutation), self.assertRaises(ValueError):
                check_metadata({**data, **mutation}, "19", "22", sha, digest)


if __name__ == "__main__":
    unittest.main()

import hashlib
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import stage_compatible as stage


class InstallerTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.dest = self.root / "Compatible.zip"
        self.files = {"VERSION": b"0.3.3", "launcher_compatible.py": b"# fixture"}
        self.data = stage.bundle(self.files)
        source = self.root / "native-app/Core/CompatibleInstaller.swift"
        source.parent.mkdir(parents=True)
        source.write_text(f'static let packageSHA256 = "{hashlib.sha256(self.data).hexdigest()}"')
        pinned = patch.object(stage, "ROOT", self.root)
        pinned.start()
        self.addCleanup(pinned.stop)

    def invoke(self, *args):
        with patch("sys.argv", ["stage", str(self.root), *args]):
            stage.main()

    def test_same_bytes_for_both_channels_and_all_input_orders(self):
        with patch.object(stage, "inputs", return_value=dict(reversed(list(self.files.items())))):
            self.invoke("--stage")
            self.assertEqual(self.dest.read_bytes(), self.data)
            self.invoke()
            with self.assertRaises(FileExistsError):
                self.invoke("--stage")
        with zipfile.ZipFile(io.BytesIO(self.data)) as archive:
            self.assertEqual(archive.namelist(), sorted(self.files))
            self.assertEqual(archive.testzip(), None)

    def test_changed_inputs_rejected_before_writing(self):
        for changes in [{"VERSION": b"altered"}, {"extra.py": b"1"}]:
            with patch.object(stage, "inputs", return_value={**self.files, **changes}):
                with self.assertRaisesRegex(ValueError, "Unexpected"):
                    self.invoke("--stage")
                self.assertFalse(self.dest.exists())

    def test_missing_tampered_or_symlinked_installer(self):
        with self.assertRaises(ValueError):
            self.invoke()
        self.dest.write_bytes(self.data[:-1])
        with self.assertRaisesRegex(ValueError, "Unexpected"):
            self.invoke()
        moved = self.dest.rename(self.root / "aliased.zip")
        moved.write_bytes(self.data)
        self.dest.symlink_to(moved)
        with self.assertRaises(ValueError):
            self.invoke()

    def test_mixed_package_rejected_even_for_dangling_link(self):
        self.dest.write_bytes(self.data)
        (self.root / "FXFG").symlink_to("obsolete")
        with self.assertRaisesRegex(ValueError, "mixed"):
            self.invoke()

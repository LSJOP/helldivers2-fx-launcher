"""Release scanner may authenticate only the explicitly approved opaque vendor payload."""
import hashlib
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest import mock
from zipfile import ZipFile

scanner = runpy.run_path(str(Path(__file__).parents[1] / "native-app/script/check_release_secrets.py"))
Scan = scanner["Scan"]


class ReleaseVendorScannerChecks(unittest.TestCase):
    def test_only_exact_bytes_at_production_path_are_authorized(self):
        path = scanner["PINNED_VENDOR"][0]
        payload = b"immutable vendor payload"
        with tempfile.TemporaryDirectory() as folder, mock.patch.dict(Scan.path.__globals__, {
            "MAX_FILE": len(payload) - 1,
            "PINNED_VENDOR": (path, len(payload), hashlib.sha256(payload).hexdigest()),
        }):
            root = Path(folder) / "HELLDIVERS 2 FX Launcher Beta.app"
            entry = root / path
            entry.parent.mkdir(parents=True)
            entry.write_bytes(payload)
            scan = Scan()
            scan.path(root)
            self.assertEqual(scan.report()["status"], "PASS")
            archive = Path(folder) / "release.zip"
            with ZipFile(archive, "w") as z:
                z.write(entry, root.name + "/" + path)
            scan = Scan()
            scan.archive(archive)
            self.assertEqual(scan.report()["status"], "PASS")
            for replacement in (b"!" * len(payload), b"short"):
                entry.write_bytes(replacement)
                scan = Scan()
                scan.path(root)
                self.assertEqual(scan.report()["status"], "UNABLE")
            other = root / "unapproved.tar.xz"
            other.write_bytes(payload)
            entry.write_bytes(payload)
            scan = Scan()
            scan.path(root)
            self.assertEqual(scan.report()["status"], "UNABLE")

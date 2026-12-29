import hashlib
import importlib.util
from pathlib import Path
import stat
import plistlib
import tempfile
from unittest import TestCase
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("shared_release_components",
    ROOT / "native-app/script/shared_release_components.py")
shared = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(shared)


class SharedReleaseComponentsTests(TestCase):
    def test_metalfx_rejects_wrong_channel_existing_tree_and_bad_archive(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            contents = root / "Contents"
            resources = contents / "Resources"
            resources.mkdir(parents=True)
            (root / shared.FXFG_CORE).write_bytes(b"untrusted")
            for channel, occupied in (("beta", False), ("stable", True), ("stable", False)):
                (contents / "Info.plist").write_bytes(plistlib.dumps(
                    dict(CFBundleIdentifier=shared.BUNDLE_ID, HD2UpdateChannel=channel)))
                if occupied:
                    (resources / "FXFG").mkdir()
                with self.assertRaisesRegex(ValueError, "clean Stable" if occupied or channel == "beta" else "altered"):
                    shared.embed_metalfx(resources, root, root, True)
                if occupied:
                    (resources / "FXFG").rmdir()
                self.assertEqual(list(resources.iterdir()), [])

    def test_preflight_rejects_outside_paths_symlinks_aliases_and_expansion(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "fixture.zip"
            relative = shared.DESTINATIONS["rf-fex"]
            prefix = "HD2FXNative.app/" + relative
            for extra, kind in (("another.app/exec", stat.S_IFREG),
                                (prefix + "/../outside", stat.S_IFREG),
                                (prefix + "/symlink", stat.S_IFLNK),
                                (prefix + "/FEX", stat.S_IFREG)):
                with zipfile.ZipFile(path, "w") as packed:
                    self.add(packed, prefix + "/fex", stat.S_IFREG, b"executable")
                    self.add(packed, extra, kind, b"bad")
                with self.assertRaises(ValueError):
                    shared.preflight(path, relative, 13)
            with zipfile.ZipFile(path, "w") as packed:
                self.add(packed, "HD2FXNative.app/", stat.S_IFDIR, b"")
                self.add(packed, prefix + "/fex", stat.S_IFREG, b"trusted")
            shared.preflight(path, relative, 7)
            with self.assertRaises(ValueError):
                shared.preflight(path, relative, 6)

    @staticmethod
    def add(packed, name, kind, data):
        item = zipfile.ZipInfo(name)
        item.external_attr = (kind | 0o755) << 16
        packed.writestr(item, data)

    def test_offline_cache_requires_approved_identity_no_network_fallback(self):
        with tempfile.TemporaryDirectory() as folder:
            folder = Path(folder)
            files = folder / "existing.zip"
            payload = b"pinned bytes"
            sha = hashlib.sha256(payload).hexdigest()
            url = shared.REPOSITORY + "v1.5.1/" + files.name
            with self.assertRaisesRegex(ValueError, "incomplete"):
                shared.archive_path(folder, folder, url, len(payload), sha, offline=True)
            files.write_bytes(payload)
            self.assertEqual(shared.archive_path(folder, folder, url, len(payload), sha, offline=True),
                             (files, "cache"))
            files.write_bytes(b"bad!" * 3)
            with self.assertRaisesRegex(ValueError, "altered"):
                shared.archive_path(folder, folder, url, len(payload), sha, offline=True)
            with self.assertRaisesRegex(ValueError, "approved"):
                shared.archive_path(folder, folder, "https://fixture.invalid/v1.5.1/existing.zip",
                                    len(payload), sha, offline=True)

    def test_corresponding_source_approval_is_bound_to_the_binary_catalogue(self):
        value = shared.approve_source(None)
        self.assertEqual(value["correspondingSourceBytes"], 422456272)
        self.assertTrue(value["correspondingSourceArchive"].endswith("-corresponding-source.tar.xz"))

import base64
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from verify_beta_publication import approved_module_url, sums, verify_manifest
with patch.object(sys, 'path', [str(Path(__file__).resolve().parents[1] / 'native-app/script'), *sys.path]):
    import package_beta_components as packaging


class BetaPublicationGate(unittest.TestCase):
    def test_full_archive_reuses_only_the_exact_verified_zip(self):
        with tempfile.TemporaryDirectory() as tmp:
            tag = 'v1.6.1-beta.12'
            source = Path(tmp) / f'HELLDIVERS2-FX-Launcher-{tag}-arm64.zip'
            output = source.with_name(source.stem + '-update.zip')
            with zipfile.ZipFile(source, 'w') as archive:
                archive.writestr(packaging.BETA_ROOT + '/Contents/sample', b'fixture')
            digest = hashlib.sha256(source.read_bytes()).hexdigest()
            with patch.object(packaging, 'zip_app') as compress:
                result = packaging.full_archive(None, output, tag, [source, digest])
                compress.assert_not_called()
            self.assertEqual(output.read_bytes(), source.read_bytes())
            self.assertEqual(result['sha256'], digest)
            for selected, sha in [('v1.6.1-beta.11', digest), (tag, '0'*64), (tag, '')]:
                with self.subTest(tag=selected, sha=sha), self.assertRaises(ValueError):
                    packaging.full_archive(None, output, selected, [source, sha])

    def test_signed_but_different_baseline_cannot_supply_beta12_modules(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(packaging.subprocess, 'run') as verify:
            path = Path(tmp) / 'beta-update-manifest.json'
            prior = dict(schema=3, bundleID=packaging.BETA_ID, channel='beta', version='1.6.1-beta.11',
                         build=2026122801, sourceCommit='e33e00bffa1a36b82071022be680b6baa9b24553',
                         components=dict(modules=[dict(id=k) for k in packaging.DESTINATIONS]))
            path.write_text(json.dumps(prior))
            args = (Path(tmp), 'pinned-public-key', 'verifier', '1.6.1-beta.12')
            self.assertEqual(set(packaging.previous_modules(*args)), set(packaging.DESTINATIONS))
            verify.assert_called_once()
            for field, wrong in [('version', '1.6.1-beta.10'), ('build', 2026122802), ('sourceCommit', 'a'*40)]:
                path.write_text(json.dumps({**prior, field: wrong}))
                with self.subTest(field=field), self.assertRaisesRegex(ValueError, 'baseline'):
                    packaging.previous_modules(*args)

    def test_rejects_cross_channel_or_foreign_assets(self):
        with self.assertRaisesRegex(ValueError, "Beta channel"):
            approved_module_url("https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.5.1/a.zip")
        with self.assertRaisesRegex(ValueError, "Beta channel"):
            approved_module_url("https://github.com/Other/helldivers2-fx-launcher/releases/download/v1.6.0-beta.4/a.zip")
        self.assertEqual(approved_module_url("https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.6.0-beta.4/a.zip"),
                         ("v1.6.0-beta.4", "a.zip"))

    def test_checksum_rejects_duplicate_and_traversal(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "sums.txt"
            path.write_text(("0" * 64 + "  ./x.zip\n") * 2)
            with self.assertRaisesRegex(ValueError, "Duplicate"):
                sums(path)
            path.write_text("0" * 64 + "  ../x.zip\n")
            with self.assertRaisesRegex(ValueError, "checksum line"):
                sums(path)

    def test_real_openssl_independent_signature_and_tamper(self):
        openssl = shutil.which("openssl")
        if not openssl or b"LibreSSL" in subprocess.check_output([openssl, "version"]):
            self.skipTest("requires OpenSSL with Ed25519 raw support")
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp)
            private, pub, manifest, sig = (d / filename for filename in ("fixture.key","pub.txt","beta-update-manifest.json","beta-update-manifest.sig"))
            subprocess.run([openssl,"genpkey","-algorithm","ED25519","-out",str(private)],check=True,stdout=subprocess.DEVNULL)
            der = subprocess.check_output([openssl,"pkey","-in",str(private),"-pubout","-outform","DER"])
            pub.write_bytes(base64.b64encode(der[-32:]))
            payload = {"channel":"beta","version":"1.6.0-beta.5"}
            manifest.write_text(json.dumps(payload))
            encoded = subprocess.check_output([openssl,"pkeyutl","-sign","-rawin","-inkey",str(private),"-in",str(manifest)])
            sig.write_bytes(base64.b64encode(encoded))
            self.assertEqual(verify_manifest(d,pub),payload)
            manifest.write_text(json.dumps({"channel":"stable","version":"1.6.0-beta.5"}))
            with self.assertRaises(subprocess.CalledProcessError):
                verify_manifest(d,pub)


if __name__ == "__main__":
    unittest.main()

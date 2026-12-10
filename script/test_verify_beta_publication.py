import base64
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from verify_beta_publication import approved_module_url, sums, verify_manifest


class BetaPublicationGate(unittest.TestCase):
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

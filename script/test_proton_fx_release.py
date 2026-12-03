import hashlib
import io
import json
from pathlib import Path
import subprocess
import tarfile
import tempfile
import unittest
from unittest.mock import patch

import check_proton_fx_release as check


class ProtonFXReleaseChecks(unittest.TestCase):
    def test_signed_compatible_contract_and_corrupt_installer(self):
        tag = "v0.3.1"
        bundle = "proton-fx-0.3.1-compatible-installer"
        manifest = json.dumps({
            "git_tag": tag, "version": tag[1:], "route": "compatible",
            "tools": {"compatible": {"id": check.TOOL}},
        }).encode()
        with io.BytesIO() as output:
            with tarfile.open(fileobj=output, mode="w:gz") as archive:
                entry = tarfile.TarInfo(f"{bundle}/build-manifest.json")
                entry.size = len(manifest)
                archive.addfile(entry, io.BytesIO(manifest))
            package = output.getvalue()
        assets = {
            f"{bundle}.tar.gz": package,
            "build-manifest.json": manifest,
            f"wine-source-{tag}.tar.gz": b"source fixture",
        }
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            key = root / "key"
            signers = root / "signers"
            sums = root / "SHA256SUMS"
            sums.write_text("".join(f"{hashlib.sha256(data).hexdigest()}  {name}\n" for name, data in assets.items()))
            subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", key], check=True)
            signers.write_text('proton-fx namespaces="proton-fx-release" ' + key.with_suffix(".pub").read_text())
            subprocess.run(["ssh-keygen", "-q", "-Y", "sign", "-f", key, "-n", "proton-fx-release", sums], check=True)
            assets["SHA256SUMS"] = sums.read_bytes()
            assets["SHA256SUMS.sig"] = sums.with_suffix(".sig").read_bytes()
            urls = {f"{check.RELEASES}/download/{tag}/{name}": data for name, data in assets.items()}
            urls[check.API] = json.dumps({
                "tag_name": tag, "draft": False, "prerelease": False, "assets": [
                    {"name": name, "state": "uploaded", "size": len(data),
                     "digest": f"sha256:{hashlib.sha256(data).hexdigest()}",
                     "browser_download_url": f"{check.RELEASES}/download/{tag}/{name}"}
                    for name, data in assets.items()
                ],
            }).encode()
            with patch.object(check, "read", side_effect=lambda url, limit: urls[url]), patch.object(check, "SIGNERS", signers):
                check.verify()
                urls[f"{check.RELEASES}/download/{tag}/{bundle}.tar.gz"] = b"x" + package[1:]
                with self.assertRaisesRegex(ValueError, "downloaded asset digest"):
                    check.verify()


if __name__ == "__main__":
    unittest.main()

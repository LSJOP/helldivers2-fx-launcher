import copy
import json
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch

import metalfx_release_gate as gate


class MetalFXReleaseGateTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.resources = Path(self.temp.name) / "Contents/Resources"
        self.resources.mkdir(parents=True)
        self.file = self.resources / "metalfx-component-status-v1.json"
        self.baseline = json.loads((Path(__file__).resolve().parents[1] /
            "native-app/Resources/metalfx-component-status-v1.json").read_bytes())
        self.write(self.baseline)

    def write(self, value):
        self.file.write_text(json.dumps(value))

    def identity(self, bundle_id=gate.BETA_ID, channel="beta", release=gate.BETA_VERSION):
        (self.resources.parent / "Info.plist").write_bytes(plistlib.dumps(
            {"CFBundleIdentifier": bundle_id, "HD2UpdateChannel": channel,
             "HD2BetaReleaseVersion": release, "CFBundleShortVersionString": "1.6.1", "CFBundleVersion": "2026122701"}))

    def ready(self):
        self.identity()
        (self.resources / "FXFG").mkdir()
        review = {"version": gate.COMPONENT_VERSION, "sourceCommit": gate.SOURCE, "appVersion": gate.BETA_VERSION, "appBuild": "2026122701",
                  "receiptSHA256": "b" * 64, "payloads": ["FXFGInputs.metallib", "libwmtr_host.dylib"]}
        row = {**self.baseline, "availability": "ready", "approvedComponent": review["version"],
               "reviewedSource": {**self.baseline["reviewedSource"], "commit": review["sourceCommit"]},
               "receiptSHA256": review["receiptSHA256"], "openGates": [], "payloads": review["payloads"]}
        self.write(row)
        return row, review

    def test_ready_requires_signed_app_build(self):
        _, approval = self.ready()
        for mismatch in ({"appVersion": "1.6.1-beta.8"}, {"appBuild": "2026121401"}):
            with self.assertRaises(ValueError):
                gate.require_app_binding({"CFBundleVersion": "2026122701"}, {**approval, **mismatch})

    def test_held_release_accepts_only_empty_payload(self):
        self.assertEqual(gate.verify(self.resources)["availability"], "held")
        for field, value in [("availability", "ready"), ("approvedComponent", "7ef1329"),
                             ("payloads", ["libwmtr_host.dylib"]), ("openGates", [])]:
            with self.subTest(field=field):
                row = copy.deepcopy(self.baseline)
                row[field] = value
                self.write(row)
                with self.assertRaises(ValueError):
                    gate.verify(self.resources)

    def test_core_or_full_update_cannot_smuggle_runtime(self):
        frameworks = self.resources.parent / "Frameworks"
        frameworks.mkdir()
        for filename in ["libwmtr_host.dylib", "libwmtr_fxfg_host.dylib", "FXFGInputs.metallib"]:
            with self.subTest(filename=filename):
                path = frameworks / filename
                path.write_bytes(b"unaccepted")
                with self.assertRaises(ValueError):
                    gate.verify(self.resources)
                path.unlink()

    def test_missing_or_linked_declaration_fails_closed(self):
        self.file.unlink()
        with self.assertRaises(ValueError):
            gate.verify(self.resources)
        target = self.resources.parent / "external.json"
        target.write_text(json.dumps(self.baseline))
        self.file.symlink_to(target)
        with self.assertRaises(ValueError):
            gate.verify(self.resources)

    def test_held_marker_cannot_make_a_ui_only_beta10(self):
        self.identity(release="1.6.1-beta.7")
        self.assertEqual(gate.verify(self.resources)["availability"], "held")
        self.identity()
        with self.assertRaisesRegex(ValueError, "requires an accepted"):
            gate.verify(self.resources)

    def test_ready_never_works_on_stable_or_without_verifier(self):
        self.ready()
        self.identity(bundle_id="com.lsjop.helldivers2fx.native.phase1", channel="stable")
        with patch.object(gate, "verify_signed_bundle") as verifier:
            with self.assertRaisesRegex(ValueError, "restricted"):
                gate.verify(self.resources)
            verifier.assert_not_called()
        self.identity()
        with patch.object(gate, "verify_signed_bundle", side_effect=ValueError("missing production trust")):
            with self.assertRaisesRegex(ValueError, "missing production trust"):
                gate.verify(self.resources)

    def test_ready_status_must_match_the_swift_verified_receipt(self):
        row, verified = self.ready()
        with patch.object(gate, "verify_signed_bundle", return_value=verified) as verifier:
            self.assertEqual(gate.verify(self.resources)["availability"], "ready")
            verifier.assert_called_once_with(self.resources / "FXFG")
            for field, wrong in [("reviewedSource", {"repository": self.baseline["reviewedSource"]["repository"], "commit": "a" * 40}),
                                 ("receiptSHA256", "c" * 64), ("payloads", [])]:
                with self.subTest(field=field):
                    self.write({**row, field: wrong})
                    with self.assertRaisesRegex(ValueError, "does not match"):
                        gate.verify(self.resources)

    def test_ready_rejects_unbound_runtime_in_frameworks(self):
        self.ready()
        frameworks = self.resources.parent / "Frameworks"
        frameworks.mkdir()
        (frameworks / "fxfg-companion.dll").write_bytes(b"unaccepted")
        with patch.object(gate, "verify_signed_bundle") as verifier:
            with self.assertRaisesRegex(ValueError, "Unaccepted"):
                gate.verify(self.resources)
            verifier.assert_not_called()

    def test_stager_without_input_cannot_modify_app(self):
        self.identity()
        with patch.object(gate, "PRIVATE_INPUT", self.resources.parent / "not-staged"):
            with self.assertRaisesRegex(ValueError, "No independently signed"):
                gate.stage_signed_beta(self.resources)
        self.assertFalse((self.resources / "FXFG").exists())
        self.assertEqual(json.loads(self.file.read_bytes()), self.baseline)

    def test_stager_must_verify_input_and_exact_copied_tree(self):
        self.identity()
        source = self.resources.parent / "verified-input"
        source.mkdir()
        (source / "receipt.json").write_bytes(b"test-only")
        approval = {"version": gate.COMPONENT_VERSION, "sourceCommit": gate.SOURCE, "appVersion": gate.BETA_VERSION, "appBuild": "2026122701",
                    "receiptSHA256": "b" * 64, "payloads": ["FXFGInputs.metallib", "libwmtr_host.dylib"]}
        with patch.object(gate, "PRIVATE_INPUT", source.resolve()):
            with patch.object(gate, "verify_signed_bundle", side_effect=[
                approval, dict(approval, receiptSHA256="c" * 64),
            ]) as verifier:
                with self.assertRaisesRegex(ValueError, "Unexpected FXFG release"):
                    gate.stage_signed_beta(self.resources)
                self.assertEqual(verifier.call_count, 2)
            self.assertFalse((self.resources / "FXFG").exists())
            self.assertEqual(json.loads(self.file.read_bytes()), self.baseline)
            with patch.object(gate, "verify_signed_bundle", return_value=approval) as verifier:
                gate.stage_signed_beta(self.resources)
                self.assertEqual(verifier.call_count, 2)
                self.assertEqual(gate.verify(self.resources)["receiptSHA256"], approval["receiptSHA256"])


if __name__ == "__main__":
    unittest.main()

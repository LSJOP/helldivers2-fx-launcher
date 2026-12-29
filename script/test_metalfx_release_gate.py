import hashlib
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
        self.root = Path(self.temp.name).resolve()
        self.resources = self.root / "Contents/Resources"
        self.resources.mkdir(parents=True)
        self.file = self.resources / gate.DECLARATION
        self.source = self.root / "compatible"
        self.lock = self.source / "payload/Compatible/release.json"
        self.lock.parent.mkdir(parents=True)
        self.lock_data = dict(appVersion="1.6.1-beta.16", appBuild="2026123001", componentVersion="0.1.0-beta.5",
                              compatibleVersion="0.3.3-beta.2", profile="tail1121")
        self.lock.write_text(json.dumps(self.lock_data))
        names = ["Compatible/release.json", "FXFGInputs.metallib", "libwmtr_host.dylib"]
        self.paths = sorted(names + [f"Guest/test{i}" for i in range(31)])
        self.component = dict(sourceCommit="a" * 40, version="0.1.0-beta.5", channel="beta",
                              guestRuntime={}, files=[dict(path=name) for name in self.paths])
        self.manifest = self.source / "manifest.json"
        self.manifest.write_text(json.dumps(self.component))
        self.baseline = gate.read_declaration(gate.TRUSTED)
        self.baseline["reviewedSource"]["commit"] = self.component["sourceCommit"]
        self.baseline["manifestSHA256"] = hashlib.sha256(self.manifest.read_bytes()).hexdigest()
        self.baseline["buildInput"] = dict(runID=22, jobID=33, artifactID=19, artifactSHA256="f" * 64)
        self.trusted = self.root / gate.DECLARATION
        self.trusted.write_text(json.dumps(self.baseline))
        self.file.write_bytes(self.trusted.read_bytes())
        self.summary = dict(version=gate.COMPONENT_VERSION, sourceCommit=self.component["sourceCommit"],
                            manifestSHA256=self.baseline["manifestSHA256"], appVersion=gate.PAYLOAD_VERSION,
                            appBuild=gate.PAYLOAD_BUILD, payloads=self.paths)
        for key, value in [("TRUSTED", self.trusted), ("PRIVATE_INPUT", self.source),
                           ("RELEASE_LOCK_SHA256", hashlib.sha256(self.lock.read_bytes()).hexdigest())]:
            context = patch.object(gate, key, value)
            context.start()
            self.addCleanup(context.stop)

    def identity(self, bundle_id=gate.BETA_ID, channel="beta", release=gate.BETA_VERSION, build=gate.APP_BUILD,
                 marketing="1.6.4"):
        (self.resources.parent / "Info.plist").write_bytes(plistlib.dumps(
            {"CFBundleIdentifier": bundle_id, "HD2UpdateChannel": channel,
             "HD2BetaReleaseVersion": release, "CFBundleShortVersionString": marketing, "CFBundleVersion": build}))

    def ready(self):
        self.identity()
        with patch.object(gate, "verify_tree", return_value=self.summary) as verifier:
            gate.stage_beta(self.resources)
            self.assertEqual(verifier.call_count, 2)
        return json.loads(self.file.read_bytes())

    def test_only_the_bound_app_can_stage_components(self):
        for identity in [dict(channel="stable"), dict(bundle_id="other"), dict(marketing="1.6.1"),
                         dict(release=gate.PAYLOAD_VERSION), dict(build=gate.PAYLOAD_BUILD), dict(release="1.6.1-beta.10"),
                         dict(release="1.6.1-beta.15"), dict(build="2026122904"), dict(release="1.6.1-beta.14"), dict(build="2026122903"), dict(build="2026122902"),
                         dict(release="1.6.1-beta.8"), dict(build="2026122701")]:
            self.identity(**identity)
            with self.subTest(identity=identity), self.assertRaisesRegex(ValueError, "restricted"):
                gate.stage_beta(self.resources)
        self.assertFalse((self.resources / "FXFG").exists())

    def test_consumer_and_original_payload_are_both_pinned(self):
        trusted = gate.build_binding()
        for key in ("version", "build", "payloadVersion", "payloadBuild"):
            with self.subTest(key=key):
                wrong = {**trusted["launcherBinding"], key: "other"}
                self.trusted.write_text(json.dumps({**trusted, "launcherBinding": wrong}))
                with self.assertRaisesRegex(ValueError, "binding"):
                    gate.build_binding()

    def test_reviewed_release_lock_is_required_even_for_a_matching_pair(self):
        gate.verify_release_lock(self.source)
        self.lock.write_bytes(self.lock.read_bytes() + b" ")
        with self.assertRaisesRegex(ValueError, "digest"):
            gate.verify_release_lock(self.source)
        for field in self.lock_data:
            self.lock.write_text(json.dumps({**self.lock_data, field: "older"}))
            with patch.object(gate, "RELEASE_LOCK_SHA256", hashlib.sha256(self.lock.read_bytes()).hexdigest()):
                with self.subTest(field=field), self.assertRaisesRegex(ValueError, "binding"):
                    gate.verify_release_lock(self.source)
        self.lock.unlink()
        with self.assertRaisesRegex(ValueError, "unsafe"):
            gate.verify_release_lock(self.source)

    def test_held_release_accepts_only_empty_payload(self):
        self.assertEqual(gate.verify(self.resources)["availability"], "held")
        for field, value in [("availability", "ready"), ("approvedComponent", "7ef1329"),
                             ("payloads", ["libwmtr_host.dylib"]), ("openGates", [])]:
            with self.subTest(field=field):
                self.file.write_text(json.dumps({**self.baseline, field: value}))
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
        self.file.symlink_to(self.trusted)
        with self.assertRaises(ValueError):
            gate.verify(self.resources)

    def test_held_marker_cannot_make_a_ui_only_beta(self):
        self.identity(release="1.6.1-beta.7")
        self.assertEqual(gate.verify(self.resources)["availability"], "held")
        for version in ("1.6.1-beta.8", "1.6.1-beta.10", "1.6.1-beta.11", "1.6.1-beta.12", "1.6.1-beta.13", "1.6.1-beta.14", "1.6.1-beta.15", gate.BETA_VERSION):
            self.identity(release=version)
            with self.subTest(version=version), self.assertRaisesRegex(ValueError, "requires the unified"):
                gate.verify(self.resources)

    def test_ready_never_works_on_stable_or_without_verifier(self):
        self.ready()
        self.identity(bundle_id="com.lsjop.helldivers2fx.native.phase1", channel="stable")
        with patch.object(gate, "verify_tree") as verifier:
            with self.assertRaisesRegex(ValueError, "restricted"):
                gate.verify(self.resources)
            verifier.assert_not_called()
        self.identity()
        with patch.object(gate, "verify_tree", side_effect=ValueError("tree mismatch")):
            with self.assertRaisesRegex(ValueError, "tree mismatch"):
                gate.verify(self.resources)

    def test_ready_declaration_and_runtime_verifier_must_match_the_checkout(self):
        ready = self.ready()
        with patch.object(gate, "verify_tree", return_value=self.summary) as verifier:
            self.assertEqual(gate.verify(self.resources), ready)
            verifier.assert_called_once_with(self.resources / "FXFG", ready)
            for field, wrong in [("reviewedSource", {"repository": "foreign", "commit": "a"*40}),
                                 ("buildInput", {}), ("manifestSHA256", "c"*64), ("payloads", [])]:
                with self.subTest(field=field):
                    self.file.write_text(json.dumps({**ready, field: wrong}))
                    with self.assertRaisesRegex(ValueError, "does not match"):
                        gate.verify(self.resources)
            self.file.write_text(json.dumps(ready))
            for key in self.summary:
                verifier.return_value = {**self.summary, key: "wrong"}
                with self.subTest(key=key), self.assertRaisesRegex(ValueError, "does not match"):
                    gate.verify(self.resources)

    def test_app_cannot_repin_tampered_manifest_or_use_legacy_receipts(self):
        ready = self.ready()
        manifest = self.resources / "FXFG/manifest.json"
        manifest.write_bytes(manifest.read_bytes() + b" ")
        ready["manifestSHA256"] = hashlib.sha256(manifest.read_bytes()).hexdigest()
        self.file.write_text(json.dumps(ready))
        with patch.object(gate, "verify_tree") as verifier:
            with self.assertRaisesRegex(ValueError, "digest"):
                gate.verify(self.resources)
            (manifest.parent / "receipt.json").write_bytes(b"obsolete")
            with self.assertRaisesRegex(ValueError, "Unsafe"):
                gate.verify(self.resources)
            verifier.assert_not_called()

    def test_matching_digest_alone_cannot_introduce_wrong_source_or_old_feed(self):
        for field, value in (("sourceCommit", "b"*40), ("acceptance", {}), ("releaseIntent", "old"),
                             ("payloadBaseURL", "https://example.test"), ("guestRuntime", {"productionWindowEvidenceSHA256": ""}),
                             ("files", self.component["files"][:-1]), ("files", [self.component["files"][0]]*34)):
            self.manifest.write_text(json.dumps({**self.component, field: value}))
            pin = {**self.baseline, "manifestSHA256": hashlib.sha256(self.manifest.read_bytes()).hexdigest()}
            with self.subTest(field=field), self.assertRaises(ValueError):
                gate.verify_manifest(self.source, pin)

    def test_ready_rejects_unbound_runtime_in_frameworks(self):
        self.ready()
        frameworks = self.resources.parent / "Frameworks"
        frameworks.mkdir()
        (frameworks / "fxfg-companion.dll").write_bytes(b"unaccepted")
        with patch.object(gate, "verify_tree") as verifier:
            with self.assertRaisesRegex(ValueError, "Unaccepted"):
                gate.verify(self.resources)
            verifier.assert_not_called()

    def test_stager_without_input_cannot_modify_app(self):
        self.identity()
        with patch.object(gate, "PRIVATE_INPUT", self.root / "not-staged"):
            with self.assertRaisesRegex(ValueError, "Missing"):
                gate.stage_beta(self.resources)
        self.assertFalse((self.resources / "FXFG").exists())
        self.assertEqual(json.loads(self.file.read_bytes()), self.baseline)

    def test_stager_rejects_changed_snapshot_before_app_mutation(self):
        self.identity()
        with patch.object(gate, "verify_tree", side_effect=[self.summary, dict(self.summary, manifestSHA256="c"*64)]) as verifier:
            with self.assertRaisesRegex(ValueError, "does not match"):
                gate.stage_beta(self.resources)
            self.assertEqual(verifier.call_count, 2)
        self.assertFalse((self.resources / "FXFG").exists())
        self.assertEqual(json.loads(self.file.read_bytes()), self.baseline)


if __name__ == "__main__":
    unittest.main()

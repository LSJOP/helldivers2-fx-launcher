import copy
import json
from pathlib import Path
import tempfile
import unittest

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


if __name__ == "__main__":
    unittest.main()

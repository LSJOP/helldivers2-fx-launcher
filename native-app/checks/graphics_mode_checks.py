"""Offline checks for the format-sensitive graphics transaction boundaries."""
from pathlib import Path
from contextlib import contextmanager
import json
import hashlib
import os
import struct
import runpy
import tempfile
import unittest
from unittest import mock

MODULE = runpy.run_path(str(Path(__file__).parents[1] / "Resources/graphics-mode-guest.txt"))
SCOPE = MODULE["audio_card"].__globals__


class GraphicsChecks(unittest.TestCase):
    @contextmanager
    def legacy_layer_fixture(self, gfx="vulkan"):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory).resolve()
            steam = home / ".local/share/Steam"
            compatdata = steam / "steamapps/compatdata"
            compatdata.mkdir(parents=True)
            (steam / "steamapps/appmanifest_553850.acf").touch()
            (steam / "steamapps/libraryfolders.vdf").touch()
            conf = steam / "config/config.vdf"
            conf.parent.mkdir()
            local = steam / "userdata/1/config/localconfig.vdf"
            local.parent.mkdir(parents=True)
            data = home / ".local/state/HD2FXLauncher/graphics-mode-v1"
            data.mkdir(parents=True, mode=0o700)
            (data / "lock").touch()
            live, saved, parked, archive = [compatdata / "553850", *(data / name for name in
                                                 ("dx12-prefix", "dx11-prefix", "legacy-dx11-prefix"))]
            for prefix in (live, saved):
                (prefix / "pfx").mkdir(parents=True)
            (live / ".hd2fx-dx11").write_text("1\n")
            (live / "legacy-owned-data").write_text("old DX11")
            (saved / "original-owned-data").write_text("original Vulkan")
            tool = steam / "compatibilitytools.d" / MODULE["TOOL"]
            tool.mkdir(parents=True)
            (tool / ".hd2fx-dx11").write_text("1\n")
            (tool / "compatibilitytool.vdf").write_text(f'"{MODULE["TOOL"]}"')
            shadow = data / "fx-steam"
            (shadow / "compatibilitytools.d").mkdir(parents=True)
            (shadow / "compatibilitytools.d" / MODULE["TOOL"]).symlink_to(tool)
            (shadow / "steamapps/compatdata/553850").mkdir(parents=True)
            (shadow / "steamapps/compatdata/553850/pfx").symlink_to(live / "pfx")
            dropins = []
            for parent in MODULE["GFX_DROPINS"]:
                bound = home / ".config/systemd/user" / parent / "90-hd2fx-dxmt.conf"
                bound.parent.mkdir(parents=True)
                bound.write_text('[Service]\nEnvironment="STEAMAC_STEAM_ROOT=%h/.local/state/HD2FXLauncher/graphics-mode-v1/fx-steam"\n'
                    'Environment="STEAMAC_GFX_STATE=%h/.local/state/HD2FXLauncher/graphics-mode-v1/fx-driver-state"\n'
                    'Environment="STEAMAC_COMPAT_DEFAULT=/usr/bin/true"\n')
                dropins.append(bound)
            boot = "a" * 8 + "-1234-4657-a812-" + "b" * 12
            machine, old_scope, current_scope = "1" * 32, "2" * 64, "3" * 64
            baseline = {"name": MODULE["BASE"], "config": ""}
            old_mapping = {**baseline, "name": MODULE["TOOL"]}
            key, options, old_options = ("steam", "apps", "553850", "launchoptions"), "%command% --user", "%command% --user --use-d3d11"
            local.write_text(old_options)
            conf.write_text(json.dumps(old_mapping))
            record_path = data / "receipt.json"
            record = dict(machine=machine, library=str(steam), local=str(local), key=list(key), mapping=baseline,
                          launch=options, launch_dxmt=old_options, original_prefix=True, phase="armed", preserve_taa=True,
                          configuration_revision=1, configuration_scope=old_scope,
                          prefix_binding=hashlib.sha256(f'{old_scope}|{machine}|553850|{MODULE["TOOL"]}'.encode()).hexdigest())
            record_path.write_text(json.dumps(record))
            compat = {"mappings": lambda contents: {"553850": json.loads(contents)},
                      "set_mapping": lambda _, app_id, value: json.dumps(value),
                      "vdf_entries": lambda _: ({}, {})}
            title = {"vdf_entries": lambda contents: ({key: [contents]}, {}), "vdf_set": lambda _, path, value: value}
            read = Path.read_text
            responses = {"/proc/sys/kernel/random/boot_id": boot, "/proc/cmdline": "steamac.gfx=" + gfx,
                         "/etc/machine-id": machine}
            stopped, started = mock.Mock(), mock.Mock()

            def read_text(path, *args, **kwargs):
                return responses[str(path)] if str(path) in responses else read(path, *args, **kwargs)
            with mock.patch.object(Path, "home", return_value=home), mock.patch.object(Path, "read_text", read_text), \
                 mock.patch.dict(os.environ), mock.patch.dict(SCOPE, {
                     "layer_helpers": lambda: (compat, title, True),
                     "select_vdf": lambda *_: (local, key, local.read_text()), "stop_services": stopped,
                     "start_steam": started, "restore_audio": lambda _: "user_audio_preserved", "run": mock.Mock()}):
                call = lambda action, scope=current_scope: MODULE["main"](action, boot, 1, scope)
                yield call, record, record_path, conf, local, live, saved, parked, archive, dropins, stopped, started

    def test_legacy_clone_probe_and_explicit_retirement_do_not_reuse_legacy_prefix(self):
        with self.legacy_layer_fixture() as row:
            call, record, receipt, conf, local, live, saved, parked, archive, dropins, stopped, started = row
            # A previous safe JE selection already restored the baseline mapping.
            conf.write_text(json.dumps(record["mapping"]))
            before = receipt.read_bytes()
            self.assertEqual(call("legacy_layer_probe")["state"], "legacy_layer_owned")
            self.assertEqual(receipt.read_bytes(), before)
            stopped.assert_not_called()
            self.assertEqual(call("legacy_layer_recover")["state"], "legacy_layer_restored")
            self.assertEqual(call("legacy_layer_probe")["state"], "not_needed")
            self.assertEqual((live / "original-owned-data").read_text(), "original Vulkan")
            self.assertEqual((archive / "legacy-owned-data").read_text(), "old DX11")
            self.assertFalse(saved.exists() or parked.exists() or receipt.exists())
            self.assertTrue(all(not dropin.exists() for dropin in dropins))
            self.assertEqual(local.read_text(), record["launch"])
            self.assertEqual(json.loads(conf.read_text()), record["mapping"])
            stopped.assert_called_once()
            started.assert_called_once_with(nonblocking=True)

    def test_legacy_clone_does_not_touch_conflicting_mount_mapping_or_active_dxmt(self):
        with self.legacy_layer_fixture() as row:
            call, record, receipt, conf, local, live, saved, parked, archive, dropins, stopped, _ = row
            conf.write_text('{"name": "user-tool"}')
            before = receipt.read_bytes()
            with self.assertRaisesRegex(MODULE["Refused"], "dxmt_legacy_evidence_unverified"):
                call("legacy_layer_recover")
            self.assertEqual(receipt.read_bytes(), before)
            self.assertEqual(conf.read_text(), '{"name": "user-tool"}')
            stopped.assert_not_called()
        with self.legacy_layer_fixture("dxmt") as row:
            call, *_, stopped, _ = row
            self.assertEqual(call("legacy_layer_probe")["graphics"], "dxmt")
            with self.assertRaisesRegex(MODULE["Refused"], "dxmt_restore_requires_vulkan_boot"):
                call("legacy_layer_recover")
            stopped.assert_not_called()

    def test_legacy_clone_failed_restore_can_resume_only_same_new_bound_disk_scope(self):
        with self.legacy_layer_fixture() as row:
            call, record, receipt, conf, local, live, saved, parked, archive, dropins, _, _ = row
            write = MODULE["write"]
            def interrupt_at_first_mapping_write(path, content):
                if path == conf:
                    raise OSError("simulated interruption")
                write(path, content)
            with mock.patch.dict(SCOPE, {"write": interrupt_at_first_mapping_write}):
                with self.assertRaises(OSError):
                    call("legacy_layer_recover")
            self.assertTrue(parked.exists() and live.exists() and receipt.exists())
            self.assertEqual(call("legacy_layer_probe")["state"], "legacy_layer_retiring")
            with self.assertRaisesRegex(MODULE["Refused"], "dxmt_legacy_evidence_unverified"):
                call("legacy_layer_recover", "4" * 64)
            self.assertEqual(call("legacy_layer_recover")["state"], "legacy_layer_restored")
            self.assertTrue(archive.exists() and live.exists())

    def test_legacy_clone_missing_receipt_never_claims_stale_managed_state_is_clean(self):
        with self.legacy_layer_fixture() as row:
            call, _, receipt, _, _, _, _, _, _, _, stopped, _ = row
            receipt.unlink()
            with self.assertRaisesRegex(MODULE["Refused"], "dxmt_legacy_evidence_unverified"):
                call("legacy_layer_probe")
            with self.assertRaisesRegex(MODULE["Refused"], "dxmt_legacy_evidence_unverified"):
                call("legacy_layer_recover")
            stopped.assert_not_called()

    def test_dormant_unstamped_prefix_is_left_untouched_for_a_fresh_thin_layout(self):
        with self.legacy_layer_fixture() as row:
            call, record, receipt, conf, local, live, saved, parked, archive, dropins, stopped, _ = row
            live.rename(parked)
            saved.rename(live)
            conf.write_text(json.dumps(record["mapping"]))
            local.write_text(record["launch"])
            receipt.unlink()
            for dropin in dropins:
                dropin.unlink()
            original = (parked / "legacy-owned-data").read_bytes()
            self.assertEqual(call("legacy_layer_probe")["state"], "not_needed")
            thin = parked.parent / "dx11-prefix-thin"
            self.assertEqual(MODULE["parked_slot"](parked.parent, None, True), thin)
            self.assertEqual(MODULE["parked_slot"](parked.parent, {"managed_tool": MODULE["THIN_TOOL"],
                             "parked_slot": thin.name}, True), thin)
            self.assertEqual((parked / "legacy-owned-data").read_bytes(), original)
            self.assertFalse(thin.exists() or receipt.exists())
            self.assertFalse((parked / ".hd2fx-layout").exists())
            stopped.assert_not_called()
            # Dormancy is invalidated by any active managed mapping or an uncertain park.
            conf.write_text(json.dumps({"name": MODULE["TOOL"]}))
            with self.assertRaisesRegex(MODULE["Refused"], "dxmt_legacy_evidence_unverified"):
                call("legacy_layer_probe")
            conf.write_text(json.dumps(record["mapping"]))
            (parked / ".hd2fx-layout").symlink_to(local)
            with self.assertRaisesRegex(MODULE["Refused"], "dxmt_legacy_evidence_unverified"):
                call("legacy_layer_probe")
            stopped.assert_not_called()

    def test_proton_fx_rejects_signed_layer_mismatch_before_using_vendor_payload(self):
        with tempfile.TemporaryDirectory() as directory:
            payload = Path(directory).resolve()
            path = payload / "x86_64-unix/winemetal.so"
            path.parent.mkdir()
            old, current = b"old signed FX layer", b"current signed FX layer"
            path.write_bytes(current)
            key = str(path.relative_to(payload))
            actual = hashlib.sha256(current).hexdigest()
            verify = MODULE["verify_compatible_fx_layer"]
            self.assertIsNone(verify({"fx": {"dxmt_source_sha256": {key: actual}}}, payload))
            with self.assertRaisesRegex(MODULE["Refused"], "proton_fx_layer_mismatch"):
                verify({"fx": {"dxmt_source_sha256": {key: hashlib.sha256(old).hexdigest()}}}, payload)
            with self.assertRaisesRegex(MODULE["Refused"], "proton_fx_integrity"):
                verify({"fx": {"dxmt_source_sha256": {"../other.so": actual}}}, payload)
            self.assertEqual(path.read_bytes(), current)

    def test_unified_game_maps_require_dxgi_winemetal_and_selected_prefix(self):
        steam = Path("/home/test/.local/share/Steam")
        tool = steam / "compatibilitytools.d/proton-fx-compatible-reclaim/tool"
        active = Path("/home/test/verified/tool/files/lib/wine")
        prefix = steam / "steamapps/compatdata/553850-proton-fx-reclaim/pfx/drive_c/windows/system32"
        paths = {str(prefix / leaf) for leaf in ("d3d11.dll", "dxgi.dll", "winemetal.dll")}
        paths |= {str(active / "x86_64-unix" / leaf) for leaf in ("winemetal.so", "ntdll.so")}
        verify = MODULE["compatible_dxmt_modules"]
        self.assertTrue(verify(tool, active, paths))
        for path in paths:
            self.assertFalse(verify(tool, active, paths - {path}))
        self.assertFalse(verify(tool, active, paths | {"/other/dxgi.dll"}))
        self.assertFalse(verify(tool, active, paths | {str(prefix / "winemetal.dll") + " (deleted)"}))
        self.assertTrue(verify(tool, active, (paths - {str(prefix / "winemetal.dll")}) |
            {str(active / "x86_64-windows/winemetal.dll")}))
        contracts = MODULE["VERIFIED_FX_LAYER_CONTRACTS"]
        old, new = (contracts["0.3.3-beta." + x] for x in ["1", "2"])
        self.assertTrue(old["inventories"].isdisjoint(new["inventories"]))
        self.assertNotEqual(old["guest"], new["guest"])

    def test_fx114_maps_only_this_game_and_restores_custom_settings(self):
        game = MODULE["GAME"]
        parent = ("InstallConfigStore", "Software", "Valve", "Steam", "CompatToolMapping")

        def entries(text):
            return (json.loads(text), {}, {})

        def edit(text, parsed, removed, migrated, added):
            self.assertEqual(entries(text), parsed)
            self.assertFalse(added)
            data = parsed[0]
            for key in removed:
                del data[key]
            for key, value in migrated.items():
                data[key]["name"] = value
            return json.dumps(data)

        def write(text, path, value):
            self.assertEqual(path[:-1], (*parent, game))
            data = json.loads(text)
            if value is None:
                del data[game][path[-1]]
            else:
                data.setdefault(game, {})[path[-1]] = value
            return json.dumps(data)

        new = {"MAPPING": parent, "edit_mappings": edit,
               "mappings": lambda parsed: parsed[0], "vdf_entries": entries}
        title = {"vdf_set": write, "vdf_entries": entries}
        helpers = MODULE["mapping_helpers"]
        api = helpers(new, title)
        old = dict(new, set_mapping=mock.Mock())
        self.assertIs(helpers(old, title), old)
        source = {"0": {"name": "native"}, "123": {"name": "keep"}}
        before = {"name": MODULE["BASE"], "config": "custom", "priority": "311", "extra": "keep"}
        put = api["set_mapping"]
        value = put(json.dumps(source), game, before)
        changed = put(value, game, {**before, "name": MODULE["THIN_TOOL"]})
        chosen = put(changed, game, {"name": MODULE["COMPATIBLE"], "config": "", "priority": "250"})
        restored = put(chosen, game, before)
        self.assertEqual(api["mappings"](restored), {**source, game: before})
        self.assertEqual(api["mappings"](put(restored, game, None)), source)
        self.assertEqual(put(value, game, before), value)
        for unsafe in (None, {"extra": []}, {"name": "user", "child": {}}):
            with self.assertRaises(MODULE["Refused"]):
                api["mappings"](json.dumps({game: unsafe}))
        with self.assertRaises(MODULE["Refused"]):
            put(chosen, "0", before)
        with self.assertRaisesRegex(MODULE["Refused"], "steam_compatibility_changed"):
            helpers(dict(new, edit_mappings=lambda *unused: "{}"), title)["set_mapping"](value, game, None)
        with self.assertRaisesRegex(MODULE["Refused"], "fx_guest_helper_unavailable"):
            helpers(dict(new, edit_mappings=None), title)

    def test_fx114_is_accepted_only_as_complete_layer_with_intact_beta2(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            tool = root / "run-proton-fx"
            tool.write_bytes(b"tool")
            tool.chmod(0o755)
            version = "0.3.3-beta.2"
            pins = {tool.name: MODULE["sha"](tool)}
            receipt = dict(version=version, sha256=pins)
            digest = hashlib.sha256(json.dumps(pins, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
            contract = dict(MODULE["VERIFIED_FX_LAYER_CONTRACTS"][version], inventories={digest})
            files = MODULE["FX_114_LAYER"]["fx"]["dxmt_source_sha256"]
            self.assertEqual(len(files), 5)
            layer = root / "layer"
            for name in files:
                target = layer / name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(name.encode())
            fixture = {"fx": {"dxmt_source_sha256": {k: MODULE["sha"](layer / k) for k in files}}}
            gate = MODULE["verify_installed_proton_fx_layer"]
            with mock.patch.dict(MODULE["VERIFIED_FX_LAYER_CONTRACTS"], {version: contract}), \
                    mock.patch.dict(SCOPE, {"FX_114_LAYER": fixture}):
                self.assertTrue(gate(version, layer, root, receipt))
                for legacy in ("0.3.2", "0.3.3-beta.1"):
                    with self.assertRaisesRegex(MODULE["Refused"], "proton_fx_layer_mismatch"):
                        gate(legacy, layer, root, receipt)
                with self.assertRaisesRegex(MODULE["Refused"], "proton_fx_integrity"):
                    gate(version, layer, root, dict(receipt, sha256={}))
                target.write_bytes(b"mixed renderer")
                with self.assertRaisesRegex(MODULE["Refused"], "proton_fx_layer_mismatch"):
                    gate(version, layer, root, receipt)

    def test_beta_layer_gate_rejects_local_receipt_rewrite(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            path = root / "run-proton-fx"
            path.write_bytes(b"verified")
            path.chmod(0o755)
            layer = root / "layer"
            (layer / "x86_64-unix").mkdir(parents=True)
            (layer / "x86_64-unix/winemetal.so").write_bytes(b"verified")
            pins = {path.name: hashlib.sha256(path.read_bytes()).hexdigest()}
            receipt = dict(version="0.3.3-beta.1", sha256=pins)
            digest = hashlib.sha256(json.dumps(pins, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
            contract = dict(guest="a" * 64, inventories={digest}, fx=dict(dxmt_source_sha256={"x86_64-unix/winemetal.so": pins[path.name]}))
            gate = MODULE["verify_installed_proton_fx_layer"]
            with mock.patch.dict(MODULE["VERIFIED_FX_LAYER_CONTRACTS"], {receipt["version"]: contract}):
                self.assertTrue(gate(receipt["version"], layer, root, receipt))
                # A retained Beta.1 installation may run on the complete
                # alternate sealed layer, never a mix or an altered tool.
                alternate = b"new sealed source"
                alt_path = layer / "x86_64-unix/winemetal.so"
                alt_path.write_bytes(alternate)
                other = layer / "x86_64-unix/other.so"
                expected = {"x86_64-unix/winemetal.so": hashlib.sha256(alternate).hexdigest(),
                            "x86_64-unix/other.so": hashlib.sha256(alternate).hexdigest()}
                with mock.patch.dict(MODULE["VERIFIED_FX_LAYER_CONTRACTS"],
                                     {"0.3.2": dict(fx=dict(dxmt_source_sha256=expected))}):
                    other.write_bytes(b"mixed")
                    with self.assertRaisesRegex(MODULE["Refused"], "proton_fx_layer_mismatch"):
                        gate(receipt["version"], layer, root, receipt)
                    other.write_bytes(alternate)
                    self.assertTrue(gate(receipt["version"], layer, root, receipt))
                    with self.assertRaisesRegex(MODULE["Refused"], "proton_fx_integrity"):
                        gate(receipt["version"], layer, root, dict(receipt, sha256={}))
                alt_path.write_bytes(b"verified")
                record = root / ".proton-fx-compatible.json"
                record.write_text(json.dumps(receipt))
                variant = MODULE["compatible_variant"](root / "tool")
                self.assertIn(hashlib.sha256(record.read_bytes()).hexdigest() + "-", str(variant))
                self.assertTrue(str(variant).endswith("/tool/files/lib/wine"))
                path.write_bytes(b"corrupt")
                with self.assertRaisesRegex(MODULE["Refused"], "proton_fx_integrity"):
                    gate(receipt["version"], layer, root, receipt)
                pins[path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
                record.write_text(json.dumps(receipt))
                self.assertIsNone(MODULE["compatible_variant"](root / "tool"))
                with self.assertRaisesRegex(MODULE["Refused"], "proton_fx_integrity"):
                    gate(receipt["version"], layer, root, receipt)

    def test_installed_proton_fx_layer_gate_uses_pinned_release_contract_without_writes(self):
        with tempfile.TemporaryDirectory() as directory:
            payload = Path(directory).resolve()
            gate = MODULE["verify_installed_proton_fx_layer"]
            manifest = MODULE["VERIFIED_FX_LAYER_CONTRACTS"]["0.3.2"]
            expected = manifest["fx"]["dxmt_source_sha256"]
            self.assertEqual(expected["x86_64-windows/dxgi.dll"],
                             "3f203e56806e4fceb7228fb145727efac280d093bed0134a707899e965ccd7c5")
            with mock.patch.dict(MODULE["VERIFIED_FX_LAYER_CONTRACTS"], {"1.0.0": {"fx": {
                    "dxmt_source_sha256": {"x86_64-unix/winemetal.so": hashlib.sha256(b"verified").hexdigest()}
                }}}):
                path = payload / "x86_64-unix/winemetal.so"
                path.parent.mkdir()
                path.write_bytes(b"verified")
                self.assertTrue(gate("1.0.0", payload))
                path.write_bytes(b"wrong")
                with self.assertRaisesRegex(MODULE["Refused"], "proton_fx_layer_mismatch"):
                    gate("1.0.0", payload)
                self.assertEqual(path.read_bytes(), b"wrong")
                self.assertFalse(gate("8.7.6", payload))  # Not evidence of compatibility.

    def test_je_name_revision_preserves_registration_structure_and_refuses_foreign(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory).resolve()
            steam = home / "Steam"
            a = steam / "compatibilitytools.d" / MODULE["THIN_TOOL"]
            b = steam / "compatibilitytools.d" / MODULE["TOOL"]
            for root, marker, old in [(a, ".hd2fx-thin-je", "Proton-JE 11.0 (DXMT)"),
                                      (b, ".hd2fx-dx11", MODULE["TOOL"])]:
                root.mkdir(parents=True)
                (root / marker).write_text("1\n")
                (root / "compatibilitytool.vdf").write_text(json.dumps({
                    "compatibilitytools": {"compat_tools": {root.name: {
                        "display_name": old, "install_path": "tool" if root == a else ".",
                    }}}}))
            def parse(src):
                return ({("compatibilitytools", "compat_tools", name, k): (v, 0, 0)
                         for name, settings in json.loads(src)["compatibilitytools"]["compat_tools"].items()
                         for k, v in settings.items()}, None)
            def changed(src, key, value):
                data = json.loads(src)
                data[key[0]][key[1]][key[2]][key[3]] = value
                return json.dumps(data)
            metadata = {"vdf_entries": parse, "vdf_set": changed}
            probe = MODULE["managed_je_metadata"]
            with mock.patch.dict(probe.__globals__, {"ensure_idle": mock.Mock()}):
                self.assertEqual(len(probe(steam, home, metadata, apply=False)["pending"]), 2)
                self.assertEqual(probe(steam, home, metadata, apply=True)["changed"], 2)
                self.assertEqual(probe(steam, home, metadata, apply=True)["changed"], 0)
                self.assertIn("Proton-JE DXMT v1.0.0", (a / "compatibilitytool.vdf").read_text())
                self.assertIn("Proton-JE DXMT Legacy v1.0.0", (b / "compatibilitytool.vdf").read_text())
                first = a / "compatibilitytool.vdf"
                first.write_text(first.read_text().replace("Proton-JE DXMT v1.0.0", "Proton-JE 11.0 (DXMT)"))
                unchanged = first.read_bytes()
                racing = mock.Mock(side_effect=[None, MODULE["Refused"]("steam_settings_changed")])
                with self.assertRaisesRegex(MODULE["Refused"], "steam_settings_changed"):
                    probe(steam, home, metadata, apply=True, verify_mapping=racing)
                self.assertEqual(first.read_bytes(), unchanged)
                (a / ".hd2fx-thin-je").unlink()
                self.assertIn(MODULE["THIN_TOOL"], probe(steam, home, metadata, apply=True)["unverified"])

    def test_stock_je_dx12_selection_changes_only_managed_alias_and_preserves_mapping_fields(self):
        stock = MODULE["stock_je_mapping"]
        for alias in (MODULE["TOOL"], MODULE["THIN_TOOL"], MODULE["BASE"]):
            self.assertEqual(stock({"name": alias, "config": "custom", "priority": "251"}),
                             {"name": MODULE["BASE"], "config": "custom", "priority": "251"})
        self.assertEqual(stock(None)["name"], MODULE["BASE"])
        with self.assertRaisesRegex(MODULE["Refused"], "steam_compatibility_changed"):
            stock({"name": "owner-custom"})
        with self.assertRaisesRegex(MODULE["Refused"], "steam_compatibility_changed"):
            stock({"name": MODULE["COMPATIBLE"]})

    def test_thin_dxmt_detects_only_publisher_reconciliation_shape(self):
        with tempfile.TemporaryDirectory() as directory:
            helper = Path(directory) / "steam-gfx-path"
            helper.write_text('reconcile() { :; }\nreconcile\nif [[ $mode == dxmt ]]; then\n'
                              '    "${STEAMAC_DXMT_TOOL:-$(dirname "$0")/steam-dxmt-tool}" || log deferred\nfi\n')
            self.assertTrue(MODULE["thin_dxmt_reconciliation"](helper))
            helper.write_text('# existing legacy path\npatch_protons\n')
            self.assertFalse(MODULE["thin_dxmt_reconciliation"](helper))

    def test_thin_scope_creates_its_own_empty_steam_tree(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory).resolve()
            shadow = home / "new-managed-graphics-data" / "fx-steam-thin"
            MODULE["prepare_graphics_scope"](shadow, home)
            MODULE["prepare_graphics_scope"](shadow, home)
            self.assertTrue((shadow / "steamapps/common").is_dir())
            self.assertEqual(list((shadow / "steamapps/common").iterdir()), [])

    def test_signed_layer_contract_builds_isolated_je_tool(self):
        # Opt-in exact publisher source supplied offline; don't download in
        # normal fixture runs or vendor another copy of the helper.
        helper_path = os.environ.get("HD2_FX_DXMT_HELPER") or os.environ.get("HD2_FX101_DXMT_HELPER")
        if not helper_path:
            self.skipTest("exact publisher DXMT helper not supplied")
        helper = Path(helper_path).resolve()
        self.assertIn(hashlib.sha256(helper.read_bytes()).hexdigest(), {
            "bd6272d7fed03f009b191a9dde41413d65f682a1e6aecb25881275afd06553ec",
            "68e62ccd239bba3d6fe47500ad080f0816231a753f085dfc2e6e30f56053db64",
        })
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory).resolve()
            steam = home / "steam"
            base = steam / "compatibilitytools.d" / MODULE["BASE"]
            destination = base.parent / MODULE["THIN_TOOL"]
            inputs = {
                "proton": b"#!/usr/bin/env python3\nCURRENT_PREFIX_VERSION=\"11.0-100\"\ng_proton = Proton(os.path.dirname(sys.argv[0]))\n",
                "toolmanifest.vdf": b'{"commandline" "/proton %verb%" "require_tool_appid" "4183110"}',
                "version": b"JE",
                MODULE["NTDLL"]: b"JE PE ntdll",
                "files/lib/wine/x86_64-unix/ntdll.so": b"JE UNIX ntdll",
                "files/lib/wine/dxvk/x86_64-windows/d3d11.dll": b"stock DXVK",
                "files/share/default_pfx/system.reg": b"private prefix template",
            }
            for name, blob in inputs.items():
                file = base / name
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_bytes(blob)
            payload = home / "signed-dxmt"
            (payload / "x86_64-windows").mkdir(parents=True)
            (payload / "x86_64-unix").mkdir()
            pe = b"MZ" + bytes(58) + struct.pack("<I", 80) + b"Wine builtin DLL" + b"PE\0\0" + struct.pack("<H", 0x8664)
            for name in ("d3d11", "dxgi", "d3d10core", "winemetal"):
                (payload / "x86_64-windows" / (name + ".dll")).write_bytes(pe)
            elf = b"\x7fELF\x02\x01" + bytes(12) + struct.pack("<H", 62)
            (payload / "x86_64-unix/winemetal.so").write_bytes(elf)
            digests = {name: hashlib.sha256(inputs[name]).hexdigest() for name in MODULE["THIN_JE_INPUTS"]}
            with mock.patch.dict(SCOPE, {"NTDLL_HASH": hashlib.sha256(inputs[MODULE["NTDLL"]]).hexdigest(),
                                         "THIN_JE_INPUTS": digests}), mock.patch.object(Path, "home", return_value=home):
                builder = MODULE["thin_je_builder"](helper, steam)
                self.assertTrue(MODULE["prepare_thin_je"](builder, payload, destination))
                self.assertTrue(MODULE["thin_je_ready"](builder, payload, destination))
                self.assertFalse(MODULE["prepare_thin_je"](builder, payload, destination))
                tool = destination / "tool"
                for name, original in inputs.items():
                    self.assertEqual((base / name).read_bytes(), original)
                self.assertEqual((tool / "proton").resolve(), base / "proton")
                self.assertFalse((tool / "files/share/default_pfx").is_symlink())
                self.assertIn(b'"/run %verb%"', (tool / "toolmanifest.vdf").read_bytes())
                self.assertIn(b'"4183110"', (tool / "toolmanifest.vdf").read_bytes())
                (tool / "files/lib/wine/dxvk/x86_64-windows/dxgi.dll").write_bytes(b"damaged")
                self.assertFalse(MODULE["thin_je_ready"](builder, payload, destination))
                self.assertTrue(MODULE["prepare_thin_je"](builder, payload, destination))

    def test_private_compatible_installer_preserves_executable_entry(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory).resolve()
            inbox = home / ".local/state/proton-fx/launcher-inbox"
            installer = inbox / "installer"
            installer.mkdir(parents=True)
            inbox.chmod(0o700)
            (inbox / "rf-fex").mkdir()
            (inbox / "proton-je-11.0-20261014-3.tar.xz").touch()
            source = installer / "run-proton-fx"
            source.write_text("#!/bin/sh\n")
            source.chmod(0o600)
            hashes = {source.name: MODULE["sha"](source)}

            def install(command, *, cwd, **options):
                staged = cwd / source.name
                self.assertEqual(staged.stat().st_mode & 0o777, 0o755)
                self.assertEqual(staged.read_bytes(), source.read_bytes())
                return mock.Mock(returncode=0)

            with mock.patch.object(Path, "home", return_value=home), \
                 mock.patch.dict(SCOPE, {"COMPATIBLE_INSTALLER": hashes}), \
                 mock.patch.object(MODULE["subprocess"], "run", side_effect=install):
                MODULE["install_compatible"](home / "test-steam")

    def compatible_fixture(self, directory):
        home = Path(directory).resolve()
        steam = home / "steam"
        name = "proton-fx-compatible-reclaim"
        root = steam / "compatibilitytools.d" / name
        files = ("tool/files/lib/wine/x86_64-unix/ntdll.so", "run-proton-fx",
                 "toolmanifest.vdf", "compatibilitytool.vdf", "tool/proton",
                 "tool/files/bin/wineserver", "rf-fex/emulator.json", "rf-fex/usr/bin/FEX")
        for relative in files:
            file = root / relative
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text(f'"{name}"')
            file.chmod(0o755)
        hashes = {relative: MODULE["sha"](root / relative) for relative in files}
        (root / ".proton-fx-compatible.json").write_text(json.dumps(
            {"schema": 2, "tool": name, "sha256": hashes, "version": "0.3.1"}))
        conf = steam / "config.vdf"
        conf.touch()
        runtime = steam / "steamapps/common/SteamLinuxRuntime_4/_v2-entry-point"
        runtime.parent.mkdir(parents=True)
        runtime.touch()
        runtime.chmod(0o755)
        def mapping(contents):
            return {"553850": json.loads(contents)} if contents else {}
        def set_mapping(contents, app_id, value):
            self.assertEqual(app_id, "553850")
            return json.dumps(value) if value else ""
        return home, steam, conf, {"mappings": mapping, "set_mapping": set_mapping}, name, hashes

    def test_renderer_observation_does_not_rehash_the_installed_runtime(self):
        with tempfile.TemporaryDirectory() as directory:
            home, steam, conf, compat, name, hashes = self.compatible_fixture(directory)
            conf.write_text(json.dumps({"name": name}))
            clock = mock.Mock(monotonic=mock.Mock(side_effect=[0, 1]))
            sha = mock.Mock(wraps=MODULE["sha"])
            with mock.patch.object(Path, "home", return_value=home), \
                 mock.patch.dict(SCOPE, {"sha": sha, "time": clock}):
                MODULE["compatible_action"]("fx_runtime_observe", steam, conf, compat, "boot", "machine")
                sha.assert_not_called()
                MODULE["compatible_action"]("fx_verify", steam, conf, compat, "boot", "machine")
                self.assertEqual(sha.call_count, len(hashes))

    def test_compatible_payload_reuses_only_files_with_the_same_identity(self):
        with tempfile.TemporaryDirectory() as directory:
            home, steam, conf, compat, name, hashes = self.compatible_fixture(directory)
            conf.write_text(json.dumps({"name": name}))
            with mock.patch.object(Path, "home", return_value=home):
                verify = MODULE["compatible_action"]
                result = verify("fx_verify", steam, conf, compat, "boot", "machine")
                self.assertEqual(result["payload_files_hashed"], len(hashes))
                prior = json.loads(json.dumps(result["verified_payload"]))
                reused = verify("fx_verify", steam, conf, compat, "boot", "machine", prior)
                self.assertEqual(reused["payload_files_reused"], len(hashes))
                changed = steam / "compatibilitytools.d" / name / "tool/proton"
                unchanged_bytes = changed.read_bytes()
                changed.unlink()
                changed.write_bytes(unchanged_bytes)
                changed.chmod(0o755)
                partial = verify("fx_verify", steam, conf, compat, "boot", "machine", prior)
                self.assertEqual(partial["payload_files_hashed"], 1)
                changed.write_bytes(b"unverified")
                with self.assertRaisesRegex(MODULE["Refused"], "proton_fx_integrity"):
                    verify("fx_verify", steam, conf, compat, "boot", "machine", prior)

    def test_fx_110_uses_steam_unit_and_does_not_stop_missing_gfx_unit(self):
        for state, units in (("not-found", ("steam.service",)),
                             ("loaded", ("steamac-gfx-path.service", "steam.service"))):
            with self.subTest(state=state):
                shell = mock.Mock(side_effect=["loaded\n", state + "\n", "", ""])
                idle = mock.Mock()
                with mock.patch.dict(SCOPE, {"run": shell, "ensure_idle": idle}):
                    MODULE["stop_services"]()
                self.assertEqual(shell.call_args_list[2],
                                 mock.call("systemctl", "--user", "stop", *units, reason="steam_service_stop_failed"))
                self.assertEqual(shell.call_args_list[-1].args[0], "pgrep")
                self.assertEqual(idle.call_count, 2)

    def test_invalid_unit_probe_and_surviving_steam_process_fail_closed(self):
        for responses, reason in ((["not-found"], "steam_service_unavailable"),
                                  (["loaded", ""], "steam_gfx_service_unverified"),
                                  (["loaded", "not-found", "", "123\n"], "steam_stop_unverified")):
            with self.subTest(reason=reason):
                shell = mock.Mock(side_effect=responses)
                with mock.patch.dict(SCOPE, {"run": shell, "ensure_idle": mock.Mock()}):
                    with self.assertRaisesRegex(MODULE["Refused"], reason):
                        MODULE["stop_services"]()
                self.assertEqual(shell.call_count, len(responses))

    def test_failed_steam_start_rolls_back_mapping(self):
        with tempfile.TemporaryDirectory() as directory:
            home, steam, conf, compat, _, _ = self.compatible_fixture(directory)
            prior = {"name": MODULE["BASE"], "config": "kept", "priority": "120"}
            conf.write_text(json.dumps(prior))
            steam_start = mock.Mock(side_effect=[MODULE["Refused"]("steam_service_start_failed"), ""])
            with mock.patch.object(Path, "home", return_value=home), mock.patch.dict(SCOPE, {
                    "ensure_idle": mock.Mock(), "stop_services": mock.Mock(), "run": steam_start}):
                with self.assertRaisesRegex(MODULE["Refused"], "restored:steam_service_start_failed"):
                    MODULE["compatible_action"]("fx_select", steam, conf, compat, "boot", "machine")
            self.assertEqual(json.loads(conf.read_text()), prior)
            self.assertEqual(steam_start.call_count, 2)

    def test_two_round_trips_restore_exact_je_mapping_and_preserve_prefixes(self):
        with tempfile.TemporaryDirectory() as directory:
            home, steam, conf, compat, name, _ = self.compatible_fixture(directory)
            base = MODULE["BASE"]
            registration = steam / "compatibilitytools.d" / base / "compatibilitytool.vdf"
            registration.parent.mkdir(parents=True)
            registration.write_text(f'"{base}"')
            prior = {"name": base, "config": "kept", "priority": "120"}
            conf.write_text(json.dumps(prior))
            prefixes = [steam / "steamapps/compatdata" / item for item in ("553850", "553850-proton-fx-reclaim")]
            for prefix in prefixes:
                prefix.mkdir(parents=True)
            identities = [path.stat().st_ino for path in prefixes]
            with mock.patch.object(Path, "home", return_value=home), mock.patch.dict(SCOPE, {
                     "ensure_idle": mock.Mock(), "stop_services": mock.Mock(), "run": mock.Mock(),
                     "install_compatible": mock.Mock(side_effect=AssertionError("unexpected installation"))}):
                for number in range(2):
                    boot = str(number)
                    MODULE["compatible_action"]("fx_select", steam, conf, compat, boot, "machine")
                    self.assertEqual(json.loads(conf.read_text())["name"], name)
                    MODULE["compatible_action"]("je_select", steam, conf, compat, boot, "machine")
                    self.assertEqual(json.loads(conf.read_text()), prior)
                    self.assertEqual([path.stat().st_ino for path in prefixes], identities)

                conf.write_text(json.dumps({"name": name}))
                with mock.patch.dict(SCOPE, {"ensure_idle": mock.Mock(side_effect=MODULE["Refused"]("game_running"))}):
                    with self.assertRaisesRegex(MODULE["Refused"], "game_running"):
                        MODULE["compatible_action"]("je_select", steam, conf, compat, "boot", "machine")
                self.assertEqual(json.loads(conf.read_text())["name"], name)

    def test_managed_proxy_migration(self):
        token = " https_proxy=http://192.168.127.254:7890"
        legacy = ("VKD3D_CONFIG=single_queue" + token +
                  " FEX_NEEDSSECCOMP=1 FEX_DISKCACHE=0 WINEDEBUG=-all PROTON_USE_XALIA=0"
                  " PROTON_LOG=1 PROTON_LOG_DIR=/tmp taskset -c $(cat /sys/devices/system/cpu/online) %command%")
        options = legacy + ' --sample "keep spacing"'
        migrate = MODULE["migrate_legacy_proxy"]
        self.assertEqual(migrate(options), options.replace(token, '', 1))
        self.assertEqual(migrate(migrate(options)), migrate(options))
        self.assertEqual(migrate(token.strip() + " %command%"), token.strip() + " %command%")

    def test_managed_prefix_parks_and_retargets_foreign_builtin_links(self):
        with tempfile.TemporaryDirectory() as root:
            fixture = Path(root).resolve()
            live = fixture / "compatdata/553850"
            windows = live / "pfx/drive_c/windows/system32"
            windows.mkdir(parents=True)
            storage = fixture / "rollback"
            storage.mkdir()
            stable = fixture / "stable/files/lib/wine/x86_64-windows"
            stable.mkdir(parents=True)
            active = fixture / "managed/files/lib/wine/x86_64-windows"
            active.mkdir(parents=True)
            (stable / "common.dll").write_text("stable")
            (stable / "legacy.dll").write_text("legacy")
            (active / "common.dll").write_text("managed")
            (windows / "common.dll").symlink_to(stable / "common.dll")
            (windows / "legacy.dll").symlink_to(stable / "legacy.dll")
            (windows / "personal.dll").write_text("user file")
            tool = fixture / "managed"
            links = MODULE["foreign_prefix_links"](live, tool)
            self.assertEqual(set(links), {windows / "common.dll", windows / "legacy.dll"})
            MODULE["park_foreign_links"](live, links, storage, tool)
            self.assertEqual((windows / "common.dll").resolve(), active / "common.dll")
            self.assertFalse((windows / "legacy.dll").is_symlink())
            parked = list(storage.glob("prefix-links-*/pfx/drive_c/windows/system32/*.dll"))
            self.assertEqual({path.name: path.readlink() for path in parked},
                             {name: stable / name for name in ("common.dll", "legacy.dll")})
            self.assertEqual(MODULE["foreign_prefix_links"](live, tool), [])
            self.assertEqual((stable / "common.dll").read_text(), "stable")
            self.assertEqual((windows / "personal.dll").read_text(), "user file")

    def test_configuration_receipt_requires_revision_scope_and_completion(self):
        status = MODULE["configuration_status"]
        receipt = {"configuration_revision": 1, "configuration_scope": "original"}
        self.assertFalse(status({}, 1, "original"))
        self.assertFalse(status(receipt, 2, "original"))
        self.assertFalse(status(receipt, 1, "clone"))
        self.assertTrue(status(receipt, 1, "original"))
        pending = {**receipt, "configuration_pending": {"scope": "original", "revision": 1}}
        self.assertFalse(status(pending, 1, "original"))
        with self.assertRaisesRegex(MODULE["Refused"], "graphics_recovery_required"):
            status(pending, 1, "clone")
        with self.assertRaisesRegex(MODULE["Refused"], "newer_graphics_configuration"):
            status({"configuration_revision": 2}, 1, "original")

    def test_je_dx11_migration_failed_steam_restart_preserves_user_tool_and_can_retry(self):
        with self.legacy_layer_fixture("dxmt") as row:
            call, record, receipt, conf, local, live, saved, parked, _, _, stopped, started = row
            # Exercise the real migration worker on an existing thin-layout receipt
            # with a user-selected compatibility tool. Only service calls are faulted.
            record.update(managed_tool=MODULE["THIN_TOOL"], configuration_scope="3" * 64)
            receipt.write_text(json.dumps(record))
            mapping = {"name": "user-tool", "config": "keep", "priority": "120"}
            conf.write_text(json.dumps(mapping))
            before = b'%command% --user "keep spacing"'
            local.write_bytes(before)
            prefix_ids = [path.stat().st_ino for path in (live, saved)]
            def observe_restart(**_):
                if started.call_count == 1:
                    self.assertTrue(MODULE["has_dx11_argument"](local.read_text()))
                    raise MODULE["Refused"]("steam_service_start_failed")
                if started.call_count == 2:
                    self.assertEqual(local.read_bytes(), before)

            started.side_effect = observe_restart
            # Retain each real handle so GC cannot hide a leaked transaction lock.
            fcntl = SCOPE["fcntl"]
            with mock.patch.dict(SCOPE, {"ensure_idle": mock.Mock()}), \
                 mock.patch.object(fcntl, "flock", wraps=fcntl.flock) as lock:
                with self.assertRaisesRegex(MODULE["Refused"], "steam_service_start_failed"):
                    call("migrate")
                self.assertTrue(lock.call_args.args[0].closed, "rollback must release the lock before retry")
                self.assertEqual(local.read_bytes(), before)
                self.assertEqual(json.loads(conf.read_text()), mapping)
                self.assertEqual([path.stat().st_ino for path in (live, saved)], prefix_ids)
                self.assertFalse(parked.exists())
                self.assertIn("configuration_pending", json.loads(receipt.read_text()))
                stopped.assert_called_once()
                self.assertEqual(started.call_count, 2)

                lock.reset_mock()
                result = call("migrate")
                self.assertTrue(lock.call_args.args[0].closed, "success must release the lock")
                self.assertEqual(result["state"], "configured")
                self.assertEqual(result["tool"], mapping["name"])
                self.assertTrue(MODULE["has_dx11_argument"](local.read_text()))
                self.assertIn('"keep spacing"', local.read_text())
                self.assertEqual(json.loads(conf.read_text()), mapping)
                self.assertEqual([path.stat().st_ino for path in (live, saved)], prefix_ids)
                self.assertNotIn("configuration_pending", json.loads(receipt.read_text()))

    def test_duplex_rollback_is_scoped_to_observed_profile(self):
        before = {"card": "virtio", "before": "output:stereo-fallback", "after": MODULE["DUPLEX_PROFILE"]}
        active = before["after"]
        changes = []
        original = SCOPE["run"], SCOPE["audio_card"], SCOPE["duplex_audio"]
        try:
            def apply(*args):
                nonlocal active
                changes.append(args)
                active = args[-1]
            SCOPE["run"] = apply
            SCOPE["audio_card"] = lambda: ("virtio", active)
            SCOPE["duplex_audio"] = lambda: ("virtio", active, before["after"], True)
            MODULE["recover_duplex_audio"](before)
            MODULE["recover_duplex_audio"](before)
            self.assertEqual(changes, [("pactl", "set-card-profile", "virtio", before["before"])])
            active = "new-user-profile"
            with self.assertRaisesRegex(MODULE["Refused"], "audio_changed_during_migration"):
                MODULE["recover_duplex_audio"](before)
            self.assertEqual(active, "new-user-profile")
        finally:
            SCOPE["run"], SCOPE["audio_card"], SCOPE["duplex_audio"] = original

    def test_launch_options_preserve_the_command(self):
        original = 'FEX_DISKCACHE=0 PROTON_LOG_DIR="/path with space" %command%'
        self.assertEqual(MODULE["dx11_options"](original), original + " --use-d3d11")
        for invalid in ("--use-d3d11 %command%", "%command% | tee log", "prefix%command%"):
            with self.assertRaises(MODULE["Refused"]):
                MODULE["dx11_options"](invalid)

    def test_dx11_rearm_preserves_later_user_options(self):
        custom = 'PROTON_LOG=1 %command% --use-d3d11 --custom "two words"'
        self.assertTrue(MODULE["has_dx11_argument"](custom))
        self.assertFalse(MODULE["has_dx11_argument"](custom.replace(" --use-d3d11", "")))
        with self.assertRaisesRegex(MODULE["Refused"], "steam_settings_changed"):
            MODULE["has_dx11_argument"](custom + " --use-d3d11")

    def test_overwritten_prefix_dll_is_repaired_once_with_verified_native_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            payload = root / "payload"
            tool = root / "tool"
            prefix = root / "prefix"
            foreign = root / "original-proton"
            builtin = b"a" * 64 + b"Wine builtin DLL" + b"b" * 32
            native = builtin[:64] + bytes(16) + builtin[80:]
            payload.write_bytes(builtin)
            tool.write_bytes(b"wrong tool")
            foreign.write_bytes(b"stock DLL")
            prefix.symlink_to(foreign)
            restore = MODULE["restore_dxmt_d3d11"]
            with self.assertRaisesRegex(MODULE["Refused"], "dxmt_injection_unverified"):
                restore(tool, prefix, payload)
            self.assertTrue(prefix.is_symlink())
            tool.write_bytes(native)
            restore(tool, prefix, payload)
            self.assertFalse(prefix.is_symlink())
            self.assertEqual(prefix.read_bytes(), native)
            identity = prefix.stat().st_ino
            restore(tool, prefix, payload)
            self.assertEqual(prefix.stat().st_ino, identity)
            self.assertEqual(foreign.read_bytes(), b"stock DLL")

    def test_select_vdf_accepts_optional_upstream_block_key_offsets(self):
        with tempfile.TemporaryDirectory() as tmp:
            steam = Path(tmp)
            path = steam / "userdata/fixture/config/localconfig.vdf"
            path.parent.mkdir(parents=True)
            path.write_text("fixture")
            block = ("steam", "apps", "553850")
            key = (*block, "launchoptions")
            parsed = ({key: ("%command%", 3, 12, 23)}, {block: 24})
            for inputs in (parsed, (*parsed, {block: 2})):
                self.assertEqual(MODULE["select_vdf"](steam, lambda _: inputs), (path, key, "%command%"))

    def test_taa_edit_is_scoped(self):
        original = ("resolution = [1920 1080]\r\nrender_settings = {\r\n\tupscaling_method = 2\r\n"
                    "\trender_resolution_factor_index = 3\r\n}\r\nv_sync = false\r\n")
        updated = MODULE["edit_taa"](original, "0")
        self.assertEqual(updated, original.replace("method = 2", "method = 0"))
        self.assertEqual(MODULE["edit_taa"](updated, "2"), original)
        for invalid in ("", original + "upscaling_method = 1\n"):
            with self.assertRaises(MODULE["Refused"]):
                MODULE["edit_taa"](invalid, "0")

    def test_restore_preserves_new_steam_options(self):
        original = "FEX_DISKCACHE=0 %command% --custom"
        dx11 = MODULE["dx11_options"](original)
        record = {"launch": original, "launch_dxmt": dx11}
        self.assertEqual(MODULE["restore_options"](dx11, record), original)
        self.assertEqual(MODULE["restore_options"](dx11 + ' --new "two words"', record),
                         original + ' --new "two words"')
        with self.assertRaises(MODULE["Refused"]):
            MODULE["restore_options"]("--use-d3d11 %command% --custom", record)

    def test_config_transfer_retries_after_rename_and_retains_both_versions(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            source, target, receipt = [root / name for name in ("current", "parked", "receipt")]
            source.write_text("latest settings")
            target.write_text("previous settings")
            before = [MODULE["sha"](path) for path in (source, target)]
            staging = root / "staging"
            # Simulate the state after the atomic exchange and before receipt completion.
            source.rename(staging)
            target.rename(source)
            staging.rename(target)
            record = {"settings_dx12": before}
            MODULE["carry_settings"](source, target, receipt, record, "dx12")
            self.assertEqual(record["settings_dx12"], "complete")
            self.assertEqual((target.read_text(), source.read_text()), ("latest settings", "previous settings"))
            target.write_text("changed after completion")
            MODULE["carry_settings"](source, target, receipt, record, "dx12")
            self.assertEqual(target.read_text(), "changed after completion")

    def test_config_handoff_to_empty_prefix_and_conflict(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            source, target, receipt = [root / name for name in ("current", "parked", "receipt")]
            source.write_text("latest")
            MODULE["carry_settings"](source, target, receipt, {}, "dx11")
            self.assertFalse(source.exists())
            self.assertEqual(target.read_text(), "latest")
            source.write_text("edited")
            with self.assertRaises(MODULE["Refused"]):
                MODULE["carry_settings"](source, target, receipt, {"settings_dx12": ["unknown", None]}, "dx12")
            self.assertEqual((source.read_text(), target.read_text()), ("edited", "latest"))

    def test_only_default_virtio_output_is_selected(self):
        selected = {"name": "pci-virtio-card", "active_profile": "duplex", "profiles": {
            "output:real-time": {"sinks": 1, "sources": 0, "available": True},
            "output:unavailable": {"sinks": 1, "sources": 0, "available": False},
            "duplex": {"sinks": 1, "sources": 1, "available": True},
        }}
        cards = [selected, {**selected, "name": "unrelated"}]
        sinks = [{"name": "headphones", "monitor_source": "monitor", "properties": {
            "device.name": selected["name"]
        }}]
        sources = [{"name": "monitor", "mute": False}]
        original = SCOPE["run"]
        try:
            def response(*args, **_kwargs):
                return "headphones" if args[-1] == "get-default-sink" else json.dumps({
                    "sinks": sinks, "cards": cards, "sources": sources
                }[args[-1]])
            SCOPE["run"] = response
            self.assertEqual(MODULE["audio_card"](), ("pci-virtio-card", "duplex", "output:real-time", "monitor", False))
            sinks[0]["properties"]["device.name"] = "unrelated"
            with self.assertRaises(MODULE["Refused"]):
                MODULE["audio_card"]()
        finally:
            SCOPE["run"] = original

    def test_atomic_file_writer_refuses_symlink(self):
        with tempfile.TemporaryDirectory() as tmp:
            real = Path(tmp) / "real"
            real.write_text("original")
            alias = real.with_name("alias")
            alias.symlink_to(real)
            with self.assertRaises(MODULE["Refused"]):
                MODULE["write"](alias, "changed")
            self.assertEqual(real.read_text(), "original")
            MODULE["write"](real, "safe")
            self.assertEqual(real.read_text(), "safe")

    def test_legacy_audio_is_restored_without_muting_hardware_capture(self):
        record = {"card": "virtio", "audio": "duplex", "output": "output:stereo",
                  "monitor": "analog.monitor", "monitor_mute": False}
        profile, muted = "output:stereo", True
        commands = []
        original = SCOPE["run"], SCOPE["audio_card"]
        try:
            def apply(*args):
                nonlocal profile, muted
                commands.append(args)
                if args[1] == "set-card-profile":
                    profile = args[-1]
                elif args[1] == "set-source-mute":
                    muted = args[-1] == "1"

            SCOPE["run"] = apply
            SCOPE["audio_card"] = lambda: ("virtio", profile, "output:stereo", "analog.monitor", muted)
            self.assertEqual(MODULE["restore_audio"](record), "restored")
            self.assertEqual(MODULE["restore_audio"](record), "restored")
            self.assertEqual(MODULE["restore_audio"]({}), "user_audio_preserved")
            self.assertEqual(MODULE["restore_audio"]({**record, "monitor": "foreign"}), "user_audio_preserved")
            self.assertEqual(commands, [("pactl", "set-card-profile", "virtio", "duplex"),
                                        ("pactl", "set-source-mute", "analog.monitor", "0")])
        finally:
            SCOPE["run"], SCOPE["audio_card"] = original

    def test_dxmt_native_dll_preserves_every_byte_except_builtin_marker(self):
        with tempfile.TemporaryDirectory() as tmp:
            payload = Path(tmp) / "payload.dll"
            live = Path(tmp) / "live.dll"
            data = bytes(range(96))
            payload.write_bytes(data)
            live.write_bytes(data)
            self.assertFalse(MODULE["native_d3d11_matches"](payload, live))
            live.write_bytes(data[:64] + bytes(16) + data[80:])
            self.assertTrue(MODULE["native_d3d11_matches"](payload, live))


if __name__ == "__main__":
    unittest.main()

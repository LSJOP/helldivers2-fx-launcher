"""Offline checks for the format-sensitive graphics transaction boundaries."""
from pathlib import Path
from contextlib import ExitStack, contextmanager
import base64
import ctypes
import fcntl
import sys
import json
import hashlib
import os
import runpy
import tempfile
import textwrap
from types import SimpleNamespace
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
            machine, old_scope = "1" * 32, "2" * 64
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
                     "layer_helpers": lambda: (compat, title),
                     "select_vdf": lambda *_: (local, key, local.read_text()), "stop_services": stopped,
                     "start_steam": started, "restore_audio": lambda _: "user_audio_preserved",
                     "run": mock.Mock(return_value="")}):
                def retire():
                    scope = MODULE["main"]("inspect", boot)
                    return MODULE["main"]("retire", boot, scope["mapping"])
                yield retire, record, record_path, conf, local, live, saved, parked, dropins, stopped, started

    def test_retire_only_the_bound_receipt_once(self):
        with self.legacy_layer_fixture() as objects:
            retire, record, receipt, conf, local, live, saved, parked, dropins, stop, start = objects
            result = retire()
            self.assertFalse(result["migration"])
            self.assertEqual(json.loads(conf.read_text()), record["mapping"])
            self.assertEqual(local.read_text(), record["launch"])
            self.assertFalse(receipt.exists())
            self.assertFalse(saved.exists())
            self.assertTrue(all(not item.exists() for item in dropins))
            self.assertEqual((live / "original-owned-data").read_text(), "original Vulkan")
            self.assertEqual((parked / "legacy-owned-data").read_text(), "old DX11")
            stop.assert_called_once()
            start.assert_called_once()

    def test_compatible_with_managed_je_receipt(self):
        for fault in (None, "binding", "options", "pending", "saved", "marker", "stamp", "replacement"):
            with self.subTest(fault=fault), self.legacy_layer_fixture() as objects:
                retire, record, receipt, conf, local, live, saved, parked, dropins, stop, start = objects
                mapping = {"name": MODULE["COMPATIBLE"], "config": "", "priority": "250"}
                conf.write_text(json.dumps(mapping))
                record.update(managed_tool=MODULE["THIN_TOOL"], parked_slot="dx11-prefix-thin",
                              settings_dx11="complete")
                stamp = live / ".hd2fx-layout"
                stamp.write_text(MODULE["THIN_TOOL"] + "\n")
                if fault == "binding":
                    record["prefix_binding"] = "0" * 64
                elif fault == "options":
                    local.write_text(record["launch_dxmt"] + " --other")
                elif fault == "pending":
                    record["configuration_pending"] = {}
                elif fault == "saved":
                    saved.rename(saved.with_suffix(".moved"))
                elif fault == "marker":
                    (live / ".hd2fx-dx11").unlink()
                elif fault == "stamp":
                    stamp.write_text("other\n")
                elif fault == "replacement":
                    stop.side_effect = lambda: receipt.write_text("{}")
                receipt.write_text(json.dumps(record))
                with mock.patch.dict(SCOPE, {"verify_stock_je": mock.Mock()}):
                    if fault:
                        with self.assertRaises(MODULE["Refused"]):
                            retire()
                        if fault != "replacement":
                            stop.assert_not_called()
                        self.assertTrue(receipt.exists() and (live / "legacy-owned-data").exists())
                    else:
                        self.assertEqual(retire()["tool"], MODULE["COMPATIBLE"])
                        self.assertEqual(local.read_text(), record["launch"])
                        self.assertTrue((live / "original-owned-data").exists())
                        self.assertTrue((parked.parent / "dx11-prefix-thin/legacy-owned-data").exists())
                        self.assertFalse(receipt.exists())
                self.assertEqual(json.loads(conf.read_text()), mapping)

    def test_never_retire_a_foreign_or_active_prefix(self):
        for fault in ("unknown", "machine", "missing", "dropin", "active"):
            with self.subTest(fault=fault), self.legacy_layer_fixture(
                    "dxmt" if fault == "active" else "vulkan") as objects:
                retire, record, receipt, conf, local, live, saved, parked, dropins, stop, start = objects
                if fault == "unknown":
                    conf.write_text('{"name":"foreign"}')
                elif fault == "machine":
                    receipt.write_text(json.dumps({**record, "machine": "2" * 32}))
                elif fault == "missing":
                    receipt.unlink()
                elif fault == "dropin":
                    dropins[0].write_text("foreign")
                with self.assertRaises(MODULE["Refused"]):
                    retire()
                stop.assert_not_called()
                self.assertTrue(live.exists() and saved.exists() and not parked.exists())

    @contextmanager
    def switch_fixture(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory).resolve()
            steam = home / ".local/share/Steam"
            runtime = steam / "steamapps/common/SteamLinuxRuntime_4/_v2-entry-point"
            runtime.parent.mkdir(parents=True)
            runtime.touch(mode=0o700)
            for tool in (MODULE["BASE"], MODULE["COMPATIBLE"]):
                (steam / "compatibilitytools.d" / tool).mkdir(parents=True)
            conf = steam / "config.vdf"
            local = steam / "userdata/1/config/localconfig.vdf"
            local.parent.mkdir(parents=True)
            local.write_text("FEX_DISKCACHE=0 FEX_NEEDSSECCOMP=1 PROTON_USE_XALIA=0 VKD3D_CONFIG=single_queue %command% --label 'keep me'")
            key = ("steam", "apps", "553850", "launchoptions")
            title = {"vdf_entries": lambda text: ({key: (text,)}, {key[:-1]: 0}, {}),
                     "vdf_set": lambda text, path, value: value}
            mapping = {"name": MODULE["BASE"], "config": "custom", "priority": "301", "extra": "keep"}
            conf.write_text(json.dumps({"0": {"name": "unrelated"}, "553850": mapping}))
            compat = {"mappings": json.loads,
                      "set_mapping": lambda raw, app, fields: json.dumps({**json.loads(raw), app: fields})}
            start, stop = mock.Mock(), mock.Mock()
            read = Path.read_text
            def content(path, *args, **kwargs):
                if str(path) == "/etc/machine-id":
                    return "a" * 32
                return read(path, *args, **kwargs)
            with mock.patch.object(Path, "home", return_value=home), mock.patch.object(Path, "read_text", content), \
                 mock.patch.dict(SCOPE, {"verify_compatible": mock.Mock(), "verify_stock_je": mock.Mock(),
                     "stop_services": stop, "start_steam": start, "ensure_idle": mock.Mock()}):
                def switch(target, previous=mapping):
                    MODULE["switch"](steam, conf, compat, title, target, MODULE["mapping_id"](previous))
                yield switch, mapping, conf, start, stop

    def test_switch_preserves_unrelated_fields_and_skips_an_identical_mapping(self):
        with self.switch_fixture() as (switch, original, conf, start, stop):
            before = json.loads(conf.read_text())
            switch(MODULE["BASE"])
            stop.assert_not_called()
            switch(MODULE["COMPATIBLE"])
            chosen = {**original, "name": MODULE["COMPATIBLE"]}
            self.assertEqual(json.loads(conf.read_text()), {**before, "553850": chosen})
            switch(MODULE["BASE"], chosen)
            self.assertEqual(json.loads(conf.read_text()), before)
            self.assertEqual(start.call_count, 2)

    def test_dx12_retires_one_managed_dx11_flag_and_restores_it_on_failure(self):
        with self.switch_fixture() as (switch, original, conf, start, stop):
            local = conf.parent / "userdata/1/config/localconfig.vdf"
            base = local.read_text()
            local.write_text(base + " --use-d3d11")
            start.side_effect = [MODULE["Refused"]("failed"), None, None]
            with self.assertRaises(MODULE["Refused"]):
                switch(MODULE["BASE"])
            self.assertEqual(local.read_text(), base + " --use-d3d11")
            switch(MODULE["BASE"])
            self.assertEqual(local.read_text(), base)
            switch(MODULE["BASE"])
            self.assertEqual(stop.call_count, 2)
            for text in [base + " --use-d3d11 --use-d3d11", base + ' "--use-d3d11"', "%command% --use-d3d11"]:
                local.write_text(text)
                with self.assertRaises(MODULE["Refused"]):
                    switch(MODULE["BASE"])
                self.assertEqual(local.read_text(), text)
            self.assertEqual(stop.call_count, 2)

    def test_mapping_preserves_steam_shutdown_changes(self):
        with self.switch_fixture() as (switch, original, conf, start, stop):
            stop.side_effect = lambda: conf.write_text(json.dumps({**json.loads(conf.read_text()), "9": {"name": "new"}}))
            switch(MODULE["COMPATIBLE"])
            self.assertEqual(json.loads(conf.read_text())["9"], {"name": "new"})

    def test_failed_start_reverts_mapping_and_a_foreign_edit_is_never_overwritten(self):
        with self.switch_fixture() as (switch, original, conf, start, stop):
            before = conf.read_text()
            start.side_effect = [MODULE["Refused"]("failed"), None]
            with self.assertRaises(MODULE["Refused"]):
                switch(MODULE["COMPATIBLE"])
            self.assertEqual(conf.read_text(), before)
            self.assertEqual(start.call_count, 2)
            stop.reset_mock()
            for other in ({**original, "priority": "1"}, {"name": "third-party"}):
                content = json.dumps({"553850": other})
                conf.write_text(content)
                with self.assertRaises(MODULE["Refused"]):
                    switch(MODULE["COMPATIBLE"])
                self.assertEqual(conf.read_text(), content)
                stop.assert_not_called()

    def test_layer_is_required_read_only_before_loading_helpers(self):
        for mount in ("", "/dev/vdb rw,relatime", "overlay ro,relatime"):
            with mock.patch.dict(SCOPE, {"run": mock.Mock(return_value=mount)}):
                with self.assertRaisesRegex(MODULE["Refused"], "fx_layer_unverified"):
                    MODULE["layer_helpers"]()

    def test_receipt_edit_or_link_cannot_authorize_switch(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            receipt = root / ".proton-fx-compatible.json"
            receipt.write_text(json.dumps({"schema": 2, "tool": MODULE["COMPATIBLE"],
                                           "version": "0.3.3", "sha256": {"invented": "ok"}}))
            with self.assertRaisesRegex(MODULE["Refused"], "proton_fx_integrity"):
                MODULE["verify_compatible"](root)
            linked = root / "copy.json"
            receipt.rename(linked)
            receipt.symlink_to(linked)
            with self.assertRaises(MODULE["Refused"]):
                MODULE["verify_compatible"](root)

    def test_process_probe_fails_closed(self):
        with mock.patch("subprocess.run", return_value=mock.Mock(returncode=2, stdout="")):
            with self.assertRaisesRegex(MODULE["Refused"], "game_process_probe_failed"):
                MODULE["ensure_idle"]()

    def test_game_maps_require_dxgi_winemetal_and_selected_prefix(self):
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
        source = {"0": {"name": "native"}, "123": {"name": "keep"}}
        before = {"name": MODULE["BASE"], "config": "custom", "priority": "311", "extra": "keep"}
        put = api["set_mapping"]
        value = put(json.dumps(source), game, before)
        changed = put(value, game, {**before, "name": MODULE["COMPATIBLE"]})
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

    def test_uses_steam_unit_and_does_not_stop_missing_gfx_unit(self):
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

    def test_select_vdf_requires_a_single_real_account_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            steam = Path(tmp).resolve()
            path = steam / "userdata/1/config/localconfig.vdf"
            path.parent.mkdir(parents=True)
            path.write_text("fixture")
            block = ("steam", "apps", "553850")
            key = (*block, "launchoptions")
            def parse(_):
                return {key: ("%command%", 3, 12, 23)}, {block: 24}, {block: 2}
            self.assertEqual(MODULE["select_vdf"](steam, parse), (path, key, "%command%"))
            other = steam / "userdata/2/config/localconfig.vdf"
            other.parent.mkdir(parents=True)
            other.write_text("another account")
            with self.assertRaises(MODULE["Refused"]):
                MODULE["select_vdf"](steam, parse)
            other.unlink()
            path.rename(steam / "linked")
            path.symlink_to(steam / "linked")
            with self.assertRaises(MODULE["Refused"]):
                MODULE["select_vdf"](steam, parse)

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
        dx11 = original + " --use-d3d11"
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


class DisplayChecks(unittest.TestCase):
    original = (b"fullscreen = true\r\nborderless_fullscreen = false\r\ndrs_target_setting = 0\r\n"
                b"framerate_limit_enabled = true\r\nrender_settings = {\r\n\tupscaling_method = 0\r\n"
                b"\tupscaling_quality = 4\r\n\trender_resolution_factor_index = 3\r\n\ttexture = 3\r\n"
                b"\trender_resolution = [\r\n\t\t1920\r\n\t\t1080\r\n\t]\r\n}\r\n"
                b"screen_resolution = [ 1920 1080 ]\r\n")
    idle = ("Screen 0: minimum 16 x 16, current 1816 x 1022, maximum 32767 x 32767\n"
            "gamescope connected 1816x1022+0+0 (normal left inverted right x axis y axis)\n"
            "   1816x1022    119.84*+\n   1280x720    119.74\n   320x200     117.55\n")
    machine, boot = "1" * 32, "2" * 36

    def setUp(self):
        self.stack = ExitStack()
        self.addCleanup(self.stack.close)
        enter = self.stack.enter_context
        home = Path(enter(tempfile.TemporaryDirectory())).resolve()
        steam = home / ".local/share/Steam"
        self.data = steam / "steamapps/compatdata/553850-proton-fx-reclaim"
        self.game = self.data / MODULE["GAME_CONFIG"]
        self.script = steam / "compatibilitytools.d" / MODULE["COMPATIBLE"] / "tool/user_settings.py"
        self.state = steam / ("." + MODULE["COMPATIBLE"])
        self.conf = steam / "config/config.vdf"
        self.local = steam / "userdata/1/config/localconfig.vdf"
        for path in (self.game.parent, self.script.parent, self.state, self.conf.parent,
                     self.data / "pfx/drive_c/windows/system32", self.local.parent):
            path.mkdir(parents=True, mode=0o700)
        self.game.write_bytes(self.original)
        (steam / "steamapps/appmanifest_553850.acf").write_text('"AppState"\n{\n\t"appid"\t"553850"\n}\n')
        self.local.write_text("3840x2160")
        self.mapping = {"name": MODULE["COMPATIBLE"]}
        self.conf.write_text(json.dumps({"553850": self.mapping}))
        (self.state / "lock").touch()
        (self.data / "pfx.lock").touch()
        def parse(text):
            app = ("steam", "apps", "553850")
            return {(*app, "launchoptions"): ("%command%",),
                    ("userlocalconfigstore", "gamescope", "gameresolutionglobal"): (text,)}, {app: 0}, {}
        helpers = ({"mappings": json.loads}, {"vdf_entries": parse})
        read = Path.read_text
        files = {"/proc/sys/kernel/random/boot_id": self.boot, "/proc/cmdline": "steamac.gfx=dxmt",
                 "/etc/machine-id": self.machine}
        def read_text(path, *args, **kwargs):
            return files[str(path)] if str(path) in files else read(path, *args, **kwargs)
        enter(mock.patch.object(Path, "home", return_value=home))
        enter(mock.patch.object(Path, "read_text", read_text))
        enter(mock.patch.dict(os.environ))
        self.probe = enter(mock.patch("subprocess.check_output", return_value=self.idle))
        self.idle_check = mock.Mock()
        enter(mock.patch.dict(SCOPE, {"layer_helpers": lambda: helpers, "verify_compatible": mock.Mock(),
                                     "run": mock.Mock(return_value=""),
                                     "ensure_idle": self.idle_check}))
        if sys.platform == "darwin":
            # Same swap/no-replace primitives as Linux, with Darwin flag values.
            def move(src, dst, exchange):
                if ctypes.CDLL(None).renamex_np(os.fsencode(src), os.fsencode(dst), 2 if exchange else 4):
                    raise OSError("renamex_np")
            enter(mock.patch.dict(SCOPE, {"display_move": move}))

    def request(self, **fields):
        payload = {"machine": self.machine, "generation": False, **fields}
        encoded = base64.urlsafe_b64encode(json.dumps(payload).encode()).decode()
        return MODULE["main"]("display", self.boot, MODULE["mapping_id"](self.mapping), encoded)

    def test_diagnostic_inspects_dx11_without_staging_a_display_change(self):
        steam = self.conf.parent.parent
        (steam / "steamapps/libraryfolders.vdf").write_text("fixture")
        helpers = dict(mappings=json.loads, vdf_entries=lambda _: ({},))
        _, title = SCOPE["layer_helpers"]()
        def files():
            return {p: (p.stat().st_ino, p.read_bytes()) for p in steam.rglob("*") if p.is_file()}
        original = files()
        with mock.patch.dict(SCOPE, {"layer_helpers": lambda: (helpers, title)}):
            result = MODULE["main"]("review-dx11", self.boot)
        self.assertEqual(result["display"]["width"], 1920)
        self.assertEqual(result["tool"], MODULE["COMPATIBLE"])
        self.assertEqual(result["game_manifest_hash"], hashlib.sha256(
            (steam / "steamapps/appmanifest_553850.acf").read_bytes()).hexdigest())
        self.assertEqual(files(), original)

    def test_diagnostic_dx12_validates_inputs_and_never_creates_a_prefix(self):
        steam = self.conf.parent.parent
        (steam / "steamapps/libraryfolders.vdf").write_text("fixture")
        root = steam / "compatibilitytools.d" / MODULE["BASE"]
        wine = root / "files/lib/wine"
        libraries = ["dxvk/x86_64-windows/dxgi.dll", "vkd3d-proton/x86_64-windows/d3d12.dll",
                     "vkd3d-proton/x86_64-windows/d3d12core.dll"]
        for name in libraries:
            (wine / name).parent.mkdir(parents=True, exist_ok=True)
            (wine / name).write_bytes(name.encode())
        title = ("steam", "apps", "553850")
        options = "FEX_DISKCACHE=0 FEX_NEEDSSECCOMP=1 PROTON_USE_XALIA=0 VKD3D_CONFIG=single_queue %command% --use-d3d11"
        def parse(_):
            return {(*title, "launchoptions"): (options,)}, {title: 0}, {}
        helpers = dict(mappings=json.loads, vdf_entries=lambda _: ({},))
        data = steam / "steamapps/compatdata/553850"
        with mock.patch.dict(SCOPE, {"layer_helpers": lambda: (helpers, dict(vdf_entries=parse)),
                                     "verify_stock_je": mock.Mock(), "tool_source": lambda _: root}):
            result = MODULE["main"]("review-dx12", self.boot)
            self.assertEqual((result["options"], result["prefix"], result["vkd3d"]), ("repair", "pending", True))
            self.assertFalse(data.exists())
            self.assertEqual(self.local.read_text(), "3840x2160")
            system = data / "pfx/drive_c/windows/system32"
            system.mkdir(parents=True)
            for name in libraries:
                (system / Path(name).name).symlink_to(wine / name)
            self.assertEqual(MODULE["main"]("review-dx12", self.boot)["prefix"], "ready")
            (wine / libraries[-1]).unlink()
            self.assertFalse(MODULE["main"]("review-dx12", self.boot)["vkd3d"])

    def test_diagnostic_compatible_validation_never_dispatches_an_install(self):
        source = (Path(__file__).parents[1] / "Core/CompatibleInstaller.swift").read_text()
        script = source.split("/usr/bin/python3 -I -B -c '\n", 1)[1].split("\n    '\n", 1)[0]
        self.assertNotIn("'", script)
        compile(textwrap.dedent(script), "pinned bootstrap", "exec")
        probe = script.split('if action == "review":\n', 1)[1].split("        try:\n            installer.main", 1)[0]
        probe = compile(textwrap.dedent(probe), "compatible review", "exec")
        steam = self.conf.parent.parent
        def require(ok):
            if not ok:
                raise ValueError("refused")
        root = steam / "compatibilitytools.d" / MODULE["COMPATIBLE"]
        recorded = [1, json.dumps(dict(version="installed"))]
        installer = SimpleNamespace(require=require, TOOL=MODULE["COMPATIBLE"], TITLE_DATA=self.data.relative_to(steam),
            signed_layer_payload=lambda: root, manifest=lambda: {"fx": {"dxmt_source_sha256": {}}},
            snapshot=mock.Mock(return_value=recorded), version=lambda: "installed", PRIOR={},
            tool_files=mock.Mock(return_value={}), title_directory=lambda *_: True,
            prefix_repairs=mock.Mock(return_value=[]), BOOT=Path("/proc/sys/kernel/random/boot_id"))
        def review():
            output = []
            with mock.patch("os.uname", return_value=SimpleNamespace(machine="aarch64")), \
                    mock.patch("os.geteuid", return_value=1000), self.assertRaises(SystemExit) as stopped:
                exec(probe, dict(os=os, Path=Path, sys=sys, installer=installer, boot=self.boot, print=output.append))
            self.assertEqual(stopped.exception.code, 0)
            return json.loads(output[0])
        self.assertEqual(review()["prefix"], "ready")
        installer.prefix_repairs.return_value = ["dxgi.dll"]
        self.assertEqual(review()["prefix"], "repair")
        installer.tool_files.side_effect = ValueError("fixture digest mismatch")
        self.assertEqual(review()["compatible"], "damaged")
        installer.snapshot.return_value = None
        self.assertEqual(review()["compatible"], "missing")

    def test_display_presets_restore_and_noop(self):
        for width, height in [(1920, 1080), (2560, 1440), (3840, 2160)]:
            with self.subTest(width=width):
                start = self.request()["display"]
                self.assertEqual(start["scale"], "ultraQuality")
                self.assertFalse(start["canRestore"])
                self.assertIn("2560x1440", start["modes"])
                self.assertNotIn("320x200", start["modes"])
                preset = dict(width=width, height=height, scale="native", spatial=False, generation=width != 3840)
                applied = self.request(**preset, revision=start["revision"])
                self.assertTrue(applied["changed"])
                current = applied["display"]
                self.assertTrue(current["canRestore"])
                self.assertEqual((current["width"], current["height"], current["scale"], current["spatial"]),
                                 (width, height, "native", False))
                self.assertEqual(self.game.read_bytes(),
                                 self.original.replace(b"1920", str(width).encode()).replace(b"1080", str(height).encode())
                                 .replace(b"quality = 4", b"quality = 5").replace(b"factor_index = 3", b"factor_index = 2"))
                self.assertNotIn("changed", self.request(**preset))
                self.assertEqual(self.request()["display"], current)
                restored = self.request(restore=True, revision=current["revision"])["display"]
                self.assertFalse(restored["canRestore"])
                self.assertEqual(self.game.read_bytes(), self.original)
                self.assertEqual(self.local.read_text(), "3840x2160")

    def test_custom_size_scale_and_stale_revisions_preserve_external_changes(self):
        current = self.request(width=1280, height=720)["display"]
        self.assertEqual(current["scale"], "ultraQuality")
        saved = self.game.with_suffix(".new")
        saved.write_bytes(self.game.read_bytes().replace(b"texture = 3", b"texture = 1"))
        saved.replace(self.game)
        self.request(restore=True, revision=current["revision"])
        self.assertEqual(self.game.read_bytes(), self.original.replace(b"texture = 3", b"texture = 1"))
        self.request(scale="native")
        previous = self.request(scale="ultraQuality")["display"]
        self.game.write_bytes(self.game.read_bytes().replace(b"factor_index = 3", b"factor_index = 4"))
        with self.assertRaisesRegex(MODULE["Refused"], "display_changed"):
            self.request(restore=True, revision=previous["revision"])
        changed = self.request()["display"]
        self.assertEqual(changed["scale"], "unknown")
        self.assertFalse(changed["canRestore"])
        with self.assertRaisesRegex(MODULE["Refused"], "display_restore_conflict"):
            self.request(restore=True, revision=changed["revision"])

    def test_sr_title_only_two_factors_and_no_generation_overlap(self):
        self.request(scale="native", spatial=True)
        for width, height, factor in [(1920, 1080, "2.0"), (2560, 1440, "1.5")]:
            self.assertTrue(self.request(width=width, height=height)["display"]["spatial"])
            for app in ("123", "553850"):
                # Execute only the generator's static source in this synthetic test.
                source = MODULE["display_source"](factor)
                self.assertEqual(self.script.read_bytes(), source)
                scope = {}
                with mock.patch.dict(os.environ, {"SteamAppId": app}):
                    exec(source, scope)
                values = scope["user_settings"]
                if app == "553850":
                    self.assertEqual(values, {"DXMT_METALFX_SPATIAL_SWAPCHAIN": "1",
                                              "DXMT_CONFIG": "d3d11.metalSpatialUpscaleFactor = " + factor})
                else:
                    self.assertEqual(values, {})
        with self.assertRaisesRegex(MODULE["Refused"], "display_combination"):
            self.request(generation=True, spatial=True)
        off = self.request(spatial=False, generation=True)["display"]
        self.assertFalse(self.script.exists())
        with self.assertRaisesRegex(MODULE["Refused"], "display_combination"):
            self.request(restore=True, revision=off["revision"], generation=True)
        self.assertFalse(self.script.exists())

    def test_cache_collision_preserves_other_bytes(self):
        tool = self.script.parent
        cache = tool / "__pycache__"
        cache.mkdir()
        cached = cache / "user_settings.cpython-311.pyc"
        sample = MODULE["display_source"]("1.5")
        raw = b"meta" + bytes(4) + (12345).to_bytes(4, "little") + len(sample).to_bytes(4, "little")
        cached.write_bytes(raw)
        self.script.write_bytes(sample)
        os.utime(self.script, (12345, 12345))
        MODULE["display_cache_safe"](tool, self.script)
        self.assertNotEqual(int(self.script.stat().st_mtime), 12345)
        self.assertEqual(cached.read_bytes(), raw)
        cached.write_bytes(raw[:4] + b"\x01" + raw[5:])
        with self.assertRaisesRegex(MODULE["Refused"], "display_cache"):
            MODULE["display_cache_safe"](tool, self.script)

    def test_foreign_or_replaced_script_not_adopted(self):
        self.script.write_bytes(b"raise Exception('must not be run')\n")
        self.assertIsNone(self.request()["display"]["spatial"])
        with self.assertRaisesRegex(MODULE["Refused"], "display_external_override"):
            self.request(scale="native", spatial=False)
        self.script.unlink()
        self.request(scale="native", spatial=True)
        retained = self.script.with_suffix(".saved")
        self.script.rename(retained)
        self.script.write_bytes(retained.read_bytes())
        with self.assertRaisesRegex(MODULE["Refused"], "display_external_override"):
            self.request(spatial=False)
        self.assertEqual(self.script.read_bytes(), retained.read_bytes())

    def test_unsupported_partial_and_unverified_changes_are_rejected(self):
        for options in (dict(width=1920), dict(width=1234, height=567), dict(width=True, height=1080),
                        dict(scale="unknown"), dict(spatial=True), dict(restore=True), dict(generation=1),
                        dict(machine="0"*32), dict(textures=1), dict(spatial=True, width=3840, height=2160)):
            with self.subTest(options=options), self.assertRaises(MODULE["Refused"]):
                self.request(**options)
        self.local.write_text("1920x1080")
        with self.assertRaisesRegex(MODULE["Refused"], "display_mode"):
            self.request(width=2560, height=1440)
        self.assertEqual(self.game.read_bytes(), self.original)
        self.conf.write_text(json.dumps({"553850": {**self.mapping, "config": "other"}}))
        with self.assertRaisesRegex(MODULE["Refused"], "display_target"):
            self.request(scale="native")
        self.conf.write_text(json.dumps({"553850": self.mapping}))
        self.idle_check.side_effect = MODULE["Refused"]("steam_game_running")
        with self.assertRaisesRegex(MODULE["Refused"], "steam_game_running"):
            self.request(scale="native")
        self.assertEqual(self.game.read_bytes(), self.original)

    def test_configuration_format_and_symlink_refusal(self):
        for raw in (self.original + b"screen_resolution = [ 1920 1080 ]\n",
                    self.original.replace(b"1920", b"2560", 1),
                    self.original.replace(b"drs_target_setting = 0", b"drs_target_setting = 1"),
                    self.original.replace(b"upscaling_method = 0", b"upscaling_method = 2")):
            self.game.write_bytes(raw)
            with self.assertRaises(MODULE["Refused"]):
                self.request(scale="native")
            self.assertEqual(self.game.read_bytes(), raw)
        target = self.game.with_suffix(".external")
        self.game.rename(target)
        self.game.symlink_to(target)
        with self.assertRaisesRegex(MODULE["Refused"], "display_file"):
            self.request(scale="native")
        self.assertEqual(target.read_bytes(), raw)

    def test_readback_failure_reverses_all_writes_and_never_replaces_a_new_edit(self):
        for race in (False, True):
            original_modes = SCOPE["display_modes"]
            def changed(steam, title):
                if self.script.exists():
                    if race:
                        self.game.write_bytes(b"late external change")
                    raise MODULE["Refused"]("display_changed")
                return original_modes(steam, title)
            with self.subTest(race=race), mock.patch.dict(SCOPE, {"display_modes": changed}):
                with self.assertRaisesRegex(MODULE["Refused"], "display_recovery_required" if race else "display_rolled_back"):
                    self.request(scale="native", spatial=True)
                self.assertFalse(self.script.exists())
                self.assertFalse((self.state / "display-v1.json").exists())
                self.assertEqual(self.game.read_bytes(), b"late external change" if race else self.original)

    def test_busy_prefix_mismatched_app_and_unavailable_display_never_write(self):
        with (self.data / "pfx.lock").open("r+b") as handle:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with self.assertRaisesRegex(MODULE["Refused"], "display_unavailable"):
                self.request(scale="native")
        self.probe.side_effect = FileNotFoundError()
        self.assertEqual(self.request()["display"]["modes"], [])
        with self.assertRaisesRegex(MODULE["Refused"], "display_mode"):
            self.request(width=1920, height=1080)
        (self.data.parents[1] / "appmanifest_553850.acf").write_text('"appid" "1234"')
        with self.assertRaisesRegex(MODULE["Refused"], "display_target"):
            self.request(scale="native")
        self.assertEqual(self.game.read_bytes(), self.original)
        self.assertFalse(self.script.exists())

    def test_bad_cache_aborts_before_script_commit(self):
        cache = self.script.parent / "__pycache__"
        cache.mkdir()
        cached = cache / "user_settings.cpython-311.pyc"
        cached.write_bytes(b"foreign")
        with self.assertRaisesRegex(MODULE["Refused"], "display_rolled_back"):
            self.request(scale="native", spatial=True)
        self.assertEqual(cached.read_bytes(), b"foreign")
        self.assertFalse(self.script.exists())
        self.assertEqual(self.game.read_bytes(), self.original)
        self.assertEqual(list(self.state.iterdir()), [self.state / "lock"])

    def test_runtime_only_same_foreground_process_and_timestamp(self):
        root = "GAMESCOPE_FOCUSED_APP(CARDINAL) = 553850\nGAMESCOPE_FOCUSED_WINDOW(CARDINAL) = 42\n"
        pid = "_NET_WM_PID(CARDINAL) = 75\n"
        info = "  Width: 1920\n  Height: 1080\n  Map State: IsViewable\n"
        env = (b"SteamAppId=553850\0DXMT_METALFX_SPATIAL_SWAPCHAIN=1\0"
               b"DXMT_CONFIG=d3d11.metalSpatialUpscaleFactor = 2.0\0")
        for other, ticks, expected in [
                (pid, 123, {"clientWidth": 1920, "clientHeight": 1080, "spatialRequested": True}),
                (pid.replace("75", "76"), 123, {"spatialRequested": True}), (pid, 456, {})]:
            self.probe.side_effect = [root, pid, info, root, other]
            with mock.patch.object(Path, "read_bytes", return_value=env), \
                    mock.patch.dict(SCOPE, {"game_start_ticks": lambda _: ticks}):
                self.assertEqual(MODULE["display_evidence"]("75", 123), expected)


if __name__ == "__main__":
    unittest.main()

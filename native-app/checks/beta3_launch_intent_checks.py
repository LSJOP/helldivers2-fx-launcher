"""Regression checks of the launcher-to-Core boundaries for graphics intent."""
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
APP = (ROOT / "Stores/AppState.swift").read_text()
ROUTE = (ROOT / "Models/CompatibilityPlan.swift").read_text()
CORE = (ROOT / "Core/NativeCoreService.swift").read_text()
GRAPHICS = (ROOT / "Core/GraphicsModeService.swift").read_text()
GUEST = (ROOT / "Core/GuestService.swift").read_text()


class LaunchIntentChecks(unittest.TestCase):
    def test_only_captured_fx_selection_can_use_proton_fx_dispatch(self):
        self.assertIn('if launchGame, requestedTool == .protonFX {', APP)
        start = APP.index('if launchGame, requestedTool == .protonFX {')
        before = APP[APP.rindex("if let selection = compatibilitySelection", 0, start):start]
        self.assertNotIn('"fx_auto", launch: true', before)
        self.assertIn('guard probe.applied else', APP[start:start + 1600])

    def test_transaction_status_does_not_create_launch_authorization(self):
        self.assertIn("resumeGraphics = try route.resumeGraphics(transaction: transaction)", APP)
        self.assertIn('requestedTool == .protonJE && requestedMode == .dx11 && transaction.armed', ROUTE)
        self.assertIn('transaction.present && !transaction.armed', ROUTE)

    def test_explicit_environment_check_waits_for_owned_cold_boot_endpoint(self):
        connect = APP.split("var credentialQuery = launch", 1)[1].split(
            "var connection = try await self.credentialInput(credentialQuery)", 1
        )[0]
        self.assertRegex(connect, r'if resumeGraphics && !startArmedFX.*"observe_only"')
        self.assertIn('else if launchGame || explicitCheck {', connect)
        self.assertIn('credentialQuery["await_launch_ssh"] = .bool(true)', connect)
        wait = CORE.split("private static func launchCredentialTarget(", 1)[1].split(
            "func reopenKnownGameObservation(", 1
        )[0]
        self.assertIn("allowUnopenedExpectedDisk: true", wait)
        self.assertIn("LaunchService.endpointIdentity(", wait)
        self.assertIn('guard owned.hasPrefix(current + "|")', wait)
        self.assertIn('throw CoreError("SSH_CONNECTION_TIMEOUT"', wait)

    def test_fxfg_reopen_keeps_identity_checks_and_rechecks_changed_scope(self):
        startup = APP.split("private func scheduleStartupGameObservation()", 1)[1].split("private func applyFXScan", 1)[0]
        self.assertEqual(startup.count("metalFXRequested"), 2)
        self.assertIn("FXDiscoveryService.isShallowApp(root", startup)
        self.assertIn("savedSSHForReadOnlyObservation", startup)
        refresh = APP.split("private func refreshMetalFXRuntime(", 1)[1].split("private static let frameRateRecordKey", 1)[0]
        self.assertIn("String(describing: selectedFXRunning)", refresh)
        self.assertIn("metalFXObservationPending = true", refresh)
        self.assertLess(refresh.index("self.metalFXControlTask = nil"), refresh.index("self.refreshMetalFXRuntime()"))
        self.assertIn("self.consumeMetalFXReceipt(reply, enabled: command?.enabled, scope: scope)", refresh)
        receipt = refresh.split("private func consumeMetalFXReceipt(", 1)[1]
        self.assertLess(receipt.index("metalFXObservationScope == scope"), receipt.index("switch reply.result"))
        self.assertIn("guard !endingSession, metalFXControlPending == nil", receipt)
        dashboard = APP.split("var graphicsDashboardStatus:", 1)[1].split("private func resetGraphicsObservation", 1)[0]
        self.assertLess(dashboard.index("gameRuntime == .unobserved"), dashboard.index("ui.graphics.session.idle"))

    def test_passive_fxfg_status_does_not_reserve_foreground_slot(self):
        refresh = APP.split("private func refreshMetalFXRuntime(", 1)[1].split(
            "private static let frameRateRecordKey", 1
        )[0]
        self.assertRegex(refresh, r'request\(command == nil \? "fxfg_status" : "fxfg_control",\s+'
                          r'timeout: 8, params: params, background: command == nil\)')
        self.assertIn('while inFlight && backgroundInFlight && !background', CORE)

    def test_launch_has_guest_guard_not_just_preference(self):
        self.assertIn('"requested_launch_tools"', CORE)
        self.assertIn('requested_launch_tool_changed', CORE)
        self.assertIn('requested_launch_tool_changed', GRAPHICS)

    def test_dx12_graphics_launch_dispatches_once(self):
        route = CORE.split('case "graphics_apply":', 1)[1].split('case "observe_host_fx_only":', 1)[0]
        self.assertIn("GraphicsModeService.run(mode: mode, launch: launch", route)
        self.assertNotIn('runGUI("launch_game"', ROUTE)
        dispatch = GRAPHICS.split("func finishDX12(", 1)[1].split("if mode == .dx12, record == nil", 1)[0]
        self.assertEqual(dispatch.count("GuestService.launchGame("), 1)
        self.assertIn("try GuestService.waitForGame(", dispatch)
        self.assertIn('requestedLaunchTools?.contains(stock) != false', dispatch)
        no_receipt = GRAPHICS.split("if mode == .dx12, record == nil", 1)[1].split("if let compatibleAction", 1)[0]
        self.assertIn("return try finishDX12(value)", no_receipt)
        transition = GRAPHICS.split('stage("UpdatingDX12Configuration")', 1)[1].split("func verifyDX11()", 1)[0]
        self.assertIn("return try finishDX12(restored)", transition)
        self.assertNotIn("GuestService.launchGame(", transition)

    def test_metalfx_uses_the_bound_launch_transaction_without_booting_at_toggle(self):
        toggle = APP.split("func requestMetalFX(", 1)[1].split("private func refreshMetalFXRuntime", 1)[0]
        self.assertIn("try await self.bindFXAction(captured)", toggle)
        self.assertIn("try await self.supportsBundledMetalFX(params)", toggle)
        self.assertIn("setPendingTool(.protonFX, scope: scope)", toggle)
        self.assertNotIn("startEnvironmentWorkflow(", toggle)
        self.assertNotIn("restart_fx", toggle)
        self.assertIn("automaticFX: automaticSelectionScope != nil", APP)
        self.assertIn("automaticFX ? .protonFX", ROUTE)
        self.assertIn('applyCompatible(pendingTool.selectionAction', APP)
        self.assertIn('self == .protonFX ? "fx_select" : "je_select"', ROUTE)
        self.assertIn('if tool == .protonJE { leaveMetalFXForManualSelection() }', APP)
        self.assertIn('wasProtonFX || compatibleAction == "fx_select"', GRAPHICS)
        stage = GRAPHICS.split("let pairRequested = unified || shouldStageMetalFX(", 1)[1].split(
            "valueAfterSwitch = try compatibleWorker(compatibleAction)", 1
        )[0]
        self.assertIn("requested: legacyRequested, wasProtonFX: wasProtonFX", stage)
        self.assertIn("compatibleAction: compatibleAction, launch: launch", stage)
        preparation = stage.split("if pairRequested {", 1)[1].split("if stagedPair == nil && !plainVerified {", 1)
        self.assertIn("if official {", preparation[0])
        self.assertIn("plainVerified = try FXFGRuntime.stagePlain(fx: fx, disk: binding.diskIdentity", preparation[0])
        self.assertIn("let legacyRequested = FXFGRuntime.requested(fx: fx)", GRAPHICS)
        self.assertIn("guard plainVerified || stagedPair != nil", GRAPHICS)
        self.assertIn("FXFGRuntime.stage(fx: fx, disk: binding.diskIdentity, session: session", preparation[0])
        self.assertIn('current["tool"] == previousCompatibility["tool"]', preparation[1])
        self.assertIn('throw CoreError("COMPATIBILITY_CHECK_FAILED"', preparation[1])
        # Readiness is downstream of the same verifier that supplies startup.
        # A second check of the same Guest in the UI probe is unnecessary.
        component = (ROOT / "Core/FXFGComponent.swift").read_text()
        self.assertRegex(CORE, r'try store\.selected\(host: host\) != nil\s*\{\s*result\["bundled_ready"\] = \.bool\(true\)')
        self.assertIn('guard let bundle = try installedBundle(), compatible(bundle.manifest, host: host)', component)
        installed = component.split("static func installedBundle()", 1)[1].split("static func compatible(", 1)[0]
        self.assertIn('let bundle = try verifyBundle(at: resources.appendingPathComponent("FXFG"))', installed)
        self.assertIn("binding.matches(bundle, version: version, build: build)", installed)
        verify = component.split("static func verifyBundle(at ", 1)[1].split("static func installedBundle()", 1)[0]
        self.assertLess(verify.index("try decodeGuestDeployment("), verify.index("return VerifiedBundle("))
        decode = component.split("static func decodeGuestDeployment(", 1)[1].split("static func requireProductionGuest(", 1)[0]
        self.assertIn("try requireProductionGuest(manifest)", decode)
        self.assertIn("digest(bytes) == guest.deploymentManifestSHA256", decode)

    def test_pending_intent_is_bound_to_the_verified_physical_disk(self):
        display = APP.split("private var visibleGraphicsChoiceScope:", 1)[1].split("private var pendingJEMode:", 1)[0]
        self.assertIn('let candidate = capturedFXAction(root: runtimeRoot)', display)
        self.assertIn('let stamp = candidate["expected_disk_stamp"]?.text', display)
        self.assertIn('?? (selectedFXRunning == false ? fxSelection.stoppedDefaultDiskStamp(for: runtimeRoot) : nil)', display)
        self.assertIn('graphicsChoiceScope(fx: candidate["expected_fx_file"]?.text, stamp: stamp)', display)
        self.assertEqual(APP.count("stoppedDefaultDiskStamp("), 1)
        self.assertIn('stamp: connection.binding["disk_stamp"]?.text', APP)
        self.assertIn('verifiedChoiceScope == capturedScope', APP)
        self.assertIn('rolledBackJEModeByEnvironment[scope] == requestedMode.rawValue', APP)
        self.assertIn('if applyingPendingTool && automaticSelectionScope == nil { self.setPendingTool(nil, scope: scope) }', APP)

    def test_aliased_disk_launch_uses_bound_physical_intent_and_history(self):
        workflow = APP.split("func startEnvironmentWorkflow(", 1)[1].split(
            "private func dispatchAlreadyConfigured(", 1
        )[0]
        before_boot = workflow.split('try await self.bindFXAction(captured)', 1)[1].split(
            "var startArmedFX = false", 1
        )[0]
        self.assertIn("pendingToolByEnvironment[capturedScope]", before_boot)
        self.assertIn("pendingJEModeByEnvironment[capturedScope]", before_boot)
        self.assertIn("compatibilityTool(for: capturedScope", before_boot)
        self.assertIn("image: bound.imageIdentity", before_boot)
        self.assertNotIn("self.pendingCompatibilityTool", before_boot)
        self.assertNotIn("self.pendingJEMode.flatMap", before_boot)
        self.assertNotIn("image: nil", before_boot)
        after_connect = workflow.split('verifiedChoiceScope = self.graphicsChoiceScope', 1)[1].split(
            "input.merge(connection.parameters)", 1
        )[0]
        self.assertIn("guard verifiedChoiceScope == capturedScope", after_connect)
        self.assertIn('connection.binding["ssh_image_identity"]?.text == bound.imageIdentity', after_connect)
        self.assertLess(after_connect.index("guard verifiedChoiceScope == capturedScope"),
                        after_connect.index("self.launchToolAnchor[scope] = requestedTool"))

    def test_fx_launch_verifies_bound_tool_and_limits_cold_transition_to_pinned_routes(self):
        self.assertIn('applyCompatible("fx_verify", launch: true', APP)
        self.assertIn('!launch || compatibleAction == "fx_verify" && requestedLaunchTools == [GuestService.protonFX]', GRAPHICS)
        self.assertIn('guard wasProtonFX else', GRAPHICS)
        self.assertIn('guard runningMode == .dx11 || (legacyRequested && FXFGRuntime.deviceSupported) ||', GRAPHICS)
        self.assertIn('(official && previousCompatibility["fx_version"]?.text == "0.3.3-beta.2") else', GRAPHICS)
        self.assertNotIn('applyCompatible("fx_auto", launch: true', APP)

    def test_reopened_metalfx_only_rearms_a_confirmed_idle_worker_before_dispatch(self):
        boundary = GRAPHICS[GRAPHICS.index("let existingIdlePair ="):GRAPHICS.index("let ticket = FXFGRuntime.ticket")]
        self.assertIn('live?["supported"]?.boolean == true', boundary)
        self.assertIn('live?["state"]?.text == "disabled"', boundary)
        self.assertIn('live?["active"]?.boolean == false && live?["requested"]?.boolean == false', boundary)
        ordered = ['compatibleWorker("idle")', "try verifyCompatibleMapping()", "FXFGRuntime.stage(",
                   "!FXFGRuntime.ownsPreparedWorker(prepared)", "try restartCompatibleHost(", "try waitForSteam(session)"]
        positions = [boundary.index(token) for token in ordered]
        self.assertEqual(positions, sorted(positions))

    def test_live_process_probe_distinguishes_zombie_and_unknown(self):
        probe = re.search(r'liveGameProcessFunction = #"""\n(.*?)\n"""#', GUEST, re.S)
        self.assertIsNotNone(probe)
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            live = root / "2"
            zombie = root / "3"
            live.mkdir()
            zombie.mkdir()
            (root / "4").mkdir()  # Present PID with inaccessible/malformed status is unknown.
            (live / "stat").write_text("2 (helldivers2.exe) S 9 8 7\n")
            (zombie / "stat").write_text("3 (helldivers2.exe) Z 9 8 7\n")
            body = probe.group(1).replace("/proc/", str(root) + "/")
            for listing, pgrep_status, expected, stdout in [
                ("2 3", 0, 0, "2"), ("3 5", 0, 1, ""), ("", 1, 1, ""),
                ("4", 0, 3, ""), ("", 2, 3, ""), ("unexpected", 0, 3, ""),
            ]:
                with self.subTest(listing=listing, status=pgrep_status):
                    shim = 'pgrep() { printf "%s\\n" "' + listing + '"; return ' + str(pgrep_status) + '; }'
                    run = subprocess.run(
                        ["/bin/sh", "-c", shim + "\n" + body + "\nhd2_live_game_pids"],
                        capture_output=True, text=True, timeout=5,
                    )
                    self.assertEqual((run.returncode, run.stdout.strip()), (expected, stdout))

    def test_memory_reclaim_uses_the_same_fail_closed_game_guard(self):
        reclaim = APP.split("var canReclaimMemory:", 1)[1].split(
            "@Published var selection", 1
        )[0]
        getter, action = reclaim.split("func reclaimMemory(", 1)
        self.assertIn("canPrepareEnvironment", getter)
        self.assertIn("guard canReclaimMemory else", action)
        prepare = APP.split("private var canPrepareEnvironment:", 1)[1].split(
            "var canRequestFXAction", 1
        )[0]
        self.assertIn("!gameMaintenancePaused", prepare)
        self.assertIn("selectedFXRunning != true || gameRuntime == .idle", prepare)
        observe = APP.split("private func observeGame(", 1)[1].split(
            "private func suspendGameMaintenance", 1
        )[0]
        self.assertLess(observe.index("gameRuntime = .idle"),
                        observe.index("reclaimMemory(automatic: true)"))

    def test_failed_dispatch_releases_only_via_fresh_observed_idle(self):
        lifecycle = (ROOT / "Models/LaunchSession.swift").read_text()
        self.assertIn('case .dispatching(let earliestExit) where !dispatchFailed && now < earliestExit', lifecycle)
        self.assertIn('gameRuntime.observing(running: running, hostRunning: hostRunning', APP)
        self.assertIn('terminalDispatchFailed', APP)
        self.assertIn('gameRuntime.observationDelay(waitingForConnection:', APP)
        self.assertIn('if self == .exiting { return .seconds(2) }', lifecycle)
        self.assertIn('await tasks.waitUntilIdle()', APP)


if __name__ == "__main__":
    unittest.main()

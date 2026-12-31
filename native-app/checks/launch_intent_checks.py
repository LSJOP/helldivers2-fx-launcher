"""Regression checks of the launcher-to-Core boundaries for graphics intent."""
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
APP = (ROOT / "Stores/AppState.swift").read_text()
CORE = (ROOT / "Core/NativeCoreService.swift").read_text()
GRAPHICS = (ROOT / "Core/GraphicsModeService.swift").read_text()
GUEST = (ROOT / "Core/GuestService.swift").read_text()


class LaunchIntentChecks(unittest.TestCase):
    def test_confirmed_repair_uses_guest_evidence_and_cannot_rebind_or_boot(self):
        body = APP.split("func startEnvironmentWorkflow(", 1)[1].split("private func prepareComponents", 1)[0]
        warmup = CORE.split("func launchCredentialTarget(", 1)[1].split("return binding", 1)[0]
        self.assertIn("includeGuest: false", warmup)
        # Warm-up proves a listener, never a Guest boot. Reusing it during
        # confirmation would make the same-boot guard reject every repair.
        self.assertIn('if approval == nil { credentialQuery["await_launch_ssh"] = .bool(true) }', body)
        self.assertRegex(body, r'if approval == nil \{\s*let fx = try await self.core.request\("start_fx"')
        repair = APP.split("func checkBoundEnvironment(", 1)[1]
        self.assertIn('boot: connection.binding["guest_boot"]?.text', repair)
        self.assertLess(repair.index('try approval.validate'), repair.index('switch approval.action'))
        self.assertIn('guard params["approved_environment_generation"] == nil,', APP)
        self.assertIn('current["review_id"]?.text == approvedReview', GRAPHICS)
        self.assertIn('session.boot == compatibleBoot', GRAPHICS)

    def test_captured_disk_and_session_precede_mutation(self):
        body = APP.split("func startEnvironmentWorkflow(", 1)[1].split("private func prepareComponents", 1)[0]
        ordered = ["self.bindFXAction(captured)", "let capturedScope = self.graphicsChoiceScope",
                   "self.preference(in: capturedScope)", 'self.core.request("start_fx"',
                   'credentialQuery["await_launch_ssh"] = .bool(true)', "self.credentialInput(credentialQuery)",
                   'connection.binding["ssh_image_identity"]?.text == bound.imageIdentity',
                   'self.applyGraphics(requestedMode', 'self.rememberEnvironment(']
        indices = [body.index(guard) for guard in ordered]
        self.assertEqual(indices, sorted(indices))
        self.assertNotIn('core.request("launch_game"', body)
        self.assertIn("remembered.diskFileIdentity ==", body)
        self.assertIn("currentGeneration: GuestMutationCoordinator.", body)

    def test_one_dispatch_after_authenticated_mode_and_mapping(self):
        self.assertEqual(GRAPHICS.count("GuestService.launchGame("), 1)
        self.assertNotIn("GuestService.launchGame(", CORE)
        self.assertIn('requestedLaunchTools?.contains(mode.tool)', GRAPHICS)
        body = GRAPHICS.split("guard launch else", 1)[1]
        ordered = ["try waitForSteam(session)", "try proveMutationTarget()", "GuestService.verify(",
                   "GuestService.selectedTool(", 'try confirm("idle")', "FXFrameRateDispatch.event(",
                   "GuestService.launchGame(", "GuestService.waitForGame("]
        positions = [body.index(guard) for guard in ordered]
        self.assertEqual(positions, sorted(positions))
        self.assertIn('case "$?" in', GUEST)
        self.assertIn('game_process_probe_failed', GUEST)

    def test_official_profile_cannot_start_fx_or_write_live_settings(self):
        toggle = CORE.split('case "set_game_generation":', 1)[1].split('case "fx_credential_secret":', 1)[0]
        for proof in ("LaunchService.selectedFX", "FXDiscoveryService.integrity", "FXGameProfile.set",
                      "enforceFXActionInstance", "!LaunchService.hasFXProcess", "FX_ALREADY_RUNNING"):
            self.assertIn(proof, toggle)
        self.assertNotIn("startFX(", toggle)
        for forbidden in ("SSHTransport", "launchRequest(", "credentialTarget("):
            self.assertNotIn(forbidden, toggle)
        self.assertNotIn("startEnvironmentWorkflow", APP.split("func requestMetalFX(", 1)[1].split("func focusOfficialFX", 1)[0])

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

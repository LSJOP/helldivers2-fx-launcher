"""Fast structural guardrails; behavior remains covered by the native fixtures."""
from pathlib import Path
import re
import unittest

APP = Path(__file__).resolve().parents[1]


def source(path):
    return (APP / path).read_text(encoding="utf-8")


def block(text, start, end):
    index = text.index(start)
    return text[index:text.index(end, index + len(start))]


class ProductRequirements(unittest.TestCase):
    def test_routine_click_dispatches_without_modal(self):
        store = source("Stores/AppState.swift")
        entry = block(store, "func perform(_ action: GUIAction)", "private func recordGUIOperation")
        self.assertIn("startEnvironmentWorkflow(launchGame: true)", entry)
        self.assertRegex(entry, r'runOperation\(action\.rawValue, params: \["confirmed": \.bool\(true\)\](?:, audibleResult: true)?\)')
        self.assertNotIn("operationSelection", entry)
        self.assertNotIn("pendingAction", store + source("Views/ContentView.swift"))
        self.assertNotIn("needsReview", source("Models/BridgeModels.swift"))
        self.assertNotIn("operationSelection =", block(
            store, "func runOperation(_ method: String", "func discardPerformancePreview"
        ).split("self.recordGUIOperation(method)")[-1])

    def test_routine_views_do_not_present_confirmations_or_status_modals(self):
        modal = re.compile(r"\.(?:alert|confirmationDialog|sheet)\s*\(|\bNSAlert\s*\(")
        for name in ("DashboardView", "GamePerformanceView", "ModManagerView", "ModShelf", "ModFeedback", "InstalledMods", "SoftwareUpdateView", "LogsView"):
            with self.subTest(view=name):
                self.assertIsNone(modal.search(source("Views/" + name + ".swift")))
        content = source("Views/ContentView.swift")
        self.assertIsNone(re.search(r"\.(?:confirmationDialog|alert)\s*\(", content))

    def test_automatic_credentials_stay_in_the_explicit_and_bound_path(self):
        store = source("Stores/AppState.swift")
        observer = block(store, "private func updateFXConnection(", "func setCredentialMode(") if "func setCredentialMode(" in store else store[store.index("private func updateFXConnection("):]
        self.assertLess(observer.index("guard explicit else { return }"),
                        observer.index("var connection = try await credentialInput"))
        provider = block(store, "private func credentialInput(", "private func refreshAutomaticCredential")
        self.assertLess(provider.index("loadManualIfNeeded()"), provider.index('core.request("fx_credential_secret"'))
        self.assertIn("credentials.useOfficial(password, for: scope)", provider)
        self.assertIn("beginOfficialRefresh(afterRejectionOf:", store)
        core = source("Core/NativeCoreService.swift")
        self.assertIn("password_rejected_before_operation", core)
        self.assertIn("fx_publisher_signature", block(core, "private static func officialCredential(", "static func launchRequest"))
        self.assertIn("AES.GCM.seal", source("Services/LocalCredentialStore.swift"))

    def test_credential_errors_are_owned_by_the_active_card_not_page_chrome(self):
        content = source("Views/ContentView.swift")
        self.assertNotIn("credentialIssue", block(content, "var body: some View", "struct CredentialSettingsLink"))
        dashboard = source("Views/DashboardView.swift")
        graphics = block(dashboard, "private var graphicsSwitchFeedback", "private var hero")
        self.assertIn("graphics.switch-error", graphics)
        self.assertIn("CredentialRecoveryAction", graphics)
        self.assertIn("retryGraphicsSwitch()", graphics)
        self.assertIn('!state.environmentWorkflow.launchesGame', graphics)
        self.assertIn("GraphicsSwitchProgress(target: target", graphics)
        progress = block(dashboard, "private struct GraphicsSwitchProgress:", "enum DashboardLeftDetail")
        self.assertIn(".frame(height: 4)", progress)
        self.assertIn(".frame(minHeight: 46, alignment: .topLeading)", progress)
        self.assertIn('accessibilityIdentifier("graphics.switch-progress")', progress)
        self.assertIn("CredentialRecoveryAction", block(dashboard, "private var launchControls", "private var launchButton"))
        self.assertIn('dashboard.fx-check-environment.error', dashboard)
        policy = block(source("Models/BridgeModels.swift"), "var offersCredentialSettings", "func message")
        self.assertNotIn("CREDENTIAL_SCOPE_CHANGED", policy)

    def test_dashboard_exposes_two_modes_and_the_official_game_setting(self):
        dashboard = source("Views/DashboardView.swift")
        graphics = block(dashboard, "private var directXOptions", "private var hero")
        controls = source("Views/DisplayControls.swift")
        self.assertIn("DisplayControls(state:", graphics)
        self.assertIn("state.editDisplay(plan.change)", controls)
        self.assertIn("state.canEditDisplay", controls)
        detail = block(dashboard, "private struct DashboardFrameRateDetail", "private struct DashboardMultiplayerLight")
        self.assertNotIn("Toggle(", detail)
        for evidence in ("record.generation?.game", "record.generation?.screen", "record.gameWindow", "record.spatialOutput"):
            self.assertIn(evidence, detail)
        self.assertIn("GraphicsMode.dx11, .dx12", graphics)
        self.assertIn("state.selectGraphicsMode(mode)", graphics)
        self.assertEqual(dashboard.count("state.graphicsDashboardStatus"), 1)
        self.assertIn("if let error = settings.error", controls)
        self.assertIn("ui.fx.upgrade", graphics)
        self.assertNotIn("selectCompatibilityTool", dashboard)
        self.assertIn('Toggle(t("ui.fg.official")', controls)
        self.assertIn("state.requestMetalFX", controls)
        self.assertIn("state.focusOfficialFX", controls)

    def test_directx_choice_respects_runtime_and_physical_disk_lock(self):
        store = source("Stores/AppState.swift")
        choice = block(store, "func selectGraphicsMode", "private func applyGraphics")
        self.assertIn("!tasks.busy && !gameMaintenancePaused && !needsFXUpdate", store)
        self.assertIn("guard canSelectGraphicsMode", choice)
        self.assertIn("saveGraphicsChoice(requested, scope: scope)", choice)
        self.assertIn("modeChange: requested", choice)
        self.assertIn("graphicsPreference.select", choice)
        self.assertNotIn("requestMetalFX", choice)
        self.assertIn("selectedFXRunning == false", choice)

    def test_graphics_recovery_does_not_repeat_the_primary_message(self):
        feedback = block(source("Views/DashboardView.swift"), "private var graphicsSwitchFeedback", "private var hero")
        self.assertIn("let message = error.message(state.languageCode)", feedback)
        self.assertIn("state.graphicsRecoveryRequired && message != unconfirmed", feedback)

    def test_graphics_retry_requires_a_confirmed_preoperation_password_rejection(self):
        store = source("Stores/AppState.swift")
        apply = block(store, "private func applyGraphics", "#if DEBUG")
        self.assertIn('requestLaunchRebindingBeforeDispatch("graphics_apply"', apply)
        self.assertIn("recordGraphicsCredentialSuccess", apply)
        retry = block(store, "private func requestLaunchRebindingBeforeDispatch", "@Published private(set) var credentialConnectionStatus")
        policy = block(source("Services/SessionCredentialManager.swift"), "struct CredentialPreDispatchRecovery", "/// One owner")
        self.assertIn("recovery.next(method: method, failure: failure)", retry)
        self.assertIn('"password_rejected_before_operation"', policy)
        self.assertIn('failure.details["password_challenged"]?.boolean == true', policy)
        self.assertEqual(retry.count("refreshAutomaticCredential("), 1)
        self.assertIn("previous: connection, onEvent: onEvent", apply)

    def test_passive_disk_observation_suppresses_unchanged_ui_events_not_identity_reads(self):
        store = source("Stores/AppState.swift")
        observation = block(store, "private func applyConnectionObservation(", 'let running = binding["fx_running"]')
        self.assertIn("if observedEnvironmentImage != nil { observedEnvironmentImage = nil }", store)
        apply = block(store, "private func applyConnectionObservation(", "private func updateFXConnection(")
        self.assertNotIn("credentialInput(", apply)
        self.assertNotIn("core.request(", apply)
        self.assertLess(store.index("let running = applyConnectionObservation("), store.index("guard explicit else { return }", store.index("private func updateFXConnection(")))
        lines = [line.strip() for line in observation.splitlines()]
        assignment = lines.index('let observedDisk = binding["disk"]?.text')
        self.assertEqual(lines[assignment + 1:assignment + 3], [
            "if credentialDisk != observedDisk { credentialDisk = observedDisk }",
            "rememberObservedActionDisk(binding, root: root)",
        ])
        stamp = block(store, "private func rememberObservedActionDisk(", "@Published private(set) var selectedFXRunning")
        self.assertIn('binding["disk_stamp"]?.text', stamp)
        self.assertIn("observedActionDisk = (root, disk, stamp)", stamp)

    def test_only_verified_receipts_allow_the_dxmt_cold_boot(self):
        core = block(source("Core/LaunchService.swift"), "static func startFX(", "static func preflight(")
        self.assertIn('request.configuration["verified_ssh_image"]?.text == configuredImage', core)
        self.assertLess(core.index("try enforceFXBootDisk"), core.index("GraphicsModeService.configuredMetalBootRecord"))
        self.assertIn("GraphicsModeService.start(.dx11", core)

    def test_core_recovery_uses_typed_failure_redaction(self):
        core = source("Core/NativeCoreService.swift")
        perform = block(core, "nonisolated static func perform(", "nonisolated static func dispatch(")
        self.assertIn("CoreRedaction.operationFailureDetails(error.details)", perform)

    def test_legacy_stable_launch_and_graphics_keep_shared_host_lock(self):
        # Interop contract audited against immutable v1.5.1 (20f795116b52).
        # Keep this runnable in Native CI's shallow checkout; the released
        # source is not a runtime dependency of the check.
        launch = source("Core/LaunchService.swift")
        lock_url = block(launch, "static var lockURL: URL", "static func selectedFX")
        self.assertIn(r'"/tmp/hd2fx-targets-\(getuid())"', lock_url)
        self.assertIn('appendingPathComponent("fx-launch.lock")', lock_url)
        lock = block(source("Core/CoreSupport.swift"), "final class CoreFileLock", "struct CoreProcessResult")
        self.assertRegex(lock, r'flock\(fd,\s*LOCK_EX\s*\|\s*LOCK_NB\)')
        start = block(launch, "static func startFX(", "let current = try fxState(")
        self.assertIn("CoreFileLock.acquire(lockURL)", start)
        self.assertIn("defer { lock.release() }", start)
        graphics = source("Core/GraphicsModeService.swift").split("static func run(mode:", 1)[1]
        self.assertIn("defer { fxLock.release() }", graphics)
        self.assertLess(graphics.index("CoreFileLock.acquire(LaunchService.lockURL)"),
                        graphics.index("GuestMutationCoordinator.acquire("))

    def test_guest_deployments_keep_shared_lock(self):
        for name, count in (("ComponentDeploymentAdapters", 2), ("EnvironmentAdapters", 1)):
            with self.subTest(source=name):
                adapter = source(f"Core/{name}.swift")
                shell_lock = (r'(?m)^\s*lock="\$HOME/\.hd2-native-deployment-lock"\n'
                              r'\s*mkdir "\$lock" \|\| exit \d+\s*$')
                declared = adapter.count('lock="$HOME/.hd2-native-deployment-lock"')
                self.assertGreaterEqual(declared, count)
                self.assertEqual(len(re.findall(shell_lock, adapter)), declared)
        components = source("Core/ComponentDeploymentAdapters.swift")
        self.assertRegex(components, r"(?m)^lock=pathlib\.Path\.home\(\)/'\.hd2-native-deployment-lock'\n"
                                     r"lock\.mkdir\(mode=0o700\)$")

    def test_direct_click_does_not_remove_native_protections(self):
        core = source("Core/NativeCoreService.swift")
        for method in ("start_fx", "stop_fx", "restart_fx", "launch_game", "graphics_apply"):
            self.assertRegex(core, rf'Operation\(method: "{method}", scope: "[a-z]+", confirmation: true')
        store = source("Stores/AppState.swift")
        self.assertIn("guard canPrepareEnvironment", store)
        self.assertIn("!gameMaintenancePaused", store)
        launch = source("Core/LaunchService.swift")
        graphics = source("Core/GraphicsModeService.swift")
        for implementation in (launch, graphics):
            self.assertNotIn('"/usr/bin/open"', implementation)
            self.assertIn('try launchBoundFX(' if implementation == launch else 'try LaunchService.launchBoundFX(', implementation)
        bound = launch.split('static func launchBoundFX(', 1)[1].split('@discardableResult', 1)[0]
        for check in ('try checkPrivateBoot(', 'try enforceFXActionInstance(', 'try enforceFXActionDisk(',
                      'try enforceFXBootDisk(', 'try bootInvocation('):
            self.assertLess(bound.index(check), bound.index('try process.run()'))


if __name__ == "__main__":
    unittest.main(verbosity=2)

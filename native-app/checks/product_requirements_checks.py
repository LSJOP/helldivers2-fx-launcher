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
        entry = block(store, "func perform(_ action: GUIAction)", "var latestGUIEvidence")
        self.assertIn("startEnvironmentWorkflow(launchGame: true)", entry)
        self.assertIn('runOperation(action.rawValue, params: ["confirmed": .bool(true)])', entry)
        self.assertNotIn("operationSelection", entry)
        self.assertNotIn("pendingAction", store + source("Views/ContentView.swift"))
        self.assertNotIn("needsReview", source("Models/BridgeModels.swift"))
        self.assertNotIn("operationSelection =", block(
            store, "func runOperation(_ method: String", "func discardPerformancePreview"
        ).split("self.recordGUIOperation(method)")[-1])

    def test_routine_views_do_not_present_confirmations_or_status_modals(self):
        modal = re.compile(r"\.(?:alert|confirmationDialog|sheet)\s*\(|\bNSAlert\s*\(")
        for name in ("DashboardView", "GamePerformanceView", "SoftwareUpdateView", "LogsView"):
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
        self.assertIn('.frame(height:', graphics)
        self.assertIn("CredentialRecoveryAction", block(dashboard, "private var launchControls", "private var launchButton"))
        self.assertIn("CredentialRecoveryAction", source("Views/FirstRunSetupView.swift"))
        policy = block(source("Models/BridgeModels.swift"), "var offersCredentialSettings", "func message")
        self.assertNotIn("CREDENTIAL_SCOPE_CHANGED", policy)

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
        self.assertIn("(input, connection) = (probe.input, probe.connection)", store)

    def test_core_recovery_uses_typed_failure_redaction(self):
        core = source("Core/NativeCoreService.swift")
        perform = block(core, "nonisolated static func perform(", "nonisolated static func dispatch(")
        self.assertIn("CoreRedaction.operationFailureDetails(error.details)", perform)

    def test_direct_click_does_not_remove_native_protections(self):
        core = source("Core/NativeCoreService.swift")
        for method in ("start_fx", "stop_fx", "restart_fx", "launch_game", "graphics_apply"):
            self.assertRegex(core, rf'Operation\(method: "{method}", scope: "[a-z]+", confirmation: true')
        store = source("Stores/AppState.swift")
        self.assertIn("guard canPrepareEnvironment", store)
        self.assertIn("!gameMaintenancePaused", store)
        launch = source("Core/LaunchService.swift")
        self.assertLess(launch.index("try enforceFXBootDisk(selected: disk, explicitSelection: (preferences"),
                        launch.index('CoreProcess.run("/usr/bin/open", ["-n", "-a", fx.path'))


if __name__ == "__main__":
    unittest.main(verbosity=2)

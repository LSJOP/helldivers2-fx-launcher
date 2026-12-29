import Foundation

@main struct CredentialChecks {
    @MainActor static func main() async throws {
        var count = 0
        func check(_ value: Bool, _ name: String) throws {
            guard value else { throw ErrorState("ASSERTION_FAILED", method: name) }
            count += 1; print("PASS " + name)
        }
        let fake = "fixture-memory-credential"
        let manager = SessionCredentialManager()
        try check(manager.isEmpty, "launch is empty")
        try check(manager.status(.ssh) == .notProvided && manager.status(.sudo) == .notProvided, "independent absent states")
        await manager.prepare(for: "canonical-fx|hash|pid-start|config")
        manager.password = fake
        try check(manager.status(.ssh) == .provided && manager.status(.sudo) == .provided, "one input supplies both challenges")
        let first = try manager.parameters(for: "canonical-fx|hash|pid-start|config")
        try check(first["password"]?.text == fake && first["sudo_password"]?.text == fake, "one value reaches both native challenge fields")
        await manager.authenticated(.ssh, value: fake, target: "foreign-target")
        try check(!manager.reusable(.ssh), "foreign proof rejected")
        await manager.authenticated(.ssh, value: "stale-input", target: manager.scope!)
        try check(!manager.reusable(.ssh), "stale input proof rejected")
        await manager.authenticated(.ssh, value: fake, target: manager.scope!)
        try check(manager.status(.ssh) == .verified && manager.status(.sudo) == .provided, "SSH proof never verifies sudo")
        await manager.authenticated(.sudo, value: fake, target: manager.scope!)
        try check(manager.reusable(.sudo), "actual sudo proof marks sudo verified")
        try check(try manager.parameters(for: manager.scope!).count == 2, "same-session reuse without reentry")
        manager.password = fake + "-changed"
        try check(manager.status(.ssh) == .provided && manager.status(.sudo) == .provided, "editing revokes both proofs")
        manager.reject(.sudo)
        let rejected = try manager.parameters(for: manager.scope!)
        try check(manager.status(.sudo) == .failed && rejected["sudo_password"] == nil && rejected["password"] != nil,
                  "sudo rejection suppresses sudo retry while keeping SSH usable")
        await manager.acceptSharedPassword(fake + "-changed", target: manager.scope!)
        try check(manager.status(.sudo) == .provided, "Settings confirmation enables a fresh sudo check")
        try manager.bindGuest("boot-a")
        try check(try manager.parameters(for: manager.scope!)["credential_guest_boot"]?.text == "boot-a", "verified boot bound to request")
        do { try manager.bindGuest("boot-b"); throw ErrorState("EXPECTED_FAILURE") }
        catch let e as ErrorState { try check(e.code == "CREDENTIAL_SCOPE_CHANGED" && manager.isEmpty, "changed Guest clears before reuse") }
        await manager.prepare(for: "target-a"); manager.password = fake
        try manager.bindGuest("known-boot")
        do { try manager.bindGuest(nil); throw ErrorState("EXPECTED_FAILURE") }
        catch let e as ErrorState { try check(e.code == "CREDENTIAL_SCOPE_CHANGED" && manager.isEmpty, "unverifiable previously bound Guest clears credentials") }
        await manager.prepare(for: "target-a"); manager.password = fake
        await manager.prepare(for: "target-b")
        try check(manager.isEmpty, "FX identity change clears input")
        manager.password = fake
        do { _ = try manager.parameters(for: "target-c"); throw ErrorState("EXPECTED_FAILURE") }
        catch let e as ErrorState { try check(e.code == "CREDENTIAL_SCOPE_CHANGED" && manager.isEmpty, "scope mismatch blocks transmission") }
        manager.password = fake; manager.clear()
        try check(manager.isEmpty && manager.guestBoot == nil && manager.scope == nil, "user clear invalidates all binding and authentication")
        var owned: SessionCredentialManager? = SessionCredentialManager(); weak var weakOwned = owned
        owned?.password = fake; owned = nil
        try check(weakOwned == nil, "no persistent manager owner after exit")
        let nextProcessModel = SessionCredentialManager()
        try check(nextProcessModel.isEmpty && !nextProcessModel.reusable(.ssh), "new process model cannot restore credentials")
        let rebootManager = SessionCredentialManager()
        await rebootManager.prepare(for: "fixture-reboot-target", savedTarget: "verified-fixture-disk")
        rebootManager.password = fake
        let oldBoot = UUID().uuidString, newBoot = UUID().uuidString
        try rebootManager.bindGuest(oldBoot)
        await rebootManager.authenticated(.ssh, value: fake, target: "fixture-reboot-target")
        try rebootManager.acceptExpectedReboot(from: oldBoot, to: newBoot, target: "fixture-reboot-target")
        try check(rebootManager.password == fake && rebootManager.guestBoot == newBoot && !rebootManager.reusable(.ssh), "approved reboot retains memory input while revoking old authorization")
        await rebootManager.authenticated(.ssh, value: fake, target: "fixture-reboot-target")
        let observed = UUID().uuidString
        try rebootManager.observeGuest(observed)
        try check(rebootManager.password == fake && rebootManager.guestBoot == observed && !rebootManager.reusable(.ssh),
                  "fresh proof of new boot on the same disk revokes live authorization")

        do {
            try rebootManager.acceptExpectedReboot(from: observed, to: UUID().uuidString, target: "other-target")
            try check(false, "foreign target rejected")
        } catch { try check(rebootManager.isEmpty, "foreign reboot target clears credentials") }
        let staleEndpoint = ErrorState("CREDENTIAL_SCOPE_CHANGED", details: ["reason": .string(CredentialEndpointRebind.preDispatchReason)])
        let staleBoot = ErrorState("CREDENTIAL_SCOPE_CHANGED", details: ["reason": .string(CredentialEndpointRebind.preDispatchBootReason)])
        var rebootBudget = CredentialPreDispatchRecovery()
        try check(rebootBudget.next(method: "first_run_detect", failure: staleBoot) == .rebindBoot &&
                  rebootBudget.next(method: "first_run_detect", failure: staleEndpoint) == nil,
                  "an attested pre-dispatch boot refresh consumes the one rebind opportunity")
        let cachedRejected = ErrorState("SSH_AUTH_FAILED", details: [
            "reason": .string("password_rejected_before_operation"), "password_challenged": .bool(true)])
        typealias Retry = CredentialPreDispatchRecovery.Action
        let orders: [(ErrorState, Retry, ErrorState, Retry)] = [
            (staleEndpoint, .rebindEndpoint, cachedRejected, .refreshRejectedPassword),
            (cachedRejected, .refreshRejectedPassword, staleEndpoint, .rebindEndpoint)
        ]
        for (firstFailure, firstAction, nextFailure, nextAction) in orders {
            var budget = CredentialPreDispatchRecovery()
            try check(budget.next(method: "graphics_apply", failure: firstFailure) == firstAction, "first independently safe recovery runs")
            try check(budget.next(method: "graphics_apply", failure: firstFailure) == nil, "same cause cannot repeat")
            try check(budget.next(method: "graphics_apply", failure: nextFailure) == nextAction, "second safe cause works in either order")
            try check(budget.next(method: "graphics_apply", failure: nextFailure) == nil, "second cause cannot repeat")
        }
        var invalidRecovery = CredentialPreDispatchRecovery()
        try check(invalidRecovery.next(method: "graphics_apply", failure: ErrorState("SSH_AUTH_FAILED")) == nil,
                  "failure without pre-dispatch authentication proof cannot replay")
        try check(invalidRecovery.next(method: "graphics_apply", failure: ErrorState("SSH_CONNECTION_TIMEOUT",
                         details: cachedRejected.details)) == nil, "timeout cannot replay the operation")
        let hostKeyFailure = ErrorState("SSH_HOST_KEY_MISMATCH", details: cachedRejected.details)
        try check(invalidRecovery.next(method: "graphics_apply", failure: hostKeyFailure) == nil &&
                  !hostKeyFailure.offersCredentialSettings && !hostKeyFailure.resolvedByVerifiedSSHPassword,
                  "host identity failure never refreshes, prompts for, or clears a password")
        for language in ["en", "zh-CN"] {
            try check(hostKeyFailure.message(language) == NativeStrings.text("ui.credentials.sshHostIdentityFailed", language: language) &&
                      hostKeyFailure.message(language) != ErrorState("SSH_CONNECTION_REFUSED").message(language) &&
                      hostKeyFailure.message(language) != cachedRejected.message(language),
                      "host identity failure has distinct localized guidance: " + language)
        }
        for reason in ["selected_image_path_changed", "selected_image_file_changed"] {
            let changedImage = ErrorState("TARGET_CHANGED", details: ["reason": .string(reason)])
            for language in ["en", "zh-CN"] {
                try check(changedImage.message(language) == NativeStrings.text("ui.fx.imageSelectionChanged", language: language)
                          && changedImage.message(language) != ErrorState("UNKNOWN_FAILURE").message(language)
                          && !changedImage.offersCredentialSettings,
                          "image identity guard explains which selection to check: " + reason + " (" + language + ")")
            }
        }
        let prep = CredentialPreDispatchRecovery.preparationFailure(staleEndpoint)
        try check(prep.code == "CREDENTIAL_SCOPE_CHANGED" && prep.details["recovery"]?.text == "unchanged",
                  "failure while preparing a proven pre-dispatch retry preserves the unchanged environment")
        try check(cachedRejected.resolvedByVerifiedSSHPassword, "verified SSH password resolves its own failure")
        try check(!ErrorState("SUDO_AUTH_FAILED").resolvedByVerifiedSSHPassword &&
                  !ErrorState("AUTH_REQUIRED", details: ["credential_kind": .string("sudo_password")]).resolvedByVerifiedSSHPassword,
                  "verified SSH password never clears a prior sudo failure")
        try check(!staleEndpoint.resolvedByVerifiedSSHPassword, "password success does not clear unclassified target errors")
        try check(!ErrorState("SSH_AUTH_FAILED", details: ["password_challenged": .bool(false)]).offersCredentialSettings &&
                  cachedRejected.offersCredentialSettings, "do not offer password entry when no password was challenged")
        let image = UUID().uuidString, fixtureBoot = UUID().uuidString
        let mappedSSH: [String: JSONValue] = ["host": .string("127.0.0.1"), "username": .string("deck"),
                                               "port": .number(2222), "auth": .string("password")]
        let oldBinding: [String: JSONValue] = ["fx_running": .bool(true), "identity": .string("old-process-and-endpoint"),
            "disk_guid": .string(image), "disk_file_identity": .string("same-inode"), "ssh_image_identity": .string("same-open-image"),
            "persistence_identity": .string("same-image-and-user"), "official_account_key": .string("same-publisher-image"),
            "ssh_user": .string("deck"), "revision": .string("same-config"), "effective_ssh": .object(mappedSSH)]
        var fresh = oldBinding
        fresh["identity"] = .string("new-process-and-endpoint")
        fresh["guest_boot"] = .string(fixtureBoot)
        var updatedSSH = mappedSSH; updatedSSH["port"] = .number(2223)
        fresh["effective_ssh"] = .object(updatedSSH)
        try check(CredentialEndpointRebind.permits(oldBinding, fresh, expectedBoot: nil), "same attested disk and account allow a fresh listener")
        try check(CredentialEndpointRebind.permits(oldBinding, fresh, expectedBoot: fixtureBoot), "original boot is required when already bound")
        try check(!CredentialEndpointRebind.permits(oldBinding, fresh, expectedBoot: UUID().uuidString), "same disk does not rebind a boot-scoped operation across reboot")
        let priorBoot = UUID().uuidString
        try check(CredentialEndpointRebind.permits(oldBinding, fresh, expectedBoot: priorBoot, bootChanged: true),
                  "pre-dispatch boot rebind allows the same independently attested environment")
        try check(!CredentialEndpointRebind.permits(oldBinding, fresh, expectedBoot: fixtureBoot, bootChanged: true),
                  "explicit boot rebind rejects a conflicting observation")
        for field in ["disk_guid", "disk_file_identity", "ssh_image_identity", "persistence_identity",
                      "official_account_key", "ssh_user", "revision"] {
            var foreign = fresh; foreign[field] = .string("changed")
            try check(!CredentialEndpointRebind.permits(oldBinding, foreign, expectedBoot: nil), "rebind rejects changed " + field)
            foreign[field] = nil
            try check(!CredentialEndpointRebind.permits(oldBinding, foreign, expectedBoot: nil), "rebind rejects missing " + field)
        }
        var changedHost = fresh; updatedSSH["host"] = .string("different-host")
        changedHost["effective_ssh"] = .object(updatedSSH)
        try check(!CredentialEndpointRebind.permits(oldBinding, changedHost, expectedBoot: nil), "rebind cannot move a secret to another host")
        var unchanged = fresh; unchanged["identity"] = oldBinding["identity"]
        try check(!CredentialEndpointRebind.permits(oldBinding, unchanged, expectedBoot: nil), "rebind never retries an unchanged stale proof")
        let replacement = SessionCredentialManager()
        await replacement.prepare(for: "old-endpoint", savedTarget: "same-image-and-user")
        replacement.password = fake
        try replacement.bindGuest(fixtureBoot)
        await replacement.authenticated(.ssh, value: fake, target: "old-endpoint")
        await replacement.authenticated(.sudo, value: fake, target: "old-endpoint")
        await replacement.prepare(for: "new-endpoint", savedTarget: "same-image-and-user")
        try check(replacement.password == fake && replacement.guestBoot == nil &&
                  !replacement.reusable(.ssh) && !replacement.reusable(.sudo),
                  "new listener keeps same-disk input in memory, but no live authorization")
        let overlapping = CredentialRedactor(secrets: [String(fake.prefix(7)), fake, ""])
        try check(overlapping.text(fake) == "[REDACTED]", "longest overlapping secret is removed first")
        let unrelated = CredentialRedactor(secrets: [])
        try check(unrelated.text(fake) == fake, "shared patterns never retain earlier session credentials")
        let synthetic = ["api_key=\(fake)", "Authorization: bearer \(fake)", "https://name:\(fake)@example.invalid",
                         "-----BEGIN PRIVATE KEY-----\n\(fake)\n-----END PRIVATE KEY-----"]
        try check(synthetic.allSatisfy { !unrelated.text($0).contains(fake) }, "structured and multiline secrets remain masked")
        let sensitive = ["Password", "passphrase", "sudo_password", "token", "Authorization", "private_key", "access_token", "client_secret"]
        try check(sensitive.allSatisfy { unrelated.diagnostic([$0: .string(fake)])[$0] == .string("[REDACTED]") },
                  "diagnostics redact every sensitive key through the event filter")
        let redactor = CredentialRedactor(secrets: [fake])
        try check(!redactor.text(fake + " Authorization: Bearer " + fake).contains(fake), "secret and authorization redacted")
        let nested = redactor.event(["nested": .object(["password": .string(fake)]), "items": .array([.string(fake)])])
        let sample = ["value", "not", "in", "session"].joined(separator: "-")
        let sensitiveKeys = CredentialRedactor(secrets: []).event(["nested": .object(["token": .string(sample)])])
        try check(!CoreString.encode(sensitiveKeys).contains(sample), "nested sensitive-key values are redacted even if not in session")
        try check(!CoreString.encode(nested).contains(fake), "nested event redaction")
        try check(!CoreString.encode(redactor.diagnostic(["other": .object(["secret": .string(fake)])])).contains(fake), "nested diagnostic redaction")
        try check(!CredentialRedactor(secrets: []).text("{\"password\":\"" + fake + "\"}").contains(fake), "unregistered structured password redaction")
        print("\(count) session credential checks PASS (persistence disabled in these fixtures)")
    }
}
// Keep this executable independent of Native Core for the service-layer checks.
private enum CoreString {
 static func encode(_ value: [String: JSONValue]) -> String { String(decoding: (try? JSONEncoder().encode(value)) ?? Data(), as: UTF8.self) }
}

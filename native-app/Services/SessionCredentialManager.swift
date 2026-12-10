import Foundation
import Combine
import CryptoKit

enum CredentialKind: String, CaseIterable, Sendable {
    case ssh, sudo
    var bridgeField: String {
        switch self { case .ssh: return "password"; case .sudo: return "sudo_password" }
    }
}

enum SessionCredentialStatus: String { case notProvided, provided, verified, failed }
enum CredentialMode: String, CaseIterable {
    case automatic, manual
    var titleKey: String { self == .automatic ? "ui.credentials.mode.automatic" : "ui.credentials.mode.manual" }
}
enum CredentialSource: String {
    case none, official, manual
    var titleKey: String {
        switch self {
        case .none: return "ui.credentials.source.none"
        case .official: return "ui.credentials.source.official"
        case .manual: return "ui.credentials.source.manual"
        }
    }
}

/// A stale connection can be retried only on independently attested image and account data.
enum CredentialEndpointRebind {
    static let preDispatchReason = "credential_host_binding_changed_before_dispatch"

    static let preDispatchBootReason = "credential_guest_boot_changed_before_dispatch"

    static func permits(_ previous: [String: JSONValue], _ fresh: [String: JSONValue],
                        expectedBoot: String?, bootChanged: Bool = false) -> Bool {
        guard previous["fx_running"]?.boolean == true, fresh["fx_running"]?.boolean == true,
              let oldIdentity = previous["identity"]?.text, !oldIdentity.isEmpty,
              let newIdentity = fresh["identity"]?.text, !newIdentity.isEmpty, bootChanged || newIdentity != oldIdentity,
              let guid = previous["disk_guid"]?.text, UUID(uuidString: guid) != nil else { return false }
        for field in ["disk_guid", "disk_file_identity", "ssh_image_identity", "persistence_identity",
                      "official_account_key", "ssh_user", "revision"] {
            guard let old = previous[field]?.text, !old.isEmpty, fresh[field]?.text == old else { return false }
        }
        if bootChanged {
            guard let expectedBoot, UUID(uuidString: expectedBoot) != nil else { return false }
            if let freshBoot = fresh["guest_boot"]?.text {
                guard UUID(uuidString: freshBoot) != nil, freshBoot != expectedBoot else { return false }
            }
        } else if let expectedBoot {
            guard UUID(uuidString: expectedBoot) != nil, fresh["guest_boot"]?.text == expectedBoot else { return false }
        }
        guard var oldSSH = previous["effective_ssh"]?.object, var newSSH = fresh["effective_ssh"]?.object,
              let host = oldSSH["host"]?.text, ["127.0.0.1", "::1", "localhost"].contains(host),
              let oldPort = oldSSH.removeValue(forKey: "port")?.integer, (1024...65535).contains(oldPort),
              let newPort = newSSH.removeValue(forKey: "port")?.integer, (1024...65535).contains(newPort),
              oldSSH == newSSH else { return false }
        return true
    }
}

/// At most one retry per independently verified pre-dispatch failure, in either
/// order. No failure after an operation may have run can enter this budget.
struct CredentialPreDispatchRecovery {
    enum Action: Equatable { case rebindEndpoint, rebindBoot, refreshRejectedPassword }
    private var reboundEndpoint = false
    private var refreshedPassword = false

    /// Preparation happens only after a worker has proved it did not dispatch.
    /// Keep that proof if resolving the new connection/credential itself fails.
    static func preparationFailure(_ failure: ErrorState) -> ErrorState {
        var details = failure.details
        details["recovery"] = .string("unchanged")
        return ErrorState(failure.code, method: failure.method, details: details)
    }

    mutating func next(method: String, failure: ErrorState) -> Action? {
        let reason = failure.details["reason"]?.text
        if !reboundEndpoint, failure.code == "CREDENTIAL_SCOPE_CHANGED",
           reason == CredentialEndpointRebind.preDispatchReason || reason == CredentialEndpointRebind.preDispatchBootReason {
            reboundEndpoint = true
            return reason == CredentialEndpointRebind.preDispatchBootReason ? .rebindBoot : .rebindEndpoint
        }
        if !refreshedPassword, ["launch_game", "graphics_apply", "compatible_apply", "first_run_detect"].contains(method),
           failure.code == "SSH_AUTH_FAILED", failure.details["password_challenged"]?.boolean == true,
           reason == "password_rejected_before_operation" {
            refreshedPassword = true
            return .refreshRejectedPassword
        }
        return nil
    }
}

/// One opportunity per restored selection. Changing the selection invalidates
/// even an in-flight success; a failure must never resubmit a saved password.
struct StartupGameObservationAttempt {
    let root: String
    let fxFile: String
    private var attempted = false

    init(root: String, fxFile: String) {
        self.root = root
        self.fxFile = fxFile
    }

    func matches(selectedRoot: String?, selectedFile: String?) -> Bool {
        !root.isEmpty && !fxFile.isEmpty && root == selectedRoot && fxFile == selectedFile
    }

    mutating func take(selectedRoot: String?, selectedFile: String?) -> Bool {
        guard !attempted, matches(selectedRoot: selectedRoot, selectedFile: selectedFile) else { return false }
        attempted = true
        return true
    }
}

/// One owner for live credentials; optional installation-local encrypted persistence.
/// Clearing releases references; Swift String cannot promise physical-memory erasure.
@MainActor final class SessionCredentialManager: ObservableObject {
    private let store: SavedCredentialStore?
    private var savedTarget: String?
    var hasPersistenceTarget: Bool { savedTarget != nil }
    func matchesImage(_ image: String?) -> Bool { image != nil && savedTarget == image }
    private var restored = false
    private var legacyTarget: String?
    private var officialAttempt: String?
    private var officialRefreshAttempted = false
    private var rejectedAutomaticSecret: SHA256.Digest?
    @Published private(set) var source: CredentialSource = .none
    @Published private(set) var mode: CredentialMode
    @Published private(set) var saved: Set<CredentialKind> = []
    @Published private(set) var storageIssue = false
    init(store: SavedCredentialStore? = nil, mode: CredentialMode = .automatic) {
        self.store = store
        self.mode = mode
    }

    func setMode(_ mode: CredentialMode) {
        guard self.mode != mode else { return }
        clear()
        self.mode = mode
    }

    func shouldFetchOfficial(for target: String) -> Bool {
        loadManualIfNeeded()
        guard mode == .automatic, scope == target, password.isEmpty, officialAttempt != target else { return false }
        officialAttempt = target
        return true
    }

    /// Only call when the target's supplied password was explicitly rejected by SSH/sudo.
    /// Refused connections, host/Guest identity changes, and generic failures do not qualify.
    func beginOfficialRefresh(afterRejectionOf kind: CredentialKind, for target: String) -> Bool {
        // First-use official credentials are intentionally not saved before SSH
        // succeeds. A rejection on that exact provider reservation can still
        // refresh once, just as a rejection of a previously saved record can.
        let scopedOfficialSecret = source == .official && officialAttempt == target
        guard mode == .automatic, scope == target, savedTarget != nil, !officialRefreshAttempted,
              source != .none, !password.isEmpty, saved.contains(.ssh) || scopedOfficialSecret else { return false }
        officialRefreshAttempted = true
        officialAttempt = target
        rejectedAutomaticSecret = SHA256.hash(data: Data(password.utf8))
        reject(kind)
        // A rejected sudo password may still be a valid SSH password; keep the encrypted
        // SSH entry until the replacement succeeds, but don't resubmit it as sudo.
        password = ""
        rejected.insert(kind)
        source = .none
        restored = true
        return true
    }

    @discardableResult
    func useOfficial(_ secret: String, for target: String? = nil) -> Bool {
        guard !secret.isEmpty, target == nil || (scope == target && mode == .automatic && officialAttempt == target),
              rejectedAutomaticSecret != SHA256.hash(data: Data(secret.utf8)) else { return false }
        password = secret
        source = .official
        return true
    }

    func invalidateLiveAuthorization() { verified = []; guestBoot = nil }
    @Published var password = "" {
        didSet {
            if oldValue != password { verified = []; rejected = []; saved = [] }
        }
    }
    @Published var passphrase = "" {
        didSet {
            if oldValue != passphrase { verified.remove(.ssh); rejected.remove(.ssh) }
        }
    }
    @Published private(set) var rejected: Set<CredentialKind> = []
    @Published private var verified: Set<CredentialKind> = []
    private(set) var scope: String?
    private(set) var guestBoot: String?
    var isEmpty: Bool { password.isEmpty && passphrase.isEmpty }
    var redactor: CredentialRedactor { CredentialRedactor(secrets: [password, passphrase]) }

    func status(_ kind: CredentialKind) -> SessionCredentialStatus {
        if rejected.contains(kind) { return .failed }
        if reusable(kind) { return .verified }
        return password.isEmpty && !(kind == .ssh && !passphrase.isEmpty) ? .notProvided : .provided
    }

    func prepare(for target: String, savedTarget: String? = nil, legacyTarget: String? = nil, restoreManual: Bool = true) async {
        if let scope, scope != target || self.savedTarget != savedTarget {
            if matchesImage(savedTarget) {
                // A new process gets new authorization. The disk-bound secret can be reused.
                invalidateLiveAuthorization()
                rejected = []
                if (source == .official && !password.isEmpty) || (officialRefreshAttempted && officialAttempt == scope) {
                    // Continue an in-flight refresh across an attested binding change;
                    // do not create a new reservation or discard its rejected digest.
                    officialAttempt = target
                }
            } else {
                clear()
            }
        }
        scope = target
        self.savedTarget = savedTarget
        self.legacyTarget = legacyTarget
        if restoreManual { loadManualIfNeeded() }
    }

    /// Exact current image/account scope only. Passive startup must not migrate
    /// legacy records, reset a rejection, fetch official credentials, or mark
    /// anything authenticated in the credential manager.
    func savedSSHForReadOnlyObservation(scope: String) -> String? {
        guard !scope.isEmpty, rejected.isEmpty, let store else { return nil }
        return try? store.load(scope: scope, kind: .ssh)
    }

    func loadManualIfNeeded() {
        guard !restored, password.isEmpty, let store, let savedTarget else { return }
        do {
            if let value = try store.load(scope: savedTarget, kind: .ssh) {
                password = value
                source = .manual
                saved = [.ssh]
            } else if let legacyTarget, let value = try store.load(scope: legacyTarget, kind: .ssh) {
                password = value
                source = .manual
            }
            restored = true
            storageIssue = false
        } catch { storageIssue = true }
    }
    /// One fallback after official authentication fails. Reading a saved password
    /// never grants authorization or evicts the record on behalf of the FX provider.
    func useSavedPasswordAfterOfficialRejection() -> Bool {
        guard mode == .automatic, source == .official, !officialRefreshAttempted else { return false }
        let rejectedPassword = password
        password = ""
        source = .none
        restored = false
        loadManualIfNeeded()
        if source == .manual, password != rejectedPassword { return true }
        password = ""; source = .none
        return false
    }

    func bindGuest(_ boot: String?) throws {
        if let guestBoot, boot != guestBoot {
            clear(); throw ErrorState("CREDENTIAL_SCOPE_CHANGED")
        }
        if let boot { guestBoot = boot }
    }
    /// Use only after a fresh identity probe has attested the same scoped disk.
    func observeGuest(_ boot: String) throws {
        guard hasPersistenceTarget, UUID(uuidString: boot) != nil else {
            try bindGuest(boot)
            return
        }
        if guestBoot != boot { verified = []; rejected.remove(.sudo) }
        guestBoot = boot
    }

    /// Called only for the configuration reply of a user-approved, identity-verified reboot.
    /// Retains process-memory input while revoking all old live authorization.
    func acceptExpectedReboot(from old: String, to new: String, target: String, reboundTarget: String? = nil) throws {
        guard scope == target, guestBoot == old, old != new, UUID(uuidString: new) != nil else {
            clear(); throw ErrorState("CREDENTIAL_SCOPE_CHANGED")
        }
        verified = []; guestBoot = new
        if let reboundTarget { scope = reboundTarget }
    }
    func parameters(for target: String) throws -> [String: JSONValue] {
        if let scope, scope != target { clear(); throw ErrorState("CREDENTIAL_SCOPE_CHANGED") }
        scope = target
        var result: [String: JSONValue] = [:]
        if !password.isEmpty { result["password"] = .string(password) }
        if !passphrase.isEmpty { result["passphrase"] = .string(passphrase) }
        if !password.isEmpty && !rejected.contains(.sudo) { result["sudo_password"] = .string(password) }
        if let guestBoot { result["credential_guest_boot"] = .string(guestBoot) }
        return result
    }

    func authenticated(_ kind: CredentialKind, value: String, target: String) async {
        guard scope == target, !value.isEmpty, password == value else { return }
        verified.insert(kind); rejected.remove(kind)
        if (source != .official || kind == .ssh || verified.contains(.ssh)),
           !saved.contains(.ssh), let store, let savedTarget {
            do { try store.save(value, scope: savedTarget, kind: .ssh); saved = [.ssh]; storageIssue = false }
            catch { storageIssue = true }
        }
    }

    func acceptSharedPassword(_ value: String, target: String) async {
        guard scope == target, !value.isEmpty else { return }
        password = value
        source = .manual
        rejected.remove(.sudo)
        await authenticated(.ssh, value: value, target: target)
    }

    func reusable(_ kind: CredentialKind) -> Bool { !password.isEmpty && verified.contains(kind) }

    func reject(_ kind: CredentialKind) {
        if kind == .ssh {
            let previousSource = source
            let wasCanonicalSavedValue = saved.contains(.ssh)
            restored = previousSource != .official || wasCanonicalSavedValue
            password = ""; passphrase = ""; verified = []; source = .none
            if previousSource != .official || wasCanonicalSavedValue, let store {
                do {
                    if let savedTarget { try store.remove(scope: savedTarget, kind: .ssh) }
                    if let legacyTarget { try store.remove(scope: legacyTarget, kind: .ssh) }
                    storageIssue = false
                } catch { storageIssue = true }
            }
        } else {
            verified.remove(.sudo)
        }
        rejected.insert(kind)
    }

    func forgetSaved() {
        var failed = false
        if let store, let savedTarget {
            for kind in CredentialKind.allCases {
                do {
                    try store.remove(scope: savedTarget, kind: kind)
                    if let legacyTarget { try store.remove(scope: legacyTarget, kind: kind) }
                }
                catch { failed = true }
            }
        }
        clear()
        storageIssue = failed
    }

    func clear() {
        password = ""; passphrase = ""
        verified = []; rejected = []; scope = nil; guestBoot = nil; savedTarget = nil; restored = false; saved = []
        storageIssue = false; source = .none; legacyTarget = nil; officialAttempt = nil
        officialRefreshAttempted = false; rejectedAutomaticSecret = nil
    }
}

struct CredentialRedactor: Sendable {
    let secrets: [String]
    func text(_ input: String) -> String {
        var value = input
        for secret in secrets.filter({ !$0.isEmpty }).sorted(by: { $0.count > $1.count }) {
            value = value.replacingOccurrences(of: secret, with: "[REDACTED]")
        }
        for pattern in [
            "(?s)-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----.*?(?:-----END [A-Z0-9 ]*PRIVATE KEY-----|$)",
            "(?im)(authorization[\\\"']?\\s*[:=]\\s*)[^\\r\\n]+",
            "(?i)((?:password|passphrase|sudo_password|private[_-]?key|api[_-]?key|access[_-]?token|token|client[_-]?secret)[\\\"']?\\s*[:=]\\s*)(?:\\\"[^\\\"]*\\\"|'[^']*'|[^\\s,;}]+)",
            "(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})",
            "(?i)(https?://)[^\\s/@:]+:[^\\s/@]+@"
        ] {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            value = regex.stringByReplacingMatches(in: value, range: NSRange(value.startIndex..., in: value), withTemplate: "[REDACTED]")
        }
        return value
    }
    private func scrub(_ value: JSONValue) -> JSONValue {
        switch value {
        case .string(let value): return .string(text(value))
        case .object(let value): return .object(event(value))
        case .array(let values): return .array(values.map(scrub))
        default: return value
        }
    }
    func event(_ input: [String: JSONValue]) -> [String: JSONValue] {
        input.reduce(into: [:]) { result, entry in
            let sensitive = ["password", "passphrase", "sudo_password", "token", "authorization", "private_key", "access_token", "client_secret"].contains(entry.key.lowercased())
            result[entry.key] = sensitive ? .string("[REDACTED]") : scrub(entry.value)
        }
    }
    func diagnostic(_ input: [String: JSONValue]) -> [String: JSONValue] {
        var result = event(input)
        for key in input.keys where ["password", "passphrase", "sudo_password", "token", "authorization", "private_key"].contains(key.lowercased()) {
            result[key] = .string("[REDACTED]")
        }
        if let change = input["change"], containsSecret(change) {
            result.removeValue(forKey: "change")
            result["summary"] = .string("[REDACTED]")
        }
        return result
    }
    func containsSecret(_ value: JSONValue) -> Bool {
        switch value {
        case .string(let text):
            return secrets.contains(where: { $0.count >= 4 && text.contains($0) }) || CredentialRedactor(secrets: []).text(text) != text
        case .array(let items): return items.contains(where: containsSecret)
        case .object(let object): return object.values.contains(where: containsSecret)
        default: return false
        }
    }
}

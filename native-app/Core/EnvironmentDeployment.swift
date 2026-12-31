import Foundation
import Darwin

// Versioned policy is bundled, never inferred from a single historical fingerprint.
enum DeploymentState: String, Codable, CaseIterable {
    case Rebooting, Reconnecting, CheckingSteam, NotChecked, Checking, Ready, NeedsConfiguration, AwaitingAuthorization, Deploying, Verifying
    case Completed, Failed, RecoveryRequired, Unsupported
}
enum Requirement: String, Codable { case REQUIRED, CONDITIONAL, OPTIONAL, UNKNOWN }
struct EnvironmentProfile: Codable {
    let dx11ConfigurationRevision: Int?
    let id: String
    let version: Int, fx: [String], steamOS: [String], architecture: String, appID: String
    let fexVersion: String, protonVersion: String, vulkan: String
    let launchOptions: [String: String]
    let requirements: [String: Requirement]
    let artifacts: [ApprovedArtifact]
    let networkCandidates: [String], sources: [String], licenses: [String], testedScope: [String]
    static func load(_ url: URL) throws -> EnvironmentProfile {
        let data = try Data(contentsOf: url)
        guard data.count < 1_048_576 else { throw CoreError("PROFILE_INVALID") }
        let p = try JSONDecoder().decode(Self.self, from: data)
        guard p.version == 1, p.appID == "553850", p.architecture == "aarch64", !p.fx.isEmpty,
              p.requirements["fex"] != nil, p.requirements["proton"] != nil else { throw CoreError("PROFILE_INVALID") }
        guard p.fx == [FXSupport.minimum], (p.dx11ConfigurationRevision ?? 0) > 0 else {
            throw CoreError("PROFILE_INVALID")
        }
        for artifact in p.artifacts { try artifact.validate() }
        return p
    }
    static func bundled(forFXVersion fxVersion: String? = nil) throws -> EnvironmentProfile {
        guard let url = Bundle.main.url(forResource: "environment-profile-v1", withExtension: "json") else { throw CoreError("PROFILE_INVALID") }
        if let fxVersion, !FXSupport.accepts(fxVersion) { throw CoreError("FX_UPDATE_REQUIRED") }
        return try load(url)
    }
}
struct ApprovedArtifact: Codable {
    let component: String, version: String, source: String, license: String, buildRecord: String
    let archiveSHA256: String, files: [String: String]
    func validate() throws {
        guard ["fex", "proton"].contains(component), source.hasPrefix("https://"), !license.isEmpty,
              !buildRecord.isEmpty, Self.hash(archiveSHA256), !files.isEmpty,
              files.allSatisfy({ Self.safe($0.key) && Self.hash($0.value) }) else { throw CoreError("ARTIFACT_UNAPPROVED") }
    }
    static func hash(_ text: String) -> Bool { text.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil }
    static func safe(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0 == ".." || $0 == "." || $0.isEmpty }) && !path.contains("\n") && !path.contains("\\")
    }
    /// Validate the entire imported payload, including extra/mixed files. Symlinks need an
    /// explicitly reviewed package format; this importer rejects them rather than follows them.
    func verify(directory: URL, archive: URL) throws {
        try validate()
        guard try CoreHash.sha256File(archive, limit: Int.max) == archiveSHA256 else { throw CoreError("ARTIFACT_HASH") }
        guard let iterator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey]) else { throw CoreError("ARTIFACT_HASH") }
        var actual: [String: String] = [:]
        for case let url as URL in iterator {
            let v = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard v.isSymbolicLink != true else { throw CoreError("UNSAFE_PATH") }
            if v.isRegularFile == true {
                let root = directory.resolvingSymlinksInPath().path
                let canonical = url.resolvingSymlinksInPath().path
                guard canonical.hasPrefix(root + "/") else { throw CoreError("UNSAFE_PATH") }
                let relative = String(canonical.dropFirst(root.count + 1))
                guard files[relative] != nil else { throw CoreError("ARTIFACT_HASH") }
                actual[relative] = try CoreHash.sha256File(url, limit: Int.max)
            }
        }
        guard actual == files else { throw CoreError("ARTIFACT_HASH") }
    }
}
struct DeploymentSnapshot: Codable, Equatable {
    var target: String, boot: String, revision: String, fxVersion: String, osVersion: String, architecture: String
    var steamRunning: Bool, gameRunning: Bool, freeBytes: Int64
    var facts: [String: String]
    var values: [String: String]

    func matchesGame(in prior: Self) -> Bool {
        guard prior.facts["game_build_state"] != nil else { return true }
        return ["game_build_state", "game_build", "game_library", "game_library_count"].allSatisfy {
            facts[$0] == prior.facts[$0]
        }
    }
}
enum DeploymentObservation { case advisory, passed, found, unverified, blocked, unchanged, change }
struct DeploymentOperation: Codable, Identifiable, Equatable {
    let id: String, component: String, currentVersion: String, targetVersion: String
    let changes: [String: String], permission: String, estimatedBytes: Int64, needsRestart: Bool
    let backupLocation: String, rollback: String, verification: String
    let requirement: Requirement, blocked: String?
    var requiresStoppedSteam: Bool { !["ipv6", "launch", "tool"].contains(component) && !(component == "proton" && changes["proton_package"] != nil) }
    var observation: DeploymentObservation {
        if component == "ipv6", !detectionPassed { return .advisory }
        if detectionPassed { return .passed }
        if ["fex", "proton"].contains(component), currentVersion == "present" { return .found }
        if currentVersion == "UNKNOWN", changes.isEmpty { return .unverified }
        if blocked != nil { return .blocked }
        return changes.isEmpty ? .unchanged : .change
    }
    var warning: Bool {
        component == "ipv6" && !detectionPassed || (blocked != nil && !detectionPassed && currentVersion != "present" && currentVersion != "UNKNOWN")
    }
    var advisory: Bool { component == "ipv6" }
    // A successful bounded observation is independent of permission to deploy changes.
    var detectionPassed: Bool {
        if component == "tool" && currentVersion == "user_selection" { return true }
        if ["fex", "proton"].contains(component) && currentVersion == "verified" { return true }
        return ["steam", "game", "vulkan", "kosmickrisp", "network", "gvproxy", "ipv4", "ipv6", "launch"].contains(component)
            && ["present", "configured", "available"].contains(currentVersion)
    }
}
struct DeploymentPlan: Codable {
    let id: UUID, profileID: String, profileVersion: Int, snapshot: DeploymentSnapshot
    let operations: [DeploymentOperation]
    static func decode(_ raw: JSONValue) throws -> Self {
        try JSONDecoder().decode(Self.self, from: JSONEncoder().encode(raw))
    }

    func encoded() throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(self))
    }

    var executable: [DeploymentOperation] { operations.filter { !$0.advisory && $0.blocked == nil && !$0.changes.isEmpty && !(snapshot.steamRunning && $0.requiresStoppedSteam) } }
    /// The graphics transaction owns the title mapping, including a missing
    /// mapping. A DX11 repair must not install or select the unused DX12 tool.
    func forEnvironmentRepair(_ mode: GraphicsMode) -> Self {
        Self(id: id, profileID: profileID, profileVersion: profileVersion, snapshot: snapshot,
             operations: operations.filter { $0.component != "tool" && !(mode == .dx11 && $0.component == "proton") })
    }
    /// A launch-options-only change does not replace any DX11 files. A reboot,
    /// title update or changed mapping invalidates the earlier component check.
    func preservesDX11Files(after next: DeploymentSnapshot) -> Bool {
        executable.map(\.component) == ["launch"] && !executable.contains(where: \.needsRestart) &&
            !next.gameRunning && EnvironmentDeploymentService.identity(next, snapshot) &&
            next.facts["game_manifest_hash"] != nil && next.facts["game_manifest_hash"] == snapshot.facts["game_manifest_hash"] &&
            next.matchesGame(in: snapshot) && next.values["tool"] == snapshot.values["tool"] &&
            next.facts["graphics_backend"] == snapshot.facts["graphics_backend"]
    }
    func setupObservationVerified(_ operation: DeploymentOperation) -> Bool {
        guard operation.blocked == nil, operation.changes.isEmpty else { return false }
        if operation.component == "fex" {
            return ["normal", "compatible"].contains(operation.currentVersion) && snapshot.facts["fex_runtime"] == "ready"
        }
        return operation.detectionPassed
    }
    private var setupOperations: [DeploymentOperation] {
        operations.filter { !$0.advisory && $0.component != "game" }
    }
    /// Setup is useful before Steam installs the game, but a launch action
    /// must not start provisioning in place of a known missing executable.
    var observedMissingGameBlocker: DeploymentOperation? {
        guard snapshot.facts["game"] == "missing" else { return nil }
        return operations.first { $0.component == "game" && $0.blocked == "GAME_INSTALL_REQUIRED" }
    }

    var firstUnverifiedSetupOperation: DeploymentOperation? {
        setupOperations.first { !setupObservationVerified($0) }
    }
    func firstUnverifiedCheckOperation(mode: GraphicsMode) -> DeploymentOperation? {
        setupOperations.first { operation in
            // Transport is already authenticated here. Advisory Internet or
            // driver telemetry is not additional permission for maintenance.
            if ["network", "ipv4", "gvproxy", "kosmickrisp"].contains(operation.component) { return false }
            if operation.component == "vulkan", mode == .dx11, snapshot.facts["graphics_backend"] == "dxmt" { return false }
            return !setupObservationVerified(operation)
        }
    }
    /// Re-check the post-deployment snapshot before admitting a launch or saving a ready receipt.
    func verificationFailure(launchGame: Bool, explicitCheck: Bool, mode: GraphicsMode,
                             enteringGraphics: Bool = false) -> ErrorState? {
        if let pending = executable.first {
            return ErrorState("VERIFY_FAILED", details: ["component": .string(pending.component)])
        }
        // On a mode change the pre-switch VM can still be running DXMT.
        // The transaction verifies the actual backend, mapping and title
        // options after the authenticated reboot, even without a live CDP API.
        if enteringGraphics && !explicitCheck {
            if let blocked = operations.first(where: {
                (["fex", "proton", "steam"].contains($0.component) || (launchGame && $0.component == "game")) &&
                    $0.blocked != nil || $0.blocked == "LAUNCH_OPTIONS_CONFLICT"
            }) { return ErrorState(blocked.blocked ?? "VERIFY_FAILED", details: ["component": .string(blocked.component)]) }
            return nil
        }
        if launchGame, let blocked = operations.first(where: {
            ["fex", "proton", "tool", "launch", "steam", "game"].contains($0.component) && $0.blocked != nil
        }) { return ErrorState(blocked.blocked ?? "VERIFY_FAILED", details: ["component": .string(blocked.component)]) }
        guard !launchGame else { return nil }
        if let unverified = explicitCheck ? firstUnverifiedCheckOperation(mode: mode) : firstUnverifiedSetupOperation {
            return ErrorState(unverified.blocked ?? "VERIFY_FAILED",
                             details: ["component": .string(unverified.component),
                                       "reason": .string("unverified_" + unverified.component)])
        }
        return nil
    }

    var detectionState: DeploymentState {
        let required = setupOperations
        if !required.isEmpty && required.allSatisfy({ $0.blocked == "UNSUPPORTED" }) { return .Unsupported }
        return required.allSatisfy { setupObservationVerified($0) } ? .Ready : .NeedsConfiguration
    }
}
enum DeploymentPlanBuilder {
    static func build(_ snapshot: DeploymentSnapshot, profile: EnvironmentProfile) -> DeploymentPlan {
        var ops: [DeploymentOperation] = []
        func add(_ component: String, target: String, changes: [String: String] = [:], block: String? = nil, restart: Bool = false, bytes: Int64 = 0, observed: String? = nil) {
            ops.append(.init(id: component, component: component, currentVersion: observed ?? snapshot.facts[component] ?? "UNKNOWN",
                             targetVersion: target, changes: changes, permission: component == "network" ? "Guest sudo" : "user",
                             estimatedBytes: bytes, needsRestart: restart, backupLocation: "receipt/" + component,
                             rollback: "compare_current_then_restore_receipt", verification: "read_back_and_compare",
                             requirement: profile.requirements[component] ?? .UNKNOWN, blocked: block))
        }
        // The historical baseline is evidence, not a version allowlist. These scoped
        // transactions validate architecture, exact package contents and live Steam APIs.
        let baselineApplicable = profile.architecture == snapshot.architecture && FXSupport.accepts(snapshot.fxVersion)
        for (component, version) in [("fex", profile.fexVersion), ("proton", profile.protonVersion)] {
            let verified = snapshot.facts[component + "_manifest"] == "verified" || (component == "fex" && snapshot.facts["fex_runtime"] == "ready")
            let artifact = profile.artifacts.first { $0.component == component && $0.version == version }
            if component == "fex", let status = snapshot.facts["fex_status"] {
                add(component, target: version, block: ["normal", "compatible"].contains(status) ? nil : snapshot.facts["fex_reason"] ?? "FEX_RUNTIME_FAILED", observed: status)
            } else if component == "proton", (snapshot.values["proton_package"] == "missing" || ProtonJERelease.damagedState(snapshot.values["proton_package"])), version == ProtonJERelease.version {
                add(component, target: version, changes: ["proton_package": ProtonJERelease.digest], restart: true, bytes: 4 * 1_073_741_824)
            } else if component == "proton", snapshot.values["proton_package"] == "unknown" {
                let reason = snapshot.facts["proton_reason"]
                let code = reason == "unrecognized_identity" ? "ARTIFACT_UNAPPROVED" :
                    reason == "inventory_unavailable" ? "ENVIRONMENT_DETECTION_FAILED" : "COMPONENT_CONFLICT"
                add(component, target: version, block: code)
            } else {
                add(component, target: version, block: verified ? nil : artifact == nil ? "ARTIFACT_UNAPPROVED" : "ARTIFACT_IMPORT_REQUIRED", observed: verified ? "verified" : nil)
            }
        }
        for component in ["steam", "game", "vulkan", "kosmickrisp", "network", "gvproxy", "ipv4", "ipv6"] {
            let fact = snapshot.facts[component] ?? "UNKNOWN"
            add(component, target: component == "vulkan" ? profile.vulkan : "detect", block: component == "game" && fact == "missing" ? "GAME_INSTALL_REQUIRED" :
                (component == "ipv6" || fact == "UNKNOWN" || ["present", "configured", "available"].contains(fact) ? nil : "USER_ACTION_REQUIRED"))
        }
        // The runtime can be prepared before a Steam account installs the game.
        // Apply per-game settings when Steam can observe the installed game.
        if snapshot.facts["game"] != "missing" {
            do {
                let before = snapshot.values["launch"] ?? ""
                var managed = profile.launchOptions
                if let emulator = snapshot.facts["fex_managed_emulator"], emulator.hasSuffix("/HD2FXLauncher/compatibility/FEX-RF/emulator.json") {
                    managed["PRESSURE_VESSEL_EMULATOR"] = emulator
                }
                let after = try LaunchOptionsAdapter.merge(LaunchOptionsAdapter.migrateLegacyProxy(before), managed: managed)
                var changes = before == after ? [:] : ["launch": after]
                if !changes.isEmpty, snapshot.values["launch_present"] != nil { changes["launch_present"] = "true" }
                add("launch", target: "profile-v1", changes: changes, block: snapshot.values["launch"] == nil ? "USER_ACTION_REQUIRED" : snapshot.steamRunning && snapshot.facts["steam_api"] != "available" ? "STEAM_API_UNAVAILABLE" : nil,
                    restart: !changes.isEmpty && snapshot.facts["fex_managed_emulator"] != nil, observed: snapshot.values["launch"] != nil && changes.isEmpty ? "configured" : nil)
            } catch { add("launch", target: "profile-v1", block: "LAUNCH_OPTIONS_CONFLICT") }
            let tool = snapshot.values["tool"]
            if let tool, !tool.isEmpty, tool != profile.protonVersion {
                add("tool", target: tool, observed: "user_selection")
            } else if tool != profile.protonVersion {
                var changes = ["tool": profile.protonVersion]
                if snapshot.values["tool_present"] != nil { changes["tool_present"] = "true" }
                let installing = (snapshot.values["proton_package"] == "missing" || ProtonJERelease.damagedState(snapshot.values["proton_package"])) && profile.protonVersion == ProtonJERelease.version
                let verified = snapshot.facts["proton_manifest"] == "verified"
                let toolOnline = snapshot.facts["steam_tool_api"] == "available"
                let block = snapshot.values["tool"] == nil ? "STEAM_TOOL_READ_FAILED" :
                    !verified && !installing ? "ARTIFACT_UNAPPROVED" :
                    snapshot.steamRunning && !toolOnline ? "STEAM_TOOL_API_UNAVAILABLE" : nil
                add("tool", target: profile.protonVersion, changes: changes, block: block,
                    restart: snapshot.steamRunning && snapshot.facts["restart_completed"] != "true")
            }
        }
        if !baselineApplicable {
            ops = ops.map { $0.detectionPassed ? $0 : .init(id: $0.id, component: $0.component, currentVersion: $0.currentVersion, targetVersion: $0.targetVersion,
                                 changes: $0.changes, permission: $0.permission, estimatedBytes: $0.estimatedBytes, needsRestart: $0.needsRestart,
                                 backupLocation: $0.backupLocation, rollback: $0.rollback, verification: $0.verification,
                                 requirement: $0.requirement, blocked: "UNSUPPORTED") }
        }
        return .init(id: UUID(), profileID: profile.id, profileVersion: profile.version, snapshot: snapshot, operations: ops)
    }
}

/// Only leading simple assignments are managed. Shell operators/quoted variables remain
/// untouched; duplicate/conflicting managed assignments stop the transaction.
enum LaunchOptionsAdapter {
    static func migrateLegacyProxy(_ options: String) -> String {
        let assignment = " https_proxy=http://192.168.127.254:7890"
        let template = "VKD3D_CONFIG=single_queue" + assignment
            + " FEX_NEEDSSECCOMP=1 FEX_DISKCACHE=0 WINEDEBUG=-all PROTON_USE_XALIA=0"
            + " PROTON_LOG=1 PROTON_LOG_DIR=/tmp taskset -c $(cat /sys/devices/system/cpu/online) %command%"
        guard options == template || options.hasPrefix(template + " ") || options.hasPrefix(template + "\t"),
              let occurrence = options.range(of: assignment) else { return options }
        return options.replacingCharacters(in: occurrence, with: "")
    }

    static func merge(_ original: String, managed: [String: String]) throws -> String {
        guard original.utf8.count < 16384, !original.contains("\n"), !original.contains("\r"),
              !CoreRedaction.containsSecret(original) else { throw CoreError("LAUNCH_OPTIONS_CONFLICT") }
        var rest = original[...], prefix: [String] = [], seen = Set<String>()
        while !rest.isEmpty {
            rest = rest.drop(while: { $0 == " " || $0 == "\t" })
            guard let eq = rest.firstIndex(of: "=") else { break }
            let name = String(rest[..<eq])
            guard name.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil else { break }
            let end = rest.firstIndex(where: { $0 == " " || $0 == "\t" }) ?? rest.endIndex
            let token = String(rest[..<end])
            guard token.range(of: "^[A-Za-z_][A-Za-z0-9_]*=[A-Za-z0-9_./,:+-]*$", options: .regularExpression) != nil else {
                if managed[name] != nil { throw CoreError("LAUNCH_OPTIONS_CONFLICT") }; break
            }
            if let desired = managed[name] {
                guard seen.insert(name).inserted, token == name + "=" + desired else { throw CoreError("LAUNCH_OPTIONS_CONFLICT") }
            }
            prefix.append(token); rest = rest[end...]
        }
        let suffix = String(rest)
        for name in managed.keys where suffix.range(of: "\\b" + NSRegularExpression.escapedPattern(for: name) + "=", options: .regularExpression) != nil { throw CoreError("LAUNCH_OPTIONS_CONFLICT") }
        let additions = managed.keys.sorted().filter { !seen.contains($0) }.map { $0 + "=" + managed[$0]! }
        if additions.isEmpty { return original }
        let command = suffix.isEmpty ? "%command%" : suffix
        guard command.components(separatedBy: "%command%").count == 2 else { throw CoreError("LAUNCH_OPTIONS_CONFLICT") }
        return (prefix + additions + [command]).joined(separator: " ")
    }
}

protocol DeploymentBackend: AnyObject {
    func snapshot() throws -> DeploymentSnapshot
    /// Compare-and-swap must recheck target identity, processes, complete revision and original
    /// values on the destination immediately before its atomic replacement.
    func replace(_ changes: [String: String], expected: DeploymentSnapshot) throws
}
struct DeploymentReceipt: Codable, Identifiable {
    var id: UUID, plan: DeploymentPlan, state: DeploymentState, applied: [String], pending: String?, failure: String?
    var restored: Bool? = nil
}

/// A preview contains only step identifiers and a fingerprint of the existing
/// private backup. It can never supply original values to a recovery write.
struct DeploymentRecovery: Equatable, Codable {
    let id: UUID?
    let steps: [String]
    let fingerprint: String
    static let blocked = Self(id: nil, steps: [], fingerprint: "")

    static func decode(_ value: JSONValue?) -> Self? {
        guard let value else { return nil }
        return (try? JSONDecoder().decode(Self.self, from: JSONEncoder().encode(value))) ?? .blocked
    }
}
struct DeploymentReceiptEnvelope: Codable { let version: Int; let sha256: String; let receipt: DeploymentReceipt }
final class DeploymentReceiptStore {
    let directory: URL
    init(directory: URL) { self.directory = directory }
    var writeLock: URL {
        // Keep transactions private, but coordinate with the already-installed Stable.
        // Test and explicit isolated stores retain their original lock namespace.
        if LauncherDistribution.isBeta,
           directory == CoreFS.nativeData().appendingPathComponent("environment-deployments", isDirectory: true),
           ProcessInfo.processInfo.environment["HD2FX_NATIVE_TEST_ROOT"] == nil {
            return CoreFS.stableAppSupport().appendingPathComponent("native/environment-deployments/.deployment.lock")
        }
        return directory.appendingPathComponent(".deployment.lock")
    }
    func save(_ receipt: DeploymentReceipt) throws {
        try CoreFS.ensurePrivateDirectory(directory)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        let digest = CoreHash.sha256(try encoder.encode(receipt))
        let envelope = DeploymentReceiptEnvelope(version: 1, sha256: digest, receipt: receipt)
        let file = directory.appendingPathComponent(receipt.id.uuidString + ".json")
        try CoreFS.atomicWrite(try encoder.encode(envelope), to: file)
        let handle = try FileHandle(forWritingTo: file); defer { try? handle.close() }; try handle.synchronize()
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw CoreError("WRITE_FAILED") }; defer { close(fd) }
        guard fsync(fd) == 0 else { throw CoreError("WRITE_FAILED") }
    }
    func read(_ id: UUID) throws -> DeploymentReceipt {
        let file = directory.appendingPathComponent(id.uuidString + ".json")
        guard !FileManager.default.isSymbolicLink(atPath: file.path) else { throw CoreError("UNSAFE_PATH") }
        let data = try Data(contentsOf: file)
        guard data.count < 4 * 1_048_576 else { throw CoreError("OUTPUT_LIMIT") }
        let envelope = try JSONDecoder().decode(DeploymentReceiptEnvelope.self, from: data)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard envelope.version == 1, envelope.receipt.id == id,
              CoreHash.sha256(try encoder.encode(envelope.receipt)) == envelope.sha256 else { throw CoreError("RECEIPT_INVALID") }
        return envelope.receipt
    }
    func list() throws -> [DeploymentReceipt] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: directory.path).compactMap { name in
            guard let id = UUID(uuidString: String(name.dropLast(5))), name.hasSuffix(".json") else { return nil }
            return try read(id)
        }.sorted { $0.id.uuidString < $1.id.uuidString }
    }
}
final class EnvironmentDeploymentService {
    let backend: DeploymentBackend, receipts: DeploymentReceiptStore
    init(backend: DeploymentBackend, receipts: DeploymentReceiptStore) { self.backend = backend; self.receipts = receipts }
    static func identity(_ a: DeploymentSnapshot, _ b: DeploymentSnapshot) -> Bool {
        a.target == b.target && a.boot == b.boot && a.fxVersion == b.fxVersion && a.osVersion == b.osVersion && a.architecture == b.architecture
    }
    static func idle(_ live: DeploymentSnapshot, requiresStoppedSteam: Bool = true) throws {
        guard !live.gameRunning else { throw CoreError("GAME_RUNNING") }
        guard !requiresStoppedSteam || !live.steamRunning else { throw CoreError("STEAM_RUNNING") }
    }
    func recoveryCandidate(for live: DeploymentSnapshot) throws -> DeploymentRecovery? {
        let pending = try receipts.list().filter { [.Deploying, .Verifying, .RecoveryRequired].contains($0.state) }
        guard !pending.isEmpty else { return nil }
        guard pending.count == 1, let receipt = pending.first, !live.gameRunning else { return .blocked }
        let original = receipt.plan.snapshot
        guard Self.identity(live, original), live.matchesGame(in: original),
              ["machine_id", "fx_path", "fx_executable_sha256", "ssh_connection"].allSatisfy({
                  original.facts[$0]?.isEmpty == false && live.facts[$0] == original.facts[$0]
              }) else { return .blocked }
        let steps = Set(receipt.applied + [receipt.pending].compactMap { $0 })
        let affected = receipt.plan.executable.filter { steps.contains($0.id) }
        guard !steps.isEmpty, steps.count == affected.count,
              affected.allSatisfy({ op in
                  let allowed: Set<String>
                  switch op.component {
                  case "launch": allowed = ["launch", "launch_present"]
                  case "tool": allowed = ["tool", "tool_present"]
                  case "proton": allowed = ["proton_package"]
                  default: return false
                  }
                  guard op.component == op.id, Set(op.changes.keys).isSubset(of: allowed),
                        !op.requiresStoppedSteam || !live.steamRunning,
                        !(op.component == "tool" && live.steamRunning && receipt.failure == "STEAM_TOOL_UNCONFIRMED")
                  else { return false }
                  return op.changes.allSatisfy { key, desired in
                      guard let prior = original.values[key], let now = live.values[key] else { return false }
                      return now == prior || now == desired
                  }
              }) else { return .blocked }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return .init(id: receipt.id, steps: steps.sorted(), fingerprint: CoreHash.sha256(try encoder.encode(receipt)))
    }

    func recoverReviewed(_ preview: DeploymentRecovery, expected: DeploymentSnapshot,
                         beforeWrite: () throws -> Void) throws -> DeploymentReceipt {
        let lock = try CoreFileLock.acquire(receipts.writeLock)
        defer { lock.release() }
        let live = try backend.snapshot()
        guard let id = preview.id, Self.identity(live, expected), live.matchesGame(in: expected),
              live.revision == expected.revision, live.values == expected.values,
              try recoveryCandidate(for: live) == preview else { throw CoreError("CONFIG_CHANGED") }
        try beforeWrite()
        return try recover(id, selected: Set(preview.steps), locked: true)
    }
    func execute(_ plan: DeploymentPlan, approved: Set<String>, context: CoreContext,
                 componentProgress: (String, String) -> Void = { _, _ in },
                 progress: (DeploymentState) -> Void = { _ in }) throws -> DeploymentReceipt {
        guard !plan.executable.isEmpty, approved == Set(plan.executable.map(\.id)) else { throw CoreError("CONFIRMATION_REQUIRED") }
        let lock = try CoreFileLock.acquire(receipts.writeLock); defer { lock.release() }
        let live = try backend.snapshot()
        guard Self.identity(live, plan.snapshot), live.matchesGame(in: plan.snapshot),
              live.revision == plan.snapshot.revision, live.values == plan.snapshot.values else { throw CoreError("CONFIG_CHANGED") }
        try Self.idle(live, requiresStoppedSteam: plan.executable.contains { $0.requiresStoppedSteam || (["launch", "tool"].contains($0.component) && plan.snapshot.facts["steam_api"] != "available") })
        guard live.freeBytes >= plan.executable.reduce(0, { $0 + $1.estimatedBytes }) + 1_048_576 else { throw CoreError("INSUFFICIENT_SPACE") }
        for var old in try receipts.list() where old.state == .RecoveryRequired {
            let keys = ["machine_id", "fx_path", "fx_executable_sha256", "ssh_connection"]
            let sameEnvironment = keys.allSatisfy {
                guard let value = old.plan.snapshot.facts[$0], !value.isEmpty else { return false }
                return live.facts[$0] == value
            }
            let affected = old.plan.operations.filter { old.applied.contains($0.id) || old.pending == $0.id }
            // An external manual restore can resolve a receipt without another write.
            // Only exact original values on the same persistent environment qualify.
            if sameEnvironment && !affected.isEmpty && affected.allSatisfy({ operation in
                operation.changes.keys.allSatisfy { live.values[$0] == old.plan.snapshot.values[$0] }
            }) {
                old.applied = []; old.pending = nil; old.state = .Failed
                old.failure = "EXTERNALLY_RESTORED"
                try receipts.save(old)
            }
        }
        guard !(try receipts.list()).contains(where: { [.Deploying, .Verifying, .RecoveryRequired].contains($0.state) }) else { throw CoreError("RECOVERY_REQUIRED") }
        var receipt = DeploymentReceipt(id: plan.id, plan: plan, state: .Deploying, applied: [], pending: nil, failure: nil)
        progress(.Deploying)
        try receipts.save(receipt) // Durable original values precede every write.
        var activeComponent: String?
        do {
            var expected = live
            var deferred = false
            for operation in plan.executable {
                activeComponent = operation.component
                componentProgress(operation.component, "running")
                try context.check()
                let current = try backend.snapshot()
                guard Self.identity(current, expected), current.matchesGame(in: plan.snapshot),
                      current.revision == expected.revision, current.values == expected.values else { throw CoreError("CONFIG_CHANGED") }
                try Self.idle(current, requiresStoppedSteam: operation.requiresStoppedSteam)
                if operation.component == "tool", current.steamRunning, operation.needsRestart {
                    componentProgress(operation.component, "deferred")
                    activeComponent = nil
                    deferred = true; continue // The confirmed workflow restarts the VM before applying tool selection.
                }
                guard operation.changes.keys.allSatisfy({ current.values[$0] == plan.snapshot.values[$0] }) else { throw CoreError("CONFIG_CHANGED") }
                receipt.pending = operation.id; try receipts.save(receipt)
                try backend.replace(operation.changes, expected: current)
                receipt.state = .Verifying; progress(.Verifying); try receipts.save(receipt)
                expected = try backend.snapshot()
                guard Self.identity(expected, live), operation.changes.allSatisfy({ expected.values[$0.key] == $0.value }) else { throw CoreError("VERIFY_FAILED") }
                receipt.applied.append(operation.id); receipt.pending = nil; receipt.state = .Deploying; try receipts.save(receipt)
                componentProgress(operation.component, "done")
                activeComponent = nil
            }
            receipt.state = deferred ? .NeedsConfiguration : .Completed
            progress(receipt.state); try receipts.save(receipt); return receipt
        } catch {
            if let activeComponent { componentProgress(activeComponent, "failed") }
            receipt.failure = (error as? CoreError)?.code ?? "DEPLOYMENT_FAILED"
            receipt.state = .RecoveryRequired; try receipts.save(receipt)
            if receipt.failure == "STEAM_TOOL_UNCONFIRMED" { throw CoreError("RECOVERY_REQUIRED", ["receipt": .string(receipt.id.uuidString)]) }
            if receipt.applied.isEmpty && receipt.pending == nil { receipt.state = .Failed; try receipts.save(receipt); return receipt }
            // Recovery has its own bounded context/connection. A disconnected SSH never
            // triggers a retry or a guessed success; its durable receipt remains pending.
            do { return try recover(receipt.id, selected: Set(receipt.applied + [receipt.pending].compactMap { $0 }), locked: true) }
            catch { throw CoreError("RECOVERY_REQUIRED", ["receipt": .string(receipt.id.uuidString)]) }
        }
    }
    func recover(_ id: UUID, selected: Set<String>, locked: Bool = false) throws -> DeploymentReceipt {
        let lock = locked ? nil : try CoreFileLock.acquire(receipts.writeLock); defer { lock?.release() }
        var receipt = try receipts.read(id)
        let ids = Set(receipt.applied + [receipt.pending].compactMap { $0 })
        guard !selected.isEmpty, selected.isSubset(of: ids) else { throw CoreError("INVALID_ARGUMENT") }
        do {
            for operation in receipt.plan.executable.reversed() where selected.contains(operation.id) {
                let current = try backend.snapshot()
                guard Self.identity(current, receipt.plan.snapshot) else { throw CoreError("TARGET_CHANGED") }
                try Self.idle(current, requiresStoppedSteam: operation.requiresStoppedSteam)
                if operation.component == "tool", receipt.pending == operation.id, receipt.failure == "STEAM_TOOL_UNCONFIRMED",
                   current.steamRunning, current.values["tool"] == receipt.plan.snapshot.values["tool"] {
                    throw CoreError("RECOVERY_REQUIRED") // A pending in-memory setter cannot be declared restored from an old disk value.
                }
                var before: [String: String] = [:]
                for (key, after) in operation.changes {
                    let original = receipt.plan.snapshot.values[key] ?? ""
                    guard current.values[key] == after || current.values[key] == original else { throw CoreError("EXTERNAL_DRIFT") }
                    before[key] = original
                }
                if before.contains(where: { current.values[$0.key] != $0.value }) { try backend.replace(before, expected: current) }
                let verified = try backend.snapshot()
                guard Self.identity(verified, current), before.allSatisfy({ verified.values[$0.key] == $0.value }) else { throw CoreError("RECOVERY_FAILED") }
                receipt.applied.removeAll { $0 == operation.id }
                if receipt.pending == operation.id { receipt.pending = nil }
                try receipts.save(receipt)
            }
            receipt.state = receipt.applied.isEmpty && receipt.pending == nil ? (receipt.failure == nil ? .Ready : .Failed) : .RecoveryRequired
            receipt.restored = receipt.applied.isEmpty && receipt.pending == nil
            try receipts.save(receipt); return receipt
        } catch {
            receipt.state = .RecoveryRequired; try receipts.save(receipt); throw error
        }
    }
}

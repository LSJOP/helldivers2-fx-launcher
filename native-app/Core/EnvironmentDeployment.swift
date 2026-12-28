import Foundation
import Darwin

// Versioned policy is bundled, never inferred from a single historical fingerprint.
enum DeploymentState: String, Codable, CaseIterable {
    case Rebooting, Reconnecting, CheckingSteam, NotChecked, Checking, Ready, NeedsConfiguration, AwaitingAuthorization, Deploying, Verifying
    case Completed, Failed, RecoveryRequired, Unsupported
}
enum Requirement: String, Codable { case REQUIRED, CONDITIONAL, OPTIONAL, UNKNOWN }
enum EvidenceLevel: String, Codable { case observed, reproduced, multiplayer, upstream, inferred, unknown }
struct BaselineEvidence: Codable {
    let value: String, level: EvidenceLevel, source: String
}
struct SuccessfulEnvironmentBaseline: Codable {
    let id: String, schemaVersion: Int, fxVersion: BaselineEvidence, steamOSVersion: BaselineEvidence
    let architecture: BaselineEvidence, fexVersion: BaselineEvidence, fexExecutableSHA256: BaselineEvidence
    let protonVersion: BaselineEvidence, protonArchiveSHA256: BaselineEvidence, protonArchiveBytes: Int64
    let protonNTDLLSHA256: BaselineEvidence, graphicsPath: BaselineEvidence, vulkanDriver: BaselineEvidence
    let managedLaunchOptions: [String: BaselineEvidence], observedLaunchOptions: [String: BaselineEvidence]
    let ipv6Policy: String, acceptance: [String: BaselineEvidence]
    func validate() throws {
        guard schemaVersion == 1, fxVersion.level != .inferred, steamOSVersion.level != .inferred,
              architecture.value == "aarch64", ApprovedArtifact.hash(fexExecutableSHA256.value),
              ApprovedArtifact.hash(protonArchiveSHA256.value), ApprovedArtifact.hash(protonNTDLLSHA256.value),
              protonArchiveBytes > 0, ipv6Policy == "diagnostic_only_non_blocking" else { throw CoreError("BASELINE_INVALID") }
    }
    static func bundled() throws -> SuccessfulEnvironmentBaseline {
        guard let url = Bundle.main.url(forResource: "successful-environment-baseline-v1", withExtension: "json") else { throw CoreError("BASELINE_INVALID") }
        let data = try Data(contentsOf: url)
        guard data.count < 1_048_576 else { throw CoreError("BASELINE_INVALID") }
        let result = try JSONDecoder().decode(Self.self, from: data); try result.validate(); return result
    }
}
/// Version selection describes policy, not runtime compatibility or eligibility.
struct FXSemanticVersion: Comparable {
    let core: [Int]
    let prerelease: [String]

    init?(_ text: String) {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = raw.hasPrefix("v") ? String(raw.dropFirst()) : raw
        let withoutBuild = version.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false)
        guard !withoutBuild.isEmpty,
              withoutBuild.count == 1 || Self.validIdentifiers(withoutBuild[1], forbidLeadingZeros: false) else { return nil }
        let parts = withoutBuild[0].split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        let numbers = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(numbers.count),
              numbers.allSatisfy({ Self.isNumeric(String($0)) && ($0.count == 1 || $0.first != "0") }) else { return nil }
        let parsed = numbers.compactMap { Int($0) }
        guard parsed.count == numbers.count,
              parts.count == 1 || Self.validIdentifiers(parts[1], forbidLeadingZeros: true) else { return nil }
        core = parsed + Array(repeating: 0, count: 3 - parsed.count)
        prerelease = parts.count == 2 ? parts[1].split(separator: ".").map(String.init) : []
    }

    private static func isNumeric(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { (48...57).contains($0) }
    }

    private static func validIdentifiers(_ text: Substring, forbidLeadingZeros: Bool) -> Bool {
        text.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { component in
            !component.isEmpty && component.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
            } && (!forbidLeadingZeros || !isNumeric(String(component)) || component.count == 1 || component.first != "0")
        } && !text.isEmpty
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.core != rhs.core { return lhs.core.lexicographicallyPrecedes(rhs.core) }
        if lhs.prerelease.isEmpty != rhs.prerelease.isEmpty { return !lhs.prerelease.isEmpty }
        for (a, b) in zip(lhs.prerelease, rhs.prerelease) where a != b {
            let aNumeric = isNumeric(a), bNumeric = isNumeric(b)
            if aNumeric != bNumeric { return aNumeric }
            if aNumeric && a.count != b.count { return a.count < b.count }
            return a < b
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }
}

struct FXProfileRule: Codable {
    let exact: [String]
    let minimum: String?
    let maximum: String?

    private var start: FXSemanticVersion? { minimum.flatMap(FXSemanticVersion.init) }
    private var end: FXSemanticVersion? { maximum.flatMap(FXSemanticVersion.init) }
    private var exactVersions: [FXSemanticVersion] { exact.compactMap(FXSemanticVersion.init) }
    private var anchors: [FXSemanticVersion] { exactVersions + [start ?? end].compactMap { $0 } }

    var valid: Bool {
        if let start, let end, start > end { return false }
        return !anchors.isEmpty && exactVersions.count == exact.count &&
            (minimum == nil || start != nil) && (maximum == nil || end != nil)
    }

    private func covers(_ value: FXSemanticVersion) -> Bool {
        (start != nil || end != nil) && (start.map { $0 <= value } ?? true) && (end.map { value <= $0 } ?? true)
    }

    /// Ordered rules break ties; production places explicit overlays before the shared policy.
    static func selection(for version: String, among rules: [Self]) -> Int? {
        let candidates = rules.enumerated().filter { $0.element.valid }
        guard !candidates.isEmpty else { return nil }
        var ranked: [(index: Int, version: FXSemanticVersion)] = []
        for (index, rule) in candidates {
            ranked.append(contentsOf: rule.anchors.map { (index, $0) })
        }
        ranked.sort {
            $0.version == $1.version ? $0.index < $1.index : $0.version > $1.version
        }
        guard let observed = FXSemanticVersion(version) else { return ranked.first?.index }
        if let exact = candidates.first(where: { $0.element.exactVersions.contains(observed) }) { return exact.offset }
        let covering = candidates.filter { $0.element.covers(observed) }
        if let coveringAnchor = ranked.first(where: { entry in
            covering.contains(where: { $0.offset == entry.index }) && entry.version <= observed
        }) { return coveringAnchor.index }
        if let range = covering.first { return range.offset }
        if let fallback = ranked.first(where: { $0.version <= observed }) { return fallback.index }
        guard let earliest = ranked.last?.version else { return nil }
        return ranked.first(where: { $0.version == earliest })?.index
    }
}

struct FXProfileVariant: Codable {
    let id: String
    let rule: FXProfileRule
    let dx11ConfigurationRevision: Int?
    let fexVersion: String?
    let protonVersion: String?
    let vulkan: String?
    let launchOptions: [String: String]?
    let requirements: [String: Requirement]?
}

struct EnvironmentProfile: Codable {
    private(set) var dx11ConfigurationRevision: Int?
    private(set) var id: String
    let version: Int, fx: [String], steamOS: [String], architecture: String, appID: String
    private(set) var fexVersion: String, protonVersion: String, vulkan: String
    private(set) var launchOptions: [String: String]
    private(set) var requirements: [String: Requirement]
    let fxVariants: [FXProfileVariant]?
    let artifacts: [ApprovedArtifact]
    let networkCandidates: [String], sources: [String], licenses: [String], testedScope: [String]
    static func load(_ url: URL) throws -> EnvironmentProfile {
        let data = try Data(contentsOf: url)
        guard data.count < 1_048_576 else { throw CoreError("PROFILE_INVALID") }
        let p = try JSONDecoder().decode(Self.self, from: data)
        guard p.version == 1, p.appID == "553850", p.architecture == "aarch64", !p.fx.isEmpty,
              p.requirements["fex"] != nil, p.requirements["proton"] != nil else { throw CoreError("PROFILE_INVALID") }
        let variants = p.fxVariants ?? []
        guard FXProfileRule(exact: p.fx, minimum: nil, maximum: nil).valid,
              Set([p.id] + variants.map(\.id)).count == variants.count + 1,
              variants.allSatisfy({ !$0.id.isEmpty && $0.rule.valid && ($0.dx11ConfigurationRevision ?? 1) > 0 }) else {
            throw CoreError("PROFILE_INVALID")
        }
        for artifact in p.artifacts { try artifact.validate() }
        return p
    }
    func resolving(fxVersion: String) -> Self {
        let variants = fxVariants ?? []
        let rules = variants.map(\.rule) + [FXProfileRule(exact: fx, minimum: nil, maximum: nil)]
        guard let index = FXProfileRule.selection(for: fxVersion, among: rules), variants.indices.contains(index) else { return self }
        let overlay = variants[index]
        var effective = self
        effective.id = overlay.id
        effective.dx11ConfigurationRevision = overlay.dx11ConfigurationRevision ?? dx11ConfigurationRevision
        effective.fexVersion = overlay.fexVersion ?? fexVersion
        effective.protonVersion = overlay.protonVersion ?? protonVersion
        effective.vulkan = overlay.vulkan ?? vulkan
        effective.launchOptions.merge(overlay.launchOptions ?? [:]) { _, value in value }
        effective.requirements.merge(overlay.requirements ?? [:]) { _, value in value }
        return effective
    }

    static func bundled(forFXVersion fxVersion: String? = nil) throws -> EnvironmentProfile {
        guard let url = Bundle.main.url(forResource: "environment-profile-v1", withExtension: "json") else { throw CoreError("PROFILE_INVALID") }
        let profile = try load(url)
        return fxVersion.map { profile.resolving(fxVersion: $0) } ?? profile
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
    func verificationFailure(launchGame: Bool, explicitCheck: Bool, mode: GraphicsMode) -> ErrorState? {
        if let pending = executable.first {
            return ErrorState("VERIFY_FAILED", details: ["component": .string(pending.component)])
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
        let baselineApplicable = profile.architecture == snapshot.architecture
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
    func execute(_ plan: DeploymentPlan, approved: Set<String>, context: CoreContext,
                 componentProgress: (String, String) -> Void = { _, _ in },
                 progress: (DeploymentState) -> Void = { _ in }) throws -> DeploymentReceipt {
        guard !plan.executable.isEmpty, approved == Set(plan.executable.map(\.id)) else { throw CoreError("CONFIRMATION_REQUIRED") }
        let lock = try CoreFileLock.acquire(receipts.writeLock); defer { lock.release() }
        let live = try backend.snapshot()
        guard Self.identity(live, plan.snapshot), live.revision == plan.snapshot.revision, live.values == plan.snapshot.values else { throw CoreError("CONFIG_CHANGED") }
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
                guard Self.identity(current, expected), current.revision == expected.revision, current.values == expected.values else { throw CoreError("CONFIG_CHANGED") }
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
            try receipts.save(receipt); return receipt
        } catch {
            receipt.state = .RecoveryRequired; try receipts.save(receipt); throw error
        }
    }
}

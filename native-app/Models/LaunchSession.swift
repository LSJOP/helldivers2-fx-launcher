import CoreFoundation
import Foundation

/// A channel-local Proton-JE choice. Proton-FX is fixed to DX11, so it
/// neither reads nor writes this preference.
struct JEGraphicsPreference {
    enum Source { case defaultDX11, legacyStored, userSelected }

    static let legacyKey = "DXMTRequested"
    // Match the selected value as well as the marker so an old build's
    // later write cannot get classified using a conflicting marker.
    private static let selectionKey = "HD2ProtonJEGraphicsExplicitChoiceV1"
    let dxmtRequested: Bool
    let source: Source

    static func read(_ defaults: UserDefaults, domain: String?) -> Self {
        let persisted = domain.flatMap { defaults.persistentDomain(forName: $0) } ?? [:]
        guard let number = persisted[legacyKey] as? NSNumber,
              CFGetTypeID(number) == CFBooleanGetTypeID() else {
            // Older builds defaulted to DX12 by reading an absent Bool.
            // Never consult registered defaults or a Guest configuration
            // receipt for proof of a user's choice.
            return .init(dxmtRequested: true, source: .defaultDX11)
        }
        let requested = number.boolValue
        let marker = requested ? "dx11" : "dx12"
        return .init(dxmtRequested: requested, source: persisted[selectionKey] as? String == marker
            ? .userSelected : .legacyStored)
    }

    static func saveExplicit(_ requested: Bool, in defaults: UserDefaults) {
        // Keep compatibility with earlier local builds and Stable-to-Beta import.
        defaults.set(requested, forKey: legacyKey)
        defaults.set(requested ? "dx11" : "dx12", forKey: selectionKey)
    }

    static func reset(in defaults: UserDefaults) {
        defaults.removeObject(forKey: selectionKey)
        defaults.removeObject(forKey: legacyKey)
    }
}

enum LaunchStage: String, CaseIterable, Identifiable {
    case idle = "Idle", checkingEnvironment = "CheckingEnvironment", startingFX = "StartingFX"
    case checkingFXEntry = "CheckingFXEntry"
    case waitingForFXReady = "WaitingForFXReady", verifyingFXIdentity = "VerifyingFXIdentity"
    case waitingForGuest = "WaitingForGuest", checkingCompatibility = "CheckingCompatibility"
    case startingSteam = "StartingSteam", launchingGame = "LaunchingGame", waitingForGame = "WaitingForGame"
    case gameProcessDetected = "GameProcessDetected", checkingEAC = "CheckingEAC", failed = "Failed"
    var id: String { rawValue }
    func title(_ zh: Bool) -> String { title(zh ? "zh-CN" : "en") }
    func title(_ language: String) -> String {
        switch self {
        case .idle: return NativeStrings.text("ui.156", language: language)
        case .checkingEnvironment: return NativeStrings.text("ui.057", language: language)
        case .startingFX: return NativeStrings.text("ui.120", language: language)
        case .checkingFXEntry: return NativeStrings.text("ui.121", language: language)
        case .waitingForFXReady: return NativeStrings.text("ui.fx.waitReady", language: language)
        case .verifyingFXIdentity: return NativeStrings.text("ui.fx.verifyIdentity", language: language)
        case .waitingForGuest: return NativeStrings.text("ui.384", language: language)
        case .checkingCompatibility: return NativeStrings.text("ui.054", language: language)
        case .startingSteam: return NativeStrings.text("ui.320", language: language)
        case .launchingGame: return NativeStrings.text("ui.269", language: language)
        case .waitingForGame: return NativeStrings.text("ui.385", language: language)
        case .gameProcessDetected: return NativeStrings.text("ui.140", language: language)
        case .checkingEAC: return NativeStrings.text("ui.303", language: language)
        case .failed: return NativeStrings.text("ui.179", language: language)
        }
    }
}

struct LaunchSession {
    private(set) var taskID: UUID?
    var root = ""
    var startedAt: String?
    var fxPath: String?
    var fxVersion: String?
    var current: LaunchStage = .idle
    var evidence: [LaunchStage: String] = [:]
    var stageSequences: [LaunchStage: Int] = [:]
    var sequence = 0
    var running = false
    var failure: ErrorState?
    var launchCommandSucceeded: Bool?
    var observedAt: String?
    var processDetected: Bool { evidence[.gameProcessDetected] == "done" || evidence[.gameProcessDetected] == "passed" }
    mutating func begin(root: String, taskID: UUID = UUID()) { self = LaunchSession(); self.taskID = taskID; self.root = root; startedAt = ISO8601DateFormatter().string(from: Date()); current = .checkingEnvironment; running = true }
    mutating func consume(_ event: [String: JSONValue]) {
        guard running else { return }
        if event["kind"]?.text == "launch_context" {
            fxPath = event["fx_path"]?.text; fxVersion = event["fx_version"]?.text
        }
        if event["kind"]?.text == "launch_request" { launchCommandSucceeded = event["command_succeeded"]?.boolean }
        guard let raw = event["stage"]?.text, let stage = LaunchStage(rawValue: raw),
              let order = event["sequence"]?.integer, order > (stageSequences[stage] ?? 0) else { return }
        stageSequences[stage] = order
        evidence[stage] = event["status"]?.text ?? "unverified"
        if running && order > sequence { sequence = order; current = stage }
    }
    mutating func complete(_ result: [String: JSONValue], at: String) {
        running = false; observedAt = at; failure = nil
        if let success = result["game_launch_command_succeeded"]?.boolean { launchCommandSucceeded = success }
        if result["game_process_detected"]?.boolean == true {
            evidence[.gameProcessDetected] = "done"; current = .gameProcessDetected
        } else if result["game_process_detected"]?.boolean == false {
            evidence[.gameProcessDetected] = "unverified"; current = .waitingForGame
            stageSequences[.gameProcessDetected] = Int.max
        }
    }
    mutating func fail(_ error: ErrorState) {
        running = false; failure = error; current = .failed
        if let raw = error.details["stage"]?.text, let stage = LaunchStage(rawValue: raw) { evidence[stage] = "failed" }
        // A failed or cancelled attempt cannot establish the current process state.
        // A later explicit observation can supply fresh evidence.
        evidence[.gameProcessDetected] = "unverified"; stageSequences[.gameProcessDetected] = Int.max
    }
    // A structured record, never evidence of a menu/window merely from process presence.
    func diagnostic(appVersion: String) -> [String: JSONValue] {
        ["task_id": .string(taskID?.uuidString ?? "unknown"), "started_at": .string(startedAt ?? "unknown"), "app_version": .string(appVersion),
         "runtime_root": .string(root), "fx_path": .string(fxPath ?? "unverified"),
         "fx_version": .string(fxVersion ?? "unverified"), "stage": .string(current.rawValue),
         "stages": .object(evidence.reduce(into: [:]) { $0[$1.key.rawValue] = .string($1.value) }),
         "error_code": .string(failure?.code ?? "none"),
         "error_summary": .string(failure?.details["summary"]?.text ?? failure?.message("en") ?? ""),
         "game_launch_command_succeeded": launchCommandSucceeded.map { .bool($0) } ?? .null,
         "game_process_detected": .bool(processDetected), "game_window": .string("unverified"),
         "main_menu": .string("unverified")]
    }

}


/// Pure lifecycle decisions. The owner applies cancellation, UI and exit
/// effects only after it has authenticated the observation's scope.
enum GameRuntime: Equatable {
    case unobserved, idle, dispatching(ContinuousClock.Instant), running, exiting

    var locked: Bool {
        switch self {
        case .dispatching, .running, .exiting: true
        case .unobserved, .idle: false
        }
    }

    var gameRunning: Bool? {
        switch self {
        case .idle: false
        case .running, .exiting: true
        case .dispatching, .unobserved: nil
        }
    }

    func observationDelay(waitingForConnection: Bool) -> Duration {
        if self == .exiting { return .seconds(2) }
        return locked || waitingForConnection ? .seconds(3) : .seconds(10)
    }

    func observing(running: Bool?, hostRunning: Bool, dispatchFailed: Bool,
                   now: ContinuousClock.Instant) -> Self {
        guard let running else { return hostRunning && self == .idle ? .unobserved : self }
        if running { return .running }
        guard hostRunning else { return .idle }
        // A healthy dispatch can precede process discovery. Allow one missing
        // process sample during play before declaring the game finished.
        switch self {
        case .dispatching(let earliestExit) where !dispatchFailed && now < earliestExit: return self
        case .running: return .exiting
        default: return .idle
        }
    }
}

enum EnvironmentWorkflowDestination { case setup, game }

enum EnvironmentWorkflowPhase: String {
    case idle, startingFX, connecting, detecting, deploying, verifying, launching, completed, failed, cancelled
    var titleKey: String {
        switch self {
        case .idle: return "ui.workflow.idle"
        case .startingFX: return "ui.workflow.startingFX"
        case .connecting: return "ui.workflow.connecting"
        case .detecting: return "ui.workflow.detecting"
        case .deploying: return "ui.workflow.deploying"
        case .verifying: return "ui.workflow.verifying"
        case .launching: return "ui.workflow.launching"
        case .completed: return "ui.workflow.completed"
        case .failed: return "ui.workflow.failed"
        case .cancelled: return "ui.workflow.cancelled"
        }
    }
}
struct EnvironmentWorkflow {
    var taskID = UUID()
    var startedAt = Date()
    var phase: EnvironmentWorkflowPhase = .idle
    var completedSteps = 0
    var launchesGame = false
    var failure: ErrorState?
    var deploymentStage: String?
    var archiveComponent: String?
    var archivePhase: String?
    var evidence: [String: JSONValue] = [:]
    var totalSteps: Int { launchesGame ? 6 : 5 }
    var active: Bool { ![.idle, .completed, .failed, .cancelled].contains(phase) }
    var showsProgress: Bool { phase != .failed && phase != .cancelled }
    var fraction: Double { phase == .completed ? 1 : min(Double(completedSteps) / Double(totalSteps), 0.99) }
    // Presentation gate only: completion requires a ready inspection bound to
    // the current target, in addition to the completed deployment state.
    func canShowSetupCompletion(busy: Bool, deploymentCompleted: Bool, hasCurrentBinding: Bool, hasRequiredObservations: Bool, inspectionReady: Bool) -> Bool {
        return !busy && deploymentCompleted && hasCurrentBinding && hasRequiredObservations && inspectionReady
    }
}

// Scope each LED to the fact it actually observes. No EAC/multiplayer success probe exists.
struct DashboardStatus: Equatable {
    enum Tone { case success, working, pending, failed, unknown }
    let tone: Tone
    let textKey: String
    static func dx11(enabled: Bool, checking: Bool, active: Bool, invalid: Bool, pending: Bool = false) -> Self {
        guard enabled else { return Self(tone: .unknown, textKey: "ui.dashboard.dx11.disabled") }
        if checking { return Self(tone: .working, textKey: "ui.dashboard.dx11.checking") }
        if invalid { return Self(tone: .failed, textKey: "ui.dashboard.dx11.inactive") }
        if active { return Self(tone: .success, textKey: "ui.dashboard.dx11.active") }
        if pending { return Self(tone: .pending, textKey: "ui.graphics.pending") }
        return Self(tone: .unknown, textKey: "ui.368")
    }
    enum Renderer: String {
        case dxmt = "DX11 · DXMT"
        case vkd3d = "DX12 · VKD3D"

        var titleKey: String {
            switch self {
            case .dxmt: "ui.graphics.session.dx11"
            case .vkd3d: "ui.graphics.session.dx12"
            }
        }

        static func observed(dxmt: Bool, vkd3d: Bool, stale: Bool) -> Self? {
            guard !stale, dxmt != vkd3d else { return nil }
            return dxmt ? .dxmt : .vkd3d
        }
    }

    static func graphics(renderer: Renderer?, preferredDXMT: Bool, checking: Bool, invalid: Bool, pending: Bool) -> Self {
        if checking { return .init(tone: .working, textKey: "ui.dashboard.dx11.checking") }
        if invalid { return .init(tone: .failed, textKey: "ui.dashboard.abnormal") }
        if pending || renderer.map({ ($0 == .dxmt) != preferredDXMT }) == true {
            return .init(tone: .pending, textKey: "ui.dashboard.graphics.waiting")
        }
        if renderer != nil { return .init(tone: .success, textKey: "ui.dashboard.dx11.active") }
        return .init(tone: .unknown, textKey: "ui.368")
    }

    // Configuration is not renderer evidence: only a current game process
    // can turn the card's readback into an observed mode.
    static func graphicsConfiguration(targetDX11: Bool?, configuredDX11: Bool?,
                                      renderer: Renderer?, awaitingTarget: Bool) -> Self {
        if let renderer { return .init(tone: .success, textKey: renderer.titleKey) }
        guard let targetDX11 else { return .init(tone: .unknown, textKey: "ui.graphics.toolUnverified") }
        if awaitingTarget || configuredDX11.map({ $0 != targetDX11 }) == true {
            return .init(tone: .pending, textKey: "ui.graphics.pending")
        }
        guard configuredDX11 != nil else { return .init(tone: .unknown, textKey: "ui.graphics.toolUnverified") }
        return .init(tone: .unknown, textKey: targetDX11 ? "ui.graphics.configuredDX11" : "ui.graphics.configuredDX12")
    }

    /// Presentation-only target binding: completed workflow evidence must not
    /// follow a later selection to another FX installation.
    static func boundInputs(root: String, session: LaunchSession, workflow: EnvironmentWorkflow,
                            evidence: [String: JSONValue]) -> (LaunchSession, EnvironmentWorkflow, [String: JSONValue]) {
        let matchingLaunch = !root.isEmpty && session.root == root
        let boundSession = matchingLaunch ? session : LaunchSession()
        let boundWorkflow = !root.isEmpty && (workflow.active || (workflow.launchesGame && matchingLaunch))
            ? workflow : EnvironmentWorkflow()
        let boundEvidence = !root.isEmpty && (workflow.phase == .idle || boundWorkflow.phase != .idle) ? evidence : [:]
        return (boundSession, boundWorkflow, boundEvidence)
    }
    static func resolve(key: String, stage: LaunchStage?, session: LaunchSession,
                        workflow: EnvironmentWorkflow, evidence: [String: JSONValue], stale: Bool) -> Self {
        let stages: [LaunchStage] = key == "fx_host_running"
            ? [.startingFX, .checkingFXEntry, .waitingForFXReady, .verifyingFXIdentity]
            : stage.map { [$0] } ?? []
        let processing = session.running && stages.contains(session.current)
            || (key == "fx_host_running" && workflow.phase == .startingFX)
            || (key == "ssh_connected" && workflow.phase == .connecting)
        if processing { return Self(tone: .working, textKey: "ui.157") }
        guard !stale else { return Self(tone: .unknown, textKey: "ui.368") }
        if stages.contains(where: { session.evidence[$0] == "failed" }) {
            return Self(tone: .failed, textKey: "ui.125")
        }
        switch key {
        case "ssh_connected" where evidence[key]?.boolean == true && evidence["guest_ready"]?.boolean == true:
            return Self(tone: .success, textKey: "ui.dashboard.connected")
        case "fx_host_running" where evidence[key]?.boolean == true:
            return Self(tone: .success, textKey: "ui.dashboard.process")
        case "steam_running" where evidence[key]?.boolean == true || (evidence["steam_process_count"]?.integer ?? 0) > 0:
            return Self(tone: .success, textKey: "ui.dashboard.process")
        default:
            return Self(tone: .unknown, textKey: "ui.368")
        }
    }
}

/// Stored timestamps remain UTC; conversion is presentation-only.
enum LogTimestamp {
    private static let lock = NSLock()
    private static let embeddedPattern = try! NSRegularExpression(pattern: #"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z"#)
    private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let standard = ISO8601DateFormatter()
    private static let local: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()
    static func date(_ raw: String) -> Date? {
        lock.withLock { fractional.date(from: raw) ?? standard.date(from: raw) }
    }

    static func display(_ raw: String, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        lock.lock(); defer { lock.unlock() }
        guard let date = fractional.date(from: raw) ?? standard.date(from: raw) else { return raw }
        if local.timeZone != timeZone { local.timeZone = timeZone }
        return local.string(from: date)
    }
    static func displayTimestamps(in text: String, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        var result = text
        let matches = embeddedPattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            result.replaceSubrange(range, with: display(String(result[range]), timeZone: timeZone))
        }
        return result
    }
}

/// An in-memory export snapshot of one real task. Reports never request fresh
/// Guest inspection and do not infer a pass from a stage that was merely reached.
struct TaskDiagnosticRecord {
    enum Evidence: String {
        case passed = "Passed", failed = "Failed", unverified = "Unverified"
        case notExecuted = "Not Executed", notApplicable = "Not Applicable"
    }

    let id: UUID
    let intent: String
    let launchedGame: Bool
    let startUptime: TimeInterval
    let startAt: String
    var endUptime: TimeInterval?
    var endAt: String?
    var result = "Running"
    var operation: String?
    var stage: String?
    var failure: ErrorState?
    var metadata: [String: JSONValue]
    var observations: [String: Evidence] = [:]
    var technicalEvidence: [String: JSONValue] = [:]
    var componentChecks: [[String: JSONValue]] = []
    var measurements: [[String: JSONValue]] = []
    var reusedChecks: [String] = []
    private(set) var logs: [[String: JSONValue]] = []
    private(set) var omittedLogLines = 0

    init(id: UUID, intent: String, launchedGame: Bool, startUptime: TimeInterval,
         startAt: String, metadata: [String: JSONValue]) {
        self.id = id
        self.intent = intent
        self.launchedGame = launchedGame
        self.startUptime = startUptime
        self.startAt = startAt
        self.metadata = metadata
    }

    var operationElapsedMS: Int? {
        guard let duration = measurements.last(where: {
            $0["operation"]?.text == operation && $0["elapsed_ms"]?.double != nil
        })?["elapsed_ms"]?.double,
            duration.isFinite, duration >= 0, duration < Double(Int.max) else { return nil }
        return Int(duration.rounded(.down))
    }

    var taskElapsedMS: Int? {
        endUptime.map { Int(max(0, $0 - startUptime) * 1_000) }
    }

    mutating func append(_ row: [String: JSONValue]) {
        guard row["task_id"]?.text == id.uuidString else { return }
        logs.append(row)
        if logs.count > 250, let index = logs.indices.dropFirst().first(where: {
            !["WARNING", "ERROR"].contains(logs[$0]["level"]?.text ?? "")
                && !["started", "finished", "cancelled"].contains(logs[$0]["status"]?.text ?? "")
        }) {
            logs.remove(at: index)
            omittedLogLines += 1
        }
    }

    mutating func observe(stage: String, status: String?) {
        guard endAt == nil, !["Idle", "Failed", "idle", "failed", "completed", "cancelled"].contains(stage) else { return }
        self.stage = stage
        guard let category = Self.category(for: stage) else { return }
        switch status {
        case "failed", "rejected": observations[category] = .failed
        case "passed", "done", "verified", "ready", "authenticated": observations[category] = .passed
        case "started", "running", "waiting":
            if observations[category] == nil { observations[category] = .unverified }
        default: break
        }
    }

    mutating func finish(_ failure: ErrorState?, fallbackStage: String?, at: String, uptime: TimeInterval) {
        self.failure = failure
        endAt = at
        endUptime = uptime
        result = failure?.code == "CANCELLED" ? "Cancelled" : failure == nil ? "Passed" : "Failed"
        if let failure {
            if failure.method != "bridge", !failure.method.isEmpty { operation = failure.method }
            stage = Self.failureStage(failure) ?? stage ?? fallbackStage
            if result == "Failed", let stage, let category = Self.category(for: stage) {
                let reason = failure.details["reason"]?.text ?? failure.details["diagnostic_reason"]?.text ?? ""
                let probeWasInconclusive = ["steam_login_not_observed", "steam_login_in_progress", "steam_login_stale",
                                            "steam_signin_transition", "steam_probe_unverified", "steam_process_ambiguous",
                                            "steam_service_starting", "steamos_session_probe_unverified"].contains(reason)
                observations[category] = probeWasInconclusive ? .unverified : .failed
            }
        }
    }

    /// Reasons name the failed boundary more precisely than the enclosing method
    /// (e.g. graphics_apply can be blocked before any game launch was issued).
    static func failureStage(_ failure: ErrorState) -> String? {
        let reason = failure.details["reason"]?.text ?? failure.details["diagnostic_reason"]?.text ?? ""
        if reason.hasPrefix("steam_login_") || ["steam_signin_transition", "steam_probe_unverified"].contains(reason) { return "SteamLogin" }
        if failure.code == "SUDO_AUTH_FAILED" { return "sudo" }
        if reason.hasPrefix("steam_service_") { return "SteamService" }
        if reason.hasPrefix("steam_process_") { return "SteamProcess" }
        if ["steam_transport_lost", "ssh_listener_not_ready", "network_not_ready", "ssh_listener_not_owned_by_fx",
            "ssh_forward_disabled", "ssh_forward_port_mismatch"].contains(reason) ||
            failure.code.hasPrefix("SSH_") || ["FX_SSH_DISABLED", "FX_SSH_PORT_MISMATCH"].contains(failure.code) { return "SSH" }
        if failure.code == "STEAMOS_START_FAILED" { return "SteamOSBoot" }
        if ["STEAMOS_LOGIN_TIMEOUT", "STEAMOS_SESSION_UNVERIFIED"].contains(failure.code) || reason.hasPrefix("steamos_session_") { return "SteamOSUserSession" }
        return failure.details["stage"]?.text
    }

    private static func category(for stage: String) -> String? {
        switch stage {
        case "StartingFX", "CheckingFXEntry", "WaitingForFXReady", "VerifyingFXIdentity", "startingFX":
            return "FX host"
        case "SSH", "ssh": return "SSH"
        case "SteamOSBoot": return "SteamOS boot"
        case "sudo": return "sudo"
        case "WaitingForGuest", "ConnectingSteamOS", "SteamOSUserSession", "WaitingForSteamOSUserSession",
             "WaitingForSteamOSLogin", "SteamOSUserReady":
            return "SteamOS user session"
        case "SteamService": return "Steam service"
        case "SteamProcess": return "Steam process"
        case "SteamLogin", "WaitingForSteamLogin": return "Steam login"
        case "CheckingEnvironment", "CheckingComponents", "PreparingEnvironment", "detecting", "deploying", "verifying":
            return "Environment"
        case "proton", "tool": return "Proton"
        case "graphics_apply", "ApplyingDX11", "ApplyingDX12", "UpdatingDX11Configuration", "UpdatingDX12Configuration",
             "RestoringDX12", "VerifyingDX11", "VerifyingDXMT", "verifyingGraphics":
            return "Graphics apply"
        case "LaunchingGame", "GameLaunchCommand": return "Game launch command"
        case "WaitingForGame", "GameProcessDetected": return "Game process"
        default: return nil
        }
    }

    func evidence(launchCommand: Bool?) -> [String: Evidence] {
        var values = observations
        if let launchCommand { values["Game launch command"] = launchCommand ? .passed : .failed }
        for name in ["FX host", "SSH", "sudo", "SteamOS boot", "SteamOS user session", "Steam service", "Steam process", "Steam login",
                     "Environment", "Proton", "Graphics apply", "Game launch command", "Game process", "Ship bridge", "Multiplayer"]
            where values[name] == nil {
            if !launchedGame && ["Game launch command", "Game process", "Ship bridge", "Multiplayer"].contains(name) {
                values[name] = .notApplicable
            } else if ["SteamLogin", "SteamService", "SteamProcess", "SteamOSBoot", "SteamOSUserSession", "SSH"].contains(stage ?? "") && result == "Failed"
                        && ["Game launch command", "Game process"].contains(name) {
                values[name] = .notExecuted
            } else {
                values[name] = .unverified
            }
        }
        return values
    }
}

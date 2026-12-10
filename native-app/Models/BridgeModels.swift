import Foundation

indirect enum JSONValue: Codable, Sendable, Equatable {
    case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode([String: JSONValue].self) { self = .object(v) }
        else { self = .array(try c.decode([JSONValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
    var text: String? { if case .string(let v) = self { return v }; return nil }
    var double: Double? { if case .number(let v) = self { return v }; return nil }
    var integer: Int? { if case .number(let v) = self, v.isFinite, v >= 0, v < Double(Int.max), v.rounded() == v { return Int(v) }; return nil }
    var boolean: Bool? { if case .bool(let v) = self { return v }; return nil }
    var array: [JSONValue] { if case .array(let v) = self { return v }; return [] }
    var object: [String: JSONValue] { if case .object(let v) = self { return v }; return [:] }
}


struct CoreReply: Sendable {
    let result: [String: JSONValue]
    let observedAt: String
    let requestID: String
}

struct ErrorState: Error, LocalizedError, Identifiable, Sendable {
    let code: String
    let method: String
    let details: [String: JSONValue]
    var id: String { code + method }
    var errorDescription: String? { code }
    init(_ code: String, method: String = "bridge", details: [String: JSONValue] = [:]) { self.code = code; self.method = method; self.details = details }
    var resolvedByVerifiedSSHPassword: Bool {
        code == "SSH_AUTH_FAILED" || (code == "AUTH_REQUIRED" && details["credential_kind"]?.text == "password")
    }
    var offersCredentialSettings: Bool {
        if code == "SSH_AUTH_FAILED", details["password_challenged"]?.boolean == false { return false }
        return ["AUTH_REQUIRED", "SSH_AUTH_FAILED", "SUDO_AUTH_FAILED"].contains(code)
    }
    func message(_ zh: Bool) -> String { message(zh ? "zh-CN" : "en") }
    func message(_ language: String) -> String {
        switch code {
        case "FEX_KNOWN_LAUNCH_INCOMPATIBILITY": return NativeStrings.text("ui.fex.knownLaunchIncompatibility", language: language)
        case "FEX_CONFIRMATION_REQUIRED": return NativeStrings.text("ui.fex.unverified", language: language)
        case "PROTON_FX_HANDOFF_REQUIRED": return NativeStrings.text("ui.graphics.fxHandoff", language: language)
        case "GRAPHICS_FX_UNSUPPORTED": return NativeStrings.text("ui.fx.componentMissing", language: language)
        case "FEX_MISSING": return NativeStrings.text("ui.fx.componentMissing", language: language)
        case "FEX_PERMISSION_DENIED": return NativeStrings.text("ui.fx.permissionDenied", language: language)
        case "FEX_NOT_EXECUTABLE": return NativeStrings.text("ui.fx.notExecutable", language: language)
        case "FEX_ARCHITECTURE": return NativeStrings.text("ui.fx.architectureMismatch", language: language)
        case "FX_INTEGRITY_UNVERIFIED", "FEX_CHANGED", "FEX_INTEGRITY_FAILED": return NativeStrings.text("ui.fx.integrityFailed", language: language)
        case "FEX_INTEGRATION_MISSING", "FEX_ROOTFS_UNAVAILABLE", "FEX_RUNTIME_FAILED", "FEX_DEPENDENCY_FAILED", "FEX_TIMEOUT":
            return NativeStrings.text("ui.fx.checkFailed", language: language)
        case "STEAMOS_LOGIN_TIMEOUT": return NativeStrings.text("ui.graphics.session.timeout", language: language)
        case "STEAMOS_START_FAILED": return NativeStrings.text("ui.graphics.session.bootFailed", language: language)
        case "STEAMOS_SESSION_UNVERIFIED": return NativeStrings.text("ui.graphics.session.unverified", language: language)
        case "GRAPHICS_RECOVERY_REQUIRED":
            // The observed cross-layer transition requires an explicit environment
            // check. Other recovery failures still report uncertainty and do not retry.
            let needsLayerCheck = details["reason"]?.text == "dxmt_restore_before_layer_switch"
                && details["recovery"]?.text != "failed"
            return NativeStrings.text(needsLayerCheck ? "ui.fx.environment.changed" : "ui.graphics.session.unconfirmed",
                                      language: language)
        case "GRAPHICS_TRANSACTION_FAILED":
            let key = switch details["reason"]?.text {
            case "fx_thin_dxmt_je_unavailable", "fx_thin_dxmt_requires_compatible_tool": "ui.graphics.fxThinDXMT"
            case "proton_fx_layer_mismatch": "ui.graphics.fxLayerMismatch"
            case "proton_fx_deployment_failed": "ui.graphics.session.installFailed"
            case "proton_fx_not_installed": "ui.graphics.toolMissing"
            case "proton_fx_runtime_missing": "ui.graphics.fxRuntimeMissing"
            case "proton_fx_wmtr_unavailable": "ui.graphics.fxMetalMissing"
            case "proton_fx_integrity": "ui.fx.integrityFailed"
            default: "ui.graphics.failure"
            }
            return NativeStrings.text(key, language: language)
        case "GAME_INSTALL_REQUIRED": return NativeStrings.text("ui.game.installRequired", language: language)
        case "TIMEOUT": return NativeStrings.text("ui.344", language: language)
        case "CANCELLED": return NativeStrings.text("ui.345", language: language)
        case "PYTHON_UNAVAILABLE": return NativeStrings.text("ui.240", language: language)
        case "BRIDGE_EXITED": return NativeStrings.text("ui.336", language: language)
        case "PROTOCOL_ERROR", "PROTOCOL_MISMATCH": return NativeStrings.text("ui.347", language: language)
        case "CONFIG_CHANGED": return NativeStrings.text("ui.integrated.027", language: language)
        case "CORE_UNAVAILABLE": return NativeStrings.text("ui.082", language: language)
        case "OUTPUT_LIMIT": return NativeStrings.text("ui.350", language: language)
        case "NOT_IMPLEMENTED": return NativeStrings.text("ui.356", language: language)
        case "BUSY": return NativeStrings.text("ui.002", language: language)
        case "RUNTIME_ROOT_REQUIRED": return NativeStrings.text("ui.301", language: language)
        case "SOURCE_MISMATCH", "LAUNCHER_FILES_MISSING": return NativeStrings.text("ui.178", language: language)
        case "FX_UNAVAILABLE": return NativeStrings.text("ui.352", language: language)
        case "GVPROXY_UNAVAILABLE": return NativeStrings.text("ui.346", language: language)
        case "NODE_UNAVAILABLE": return NativeStrings.text("ui.013", language: language)
        case "SSH_UNAVAILABLE": return NativeStrings.text("ui.012", language: language)
        case "FX_PROFILE_MISMATCH": return NativeStrings.text("ui.331", language: language)
        case "FX_START_FAILED": return NativeStrings.text("ui.123", language: language)
        case "FX_IDENTITY_UNVERIFIED":
            switch details["reason"]?.text {
            case "ssh_listener_not_ready", "network_not_ready":
                return NativeStrings.text("ui.credentials.sshForwardWaiting", language: language)
            case "ssh_listener_not_owned_by_fx", "ssh_peer_unverified", "gvproxy_not_child_of_fx":
                return NativeStrings.text("ui.credentials.sshHostIdentityFailed", language: language)
            case "selected_image_unavailable", "configured_disk_missing":
                return NativeStrings.text("ui.351", language: language)
            case "selected_fx_not_running":
                return NativeStrings.text("ui.353", language: language)
            case "fx_topology_unverified", "duplicate_fx_processes":
                return NativeStrings.text("ui.330", language: language)
            default:
                return NativeStrings.text("ui.fx.lifecycle.waiting", language: language)
            }
        case "GRAPHICS_DISK_UNVERIFIED":
            return NativeStrings.text("ui.351", language: language)
        case "TARGET_CHANGED" where ["selected_image_path_changed", "selected_image_file_changed"].contains(details["reason"]?.text ?? ""):
            return NativeStrings.text("ui.fx.imageSelectionChanged", language: language)
        case "FX_INSTANCE_MISMATCH": return NativeStrings.text("ui.351", language: language)
        case "FX_ENTRY_MISMATCH": return NativeStrings.text("ui.341", language: language)
        case "SSH_CONNECTION_TIMEOUT" where ["ssh_listener_not_ready", "network_not_ready"].contains(details["reason"]?.text ?? ""):
            return NativeStrings.text("ui.credentials.sshForwardWaiting", language: language)
        case "FX_SSH_PORT_MISMATCH": return NativeStrings.text("ui.credentials.sshPortMismatch", language: language)
        case "SSH_HOST_KEY_MISMATCH": return NativeStrings.text("ui.credentials.sshHostIdentityFailed", language: language)
        case "SSH_CONNECTION_FAILED", "SSH_CONNECTION_REFUSED", "SSH_CONNECTION_TIMEOUT", "SSH_CONNECTION_UNREACHABLE", "SSH_PROTOCOL_ERROR", "SSH_HANDSHAKE_INTERRUPTED", "SSH_GUEST_NOT_READY": return NativeStrings.text("ui.143", language: language)
        case "CONFIGURED_ENVIRONMENT_CHANGED", "FX_CONFIGURED_BOOT_UNVERIFIED": return NativeStrings.text("ui.fx.environment.changed", language: language)
        case "CREDENTIAL_SCOPE_CHANGED", "CREDENTIAL_SCOPE_CHANGED_DURING_REQUEST": return NativeStrings.text("ui.session.targetChanged", language: language)
        case "AUTH_REQUIRED":
            if details["credential_kind"]?.text == "sudo_password" { return NativeStrings.text("ui.333", language: language) }
            if details["credential_kind"]?.text == "passphrase" { return NativeStrings.text("ui.335", language: language) }
            return NativeStrings.text("ui.332", language: language)
        case "GUEST_TRANSACTION_FAILED", "SUDO_PERMISSION_DENIED", "SUDO_COMMAND_FAILED", "SUDO_CREDENTIAL_INVALID": return NativeStrings.text("ui.334", language: language)
        case "FX_SSH_DISABLED": return NativeStrings.text("ui.credentials.fxDisabled", language: language)
        case "FX_NOT_RUNNING": return NativeStrings.text("ui.353", language: language)
        case "LOCAL_FX_REQUIRED": return NativeStrings.text("ui.355", language: language)
        case "GUEST_INSPECTION_FAILED": return NativeStrings.text("ui.146", language: language)
        case "FEX_LOCAL_RUNTIME_MISSING", "STEAM_RUNTIME_DOWNLOAD_INCOMPLETE":
            return NativeStrings.text("ui.steamRuntime.incomplete", language: language)
        case "STEAM_RUNTIME_CHECK_FAILED": return NativeStrings.text("ui.steamRuntime.checkFailed", language: language)
        case "STEAM_RUNTIME_REQUEST_FAILED": return NativeStrings.text("ui.steamRuntime.requestFailed", language: language)
        case "STEAM_RUNTIME_LOGIN_REQUIRED": return NativeStrings.text("ui.steamRuntime.loginRequired", language: language)
        case "STEAM_RUNTIME_INCOMPATIBLE": return NativeStrings.text("ui.steamRuntime.incompatible", language: language)
        case "FEX_PROTON_INTEGRATED_UNVERIFIED": return NativeStrings.text("ui.fex.integrated", language: language)
        case "ARTIFACT_UNAVAILABLE", "ARTIFACT_UNAPPROVED": return NativeStrings.text("ui.setup.artifactUnavailable", language: language)
        case "SSH_AUTH_FAILED":
            return NativeStrings.text(details["password_challenged"]?.boolean == false
                                      ? "ui.credentials.sshNotChallenged" : "ui.289", language: language)
        case "SUDO_AUTH_FAILED": return NativeStrings.text("ui.147", language: language)
        case "SENSITIVE_CONFIGURATION", "SENSITIVE_CHANGE_BLOCKED": return NativeStrings.text("ui.231", language: language)
        case "COMPATIBILITY_CHECK_FAILED": return NativeStrings.text("ui.070", language: language)
        case "STEAM_START_FAILED": return NativeStrings.text("ui.322", language: language)
        case "GAME_START_FAILED": return NativeStrings.text("ui.340", language: language)
        case "GAME_EXITED": return NativeStrings.text("ui.199", language: language)
        case "EAC_CHECK_FAILED": return NativeStrings.text("ui.339", language: language)
        case "CHANGE_CONFIRMATION_REQUIRED": return NativeStrings.text("ui.275", language: language)
        case "CONFIRMATION_REQUIRED": return NativeStrings.text("ui.112", language: language)
        case "ENVIRONMENT_CHECK_FAILED", "LAUNCH_FAILED": return NativeStrings.text("ui.177", language: language)
        default: return NativeStrings.text("ui.348", language: language)
        }
    }
}


enum GUIAction: String, CaseIterable, Identifiable {
    case connect = "connect_fx", inspect = "inspect_guest_environment", fxState = "check_fx_state"
    case startFX = "start_fx", stopFX = "stop_fx", restartFX = "restart_fx"
    case steam = "start_steam", game = "launch_game"
    var id: String { rawValue }
    var labelKey: String {
        switch self {
        case .connect: return "ui.079"
        case .inspect: return "ui.159"
        case .fxState: return "ui.048"
        case .startFX: return "ui.316"
        case .stopFX: return "ui.323"
        case .restartFX: return "ui.272"
        case .steam: return "ui.317"
        case .game: return "ui.176"
        }
    }
    func accepts(_ result: [String: JSONValue]) -> Bool {
        switch self {
        case .connect: return result["ssh_connected"]?.boolean == true && result["guest_ready"]?.boolean == true
        case .inspect:
            guard case .object(let components) = result["components"] else { return false }
            return result["ssh_connected"]?.boolean == true && result["guest_ready"]?.boolean == true && result["guest_os"]?.text != nil && ["steam_files","game_manifest","game_directory","game_executable","proton_files","fex_files"].allSatisfy { components[$0]?.boolean != nil }
        case .fxState: return result["fx_host_running"]?.boolean != nil
        case .startFX, .restartFX: return result["fx_host_running"]?.boolean == true
        case .stopFX: return result["fx_host_running"]?.boolean == false
        case .steam: return result["ssh_connected"]?.boolean == true && result["steam_running"]?.boolean == true
        case .game: return result["game_process_detected"]?.boolean != nil
        }
    }
}

enum GUIOperationStatus: String { case idle, running, succeeded, failed, cancelled, timedOut }
struct GUIOperationRecord {
    let method: String
    let target: String
    let startedAt = Date()
    var endedAt: Date?
    var status: GUIOperationStatus = .running
    var error: ErrorState?
    mutating func finish(_ failure: ErrorState? = nil) {
        endedAt = Date(); error = failure
        status = failure == nil ? .succeeded : failure?.code == "CANCELLED" ? .cancelled : failure?.code == "TIMEOUT" ? .timedOut : .failed
    }
}

/// One resource-backed source for Native UI text. Missing translations are visible
/// errors, never an implicit English success; the development gate rejects them.
enum NativeStrings {
    static let languages = ["zh-CN", "en", "ja", "ko", "ru", "es", "de", "fr", "pt-BR", "zh-TW"]
    static let catalog: [String: [String: String]] = {
        guard let url = Bundle.main.url(forResource: "native-locales", withExtension: "json"),
              let bytes = try? Data(contentsOf: url),
              let value = try? JSONDecoder().decode([String: [String: String]].self, from: bytes) else { return [:] }
        return value
    }()
    static func text(_ key: String, language: String) -> String {
        catalog[language]?[key] ?? "⟦" + language + ":" + key + "⟧"
    }
}

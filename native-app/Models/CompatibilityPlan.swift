import Observation

enum CompatibilityTool: String, CaseIterable {
    case protonJE = "Proton-JE"
    case protonFX = "Proton-FX"

    var selectionAction: String { self == .protonFX ? "fx_select" : "je_select" }

    /// Publish a complete tool receipt. A probe of another tool leaves the
    /// existing selection alone. Switching back to JE keeps FX install history.
    static func applying(_ receipt: [String: JSONValue], to previous: [String: JSONValue]) throws -> [String: JSONValue]? {
        if receipt["state"]?.text == "other_tool" { return nil }
        guard receipt["state"]?.text == "configured", let tool = receipt["tool"]?.text else {
            throw ErrorState("GRAPHICS_TRANSACTION_FAILED")
        }
        var status = previous
        status["tool"] = .string(tool)
        let compatible = tool == GuestService.protonFX
        status["fx_applied"] = .bool(compatible)
        if compatible {
            status["fx_version"] = receipt["runtime_version"]
            status["fx_installed"] = .bool(true)
            status["fx_rollback_available"] = receipt["rollback_available"]
        }
        return status
    }
}

/// Resolve intent only after the caller has verified the physical image scope.
/// A transaction receipt can resume pending work, never select a launch tool.
struct CompatibilityPlan {
    let launchGame: Bool
    let requestedTool: CompatibilityTool?
    let requestedMode: GraphicsMode
    let pendingTool: CompatibilityTool?
    let pendingMode: GraphicsMode?
    let canUseHistory: Bool

    init(launchGame: Bool, restoreTool: Bool, requestedTool: CompatibilityTool?,
         modeChange: GraphicsMode?, scopedMode: GraphicsMode?, defaultMode: GraphicsMode,
         automaticFX: Bool, scopedTool: CompatibilityTool?) {
        self.launchGame = launchGame
        self.requestedTool = requestedTool
        requestedMode = requestedTool == .protonFX ? .dx11 : (modeChange ?? scopedMode ?? defaultMode)
        pendingTool = automaticFX ? .protonFX : (launchGame ? scopedTool : nil)
        pendingMode = launchGame && requestedTool == .protonJE ? scopedMode : nil
        canUseHistory = launchGame && !restoreTool && pendingTool == nil && pendingMode == nil
    }

    func resumeGraphics(transaction: (present: Bool, armed: Bool)) throws -> Bool {
        guard launchGame else { return transaction.present }
        if transaction.present && !transaction.armed { throw ErrorState("GRAPHICS_RECOVERY_REQUIRED") }
        return requestedTool == .protonJE && requestedMode == .dx11 && transaction.armed && pendingTool == nil
    }

    static func recovery(for failure: ErrorState, switching: Bool, mutationPossible: Bool,
                         alreadyLocked: Bool) -> (requiresRecovery: Bool, error: ErrorState) {
        let recovery = failure.details["recovery"]?.text
        let unchanged = !mutationPossible || recovery == "unchanged"
        let locked = alreadyLocked || failure.code == "GRAPHICS_RECOVERY_REQUIRED" ||
            (switching && !unchanged && recovery != "restored")
        var details = failure.details
        if unchanged && !locked { details["recovery"] = .string("unchanged") }
        return (locked, ErrorState(failure.code, method: failure.method, details: details))
    }
}

/// Read stage and byte progress separately. A download tick only invalidates
/// the control that actually displays that fraction.
@MainActor @Observable
final class GraphicsProgress {
    var stage: String?
    var fraction: Double?

    var titleKey: String? {
        switch stage {
        case "StartingSteamOS": return "ui.graphics.session.booting"
        case "WaitingForSteamOSLogin": return "ui.graphics.session.waiting"
        case "PreparingEnvironment": return "ui.graphics.session.preparing"
        case "RecoveringConnection": return "ui.workflow.recoveringConnection"
        case "ConnectingSteamOS": return "ui.workflow.connecting"
        case "CheckingComponents": return "ui.workflow.detecting"
        case "DownloadingProtonFX": return "ui.graphics.session.downloadFX"
        case "DownloadingProtonJE": return "ui.graphics.session.downloadJE"
        case "InstallingComponents": return "ui.workflow.deploying"
        case "SwitchingEnvironment": return "ui.graphics.session.switching"
        case "RestoringEnvironment": return "ui.graphics.session.restoring"
        case "PreparingDXMT": return "ui.graphics.preparing"
        case "RestartingFX": return "ui.graphics.restarting"
        case "UpdatingDX12Configuration": return "ui.graphics.session.applying"
        case "UpdatingDX11Configuration": return "ui.graphics.updatingCompatibility"
        case "VerifyingDXMT": return "ui.workflow.verifying"
        case "RestoringDX12": return "ui.graphics.session.restoring"
        case "StartingSteam", "LaunchingGame": return "ui.workflow.launching"
        case "StartingFX": return "ui.workflow.startingFX"
        default: return nil
        }
    }
}

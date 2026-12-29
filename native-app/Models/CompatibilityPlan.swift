import Observation

enum CompatibilityPlan {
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

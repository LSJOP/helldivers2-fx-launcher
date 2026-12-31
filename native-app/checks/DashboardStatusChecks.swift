import Foundation

@main struct DashboardStatusChecks {
    @MainActor static func main() throws {
        var count = 0
        let cards: [(String, LaunchStage?)] = [("fx_host_running", .startingFX), ("ssh_connected", .waitingForGuest), ("steam_running", .startingSteam), ("eac", .checkingEAC), ("multiplayer", nil)]
        func check(_ actual: DashboardStatus, _ tone: DashboardStatus.Tone, _ label: String, _ name: String) throws {
            guard actual.tone == tone && actual.textKey == label else { throw ErrorState("ASSERTION_FAILED", method: name) }
            count += 1; print("PASS \(name)")
        }
        for (key, stage) in cards {
            func status(_ evidence: [String: JSONValue] = [:], stale: Bool = false, session: LaunchSession = LaunchSession(), workflow: EnvironmentWorkflow = EnvironmentWorkflow()) -> DashboardStatus {
                DashboardStatus.resolve(key: key, stage: stage, session: session, workflow: workflow, evidence: evidence, stale: stale)
            }
            try check(status(), .unknown, "ui.368", "\(key): absent evidence is gray")
            try check(status([key: .bool(false)]), .unknown, "ui.368", "\(key): negative query does not invent failure")
            try check(status([key: .string("true")]), .unknown, "ui.368", "\(key): untyped evidence rejected")
            let positive: [String: JSONValue] = [key: .bool(true), "guest_ready": .bool(true)]
            let supported = ["fx_host_running", "ssh_connected", "steam_running"].contains(key)
            let label = key == "ssh_connected" ? "ui.dashboard.connected" : "ui.dashboard.process"
            try check(status(positive), supported ? .success : .unknown, supported ? label : "ui.368", "\(key): green only for directly supported scope")
            try check(status(positive, stale: true), .unknown, "ui.368", "\(key): stale positive is gray")
            var session = LaunchSession(); session.begin(root: "fixture")
            if let stage {
                session.current = stage
                try check(status(positive, session: session), .working, "ui.157", "\(key): active check is yellow")
                session.running = false; session.evidence[stage] = "failed"
                try check(status(positive, session: session), .failed, "ui.125", "\(key): failed stage is red despite older success")
                try check(status(positive, stale: true, session: session), .unknown, "ui.368", "\(key): stale failure is gray")
                session.evidence[stage] = "done"
                try check(status(session: session), .unknown, "ui.368", "\(key): stage completion alone is gray")
            }
        }
        func resolve(_ key: String, _ evidence: [String: JSONValue], _ workflow: EnvironmentWorkflow = EnvironmentWorkflow()) -> DashboardStatus {
            DashboardStatus.resolve(key: key, stage: nil, session: LaunchSession(), workflow: workflow, evidence: evidence, stale: false)
        }
        try check(resolve("ssh_connected", ["ssh_connected": .bool(true)]), .unknown, "ui.368", "SSH without verified Guest is gray")
        try check(resolve("ssh_connected", ["ssh_connected": .bool(true), "guest_ready": .bool(false)]), .unknown, "ui.368", "Guest refusal overrides SSH presence")
        try check(resolve("steam_running", ["steam_process_count": .number(1)]), .success, "ui.dashboard.process", "Steam count proves only observed process")
        try check(resolve("steam_running", ["steam_process_count": .number(0)]), .unknown, "ui.368", "Zero Steam count is gray")
        for phase in [EnvironmentWorkflowPhase.startingFX, .connecting] {
            var workflow = EnvironmentWorkflow(); workflow.phase = phase
            try check(resolve(phase == .startingFX ? "fx_host_running" : "ssh_connected", [:], workflow), .working, "ui.157", "Workflow \(phase) is yellow")
        }
        for stage in [LaunchStage.checkingFXEntry, .waitingForFXReady, .verifyingFXIdentity] {
            var session = LaunchSession(); session.begin(root: "fixture"); session.current = stage
            try check(DashboardStatus.resolve(key: "fx_host_running", stage: .startingFX, session: session, workflow: EnvironmentWorkflow(), evidence: [:], stale: false), .working, "ui.157", "FX \(stage) is yellow")
            session.running = false; session.evidence[stage] = "failed"
            try check(DashboardStatus.resolve(key: "fx_host_running", stage: .startingFX, session: session, workflow: EnvironmentWorkflow(), evidence: [:], stale: false), .failed, "ui.125", "FX \(stage) failure is red")
        }
        var completed = LaunchSession(); completed.complete(["game_process_detected": .bool(true)], at: "fixture")
        for key in ["eac", "multiplayer"] {
            try check(DashboardStatus.resolve(key: key, stage: key == "eac" ? .checkingEAC : nil, session: completed, workflow: EnvironmentWorkflow(), evidence: ["game_process_detected": .bool(true), "eac": .bool(true), "multiplayer": .bool(true)], stale: false), .unknown, "ui.368", "\(key): game process and generic flags cannot establish success")
        }
        var previous = LaunchSession(); previous.begin(root: "/fixture/A.app"); previous.running = false
        let completedWorkflow = EnvironmentWorkflow(phase: .completed, launchesGame: true)
        let oldEvidence: [String: JSONValue] = ["fx_host_running": .bool(true)]
        for (root, expected, label) in [("/fixture/A.app", DashboardStatus.Tone.success, "same selected target"),
                                       ("/fixture/B.app", .unknown, "different selected target"),
                                       ("", .unknown, "no selected target")] {
            let input = DashboardStatus.boundInputs(root: root, session: previous, workflow: completedWorkflow, evidence: oldEvidence)
            try check(DashboardStatus.resolve(key: "fx_host_running", stage: .startingFX, session: input.0,
                                              workflow: input.1, evidence: input.2, stale: false),
                      expected, expected == .success ? "ui.dashboard.process" : "ui.368", "workflow evidence: \(label)")
        }
        try check(.activeRenderer(nil, mismatch: false), .working, "ui.hostNet.status.checking",
                  "a preference alone never verifies a renderer")
        try check(.activeRenderer(.vkd3d, mismatch: false), .success, "ui.graphics.session.dx12", "observed VKD3D")
        try check(.activeRenderer(.dxmt, mismatch: false), .success, "ui.graphics.session.dx11", "observed DXMT")
        try check(.activeRenderer(.dxmt, mismatch: true), .failed, "ui.dashboard.abnormal",
                  "a graphics conflict overrides the observation")
        for (dxmt, vkd3d, stale, expected): (Bool, Bool, Bool, DashboardStatus.Renderer?) in [
            (true, false, false, .dxmt), (false, true, false, .vkd3d),
            (true, false, true, nil), (true, true, false, nil), (false, false, false, nil)
        ] {
            guard DashboardStatus.Renderer.observed(dxmt: dxmt, vkd3d: vkd3d, stale: stale) == expected else {
                throw ErrorState("ASSERTION_FAILED", method: "live renderer evidence")
            }
            count += 1
        }
        let preferenceSuite = "HD2-graphics-preference-test.\(UUID())"
        guard let defaults = UserDefaults(suiteName: preferenceSuite) else {
            throw ErrorState("ASSERTION_FAILED", method: "temporary graphics preferences suite")
        }
        defer { defaults.removePersistentDomain(forName: preferenceSuite) }
        func preference() -> GraphicsPreference {
            GraphicsPreference.read(defaults, domain: preferenceSuite)
        }
        let scope = String(repeating: "a", count: 64), other = String(repeating: "b", count: 64)
        defaults.register(defaults: [GraphicsPreference.defaultKey: false])
        guard preference().defaultDX11 else { throw ErrorState("ASSERTION_FAILED", method: "fresh DX11") }
        defaults.removeObject(forKey: GraphicsPreference.key)
        defaults.set(false, forKey: GraphicsPreference.defaultKey)
        defaults.set([scope: "Proton-FX"], forKey: "NativeSelectedCompatibilityByEnvironment")
        defaults.set([other: "dx12", "bad": "dx11"], forKey: "NativePendingJEModeByEnvironment")
        var selected = preference()
        guard !selected.defaultDX11, selected.byEnvironment == [scope: "dx11", other: "dx12"] else {
            throw ErrorState("ASSERTION_FAILED", method: "preserve 1.6.4 user selection per disk")
        }
        selected.select(dx11: false, scope: scope, defaults: defaults)
        guard preference().byEnvironment[scope] == "dx12", !preference().defaultDX11 else {
            throw ErrorState("ASSERTION_FAILED", method: "no replay of retired tool choices")
        }
        selected.select(dx11: true, scope: nil, defaults: defaults)
        guard preference().defaultDX11 && preference().byEnvironment[other] == "dx12" else {
            throw ErrorState("ASSERTION_FAILED", method: "independent scopes")
        }
        count += 4
        let languageCases: [([String], String)] = [
            (["ar", "fr-CA", "zh-TW"], "fr"), (["zh-Hans-HK"], "zh-CN"),
            (["zh-Hant-CN"], "zh-TW"), (["zh-HK"], "zh-TW"), (["zh_MO"], "zh-TW"),
            (["zh-TW"], "zh-TW"), (["zh-SG"], "zh-CN"), (["zh-CN"], "zh-CN"),
            (["pt-PT", "en"], "pt-BR"), (["pt-BR"], "pt-BR"), (["ar", "pl"], "en"),
            ([], "en")
        ]
        for (preferences, expected) in languageCases {
            guard NativeLocalization.matchSystemLanguages(preferences) == expected else {
                throw ErrorState("ASSERTION_FAILED", method: "system languages " + preferences.joined(separator: ", "))
            }
            count += 1
        }
        guard Page.navigationPages == [.dashboard, .performance, .mods, .logs, .settings] else {
            throw ErrorState("ASSERTION_FAILED", method: "five-page Dashboard-first navigation")
        }
        count += 1
        print("PASS \(count) dashboard state matrix assertions (isolated; no live FX/game acceptance)")
    }
}

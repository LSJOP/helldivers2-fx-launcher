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
        try check(.dx11(enabled: false, checking: true, active: true, invalid: true),
                  .unknown, "ui.dashboard.dx11.disabled", "DX11 selection takes precedence")
        try check(.dx11(enabled: true, checking: true, active: false, invalid: true),
                  .working, "ui.dashboard.dx11.checking", "DXMT repair supersedes known invalid configuration")
        try check(.dx11(enabled: true, checking: false, active: true, invalid: true),
                  .failed, "ui.dashboard.dx11.inactive", "Known backend mismatch supersedes renderer evidence")
        try check(.dx11(enabled: true, checking: false, active: true, invalid: false),
                  .success, "ui.dashboard.dx11.active", "Verified DXMT process is green")
        try check(.dx11(enabled: true, checking: false, active: false, invalid: false),
                  .unknown, "ui.368", "No live renderer evidence is unverified")
        try check(.dx11(enabled: true, checking: false, active: false, invalid: false, pending: true),
                  .pending, "ui.graphics.pending", "Waiting for application is steady yellow")
        func graphics(_ renderer: DashboardStatus.Renderer?, wantsDXMT: Bool, checking: Bool = false,
                      invalid: Bool = false, pending: Bool = false) -> DashboardStatus {
            .graphics(renderer: renderer, preferredDXMT: wantsDXMT, checking: checking, invalid: invalid, pending: pending)
        }
        try check(graphics(nil, wantsDXMT: false), .unknown, "ui.368", "DX12 choice alone is unverified")
        try check(graphics(nil, wantsDXMT: true), .unknown, "ui.368", "DX11 choice alone is unverified")
        try check(graphics(.vkd3d, wantsDXMT: false), .success, "ui.dashboard.dx11.active", "Observed VKD3D is active")
        try check(graphics(.dxmt, wantsDXMT: true), .success, "ui.dashboard.dx11.active", "Observed DXMT is active")
        try check(graphics(.vkd3d, wantsDXMT: true), .pending, "ui.dashboard.graphics.waiting", "VKD3D remains visible while DXMT is pending")
        try check(graphics(nil, wantsDXMT: false, pending: true), .pending, "ui.dashboard.graphics.waiting", "DX12 recovery is pending")
        try check(graphics(.dxmt, wantsDXMT: true, invalid: true), .failed, "ui.dashboard.abnormal", "Graphics failure overrides active status")
        try check(graphics(nil, wantsDXMT: true, checking: true), .working, "ui.dashboard.dx11.checking", "Applying has its own state")
        for (dxmt, vkd3d, stale, expected): (Bool, Bool, Bool, DashboardStatus.Renderer?) in [
            (true, false, false, .dxmt), (false, true, false, .vkd3d),
            (true, false, true, nil), (true, true, false, nil), (false, false, false, nil)
        ] {
            guard DashboardStatus.Renderer.observed(dxmt: dxmt, vkd3d: vkd3d, stale: stale) == expected else {
                throw ErrorState("ASSERTION_FAILED", method: "live renderer evidence")
            }
            count += 1
        }
        func configuration(_ target: Bool?, _ configured: Bool? = nil,
                           renderer: DashboardStatus.Renderer? = nil, pending: Bool = false) -> DashboardStatus {
            .graphicsConfiguration(targetDX11: target, configuredDX11: configured,
                                   renderer: renderer, awaitingTarget: pending)
        }
        try check(configuration(true), .unknown, "ui.graphics.toolUnverified", "A DX11 preference alone is not verified")
        try check(configuration(false), .unknown, "ui.graphics.toolUnverified", "A DX12 preference alone is not verified")
        try check(configuration(true, pending: true), .pending, "ui.graphics.pending", "Offline DX11 preference waits to be applied")
        try check(configuration(false, pending: true), .pending, "ui.graphics.pending", "Offline DX12 preference waits to be applied")
        try check(configuration(true, false), .pending, "ui.graphics.pending", "Existing DX12 configuration does not overwrite the saved DX11 target")
        try check(configuration(false, true), .pending, "ui.graphics.pending", "Existing DX11 configuration does not verify DX12")
        try check(configuration(true, true), .unknown, "ui.graphics.configuredDX11", "Applied DX11 is configuration, not runtime")
        try check(configuration(false, false), .unknown, "ui.graphics.configuredDX12", "Applied DX12 is configuration, not runtime")
        try check(configuration(true, false, renderer: .vkd3d), .success, "ui.graphics.session.dx12", "A live VKD3D observation is not relabeled from preferences")
        try check(configuration(false, renderer: .dxmt), .success, "ui.graphics.session.dx11", "A live DXMT observation remains distinct from preference")
        try check(configuration(nil, true), .unknown, "ui.graphics.toolUnverified", "An external compatibility tool does not inherit old configuration")
        let preferenceSuite = "HD2-graphics-preference-test.\(UUID())"
        guard let defaults = UserDefaults(suiteName: preferenceSuite) else {
            throw ErrorState("ASSERTION_FAILED", method: "temporary graphics preferences suite")
        }
        defer { defaults.removePersistentDomain(forName: preferenceSuite) }
        func preference() -> JEGraphicsPreference {
            JEGraphicsPreference.read(defaults, domain: preferenceSuite)
        }
        func expectPreference(_ requested: Bool, _ source: JEGraphicsPreference.Source, _ name: String) throws {
            guard preference().dxmtRequested == requested, preference().source == source else {
                throw ErrorState("ASSERTION_FAILED", method: name)
            }
            count += 1; print("PASS \(name)")
        }
        try expectPreference(true, .defaultDX11, "Fresh or reset graphics preference is DirectX 11")
        defaults.register(defaults: [JEGraphicsPreference.legacyKey: false])
        try expectPreference(true, .defaultDX11, "Known automatic old register-only DX12 is not a user choice")
        defaults.set(false, forKey: JEGraphicsPreference.legacyKey)
        try expectPreference(false, .legacyStored, "Unattributed stored old DX12 is preserved")
        JEGraphicsPreference.saveExplicit(true, in: defaults)
        try expectPreference(true, .userSelected, "An explicit DX11 selection is recognized on the next read")
        JEGraphicsPreference.saveExplicit(false, in: defaults)
        try expectPreference(false, .userSelected, "An explicit DX12 selection survives restart")
        defaults.set(true, forKey: JEGraphicsPreference.legacyKey)
        try expectPreference(true, .legacyStored, "A stale provenance record cannot supersede a different legacy preference")
        JEGraphicsPreference.reset(in: defaults)
        try expectPreference(true, .defaultDX11, "Reset ignores any inherited register-only DX12 default")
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
        guard Page.navigationPages == [.dashboard, .performance, .logs, .settings] else {
            throw ErrorState("ASSERTION_FAILED", method: "four-page Dashboard-first navigation")
        }
        count += 1
        print("PASS \(count) dashboard state matrix assertions (isolated; no live FX/game acceptance)")
    }
}

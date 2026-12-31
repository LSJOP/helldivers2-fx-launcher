import Foundation
import Observation

/// Scoped to the existing Check Environment action. Never schedules background
/// checks. Journal entries can explain an offline environment but cannot fix it.
@MainActor @Observable
final class EnvironmentReview {
    typealias Health = EnvironmentHealth

    private(set) var report: Health?
    private(set) var proposal: Health.Proposal?
    private(set) var path: String?
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private lazy var journal = Health.Journal.load(defaults)
    let mods = ModManager()

    init() {
        defaults = NativeLocalization.isolatedUXSmoke ? nil : .standard
    }

    func clear() {
        report = nil
        proposal = nil
        path = nil
    }

    func last(fx: String?, image: String?) -> Health? {
        guard let fx, let image else { return nil }
        return journal.last(for: Health.Binding.key(fx: fx, image: image))
    }

    func host(pressure: String, launch: [String: JSONValue]? = nil) async -> Health.Host {
        await Task.detached(priority: .utility) {
            Health.Host.read(pressure: pressure, fx: launch?["fx_path"]?.text, disk: launch?["expected_disk_path"]?.text)
        }.value
    }

    func unavailable(root: String, host: Health.Host, failure: ErrorState) {
        clear()
        path = root
        report = .disconnected(host, code: failure.code, recovery: failure.details["recovery"]?.text)
    }

    func inventory(_ launch: [String: JSONValue], plan: DeploymentPlan, state: AppState,
                   generation: String) async throws -> Health.Mods {
        let snapshot = plan.snapshot
        guard !snapshot.gameRunning, snapshot.facts["game"] == "present",
              snapshot.facts["game_library_count"] == "1", snapshot.facts["game_build"] != nil else { return .init() }
        do {
            return try await mods.inspect(.init(operation: .scan), state: state, launch: launch,
                                          boot: snapshot.boot, generation: generation).inventory
        } catch let error as ModFailure {
            switch error.code {
            case .running, .busy: throw ErrorState("GAME_RUNNING")
            case .update: return .init(issues: [.updating])
            case .recovery: return .init(issues: [.modsPending])
            case .conflict, .overlap: return .init(issues: [.conflict])
            case .target: return .init(issues: [.uncertain])
            default: return .init(issues: [.uncertain])
            }
        } catch let error as ErrorState where ["GAME_RUNNING", "CANCELLED", "TARGET_CHANGED", "CONFIG_CHANGED"].contains(error.code) {
            throw error
        } catch {
            try Task.checkCancellation()
            return .init(issues: [.uncertain])
        }
    }

    func restoreVanilla(_ launch: [String: JSONValue], proposal: Health.Proposal, state: AppState)
        async throws -> (inventory: Health.Mods, generation: String) {
        let before = proposal.evidence.mods
        guard proposal.action == .vanilla, before.canDisable, let token = before.token else {
            throw ErrorState("CONFIG_CHANGED")
        }
        do {
            let (after, generation) = try await mods.inspect(.init(operation: .disableAll, token: token), state: state, launch: launch,
                boot: proposal.binding.boot, generation: proposal.binding.generation)
            guard after.build == before.build, after.enabled.isEmpty, after.issues.isEmpty else {
                throw ErrorState("VERIFY_FAILED")
            }
            return (after, generation)
        } catch let error as ModFailure {
            switch error.code {
            case .restored: throw ErrorState("DEPLOYMENT_FAILED", details: ["recovery": .string("restored")])
            case .recovery: throw ErrorState("RECOVERY_REQUIRED")
            case .running, .busy: throw ErrorState("GAME_RUNNING")
            case .stale, .target, .changed: throw ErrorState("CONFIG_CHANGED")
            default: throw ErrorState("VERIFY_FAILED")
            }
        }
    }

    func publish(root: String, binding: Health.Binding, evidence: Health.Evidence) {
        let current = Health.assess(evidence)
        path = root
        report = current
        proposal = current.repair.map { .init(action: $0, binding: binding, evidence: evidence) }
        journal.remember(current, for: binding.key)
        journal.save(defaults)
    }

    func take(_ id: UUID) -> Health.Proposal? {
        guard let proposal, proposal.id == id else { return nil }
        self.proposal = nil
        return proposal
    }

    func record(_ proposal: Health.Proposal, _ result: Health.Journal.Event.Result, receipt: UUID? = nil) {
        journal.record(proposal, result: result, receipt: receipt)
        journal.save(defaults)
    }

    /// Paths are only shown in the existing redacted session log. Do not
    /// include user launch options, machine IDs, raw MOD names or credentials.
    static func details(_ evidence: Health.Evidence, image: String?) -> [String] {
        let host = evidence.host, snapshot = evidence.plan.snapshot
        let facts = snapshot.facts, graphics = evidence.graphics
        func scopedPath(_ path: String?, home: String?) -> String {
            guard var value = path, value.hasPrefix("/"), !value.contains("\n"), !value.contains("\r"),
                  value.utf8.count <= 4096 else { return "?" }
            if let home, !home.isEmpty, value.hasPrefix(home + "/") { value = "~" + value.dropFirst(home.count) }
            return value
        }
        func bytes(_ value: Int64?) -> String {
            guard let value else { return "?" }
            return ByteCountFormatter.string(fromByteCount: value, countStyle: .binary)
        }
        let mac = FileManager.default.homeDirectoryForCurrentUser.path
        let library = facts["fx_path"].map { GraphicsModeService.wmtr(URL(fileURLWithPath: $0)).path }
        let game = scopedPath(facts["game_library"], home: facts["home"])
        let title = game == "?" ? game : game + "/steamapps/common/Helldivers 2"
        let steam = "~/.local/share/Steam"
        let mode = evidence.mode
        let requested = mode == .dx11 ? "DX11" : "DX12"
        let tool = graphics["tool"]?.text ?? ""
        let mapped = [GuestService.protonFX, ProtonJERelease.version].contains(tool) ? tool : "?"
        let actual = graphics["graphics"]?.text ?? "?"
        let components = mode == .dx11 ? "DXMT / DXGI / D3D11 / WineMetal" : "VKD3D-Proton / DXGI / D3D12"
        let version = mode == .dx11 ? (graphics["version"]?.text ?? "?") : ProtonJERelease.version
        let prefix = mode == .dx11 ? steam + "/steamapps/compatdata/553850-proton-fx-reclaim" :
            (game == "?" ? game : game + "/steamapps/compatdata/553850")
        var rows = [
            "macOS \(host.os) · \(host.architecture) · \(host.chip) · RAM \(bytes(Int64(host.memory))) · \(host.pressure) · free \(bytes(host.free))",
            "FX \(snapshot.fxVersion) · \(scopedPath(facts["fx_path"], home: mac)) · \(scopedPath(image, home: mac))",
            "FX Host · \(scopedPath(library, home: mac))",
            "SteamOS \(snapshot.osVersion) · \(snapshot.architecture) · SSH · free \(bytes(snapshot.freeBytes)) · Steam Runtime 4 \(facts["steam_runtime_build"] ?? "?")",
            "553850 · Build ID \(facts["game_build"] ?? "?") · \(title)",
            "\(requested) → \(actual) · \(mapped) · \(components) · \(version) · \(steam)/compatibilitytools.d/\(mode.tool)",
            "Prefix · \(graphics["prefix"]?.text ?? "?") · \(prefix)",
            "MetalFX · spatial=\(host.spatial) · generation=\(host.generation) · requested=\(evidence.requestedGeneration)"
        ]
        if let history = evidence.history {
            rows.append("FX · \(history.ended.formatted()) · \(history.renderer.rawValue) · MetalFX 2×=" +
                        (history.generation.map { $0.enabled ? "on" : $0.fallback?.rawValue ?? "off" } ?? "?"))
        }
        if let count = evidence.mods.token == nil ? nil : evidence.mods.enabled.count {
            rows.append("MOD · \(count) · vanilla=\(evidence.mods.canDisable || count == 0 && evidence.mods.issues.isEmpty)")
        }
        return rows
    }
}

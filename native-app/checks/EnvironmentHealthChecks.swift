#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Foundation

/// All inputs are in-memory observations or disposable defaults. No app
/// initialization, FX discovery, keychain access, network or Guest actions.
@main
struct EnvironmentHealthChecks {
    typealias Health = EnvironmentHealth

    static func main() throws {
        var count = 0
        func check(_ ok: Bool, _ label: String) {
            precondition(ok, label)
            count += 1
            print("PASS \(label)")
        }
        let profile = try EnvironmentProfile.load(URL(fileURLWithPath: "Resources/environment-profile-v1.json"))
        let catalog = try ModCatalog.load(from: URL(fileURLWithPath: "Resources/mod-catalog.json"))
        let digest = String(repeating: "f", count: 64)
        let boot = UUID().uuidString.lowercased()
        func host(_ os: String = "26.1", pressure: String = "normal", free: Int64? = 50 << 30,
                  access: Bool = true, generation: Bool = true) -> Health.Host {
            .init(os: os, architecture: "arm64", chip: "Apple Silicon", pressure: pressure,
                  memory: 24 << 30, free: free, access: access, spatial: true, generation: generation)
        }
        let steam = try LaunchOptionsAdapter.merge("%command%", managed: profile.launchOptions)
        func sample(_ mode: GraphicsMode = .dx11, mac: Health.Host? = nil, previous: String? = "700",
                    requested: Bool = false, history: FXGamePerformance.Record? = nil,
                    change: (inout DeploymentSnapshot) -> Void = { _ in }) -> Health.Evidence {
            var snapshot = DeploymentSnapshot(target: "fixture", boot: boot, revision: "revision", fxVersion: "1.14.0",
                osVersion: "0.4.5", architecture: "aarch64", steamRunning: false, gameRunning: false,
                freeBytes: 32 << 30, facts: ["steam": "present", "game": "present", "game_library_count": "1",
                    "game_library": "/fixture", "game_build": "700", "game_build_state": "ready", "game_manifest_hash": digest,
                    "graphics_backend": mode.renderer, "fex_status": "normal", "fex_runtime": "ready", "proton_manifest": "verified"],
                values: ["launch": steam, "tool": mode.tool, "proton_package": ProtonJERelease.digest])
            change(&snapshot)
            return .init(host: mac ?? host(), mode: mode, plan: DeploymentPlanBuilder.build(snapshot, profile: profile),
                graphics: ["boot": .string(boot), "tool": .string(mode.tool), "graphics": .string(mode.renderer),
                           "migration": .bool(false), "runtime": .bool(true), "version": .string("fixture"),
                           "prefix": .string("ready"), "compatible": .string("verified"), "review_id": .string(digest),
                           "vkd3d": .bool(true), "options": .string("ready"), "game_manifest_hash": .string(digest)],
                mods: .init(build: "700", token: digest), previousBuild: previous, requestedGeneration: requested, history: history)
        }
        func issue(_ item: Health.Issue, _ evidence: Health.Evidence) -> Bool {
            Health.assess(evidence).observations.contains { $0.issue == item }
        }
        for mode in [GraphicsMode.dx11, .dx12] {
            let ok = Health.assess(sample(mode))
            check(ok.environmentVerified && !ok.needsAttention && ok.repair == nil, "\(mode.rawValue) healthy, no writes")
        }
        check(issue(.gameChanged, sample(previous: "699")), "Build ID changed, no unsolicited redeployment")
        check(issue(.host, sample(mac: host("13.1"))), "unsupported macOS")
        check(issue(.pressure, sample(mac: host(pressure: "critical"))), "current pressure")
        check(issue(.space, sample(mac: host(free: 0))), "host storage")
        check(issue(.access, sample(mac: host(access: false))), "disk permission")
        check(issue(.busy, sample { $0.gameRunning = true }), "game in progress")
        check(issue(.install, sample { $0.facts["game"] = "missing" }), "missing title")
        check(issue(.oldFX, sample { $0.fxVersion = "1.13.9" }), "unsupported FX")
        check(issue(.updating, sample { $0.facts["game_build"] = nil; $0.facts["game_build_state"] = "updating" }),
              "in-progress Steam update")
        let duplicate = sample { $0.facts["game_library_count"] = "2" }
        check(Health.assess(duplicate).repair == nil && issue(.uncertain, duplicate), "ambiguous libraries")
        let unknown = sample { $0.values["tool"] = nil }
        check(!issue(.unknownTool, unknown) && Health.assess(unknown).repair == nil, "unreadable mapping is not foreign")
        check(issue(.unknownTool, sample { $0.values["tool"] = "custom" }), "foreign mapping kept")
        let missingFEX = sample {
            $0.facts["fex_status"] = "missing"
            $0.facts["fex_runtime"] = nil
            $0.facts["fex_reason"] = "FEX_MISSING"
        }
        check(Health.assess(missingFEX).repair == .dependencies, "known missing dependency")
        check(Health.assess(sample {
            $0.facts["fex_status"] = "missing"
            $0.facts["fex_reason"] = "FEX_MISSING"
            $0.facts["game"] = "UNKNOWN"
        }).repair == nil, "do not repair while the title status is uncertain")
        check(Health.assess(sample { $0.facts["fex_status"] = "unknown"; $0.facts["fex_reason"] = "UNRECOGNIZED" }).repair == nil,
              "unattributed FEX issue")
        let missingJE: (inout DeploymentSnapshot) -> Void = {
            $0.values["proton_package"] = "missing"
            $0.facts["proton_manifest"] = nil
        }
        check(Health.assess(sample(change: missingJE)).repair == nil, "DX11 never reinstalls the DX12 tool")
        let je = sample(.dx12, change: missingJE)
        check(Health.assess(je).repair == .setup && je.plan.forEnvironmentRepair(.dx12).executable.map(\.id) == ["proton"],
              "restore only the missing component")
        check(Health.assess(sample(.dx12) { missingJE(&$0); $0.freeBytes = 10 }).repair == nil, "no disk space, no overwrite")
        let launch = sample { $0.values["launch"] = "%command%" }
        let setup = launch.plan.forEnvironmentRepair(.dx11)
        var after = sample().plan.snapshot
        check(setup.preservesDX11Files(after: after), "launch options do not invalidate the verified DX11 files")
        after.boot = UUID().uuidString
        check(!setup.preservesDX11Files(after: after), "recheck graphics after reboot")
        after = sample().plan.snapshot
        after.facts["game_manifest_hash"] = "new manifest"
        check(!setup.preservesDX11Files(after: after), "recheck graphics after title change")
        check(Health.assess(launch).repair == .setup && launch.plan.forEnvironmentRepair(.dx11).executable.map(\.id) == ["launch"],
              "only Steam launch options change")
        var broken = sample()
        broken.graphics["prefix"] = .string("repair")
        check(Health.assess(broken).repair == .graphics && issue(.prefix, broken), "managed Prefix drift")
        var outdated = broken
        outdated.graphics["boot"] = .string(UUID().uuidString.lowercased())
        check(Health.assess(outdated).repair == nil, "reject graphics receipts from a different boot")
        outdated = broken
        outdated.graphics["review_id"] = .string(String(repeating: "z", count: 64))
        check(Health.assess(outdated).repair == nil, "malformed graphics review")
        outdated = broken
        outdated.host = host(free: nil)
        check(Health.assess(outdated).repair == nil, "unknown free space never authorizes repair")
        broken.graphics["game_manifest_hash"] = .string("new")
        check(Health.assess(broken).repair == nil, "new title invalidates graphics receipt")
        broken = sample()
        broken.graphics["compatible"] = .string("damaged")
        check(Health.assess(broken).repair == .graphics, "verified damaged DXMT")
        broken.graphics["compatible"] = .string("unknown")
        check(Health.assess(broken).repair == nil, "unverifiable DXMT never replaced")
        broken = sample { $0.values["tool"] = GraphicsMode.dx12.tool; $0.facts["graphics_backend"] = "vulkan" }
        broken.graphics["tool"] = .string(GraphicsMode.dx12.tool)
        broken.graphics["graphics"] = .string("vulkan")
        check(Health.assess(broken).repair == .graphics, "preference differs from observed renderer")
        broken.graphics["migration"] = .bool(true)
        check(Health.assess(broken).repair == nil && issue(.recovery, broken), "preexisting transaction must be reviewed")
        broken = sample()
        broken.graphics = [:]
        check(Health.assess(broken).repair == nil && !Health.assess(broken).environmentVerified, "failed graphics probe")
        broken = sample()
        broken.mods = .init(issues: [.uncertain])
        check(Health.assess(broken).build == "700" && issue(.uncertain, broken), "Build ID independent of MOD availability")
        check(issue(.generationMode, sample(.dx12, requested: true)), "DX12 has no launcher frame generation control")
        check(issue(.generation, sample(mac: host(generation: false), requested: true)), "MetalFX hardware unavailable")
        var fx = sample(requested: true)
        fx.graphics["display"] = .object(["spatial": .bool(true)])
        check(issue(.generation, fx), "spatial scaling conflicts with frame generation")
        for (fallback, reason) in [(FXGamePerformance.OfficialSample.Fallback.initialization, Health.Issue.metalFailure),
                                    (.tooSlow, .slow), (.tooFast, .fast), (.format, .format), (.vr, .vr)] {
            let record = FXGamePerformance.Record(id: "fixture", ended: Date(), renderer: .dxmt, average: 60,
                median: nil, low1: nil, runSeconds: nil, focusedSurface: nil, protonVersion: nil, longFrameCount: nil,
                longFrameWindowSeconds: nil, hitchCountOver50ms: nil, longestFrameMs: nil,
                generation: .init(enabled: false, game: 12, screen: 60, limit: 120, fallback: fallback))
            let observation = sample(requested: true, history: record)
            check(issue(reason, observation) && Health.assess(observation).repair == nil, "MetalFX fallback \(fallback.rawValue)")
        }
        func mod(_ name: String, missing: Bool = false, stale: Bool = false, changed: Bool = false) -> ModInventory.Item {
            .init(id: name, name: name, version: "1", author: "", category: "", origin: "managed", content: nil,
                  enabled: true, changed: changed, stale: stale, dependencyIssue: missing, rollback: false,
                  adopted: false, localized: false, order: 0, size: 10, installedAt: nil, updatedAt: nil, banks: nil,
                  files: ["same.patch_0"], requiredBy: [], requires: nil, repairable: nil, filesOK: !changed)
        }
        func assessMods(_ items: [ModInventory.Item], pending: Bool = false, external: Bool = false) -> Health.Evidence {
            let inventory = ModInventory(token: digest, build: "700", target: "fixture", free: 123, items: items,
                                         pending: pending, external: external, canUndoOrder: false, canClean: false, canResetOrder: nil)
            var value = sample()
            value.mods = .assess(inventory, catalog: catalog, incompatible: ["incompatible"])
            return value
        }
        let conflict = assessMods([mod("one"), mod("two")])
        check(issue(.conflict, conflict) && Health.assess(conflict).repair == .vanilla, "conflict allows confirmed vanilla play")
        check(issue(.stale, assessMods([mod("one", stale: true)])), "build-sensitive MOD")
        check(issue(.dependency, assessMods([mod("one", missing: true)])), "missing dependency")
        check(issue(.incompatible, assessMods([mod("incompatible")])), "existing negative verification")
        for condition in [assessMods([mod("one", changed: true)]), assessMods([mod("one")], pending: true),
                          assessMods([mod("one")], external: true)] {
            check(Health.assess(condition).repair == nil, "do not disable altered, pending or unmanaged files")
        }
        let root = ["expected_fx_file": JSONValue.string("test-instance"), "expected_disk_file": .string("disk"),
                    "expected_disk_stamp": .string("private-stamp")]
        func binding(_ session: String = boot, generation: String = "A", image: String = "secret-image",
                     mode: GraphicsMode = .dx11) -> Health.Binding? {
            .init(launch: root, image: image, generation: generation, boot: session, scope: "private-id", mode: mode)
        }
        let live = binding()!
        var dx12 = sample(.dx12)
        dx12.graphics["options"] = .string("repair")
        check(Health.Proposal(action: .graphics, binding: binding(mode: .dx12)!, evidence: dx12).removesDX11,
              "explicitly preview removal of the DX11 argument")
        let proposal = Health.Proposal(action: .setup, binding: live, evidence: launch)
        check(proposal.changedLaunchKeys.contains("FEX_DISKCACHE") &&
              proposal.changedLaunchKeys.allSatisfy { !$0.contains("=") }, "preview only changed key names")
        try proposal.validate(current: live)
        for mismatch in [nil, binding(UUID().uuidString), binding(generation: "B"), binding(image: "other"), binding(mode: .dx12)] {
            do { try proposal.validate(current: mismatch); preconditionFailure("stale authorization") }
            catch let error as ErrorState { check(error.code == "CONFIG_CHANGED", "stale authorization rejected") }
        }
        var recovery = launch
        recovery.recovery = .blocked
        check(Health.assess(recovery).repair == nil, "unknown prior operation blocks repair")
        let receipt = UUID()
        recovery.recovery = .init(id: receipt, steps: ["launch"], fingerprint: digest)
        check(Health.assess(recovery).repair == .restore, "restore before reconfiguration")
        var journal = Health.Journal()
        let valid = Health.assess(sample())
        let offline = Health.disconnected(host(), code: "FX_NOT_RUNNING")
        check(offline.repair == nil && offline.observations.map(\.grade) == [.unavailable], "offline is unavailable")
        for code in ["SSH_DISCONNECTED", "SSH_CONNECTION_TIMEOUT", "SSH_CONNECTION_REFUSED"] {
            let result = Health.disconnected(host(), code: code)
            check(result.repair == nil && result.observations.first?.issue == .connect &&
                  result.observations.first?.grade == .unavailable, "disconnected SSH is not damage")
        }
        check(Health.disconnected(host(), code: "FX_LOCATED").observations.first?.issue == .located,
              "relocated FX is neither absent nor approved to start")
        check(Health.disconnected(host(), code: "FX_SSH_DISABLED").observations.first?.issue == .ssh,
              "respect disabled SSH")
        let defaultsName = "LauncherFixture.health.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: defaultsName)!
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        for item in [valid, offline, Health.assess(broken)] { journal.remember(item, for: live.key) }
        for result in [Health.Journal.Event.Result.started, .restored] { journal.record(proposal, result: result, receipt: receipt) }
        journal.save(defaults)
        let loaded = Health.Journal.load(defaults)
        check(loaded.last(for: live.key) == valid && loaded.last(for: binding(image: "other")!.key) == nil,
              "last verified result isolated by target and preserved offline")
        check(loaded.repairs.count == 1 && loaded.repairs[0].receipt == receipt && loaded.repairs[0].result == .restored,
              "one bounded history entry per repair")
        let persisted = String(decoding: defaults.data(forKey: Health.Journal.storageKey)!, as: UTF8.self)
        check(!["private-id", "secret-image", "private-stamp", "test-instance", digest, "%command%", "/fixture"].contains {
            persisted.contains($0)
        }, "journal contains no raw environment, token, configuration or user path")
        let acf = #""AppState" { "appid" "553850" "installdir" "Helldivers 2" "buildid" "128" "StateFlags" "4" "misc" { "buildid" "999" } }"#
        check(try SteamVDF(acf).installedGameBuild() == "128", "bounded title manifest")
        for invalid in [acf.replacingOccurrences(of: "553850", with: "1"), acf.replacingOccurrences(of: "\"4\"", with: "\"6\""),
                        acf.replacingOccurrences(of: "\"128\"", with: "\"128\" \"buildid\" \"899\"")] {
            check((try? SteamVDF(invalid).installedGameBuild()) == nil, "other title, update or ambiguous manifest refused")
        }
        print("PASS \(count) environment health checks")
    }
}

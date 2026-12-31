import Foundation

/// Evidence for display only. No stored report, path or repair history grants
/// permission to write. The live authorization is deliberately not Codable.
struct EnvironmentHealth: Codable, Equatable {
    enum Grade: String, Codable {
        case normal, attention, repairable, manual, unavailable

        var key: String {
            switch self {
            case .normal: "ui.health.normal"
            case .attention: "ui.health.attention"
            case .repairable: "ui.health.repairable"
            case .manual: "ui.health.manual"
            case .unavailable: "ui.health.unavailable"
            }
        }
    }

    enum Area: String, Codable {
        case system, memory, space, access, fx, image, connection, steam, game, build, fex
        case proton, launch, mapping, runtime, graphics, prefix, metalFX, generation, mods, repair
    }

    enum Issue: String, Codable {
        case host, pressure, space, access, noFX, selectFX, oldFX, image, connect, install, steam, updating
        case uncertain, gameChanged, components, launch, graphics, prefix, integrity, unsupported, runtime, unknownTool
        case generation, slow, fast, format, vr, metalFailure, modsPending, external, changed, conflict, stale, dependency
        case incompatible, recovery, restored, outdated, restart, busy, credentials, generationMode, located, ssh

        var key: String {
            switch self {
            case .host: "ui.health.host"
            case .pressure: "ui.health.pressure"
            case .space: "ui.health.space"
            case .access: "ui.health.access"
            case .noFX: "ui.health.noFX"
            case .located: "ui.health.located"
            case .ssh: "ui.health.ssh"
            case .selectFX: "ui.fx.choose"
            case .oldFX: "ui.fx.upgrade"
            case .image: "ui.health.image"
            case .connect: "ui.health.connect"
            case .install: "ui.game.installRequired"
            case .steam: "ui.health.steam"
            case .updating: "ui.health.updating"
            case .uncertain: "ui.health.uncertain"
            case .gameChanged: "ui.health.gameChanged"
            case .components: "ui.health.components"
            case .launch: "ui.health.launch"
            case .graphics: "ui.health.graphics"
            case .prefix: "ui.health.prefix"
            case .integrity: "ui.fx.integrityFailed"
            case .unsupported: "ui.fx.componentMissing"
            case .runtime: "ui.graphics.fxRuntimeMissing"
            case .unknownTool: "ui.health.unknownTool"
            case .generation: "ui.health.generation"
            case .generationMode: "ui.health.generationMode"
            case .slow: "ui.health.slow"
            case .fast: "ui.health.fast"
            case .format: "ui.health.format"
            case .vr: "ui.health.vr"
            case .metalFailure: "ui.health.metalFailure"
            case .modsPending: "ui.mod.errRecovery"
            case .external: "ui.health.external"
            case .changed: "ui.mod.errChanged"
            case .conflict: "ui.mod.errConflict"
            case .stale: "ui.mod.errUpdate"
            case .dependency: "ui.mod.errMissing"
            case .incompatible: "ui.mod.errVersion"
            case .recovery: "ui.health.recovery"
            case .restored: "ui.graphics.session.restored"
            case .outdated: "ui.health.outdated"
            case .restart: "ui.health.restart"
            case .busy: "ui.health.busy"
            case .credentials: "ui.health.credentials"
            }
        }
    }

    enum Repair: String, Codable {
        case dependencies, setup, graphics, vanilla, restore
        var key: String {
            switch self {
            case .dependencies: "ui.health.fixDependencies"
            case .setup: "ui.health.fixSetup"
            case .graphics: "ui.health.fixGraphics"
            case .vanilla: "ui.health.fixMods"
            case .restore: "ui.health.fixRestore"
            }
        }
    }

    struct Finding: Codable, Equatable, Identifiable {
        let area: Area
        let grade: Grade
        let issue: Issue?
        var id: String { area.rawValue + "." + (issue?.rawValue ?? grade.rawValue) }
    }

    struct Host: Codable, Equatable {
        let os, architecture, chip, pressure: String
        let memory: Int
        let free: Int64?
        let access: Bool?
        let spatial, generation: Bool

        var compatible: Bool { architecture == "arm64" && (Int(os.split(separator: ".").first ?? "") ?? 0) >= 14 }

        /// Only inspect the current image after explicit selection and binding.
        static func read(pressure: String, fx: String?, disk: String?) -> Self {
            let system = SystemProbe.systemInfo()
            let manager = FileManager.default
            let volume = disk.map { URL(fileURLWithPath: $0) } ?? manager.homeDirectoryForCurrentUser
            let free = try? volume.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                .volumeAvailableCapacityForImportantUsage
            var access: Bool?
            if let fx, let disk {
                access = manager.isExecutableFile(atPath: fx + "/Contents/MacOS/steamac-vm") &&
                    manager.isReadableFile(atPath: disk) && manager.isWritableFile(atPath: disk) &&
                    manager.isExecutableFile(atPath: volume.deletingLastPathComponent().path)
            }
            return Self(os: system["os_version"]?.text ?? "?", architecture: system["arch"]?.text ?? "?",
                        chip: SystemProbe.chipName() ?? "?", pressure: pressure, memory: SystemProbe.memoryBytes() ?? 0,
                        free: free, access: access, spatial: FXSupport.spatialSupported, generation: FXSupport.deviceSupported)
        }
    }

    struct Mods: Equatable {
        var build: String?
        var token: String?
        var issues: [Issue] = []
        var enabled: [String] = []
        var canDisable = false

        static func assess(_ inventory: ModInventory, catalog: ModCatalog, incompatible: Set<String>) -> Self {
            let active = inventory.items.filter(\.enabled)
            let ids = Set(active.map(\.id))
            var issues: [Issue] = []
            if inventory.pending { issues.append(.modsPending) }
            if inventory.external { issues.append(.external) }
            if inventory.items.contains(where: { $0.changed || ($0.enabled && $0.filesOK == false) }) { issues.append(.changed) }
            if active.contains(where: \.dependencyIssue) { issues.append(.dependency) }
            if active.contains(where: \.stale) { issues.append(.stale) }
            if !ids.isDisjoint(with: incompatible) { issues.append(.incompatible) }
            // Sharing a patch bank is legal. Only a declared conflict or the
            // same installed destination owned by different items is a clash.
            var destinations = Set<String>()
            if active.contains(where: { item in
                catalog[item.id]?.conflicts.contains(where: ids.contains) == true ||
                    item.files.contains { !destinations.insert($0).inserted }
            }) { issues.append(.conflict) }
            let names = active.filter(\.managed).map(\.name)
            return Self(build: inventory.build, token: inventory.token, issues: issues, enabled: names,
                        canDisable: !names.isEmpty && !inventory.pending && !issues.contains(.changed) &&
                            active.allSatisfy(\.managed) && inventory.canReturnToVanilla)
        }
    }

    struct Evidence {
        var host: Host
        let mode: GraphicsMode
        var plan: DeploymentPlan
        var graphics: [String: JSONValue]
        var mods: Mods
        let previousBuild: String?
        var requestedGeneration: Bool
        let history: FXGamePerformance.Record?
        var recovery: DeploymentRecovery? = nil
    }

    let date: Date
    let host: Host
    var build: String?
    var mode: GraphicsMode?
    var findings: [Finding] = []
    var repair: Repair?
    var activeMods: Int?
    var environmentVerified = false
    var observations: [Finding] { findings.filter { $0.issue != nil } }
    var needsAttention: Bool { !observations.isEmpty }

    private mutating func add(_ area: Area, _ grade: Grade, _ issue: Issue? = nil) {
        findings.append(.init(area: area, grade: grade, issue: issue))
    }

    private static func system(_ host: Host, required: Int64 = 0, guestFree: Int64? = nil) -> Self {
        var report = Self(date: Date(), host: host)
        if !host.compatible { report.add(.system, .manual, .host) }
        else { report.add(.system, host.chip == "?" ? .unavailable : .normal) }
        switch host.pressure {
        case "critical", "warning": report.add(.memory, .attention, .pressure)
        case "normal": report.add(.memory, host.memory > 0 ? .normal : .unavailable)
        default: report.add(.memory, .unavailable)
        }
        if host.free.map({ $0 < 1_048_576 }) == true || guestFree.map({ $0 < required + 1_048_576 }) == true {
            report.add(.space, .manual, .space)
        } else if host.free == nil { report.add(.space, .unavailable, .uncertain) }
        else { report.add(.space, .normal) }
        if host.access == false { report.add(.access, .manual, .access) }
        else { report.add(.access, host.access == true ? .normal : .unavailable) }
        return report
    }

    static func disconnected(_ host: Host, code: String, recovery: String? = nil) -> Self {
        var report = system(host)
        switch code {
        case "HOST_REVIEW_FAILED": break // the specific Host findings are already present
        case "FX_UNAVAILABLE", "FX_ENTRY_MISMATCH", "FX_INSTANCE_MISMATCH": report.add(.fx, .manual, .noFX)
        case "FX_SELECTION_REQUIRED": report.add(.fx, .manual, .selectFX)
        case "FX_LOCATED": report.add(.fx, .attention, .located)
        case "FX_UPDATE_REQUIRED": report.add(.fx, .manual, .oldFX)
        case "FX_INTEGRITY_UNVERIFIED": report.add(.fx, .manual, .integrity)
        case "FX_IDENTITY_UNVERIFIED", "GRAPHICS_DISK_UNVERIFIED": report.add(.image, .manual, .image)
        case "TARGET_CHANGED", "CONFIG_CHANGED", "CREDENTIAL_SCOPE_CHANGED": report.add(.image, .unavailable, .outdated)
        case "GAME_RUNNING", "BUSY": report.add(.game, .unavailable, .busy)
        case "GAME_UPDATING": report.add(.game, .attention, .updating)
        case "SSH_AUTH_FAILED", "CREDENTIAL_REQUIRED", "SSH_PASSWORD_REQUIRED": report.add(.connection, .manual, .credentials)
        case "FX_SSH_DISABLED", "FX_SSH_PORT_MISMATCH": report.add(.connection, .manual, .ssh)
        case "FX_NOT_RUNNING", "SSH_UNAVAILABLE", "SSH_TIMEOUT", "SSH_DISCONNECTED",
             "SSH_CONNECTION_TIMEOUT", "SSH_CONNECTION_REFUSED", "STEAMOS_LOGIN_TIMEOUT",
             "STEAMOS_START_FAILED", "STEAMOS_SESSION_UNVERIFIED": report.add(.connection, .unavailable, .connect)
        case "RECOVERY_REQUIRED", "GRAPHICS_RECOVERY_REQUIRED": report.add(.repair, .manual, .recovery)
        case "INSUFFICIENT_SPACE": report.add(.space, .manual, .space)
        case "CANCELLED": report.add(.connection, .unavailable)
        default: report.add(.connection, .unavailable, .uncertain)
        }
        if recovery == "restored" { report.add(.repair, .attention, .restored) }
        return report
    }

    static func assess(_ evidence: Evidence) -> Self {
        let plan = evidence.plan
        let snapshot = plan.snapshot
        let base = plan.forEnvironmentRepair(evidence.mode)
        let required = base.executable.reduce(Int64(0)) { $0 + $1.estimatedBytes }
        var report = system(evidence.host, required: required, guestFree: snapshot.freeBytes)
        report.mode = evidence.mode
        report.build = snapshot.facts["game_build"]
        let supported = FXSupport.accepts(snapshot.fxVersion)
        report.add(.fx, supported ? .normal : .manual, supported ? nil : .oldFX)
        report.add(.image, .normal)
        report.add(.connection, .normal)
        if snapshot.gameRunning {
            report.add(.game, .unavailable, .busy)
            return report
        }
        let eligible = !report.findings.contains { $0.grade == .manual } &&
            evidence.host.access == true && evidence.host.free != nil
        let steam = snapshot.facts["steam"] == "present"
        let game = snapshot.facts["game"] == "present"
        let unique = snapshot.facts["game_library_count"] == "1"
        if steam { report.add(.steam, .normal) }
        else if snapshot.facts["steam"] == "missing" { report.add(.steam, .manual, .steam) }
        else { report.add(.steam, .unavailable, .uncertain) }
        if !game {
            let missing = snapshot.facts["game"] == "missing"
            report.add(.game, missing ? .manual : .unavailable, missing ? .install : .uncertain)
        } else if !unique {
            report.add(.game, .unavailable, .uncertain)
        } else {
            report.add(.game, .normal)
            if let build = report.build {
                let changed = evidence.previousBuild.map { $0 != build } ?? false
                report.add(.build, changed ? .attention : .normal, changed ? .gameChanged : nil)
            } else if snapshot.facts["game_build_state"] == "updating" {
                report.add(.build, .attention, .updating)
            } else { report.add(.build, .unavailable, .uncertain) }
        }
        let titleReady = steam && game && unique && report.build != nil &&
            snapshot.facts["game_build_state"] == "ready" && !evidence.mods.issues.contains(.updating) &&
            (evidence.mods.build == nil || evidence.mods.build == report.build)
        let knownTool = snapshot.values["tool"].map {
            ["", GuestService.protonFX, ProtonJERelease.version].contains($0)
        } == true
        let fex = plan.operations.first { $0.component == "fex" }
        let fexOK = fex.map(plan.setupObservationVerified) == true
        if !fexOK {
            if eligible && steam && (snapshot.facts["game"] == "missing" || titleReady) &&
                fex?.blocked.map(FEXWorkflow.repairable.contains) == true {
                report.repair = .dependencies
                report.add(.fex, .repairable, .components)
            } else { report.add(.fex, .unavailable, .uncertain) }
        } else { report.add(.fex, .normal) }

        let changes = base.executable
        let blocked = base.operations.first { ["launch", "proton"].contains($0.component) && $0.blocked != nil }
        let baseOK = fexOK && changes.isEmpty && blocked == nil
        if titleReady && !knownTool {
            if snapshot.values["tool"] == nil { report.add(.mapping, .unavailable, .uncertain) }
            else { report.add(.mapping, .manual, .unknownTool) }
        }
        if let blocked {
            report.add(blocked.component == "proton" ? .proton : .launch, .manual,
                       blocked.component == "proton" ? .uncertain : .launch)
        }
        if !changes.isEmpty {
            let eligibleSetup = eligible && fexOK && blocked == nil && knownTool && titleReady &&
                changes.allSatisfy { ["proton", "launch"].contains($0.component) }
            if eligibleSetup { report.repair = .setup }
            for change in changes {
                let area: Area = change.component == "proton" ? .proton : .launch
                report.add(area, eligibleSetup ? .repairable : .attention, area == .proton ? .components : .launch)
            }
        }
        if snapshot.facts["proton_manifest"] == "verified" { report.add(.proton, .normal) }
        if let launch = plan.operations.first(where: { $0.component == "launch" }),
           plan.setupObservationVerified(launch) { report.add(.launch, .normal) }

        let graphicsReady = report.inspectGraphics(evidence, allowRepair: eligible && titleReady && baseOK && knownTool)
        report.inspectMetal(evidence)
        if titleReady, evidence.mods.token != nil, evidence.mods.build == report.build {
            report.activeMods = evidence.mods.enabled.count
            let issues = evidence.mods.issues
            let offerVanilla = eligible && evidence.mods.canDisable &&
                !issues.isEmpty && report.repair == nil && evidence.mods.token?.count == 64
            if offerVanilla { report.repair = .vanilla }
            if issues.isEmpty { report.add(.mods, .normal) }
            for issue in issues { report.add(.mods, offerVanilla ? .repairable : .manual, issue) }
        } else if game && unique {
            let issue = evidence.mods.issues.first ?? .uncertain
            report.add(.mods, issue == .modsPending ? .manual : .unavailable, issue)
        }
        if let recovery = evidence.recovery {
            let ready = eligible && recovery.id != nil && !recovery.steps.isEmpty &&
                ApprovedArtifact.hash(recovery.fingerprint) && (snapshot.facts["game"] == "missing" || titleReady)
            // Never offer a new mutation on top of an unresolved transaction.
            report.findings = report.findings.map {
                $0.grade == .repairable ? .init(area: $0.area, grade: .attention, issue: $0.issue) : $0
            }
            report.repair = ready ? .restore : nil
            report.add(.repair, ready ? .repairable : .manual, .recovery)
        }
        report.environmentVerified = eligible && titleReady && knownTool && baseOK && graphicsReady && evidence.recovery == nil
        return report
    }

    private mutating func inspectGraphics(_ evidence: Evidence, allowRepair: Bool) -> Bool {
        let graphics = evidence.graphics, mode = evidence.mode, snapshot = evidence.plan.snapshot
        guard let observed = graphics["graphics"]?.text, let tool = graphics["tool"]?.text,
              let id = graphics["review_id"]?.text, ApprovedArtifact.hash(id),
              graphics["boot"]?.text == snapshot.boot else {
            switch graphics["error"]?.text {
            case "GRAPHICS_FX_UNSUPPORTED": add(.graphics, .manual, .unsupported)
            case "FX_INTEGRITY_UNVERIFIED", "ARTIFACT_HASH": add(.graphics, .manual, .integrity)
            default: add(.graphics, .unavailable, .uncertain)
            }
            return false
        }
        guard graphics["migration"]?.boolean == false, graphics["display_pending"]?.boolean != true else {
            add(.graphics, .manual, .recovery)
            return false
        }
        guard let manifest = snapshot.facts["game_manifest_hash"], graphics["game_manifest_hash"]?.text == manifest else {
            add(.graphics, .unavailable, snapshot.facts["game_build"] == nil ? nil : .outdated)
            return false
        }
        guard graphics["runtime"]?.boolean == true else {
            add(.runtime, .manual, .runtime)
            return false
        }
        add(.runtime, .normal)
        guard ["dxmt", "vulkan"].contains(observed), observed == snapshot.facts["graphics_backend"],
              tool == snapshot.values["tool"], ["", GuestService.protonFX, ProtonJERelease.version].contains(tool) else {
            add(.graphics, .unavailable, .uncertain)
            return false
        }
        var fixes: [Issue] = []
        if observed != mode.renderer || tool != mode.tool { fixes.append(.graphics) }
        if mode == .dx11 {
            switch graphics["compatible"]?.text {
            case "verified": break
            case "missing", "prior", "damaged": fixes.append(.components)
            default: add(.graphics, .unavailable, .uncertain); return false
            }
        } else {
            guard ["ready", "repair"].contains(graphics["options"]?.text ?? ""), graphics["vkd3d"]?.boolean == true,
                  snapshot.facts["proton_manifest"] == "verified" else {
                if !findings.contains(where: { $0.area == .proton && $0.grade == .repairable }) {
                    add(.graphics, .unavailable, .uncertain)
                }
                return false
            }
            if graphics["options"]?.text == "repair" { fixes.append(.graphics) }
        }
        switch graphics["prefix"]?.text {
        case "ready": add(.prefix, .normal)
        case "pending": add(.prefix, .unavailable) // Proton creates it on the first title launch.
        case "repair" where mode == .dx11: fixes.append(.prefix)
        default:
            if !fixes.contains(.components) {
                add(.prefix, .unavailable, .uncertain)
                return false
            }
        }
        if !fixes.isEmpty {
            if allowRepair { repair = .graphics }
            for issue in Set(fixes).sorted(by: { $0.rawValue < $1.rawValue }) {
                add(issue == .prefix ? .prefix : .graphics, allowRepair ? .repairable : .attention, issue)
            }
            return false
        }
        add(.mapping, .normal)
        add(.graphics, .normal)
        return true
    }

    private mutating func inspectMetal(_ evidence: Evidence) {
        let historical = evidence.history
        let generation = historical?.generation
        let compatible = evidence.mode == .dx11 && evidence.graphics["compatible"]?.text == "verified" &&
            evidence.graphics["tool"]?.text == evidence.mode.tool && evidence.graphics["graphics"]?.text == evidence.mode.renderer
        let capable = evidence.host.generation && compatible && evidence.graphics["runtime"]?.boolean == true
        add(.metalFX, capable && generation?.enabled == true ? .normal : .unavailable)
        guard evidence.requestedGeneration else {
            add(.generation, capable ? .normal : .unavailable)
            return
        }
        if evidence.mode != .dx11 {
            add(.generation, .attention, .generationMode)
        } else if !evidence.host.generation || evidence.graphics["display"]?.object["spatial"]?.boolean == true {
            add(.generation, .attention, .generation)
        } else if !capable {
            add(.generation, .unavailable)
        } else if let fallback = generation?.fallback {
            let issue: Issue = switch fallback {
            case .tooFast: .fast
            case .tooSlow: .slow
            case .format: .format
            case .initialization: .metalFailure
            case .vr: .vr
            }
            add(.generation, .attention, issue)
        } else {
            add(.generation, generation?.enabled == true ? .normal : .unavailable)
        }
    }
}


extension EnvironmentHealth {
    struct Binding: Equatable {
        let image, fx, disk, stamp, generation, boot, scope: String
        let mode: GraphicsMode

        static func key(fx: String, image: String) -> String {
            CoreHash.sha256(Data(["environment-v1", fx, image].joined(separator: "\u{0}").utf8))
        }
        var key: String { Self.key(fx: fx, image: image) }

        init?(launch: [String: JSONValue], image: String, generation: String?, boot: String?,
              scope: String, mode: GraphicsMode) {
            guard let fx = launch["expected_fx_file"]?.text, !fx.isEmpty,
                  let disk = launch["expected_disk_file"]?.text, !disk.isEmpty,
                  let stamp = launch["expected_disk_stamp"]?.text, !stamp.isEmpty,
                  let generation, !generation.isEmpty, let boot, UUID(uuidString: boot) != nil,
                  !scope.isEmpty, !image.isEmpty else { return nil }
            self.image = image
            self.fx = fx
            self.disk = disk
            self.stamp = stamp
            self.generation = generation
            self.boot = boot
            self.scope = scope
            self.mode = mode
        }
    }

    struct Proposal {
        let id = UUID()
        let action: Repair
        let binding: Binding
        let evidence: Evidence

        func validate(current: Binding?) throws {
            guard current == binding, binding.boot == evidence.plan.snapshot.boot, binding.mode == evidence.mode,
                  !evidence.plan.snapshot.gameRunning, EnvironmentHealth.assess(evidence).repair == action else {
                throw ErrorState("CONFIG_CHANGED")
            }
        }

        var components: [String] {
            switch action {
            case .setup: evidence.plan.forEnvironmentRepair(evidence.mode).executable.map(\.component)
            case .dependencies: ["FEX", "Steam Runtime 4"]
            case .graphics:
                [evidence.mode == .dx11 ? "DirectX 11 · Proton-FX Compatible \(CompatibleInstaller.version) · DXMT"
                                        : "DirectX 12 · \(ProtonJERelease.version) · VKD3D"]
            case .vanilla: evidence.mods.enabled
            case .restore: evidence.recovery?.steps ?? []
            }
        }

        /// Show the managed keys, never a player's full command or its arguments.
        var changedLaunchKeys: [String] {
            guard action == .setup,
                  let operation = evidence.plan.forEnvironmentRepair(evidence.mode).executable.first(where: { $0.component == "launch" }),
                  let after = operation.changes["launch"] else { return [] }
            let before = evidence.plan.snapshot.values["launch"] ?? ""
            func assignments(_ value: String) -> Set<String> {
                Set(value.split(whereSeparator: \.isWhitespace).prefix(while: { $0.contains("=") }).map(String.init))
            }
            let edits = assignments(before).symmetricDifference(assignments(after))
            let allowed = ["FEX_DISKCACHE", "FEX_NEEDSSECCOMP", "PROTON_USE_XALIA", "VKD3D_CONFIG",
                           "PRESSURE_VESSEL_EMULATOR", "https_proxy"]
            return allowed.filter { name in edits.contains(where: { $0.hasPrefix(name + "=") }) }
        }

        var needsRestart: Bool {
            switch action {
            case .setup: evidence.plan.forEnvironmentRepair(evidence.mode).executable.contains(where: \.needsRestart)
            case .graphics: evidence.mode.renderer != evidence.graphics["graphics"]?.text
            case .dependencies, .vanilla, .restore: false
            }
        }

        var removesDX11: Bool {
            action == .graphics && evidence.mode == .dx12 && evidence.graphics["options"]?.text == "repair"
        }
    }

    /// Bounded local history. No VDF, token, SSH credential, arbitrary log text,
    /// file path or executable proposal is written into the cache.
    struct Journal: Codable {
        static let storageKey = "NativeEnvironmentHealthV1"
        struct Entry: Codable {
            let key: String
            let report: EnvironmentHealth
        }
        struct Event: Codable {
            enum Result: String, Codable { case started, verified, restored, incomplete, failed }
            let id: UUID
            let date: Date
            let key: String
            let action: Repair
            let receipt: UUID?
            var result: Result
        }
        private(set) var latest: [Entry] = []
        private(set) var repairs: [Event] = []

        static func load(_ defaults: UserDefaults?) -> Self {
            guard let bytes = defaults?.data(forKey: storageKey), bytes.count <= 512 * 1024,
                  let journal = try? JSONDecoder().decode(Self.self, from: bytes) else { return Self() }
            return journal
        }

        func save(_ defaults: UserDefaults?) {
            guard let bytes = try? JSONEncoder().encode(self), bytes.count <= 512 * 1024 else { return }
            defaults?.set(bytes, forKey: Self.storageKey)
        }

        func last(for key: String) -> EnvironmentHealth? { latest.first { $0.key == key }?.report }

        mutating func remember(_ current: EnvironmentHealth, for key: String) {
            guard current.findings.contains(where: { $0.area == .connection && $0.grade == .normal }),
                  !current.findings.contains(where: { $0.issue == .busy }) else { return }
            var record = current
            record.repair = nil
            // A failed probe must not replace previously verified observations
            // with a synthetic healthy report or a transient transport error.
            if let previous = last(for: key), previous.build != nil,
               !current.findings.contains(where: { $0.issue == .install }),
               record.build == nil || current.observations.contains(where: { $0.grade == .unavailable }) { return }
            latest.removeAll { $0.key == key }
            latest.insert(Entry(key: key, report: record), at: 0)
            latest = Array(latest.prefix(12))
        }

        mutating func record(_ proposal: Proposal, result: Event.Result, receipt: UUID? = nil) {
            repairs.removeAll { $0.id == proposal.id }
            repairs.insert(.init(id: proposal.id, date: Date(), key: proposal.binding.key,
                                 action: proposal.action, receipt: receipt, result: result), at: 0)
            repairs = Array(repairs.prefix(40))
        }
    }
}

import Foundation
import Metal
import MetalFX

/// App-side lifecycle adapter. This never changes a saved FX preference or Guest
/// setting and never starts/stops FX for a component update/control request.
enum FXFGRuntime {
    static let requestKey = "NativeBetaMetalFXFrameGenerationRequested"
    static var requested: Bool {
        FXFGComponent.productionPublicKey != nil && Bundle.main.bundleIdentifier == "com.lsjop.helldivers2fx.native.phase1.beta"
            && UserDefaults.standard.bool(forKey: requestKey)
    }
    struct Plan {
        let store: FXFGComponent.Store
        let lease: FXFGComponent.Lease
        let arguments: [String]
        let environment: [String]
    }
    static func productionStore() throws -> FXFGComponent.Store? {
        guard Bundle.main.bundleIdentifier == "com.lsjop.helldivers2fx.native.phase1.beta",
              let key = FXFGComponent.productionPublicKey else { return nil }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let root = try FXFGComponent.dataRoot(applicationSupport: base,
                     bundleID: "com.lsjop.helldivers2fx.native.phase1.beta", channel: "beta")
        let store = try FXFGComponent.Store(root: root, trust: .init(key: key, channel: "beta", minimumRevision: UserDefaults.standard.integer(forKey: "FXFGFeedRevision.beta")), bundled: Bundle.main.resourceURL?.appendingPathComponent("FXFG"))
        try? store.cleanup()
        return store
    }
    static func host(fx: URL, tool: String, supportsMetalFX: Bool) throws -> FXFGComponent.Host {
        let bundle = Bundle(url: fx)
        let vendor = fx.appendingPathComponent("Contents/Frameworks/libwmtr_host.dylib")
        return .init(fxVersion: bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                     fxBuild: bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
                     fxGitCommit: bundle?.object(forInfoDictionaryKey: "SteamacGitCommit") as? String ?? "",
                     officialWMTRSHA256: FXFGComponent.digest(try Data(contentsOf: vendor, options: .mappedIfSafe)),
                     macOS: { let v = ProcessInfo.processInfo.operatingSystemVersion; return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)" }(),
                     architecture: "arm64", protonMode: tool, graphicsMode: "dx11-dxmt", wmtrABI: 1,
                     metalFXSupported: supportsMetalFX)
    }
    static var deviceSupported: Bool {
        guard FXFGComponent.productionPublicKey != nil else { return false }
        if #available(macOS 26.0, *), let device = MTLCreateSystemDefaultDevice() {
            return MTLFXFrameInterpolatorDescriptor.supportsDevice(device)
        }
        return false
    }
    static func prepare(fx: URL, diskIdentity: String, tool: String, supportsMetalFX: Bool,
                        guest: FXFGComponent.GuestBootPreparation?) throws -> Plan? {
        guard UserDefaults.standard.bool(forKey: requestKey), let guest, let store = try productionStore() else { return nil }
        try store.retireIdle(fxPath: fx.path, diskIdentity: diskIdentity)
        let control = store.root.appendingPathComponent("sessions").appendingPathComponent(UUID().uuidString)
        let verifiedHost = try host(fx: fx, tool: tool, supportsMetalFX: supportsMetalFX)
        // No session directory is exposed to a worker until immutable selection and
        // lease reservation have committed under the same cross-process lock.
        guard let (directory, manifest, lease) = try store.reserveSelected(host: verifiedHost, fxPath: fx.path,
                                diskIdentity: diskIdentity, control: control, guest: guest),
              manifest.files.contains(where: { $0.path == "FXFGInputs.metallib" }) else { return nil }
        try FileManager.default.createDirectory(at: control.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try FXFGComponent.initializeBoundControl(at: control)
        return Plan(store: store, lease: lease, arguments: ["--wmtr-lib", directory.appendingPathComponent("libwmtr_host.dylib").path],
                    environment: ["PROTON_FX_FXFG_VENDOR=\(fx.appendingPathComponent("Contents/Frameworks/libwmtr_host.dylib").path)",
                        // A signed payload still needs an owned render window before interpolation.
                        "PROTON_FX_FXFG_CONTROL=\(control.path)", "PROTON_FX_FXFG_BOUND_SESSION=1",
                        "PROTON_FX_FXFG_IMAGE=1", "PROTON_FX_FXFG_OFFSCREEN_REAL=1",
                        "PROTON_FX_FXFG_INPUT_LIBRARY=\(directory.appendingPathComponent("FXFGInputs.metallib").path)", "WMTR_DRAWABLES=3"])
    }
    static func attach(_ plan: Plan?, fx: URL, context: CoreContext) throws {
        guard let plan else { return }
        let rows = try LaunchService.processTable(context: context)
        let pid = try LaunchService.fxSupervisorPID(rows: rows, executable: LaunchService.normalizedExecutable(fx))
        let workers = rows.values.filter { $0.pid != pid && LaunchService.normalizedCommand($0.command) == LaunchService.normalizedExecutable(fx)
            && LaunchService.descendant($0.pid, of: pid, rows: rows) }
        guard workers.count == 1, let worker = workers.first else { throw FXFGComponent.Failure.busy }
        try plan.store.attach(plan.lease.token, pid: Int32(pid), lifetime: rows[pid]?.start,
                              worker: Int32(worker.pid), workerLifetime: worker.start)
    }
    static func observe(fx: URL, diskIdentity: String, enabled: Bool?, context: CoreContext) throws -> [String: JSONValue] {
        guard let store = try productionStore(), var lease = try store.active(fxPath: fx.path, diskIdentity: diskIdentity) else { return ["state": .string("waiting_for_component")] }
        let rows = try LaunchService.processTable(context: context)
        let executable = LaunchService.normalizedExecutable(fx)
        let actualSupervisor = try LaunchService.fxSupervisorPID(rows: rows, executable: executable)
        let supervisor = lease.supervisorPID ?? Int32(actualSupervisor)
        if lease.supervisorPID != nil {
            guard actualSupervisor == Int(supervisor), lease.supervisorStart == rows[actualSupervisor]?.start,
                  lease.supervisorStart != nil else { throw FXFGComponent.Failure.busy }
        }
        let status = try store.status(lease)
        guard let worker = rows[status.worker_pid], LaunchService.normalizedCommand(worker.command) == executable,
              LaunchService.descendant(status.worker_pid, of: Int(supervisor), rows: rows) else { throw FXFGComponent.Failure.busy }
        guard let library = lease.libraryPath else { throw FXFGComponent.Failure.integrity }
        let mapped = try CoreProcess.run("/usr/sbin/lsof", ["-p", String(status.worker_pid), "-Fn"], timeout: 5, context: context)
        guard mapped.status == 0, mapped.stdout.split(separator: "\n").contains(Substring("n" + library)) else { throw FXFGComponent.Failure.integrity }
        if let recorded = lease.workerPID {
            guard recorded == Int32(status.worker_pid), lease.workerStart == worker.start, lease.workerStart != nil else { throw FXFGComponent.Failure.busy }
        }
        if lease.supervisorPID == nil {
            try store.attach(lease.token, pid: Int32(actualSupervisor), lifetime: rows[actualSupervisor]?.start,
                             worker: Int32(worker.pid), workerLifetime: worker.start)
            guard let recovered = try store.active(fxPath: fx.path, diskIdentity: diskIdentity) else { throw FXFGComponent.Failure.busy }
            lease = recovered
        }
        try context.check()
        let compatible: Bool
        if let tool = lease.protonMode, let host = try? host(fx: fx, tool: tool, supportsMetalFX: deviceSupported) {
            compatible = (try? store.compatibleVersion(lease.version, libraryPath: library, host: host)) == true
        } else { compatible = false }
        if !compatible || (try? store.isRevoked(lease.version)) == true {
            _ = try store.control(lease, observed: status, enabled: false)
            return ["state": .string("image_fallback"), "active": .bool(false), "requested": .bool(status.requested),
                    "supported": .bool(status.supported), "component_version": .string(lease.version)]
        }
        if enabled == true && !status.targetAdmitted {
            return ["state": .string("waiting_for_target"), "active": .bool(false), "requested": .bool(false),
                    "supported": .bool(status.supported), "component_version": .string(lease.version)]
        }
        if let enabled { _ = try store.control(lease, observed: status, enabled: enabled) }
        guard abs(Date().timeIntervalSince1970-status.updated_at) < 3 else { throw FXFGComponent.Failure.busy }
        return ["state": .string(status.state), "active": .bool(status.active != 0),
                "requested": .bool(status.requested), "supported": .bool(status.supported), "component_version": .string(lease.version)]
    }
}

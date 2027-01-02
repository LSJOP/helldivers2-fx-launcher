import Darwin
import Foundation
import MachO

enum GraphicsMode: String, Codable {
    case dx12, dx11

    var tool: String { self == .dx11 ? GuestService.protonFX : ProtonJERelease.version }
    var renderer: String { self == .dx11 ? "dxmt" : "vulkan" }

    static func savedChoice(_ requested: Bool?) -> Self { requested == false ? .dx12 : .dx11 }
}

enum GraphicsModeService {
    static let profileDomain = "es.fxgam.steamac.hd2fx.graphics"
    private static var directory: URL { CoreFS.nativeData().appendingPathComponent("graphics-mode", isDirectory: true) }
    private static var receipt: URL { directory.appendingPathComponent("transaction.json") }
    struct Transaction: Codable {
        var fxPath: String
        var disk: String
        let diskIdentity: String
        let machine: String
        var executable: String
        var revision: String
        var stage: Stage
        var shutdownIdentity: String?
        var launchOverrides: [String]?
        var originalPreferenceDomain: String?
    }

    enum Stage: String, Codable { case preparing, armed, restoring }

    private static func load(_ url: URL) throws -> Transaction? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard CoreFS.noSymlink(url), let data = try? Data(contentsOf: url), data.count < 65_536,
              let state = try? JSONDecoder().decode(Transaction.self, from: data) else {
            throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
        }
        return state
    }

    private static func scopedReceipt(fx: URL, diskID: String, root: URL? = nil) -> URL {
        let scope = CoreHash.sha256(Data((fx.path + "|" + diskID).utf8))
        return (root ?? directory).appendingPathComponent(scope + ".json")
    }

    /// A Guest receipt owns Guest rollback data, not the original host flags.
    /// Import a host baseline only by independently matching exact image,
    /// authenticated machine, and selected publisher-verified FX.
    static func recoveryBaseline(_ records: [Transaction], fxPath: String, disk: String,
                                 diskID: String, machine: String) throws -> Transaction? {
        let exact = records.filter { $0.fxPath == fxPath && $0.disk == disk && $0.diskIdentity == diskID }
        guard let preferred = exact.first else { return nil }
        guard exact.allSatisfy({ candidate in
            candidate.machine == machine && (candidate.stage == .armed || candidate.stage == .restoring) &&
            candidate.launchOverrides != nil &&
            candidate.executable.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil &&
            candidate.launchOverrides == preferred.launchOverrides &&
            candidate.originalPreferenceDomain == preferred.originalPreferenceDomain
        }) else {
            throw CoreError("GRAPHICS_RECOVERY_REQUIRED", ["reason": .string("historical_host_baseline_conflict")])
        }
        return preferred
    }

    // A later Compatible selection can leave a parked JE transaction. A
    // confirmed Vulkan host needs no rollback. Only the Guest can prove
    // ownership of both prefixes and the exact settings being restored.
    static func verifyRetirement(_ historical: Transaction?, running: GraphicsMode, tool: String?,
                                 machine: String, diskID: String) throws {
        if let historical {
            guard historical.machine == machine, historical.diskIdentity == diskID,
                  historical.stage != .preparing, historical.shutdownIdentity == nil else {
                throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
            }
        } else {
            guard running == .dx12, tool == GuestService.protonFX else {
                throw CoreError("GRAPHICS_RECOVERY_REQUIRED", ["reason": .string("graphics_host_receipt_missing")])
            }
        }
    }

    private static func historicalRecoveryBaseline(fx: URL, disk: String, diskID: String,
                                                    machine: String) throws -> Transaction? {
        guard LauncherDistribution.isBeta, ProcessInfo.processInfo.environment["HD2FX_NATIVE_TEST_ROOT"] == nil else { return nil }
        let root = CoreFS.stableAppSupport().appendingPathComponent("native/graphics-mode", isDirectory: true)
        guard CoreFS.noSymlink(root) else { throw CoreError("GRAPHICS_RECOVERY_REQUIRED") }
        let urls = [scopedReceipt(fx: fx, diskID: diskID, root: root), root.appendingPathComponent("transaction.json")]
        let records = try urls.compactMap { url -> Transaction? in
            var info = stat()
            if lstat(url.path, &info) != 0, errno == ENOENT { return nil }
            guard info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
                  info.st_nlink == 1, info.st_mode & 0o077 == 0,
                  info.st_size > 0, info.st_size < 65_536 else {
                throw CoreError("GRAPHICS_RECOVERY_REQUIRED", ["reason": .string("historical_host_baseline_unverified")])
            }
            return try load(url)
        }
        return try recoveryBaseline(records, fxPath: fx.path, disk: disk, diskID: diskID, machine: machine)
    }

    private static func transaction(fx: URL, disk: String?) throws -> (Transaction, [URL])? {
        guard let disk, let diskID = try? id(ofDisk: disk) else { return nil }
        let current = scopedReceipt(fx: fx, diskID: diskID)
        if let state = try load(current) {
            guard state.fxPath == fx.path, state.diskIdentity == diskID else {
                throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
            }
            return (state, [current])
        }
        if let legacy = try load(receipt), legacy.fxPath == fx.path, legacy.diskIdentity == diskID {
            return (legacy, [receipt])
        }
        guard let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return nil }
        let matches = urls.prefix(128).compactMap { url -> (Transaction, URL)? in
            guard url.pathExtension == "json", let state = try? load(url), state.diskIdentity == diskID,
                  state.stage == .armed else { return nil }
            let source = scopedReceipt(fx: URL(fileURLWithPath: state.fxPath), diskID: diskID)
            return url == source ? (state, url) : nil
        }
        guard let preferred = matches.first(where: { $0.0.disk == disk }) ?? matches.first,
              FXDiscoveryService.integrity(app: fx)["state"]?.text == "verified" else { return nil }
        // Moving the same image and switching FX may leave equivalent receipts.
        // Different Guest identities or rollback settings still require recovery.
        let original = preferred.0
        guard matches.allSatisfy({ state, _ in
            state.machine == original.machine && state.launchOverrides == original.launchOverrides &&
            state.originalPreferenceDomain == original.originalPreferenceDomain && state.shutdownIdentity == nil
        }) else { throw CoreError("GRAPHICS_RECOVERY_REQUIRED") }
        return (original, matches.map(\.1))
    }

    static func load(fx: URL, disk: String?) throws -> Transaction? {
        guard var state = try transaction(fx: fx, disk: disk)?.0, let disk else { return nil }
        state.fxPath = fx.path
        state.disk = disk
        return state
    }

    private static func compatibleReceipt(fx: URL, diskID: String) -> URL {
        scopedReceipt(fx: fx, diskID: diskID).deletingPathExtension().appendingPathExtension("compatible-metal")
    }

    static func compatibleMetalRecord(fx: URL, disk: String?) throws -> Transaction? {
        guard let disk, let identity = try? id(ofDisk: disk),
              let record = try load(compatibleReceipt(fx: fx, diskID: identity)) else { return nil }
        guard record.fxPath == fx.path, record.disk == disk, record.diskIdentity == identity else {
            throw CoreError("TARGET_CHANGED")
        }
        return record
    }

    /// Only reuse a receipt bound to this physical image and executable.
    static func configuredMetalBootRecord(fx: URL, disk: String, verifiedDiskID: String?,
                                          executable: String?) throws -> Transaction {
        let identity = try id(ofDisk: disk)
        guard identity == verifiedDiskID, let executable else { throw CoreError("FX_CONFIGURED_BOOT_UNVERIFIED") }
        let standalone = compatibleReceipt(fx: fx, diskID: identity)
        var info = stat()
        let record: Transaction
        if lstat(standalone.path, &info) == 0 {
            guard let saved = try compatibleMetalRecord(fx: fx, disk: disk) else {
                throw CoreError("FX_CONFIGURED_BOOT_UNVERIFIED")
            }
            record = saved
        } else {
            // Never rebind a moved receipt, scan another FX, or fall through
            // from a malformed or inaccessible standalone receipt.
            guard errno == ENOENT,
                  let scoped = try load(scopedReceipt(fx: fx, diskID: identity)),
                  scoped.fxPath == fx.path, scoped.disk == disk,
                  scoped.launchOverrides != nil,
                  scoped.machine.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil else {
                throw CoreError("FX_CONFIGURED_BOOT_UNVERIFIED")
            }
            record = scoped
        }
        guard record.diskIdentity == identity, record.stage == .armed,
              record.shutdownIdentity == nil, record.executable == executable else {
            throw CoreError("FX_CONFIGURED_BOOT_UNVERIFIED")
        }
        return record
    }

    static func wmtr(_ fx: URL) -> URL {
        fx.appendingPathComponent("Contents/Frameworks/libwmtr_host.dylib")
    }

    private static func layer(_ fx: URL) -> URL {
        fx.appendingPathComponent("Contents/Resources/steamac-layer.img")
    }

    static func capability(_ fx: URL, context: CoreContext? = nil) throws {
        guard FXSupport.accepts(LaunchService.fxVersion(fx)) else { throw CoreError("FX_UPDATE_REQUIRED") }
        let integrity = FXDiscoveryService.integrity(app: fx, context: context)
        guard integrity["state"]?.text == "verified" else { throw CoreError("FX_INTEGRITY_UNVERIFIED") }
        let layer = layer(fx)
        let library = wmtr(fx)
        guard [layer, library].allSatisfy({ url in
            CoreFS.noSymlink(url) &&
            (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true &&
            FileManager.default.isReadableFile(atPath: url.path)
        }), (try? layer.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0).map({ $0 > 0 }) == true,
              isARM64Dylib(library) else {
            throw CoreError("GRAPHICS_FX_UNSUPPORTED")
        }
    }

    static func isARM64Dylib(_ url: URL) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        do {
            guard let header = try file.read(upToCount: 8), header.count == 8 else { return false }
            var offset: UInt64 = 0
            let magic = header.withUnsafeBytes { UInt32(bigEndian: $0.loadUnaligned(as: UInt32.self)) }
            if magic == FAT_MAGIC || magic == FAT_MAGIC_64 {
                let count = header.withUnsafeBytes { UInt32(bigEndian: $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self)) }
                guard count > 0, count <= 64 else { return false }
                let wide = magic == FAT_MAGIC_64
                let size = wide ? 32 : 20
                for _ in 0..<count {
                    guard let slice = try file.read(upToCount: size), slice.count == size else { return false }
                    let cpu = slice.withUnsafeBytes { Int32(bigEndian: $0.loadUnaligned(as: Int32.self)) }
                    guard cpu == CPU_TYPE_ARM64 else { continue }
                    offset = slice.withUnsafeBytes {
                        wide ? UInt64(bigEndian: $0.loadUnaligned(fromByteOffset: 8, as: UInt64.self))
                            : UInt64(UInt32(bigEndian: $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self)))
                    }
                    break
                }
                guard offset >= 8 + UInt64(count) * UInt64(size) else { return false }
            }
            try file.seek(toOffset: offset)
            guard let data = try file.read(upToCount: 32), data.count == 32 else { return false }
            return data.withUnsafeBytes {
                $0.loadUnaligned(as: UInt32.self) == MH_MAGIC_64 &&
                $0.loadUnaligned(fromByteOffset: 4, as: Int32.self) == CPU_TYPE_ARM64 &&
                $0.loadUnaligned(fromByteOffset: 12, as: UInt32.self) == MH_DYLIB
            }
        } catch { return false }
    }

    static func id(ofDisk path: String) throws -> String {
        var attributes = stat()
        guard lstat(path, &attributes) == 0, attributes.st_mode & S_IFMT == S_IFREG else {
            throw CoreError("GRAPHICS_DISK_UNVERIFIED")
        }
        return "\(attributes.st_dev):\(attributes.st_ino)"
    }

    private struct OpenedDisk {
        let path: String
        let supervisor: Int
        let holder: LaunchService.ProcessRow
    }

    private static func observedDiskHolder(_ fx: URL, group: LaunchService.FXProcessGroup,
                                           context: CoreContext, requireSignedLayer: Bool) throws -> OpenedDisk {
        let pid = group.supervisor.pid
        let eligible = group.members
        let pids = eligible.map(\.pid).sorted().map(String.init).joined(separator: ",")
        let result = try CoreProcess.run("/usr/sbin/lsof", ["-nP", "-p", pids, "-Fpfant"], timeout: 10, context: context)
        guard result.status == 0, !result.timedOut else {
            throw CoreError("GRAPHICS_DISK_UNVERIFIED", ["reason": .string("disk_descriptor_scan_failed")])
        }
        var process: Int?, access = "", type = ""
        let layerPath = requireSignedLayer ? layer(fx).resolvingSymlinksInPath().path : nil
        let bundlePath = fx.resolvingSymlinksInPath().path
        var layers = Set<Int>()
        var disks: [Int: Set<String>] = [:]
        for line in result.stdout.split(separator: "\n") {
            switch line.first {
            case "p": process = Int(line.dropFirst()); access = ""; type = ""
            case "f": access = ""; type = ""
            case "a": access = String(line.dropFirst())
            case "t": type = String(line.dropFirst())
            case "n":
                guard let process, type == "REG", access == "u" || (requireSignedLayer && access == "r") else { continue }
                let path = String(line.dropFirst())
                guard path.hasPrefix("/") else { continue }
                let canonical = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
                if access == "r", canonical == layerPath { layers.insert(process) }
                var attributes = stat()
                if access == "u", !canonical.hasPrefix(bundlePath + "/"),
                   lstat(canonical, &attributes) == 0, attributes.st_mode & S_IFMT == S_IFREG,
                   attributes.st_size >= 4 * 1_024 * 1_024 * 1_024 {
                    disks[process, default: []].insert(canonical)
                }
            default: break
            }
        }
        let pairs = eligible.flatMap { row in (disks[row.pid] ?? []).map { (row, $0) } }
        guard !pairs.isEmpty else {
            throw CoreError("GRAPHICS_DISK_UNVERIFIED", ["reason": .string("fx_open_disk_not_ready")])
        }
        guard Set(pairs.map { $0.1 }).count == 1, let path = pairs.first?.1 else {
            throw CoreError("GRAPHICS_DISK_UNVERIFIED", ["reason": .string("disk_holders_not_unique")])
        }
        let holders = pairs.map { $0.0 }
        let leaves = holders.filter { holder in
            !holders.contains {
                $0.pid != holder.pid && LaunchService.descendant($0.pid, of: holder.pid, rows: group.rows)
            }
        }
        guard leaves.count == 1, let holder = leaves.first else {
            throw CoreError("GRAPHICS_DISK_UNVERIFIED", ["reason": .string("disk_holders_not_unique")])
        }
        if requireSignedLayer && !layers.contains(holder.pid) {
            throw CoreError("GRAPHICS_FX_UNSUPPORTED", ["reason": .string("signed_layer_not_open_by_disk_holder")])
        }
        return OpenedDisk(path: path, supervisor: pid, holder: holder)
    }

    static func observedDisk(_ fx: URL, rows table: [Int: LaunchService.ProcessRow], context: CoreContext,
                             requireSignedLayer: Bool = false) throws -> String {
        let group = try LaunchService.fxProcessGroup(rows: table, executable: LaunchService.normalizedExecutable(fx))
        return try observedDisk(fx, group: group, context: context, requireSignedLayer: requireSignedLayer)
    }

    static func observedDisk(_ fx: URL, group: LaunchService.FXProcessGroup, context: CoreContext,
                             requireSignedLayer: Bool = false) throws -> String {
        try observedDiskHolder(fx, group: group, context: context, requireSignedLayer: requireSignedLayer).path
    }

    private static func observedDisk(_ fx: URL, context: CoreContext) throws -> String {
        try observedDisk(fx, rows: LaunchService.processTable(context: context), context: context, requireSignedLayer: true)
    }

    // KERN_PROCARGS2 starts with argc and the kernel's executable path.
    // Padding only precedes argv[0]. Empty arguments following argv[0] are
    // significant and must not pull environment entries into the argv slice.
    static func parseObservedLaunch(_ bytes: [UInt8], expectedExecutable: String)
        -> (arguments: [String], environment: [String])? {
        guard bytes.count > 4 else { return nil }
        let argc = Int(bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        guard argc >= 1, argc < bytes.count - 4 else { return nil }
        var cursor = 4
        func field() -> String? {
            guard cursor < bytes.count,
                  let end = bytes[cursor...].firstIndex(of: 0),
                  let value = String(bytes: bytes[cursor..<end], encoding: .utf8) else { return nil }
            cursor = end + 1
            return value
        }
        guard let path = field(), path.hasPrefix("/"),
              LaunchService.normalizedCommand(path) == expectedExecutable else { return nil }
        while cursor < bytes.count && bytes[cursor] == 0 { cursor += 1 }
        var arguments: [String] = []
        for _ in 0..<argc {
            guard let argument = field() else { return nil }
            arguments.append(argument)
        }
        var environment: [String] = []
        while cursor < bytes.count {
            guard let value = field() else { return nil }
            if value.isEmpty { break }
            guard value.contains("=") else { return nil }
            environment.append(value)
        }
        return (arguments, environment)
    }

    private static func observedLaunch(_ fx: URL, context: CoreContext) throws -> (overrides: [String], domain: String?, environment: [String]) {
        let executable = LaunchService.normalizedExecutable(fx)
        let initial = try LaunchService.processTable(context: context)
        let pid = try LaunchService.fxSupervisorPID(rows: initial, executable: executable)
        var mib = [CTL_KERN, KERN_PROCARGS2, Int32(pid)]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4, size <= CoreLimits.maxOutput else {
            throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("fx_process_arguments_unavailable")])
        }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &bytes, &size, nil, 0) == 0, size > 4, size <= bytes.count,
              let invocation = parseObservedLaunch(Array(bytes.prefix(size)), expectedExecutable: executable) else {
            throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("fx_process_arguments_unverified")])
        }
        guard let current = try LaunchService.processTable(context: context)[pid], current.start == initial[pid]?.start,
              LaunchService.normalizedCommand(current.command) == executable else { throw CoreError("TARGET_CHANGED") }
        let args = Array(invocation.arguments.dropFirst())
        let argumentKeys = ["--display", "--vulkan-driver", "--cmdline",
                            "--refresh", "--dpi", "--display-mm", "--mouse", "--pad", "--steam-client"]
        var overrides: [String] = []
        for key in argumentKeys {
            let matches = args.indices.filter { args[$0] == key }
            guard matches.count <= 1 else { throw CoreError("GRAPHICS_PROFILE_CONFLICT") }
            if let index = matches.first {
                guard index + 1 < args.count, !args[index + 1].hasPrefix("--") else {
                    throw CoreError("GRAPHICS_PROFILE_CONFLICT")
                }
                overrides += [key, args[index + 1]]
            }
        }
        for key in ["--perf-stats", "--no-share", "--no-share-library", "--no-gamepad",
                    "--lan-remote-play", "--no-lan-remote-play", "--no-sound"] where args.contains(key) {
            overrides.append(key)
        }
        let domainKey = "STEAMAC_DEFAULTS_DOMAIN="
        let domain = invocation.environment.first(where: { $0.hasPrefix(domainKey) })
            .map { String($0.dropFirst(domainKey.count)) }
        guard domain == nil || domain?.range(of: #"^[a-zA-Z0-9.-]{1,128}$"#, options: .regularExpression) != nil else {
            throw CoreError("GRAPHICS_PROFILE_CONFLICT")
        }
        try LaunchService.checkVendorWMTR(arguments: args, vendor: wmtr(fx).path)
        guard !invocation.environment.contains(where: { $0.hasPrefix("PROTON_FX_") }) else {
            throw CoreError("GRAPHICS_PROFILE_CONFLICT")
        }
        let directorySettings = ["CFFIXED_USER_HOME", "STEAMAC_GAME_STATS_FILE", "STEAMAC_STREAM_DIR"]
        let environment = directorySettings.compactMap { key in
            invocation.environment.first { $0.hasPrefix(key + "=/") && !$0.contains(where: \.isNewline) }
        }
        return (resourceNeutralOverrides(overrides), nativeFXPreferenceDomain(domain), environment)
    }

    // Persisted graphics transactions from older builds may contain resource
    // overrides, including the GPU allowance in the Guest kernel command line.
    // Rebuild from the known safe options rather than replaying arbitrary flags.
    static func resourceNeutralOverrides(_ arguments: [String]) -> [String] {
        let flags: Set<String> = ["--perf-stats", "--no-share", "--no-share-library", "--no-gamepad",
                                  "--lan-remote-play", "--no-lan-remote-play", "--no-sound"]
        let valued: Set<String> = ["--display", "--vulkan-driver", "--cmdline", "--refresh", "--dpi",
                                   "--display-mm", "--mouse", "--pad", "--steam-client"]
        var result: [String] = []
        var index = 0
        while index < arguments.count {
            let key = arguments[index]
            index += 1
            if flags.contains(key) {
                result.append(key)
            } else if valued.contains(key), index < arguments.count, !arguments[index].hasPrefix("--") {
                let value = arguments[index]
                index += 1
                if key == "--cmdline" {
                    // Leave opaque command lines intact unless they contain a
                    // known resource override. Let FX generate its native line
                    // in that case; rewriting quoted kernel args is unsafe.
                    if value.range(of: #"(?i)(?:steamac[.](?:gpu|mem|cpu)|(?:^|\s)(?:mem|maxcpus|nr_cpus)=)"#,
                                   options: .regularExpression) != nil { continue }
                }
                result += [key, value]
            } else if key.hasPrefix("--"), index < arguments.count, !arguments[index].hasPrefix("--") {
                index += 1
            }
        }
        return result
    }

    // Legacy launches redirected FX to an App-created domain. Continuing to
    // use it would silently replace the user's resource preferences with stale
    // values or FX defaults. Preserve a genuine user domain, if present.
    static func nativeFXPreferenceDomain(_ observed: String?) -> String? {
        guard let observed, observed != profileDomain else { return nil }
        let suffix = ".hd2fx.graphics"
        let original = observed.hasSuffix(suffix) ? String(observed.dropLast(suffix.count)) : observed
        return original.isEmpty || original == PerformanceDomain.name ? nil : original
    }

    static func start(_ mode: GraphicsMode, record: Transaction, request: LaunchRequest, fx: URL,
                      transport: SSHTransport, compatibleEnvironment: [String] = []) throws {
        guard record.fxPath == fx.path, try id(ofDisk: record.disk) == record.diskIdentity else {
            throw CoreError("GRAPHICS_DISK_UNVERIFIED")
        }
        let rows = try LaunchService.checkFXEntry(request: request, fx: fx, requireRunning: false)
        guard !LaunchService.hasFXProcess(fx, rows: rows) else {
            throw CoreError("FX_ALREADY_RUNNING")
        }
        try LaunchService.verifyDiskAvailable(record.disk, fx: fx, context: request.context)
        guard let wrapper = LaunchResources.wrapper else { throw CoreError("GVPROXY_UNAVAILABLE") }
        var arguments = ["--gvproxy", wrapper.path, "--ssh-port", String(transport.settings.port)]
        arguments += resourceNeutralOverrides(record.launchOverrides ?? [])
        if mode == .dx11 {
            // The Guest transaction applies the explicit game mapping and
            // graphics settings. Do not replace the host FX preferences domain.
            try capability(fx, context: request.context)
            for flag in ["--no-share", "--no-share-library"] where !arguments.contains(flag) { arguments.append(flag) }
            arguments += ["--wmtr-lib", wmtr(fx).path]
        } else {
            arguments.append("--no-wmtr")
        }
        var environment: [String] = []
        if let domain = nativeFXPreferenceDomain(record.originalPreferenceDomain) {
            environment += ["STEAMAC_DEFAULTS_DOMAIN=\(domain)"]
        }
        environment += compatibleEnvironment
        let launched = try LaunchService.launchBoundFX(fx, disk: record.disk, identity: record.diskIdentity,
            executableDigest: record.executable, arguments: arguments, environment: environment, context: request.context)
        try SetupVMReboot.wait(context: request.context, seconds: 75) {
            let endpoint = try? LaunchService.endpointIdentity(fx: fx, gvproxy: LaunchResources.gvproxyBinary!,
                                                              transport: transport, context: request.context)
            return endpoint?.hasPrefix("\(launched)|") == true
        }
    }

    private static func stop(_ record: inout Transaction, fx: URL, request: LaunchRequest) throws {
        let executable = LaunchService.normalizedExecutable(fx)
        let rows = try LaunchService.checkFXEntry(request: request, fx: fx, requireRunning: false)
        let group = try LaunchService.fxProcessGroup(rows: rows, executable: executable)
        let disk = try observedDiskHolder(fx, group: group, context: request.context, requireSignedLayer: true)
        guard disk.path == record.disk, try id(ofDisk: record.disk) == record.diskIdentity else {
            throw CoreError("TARGET_CHANGED")
        }
        let child = disk.holder
        let fresh = try LaunchService.processTable(context: request.context)
        guard child.pid != disk.supervisor,
              try LaunchService.fxSupervisorPID(rows: fresh, executable: executable) == disk.supervisor,
              fresh[disk.supervisor]?.start == rows[disk.supervisor]?.start,
              let current = fresh[child.pid], current.start == child.start,
              LaunchService.normalizedCommand(current.command) == executable,
              LaunchService.descendant(child.pid, of: disk.supervisor, rows: fresh) else {
            throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("fx_vm_worker_not_verified")])
        }
        let identity = "\(child.pid):\(child.start)"
        if record.shutdownIdentity != identity {
            // The verified FX release translates one SIGTERM to its ordinary guest power-key
            // shutdown. Recording it before dispatch avoids FX treating a retry as Force Quit.
            record.shutdownIdentity = identity
            guard kill(pid_t(child.pid), SIGTERM) == 0 else { throw CoreError("GRAPHICS_RESTART_REQUIRED") }
        }
        try SetupVMReboot.wait(context: request.context, seconds: 165) {
            try !LaunchService.processTable(context: request.context).values.contains {
                LaunchService.normalizedCommand($0.command) == executable
            }
        }
        record.shutdownIdentity = nil
    }

    private static func worker(_ operation: String, boot: String, expected: String, payload: String? = nil,
                               transport: SSHTransport, context: CoreContext) throws -> [String: JSONValue] {
        guard ["inspect", "review-dx11", "review-dx12", "dx11", "dx12", "retire", "runtime", "idle", "display"].contains(operation),
              (operation == "display") == (payload != nil),
              payload.map({ $0.range(of: "^[A-Za-z0-9_-]{1,1024}={0,2}$", options: .regularExpression) != nil }) ?? true,
              UUID(uuidString: boot)?.uuidString.lowercased() == boot,
              expected == "-" || expected.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil,
              let url = Bundle.main.url(forResource: "graphics-mode-guest", withExtension: "txt"),
              let source = try? String(contentsOf: url, encoding: .utf8), !source.contains("\nHD2FX_GRAPHICS_PROGRAM\n") else {
            throw CoreError("GRAPHICS_WORKER_UNAVAILABLE")
        }
        context.record("graphics_" + operation)
        let argument = payload.map { " " + $0 } ?? ""
        let command = "python3 -I -B - \(operation) \(boot) \(expected)\(argument) <<'HD2FX_GRAPHICS_PROGRAM'\n"
            + source + "\nHD2FX_GRAPHICS_PROGRAM\n"
        let result = try transport.run(command, timeout: 180, context: context)
        let state = try GuestService.parse(result.stdout, expected: "GRAPHICS_TRANSACTION_FAILED")
        if result.status != 0 || state["error"] != nil {
            let reported = state["error"]?.text ?? "worker_failed"
            let restored = reported.hasPrefix("restored:")
            let reason = restored ? String(reported.dropFirst("restored:".count)) : reported
            let code = switch reason {
            case "steam_game_running": "GAME_RUNNING"
            case "graphics_recovery_required", "prefix_recovery_required", "display_recovery_required": "GRAPHICS_RECOVERY_REQUIRED"
            default: "GRAPHICS_TRANSACTION_FAILED"
            }
            var details: [String: JSONValue] = ["reason": .string(reason)]
            if restored || reported == "display_rolled_back" { details["recovery"] = .string("restored") }
            throw CoreError(code, details)
        }
        guard state["boot"]?.text == boot else { throw CoreError("TARGET_CHANGED") }
        return state
    }

    /// Runs only for an explicit Check Environment or to revalidate the exact
    /// repair shown to the player. The caller holds the physical image lease.
    static func review(_ mode: GraphicsMode, fx: URL, boot: String, machine: String, disk: String,
                       generation: String, transport: SSHTransport, context: CoreContext) throws -> [String: JSONValue] {
        try capability(fx, context: context)
        let rows = try LaunchService.processTable(context: context)
        let path = try observedDisk(fx, rows: rows, context: context, requireSignedLayer: true)
        guard try id(ofDisk: path) == disk, context.verifiedSSHDiskFile == disk else {
            throw CoreError("TARGET_CHANGED")
        }
        var facts = try worker("review-" + mode.rawValue, boot: boot, expected: "-", transport: transport, context: context)
        guard facts["machine"]?.text == machine, facts["mapping"]?.text != nil else { throw CoreError("TARGET_CHANGED") }
        if mode == .dx11 {
            let compatible = try CompatibleInstaller.review(boot: boot, transport: transport, context: context)
            facts.merge(compatible) { _, value in value }
        }
        let stamp = facts.keys.sorted().compactMap { key -> String? in
            if key == "display" { return nil }
            guard let value = facts[key] else { return nil }
            return key + "=" + CoreJSON.encode(value)
        }
        let identity = [mode.rawValue, disk, generation] + stamp
        facts["review_id"] = .string(CoreHash.sha256(Data(identity.joined(separator: "\n").utf8)))
        return facts
    }

    /// Preserve both causal boundaries without serializing guest paths, command
    /// output or arbitrary error descriptions into a copyable task report.
    static func recoveryFailure(primary: Error, rollback: Error, stage: String) -> CoreError {
        func fields(_ error: Error, fallback: String) -> (String, String) {
            func token(_ value: String?) -> String? {
                guard let value, value.range(of: #"^[A-Za-z][A-Za-z0-9_]{0,95}$"#,
                                             options: .regularExpression) != nil else { return nil }
                return value
            }
            let error = error as? CoreError
            let code = token(error?.code) ?? fallback
            return (code, token(error?.details["reason"]?.text) ?? code)
        }
        let (code, reason) = fields(primary, fallback: "GRAPHICS_TRANSACTION_FAILED")
        let (rollbackCode, rollbackReason) = fields(rollback, fallback: "GRAPHICS_RECOVERY_REQUIRED")
        return CoreError("GRAPHICS_RECOVERY_REQUIRED", [
            "reason": .string(reason), "original_code": .string(code), "recovery": .string("failed"),
            "recovery_code": .string(rollbackCode), "recovery_reason": .string(rollbackReason),
            "stage": .string(stage)
        ])
    }

    /// Only an explicit initial password rejection on the already open FX can
    /// authorize replay. Later failures and a cold FX start are outside this boundary.
    static func initialConnectionFailure(_ error: CoreError, fxWasRunning: Bool) -> CoreError {
        var details = error.details
        details["recovery"] = .string("unchanged")
        if fxWasRunning, error.code == "SSH_AUTH_FAILED", details["password_challenged"]?.boolean == true {
            details["reason"] = .string("password_rejected_before_operation")
        }
        return CoreError(error.code, details)
    }

    static func run(mode: GraphicsMode, launch: Bool, request: LaunchRequest, fx: URL,
                    display: DisplayChange? = nil, compatibleBoot: String? = nil, requestedLaunchTools: [String]? = nil,
                    approvedReview: String? = nil,
                    beforeDispatch: (inout [String: JSONValue]) -> Void = { _ in }) throws -> [String: JSONValue] {
        guard FXSupport.accepts(LaunchService.fxVersion(fx)) else { throw CoreError("FX_UPDATE_REQUIRED") }
        guard requestedLaunchTools?.contains(mode.tool) != false else { throw CoreError("INVALID_ARGUMENT") }
        if mode == .dx11 { try capability(fx, context: request.context) }
        _ = try LaunchResources.verifiedForLaunch()
        guard let network = LaunchResources.gvproxyBinary else { throw CoreError("GVPROXY_UNAVAILABLE") }
        try CoreFS.ensurePrivateDirectory(directory)
        let lock = try CoreFileLock.acquire(directory.appendingPathComponent("lock"))
        defer { lock.release() }
        let fxLock = try CoreFileLock.acquire(LaunchService.lockURL)
        defer { fxLock.release() }
        let rows = try LaunchService.checkFXEntry(request: request, fx: fx, requireRunning: false)
        let running = LaunchService.hasFXProcess(fx, rows: rows)
        if approvedReview != nil && (!running || launch || display != nil || compatibleBoot == nil) {
            throw CoreError("TARGET_CHANGED")
        }
        let disk = running ? try observedDisk(fx, rows: rows, context: request.context, requireSignedLayer: true)
            : NativeCoreService.configuredCredentialDisk(fx, preferences: NativeCoreService.fxPreferences(fx), context: request.context)
        let source = try transaction(fx: fx, disk: disk)
        var record = source?.0
        if let disk {
            record?.fxPath = fx.path
            record?.disk = disk
        }
        let revision = try ConfigurationService.read().revision
        let executable = try CoreHash.sha256File(URL(fileURLWithPath: LaunchService.normalizedExecutable(fx)))
        if let record {
            guard record.fxPath == fx.path,
                  try id(ofDisk: record.disk) == record.diskIdentity else { throw CoreError("TARGET_CHANGED") }
        }
        if mode == .dx12, record == nil, !running {
            throw CoreError("GRAPHICS_RECOVERY_REQUIRED", ["reason": .string("graphics_baseline_not_observed")])
        }
        if mode == .dx12, record != nil {
            guard FXDiscoveryService.integrity(app: fx, context: request.context)["state"]?.text == "verified" else {
                throw CoreError("FX_INTEGRITY_UNVERIFIED")
            }
        }
        let transport = SSHTransport.make(request.configuration)
        guard SSHTransport.localHost(transport.settings.host) else { throw CoreError("LOCAL_FX_REQUIRED") }

        var currentStage = "CheckingEnvironment"
        func stage(_ message: String) {
            currentStage = message
            request.emit("INFO", message, ["graphics_stage": .string(message)])
        }
        func recovered(_ error: Error) -> CoreError {
            let failure = error as? CoreError
            return CoreError(failure?.code ?? "GRAPHICS_TRANSACTION_FAILED",
                             (failure?.details ?? [:]).merging(["recovery": .string("restored")]) { _, value in value })
        }
        func hostIdentity() throws -> String {
            try LaunchService.hostIdentity(fx: fx, gvproxy: network, transport: transport, context: request.context,
                                           requireCDP: false, allowPublisherNetwork: true)
        }
        func connect(expectedBoot: String? = nil) throws -> (GuestSession, String, GraphicsMode) {
            guard try ConfigurationService.read().revision == revision else { throw CoreError("CONFIG_CHANGED") }
            let openedDisk = try observedDisk(fx, context: request.context)
            if let record, openedDisk != record.disk {
                throw CoreError("TARGET_CHANGED")
            }
            let endpoint = {
                try LaunchService.endpointIdentity(fx: fx, gvproxy: network, transport: transport, context: request.context)
            }
            let initialEndpoint = try LaunchService.waitForSSHEndpoint(
                fx: fx, gvproxy: network, transport: transport, context: request.context) {
                    stage("StartingSteamOS")
                }
            stage("ConnectingSteamOS")
            transport.setSecret(password: request.password, passphrase: request.passphrase)
            try transport.connectWhileGuestStarts(context: request.context, endpointIdentity: {
                guard try endpoint() == initialEndpoint else { throw CoreError("TARGET_CHANGED") }
                return initialEndpoint
            }, onRetry: { _, _ in stage("RecoveringConnection") })
            let session = try GuestService.connect(transport, password: request.password, passphrase: request.passphrase,
                                                   context: request.context, allowDXMT: true, hostIdentity: hostIdentity)
            if let expectedBoot, session.boot != expectedBoot {
                throw CoreError("CREDENTIAL_SCOPE_CHANGED", ["reason": .string("credential_guest_boot_changed_before_dispatch")])
            }
            let result = try transport.run("cat /etc/machine-id", timeout: 10, context: request.context)
            let machine = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            guard result.status == 0, machine.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil else {
                throw CoreError("TARGET_CHANGED")
            }
            if let record {
                guard machine == record.machine, try observedDisk(fx, context: request.context) == record.disk else {
                    throw CoreError("TARGET_CHANGED")
                }
            }
            _ = try GuestService.waitForUserSession(transport, boot: session.boot, context: request.context,
                                                    verifyEndpoint: hostIdentity, requireIdle: true) {
                stage("WaitingForSteamOSLogin")
            }
            return (session, machine, session.plan["graphics"]?.text == "dxmt" ? .dx11 : .dx12)
        }

        func waitForSteam(_ session: GuestSession) throws {
            stage("StartingSteam")
            let ready = try GuestService.waitForSteamLogin(transport, session: session, context: request.context,
                                                            verifyHost: hostIdentity) { evidence in
                request.emit("INFO", "Waiting for Steam sign-in", ["graphics_stage": .string("StartingSteam"),
                                                                   "reason": .string(evidence.rawValue)])
            }
            guard ready == .ready else { throw CoreError("GAME_RUNNING") }
        }

        let currentRows = try LaunchService.checkFXEntry(request: request, fx: fx, requireRunning: false)
        let vmRunning = LaunchService.hasFXProcess(fx, rows: currentRows)
        let mutationDisk: String
        if vmRunning {
            mutationDisk = try id(ofDisk: observedDisk(fx, context: request.context))
        } else {
            guard let record, try id(ofDisk: record.disk) == record.diskIdentity else {
                throw CoreError("FX_NOT_RUNNING")
            }
            mutationDisk = record.diskIdentity
        }
        if let expected = request.context.verifiedSSHDiskFile, expected != mutationDisk {
            throw CoreError("TARGET_CHANGED")
        }
        // FX launch lock was acquired above; keep the same lock order as the
        // lifecycle entry point. Only the raw disk identity chooses this lease.
        let mutation = try GuestMutationCoordinator.acquire(forDiskFileIdentity: mutationDisk)
        defer { mutation.release() }
        if approvedReview != nil && !vmRunning { throw CoreError("TARGET_CHANGED") }
        if !vmRunning {
            guard let record else { throw CoreError("FX_NOT_RUNNING") }
            let target: GraphicsMode = mode == .dx11 && record.stage == .armed ? .dx11 : .dx12
            stage("StartingFX")
            try start(target, record: record, request: request, fx: fx, transport: transport)
        }
        let initialConnection: (GuestSession, String, GraphicsMode)
        do {
            initialConnection = try connect(expectedBoot: compatibleBoot)
        } catch let error as CoreError {
            throw initialConnectionFailure(error, fxWasRunning: vmRunning)
        }
        let initialSSHPasswordVerified = transport.passwordWasSent
        var (session, machine, runningMode) = initialConnection
        func proveMutationTarget() throws {
            guard try id(ofDisk: observedDisk(fx, context: request.context)) == mutationDisk else {
                throw CoreError("TARGET_CHANGED")
            }
        }
        func markMutation() throws {
            try proveMutationTarget()
            try mutation.markMutation()
        }
        func scopedResult(_ result: [String: JSONValue]) throws -> [String: JSONValue] {
            try proveMutationTarget()
            return result.merging(["guest_mutation_generation": .string(try mutation.generation()),
                                   "guest_mutation_disk": .string(mutationDisk),
                                   "ssh_password_verified": .bool(initialSSHPasswordVerified)]) { _, evidence in evidence }
        }
        try proveMutationTarget()
        let initialBoot = session.boot
        let initialMode = runningMode
        let path = try observedDisk(fx, context: request.context)
        let original = try observedLaunch(fx, context: request.context)
        let binding = Transaction(fxPath: fx.path, disk: path, diskIdentity: mutationDisk, machine: machine,
                                  executable: executable, revision: revision, stage: .armed,
                                  launchOverrides: original.overrides, originalPreferenceDomain: original.domain)
        let standalone = compatibleReceipt(fx: fx, diskID: mutationDisk)
        let stored = try compatibleMetalRecord(fx: fx, disk: path)
        guard stored == nil || stored?.machine == machine else { throw CoreError("TARGET_CHANGED") }

        func confirm(_ operation: String, previous: String = "-", payload: String? = nil) throws -> [String: JSONValue] {
            try proveMutationTarget()
            _ = try GuestService.verify(transport, session: session, context: request.context,
                                        allowDXMT: true, hostIdentity: hostIdentity)
            let result = try worker(operation, boot: session.boot, expected: previous, payload: payload,
                                    transport: transport, context: request.context)
            guard result["machine"]?.text == binding.machine,
                  result["graphics"] == nil || result["graphics"]?.text == runningMode.renderer else {
                throw CoreError("TARGET_CHANGED")
            }
            return result
        }

        func reboot(_ target: GraphicsMode) throws {
            let prior = session.boot
            var transition = binding
            _ = try confirm("idle")
            try markMutation()
            stage("RestartingFX")
            try stop(&transition, fx: fx, request: request)
            transport.closeMaster()
            try start(target, record: binding, request: request, fx: fx, transport: transport,
                      compatibleEnvironment: original.environment)
            (session, machine, runningMode) = try connect()
            guard session.boot != prior, machine == binding.machine, runningMode == target else {
                throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
            }
        }

        stage("CheckingComponents")
        var observed = try confirm("inspect")
        let needsMigration = observed["migration"]?.boolean == true
        if let approvedReview {
            let current = try review(mode, fx: fx, boot: session.boot, machine: machine, disk: mutationDisk,
                                     generation: mutation.generation(), transport: transport, context: request.context)
            guard !needsMigration, current["display_pending"]?.boolean != true,
                  current["review_id"]?.text == approvedReview, current["mapping"] == observed["mapping"],
                  session.boot == compatibleBoot else { throw CoreError("CONFIG_CHANGED") }
        }
        if needsMigration {
            let historical = try record ?? historicalRecoveryBaseline(fx: fx, disk: path, diskID: mutationDisk, machine: machine)
            try verifyRetirement(historical ?? stored, running: runningMode, tool: observed["tool"]?.text,
                                 machine: machine, diskID: mutationDisk)
            guard let previous = observed["mapping"]?.text else { throw CoreError("GRAPHICS_RECOVERY_REQUIRED") }
            if runningMode != .dx12 { try reboot(.dx12) }
            try markMutation()
            observed = try confirm("retire", previous: previous)
            guard observed["migration"]?.boolean == false else { throw CoreError("GRAPHICS_RECOVERY_REQUIRED") }
        }
        if let source {
            guard source.0.machine == machine, source.0.stage != .preparing else {
                throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
            }
            for url in source.1 { try FileManager.default.removeItem(at: url) }
            record = nil
        }

        guard let previous = observed["mapping"]?.text else { throw CoreError("GRAPHICS_TRANSACTION_FAILED") }
        if mode == .dx11 {
            try markMutation()
            try CompatibleInstaller.verify(disk: mutationDisk, session: session, transport: transport, context: request.context) {
                try proveMutationTarget()
                stage("PreparingEnvironment")
                let backend = try SSHEnvironmentBackend(fx: fx, transport: transport, context: request.context, revision: revision)
                backend.expectedGuestBoot = session.boot
                try FEXWorkflow.prepareCompatibleInputs(backend: backend, needsRF: true) { phase in
                    request.emit("INFO", "Steam Runtime setup", ["runtime_phase": .string(phase)])
                }
                try ProtonJERelease.seedCompatibleArchive(transport: transport, boot: session.boot, context: request.context)
                _ = try confirm("idle")
            }
        }

        var value: [String: JSONValue]
        let changed = observed["tool"]?.text != mode.tool
        var rebootRequested = false
        var switched = false
        do {
            if runningMode != mode {
                rebootRequested = true
                try reboot(mode)
            }
            stage("SwitchingEnvironment")
            if changed || mode == .dx12 { try markMutation() }
            value = try confirm(mode.rawValue, previous: previous)
            switched = true
            guard value["tool"]?.text == mode.tool, value["graphics"]?.text == mode.renderer else {
                throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
            }
            if mode == .dx11 {
                if stored?.executable != executable || stored?.launchOverrides != binding.launchOverrides {
                    try CoreFS.atomicWrite(JSONEncoder().encode(binding), to: standalone)
                }
                value["runtime_version"] = .string(CompatibleInstaller.version)
            } else if stored != nil {
                try FileManager.default.removeItem(at: standalone)
            }
        } catch {
            let stageAtFailure = currentStage
            guard !switched else { throw CoreError("GRAPHICS_RECOVERY_REQUIRED") }
            if !rebootRequested || needsMigration { throw error }
            stage("RestoringEnvironment")
            do {
                let processes = try LaunchService.checkFXEntry(request: request, fx: fx, requireRunning: false)
                if !LaunchService.hasFXProcess(fx, rows: processes) {
                    transport.closeMaster()
                    try start(initialMode, record: binding, request: request, fx: fx, transport: transport,
                              compatibleEnvironment: original.environment)
                }
                (session, machine, runningMode) = try connect()
                guard machine == binding.machine else { throw CoreError("TARGET_CHANGED") }
                if runningMode != initialMode { try reboot(initialMode) }
                guard try confirm("inspect")["mapping"]?.text == previous else {
                    throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
                }
            } catch let rollback {
                throw recoveryFailure(primary: error, rollback: rollback, stage: stageAtFailure)
            }
            throw recovered(error)
        }

        value["changed"] = .bool(value["changed"]?.boolean == true || changed || needsMigration || rebootRequested)
        if initialBoot != session.boot { value["previous_boot"] = .string(initialBoot) }
        func applyDisplay(_ edit: DisplayChange?) throws {
            guard mode == .dx11, let mapping = value["mapping"]?.text else { throw CoreError("TARGET_CHANGED") }
            let generation = try FXGameProfile.read(domain: NativeCoreService.generationDomain)
            let payload = try (edit ?? DisplayChange()).payload(machine: machine, generation: generation)
            if edit?.guestEdit == true { try markMutation() }
            let reply = try confirm("display", previous: mapping, payload: payload)
            try proveMutationTarget()
            guard reply["mapping"]?.text == mapping, reply["tool"]?.text == mode.tool else { throw CoreError("TARGET_CHANGED") }
            _ = try GameDisplayReading.checked(reply["display"], against: edit)
            value["display"] = reply["display"]
            value["display_changed"] = reply["changed"] ?? .bool(false)
            if reply["changed"]?.boolean == true { value["changed"] = .bool(true) }
        }
        guard launch else {
            // Missing game settings on first use must not fail environment setup.
            if approvedReview != nil {
                let checked = try review(mode, fx: fx, boot: session.boot, machine: machine, disk: mutationDisk,
                                         generation: mutation.generation(), transport: transport, context: request.context)
                value["graphics_review"] = .object(checked)
                value["display"] = checked["display"]
            } else if mode == .dx11 { try? applyDisplay(nil) }
            return try scopedResult(value)
        }
        try waitForSteam(session)
        try proveMutationTarget()
        _ = try GuestService.verify(transport, session: session, context: request.context,
                                    allowDXMT: mode == .dx11, hostIdentity: hostIdentity)
        guard try GuestService.selectedTool(transport, context: request.context) == mode.tool else {
            throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("requested_launch_tool_changed")])
        }
        if mode == .dx12 {
            let state = try GuestService.state(transport, context: request.context)
            try LaunchService.compatibility(state)
            let backend = try SSHEnvironmentBackend(fx: fx, transport: transport, context: request.context, revision: revision)
            backend.expectedGuestBoot = session.boot
            let snapshot = try backend.snapshot()
            try FEXWorkflow.requireCompatible(snapshot)
            guard snapshot.facts["proton_manifest"] == "verified",
                  LaunchService.launchOptionsReady(snapshot.values["launch"] ?? state["launch"]?.text) else {
                throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("steam_launch_options_action_required")])
            }
        }
        _ = try confirm("idle")
        if let display {
            try applyDisplay(display)
            _ = try confirm("idle")
        }
        beforeDispatch(&value)
        stage("LaunchingGame")
        var dispatchEvidence = FXFrameRateDispatch.event(
            fx: fx, disk: mutationDisk, boot: session.boot, renderer: mode.renderer, tool: mode.tool, context: request.context)
        if let build = FXHUDStore.titleBuild(transport, context: request.context) {
            dispatchEvidence["hud_build"] = .string(build)
        }
        request.emit("INFO", "Dispatching game", dispatchEvidence)
        let dispatch = try GuestService.launchGame(transport, session: session, context: request.context)
        let count = try GuestService.waitForGame(transport, attempts: 180, timeout: 240, context: request.context)
        value["main_menu"] = .string("unverified")
        value["single_player"] = .string("unverified")
        value["eac"] = .string("unverified")
        value["multiplayer"] = .string("not_requested")
        value["game_process_detected"] = .bool(count > 0)
        value["game_launch_command_succeeded"] = dispatch["started"] ?? .bool(false)
        value["game_process_count"] = .number(Double(count))
        if mode == .dx11, count > 0, let runtime = try? confirm("runtime") {
            value.merge(runtime) { _, observed in observed }
        }
        return try scopedResult(value)
    }
}

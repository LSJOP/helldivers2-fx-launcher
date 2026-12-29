import Darwin
import Foundation
import MachO

enum GraphicsMode: String, Codable {
    case dx12, dx11

    static func savedChoice(_ requested: Bool?) -> Self { requested == false ? .dx12 : .dx11 }
}

enum GraphicsModeService {
    // Only an explicit selection can transition a different Steam tool.
    // Verification without launch and maintenance must remain read-only for FXFG.
    static func shouldStageMetalFX(requested: Bool, wasProtonFX: Bool,
                                  compatibleAction: String, launch: Bool) -> Bool {
        guard requested, wasProtonFX || compatibleAction == "fx_select" else { return false }
        switch compatibleAction {
        case "fx_select", "fx_auto": return true
        case "fx_verify": return launch
        default: return false
        }
    }

    // Package selection does not turn generation on. A maintenance update
    // of the already selected tool must not invoke the Stable installer again.
    static func installUnifiedPackage(available: Bool, wasProtonFX: Bool, action: String,
                                      launch: Bool = false, requested: Bool = false, installed: String? = nil) -> Bool {
        let unifiedTitle = requested || ["0.3.3-beta.1", "0.3.3-beta.2"].contains(installed ?? "")
        // An ordinary Stable selection still uses the independent Compatible line.
        // Once this pair is selected, OFF must keep the same verified tool for passthrough.
        return available && unifiedTitle && (action == "fx_select" || (wasProtonFX &&
            (["fx_auto", "fx_update"].contains(action) || (action == "fx_verify" && launch))))
    }

    // Failure to stage an optional Host cannot veto plain play. Still require
    // the same Steam mapping and run the normal tool and renderer verification.
    static func canVerifyPassthrough(action: String, launch: Bool, selected: Bool,
                                     requested: Bool, prefixFailure: Bool) -> Bool {
        action == "fx_verify" && launch && selected && !requested && !prefixFailure
    }

    static let profileDomain = "es.fxgam.steamac.hd2fx.graphics"
    private static var directory: URL { CoreFS.nativeData().appendingPathComponent("graphics-mode", isDirectory: true) }
    private static var receipt: URL { directory.appendingPathComponent("transaction.json") }
    private static let compatibleVerification: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.countLimit = 8
        return cache
    }()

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

    /// Switching to Compatible while DXMT is already armed leaves the original
    /// scoped transaction in charge of rollback. Only boot may reuse it. In
    /// particular, never pass it to je_select as a standalone DX12 baseline.
    static func configuredMetalBootRecord(fx: URL, disk: String, verifiedDiskID: String?,
                                          executable: String?, unified: Bool) throws -> Transaction {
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
            guard errno == ENOENT, unified,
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

    static func report(fx: URL?, disk: String?) throws -> [String: JSONValue] {
        let state = try fx.flatMap { try load(fx: $0, disk: disk) }
        let support = fx.map { (try? capability($0)) != nil ? "available" : "unsupported" } ?? "unverified"
        return ["transaction": .bool(state != nil), "phase": .string(state?.stage.rawValue ?? "stable"),
                "capability": .string(support)]
    }

    static func wmtr(_ fx: URL) -> URL {
        fx.appendingPathComponent("Contents/Frameworks/libwmtr_host.dylib")
    }

    private static func layer(_ fx: URL) -> URL {
        fx.appendingPathComponent("Contents/Resources/steamac-layer.img")
    }

    @discardableResult
    static func capability(_ fx: URL, context: CoreContext? = nil) throws -> [String: JSONValue] {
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
        return integrity
    }

    // A publisher-verified FX update can replace the executable on a saved JE
    // route. Use the fresh digest only for this launch. Persist the new binding
    // after the normal disk and authenticated Guest checks in run().
    static func dx11BootDigest(_ record: Transaction, diskID: String, compatible: Bool,
                               integrity: [String: JSONValue]) throws -> String {
        guard record.diskIdentity == diskID, integrity["fx_path"]?.text == record.fxPath else {
            throw CoreError("TARGET_CHANGED")
        }
        guard integrity["state"]?.text == "verified", integrity["publisher_signature"]?.boolean == true,
              let digest = integrity["actual_sha256"]?.text else { throw CoreError("FX_INTEGRITY_UNVERIFIED") }
        guard digest == record.executable || (!compatible && record.stage == .armed && record.shutdownIdentity == nil)
        else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
        return digest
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

    private static func save(_ state: Transaction) throws {
        let url = scopedReceipt(fx: URL(fileURLWithPath: state.fxPath), diskID: state.diskIdentity)
        try CoreFS.atomicWrite(JSONEncoder().encode(state), to: url)
        if let legacy = try load(receipt), legacy.fxPath == state.fxPath, legacy.diskIdentity == state.diskIdentity {
            try FileManager.default.removeItem(at: receipt)
        }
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

    private static func observedLaunch(_ fx: URL, context: CoreContext) throws -> (overrides: [String], domain: String?, drawables: String?, environment: [String]) {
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
        let drawables = invocation.environment.first(where: { $0.hasPrefix("WMTR_DRAWABLES=") })
            .map { String($0.dropFirst("WMTR_DRAWABLES=".count)) }
        let directorySettings = ["CFFIXED_USER_HOME", "STEAMAC_GAME_STATS_FILE", "STEAMAC_STREAM_DIR"]
        let environment = directorySettings.compactMap { key in
            invocation.environment.first { $0.hasPrefix(key + "=/") && !$0.contains(where: \.isNewline) }
        }
        return (resourceNeutralOverrides(overrides), nativeFXPreferenceDomain(domain), drawables, environment)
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
                      transport: SSHTransport, compatibleEnvironment: [String]? = nil, componentTool: String? = nil,
                      preparedFXFGGuest: FXFGComponent.GuestBootPreparation? = nil) throws {
        let diskID = try id(ofDisk: record.disk)
        guard record.fxPath == fx.path, diskID == record.diskIdentity else {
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
        var executableDigest = record.executable
        if mode == .dx11 {
            // The Guest transaction applies the explicit game mapping and
            // graphics settings. Do not replace the host FX preferences domain.
            let integrity = try capability(fx, context: request.context)
            executableDigest = try dx11BootDigest(record, diskID: diskID, compatible: compatibleEnvironment != nil,
                                                  integrity: integrity)
            if compatibleEnvironment == nil { arguments.removeAll { $0 == "--no-sound" } }
            for flag in ["--no-share", "--no-share-library"] where !arguments.contains(flag) { arguments.append(flag) }
            arguments += ["--wmtr-lib", wmtr(fx).path]
        } else {
            arguments.append("--no-wmtr")
        }
        var environment: [String] = []
        if let domain = nativeFXPreferenceDomain(record.originalPreferenceDomain) {
            environment += ["STEAMAC_DEFAULTS_DOMAIN=\(domain)"]
        }
        if mode == .dx11 { environment += ["WMTR_DRAWABLES=3"] }
        environment += compatibleEnvironment ?? []
        // Guest preparation is optional. A missing, failed or mismatched result
        // keeps the existing vendor WMTR arguments and ordinary Steam route.
        let component = mode == .dx11 && componentTool != nil && FXFGRuntime.requested ? (try? FXFGRuntime.prepare(fx: fx, diskIdentity: record.diskIdentity,
                            tool: componentTool ?? "", supportsMetalFX: FXFGRuntime.deviceSupported, guest: preparedFXFGGuest ?? FXFGRuntime.cachedGuest(fx: fx, disk: record.diskIdentity))) : nil
        if let component {
            if let index = arguments.firstIndex(of: "--wmtr-lib"), index + 1 < arguments.count {
                arguments.replaceSubrange(index...(index + 1), with: component.arguments)
            }
            environment += component.environment
        }
        let launched = try LaunchService.launchBoundFX(fx, disk: record.disk, identity: record.diskIdentity,
            executableDigest: executableDigest, arguments: arguments, environment: environment, context: request.context)
        try SetupVMReboot.wait(context: request.context, seconds: 75) {
            let endpoint = try? LaunchService.endpointIdentity(fx: fx, gvproxy: LaunchResources.gvproxyBinary!,
                                                              transport: transport, context: request.context)
            return endpoint?.hasPrefix("\(launched)|") == true
        }
        try? FXFGRuntime.attach(component, fx: fx, context: request.context)
    }

    private static func stop(_ record: inout Transaction, fx: URL, request: LaunchRequest, persist: Bool = true) throws {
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
            if persist { try save(record) }
            guard kill(pid_t(child.pid), SIGTERM) == 0 else { throw CoreError("GRAPHICS_RESTART_REQUIRED") }
        }
        try SetupVMReboot.wait(context: request.context, seconds: 165) {
            try !LaunchService.processTable(context: request.context).values.contains {
                LaunchService.normalizedCommand($0.command) == executable
            }
        }
        record.shutdownIdentity = nil
        if persist { try save(record) }
    }

    /// The configured dispatch route does not run the normal graphics worker.
    /// Verify the known Proton-FX source-layer contract without mapping, deployment,
    /// restart or a network fetch. The caller already holds the Guest write lease.
    static func verifyProtonFXLaunchLayer(_ fx: URL, session: GuestSession,
                                          transport: SSHTransport, context: CoreContext) throws {
        try capability(fx, context: context)
        let disk = try observedDisk(fx, context: context)
        let diskID = try id(ofDisk: disk)
        if let expected = context.verifiedSSHDiskFile, expected != diskID { throw CoreError("TARGET_CHANGED") }
        guard let revision = try EnvironmentProfile.bundled(forFXVersion: LaunchService.fxVersion(fx)).dx11ConfigurationRevision,
              revision > 0 else { throw CoreError("PROFILE_INVALID") }
        let scope = CoreHash.sha256(Data((fx.path + "|" + diskID).utf8))
        let evidence = try worker("fx_launch_layer", boot: session.boot, scope: scope, configurationRevision: revision,
                                  transport: transport, context: context)
        guard evidence["state"]?.text == "fx_launch_layer_checked" else { throw CoreError("GRAPHICS_TRANSACTION_FAILED") }
    }

    static func thinJERequired(fx: URL, session: GuestSession, transport: SSHTransport,
                               context: CoreContext) throws -> Bool {
        guard let disk = context.verifiedSSHDiskFile,
              let revision = try EnvironmentProfile.bundled(forFXVersion: LaunchService.fxVersion(fx)).dx11ConfigurationRevision else {
            throw CoreError("FX_IDENTITY_UNVERIFIED")
        }
        // The capability action is read-only. It selects the signed FX layer
        // layout and validates the Thin builder against the installed base JE.
        let scope = CoreHash.sha256(Data((fx.path + "|" + disk).utf8))
        let result = try worker("je_dx11_capability", boot: session.boot, scope: scope,
                                configurationRevision: revision, transport: transport, context: context)
        return result["dxmt_implementation"]?.text == "thin_je"
    }

    private static func worker(_ operation: String, boot: String, record: Transaction, configurationRevision: Int, transport: SSHTransport, context: CoreContext, restoreTool: Bool = false,
                               onProgress: ((String) -> Void)? = nil) throws -> [String: JSONValue] {
        let scope = CoreHash.sha256(Data((record.fxPath + "|" + record.diskIdentity + "|" + record.machine).utf8))
        return try worker(operation, boot: boot, scope: scope, configurationRevision: configurationRevision,
                          transport: transport, context: context, restoreTool: restoreTool,
                          executableDigest: record.executable + "|" + record.machine, onProgress: onProgress)
    }

    private static func worker(_ operation: String, boot: String, scope: String, configurationRevision: Int,
                               transport: SSHTransport, context: CoreContext, restoreTool: Bool = false,
                               executableDigest: String? = nil, onProgress: ((String) -> Void)? = nil) throws -> [String: JSONValue] {
        guard ["je_dx11_capability", "legacy_layer_probe", "legacy_layer_recover", "prepare", "restore", "restore_je_stock", "resume_dx11", "verify", "migrate", "runtime", "idle", "fx_select", "je_select", "je_preflight", "fx_verify", "fx_launch_layer", "fx_runtime", "fx_runtime_observe", "fx_auto", "fx_update", "fx_rollback"].contains(operation), UUID(uuidString: boot) != nil,
              let url = Bundle.main.url(forResource: "graphics-mode-guest", withExtension: "txt"),
              let source = try? String(contentsOf: url, encoding: .utf8), !source.contains("\nHD2FX_GRAPHICS_PROGRAM\n") else {
            throw CoreError("GRAPHICS_WORKER_UNAVAILABLE")
        }
        context.record("graphics_" + operation)
        let cacheable = ["fx_select", "fx_verify", "fx_auto", "fx_update", "fx_rollback"].contains(operation)
        let key = cacheable ? executableDigest.map { "\($0)|\(boot)|\(scope)|\(configurationRevision)" as NSString } : nil
        if let key, operation == "fx_update" || operation == "fx_rollback" { compatibleVerification.removeObject(forKey: key) }
        let prior = key.flatMap { compatibleVerification.object(forKey: $0) }.map { $0 as String } ?? "e30="
        let command = "python3 -I - \(operation) \(boot) \(configurationRevision) \(scope) \(restoreTool ? 1 : 0) '\(prior)' <<'HD2FX_GRAPHICS_PROGRAM'\n"
            + source + "\nHD2FX_GRAPHICS_PROGRAM\n"
        let result = try transport.run(command, timeout: 420, context: context, onStderrLine: onProgress)
        var state = try GuestService.parse(result.stdout, expected: "GRAPHICS_TRANSACTION_FAILED")
        if result.status != 0 || state["error"] != nil {
            let reported = state["error"]?.text ?? "worker_failed"
            let restored = reported.hasPrefix("restored:")
            let reason = restored ? String(reported.dropFirst("restored:".count)) : reported
            let code = switch reason {
            case "steam_game_running": "GAME_RUNNING"
            case "graphics_recovery_required", "dxmt_restore_before_layer_switch",
                 "dxmt_legacy_evidence_unverified", "dxmt_legacy_transition_pending": "GRAPHICS_RECOVERY_REQUIRED"
            default: "GRAPHICS_TRANSACTION_FAILED"
            }
            var details: [String: JSONValue] = ["reason": .string(reason)]
            if restored { details["recovery"] = .string("restored") }
            throw CoreError(code, details)
        }
        guard state["boot"]?.text == boot else { throw CoreError("TARGET_CHANGED") }
        if let evidence = state.removeValue(forKey: "verified_payload")?.object, let key {
            let data = Data(CoreJSON.encode(.object(evidence)).utf8)
            if data.count <= 32_768 {
                compatibleVerification.setObject(data.base64EncodedString() as NSString, forKey: key)
            }
        }
        if let rehashed = state["payload_files_hashed"]?.integer, rehashed > 0 { context.record("proton_fx_files_hashed", count: rehashed) }
        if let reused = state["payload_files_reused"]?.integer, reused > 0 { context.record("proton_fx_files_reused", count: reused) }
        return state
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

    static func run(mode: GraphicsMode, launch: Bool, request: LaunchRequest, fx: URL, restoreTool: Bool = false, compatibleAction: String? = nil,
                    compatibleBoot: String? = nil, requestedLaunchTools: [String]? = nil,
                    beforeDispatch: (inout [String: JSONValue]) -> Void = { _ in }) throws -> [String: JSONValue] {
        if mode == .dx11 && compatibleAction == nil { try capability(fx, context: request.context) }
        _ = try LaunchResources.verifiedForLaunch()
        guard let network = LaunchResources.gvproxyBinary else { throw CoreError("GVPROXY_UNAVAILABLE") }
        try CoreFS.ensurePrivateDirectory(directory)
        let lock = try CoreFileLock.acquire(directory.appendingPathComponent("lock"))
        defer { lock.release() }
        let fxLock = try CoreFileLock.acquire(LaunchService.lockURL)
        defer { fxLock.release() }
        let rows = try LaunchService.checkFXEntry(request: request, fx: fx, requireRunning: false)
        let running = LaunchService.hasFXProcess(fx, rows: rows)
        let disk = running ? try observedDisk(fx, rows: rows, context: request.context, requireSignedLayer: true)
            : NativeCoreService.configuredCredentialDisk(fx, preferences: NativeCoreService.fxPreferences(fx), context: request.context)
        var source = try transaction(fx: fx, disk: disk)
        var record = source?.0
        if let disk {
            record?.fxPath = fx.path
            record?.disk = disk
        }
        guard let configurationRevision = try EnvironmentProfile.bundled(forFXVersion: LaunchService.fxVersion(fx)).dx11ConfigurationRevision,
              configurationRevision > 0 else { throw CoreError("PROFILE_INVALID") }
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
        let initialGraphicsBoot = session.boot
        var legacyRecoveryCompleted = false
        // Only this maintenance transaction inspects a legacy transition during launch.
        // Configured launches use the read-only fast path in NativeCoreService.
        let mappedBeforeRecovery = mode == .dx11 && launch && compatibleAction == nil
            ? try GuestService.compatibilityReport(transport, context: request.context)["tool"]?.text : nil
        if compatibleAction == nil && (!launch || mappedBeforeRecovery == GuestService.protonJE) {
            let path = try observedDisk(fx, context: request.context)
            let scope = CoreHash.sha256(Data((fx.path + "|" + mutationDisk + "|" + machine).utf8))
            func legacyWorker(_ action: String) throws -> [String: JSONValue] {
                try proveMutationTarget()
                _ = try GuestService.verify(transport, session: session, context: request.context, allowDXMT: true,
                                            hostIdentity: hostIdentity)
                let result = try worker(action, boot: session.boot, scope: scope, configurationRevision: configurationRevision,
                                        transport: transport, context: request.context)
                let liveGraphics = runningMode == .dx11 ? "dxmt" : "vulkan"
                guard result["machine"]?.text == machine, result["graphics"]?.text == liveGraphics else {
                    throw CoreError("TARGET_CHANGED")
                }
                return result
            }
            let legacy = try legacyWorker("legacy_layer_probe")
            switch legacy["state"]?.text {
            case "legacy_layer_owned", "legacy_layer_retiring":
                stage("RestoringEnvironment")
                guard FXDiscoveryService.integrity(app: fx, context: request.context)["state"]?.text == "verified" else {
                    throw CoreError("FX_INTEGRITY_UNVERIFIED")
                }
                if runningMode == .dx11 {
                    let baseline: Transaction?
                    if let original = source?.0 {
                        baseline = try recoveryBaseline([original], fxPath: fx.path, disk: path,
                                                        diskID: mutationDisk, machine: machine)
                    } else {
                        baseline = try historicalRecoveryBaseline(fx: fx, disk: path, diskID: mutationDisk, machine: machine)
                    }
                    guard var active = baseline else {
                        throw CoreError("GRAPHICS_RECOVERY_REQUIRED", ["reason": .string("legacy_host_receipt_missing")])
                    }
                    // Keep a private recovery receipt before shutdown. Never
                    // mutate or retire the historical other-channel receipt.
                    active.stage = .restoring
                    active.executable = executable
                    active.revision = revision
                    try markMutation()
                    try save(active)
                    record = active
                    let priorBoot = session.boot
                    stage("RestartingFX")
                    try stop(&active, fx: fx, request: request)
                    transport.closeMaster()
                    try start(.dx12, record: active, request: request, fx: fx, transport: transport)
                    (session, machine, runningMode) = try connect()
                    guard runningMode == .dx12, session.boot != priorBoot, machine == active.machine else {
                        throw CoreError("GRAPHICS_RECOVERY_REQUIRED", ["reason": .string("legacy_vulkan_boot_unverified")])
                    }
                }
                try markMutation()
                let restored = try legacyWorker("legacy_layer_recover")
                guard restored["state"]?.text == "legacy_layer_restored", runningMode == .dx12 else {
                    throw CoreError("GRAPHICS_RECOVERY_REQUIRED", ["reason": .string("legacy_guest_restore_unverified")])
                }
                for previous in Set(source?.1 ?? []).union([scopedReceipt(fx: fx, diskID: mutationDisk)])
                    where FileManager.default.fileExists(atPath: previous.path) {
                    try FileManager.default.removeItem(at: previous)
                }
                record = nil
                source = nil
                legacyRecoveryCompleted = true
            case "managed_current":
                guard record != nil else {
                    throw CoreError("GRAPHICS_RECOVERY_REQUIRED", ["reason": .string("graphics_host_receipt_missing")])
                }
            case "not_needed":
                break
            default:
                throw CoreError("GRAPHICS_RECOVERY_REQUIRED", ["reason": .string("legacy_graphics_proof_unverified")])
            }
        }
        func finishDX12(_ restored: [String: JSONValue]) throws -> [String: JSONValue] {
            guard launch else { return try scopedResult(restored) }
            try waitForSteam(session)
            _ = try GuestService.verify(transport, session: session, context: request.context,
                                        allowDXMT: false, hostIdentity: hostIdentity)
            let stock = ProtonJERelease.version
            guard try GuestService.compatibilityReport(transport, context: request.context)["tool"]?.text == stock,
                  requestedLaunchTools?.contains(stock) != false else {
                throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("requested_launch_tool_changed")])
            }
            var result = restored
            beforeDispatch(&result)
            stage("LaunchingGame")
            request.emit("INFO", "Dispatching game", FXFrameRateDispatch.event(
                fx: fx, disk: mutationDisk, boot: session.boot, renderer: "vulkan", tool: stock, context: request.context))
            let dispatch = try GuestService.launchGame(transport, session: session, context: request.context)
            let count = try GuestService.waitForGame(transport, attempts: 180, timeout: 240, context: request.context)
            result["tool"] = .string(stock)
            result["game_process_detected"] = .bool(count > 0)
            result["game_launch_command_succeeded"] = dispatch["started"] ?? .bool(false)
            result["game_process_count"] = .number(Double(count))
            return try scopedResult(result)
        }
        if mode == .dx12, record == nil {
            guard runningMode == .dx12 else {
                throw CoreError("GRAPHICS_RECOVERY_REQUIRED", ["reason": .string("graphics_host_receipt_missing")])
            }
            var value: [String: JSONValue] = ["state": .string("restored")]
            if legacyRecoveryCompleted { value["legacy_graphics_restored"] = .bool(true) }
            if initialGraphicsBoot != session.boot { value["previous_boot"] = .string(initialGraphicsBoot) }
            return try finishDX12(value)
        }
        if let compatibleAction {
            guard ["fx_select", "je_select", "fx_auto", "fx_verify", "fx_update", "fx_rollback"].contains(compatibleAction),
                  !launch || compatibleAction == "fx_verify" && requestedLaunchTools == [GuestService.protonFX] else {
                throw CoreError("INVALID_ARGUMENT")
            }
            stage("CheckingComponents")
            let previousCompatibility = try GuestService.compatibilityReport(transport, context: request.context)
            let wasProtonFX = previousCompatibility["tool"]?.text == GuestService.protonFX
            if compatibleAction == "fx_auto", !wasProtonFX {
                return ["state": .string("other_tool"), "ssh_password_verified": .bool(initialSSHPasswordVerified)]
            }
            if launch {
                guard wasProtonFX else {
                    throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("requested_launch_tool_changed")])
                }
                // Only the requested FXFG path may move a cold Compatible
                // boot from the official Vulkan baseline to bound DX11 here.
                guard runningMode == .dx11 || (FXFGRuntime.requested && FXFGRuntime.deviceSupported) else {
                    throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("configured_graphics_changed")])
                }
            }
            if compatibleAction != "je_select" { try capability(fx, context: request.context) }
            let path = try observedDisk(fx, context: request.context)
            let original = try observedLaunch(fx, context: request.context)
            let binding = Transaction(fxPath: fx.path, disk: path, diskIdentity: try id(ofDisk: path),
                                      machine: machine, executable: executable, revision: revision, stage: .armed,
                                      launchOverrides: original.overrides, originalPreferenceDomain: original.domain)
            func compatibleWorker(_ action: String) throws -> [String: JSONValue] {
                _ = try GuestService.verify(transport, session: session, context: request.context, allowDXMT: true,
                                            hostIdentity: hostIdentity)
                guard try observedDisk(fx, context: request.context) == binding.disk else { throw CoreError("TARGET_CHANGED") }
                if ["fx_select", "je_select", "fx_auto", "fx_update", "fx_rollback"].contains(action) {
                    try markMutation()
                }
                let value = try worker(action, boot: session.boot, record: binding, configurationRevision: configurationRevision,
                                       transport: transport, context: request.context, onProgress: { line in
                    let fields = line.split(separator: " ")
                    guard fields.count == 4, fields[0] == "HD2_PROGRESS",
                          ["DownloadingProtonFX", "DownloadingProtonJE", "InstallingComponents",
                           "SwitchingEnvironment", "RestoringEnvironment"].contains(String(fields[1])),
                          let received = Int(fields[2]), let total = Int(fields[3]),
                          0 <= received, received <= total else { return }
                    var update: [String: JSONValue] = ["graphics_stage": .string(String(fields[1]))]
                    if total > 0 { update["graphics_fraction"] = .number(Double(received) / Double(total)) }
                    request.emit("INFO", String(fields[1]), update)
                })
                guard value["machine"]?.text == binding.machine else { throw CoreError("TARGET_CHANGED") }
                return value
            }
            // A one-click launch from JE must prove the optional pair before
            // changing Steam's tool mapping. Stage never dispatches the game.
            let unified = installUnifiedPackage(available: FXFGRuntime.usesUnifiedPackage(fx: fx),
                                                wasProtonFX: wasProtonFX, action: compatibleAction,
                                                launch: launch, requested: FXFGRuntime.requested,
                                                installed: previousCompatibility["fx_version"]?.text)
            let pairRequested = unified || shouldStageMetalFX(requested: FXFGRuntime.requested, wasProtonFX: wasProtonFX,
                                                   compatibleAction: compatibleAction, launch: launch)
            var stagedPair: FXFGComponent.GuestBootPreparation?
            if pairRequested {
                _ = try compatibleWorker("idle")
                try markMutation()
                if FXFGRuntime.requested {
                    request.emit("INFO", "MetalFX activation", FXFGRuntime.ActivationPhase.preparingComponents.fields)
                }
                var prefixFailure = false
                do {
                    stagedPair = try FXFGRuntime.stage(fx: fx, disk: binding.diskIdentity, session: session,
                                                         transport: transport, context: request.context,
                                                         unifiedInstall: unified) {
                        try proveMutationTarget()
                        stage("PreparingEnvironment")
                        let backend = try SSHEnvironmentBackend(fx: fx, transport: transport, context: request.context, revision: revision)
                        backend.expectedGuestBoot = session.boot
                        try FEXWorkflow.prepareCompatibleInputs(backend: backend, needsRF: true) { phase in
                            request.emit("INFO", "Steam Runtime setup", ["runtime_phase": .string(phase)])
                        }
                        try ProtonJERelease.seedCompatibleArchive(transport: transport, boot: session.boot, context: request.context)
                        try proveMutationTarget()
                        _ = try compatibleWorker("idle")
                    }
                } catch FXFGRuntime.PreparationFailure.prefix {
                    prefixFailure = true
                } catch {
                    try request.context.check()
                }
                if stagedPair == nil {
                    try request.context.check()
                    try proveMutationTarget()
                    let current = try GuestService.compatibilityReport(transport, context: request.context)
                    guard current["tool"] == previousCompatibility["tool"] else { throw CoreError("TARGET_CHANGED") }
                    if !canVerifyPassthrough(action: compatibleAction, launch: launch, selected: wasProtonFX,
                                             requested: FXFGRuntime.requested, prefixFailure: prefixFailure) {
                        let phase: FXFGRuntime.ActivationPhase = prefixFailure ? .prefixDependency : .guestPair
                        if FXFGRuntime.requested { request.emit("INFO", "MetalFX activation", phase.fields) }
                        throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string(prefixFailure ? "prefix_dependency" : "fxfg_guest_unavailable"),
                                                                      "recovery": .string("unchanged")])
                    }
                }
            }
            if stagedPair == nil, ["fx_select", "fx_auto", "fx_update"].contains(compatibleAction),
               previousCompatibility["fx_installed"]?.boolean != true {
                _ = try compatibleWorker("idle")
                stage("PreparingEnvironment")
                try markMutation()
                try ProtonJERelease.seedCompatibleArchive(transport: transport, boot: session.boot, context: request.context)
            }
            let previousBoot = session.boot
            let standaloneMetal = compatibleReceipt(fx: fx, diskID: binding.diskIdentity)
            let restoringMetal = compatibleAction == "je_select"
                ? try compatibleMetalRecord(fx: fx, disk: path) : nil
            func restartCompatibleHost(_ mode: GraphicsMode, record: Transaction, guest: FXFGComponent.GuestBootPreparation? = nil) throws {
                var transition = record
                let fromBoot = session.boot
                _ = try compatibleWorker("idle")
                try markMutation()
                stage("RestartingFX")
                try stop(&transition, fx: fx, request: request, persist: false)
                transport.closeMaster()
                try start(mode, record: record, request: request, fx: fx, transport: transport,
                          compatibleEnvironment: original.environment, componentTool: guest?.baseTool,
                          preparedFXFGGuest: guest)
                (session, machine, runningMode) = try connect()
                guard session.boot != fromBoot, machine == binding.machine, runningMode == mode else {
                    throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
                }
            }
            func restoreCompatibleHost(_ mode: GraphicsMode, saved: Transaction) throws {
                let processes = try LaunchService.checkFXEntry(request: request, fx: fx, requireRunning: false)
                let active = LaunchService.hasFXProcess(fx, rows: processes)
                if !active {
                    transport.closeMaster()
                    try start(mode, record: saved, request: request, fx: fx, transport: transport,
                              compatibleEnvironment: original.environment)
                }
                (session, machine, runningMode) = try connect()
                guard machine == binding.machine else { throw CoreError("TARGET_CHANGED") }
                if runningMode != mode { try restartCompatibleHost(mode, record: saved) }
            }
            let initialMode = runningMode
            var changingStandaloneMetal = false
            let valueAfterSwitch: [String: JSONValue]
            do {
                if let restore = restoringMetal, initialMode == .dx11 {
                    guard restore.machine == machine else { throw CoreError("TARGET_CHANGED") }
                    _ = try compatibleWorker("je_preflight")
                    changingStandaloneMetal = true
                    try restartCompatibleHost(.dx12, record: restore)
                }
                stage("SwitchingEnvironment")
                do {
                    if unified && compatibleAction == "fx_update" {
                        guard stagedPair != nil else { throw CoreError("COMPATIBILITY_CHECK_FAILED") }
                        valueAfterSwitch = try compatibleWorker("fx_verify")
                    } else {
                        valueAfterSwitch = try compatibleWorker(compatibleAction)
                    }
                } catch let error as CoreError where ["fx_select", "fx_auto"].contains(compatibleAction)
                    && ["proton_fx_rf_missing", "proton_fx_runtime_missing"].contains(error.details["reason"]?.text ?? "") {
                    let backend = try SSHEnvironmentBackend(fx: fx, transport: transport, context: request.context, revision: revision)
                    backend.expectedGuestBoot = session.boot
                    try FEXWorkflow.prepareCompatibleInputs(backend: backend, needsRF: error.details["reason"]?.text == "proton_fx_rf_missing") { phase in
                        stage("PreparingEnvironment")
                        request.emit("INFO", "Steam Runtime setup", ["runtime_phase": .string(phase)])
                    }
                    valueAfterSwitch = try compatibleWorker(compatibleAction)
                }
            } catch {
                guard changingStandaloneMetal, let restore = restoringMetal else { throw error }
                stage("RestoringEnvironment")
                do {
                    try restoreCompatibleHost(initialMode, saved: restore)
                    guard try GuestService.compatibilityReport(transport, context: request.context)["tool"]?.text
                            == GuestService.protonFX else { throw CoreError("GRAPHICS_RECOVERY_REQUIRED") }
                } catch {
                    throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
                }
                throw recovered(error)
            }
            var value = valueAfterSwitch
            if value["state"]?.text == "other_tool" { return value }
            if restoringMetal != nil {
                try FileManager.default.removeItem(at: standaloneMetal)
            }
            func verifyCompatibleMapping() throws {
                _ = try GuestService.verify(transport, session: session, context: request.context,
                                            allowDXMT: true, hostIdentity: hostIdentity)
                guard try GuestService.compatibilityReport(transport, context: request.context)["tool"]?.text == GuestService.protonFX else {
                    throw CoreError("GRAPHICS_TRANSACTION_FAILED", ["reason": .string("steam_compatibility_changed")])
                }
            }
            if (launch || compatibleAction == "fx_select") && runningMode != .dx11 {
                var savedMetalReceipt = false
                do {
                    if record == nil, !FileManager.default.fileExists(atPath: standaloneMetal.path) {
                        try CoreFS.atomicWrite(JSONEncoder().encode(binding), to: standaloneMetal)
                        savedMetalReceipt = true
                    }
                    var prepared = stagedPair
                    if prepared == nil, FXFGRuntime.requested, (try? verifyCompatibleMapping()) != nil {
                        prepared = try? FXFGRuntime.stage(fx: fx, disk: binding.diskIdentity, session: session,
                                                        transport: transport, context: request.context)
                    }
                    try restartCompatibleHost(.dx11, record: binding, guest: prepared)
                    try verifyCompatibleMapping()
                } catch {
                    stage("RestoringDX12")
                    do {
                        try restoreCompatibleHost(.dx12, saved: binding)
                        if compatibleAction == "fx_select", !wasProtonFX {
                            try verifyCompatibleMapping()
                            _ = try compatibleWorker("je_select")
                        }
                        if savedMetalReceipt { try FileManager.default.removeItem(at: standaloneMetal) }
                    } catch {
                        throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
                    }
                    throw recovered(error)
                }
            }
            // Stock DX11 and an idle custom worker left by a previous App
            // can both need preparation. A reopened App does not inherit that
            // worker's launch key. Never restart an active or unknown worker
            // merely to recover the key.
            if launch && initialMode == .dx11 && runningMode == .dx11 && previousBoot == session.boot
                && FXFGRuntime.requested {
                let live = try? FXFGRuntime.observe(fx: fx, diskIdentity: binding.diskIdentity,
                                                   enabled: nil, context: request.context)
                let existingIdlePair = live?["component_version"]?.text != nil &&
                    live?["supported"]?.boolean == true && live?["state"]?.text == "disabled" &&
                    live?["active"]?.boolean == false && live?["requested"]?.boolean == false
                if live?["component_version"]?.text == nil ||
                    (existingIdlePair && (try? compatibleWorker("idle")) != nil) {
                    try verifyCompatibleMapping()
                    if let prepared = stagedPair ?? (try? FXFGRuntime.stage(fx: fx, disk: binding.diskIdentity,
                                                            session: session, transport: transport,
                                                            context: request.context)),
                       !FXFGRuntime.ownsPreparedWorker(prepared) {
                        try restartCompatibleHost(.dx11, record: binding, guest: prepared)
                        try verifyCompatibleMapping()
                    }
                    // A missing or failed Guest preparation leaves the stock
                    // worker and its ordinary Steam launch intact.
                }
            }
            if launch {
                try waitForSteam(session)
                try verifyCompatibleMapping()
                if previousBoot != session.boot { value["previous_boot"] = .string(previousBoot) }
                beforeDispatch(&value)
                stage("LaunchingGame")
                request.emit("INFO", "Dispatching game", FXFrameRateDispatch.event(
                    fx: fx, disk: mutationDisk, boot: session.boot, renderer: "dxmt",
                    tool: GuestService.protonFX, context: request.context))
                let ticket = FXFGRuntime.ticket(fx: fx, tool: GuestService.protonFX, session: session,
                                                      transport: transport, context: request.context) { phase in
                    request.emit("INFO", "MetalFX activation", phase.fields)
                }
                defer { ticket?.disarm(transport) }
                let dispatch = try GuestService.launchGame(transport, session: session, context: request.context, ticket: ticket)
                let count = try GuestService.waitForGame(transport, attempts: 180, timeout: 240, context: request.context)
                ticket?.monitorAfterDispatch(dispatch, gameCount: count, settings: transport.settings) {
                    request.emit("INFO", "MetalFX activation", $0.fields)
                }
                value["game_process_detected"] = .bool(count > 0)
                value["game_launch_command_succeeded"] = dispatch["started"] ?? .bool(false)
                value["game_process_count"] = .number(Double(count))
                if count > 0, let runtime = try? compatibleWorker("fx_runtime") {
                    value.merge(runtime) { _, observed in observed }
                }
            }
            if !launch, previousBoot != session.boot { value["previous_boot"] = .string(previousBoot) }
            // Return configuration evidence already observed on this bound
            // session. A JE mapping change alone does not prove a backend;
            // DX11 needs the separate managed graphics verification path.
            if compatibleAction == "je_select", value["state"]?.text == "configured",
               session.plan["graphics"]?.text == "vulkan" {
                value["je_configured_mode"] = .string(GraphicsMode.dx12.rawValue)
            }
            return try scopedResult(value)
        }
        let previousTool = try GuestService.compatibilityReport(transport, context: request.context)["tool"]
        if launch, let requestedLaunchTools, let previous = previousTool?.text, !previous.isEmpty,
           !requestedLaunchTools.contains(previous) {
            throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("requested_launch_tool_changed")])
        }
        guard previousTool?.text != GuestService.protonFX else {
            throw CoreError("PROTON_FX_HANDOFF_REQUIRED")
        }
        let initialBoot = initialGraphicsBoot
        if mode == .dx11 && runningMode == .dx12 {
            // A verified layer may supply a separate compatibility tool rather
            // than the managed JE in-place injection. Detect this before saving
            // a transaction, changing mappings or restarting the selected VM.
            let disk = try observedDisk(fx, context: request.context)
            let diskID = try id(ofDisk: disk)
            let scope = CoreHash.sha256(Data((fx.path + "|" + diskID + "|" + machine).utf8))
            _ = try GuestService.verify(transport, session: session, context: request.context, hostIdentity: hostIdentity)
            let capability = try worker("je_dx11_capability", boot: session.boot, scope: scope,
                                        configurationRevision: configurationRevision, transport: transport,
                                        context: request.context, restoreTool: restoreTool)
            guard capability["machine"]?.text == machine else { throw CoreError("TARGET_CHANGED") }
            guard capability["state"]?.text == "je_dx11_capable" else {
                throw CoreError("GRAPHICS_TRANSACTION_FAILED", ["reason": .string("fx_thin_dxmt_je_unavailable"),
                    "stage": .string("VerifyingDX11")])
            }
        }
        if record == nil {
            guard runningMode == .dx12 else { throw CoreError("GRAPHICS_RECOVERY_REQUIRED") }
            let path = try observedDisk(fx, context: request.context)
            let original = try observedLaunch(fx, context: request.context)
            record = Transaction(fxPath: fx.path, disk: path, diskIdentity: try id(ofDisk: path),
                                 machine: machine, executable: executable, revision: revision, stage: .preparing,
                                 launchOverrides: original.overrides, originalPreferenceDomain: original.domain)
            try save(record!)
        }
        guard var active = record else { throw CoreError("GRAPHICS_RECOVERY_REQUIRED") }
        // A publisher-signed in-place update may change the executable. Only
        // rebind after observing the original disk and authenticated Guest.
        active.executable = executable
        active.revision = revision
        let activeReceipt = scopedReceipt(fx: fx, diskID: active.diskIdentity)
        if !FileManager.default.fileExists(atPath: activeReceipt.path) || source?.0.executable != executable ||
            source?.0.revision != revision || source?.0.disk != active.disk {
            try save(active)
        }
        for previous in source?.1 ?? [] where previous != activeReceipt && FileManager.default.fileExists(atPath: previous.path) {
            let retired = directory.appendingPathComponent("retired", isDirectory: true)
            try CoreFS.ensurePrivateDirectory(retired)
            let archive = retired.appendingPathComponent(UUID().uuidString + "-" + previous.lastPathComponent)
            try FileManager.default.moveItem(at: previous, to: archive)
        }

        let startedInDX12 = mode == .dx11 && runningMode == .dx12

        func restoreJEAfterDX11Failure() throws {
            // Preparation marked this lease before its first write. Recovery
            // may run while the VM is stopped, so prove its saved raw image
            // before any recovery boot; connect() then verifies it live.
            guard try id(ofDisk: active.disk) == mutationDisk else { throw CoreError("TARGET_CHANGED") }
            stage("RestoringEnvironment")
            let rows = try LaunchService.checkFXEntry(request: request, fx: fx, requireRunning: false)
            let running = LaunchService.hasFXProcess(fx, rows: rows)
            if !running {
                transport.closeMaster()
                try start(.dx12, record: active, request: request, fx: fx, transport: transport)
            }
            (session, machine, runningMode) = try connect()
            guard machine == active.machine else { throw CoreError("TARGET_CHANGED") }
            if runningMode == .dx11 {
                _ = try worker("idle", boot: session.boot, record: active, configurationRevision: configurationRevision,
                               transport: transport, context: request.context)
                transport.closeMaster()
                try stop(&active, fx: fx, request: request)
                try start(.dx12, record: active, request: request, fx: fx, transport: transport)
                (session, machine, runningMode) = try connect()
                guard machine == active.machine, runningMode == .dx12 else { throw CoreError("TARGET_CHANGED") }
            }
            let rollback = try worker("restore", boot: session.boot, record: active, configurationRevision: configurationRevision,
                                      transport: transport, context: request.context)
            guard rollback["state"]?.text == "restored", rollback["machine"]?.text == active.machine,
                  try GuestService.compatibilityReport(transport, context: request.context)["tool"] == previousTool else {
                throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
            }
            try FileManager.default.removeItem(at: activeReceipt)
        }

        if startedInDX12 {
            guard active.stage != .restoring else { throw CoreError("GRAPHICS_RECOVERY_REQUIRED") }
            try markMutation()
            do {
                stage("UpdatingDX11Configuration")
                let prepared = try worker("prepare", boot: session.boot, record: active, configurationRevision: configurationRevision,
                                          transport: transport, context: request.context, restoreTool: restoreTool)
                guard prepared["machine"]?.text == active.machine, prepared["state"]?.text == "armed" else {
                    throw CoreError("TARGET_CHANGED")
                }
                active.stage = .armed
                try save(active)
                _ = try worker("idle", boot: session.boot, record: active, configurationRevision: configurationRevision,
                               transport: transport, context: request.context)
                _ = try GuestService.verify(transport, session: session, context: request.context, allowDXMT: true,
                                            hostIdentity: hostIdentity)
                stage("RestartingFX")
                transport.closeMaster()
                try stop(&active, fx: fx, request: request)
                try start(.dx11, record: active, request: request, fx: fx, transport: transport)
                let previousBoot = session.boot
                (session, machine, runningMode) = try connect()
                guard session.boot != previousBoot, machine == active.machine, runningMode == .dx11 else {
                    throw CoreError("GRAPHICS_PROFILE_CONFLICT")
                }
            } catch {
                let primary = error
                let failedStage = currentStage
                do { try restoreJEAfterDX11Failure() }
                catch { throw recoveryFailure(primary: primary, rollback: error, stage: failedStage) }
                throw recovered(primary)
            }
        }
        if mode == .dx12 {
            let fromDX11 = runningMode == .dx11
            func runJEWorker(_ operation: String) throws -> [String: JSONValue] {
                if ["restore", "restore_je_stock", "prepare", "resume_dx11"].contains(operation) { try markMutation() }
                let value = try worker(operation, boot: session.boot, record: active, configurationRevision: configurationRevision,
                                       transport: transport, context: request.context)
                guard value["machine"]?.text == active.machine else { throw CoreError("TARGET_CHANGED") }
                return value
            }
            func bootJE(_ target: GraphicsMode) throws {
                transport.closeMaster()
                try start(target, record: active, request: request, fx: fx, transport: transport)
                let oldBoot = session.boot
                (session, machine, runningMode) = try connect()
                guard machine == active.machine, session.boot != oldBoot, runningMode == target else {
                    throw CoreError("TARGET_CHANGED")
                }
            }
            func resumePreviousDX11() throws {
                stage("RestoringEnvironment")
                let processes = try LaunchService.checkFXEntry(request: request, fx: fx, requireRunning: false)
                if LaunchService.hasFXProcess(fx, rows: processes) {
                    (session, machine, runningMode) = try connect()
                    guard machine == active.machine else { throw CoreError("TARGET_CHANGED") }
                } else {
                    try bootJE(.dx12)
                }
                if runningMode == .dx12 {
                    // Finish the idempotent, scoped restore before re-arming the old
                    // DX11 prefix. A drifted mapping must never be overwritten.
                    guard try runJEWorker("restore")["state"]?.text == "restored",
                          try runJEWorker("prepare")["state"]?.text == "armed" else {
                        throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
                    }
                    _ = try runJEWorker("idle")
                    transport.closeMaster()
                    try stop(&active, fx: fx, request: request)
                    try bootJE(.dx11)
                }
                guard try runJEWorker("resume_dx11")["state"]?.text == "armed",
                      try runJEWorker("verify")["state"]?.text == "configured",
                      try GuestService.compatibilityReport(transport, context: request.context)["tool"] == previousTool else {
                    throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
                }
                active.stage = .armed
                try save(active)
            }
            if fromDX11 { _ = try runJEWorker("idle") }
            var completedTransition = false
            stage("UpdatingDX12Configuration")
            do {
                if fromDX11 {
                    active.stage = .restoring
                    try save(active)
                    guard try runJEWorker("restore_je_stock")["state"]?.text == "restoring" else {
                        throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
                    }
                    transport.closeMaster()
                    try stop(&active, fx: fx, request: request)
                    try bootJE(.dx12)
                }
                var restored = try runJEWorker("restore_je_stock")
                guard restored["state"]?.text == "restored", restored["tool"]?.text == ProtonJERelease.version else {
                    throw CoreError("GRAPHICS_RECOVERY_REQUIRED")
                }
                try FileManager.default.removeItem(at: activeReceipt)
                completedTransition = true
                if initialBoot != session.boot { restored["previous_boot"] = .string(initialBoot) }
                return try finishDX12(restored)
            } catch {
                guard fromDX11 && !completedTransition else { throw error }
                if let failure = error as? CoreError,
                   ["CANCELLED", "TARGET_CHANGED", "CREDENTIAL_SCOPE_CHANGED", "GAME_RUNNING"].contains(failure.code) {
                    throw CoreError("GRAPHICS_RECOVERY_REQUIRED", ["reason": .string(failure.code)])
                }
                do { try resumePreviousDX11() }
                catch { throw CoreError("GRAPHICS_RECOVERY_REQUIRED") }
                throw recovered(error)
            }
        }

        func verifyDX11() throws -> [String: JSONValue] {
            if launch { try waitForSteam(session) }
            // Steam can apply cloud configuration while signing in. Check the
            // effective settings after that step and before dispatching the game.
            stage("VerifyingDXMT")
            var result = try worker("verify", boot: session.boot, record: active, configurationRevision: configurationRevision, transport: transport, context: request.context, restoreTool: restoreTool)
            if result["state"]?.text == "configuration_update_required" {
                stage("UpdatingDX11Configuration")
                try markMutation()
                result = try worker("migrate", boot: session.boot, record: active, configurationRevision: configurationRevision, transport: transport, context: request.context, restoreTool: restoreTool)
                if launch {
                    try waitForSteam(session)
                    stage("VerifyingDXMT")
                    let checked = try worker("verify", boot: session.boot, record: active, configurationRevision: configurationRevision,
                                             transport: transport, context: request.context, restoreTool: restoreTool)
                    guard checked["state"]?.text == "configured", checked["machine"]?.text == active.machine else {
                        throw CoreError("GRAPHICS_TRANSACTION_FAILED", ["reason": .string("dxmt_configuration_changed_after_steam_start")])
                    }
                }
            }
            guard result["machine"]?.text == active.machine else { throw CoreError("TARGET_CHANGED") }
            guard result["state"]?.text == "configured" else { throw CoreError("GRAPHICS_TRANSACTION_FAILED") }
            if launch, let requestedLaunchTools {
                let actual = try GuestService.compatibilityReport(transport, context: request.context)["tool"]?.text
                guard let actual, requestedLaunchTools.contains(actual) else {
                    throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("requested_launch_tool_changed")])
                }
            }
            return result
        }
        var result: [String: JSONValue]
        do {
            result = try verifyDX11()
        } catch {
            guard startedInDX12 else { throw error }
            let primary = error
            let failedStage = currentStage
            do { try restoreJEAfterDX11Failure() }
            catch { throw recoveryFailure(primary: primary, rollback: error, stage: failedStage) }
            throw recovered(primary)
        }
        if initialBoot != session.boot { result["previous_boot"] = .string(initialBoot) }
        if legacyRecoveryCompleted { result["legacy_graphics_restored"] = .bool(true) }
        if let drawables = try? observedLaunch(fx, context: request.context).drawables,
           let count = Int(drawables) { result["wmtr_drawables"] = .number(Double(count)) }
        if let digest = try? CoreHash.sha256File(wmtr(fx)) { result["wmtr_sha256"] = .string(digest) }
        if launch {
            _ = try GuestService.verify(transport, session: session, context: request.context, allowDXMT: true,
                                        hostIdentity: hostIdentity)
            beforeDispatch(&result)
            stage("LaunchingGame")
            request.emit("INFO", "Dispatching game", FXFrameRateDispatch.event(
                fx: fx, disk: mutationDisk, boot: session.boot, renderer: "dxmt",
                tool: result["tool"]?.text, context: request.context))
            let dispatch = try GuestService.launchGame(transport, session: session, context: request.context)
            // Steam can run prerequisite installers before the first launch in a new DX11 prefix.
            let count = try GuestService.waitForGame(transport, attempts: 180, timeout: 240, context: request.context) {}
            result["game_process_detected"] = .bool(count > 0)
            result["game_launch_command_succeeded"] = dispatch["started"] ?? .bool(false)
            result["game_process_count"] = .number(Double(count))
            let runtime = result["configuration_action"]?.text == "preserved_user_tool" ? nil :
                try? worker("runtime", boot: session.boot, record: active, configurationRevision: configurationRevision,
                            transport: transport, context: request.context)
            try request.context.check()
            let fields = ["renderer", "renderer_process", "dxmt_modules_loaded", "actual_graphics_argument", "dxmt_d3d11_sha256", "dxmt_winemetal_sha256",
                          "d3d_feature_level", "wmtr_connection_observed", "render_device_lost", "capture_timeout_200ms",
                          "out_of_memory", "wine_exception", "fex_assertion", "shader_failure",
                          "capture_streams", "non_monitor_capture_streams", "game_capture_streams"]
            for field in fields { result[field] = runtime?[field] ?? result[field] }
            if result["renderer"] == nil { result["renderer"] = .string("unverified") }
        }
        return try scopedResult(result)
    }
}

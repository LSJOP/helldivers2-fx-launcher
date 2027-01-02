import Foundation
import CoreFoundation
import CryptoKit
import Darwin

/// A bounded, redaction-safe failure surfaced to the UI by stable code.
struct CoreError: Error, Sendable {
    let code: String
    let details: [String: JSONValue]
    init(_ code: String, _ details: [String: JSONValue] = [:]) {
        self.code = code
        self.details = details
    }
}

enum CoreLimits {
    static let maxSmallFile = 256 * 1024
    static let maxResourceFile = 2 * 1024 * 1024
    static let maxBundleExecutable = 512 * 1024 * 1024
    static let maxOutput = 1_048_576
    static let maxScanEntries = 2048
}

/// The canonical severity contract for the in-app session log and structured
/// Core events. Legacy/external records map only a recognized explicit level.
enum SessionLogSeverity: String, CaseIterable, Sendable {
    case debug = "DEBUG", info = "INFO", success = "SUCCESS"
    case warning = "WARNING", error = "ERROR", unclassified = "UNCLASSIFIED"

    init(explicit raw: String?) {
        self = raw.flatMap { Self(rawValue: $0.uppercased()) } ?? .unclassified
    }

}

struct AppSessionLog: Sendable {
    let at: String
    let source: String
    let message: String
    let severity: SessionLogSeverity
}

enum CoreClock {
    private static let lock = NSLock()
    private static let seconds = ISO8601DateFormatter()
    private static let milliseconds: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static func stamp(_ date: Date = Date(), precise: Bool = false) -> String {
        lock.withLock { (precise ? milliseconds : seconds).string(from: date) }
    }
    static var monotonic: TimeInterval { ProcessInfo.processInfo.systemUptime }
}

/// Host-only metadata captured at the already verified dispatch boundary.
/// The FPS store and log contents are read by the App after exit.
enum FXFrameRateDispatch {
    static func event(fx: URL, disk: String?, boot: String, renderer: String?, tool: String?,
                      context: CoreContext) -> [String: JSONValue] {
        var event: [String: JSONValue] = ["kind": .string("game_dispatch")]
        guard let disk, !disk.isEmpty, let renderer, ["dxmt", "vulkan"].contains(renderer),
              UUID(uuidString: boot) != nil else { return event }
        // Use the same existing host identity checks as launch, without any
        // Guest reads or repeated process scans while the game is running.
        guard let rows = try? LaunchService.processTable(context: context) else { return event }
        let executable = LaunchService.normalizedExecutable(fx)
        guard LaunchService.foreignProcesses(rows: rows, executable: executable).isEmpty,
              let supervisor = try? LaunchService.credentialSupervisor(rows: rows, executable: executable)
        else { return event }
        let url = CoreFS.fxEvidenceHome().appendingPathComponent("Library/Logs/es.fxgam.steamac/steamac-vm.log")
        var info = stat()
        guard CoreFS.noSymlink(url), lstat(url.path, &info) == 0,
              info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
              info.st_nlink == 1, info.st_size > 0 else { return event }
        var evidence: [String: JSONValue] = [
            "fx_path": .string(fx.path), "fx_version": .string(LaunchService.fxVersion(fx)),
            "disk_file_identity": .string(disk), "fx_supervisor": .string(supervisor),
            "guest_boot": .string(boot), "renderer": .string(renderer),
            "started": .number(Date().timeIntervalSince1970),
            "log_device": .string(String(info.st_dev)), "log_inode": .string(String(info.st_ino)),
            "log_offset": .string(String(info.st_size)),
        ]
        if let tool { evidence["tool"] = .string(tool) }
        event["frame_rate_dispatch"] = .object(evidence)
        return event
    }
}

/// Cooperative cancellation plus a hard deadline for blocking subprocess work.
final class CoreContext: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var counters: [String: Int] = [:]
    private var milestones: [String: Double] = [:]
    private let started = CoreClock.monotonic
    let deadline: TimeInterval
    var actionExpectedFXFile: String?
    var actionExpectedDiskFile: String?
    var actionExpectedDiskPath: String?
    var actionExpectedDiskStamp: String?
    var verifiedSSHImage: String?
    var verifiedSSHDiskFile: String?
    var verifiedSSHSettings: [String: JSONValue]?
    init(timeout: TimeInterval) { deadline = CoreClock.monotonic + max(0.05, timeout) }
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    func check() throws {
        if isCancelled { throw CoreError("CANCELLED") }
        if CoreClock.monotonic >= deadline { throw CoreError("TIMEOUT") }
    }
    func record(_ event: String, count: Int = 1) {
        lock.lock(); defer { lock.unlock() }
        counters[event, default: 0] += count
    }
    /// Record the first observed milestone relative to this Core request, not the UI click.
    func markElapsed(_ event: String) {
        lock.lock(); defer { lock.unlock() }
        if milestones[event] == nil { milestones[event] = (CoreClock.monotonic - started) * 1_000 }
    }
    var measurements: [String: JSONValue] {
        lock.lock(); defer { lock.unlock() }
        var values = counters.mapValues { JSONValue.number(Double($0)) }
        for (event, elapsed) in milestones { values[event] = .number(elapsed) }
        values["elapsed_ms"] = .number((CoreClock.monotonic - started) * 1_000)
        return values
    }
}

enum CoreJSON {
    static func value(_ any: Any?) -> JSONValue {
        switch any {
        case let value as String: return .string(value)
        // NSNumber must precede Bool: 0/1 bridge to Bool and would corrupt numbers.
        case let value as NSNumber:
            if CFGetTypeID(value) == CFBooleanGetTypeID() { return .bool(value.boolValue) }
            return .number(value.doubleValue)
        case let value as Bool: return .bool(value)
        case let value as Int: return .number(Double(value))
        case let value as Double: return .number(value)
        case let value as [String: Any]: return .object(value.mapValues { CoreJSON.value($0) })
        case let value as [Any]: return .array(value.map { CoreJSON.value($0) })
        case is NSNull, nil: return .null
        default: return .string(String(describing: any!))
        }
    }

    static func encode(_ value: JSONValue) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8) else { return "null" }
        return text
    }

    static func pretty(_ value: JSONValue) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}

enum CoreHash {
    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Streams the file so a large FX executable is never loaded whole.
    static func sha256File(_ url: URL, limit: Int = CoreLimits.maxBundleExecutable) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        var total = 0
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            total += chunk.count
            if total > limit { throw CoreError("OUTPUT_LIMIT") }
            hash.update(data: chunk)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func digestFile(_ base: URL, relative: String, limit: Int = CoreLimits.maxResourceFile) -> (String?, String) {
        var path = base
        for part in relative.split(separator: "/") {
            path.appendPathComponent(String(part))
            if FileManager.default.isSymbolicLink(atPath: path.path) { return (nil, "unsafe_path") }
        }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: path.path)
            guard let type = attributes[.type] as? FileAttributeType, type == .typeRegular else { return (nil, "invalid_file") }
            let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
            if size > limit { return (nil, "invalid_file") }
            let before = try FileManager.default.attributesOfItem(atPath: path.path)
            let hash = try sha256File(path, limit: limit)
            let after = try FileManager.default.attributesOfItem(atPath: path.path)
            func fingerprint(_ values: [FileAttributeKey: Any]) -> String {
                [values[.size], values[.systemFileNumber], values[.modificationDate], values[.creationDate]]
                    .map { String(describing: $0) }.joined(separator: "|")
            }
            if fingerprint(before) != fingerprint(after) { return (nil, "file_changed") }
            return (hash, "present")
        } catch let error as NSError {
            if error.code == NSFileReadNoSuchFileError { return (nil, "missing") }
            if error.code == NSFileReadUnknownError { return (nil, "unreadable") }
            return (nil, "unreadable")
        }
    }
}

extension FileManager {
    func isSymbolicLink(atPath path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFLNK
    }
}

enum LauncherDistribution {
    static let stableID = "com.lsjop.helldivers2fx.native.phase1"
    static let betaID = stableID + ".beta"
    static var isBeta: Bool { Bundle.main.bundleIdentifier == betaID }
    static var version: String? {
        let numeric = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        guard isBeta, let beta = Bundle.main.object(forInfoDictionaryKey: "HD2BetaReleaseVersion") as? String,
              let numeric, beta.hasPrefix(numeric + "-beta."),
              beta.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*$"#, options: .regularExpression) != nil else { return numeric }
        return beta
    }
    static func name(_ stable: String) -> String { isBeta ? stable + " Beta" : stable }

    /// Copy only non-secret presentation and Host discovery preferences. Guest transaction
    /// records and AES-GCM credentials are not portable proof across installations.
    static func importStablePreferencesOnce(defaults: UserDefaults = .standard) {
        guard isBeta, ProcessInfo.processInfo.environment["HD2FX_NATIVE_TEST_ROOT"] == nil else { return }
        importStablePreferences(source: defaults.persistentDomain(forName: stableID) ?? [:],
                                destination: defaults, destinationDomain: betaID)
    }

    /// Kept separate from App/channel detection so a private temporary defaults
    /// suite can verify migration without reading or touching installed Apps.
    static func importStablePreferences(source: [String: Any], destination: UserDefaults,
                                        destinationDomain: String) {
        // A first launch without Stable does not consume the single import.
        guard !source.isEmpty else { return }
        func boolean(_ value: Any?) -> Bool? {
            guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
            return number.boolValue
        }
        // Existing Beta.1 users already imported presentation preferences.
        // Import only an explicit Stable choice, never a registered default.
        let updateChoice = "NativeAutomaticUpdateChecks"
        let updateImport = "HD2BetaImportedStableUpdateChoiceV1"
        if !destination.bool(forKey: updateImport) {
            if destination.persistentDomain(forName: destinationDomain)?[updateChoice] == nil,
               let explicitlyEnabled = boolean(source[updateChoice]) {
                destination.set(explicitlyEnabled, forKey: updateChoice)
            }
            destination.set(true, forKey: updateImport)
        }
        let preferenceImport = "HD2BetaImportedStablePreferencesV1"
        guard !destination.bool(forKey: preferenceImport) else { return }
        defer { destination.set(true, forKey: preferenceImport) }
        let stringKeys = ["NativeLanguage", "NativeAppearance", "NativeDefaultFXPath", "NativeRememberedRuntimeRoot"]
        let booleanKeys = ["NativeDefaultFXAutomatic", "DXMTRequested", "AutoReclaimMemoryOnGameExit"]
        for key in stringKeys where destination.object(forKey: key) == nil {
            if let value = source[key] as? String { destination.set(value, forKey: key) }
        }
        for key in booleanKeys where destination.object(forKey: key) == nil {
            if let value = boolean(source[key]) { destination.set(value, forKey: key) }
        }
        let candidates = "NativeRememberedFXCandidatesV1"
        if destination.object(forKey: candidates) == nil,
           let data = source[candidates] as? Data, data.count <= 512 * 1024 {
            destination.set(data, forKey: candidates)
        }
    }
}

enum CoreFS {
    static func home() -> URL { FileManager.default.homeDirectoryForCurrentUser }
    // Match the worker's isolated CFFIXED_USER_HOME. Never fall back to
    // another FX's log or ledger when the private home has no records.
    static func fxEvidenceHome() -> URL {
        guard let root = ProcessInfo.processInfo.environment["HD2FX_NATIVE_TEST_ROOT"] else { return home() }
        return URL(fileURLWithPath: root, isDirectory: true).appendingPathComponent("fx-home", isDirectory: true)
    }
    static func appSupport() -> URL {
        if Bundle.main.bundleIdentifier == "com.lsjop.helldivers2fx.native.phase1.update-test" {
            return home().appendingPathComponent("Library/Application Support/HD2FXNativeUpdateTest", isDirectory: true)
        }
        if let root = ProcessInfo.processInfo.environment["HD2FX_NATIVE_TEST_ROOT"], !root.isEmpty {
            return URL(fileURLWithPath: root, isDirectory: true)
        }
        let base = stableAppSupport()
        return LauncherDistribution.isBeta ? base.deletingLastPathComponent()
            .appendingPathComponent("Helldivers2FXLauncherBeta", isDirectory: true) : base
    }
    static func stableAppSupport() -> URL {
        home().appendingPathComponent("Library/Application Support/Helldivers2FXLauncher", isDirectory: true)
    }
    static func nativeData() -> URL { appSupport().appendingPathComponent("native", isDirectory: true) }

    static func isRegularExecutable(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else { return false }
        return FileManager.default.isExecutableFile(atPath: url.path)
    }

    static func noSymlink(_ url: URL) -> Bool {
        var current = url
        for _ in 0..<8 {
            if FileManager.default.isSymbolicLink(atPath: current.path) { return false }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path || parent.path == "/" { break }
            current = parent
        }
        return true
    }

    static func ensurePrivateDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw CoreError("UNSAFE_PATH")
        }
        if FileManager.default.isSymbolicLink(atPath: url.path) { throw CoreError("UNSAFE_PATH") }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let owner = (attributes[.ownerAccountID] as? NSNumber)?.intValue ?? -1
        let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
        if owner != Int(getuid()) || (mode & 0o022) != 0 { throw CoreError("UNSAFE_PATH") }
    }

    /// Writes only through an app-owned, non-symlink temporary file in the same directory.
    static func atomicWrite(_ data: Data, to url: URL, mode: Int = 0o600) throws {
        let directory = url.deletingLastPathComponent()
        try ensurePrivateDirectory(directory)
        if FileManager.default.isSymbolicLink(atPath: url.path) { throw CoreError("UNSAFE_PATH") }
        let temporary = directory.appendingPathComponent(".native-\(UUID().uuidString).tmp")
        let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(mode))
        guard fd >= 0 else { throw CoreError("UNSAFE_PATH") }
        do {
            try data.withUnsafeBytes { raw in
                var offset = 0
                while offset < data.count {
                    let written = write(fd, raw.baseAddress!.advanced(by: offset), data.count - offset)
                    if written <= 0 { throw CoreError("WRITE_FAILED") }
                    offset += written
                }
            }
            fsync(fd)
            close(fd)
            if rename(temporary.path, url.path) != 0 { throw CoreError("WRITE_FAILED") }
        } catch {
            close(fd)
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    static func backupFile(_ url: URL, directory: URL, label: String) throws -> URL? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        try ensurePrivateDirectory(directory)
        let target = directory.appendingPathComponent("\(label)-\(UUID().uuidString).json")
        try FileManager.default.copyItem(at: url, to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        return target
    }
}

/// Advisory inter-process lock; never unlinks the file or kills a stale owner.
final class CoreFileLock {
    private var descriptor: Int32
    private init(descriptor: Int32) { self.descriptor = descriptor }
    static func acquire(_ url: URL, createDirectory: Bool = true) throws -> CoreFileLock {
        let directory = url.deletingLastPathComponent()
        if createDirectory { try CoreFS.ensurePrivateDirectory(directory) }
        let fd = open(url.path, O_RDWR | O_CREAT | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw CoreError("UNSAFE_PATH") }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_uid == getuid() else {
            close(fd); throw CoreError("UNSAFE_PATH")
        }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 { close(fd); throw CoreError("BUSY") }
        return CoreFileLock(descriptor: fd)
    }
    func release() {
        guard descriptor >= 0 else { return }
        let fd = descriptor
        descriptor = -1
        flock(fd, LOCK_UN)
        close(fd)
    }
    deinit { release() }
}

struct CoreProcessResult: Sendable {
    let status: Int32
    let stdout: String
    let stderr: String
    let timedOut: Bool
}

enum CoreProcess {
    /// Runs a fixed absolute binary with an explicit argument vector; never a shell string.
    static func run(_ executable: String, _ arguments: [String], input: String? = nil,
                    timeout: TimeInterval = 10, environment: [String: String]? = nil,
                    context: CoreContext? = nil, startedCounter: String? = nil,
                    onStderrLine: ((String) -> Void)? = nil) throws -> CoreProcessResult {
        try context?.check()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment { process.environment = environment } else {
            process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8"]
        }
        let output = Pipe(), errors = Pipe(), stdin = input == nil ? nil : Pipe()
        process.standardOutput = output
        process.standardError = errors
        if let stdin { process.standardInput = stdin }
        else { process.standardInput = FileHandle.nullDevice }
        do { try process.run() } catch { throw CoreError("PROCESS_UNAVAILABLE", ["binary": .string(URL(fileURLWithPath: executable).lastPathComponent)]) }
        if let startedCounter { context?.record(startedCounter) }
        // Large reviewed package manifests must not block cancellation while the peer
        // stops reading. Pump stdin together with stdout/stderr under the same deadline.
        let inputData = input?.data(using: .utf8) ?? Data()
        var inputOffset = 0, writer = stdin?.fileHandleForWriting
        if let fd = writer?.fileDescriptor {
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
            _ = fcntl(fd, F_SETNOSIGPIPE, 1)
        }
        defer { try? writer?.close() }
        func stopAndReap() {
            if process.isRunning {
                process.terminate()
                let grace = CoreClock.monotonic + 1
                while process.isRunning && CoreClock.monotonic < grace { Thread.sleep(forTimeInterval: 0.01) }
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
            process.waitUntilExit()
        }
        let handles = [output.fileHandleForReading, errors.fileHandleForReading]
        defer {
            for handle in handles { try? handle.close() }
            if process.isRunning { stopAndReap() }
        }
        for handle in handles {
            let flags = fcntl(handle.fileDescriptor, F_GETFL)
            _ = fcntl(handle.fileDescriptor, F_SETFL, flags | O_NONBLOCK)
        }
        var out = Data(), err = Data()
        let deadline = min(context?.deadline ?? .greatestFiniteMagnitude, CoreClock.monotonic + timeout)
        var timedOut = false
        var stderrOffset = 0
        func reportStderr() {
            guard let onStderrLine else { return }
            while let end = err[stderrOffset...].firstIndex(of: 10) {
                onStderrLine(String(decoding: err[stderrOffset..<end], as: UTF8.self))
                stderrOffset = end + 1
            }
        }
        // Both streams are drained serially. Reuse the same scratch space on
        // subsequent wakeups, including the final drain after child exit.
        var chunk = [UInt8](repeating: 0, count: 8192)
        func drain(_ handle: FileHandle, into buffer: inout Data) throws {
            for _ in 0..<32 {
                let count = read(handle.fileDescriptor, &chunk, chunk.count)
                if count == 0 { return }
                if count < 0 {
                    if errno == EAGAIN || errno == EWOULDBLOCK { return }
                    if errno == EINTR { continue }
                    return
                }
                if buffer.count + count > CoreLimits.maxOutput { throw CoreError("OUTPUT_LIMIT") }
                buffer.append(contentsOf: chunk.prefix(count))
            }
        }
        while true {
            if context?.isCancelled == true { throw CoreError("CANCELLED") }
            if CoreClock.monotonic >= deadline { timedOut = true; stopAndReap(); break }
            if let handle = writer {
                if inputOffset < inputData.count {
                    let written = inputData.withUnsafeBytes { raw in
                        write(handle.fileDescriptor, raw.baseAddress!.advanced(by: inputOffset), min(32768, inputData.count - inputOffset))
                    }
                    if written > 0 { inputOffset += written }
                    else if written < 0 && ![EAGAIN, EWOULDBLOCK, EINTR].contains(errno) {
                        try? handle.close(); writer = nil
                    }
                }
                if inputOffset == inputData.count { try? handle.close(); writer = nil }
            }
            try drain(output.fileHandleForReading, into: &out)
            try drain(errors.fileHandleForReading, into: &err)
            reportStderr()
            if !process.isRunning { break }
            Thread.sleep(forTimeInterval: 0.02)
        }
        // Final bounded drain after exit; a full pipe must not hide the status.
        for _ in 0..<3 {
            try drain(output.fileHandleForReading, into: &out)
            try drain(errors.fileHandleForReading, into: &err)
            reportStderr()
            if !process.isRunning { break }
            Thread.sleep(forTimeInterval: 0.01)
        }
        process.waitUntilExit()
        return CoreProcessResult(status: timedOut ? -1 : process.terminationStatus,
                                 stdout: String(decoding: out, as: UTF8.self),
                                 stderr: String(decoding: err, as: UTF8.self), timedOut: timedOut)
    }

    static func psCommandTable(context: CoreContext? = nil) throws -> String {
        let result = try run("/bin/ps", ["-ww", "-axo", "pid=,ppid=,lstart=,comm="], timeout: 8, context: context)
        guard result.status == 0 else { throw CoreError("PROCESS_UNAVAILABLE") }
        return result.stdout
    }

    static func processNames(context: CoreContext? = nil) throws -> [String] {
        let result = try run("/bin/ps", ["-axo", "comm="], timeout: 5, context: context)
        guard result.status == 0 else { throw CoreError("PROCESS_UNAVAILABLE") }
        return result.stdout.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

enum CoreRedaction {
    // Parse candidate literals to preserve time stamps, build identifiers and
    // other colon-delimited values. Apply before IPv4 masking for mapped forms.
    private static let addressCandidates = try? NSRegularExpression(pattern:
        #"(?i)(?<![0-9a-f:])(?:[0-9a-f]{0,4}:){2,7}(?:(?:[0-9]{1,3}\.){3}[0-9]{1,3}|[0-9a-f]{0,4})(?![0-9a-f:])"#)
    static let secretKeys = ["password", "passphrase", "token", "secret", "authorization", "private_key", "api_key"]

    static func scrub(_ text: String, secrets: [String] = []) -> String {
        let value = scrubReport(text, secrets: secrets)
        return value.count > 4000 ? String(value.prefix(4000)) : value
    }

    /// A task report has its own row retention policy. Applying the per-message
    /// prefix limit here would discard the terminal event and structured evidence.
    static func scrubReport(_ text: String, secrets: [String] = []) -> String {
        var value = text
        for secret in secrets where !secret.isEmpty {
            value = value.replacingOccurrences(of: secret, with: "[REDACTED]")
        }
        value = value.replacingOccurrences(of: #"(?i)(password|passphrase|token|authorization)\s*[:=]\s*\S+"#, with: "$1=[REDACTED]", options: .regularExpression)
        value = value.replacingOccurrences(of: #"/Users/[^/\s]+"#, with: "~/…", options: .regularExpression)
        value = value.replacingOccurrences(of: #"/home/[^/\s\"']+"#, with: "/home/[USER]", options: .regularExpression)
        value = value.replacingOccurrences(of: #"(?<!\d)7656119\d{10}(?!\d)"#, with: "[STEAM_ID]", options: .regularExpression)
        value = value.replacingOccurrences(of: #"(?i)(ssh[_ -]?user|username|user)\s*[:=]\s*[A-Za-z_][A-Za-z0-9_.-]*"#, with: "$1=[USER]", options: .regularExpression)
        value = value.replacingOccurrences(of: #"(?i)(identity[_ -]?file|ssh[_ -]?key)\s*[:=]\s*\S+"#, with: "$1=[REDACTED]", options: .regularExpression)
        if value.contains(":"), let addressCandidates {
            let text = value as NSString
            for match in addressCandidates.matches(in: value, range: NSRange(location: 0, length: text.length)).reversed() {
                var address = in6_addr()
                if inet_pton(AF_INET6, text.substring(with: match.range), &address) == 1 {
                    value = (value as NSString).replacingCharacters(in: match.range, with: "[IP]")
                }
            }
        }
        value = value.replacingOccurrences(of: #"(?<![\w.])(?:\d{1,3}\.){3}\d{1,3}(?![\w.])"#, with: "[IP]", options: .regularExpression)
        return value
    }

    static func container(_ value: JSONValue) -> JSONValue {
        switch value {
        case .object(let object):
            return .object(object.filter { key, _ in !secretKeys.contains { key.lowercased().contains($0) } }.mapValues { container($0) })
        case .array(let rows): return .array(rows.prefix(200).map { container($0) })
        case .string(let text): return .string(scrub(text))
        default: return value
        }
    }

    /// Bridge a trusted Core failure into in-process recovery. The generic
    /// diagnostic scrubber must still drop arbitrary password-named fields.
    static func operationFailureDetails(_ details: [String: JSONValue]) -> [String: JSONValue] {
        var safe = container(.object(details)).object
        if case .bool(let observed)? = details["password_challenged"] {
            safe["password_challenged"] = .bool(observed)
        }
        return safe
    }

    static func containsSecret(_ text: String) -> Bool {
        text.range(of: #"(?i)(password|passphrase|token|authorization|private[_-]?key|api[_-]?key)\s*[:=]\s*\S{3,}"#, options: .regularExpression) != nil
    }
}

// Tracks owned native workers during AppKit's nested termination loop.
enum CoreWorkerStatus {
    private static let lock = NSLock()
    private static var count = 0
    static func enter() { lock.lock(); count += 1; lock.unlock() }
    static func leave() { lock.lock(); count -= 1; lock.unlock() }
    static var isActive: Bool { lock.lock(); defer { lock.unlock() }; return count > 0 }
}

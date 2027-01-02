import Foundation
import Darwin
import Security

struct FXHUDCard: Codable, Equatable, Sendable {
    struct Options: Codable, Equatable, Sendable {
        var mode = "minimal", zone = "ship"
        var visible = true, textOnly = false, cpu = true, gpu = true, memory = true
        var resolution = false, source = false, graphics = false
        var opacity: Double?, x: Double?, y: Double?
        var font = 14.0, scale = 1.0
    }
    var schemaVersion = 1
    var modID = FXModRelease.host
    var options = Options()
    var valid: Bool {
        schemaVersion == 1 && modID == FXModRelease.host &&
        ["minimal", "standard", "detailed"].contains(options.mode) && ["ship","mission"].contains(options.zone) &&
        (10...22).contains(options.font) && (0.65...1.65).contains(options.scale) &&
        [options.opacity,options.x,options.y].allSatisfy { (0...1).contains($0 ?? 0) }
    }
}

/// A release may only switch this one fixed executable. Receipt activation
/// is the commit point. Config and previous versions live outside the staging tree.
struct FXHUDStore: Sendable {
    struct State: Codable, Equatable, Sendable {
        var enabled = false
        var versions: [String] = []
        var current: String? { versions.first }
    }
    struct Pack: Sendable {
        let manifest: FXModRelease
        let local: URL?
        var version: String { manifest.version }
    }
    enum Mutation: Sendable {
        case install(String, URL), enabled(Bool), rollback(String), remove
    }
    let root: URL
    let embedded: [Pack]
    init(root: URL = ModLocalStore.file("PerformanceHUD"), embedded: [Pack] = Self.included) {
        // Resolve only the two system aliases before checking every ancestor.
        self.root = URL(fileURLWithPath: ModArchive.physical(root), isDirectory: true)
        self.embedded = embedded
    }
    static var included: [Pack] {
        // Local, reviewed build resources only. No production fallback to unsigned network data.
        #if DEBUG
        if let url = Bundle.main.url(forResource: "PerformanceHUD", withExtension: "json"),
           let bin = Bundle.main.url(forResource: "PerformanceHUD", withExtension: "bin"),
           let bytes = try? Data(contentsOf: url), let m = try? FXModRelease.decode(bytes), m.native,
           m.channel == "dev", (try? m.transfer.verify(bin)) != nil { return [Pack(manifest: m, local: bin)] }
        #endif
        return []
    }
    func packs() throws -> [Pack] {
        try packs(from: FXReleaseIndex.receipts().compactMap { try? $0.open() })
    }
    func packs(from archive: [FXModRelease]) -> [Pack] {
        let remote = archive
            .filter { $0.native && ($0.channel == FXModRelease.channel || $0.channel == "stable") }
        return embedded + remote.map { Pack(manifest: $0, local: nil) }
    }
    private var stateURL: URL { root.appending(path: "installed-v1.json") }
    private var settings: URL { root.appending(path: "Settings") }
    private var config: URL { settings.appending(path: "performance.json") }
    private var fm: FileManager { .default }
    func executable(_ pack: Pack) -> URL {
        root.appending(path: "versions/\(pack.version)/FXPerformanceHUD")
    }
    private func check(_ url: URL) throws {
        guard url.isFileURL, url.path.hasPrefix("/"), !url.pathComponents.contains(".."),
              !url.pathComponents.contains(".") else { throw ModFailure(.unsafe, "path") }
        var cursor = url
        while cursor.path != "/" {
            var item = stat()
            if lstat(cursor.path, &item) == 0 {
                guard item.st_mode & S_IFMT != S_IFLNK, cursor == url || item.st_mode & S_IFMT == S_IFDIR else {
                    throw ModFailure(.unsafe, "link")
                }
            } else if errno != ENOENT { throw ModFailure(.unsafe, "path") }
            cursor.deleteLastPathComponent()
        }
    }
    private func directory(_ url: URL) throws {
        try check(url)
        try fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try check(url)
    }
    func state() throws -> State {
        try check(stateURL)
        guard fm.fileExists(atPath: stateURL.path) else { return State() }
        return try ModLocalStore.read(stateURL, limit: 65536, as: State.self)
    }
    func options() throws -> FXHUDCard {
        try check(config)
        guard fm.fileExists(atPath: config.path) else { return FXHUDCard() }
        let value = try ModLocalStore.read(config, limit: 8192, as: FXHUDCard.self)
        guard value.valid else { throw ModFailure(.config) }
        return value
    }
    func set(_ value: FXHUDCard, resume: Bool = false) throws {
        guard value.valid else { throw ModFailure(.config) }
        try directory(settings)
        try check(config)
        try ModLocalStore.save(value, to: config)
        if resume {
            let file = settings.appending(path: "show")
            try check(file)
            try Data().write(to: file, options: .atomic)
        }
    }

    private func resolve(_ version: String, in all: [Pack]) throws -> Pack {
        let choices = all.filter { $0.version == version }
        guard let pack = choices.first, pack.manifest.native, Set(choices.map { $0.manifest.sha256 }).count == 1 else {
            throw ModFailure(.version)
        }
        return pack
    }
    func verify(_ pack: Pack) throws -> URL {
        let url = executable(pack)
        try check(url)
        var st = stat()
        guard lstat(url.path, &st) == 0, st.st_uid == getuid(), st.st_nlink == 1,
              st.st_mode & S_IFMT == S_IFREG, st.st_mode & 0o7777 == 0o500 else { throw ModFailure(.unsafe, "permissions") }
        try pack.manifest.transfer.verify(url)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var code: SecStaticCode?, requirement: SecRequirement?
        guard try handle.read(upToCount: 8) == Data([0xcf,0xfa,0xed,0xfe,0x0c,0,0,1]),
              SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(#"identifier "com.lsjop.helldivers2fx.mod.performance-hud""# as CFString,
                                             [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess else { throw ModFailure(.damaged) }
        return url
    }
    private func testBinary(_ file: URL, version: String) throws {
        let task = Process(), output = Pipe()
        task.executableURL = file
        task.arguments = ["--version"]
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in done.signal() }
        try task.run()
        guard done.wait(timeout: .now() + 4) == .success else {
            if task.isRunning { task.terminate() }
            throw ModFailure(.damaged)
        }
        guard task.terminationStatus == 0,
              String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines) == version else { throw ModFailure(.damaged) }
    }

    // Use the same lock as the host, held through validation and readback.
    private func idleLock() throws -> Int32 {
        try directory(settings)
        let path = settings.appending(path: "running")
        try check(path)
        let fd = open(path.path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw ModFailure(.unsafe, "lock") }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { close(fd); throw ModFailure(.running) }
        return fd
    }
    func apply(_ change: Mutation, expected: State, build: String?, fx: String?,
               launcher: String = FXModRelease.appVersion, lane: String = FXModRelease.channel) throws -> State {
        let fd = try idleLock()
        defer { close(fd) }
        let all = try packs(), before = try state()
        guard before == expected else { throw ModFailure(.changed) }
        var next = before
        var created: URL?
        var discarded = [Pack]()
        func select(_ v: String) throws -> Pack {
            let pack = try resolve(v, in: all)
            guard pack.manifest.compatible(build: build, fx: fx, launcher: launcher, lane: lane) else {
                throw ModFailure(.version)
            }
            return pack
        }
        do {
            switch change {
            case .install(let v, let source):
                let pack = try select(v)
                if let old = before.current {
                    guard ModVersion.newer(v, than: old) else { throw ModFailure(.version) }
                    _ = try verify(resolve(old, in: all))
                }
                try pack.manifest.transfer.verify(source)
                let final = executable(pack)
                try directory(final.deletingLastPathComponent())
                try check(final)
                if !fm.fileExists(atPath: final.path) {
                    let stage = root.appending(path: UUID().uuidString)
                    defer { try? fm.removeItem(at: stage) }
                    try fm.copyItem(at: source, to: stage)
                    try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: stage.path)
                    try pack.manifest.transfer.verify(stage)
                    try fm.moveItem(at: stage, to: final)
                    created = final
                }
                try testBinary(verify(pack), version: v)
                next.versions = [v] + before.versions.filter { $0 != v }
            case .enabled(let flag):
                guard let v = before.current else { throw ModFailure(.missing) }
                if flag { _ = try verify(select(v)); _ = try options() }
                next.enabled = flag
            case .rollback(let v):
                guard before.versions.dropFirst().contains(v) else { throw ModFailure(.version) }
                try testBinary(verify(select(v)), version: v)
                next.versions = [v] + before.versions.filter { $0 != v }
            case .remove:
                for version in before.versions {
                    let pack = try resolve(version, in: all)
                    _ = try verify(pack)
                    discarded.append(pack)
                }
                next = State()
            }
            try ModLocalStore.save(next, to: stateURL)
            guard try state() == next else { throw ModFailure(.recovery) }
        } catch {
            if let created { try? fm.removeItem(at: created) }
            if (try? state()) != before { try ModLocalStore.save(before, to: stateURL) }
            throw error
        }
        // An interrupted uninstall can leave inactive bytes, never a live receipt
        // pointing at files already moved out of its version directory.
        for pack in discarded {
            if let file = try? verify(pack) { try? fm.removeItem(at: file) }
        }
        return next
    }

    func launch(_ attempt: FXGamePerformance.Attempt, build: String) throws -> Process? {
        let before = try state()
        guard before.enabled, let version = before.current else { return nil }
        let pack = try resolve(version, in: packs())
        guard pack.manifest.compatible(build: build, fx: attempt.fxVersion) else { throw ModFailure(.version) }
        let fx = URL(fileURLWithPath: attempt.fxPath)
        let binary = LaunchService.normalizedExecutable(fx)
        let rows = try LaunchService.processTable(context: CoreContext(timeout: 4))
        let group = try LaunchService.fxProcessGroup(rows: rows, executable: binary)
        let workers = group.members.filter { $0.pid != group.supervisor.pid }
        guard try group.credentialIdentity == attempt.supervisor, workers.count == 1,
              LaunchService.foreignProcesses(rows: rows, executable: binary).isEmpty else { throw ModFailure(.target) }
        let fd = try idleLock()
        defer { close(fd) }
        guard try state() == before else { throw ModFailure(.changed) }
        let stop = settings.appending(path: "stop")
        if fm.fileExists(atPath: stop.path) {
            try check(stop)
            guard try stop.resourceValues(forKeys: [.fileSizeKey]).fileSize == 0 else { throw ModFailure(.changed) }
            try fm.removeItem(at: stop)
        }
        let process = Process()
        process.executableURL = try verify(pack)
        let log = CoreFS.fxEvidenceHome().appendingPathComponent("Library/Logs/es.fxgam.steamac/steamac-vm.log")
        process.arguments = ["run", String(workers[0].pid), "0", binary, log.path, attempt.hudSession] +
            (attempt.hudDXMT ? ["--verified-dxmt"] : [])
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        return process
    }
}

extension ModGuestService {
    func hudSnapshot() throws -> (FXHUDStore.State, FXHUDCard, [FXHUDStore.Pack], [FXModRelease]) {
        let store = FXHUDStore()
        let archive = try FXReleaseIndex.receipts().compactMap { try? $0.open() }
        return (try store.state(), try store.options(), store.packs(from: archive), archive)
    }

    func changeHUD(_ change: FXHUDStore.Mutation, state: FXHUDStore.State,
                   build: String?, fx: String?) throws -> FXHUDStore.State {
        let lock = try CoreFileLock.acquire(LaunchService.lockURL)
        defer { lock.release() }
        return try FXHUDStore().apply(change, expected: state, build: build, fx: fx)
    }

    func downloadHUD(_ pack: FXHUDStore.Pack, progress: @escaping ModProgress.Report) async throws -> (file: URL, event: UUID) {
        let transfer = pack.manifest.transfer
        var event = ModHistory.Event(id: UUID(), modID: transfer.id, name: transfer.name, version: transfer.version,
            source: pack.local == nil ? .github : .launcher, bytes: transfer.bytes, date: Date(),
            download: .failed, packages: [transfer.id])
        if let existing = pack.local ?? downloads.hit(transfer) {
            event.archiveSHA256 = try transfer.verify(existing)
            event.download = pack.local == nil ? .cached : .local
            await history.record(event)
            return (existing, event.id)
        }
        let scratch = try ModScratch()
        let file = scratch.directory.appending(path: "hud.bin")
        defer { withExtendedLifetime(scratch) {} }
        do {
            try await transfer.read(file, progress: progress)
            try Task.checkCancellation()
            try downloads.store(file, for: transfer)
            guard let valid = downloads.hit(transfer) else { throw ModFailure(.download) }
            event.download = .verified
            event.archiveSHA256 = transfer.digest
            await history.record(event)
            return (valid, event.id)
        } catch {
            if Task.isCancelled { event.download = .cancelled }
            await history.record(event)
            throw error
        }
    }
}

extension FXHUDStore {
    /// No automatic FX start, enrollment or game-directory walk. Read only
    /// the title manifest on the existing authenticated dispatch, when enabled.
    static func titleBuild(_ transport: SSHTransport, context: CoreContext) -> String? {
        guard (try? FXHUDStore(embedded: []).state().enabled) == true else { return nil }
        let command = #"""
        set -eu
        cd "$HOME/.local/share/Steam/steamapps"
        for name in libraryfolders.vdf appmanifest_553850.acf; do
            [ -f "$name" ] && [ ! -L "$name" ] && [ "$(stat -c %s "$name")" -le 131072 ]
            base64 -w0 "$name"
            printf '\n'
        done
        """#
        guard let result = try? transport.run(command, timeout: 3, context: context), result.status == 0 else { return nil }
        let rows = result.stdout.split(separator: "\n").compactMap { Data(base64Encoded: String($0)) }
        guard rows.count == 2, let roots = try? SteamVDF(String(decoding: rows[0], as: UTF8.self)).steamLibraryRoots(),
              roots.count == 1, roots[0].hasSuffix("/.local/share/Steam") else { return nil }
        return try? SteamVDF(String(decoding: rows[1], as: UTF8.self)).installedGameBuild()
    }
}

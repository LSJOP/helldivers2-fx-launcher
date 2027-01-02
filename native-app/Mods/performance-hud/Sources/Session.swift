import AppKit
import Darwin

// Foundation may shorten /private/var to /var even after resolving a URL.
// Normalize the two system aliases explicitly before O_NOFOLLOW_ANY. No
// application-defined aliases are allowed in these paths.
enum ManagedPath {
    static func url(_ input: URL) -> URL? {
        let path = input.path
        let absolute = path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
        guard let resolved = realpath(absolute, nil) else { return nil }
        defer { free(resolved) }
        guard absolute == String(cString: resolved) else { return nil }
        return URL(fileURLWithPath: absolute)
    }
}

// The launcher owns game detection, FX signature verification and image/boot binding.
// Recheck that this is still that exact application, worker and observed log inode.
struct Session: Sendable {
    let pid: pid_t
    let windowID: CGWindowID
    let executable, log: URL
    let binding: LogBinding
    let dxmt: Bool

    static var expectedLog: URL {
        let home: URL
        if let root = ProcessInfo.processInfo.environment["HD2FX_NATIVE_TEST_ROOT"] {
            home = URL(fileURLWithPath: root, isDirectory: true).appendingPathComponent("fx-home")
        } else {
            home = FileManager.default.homeDirectoryForCurrentUser
        }
        return home.appendingPathComponent("Library/Logs/es.fxgam.steamac/steamac-vm.log")
    }

    init?(_ args: [String]) {
        guard (7...8).contains(args.count), args[1] == "run",
            let pid = pid_t(args[2]), pid > 1, let id = CGWindowID(args[3]),
            args[4].hasPrefix("/"), args[4].hasSuffix(".app/Contents/MacOS/steamac-vm"),
            let checkedLog = ManagedPath.url(Self.expectedLog),
            ManagedPath.url(URL(fileURLWithPath: args[5]))?.path == checkedLog.path,
            let session = args.dropFirst(6).first(where: { $0.hasPrefix("--session=") }),
            let binding = LogBinding(String(session.dropFirst("--session=".count))),
            args.count == 7 || args.dropFirst(6).contains("--verified-dxmt")
        else { return nil }
        guard let command = ManagedPath.url(URL(fileURLWithPath: args[4])) else { return nil }
        executable = command
        log = checkedLog
        self.pid = pid
        self.windowID = id
        self.binding = binding
        self.dxmt = args.dropFirst(6).contains("--verified-dxmt")
    }

    @MainActor func worker() -> NSRunningApplication? {
        guard let parent = NSRunningApplication(processIdentifier: getppid()),
            parent.bundleIdentifier == "com.lsjop.helldivers2fx.native.phase1",
            !parent.isTerminated,
            let worker = NSRunningApplication(processIdentifier: pid),
            worker.bundleIdentifier == "es.fxgam.steamac",
            let actual = worker.executableURL, ManagedPath.url(actual)?.path == executable.path, !worker.isTerminated
        else { return nil }
        return worker
    }
}

struct LogBinding: Sendable {
    let device: dev_t
    let inode: ino_t
    let offset: UInt64

    init?(_ raw: String) {
        let fields = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard fields.count == 3, let device = dev_t(fields[0]),
            let inode = ino_t(fields[1]), inode != 0, let offset = UInt64(fields[2]),
            offset <= Int64.max
        else { return nil }
        self.device = device
        self.inode = inode
        self.offset = offset
    }
}

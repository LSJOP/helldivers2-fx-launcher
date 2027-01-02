import AppKit
import Darwin

@main struct PerformanceHUD {
    // The installation root, not a catalog or command-line path, owns settings.
    // A version change selects another binary without copying user settings.
    static func settings() throws -> URL {
        guard let executable = Bundle.main.executableURL, let file = ManagedPath.url(executable),
            file.lastPathComponent == "FXPerformanceHUD"
        else { throw CocoaError(.fileReadNoPermission) }
        let version = file.deletingLastPathComponent()
        let versions = version.deletingLastPathComponent()
        guard versions.lastPathComponent == "versions", version.lastPathComponent == Build.version else {
            throw CocoaError(.fileReadNoPermission)
        }
        let dir = versions.deletingLastPathComponent().appendingPathComponent("Settings")
        guard mkdir(dir.path, 0o700) == 0 || errno == EEXIST else { throw CocoaError(.fileWriteNoPermission) }
        var record = stat()
        guard lstat(dir.path, &record) == 0, record.st_mode & S_IFMT == S_IFDIR,
            record.st_uid == getuid(), record.st_mode & 0o022 == 0,
            ManagedPath.url(dir)?.path == dir.path
        else { throw CocoaError(.fileReadNoPermission) }
        return dir.appendingPathComponent("performance.json")
    }

    @MainActor static func main() {
        umask(0o077)
        let args = CommandLine.arguments
        if args.count == 2, args[1] == "--version" {
            print(Build.version)
            return
        }
        do {
            if args.count == 2, args[1] == "card-apply" {
                let payload = FileHandle.standardInput.readData(ofLength: 8193)
                let options = try Card.decode(payload)
                try options.save(settings())
                print(String(decoding: try JSONEncoder().encode(Card(options: options)), as: UTF8.self))
                return
            }
            guard args.count >= 2 else { exit(2) }
            if args[1] == "config" || (args[1] == "card" && args.count == 2) {
                let url = try settings()
                var options = args.dropFirst(2).first == "reset" ? Options() : try Options.read(url)
                if args[1] == "card" {
                    print(String(decoding: try JSONEncoder().encode(Card(options: options)), as: UTF8.self))
                    return
                }
                for arg in args.dropFirst(2) { try options.change(arg) }
                if args.count > 2 {
                    try options.save(url)
                    if args.contains("show") || args.contains("reset") {
                        try Data().write(
                            to: url.deletingLastPathComponent().appendingPathComponent("show"), options: .atomic)
                    }
                }
                print(String(decoding: try JSONEncoder().encode(options), as: UTF8.self))
                return
            }
            #if HUD_STANDALONE
            guard args == [args[0], "watch"] else {
                print("Usage / 用法: FXPerformanceHUD watch | config | card")
                exit(2)
            }
            guard let fx = Standalone.observe() else {
                print("Show one FX 1.15.1 window before starting the game. / 请先显示一个 FX 1.15.1 主窗口，再启动游戏。")
                exit(2)
            }
            let verifiedDXMT = false
            let timeout: TimeInterval = 180
            #else
            guard let session = Session(args), let fx = FXWindow(session) else { exit(2) }
            let verifiedDXMT = session.dxmt
            let timeout: TimeInterval = 45
            #endif
            let url = try settings()
            let lock = url.deletingLastPathComponent().appendingPathComponent("running")
            let fd = open(lock.path, O_CREAT | O_RDWR | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC, 0o600)
            var info = stat()
            guard fd >= 0, fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                info.st_nlink == 1, info.st_uid == getuid(), flock(fd, LOCK_EX | LOCK_NB) == 0
            else { exit(2) }
            defer { close(fd) }
            let options = try Options.read(url)
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            let controller = Controller(fx, url, options, verifiedDXMT)
            #if HUD_STANDALONE
            print("Waiting up to 180 s for HELLDIVERS 2. / 请在 180 秒内启动绝地潜兵 2。")
            #endif
            Task { await controller.run(timeout: timeout) }
            app.run()
        } catch {
            print("Invalid HUD request or settings")
            exit(2)
        }
    }
}

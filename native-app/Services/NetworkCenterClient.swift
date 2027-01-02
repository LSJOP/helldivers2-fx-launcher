import Foundation

/// Optional read-only local projection from the joint recorder. No listener,
/// router endpoint, token, shell command or URL is accepted from this file.
enum NetworkCenterClient {
    struct Event: Codable, Equatable, Sendable {
        let at: Double
        let kind: NetworkEventKind
    }
    struct Frame: Codable, Equatable, Sendable {
        let schema: Int
        let at: Double
        var events: [Event] = []
        var player: PlayerReading?
        var samples: [PlayerReading]?
        var nasOK: Int?
        var nasTotal: Int?
        var offsetMS: Double?
        var uncertaintyMS: Double?
        var rxBytes: Int?
        var txBytes: Int?
        var wan: Bool?
        var wanObserved: Bool?
        var wanCode: Int?
        var wanSpace: String?
        var gameRunning: Bool?
        var gameAt: Double?
        var steamConnected: Bool?
        var steamAt: Double?

        func valid(at now: Date) -> Bool {
            let seconds = now.timeIntervalSince1970
            guard schema == 1, (-2...20).contains(seconds - at), events.count <= 48,
                  events.allSatisfy({ (-2...300).contains(at - $0.at) }),
                  player?.valid != false, (0...1_000_000_000_000).contains(txBytes ?? 0),
                  (0...1_000_000_000_000).contains(rxBytes ?? 0),
                  abs(offsetMS ?? 0) < 86_400_000, (0...60_000).contains(uncertaintyMS ?? 0) else { return false }
            guard (gameRunning == nil) == (gameAt == nil),
                  (steamConnected == nil) == (steamAt == nil),
                  gameAt.map({ (-2...21_600).contains(at - $0) }) != false,
                  steamAt.map({ (-2...90).contains(at - $0) }) != false,
                  wanSpace.map({ ["global", "shared", "private", "unspecified", "other"].contains($0) && wanObserved == true }) != false,
                  wanCode.map({ (0...999).contains($0) && wanObserved == true }) != false else { return false }
            if let samples {
                guard samples.count <= 48,
                      samples.allSatisfy({ $0.valid && (0...15).contains(at - $0.at) }),
                      zip(samples, samples.dropFirst()).allSatisfy({ $0.at < $1.at }) else { return false }
            }
            if let nasTotal {
                guard let nasOK, (1...64).contains(nasTotal), (0...nasTotal).contains(nasOK) else { return false }
            } else if nasOK != nil { return false }
            return true
        }
    }

    /// The one opt-in write is a constant, exclusive marker next to a live
    /// projection. It cannot specify the contents, path or credentials.
    static func mark(_ path: String, now: Date = Date()) -> Bool {
        guard read(path, now: now) != nil else { return false }
        let dir = URL(fileURLWithPath: path).deletingLastPathComponent().path
        let parent = open(dir, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard parent >= 0 else { return false }
        defer { close(parent) }
        var s = stat()
        guard fstat(parent, &s) == 0, s.st_uid == getuid(), s.st_mode & 0o077 == 0,
              fstatat(parent, "ready", &s, AT_SYMLINK_NOFOLLOW) == 0,
              s.st_uid == getuid(), s.st_mode & S_IFMT == S_IFREG,
              s.st_mode & 0o077 == 0, s.st_nlink == 1, s.st_size == 8 else { return false }
        let ready = openat(parent, "ready", O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard ready >= 0 else { return false }
        defer { close(ready) }
        var bytes = [UInt8](repeating: 0, count: 8)
        guard fstat(ready, &s) == 0, s.st_mode & S_IFMT == S_IFREG,
              s.st_uid == getuid(), s.st_mode & 0o077 == 0, s.st_nlink == 1, s.st_size == 8,
              Darwin.read(ready, &bytes, 8) == 8, bytes == Array("joint-v2".utf8) else { return false }
        let fd = openat(parent, "mark", O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        return "mark".withCString { write(fd, $0, 4) == 4 }
    }

    static func read(_ path: String, now: Date = Date()) -> Frame? {
        guard path.hasPrefix("/"), path.hasSuffix("/dashboard.json"), !path.utf8.contains(0) else { return nil }
        let dir = URL(fileURLWithPath: path).deletingLastPathComponent().path
        let parent = open(dir, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard parent >= 0 else { return nil }
        defer { close(parent) }
        var s = stat()
        guard fstat(parent, &s) == 0, s.st_uid == getuid(), s.st_mode & 0o077 == 0 else { return nil }
        let fd = openat(parent, "dashboard.json", O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        // Verify the actual descriptor after O_NOFOLLOW. A file URL can
        // also point at a remote mount, even with no URL authority.
        var fs = statfs()
        guard fstatfs(fd, &fs) == 0, fs.f_flags & UInt32(MNT_LOCAL) != 0,
              fstat(fd, &s) == 0, s.st_mode & S_IFMT == S_IFREG,
              s.st_uid == getuid(), s.st_mode & 0o077 == 0, s.st_nlink == 1,
              (1...32_768).contains(s.st_size) else { return nil }
        var data = Data(count: Int(s.st_size))
        let n = data.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
        guard n == s.st_size, let frame = try? JSONDecoder().decode(Frame.self, from: data),
              frame.valid(at: now) else { return nil }
        return frame
    }
}

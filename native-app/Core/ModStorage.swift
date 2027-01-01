import Foundation
import Darwin

/// A single nonrecursive directory. A cache purge must never follow a link,
/// touch an in-progress temporary file, or infer ownership from an extension.
struct ModCacheUsage: Sendable {
    var files: [String: Int] = [:]
    var bytes: Int { files.values.reduce(0, +) }

    static func inspect(_ root: URL, clear: Bool, accepts: (String) -> Bool,
                        owned: (URL, Int) -> Bool) throws -> Self {
        var value = Self()
        guard FileManager.default.fileExists(atPath: root.path) else { return value }
        guard root.isFileURL, root.resolvingSymlinksInPath().standardizedFileURL.path == root.standardizedFileURL.path
        else { throw ModFailure(.unsafe) }
        let fd = open(ModArchive.physical(root), O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW_ANY)
        guard fd >= 0 else { throw ModFailure(.unsafe) }
        defer { close(fd) }
        for name in try FileManager.default.contentsOfDirectory(atPath: root.path) where accepts(name) {
            try Task.checkCancellation()
            var before = stat()
            guard fstatat(fd, name, &before, AT_SYMLINK_NOFOLLOW) == 0, before.st_mode & S_IFMT == S_IFREG,
                  before.st_nlink == 1, before.st_uid == geteuid(), before.st_size > 0,
                  before.st_size <= 256 << 20 else { continue }
            let bytes = Int(before.st_size)
            // Use the same ownership test for the badge and the purge. A
            // hash-shaped filename alone is not evidence of reclaimable data.
            guard owned(root.appending(path: name), bytes) else { continue }
            if clear {
                var now = stat()
                guard fstatat(fd, name, &now, AT_SYMLINK_NOFOLLOW) == 0, now.st_ino == before.st_ino,
                      now.st_dev == before.st_dev, now.st_nlink == 1, now.st_size == before.st_size,
                      now.st_ctimespec.tv_sec == before.st_ctimespec.tv_sec,
                      now.st_ctimespec.tv_nsec == before.st_ctimespec.tv_nsec,
                      unlinkat(fd, name, 0) == 0 else { throw ModFailure(.changed) }
            } else { value.files[name] = bytes }
        }
        return value
    }
}

extension ModGuestService {
    func downloadUsage(clear: Bool) throws -> ModCacheUsage { try downloads.usage(clear: clear) }
}

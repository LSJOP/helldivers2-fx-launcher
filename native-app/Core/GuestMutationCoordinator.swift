import Foundation
import Darwin

/// Cross-channel coordination for a positively identified local raw image. App
/// receipts and credentials remain private to their installation. Only an
/// opaque generation and a lock are shared; no paths or Guest data are stored.
enum GuestMutationCoordinator {
    private static let canonicalIdentity = #"^-?[0-9]{1,20}:[0-9]{1,20}$"#

    private static var sharedRoot: URL {
        if let testRoot = ProcessInfo.processInfo.environment["HD2FX_NATIVE_TEST_ROOT"], !testRoot.isEmpty {
            return URL(fileURLWithPath: testRoot).appendingPathComponent("shared-guest-mutations", isDirectory: true)
        }
        return CoreFS.stableAppSupport().deletingLastPathComponent()
            .appendingPathComponent("Helldivers2FXLauncherSharedGuestMutations", isDirectory: true)
    }

    private static func paths(for identity: String) throws -> (lock: URL, marker: URL) {
        guard identity.range(of: canonicalIdentity, options: .regularExpression) != nil else {
            throw CoreError("GRAPHICS_DISK_UNVERIFIED")
        }
        let name = CoreHash.sha256(Data(("local-guest-file-v1|" + identity).utf8))
        let base = sharedRoot
        return (base.appendingPathComponent(name + ".lock"), base.appendingPathComponent(name + ".generation"))
    }

    private static func isPrivateDirectory(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR &&
            info.st_uid == getuid() && info.st_mode & 0o077 == 0
    }

    static func acquire(forDiskFileIdentity identity: String) throws -> Lease {
        let locations = try paths(for: identity)
        let base = locations.lock.deletingLastPathComponent()
        try CoreFS.ensurePrivateDirectory(base)
        guard isPrivateDirectory(base) else { throw CoreError("UNSAFE_PATH") }
        let fd = open(locations.lock.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw CoreError("UNSAFE_PATH") }
        do {
            guard privateLockIsNamed(fd, at: locations.lock) else { throw CoreError("UNSAFE_PATH") }
            guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw CoreError("BUSY") }
            guard privateLockIsNamed(fd, at: locations.lock) else { throw CoreError("UNSAFE_PATH") }
        } catch {
            close(fd)
            throw error
        }
        return Lease(generationURL: locations.marker, lockURL: locations.lock, descriptor: fd)
    }

    /// Both paths reject an externally writable or multiply-linked inode.
    /// Nonblocking opens let us reject a FIFO without ever waiting for a peer.
    private static func privateLockIsNamed(_ fd: Int32, at url: URL) -> Bool {
        var opened = stat()
        var named = stat()
        return fstat(fd, &opened) == 0 && opened.st_mode & S_IFMT == S_IFREG &&
            opened.st_uid == getuid() && opened.st_nlink == 1 && opened.st_mode & 0o077 == 0 &&
            lstat(url.path, &named) == 0 && named.st_dev == opened.st_dev && named.st_ino == opened.st_ino
    }

    /// Cheap, host-only display read. Never creates a directory, lock file or
    /// generation; an already running writer causes an unavailable result.
    static func currentGeneration(forDiskFileIdentity identity: String) -> String? {
        guard let locations = try? paths(for: identity),
              isPrivateDirectory(locations.lock.deletingLastPathComponent()) else { return nil }
        let fd = open(locations.lock.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard privateLockIsNamed(fd, at: locations.lock),
              flock(fd, LOCK_SH | LOCK_NB) == 0,
              privateLockIsNamed(fd, at: locations.lock) else { return nil }
        defer { flock(fd, LOCK_UN) }
        return try? readGeneration(at: locations.marker)
    }

    private static func readGeneration(at url: URL) throws -> String? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd < 0, errno == ENOENT { return nil }
        guard fd >= 0 else { throw CoreError("UNSAFE_PATH") }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == getuid(), info.st_nlink == 1,
              info.st_mode & 0o077 == 0, info.st_size == 36 else { throw CoreError("UNSAFE_PATH") }
        var buffer = [UInt8](repeating: 0, count: 36)
        guard buffer.withUnsafeMutableBytes({ read(fd, $0.baseAddress, $0.count) }) == 36,
              let raw = String(bytes: buffer, encoding: .ascii),
              let token = UUID(uuidString: raw), token.uuidString == raw else { throw CoreError("UNSAFE_PATH") }
        return raw
    }

    final class Lease {
        private let url: URL
        private let lockURL: URL
        private var descriptor: Int32
        private var marked: String?

        fileprivate init(generationURL: URL, lockURL: URL, descriptor: Int32) {
            self.url = generationURL
            self.lockURL = lockURL
            self.descriptor = descriptor
        }

        func release() {
            guard descriptor >= 0 else { return }
            let fd = descriptor
            descriptor = -1
            flock(fd, LOCK_UN)
            close(fd)
        }

        private func requireCurrentLock() throws {
            guard descriptor >= 0 else { throw CoreError("BUSY") }
            guard GuestMutationCoordinator.privateLockIsNamed(descriptor, at: lockURL) else {
                throw CoreError("UNSAFE_PATH")
            }
        }

        deinit { release() }

        func generation() throws -> String {
            try requireCurrentLock()
            // Missing state starts a fresh generation; deletion or loss must
            // never revive an old history entry that predates a mutation.
            if let token = try GuestMutationCoordinator.readGeneration(at: url) { return token }
            return try writeNewGeneration()
        }

        /// Invalidate earlier successful observations before the first possible
        /// write, including interruption or a failed attempt with unknown effects.
        /// A single logical operation may call this repeatedly without churn.
        @discardableResult
        func markMutation() throws -> String {
            try requireCurrentLock()
            if let marked { return marked }
            _ = try GuestMutationCoordinator.readGeneration(at: url) // Never overwrite corrupt/unsafe coordination data.
            let token = try writeNewGeneration()
            marked = token
            return token
        }

        private func writeNewGeneration() throws -> String {
            let token = UUID().uuidString
            try CoreFS.atomicWrite(Data(token.utf8), to: url)
            let item = try FileHandle(forWritingTo: url)
            defer { try? item.close() }
            try item.synchronize()
            let parent = open(url.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            guard parent >= 0 else { throw CoreError("WRITE_FAILED") }
            defer { close(parent) }
            guard fsync(parent) == 0 else { throw CoreError("WRITE_FAILED") }
            return token
        }
    }
}

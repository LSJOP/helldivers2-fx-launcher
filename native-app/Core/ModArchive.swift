import Foundation
import Darwin
import zlib

/// The caller keeps this object alive for the whole import, including SFTP.
/// No archive member name is ever used as a destination path.
final class ModScratch: Sendable {
    let directory: URL
    init() throws {
        directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("HD2Mod-" + UUID().uuidString, isDirectory: true)
        guard mkdir(directory.path, 0o700) == 0 else { throw ModFailure(.space) }
    }

    func makeFile() throws -> URL {
        let url = directory.appendingPathComponent(UUID().uuidString)
        let fd = open(url.path, O_CREAT | O_EXCL | O_NOFOLLOW | O_WRONLY | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw ModFailure(.space) }
        close(fd)
        return url
    }

    func checkSpace(_ bytes: Int64) throws {
        let values = try FileManager.default.attributesOfFileSystem(forPath: directory.path)
        guard let space = values[.systemFreeSize] as? NSNumber, space.int64Value >= bytes + (8 << 20)
        else { throw ModFailure(.space) }
    }

    deinit { try? FileManager.default.removeItem(at: directory) }
}

struct ModArchive {
    struct File {
        let path: String
        let size: Int
        let stream: (_ consume: (Data) throws -> Void) throws -> Void
    }

    let files: [File]
    let isFolder: Bool
    private(set) var archiveSHA256: String?
    private static let chunk = 128 * 1024
    private static let maximum = 1 << 30

    // Foundation deliberately shortens /private/var to /var on macOS.
    // Expand only these two system aliases, never an input-supplied link.
    static func physical(_ url: URL) -> String {
        let path = url.path
        return path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
    }

    private static let extensions = ["tar.gz", "tar.bz2", "tar.xz", "tgz", "tar", "7z", "rar", "zip"]

    static func containerSuffix(_ path: String) -> String? {
        extensions.first(where: { path.lowercased().hasSuffix("." + $0) })
    }

    static func baseName(_ url: URL) -> String {
        let name = url.lastPathComponent
        guard let suffix = extensions.first(where: { name.lowercased().hasSuffix("." + $0) }) else { return name }
        return String(name.dropLast(suffix.count + 1))
    }

    static func isLoosePatch(_ url: URL) -> Bool {
        url.lastPathComponent.lowercased().wholeMatch(
            of: #/^[a-f0-9]{16}\.patch(?:_?[0-9]{1,4})?(?:\.stream|\.gpu_resources)?$/#) != nil
    }

    /// File selection is explicit. Never open unselected siblings.
    init(loose: [URL]) throws {
        isFolder = false
        let parent = loose.first?.deletingLastPathComponent().path
        var entries: [UpdateArchiveEntry] = [], bytes = 0
        files = try loose.map { url in
            let name = url.lastPathComponent
            guard url.isFileURL, url.deletingLastPathComponent().path == parent,
                  Self.isLoosePatch(url) || name.lowercased() == "manifest.json" else { throw ModFailure(.options) }
            let fd = open(Self.physical(url), O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
            guard fd >= 0 else { throw ModFailure(.unsafe) }
            defer { close(fd) }
            var st = stat()
            guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_nlink == 1 else { throw ModFailure(.unsafe) }
            guard st.st_size <= Self.maximum - bytes else { throw ModFailure(.large) }
            bytes += Int(st.st_size)
            entries.append(.init(path: "Mod/" + name, kind: .file))
            let stamp = st
            return File(path: name, size: Int(stamp.st_size)) { consume in
                try Self.read(url, limit: Int(stamp.st_size), expected: stamp, consume)
            }
        }
        do { try UpdateArchivePathPolicy.validate(entries, expectedRoot: "Mod") }
        catch { throw ModFailure(.unsafe) }
    }

    init(url: URL, scratch: ModScratch, member: File? = nil, fingerprint: Bool = false) throws {
        guard url.isFileURL else { throw ModFailure(.unsafe) }
        // A member is a validated file in an explicitly selected folder.
        // Its name is descriptive only. Never reopen it by a relative path.
        let dir = member == nil ? open(Self.physical(url), O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_DIRECTORY) : -1
        isFolder = dir >= 0
        if dir >= 0 {
            var list: [UpdateArchiveEntry] = [], result: [File] = [], bytes = 0
            try Self.walk(dir, url: url, prefix: "", entries: &list, files: &result, bytes: &bytes)
            do { try UpdateArchivePathPolicy.validate(list, expectedRoot: "Mod") }
            catch { throw ModFailure(.unsafe) }
            files = result
        } else {
            guard let suffix = Self.containerSuffix(url.lastPathComponent)
            else { throw ModFailure(.unsupported) }
            // Freeze untrusted input before mapping to avoid a truncation race.
            let copy = try scratch.makeFile()
            let handle = try FileHandle(forWritingTo: copy)
            if let member {
                guard member.size <= 512 << 20 else { throw ModFailure(.large) }
                try scratch.checkSpace(Int64(member.size))
                try member.stream { try handle.write(contentsOf: $0) }
            } else {
                try Self.read(url, limit: 512 << 20, scratch: scratch) { data in
                    try handle.write(contentsOf: data)
                }
            }
            try handle.close()
            let data = try Data(contentsOf: copy, options: .alwaysMapped)
            try FileManager.default.removeItem(at: copy)
            if fingerprint { archiveSHA256 = CoreHash.sha256(data) }
            if suffix != "zip" {
                files = try ModArchiveReader.unpack(data, suffix: suffix, scratch: scratch)
                return
            }
            let members: [UpdateZIPPreflight.Member]
            do { members = try UpdateZIPPreflight.modMembers(data) }
            catch is CancellationError { throw CancellationError() }
            catch { throw ModFailure(.unsafe) }
            files = try members.compactMap { member in
                try Self.checkPath(member.entry.path)
                guard case .file = member.entry.kind else { return nil }
                return File(path: member.entry.path, size: member.size) { consume in
                    try Self.extract(member, data: data, consume: consume)
                }
            }
        }
    }

    static func checkPath(_ path: String) throws {
        guard path.utf8.count <= 1024, path.split(separator: "/").count <= 12,
              !path.contains(":"), !path.contains("\\"),
              !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl }),
              !path.split(separator: "/").contains(where: { $0.hasSuffix(".") || $0.hasSuffix(" ") })
        else { throw ModFailure(.unsafe) }
    }

    /// Enumerate with directory descriptors. Open each final file separately
    /// with O_NOFOLLOW_ANY and compare it to the original directory entry.
    private static func walk(_ fd: Int32, url: URL, prefix: String, entries: inout [UpdateArchiveEntry],
                             files: inout [File], bytes: inout Int) throws {
        guard let dir = fdopendir(fd) else { close(fd); throw ModFailure(.unsafe) }
        defer { closedir(dir) }
        while true {
            try Task.checkCancellation()
            errno = 0
            guard let value = readdir(dir) else {
                guard errno == 0 else { throw ModFailure(.unsafe) }
                return
            }
            let name = withUnsafeBytes(of: value.pointee.d_name) {
                String(bytes: $0.prefix(Int(value.pointee.d_namlen)), encoding: .utf8)
            }
            guard let name else { throw ModFailure(.unsafe) }
            if name == "." || name == ".." { continue }
            let path = prefix + name
            try checkPath(path)
            guard entries.count < 2048 else { throw ModFailure(.large) }
            var st = stat()
            guard fstatat(fd, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else { throw ModFailure(.unsafe) }
            let file = url.appendingPathComponent(name)
            if st.st_mode & S_IFMT == S_IFDIR {
                entries.append(.init(path: "Mod/" + path, kind: .directory))
                let child = openat(fd, name, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
                guard child >= 0 else { throw ModFailure(.unsafe) }
                try walk(child, url: file, prefix: path + "/", entries: &entries, files: &files, bytes: &bytes)
            } else {
                guard st.st_mode & S_IFMT == S_IFREG, st.st_nlink == 1 else { throw ModFailure(.unsafe) }
                guard st.st_size <= maximum - bytes else { throw ModFailure(.large) }
                bytes += Int(st.st_size)
                entries.append(.init(path: "Mod/" + path, kind: .file))
                let stamp = st
                files.append(File(path: path, size: Int(st.st_size)) { consume in
                    try read(file, limit: Int(stamp.st_size), expected: stamp, consume)
                })
            }
        }
    }

    static func read(_ url: URL, limit: Int, expected: stat? = nil, scratch: ModScratch? = nil,
                     _ consume: (Data) throws -> Void) throws {
        let fd = open(Self.physical(url), O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw ModFailure(.unsafe) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_nlink == 1 else { throw ModFailure(.unsafe) }
        if let expected {
            guard expected.st_dev == st.st_dev, expected.st_ino == st.st_ino,
                  expected.st_size == st.st_size else { throw ModFailure(.changed) }
        }
        guard st.st_size <= limit else { throw ModFailure(.large) }
        try scratch?.checkSpace(st.st_size)
        var count = 0
        while let data = try handle.read(upToCount: chunk), !data.isEmpty {
            try Task.checkCancellation()
            count += data.count
            guard count <= st.st_size else { throw ModFailure(.changed) }
            try consume(data)
        }
        var after = stat()
        guard count == st.st_size, fstat(fd, &after) == 0, after.st_nlink == 1, after.st_size == st.st_size,
              after.st_ctimespec.tv_sec == st.st_ctimespec.tv_sec,
              after.st_ctimespec.tv_nsec == st.st_ctimespec.tv_nsec else { throw ModFailure(.changed) }
    }

    private static func extract(_ member: UpdateZIPPreflight.Member, data: Data,
                                consume: (Data) throws -> Void) throws {
        var count = 0, checksum = uLong(0)
        func accept(_ block: Data) throws {
            try Task.checkCancellation()
            count += block.count
            guard count <= member.size else { throw ModFailure(.large) }
            checksum = block.withUnsafeBytes { crc32(checksum, $0.bindMemory(to: UInt8.self).baseAddress, uInt(block.count)) }
            try consume(block)
        }
        let end = member.offset + member.compressed
        if member.method == 0 {
            guard member.size == member.compressed else { throw ModFailure(.invalid) }
            for pos in stride(from: member.offset, to: end, by: chunk) {
                try accept(data.subdata(in: pos..<min(pos + chunk, end)))
            }
        } else {
            var z = z_stream()
            guard inflateInit2_(&z, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
            else { throw ModFailure(.invalid) }
            defer { inflateEnd(&z) }
            try data.withUnsafeBytes { input in
                guard let base = input.bindMemory(to: UInt8.self).baseAddress else { throw ModFailure(.invalid) }
                z.next_in = UnsafeMutablePointer(mutating: base.advanced(by: member.offset))
                z.avail_in = uInt(member.compressed)
                var output = Data(count: chunk)
                while true {
                    let status = output.withUnsafeMutableBytes { buffer -> Int32 in
                        z.next_out = buffer.bindMemory(to: UInt8.self).baseAddress
                        z.avail_out = uInt(chunk)
                        return inflate(&z, Z_NO_FLUSH)
                    }
                    guard status == Z_OK || status == Z_STREAM_END else { throw ModFailure(.invalid) }
                    let size = chunk - Int(z.avail_out)
                    if size > 0 { try accept(output.prefix(size)) }
                    if status == Z_STREAM_END { break }
                    guard size > 0 else { throw ModFailure(.invalid) }
                }
                guard z.avail_in == 0 else { throw ModFailure(.invalid) }
            }
        }
        guard count == member.size, checksum == member.checksum else { throw ModFailure(.invalid) }
    }
}

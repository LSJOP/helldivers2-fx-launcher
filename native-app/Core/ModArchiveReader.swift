import Darwin
import Foundation

/// macOS supplies libarchive without a Swift module. Load only the system
/// image, register the requested decoder and refuse external filter helpers.
/// Never invoke archive_write_disk, a shell or the package's own programs.
enum ModArchiveReader {
    private typealias Handle = OpaquePointer
    private typealias Call = @convention(c) (Handle) -> Int32
    private typealias Name = @convention(c) (Handle) -> UnsafePointer<CChar>?

    static func unpack(_ data: Data, suffix: String, scratch: ModScratch) throws -> [ModArchive.File] {
        guard !data.isEmpty, let library = dlopen("/usr/lib/libarchive.2.dylib", RTLD_LOCAL | RTLD_NOW)
        else { throw ModFailure(.unsupported) }
        defer { dlclose(library) }
        func symbol<T>(_ name: String, _ type: T.Type) throws -> T {
            guard let address = dlsym(library, "archive_" + name) else { throw ModFailure(.unsupported) }
            return unsafeBitCast(address, to: type)
        }

        let create = try symbol("read_new", (@convention(c) () -> Handle?).self)
        let dispose = try symbol("read_free", Call.self)
        let close = try symbol("read_close", Call.self)
        let open = try symbol("read_open_memory", (@convention(c) (Handle, UnsafeRawPointer, Int) -> Int32).self)
        let next = try symbol("read_next_header", (@convention(c) (Handle, UnsafeMutablePointer<Handle?>) -> Int32).self)
        let read = try symbol("read_data", (@convention(c) (Handle, UnsafeMutableRawPointer, Int) -> Int).self)
        let filters = try symbol("filter_count", Call.self)
        let kind = try symbol("entry_filetype", (@convention(c) (Handle) -> mode_t).self)
        let size = try symbol("entry_size", (@convention(c) (Handle) -> Int64).self)
        let known = try symbol("entry_size_is_set", Call.self)
        let links = try symbol("entry_nlink", (@convention(c) (Handle) -> UInt32).self)
        let path = try symbol("entry_pathname_utf8", Name.self)
        let symbolic = try symbol("entry_symlink", Name.self)
        let hard = try symbol("entry_hardlink", Name.self)
        let encrypted = try symbol("entry_is_encrypted", Call.self)
        let sparse = try symbol("entry_sparse_count", Call.self)
        let format: String, filter: String
        switch suffix {
        case "7z":
            guard data.starts(with: [0x37, 0x7a, 0xbc, 0xaf, 0x27, 0x1c]) else { throw ModFailure(.invalid) }
            format = "7zip"
            filter = "none"
        case "rar":
            guard data.starts(with: [0x52, 0x61, 0x72, 0x21, 0x1a, 0x07]), data.count >= 8,
                  data[6] == 0 || (data[6] == 1 && data[7] == 0) else { throw ModFailure(.invalid) }
            format = data[6] == 0 ? "rar" : "rar5"
            filter = "none"
        case "tar": (format, filter) = ("tar", "none")
        case "tgz", "tar.gz": (format, filter) = ("tar", "gzip")
        case "tar.bz2": (format, filter) = ("tar", "bzip2")
        case "tar.xz": (format, filter) = ("tar", "xz")
        default: throw ModFailure(.unsupported)
        }
        let registerFormat = try symbol("read_support_format_" + format, Call.self)
        let registerFilter = try symbol("read_support_filter_" + filter, Call.self)
        return try data.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress, let archive = create() else { throw ModFailure(.invalid) }
            defer { _ = dispose(archive) }
            // ARCHIVE_WARN may indicate a fallback to an external command.
            guard registerFormat(archive) == 0, registerFilter(archive) == 0 else { throw ModFailure(.unsupported) }
            guard open(archive, base, bytes.count) == 0, filters(archive) == (filter == "none" ? 1 : 2)
            else { throw ModFailure(.invalid) }
            let limit = min(1 << 30, max(1 << 20, bytes.count * 200))
            var entries: [UpdateArchiveEntry] = [], files: [ModArchive.File] = []
            var buffer = Data(count: 128 << 10), total = 0, count = 0
            while true {
                try Task.checkCancellation()
                var pointer: Handle?
                let status = next(archive, &pointer)
                if status == 1 { break } // ARCHIVE_EOF
                guard status == 0, let item = pointer else { throw ModFailure(.invalid) }
                count += 1
                guard count <= 2048 else { throw ModFailure(.large) }
                let directory = kind(item) == S_IFDIR
                guard directory || kind(item) == S_IFREG, hard(item) == nil, symbolic(item) == nil,
                      directory || links(item) <= 1, encrypted(item) == 0, sparse(item) == 0, known(item) != 0,
                      let raw = path(item), var name = String(validatingUTF8: raw) else { throw ModFailure(.unsafe) }
                let length = size(item)
                guard length >= 0, !directory || length == 0 else { throw ModFailure(.invalid) }
                guard length <= limit - total else { throw ModFailure(.large) }
                total += Int(length)
                if directory && (name == "./" || name == ".") { continue }
                if name.hasPrefix("./") { name.removeFirst(2) }
                if directory && name.last == "/" { name.removeLast() }
                try ModArchive.checkPath(name)
                entries.append(.init(path: "Mod/" + name, kind: directory ? .directory : .file))
                if directory { continue }
                try scratch.checkSpace(length)
                let file = try scratch.makeFile()
                let output = try FileHandle(forWritingTo: file)
                var written = 0
                while true {
                    try Task.checkCancellation()
                    let n = buffer.withUnsafeMutableBytes { read(archive, $0.baseAddress!, $0.count) }
                    guard n >= 0, n <= Int(length) - written else { throw ModFailure(.invalid) }
                    if n == 0 { break }
                    try output.write(contentsOf: buffer.prefix(n))
                    written += n
                }
                try output.close()
                guard written == length else { throw ModFailure(.invalid) }
                files.append(.init(path: name, size: written) { consume in
                    try ModArchive.read(file, limit: Int(length), consume)
                })
            }
            guard close(archive) == 0 else { throw ModFailure(.invalid) }
            do { try UpdateArchivePathPolicy.validate(entries, expectedRoot: "Mod") }
            catch { throw ModFailure(.unsafe) }
            return files
        }
    }
}

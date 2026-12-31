import Foundation

/// Validate both ZIP directory and local names before any installer can extract it.
enum UpdateZIPPreflight {
    static let maximumArchiveBytes: Int64 = 2_147_483_648
    @discardableResult
    static func validate(_ archive: URL, expectedRoot: String = "HD2FXNative.app") throws -> Int {
        let metadata = try archive.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard metadata.isRegularFile == true, metadata.isSymbolicLink == false,
              let size = metadata.fileSize, (22...maximumArchiveBytes).contains(Int64(size)) else {
            throw NativeUpdateFailure.integrity
        }
        let data = try Data(contentsOf: archive, options: .mappedIfSafe)
        let members = try directory(data, updateArchive: archive)
        try UpdateArchivePathPolicy.validate(members.map(\.entry), expectedRoot: expectedRoot)
        return members.reduce(0) { $0 + $1.size }
    }

    struct Member {
        let entry: UpdateArchiveEntry
        let method, offset, compressed, size: Int
        let checksum: UInt32
    }

    /// Mod input has no trusted root or allowable links. Its caller consumes
    /// only the checked byte ranges and never passes names to an extractor.
    static func modMembers(_ data: Data) throws -> [Member] {
        let members = try directory(data, updateArchive: nil)
        try UpdateArchivePathPolicy.validate(members.map {
            UpdateArchiveEntry(path: "Mod/" + $0.entry.path, kind: $0.entry.kind)
        }, expectedRoot: "Mod")
        return members
    }

    private static func directory(_ data: Data, updateArchive archive: URL?) throws -> [Member] {
        func reject() throws -> Never { throw NativeUpdateFailure.integrity }
        func integer(_ offset: Int, _ size: Int) throws -> Int {
            guard offset >= 0, offset <= data.count - size else { try reject() }
            return (0..<size).reduce(0) { $0 | Int(data[offset + $1]) << (8 * $1) }
        }
        guard data.count >= 22, Int64(data.count) <= maximumArchiveBytes else { try reject() }
        var end: Int?
        for offset in stride(from: data.count - 22, through: max(0, data.count - 65557), by: -1) {
            if try integer(offset, 4) == 0x06054b50,
               try offset + 22 + integer(offset + 20, 2) == data.count {
                end = offset
                break
            }
        }
        guard let end, try integer(end + 4, 2) == 0, try integer(end + 6, 2) == 0 else { try reject() }
        let count = try integer(end + 10, 2)
        if archive == nil, count > 2048 { try reject() }
        let directorySize = try integer(end + 12, 4)
        let directoryOffset = try integer(end + 16, 4)
        guard count > 0, count < 20000, try integer(end + 8, 2) == count,
              directoryOffset + directorySize == end else { try reject() }
        var cursor = directoryOffset
        var expanded = 0
        var entries: [Member] = []
        var ranges: [Range<Int>] = []
        for _ in 0..<count {
            try Task.checkCancellation()
            guard try integer(cursor, 4) == 0x02014b50 else { try reject() }
            let flags = try integer(cursor + 8, 2)
            let method = try integer(cursor + 10, 2)
            let compressed = try integer(cursor + 20, 4)
            let uncompressed = try integer(cursor + 24, 4)
            let nameLength = try integer(cursor + 28, 2)
            let extraLength = try integer(cursor + 30, 2)
            let commentLength = try integer(cursor + 32, 2)
            let mode = try integer(cursor + 38, 4) >> 16
            let local = try integer(cursor + 42, 4)
            let next = cursor + 46 + nameLength + extraLength + commentLength
            guard flags & ~0x0808 == 0, [0, 8].contains(method), nameLength > 0,
                  next <= end, Int64(compressed) <= maximumArchiveBytes, uncompressed < 2_147_483_648 else { try reject() }
            let nameBytes = data[(cursor + 46)..<(cursor + 46 + nameLength)]
            guard let name = String(data: nameBytes, encoding: .utf8),
                  !name.contains("*"), !name.contains("?"), !name.contains("[") else { try reject() }
            guard try integer(local, 4) == 0x04034b50,
                  try integer(local + 6, 2) == flags, try integer(local + 8, 2) == method,
                  try integer(local + 26, 2) == nameLength else { try reject() }
            if flags & 8 == 0 {
                guard try integer(local + 14, 4) == integer(cursor + 16, 4),
                      try integer(local + 18, 4) == compressed,
                      try integer(local + 22, 4) == uncompressed else { try reject() }
            }
            let localExtra = try integer(local + 28, 2)
            let payload = local + 30 + nameLength + localExtra
            guard local + 30 + nameLength <= directoryOffset,
                  data[(local + 30)..<(local + 30 + nameLength)] == nameBytes,
                  payload + compressed <= directoryOffset else { try reject() }
            if archive == nil {
                // No encryption, Unix links, reparse records, special files, ZIP64
                // or recursive directory expansion. Reject abnormal ratios early.
                guard name.utf8.count <= 1024, (try integer(cursor + 38, 4)) & 0x400 == 0,
                      uncompressed <= max(1 << 20, compressed * 200),
                      expanded + uncompressed <= 1 << 30 else { try reject() }
                for (start, length) in [(cursor + 46 + nameLength, extraLength), (local + 30 + nameLength, localExtra)] {
                    var index = start
                    while index < start + length {
                        guard index + 4 <= start + length,
                              [0x5455, 0x7875, 0x000a, 0x7075].contains(try integer(index, 2)) else { try reject() }
                        index += 4 + (try integer(index + 2, 2))
                    }
                    guard index == start + length else { try reject() }
                }
            }
            let range = local..<(payload + compressed)
            ranges.append(range)
            guard uncompressed <= 2_147_483_648 - expanded else { try reject() }
            expanded += uncompressed
            let kind: UpdateArchiveEntry.Kind
            switch mode & 0xf000 {
            case 0xa000:
                guard let archive, !name.hasSuffix("/"), uncompressed > 0, uncompressed <= 4096 else { try reject() }
                let process = Process()
                let output = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
                process.arguments = ["-p", archive.path, name]
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                try process.run()
                let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: watchdog)
                defer { watchdog.cancel() }
                var destination = Data()
                while destination.count <= 4096 {
                    let chunk = try output.fileHandleForReading.read(upToCount: 4097 - destination.count) ?? Data()
                    if chunk.isEmpty { break }
                    destination.append(chunk)
                }
                if destination.count > 4096 { process.terminate() }
                process.waitUntilExit()
                guard process.terminationStatus == 0, destination.count == uncompressed,
                      let target = String(data: destination, encoding: .utf8) else { try reject() }
                kind = .symbolicLink(target)
            case 0x4000: kind = .directory
            case 0, 0x8000: kind = name.hasSuffix("/") ? .directory : .file
            default: try reject()
            }
            if archive == nil, case .directory = kind {
                guard name.hasSuffix("/"), uncompressed == 0 else { try reject() }
            }
            let entry = UpdateArchiveEntry(path: name.hasSuffix("/") ? String(name.dropLast()) : name, kind: kind)
            entries.append(Member(entry: entry, method: method, offset: payload, compressed: compressed,
                                  size: uncompressed, checksum: UInt32(try integer(cursor + 16, 4))))
            cursor = next
        }
        guard cursor == end else { try reject() }
        let ordered = ranges.sorted { $0.lowerBound < $1.lowerBound }
        for (previous, next) in zip(ordered, ordered.dropFirst()) {
            guard previous.upperBound <= next.lowerBound else { try reject() }
        }
        return entries
    }
}

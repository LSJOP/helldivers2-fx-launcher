import Darwin
import Foundation

/// Local projection of FX v1.10.1's store and WMTR log. Neither source proves
/// which FX instance owns an observation; callers must independently bind the
/// unique running target, selected image and bridge/exit interval.
enum FXGamePerformance {
    static let appID = 553850
    static let maximumStoreBytes = 2 * 1024 * 1024
    static let maximumWindowBytes = 2 * 1024 * 1024

    enum Renderer: String, Codable { case dxmt, vulkan }
    enum ReadError: Error { case unreadable, unexpectedFile, discontinuity, oversize }

    struct FPS: Codable {
        let average, median, low1, hitchesPerMinute: Double?
        private enum CodingKeys: String, CodingKey {
            case average = "avg", median = "p50", low1, hitchesPerMinute = "hitches_per_min"
        }
    }

    struct Memory: Codable {
        let steamScopeAnonMiB, guestUsedMiB, fxWorkerFootprintMiB: Int?
        private enum CodingKeys: String, CodingKey {
            case steamScopeAnonMiB = "game_mib", guestUsedMiB = "guest_mib", fxWorkerFootprintMiB = "host_mib"
        }
    }

    struct Session: Encodable {
        let ended: Date
        let renderer: Renderer
        // The FX report lacks the WMTR-vs-scanout discriminator. Its exit
        // reason is likewise not proof of normal exit; do not export it as one.
        let fps: FPS?
        let peakMemory: Memory?
        let runSeconds, playSeconds, firstWindowSeconds: Int?
        let focusedSurface, protonVersion: String?
    }

    struct Window: Encodable, Equatable {
        let seconds: Int
        let average, median, low1: Double
        let hitchesOver50ms, longFrames150To2000ms, longestMs: Int
    }

    struct LongFrame: Encodable, Equatable {
        let ended: Date
        /// FX rounds milliseconds for this log. Its true input range is 150 < ms < 2000.
        let durationMs: Int
        let roundedOverOneSecond: Bool
        /// The logged full duration may include time before the slice; it is not clipped.
        let approximateStartBeforeSlice: Bool
        /// FX's throttling count may include events outside the requested slice.
        let omittedSincePreviousLog: Int
    }

    struct LogBookmark {
        fileprivate let device: dev_t
        fileprivate let inode: ino_t
        fileprivate let offset: off_t
        fileprivate let trailingBytes: Data
    }

    private struct Store: Decodable {
        let games: [Game]
        struct Game: Decodable { let appid: Int; let sessions: [Entry] }
        struct Entry: Decodable { let ended: Date; let report: Report }
        struct Report: Decodable {
            let v, appid: Int
            let gfx: String?
            let launched: Bool
            let fps: FPS?
            let mem: Memory?
            let run_s, play_s, first_window_s: Double?
            let res, proton: String?
        }
    }

    static func storeURL(in home: URL) -> URL {
        home.appendingPathComponent("Library/Application Support/es.fxgam.steamac/game-stats.json")
    }

    static func logURL(in home: URL) -> URL {
        home.appendingPathComponent("Library/Logs/es.fxgam.steamac/steamac-vm.log")
    }

    static func localSession(_ file: URL, ended: ClosedRange<Date>, renderer: Renderer) throws -> Session? {
        try readRegular(file) { fd, info in
            guard info.st_size >= 0, info.st_size <= maximumStoreBytes else { throw ReadError.oversize }
            let bytes = try read(fd, from: 0, count: Int(info.st_size))
            return session(in: bytes, ended: ended, renderer: renderer)
        }
    }

    /// A timestamp corroboration, not disk identity. Never guess a latest row.
    static func session(in data: Data, ended: ClosedRange<Date>, renderer: Renderer) -> Session? {
        guard data.count <= maximumStoreBytes, ended.upperBound.timeIntervalSince(ended.lowerBound) <= 30 else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let store = try? decoder.decode(Store.self, from: data) else { return nil }
        let games = store.games.filter { $0.appid == appID }
        guard games.count == 1, let game = games.first else { return nil }
        let entries = game.sessions.filter { ended.contains($0.ended) }
        guard entries.count == 1, let entry = entries.first, entry.report.v == 2,
              entry.report.appid == appID, entry.report.launched, entry.report.gfx == renderer.rawValue else { return nil }
        let row = entry.report
        let fps = row.fps.flatMap { value -> FPS? in
            let fields = [value.average, value.median, value.low1, value.hitchesPerMinute]
            return fields.compactMap { $0 }.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 100_000 } ? value : nil
        }
        let mem = row.mem.flatMap { value -> Memory? in
            let fields = [value.steamScopeAnonMiB, value.guestUsedMiB, value.fxWorkerFootprintMiB]
            return fields.compactMap { $0 }.allSatisfy { (0...4_194_304).contains($0) } ? value : nil
        }
        return Session(ended: entry.ended, renderer: renderer, fps: fps, peakMemory: mem,
                       runSeconds: saneDuration(row.run_s), playSeconds: saneDuration(row.play_s),
                       firstWindowSeconds: saneDuration(row.first_window_s), focusedSurface: safeSurface(row.res),
                       protonVersion: row.proton.flatMap { v in
                           v.range(of: #"^[A-Za-z0-9][A-Za-z0-9+._-]{0,63}$"#, options: .regularExpression) != nil ? v : nil
                       })
    }

    private static func saneDuration(_ value: Double?) -> Int? {
        guard let value, value.isFinite, (0...31_536_000).contains(value) else { return nil }
        return Int(value.rounded(.towardZero))
    }

    private static func safeSurface(_ text: String?) -> String? {
        guard let text, text.count <= 11 else { return nil }
        let parts = text.split(separator: "x", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ n in
            n.utf8.allSatisfy { (48...57).contains($0) } && Int(n).map { (1...32768).contains($0) } == true
        }) else { return nil }
        return text
    }

    /// WMTR emits anonymous 30-second aggregates. Caller marks a stable,
    /// independently verified bridge interval, then reads once. Always discard
    /// the first ended window (it can overlap the pre-bridge period).
    static func completeBridgeWindows(_ data: Data) -> [Window] {
        guard data.count <= maximumWindowBytes else { return [] }
        let pattern = #"^\[steamac-vm\] game frames: (30) s ([0-9]+\.[0-9]+) FPS avg, p50 ([0-9]+\.[0-9]+), 1% low ([0-9]+\.[0-9]+), hitches>50ms ([0-9]+), long>150ms ([0-9]+), longest ([0-9]+) ms$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var rows: [Window] = []
        var lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
        lines.removeLast() // The final split component is empty or not a complete line.
        for line in lines {
            if isLifecycleBoundary(line) { return [] }
            guard line.hasPrefix("[steamac-vm] game frames: "), !line.hasPrefix(longFramePrefix) else { continue }
            let full = String(line)
            let ns = full as NSString
            guard let match = regex.firstMatch(in: full, range: NSRange(location: 0, length: ns.length)),
                  let seconds = Int(ns.substring(with: match.range(at: 1))),
                  let avg = Double(ns.substring(with: match.range(at: 2))),
                  let med = Double(ns.substring(with: match.range(at: 3))),
                  let low = Double(ns.substring(with: match.range(at: 4))),
                  let hitches = Int(ns.substring(with: match.range(at: 5))),
                  let long = Int(ns.substring(with: match.range(at: 6))),
                  let longest = Int(ns.substring(with: match.range(at: 7))),
                  [avg,med,low].allSatisfy({ (0.1...10_000).contains($0) }) else { return [] }
            // FX's histogram ignores intervals >1000 ms. Its separate long-frame
            // counter includes intervals below 2000 ms, so long can exceed hitches.
            rows.append(Window(seconds: seconds, average: avg, median: med, low1: low,
                               hitchesOver50ms: hitches, longFrames150To2000ms: long, longestMs: longest))
        }
        return Array(rows.dropFirst())
    }

    private static let longFramePrefix = "[steamac-vm] game frames: long frame "

    private static func isLifecycleBoundary(_ line: Substring) -> Bool {
        (line.hasPrefix("---- ") && line.contains("FX Steam Launcher started"))
            || line.hasPrefix("[steamac-vm] booting ") || line.hasPrefix("[steamac-vm] game stats: ")
    }

    /// Project only complete, sampled FX long-frame lines whose logged wall-clock
    /// ending is in the requested slice. This is not an exhaustive trace, a
    /// measure of clipped latency, or evidence of render-thread root cause.
    /// Caller supplies the unchanged local UTC offset used by the FX worker,
    /// with whole-date UTC bounds and already verified FX/game/log provenance.
    static func transitionLongFrames(_ data: Data, within range: ClosedRange<Date>,
                                     fixedUTCOffsetSeconds: Int) -> [LongFrame]? {
        let lower = range.lowerBound.timeIntervalSince1970
        let upper = range.upperBound.timeIntervalSince1970
        guard data.count <= maximumWindowBytes, (86_400...100_000_000_000).contains(lower),
              (0...180).contains(upper - lower), (-50_400...50_400).contains(fixedUTCOffsetSeconds),
              fixedUTCOffsetSeconds.isMultiple(of: 60) else { return nil }
        let pattern = #"^\[steamac-vm\] game frames: long frame ([0-9]{3,4}) ms ending at ([0-9]{2}):([0-9]{2}):([0-9]{2})\.([0-9]{3})(?: \(([0-9]{1,9}) more since the last one logged\))?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let zone = Int64(fixedUTCOffsetSeconds) * 1_000
        let dayMs: Int64 = 86_400_000
        let firstLocalDayUTC = ((Int64((lower * 1_000).rounded(.down)) + zone) / dayMs) * dayMs - zone
        var rows: [LongFrame] = []
        var lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
        lines.removeLast()
        for line in lines {
            if isLifecycleBoundary(line) { return nil }
            guard line.hasPrefix(longFramePrefix) else { continue }
            let text = String(line) as NSString
            guard let match = regex.firstMatch(in: text as String, range: NSRange(location: 0, length: text.length)) else {
                return nil
            }
            func number(_ group: Int) -> Int? {
                let r = match.range(at: group)
                return r.location == NSNotFound ? nil : Int(text.substring(with: r))
            }
            guard let ms = number(1), (150...2_000).contains(ms),
                  let hour = number(2), (0...23).contains(hour), let minute = number(3), (0...59).contains(minute),
                  let second = number(4), (0...59).contains(second), let frac = number(5) else { return nil }
            let localMs = Int64((hour * 3_600 + minute * 60 + second) * 1_000 + frac)
            let candidate = firstLocalDayUTC + localMs
            // The slice is much shorter than a day: only one occurrence of this
            // clock time can be in it, including across local midnight.
            var ended = Date(timeIntervalSince1970: Double(candidate) / 1_000)
            if ended < range.lowerBound {
                ended = Date(timeIntervalSince1970: Double(candidate + dayMs) / 1_000)
            }
            guard range.contains(ended) else { continue }
            if let prior = rows.last, ended < prior.ended { return nil }
            rows.append(LongFrame(ended: ended, durationMs: ms, roundedOverOneSecond: ms > 1_000,
                                  approximateStartBeforeSlice: ended.addingTimeInterval(-Double(ms) / 1_000) < range.lowerBound,
                                  omittedSincePreviousLog: number(6) ?? 0))
        }
        return rows
    }

    static func captureLog(_ url: URL) throws -> LogBookmark {
        try readRegular(url) { fd, info in
            let size = info.st_size
            guard size > 0 else { throw ReadError.discontinuity }
            let count = Int(min(size, 128))
            let trailing = try read(fd, from: size - off_t(count), count: count)
            guard trailing.last == 10 else { throw ReadError.discontinuity }
            return LogBookmark(device: info.st_dev, inode: info.st_ino, offset: size, trailingBytes: trailing)
        }
    }

    static func logAppend(_ url: URL, since marker: LogBookmark) throws -> Data {
        try readRegular(url) { fd, info in
            guard info.st_dev == marker.device, info.st_ino == marker.inode,
                  info.st_size >= marker.offset,
                  try read(fd, from: marker.offset - off_t(marker.trailingBytes.count),
                           count: marker.trailingBytes.count) == marker.trailingBytes else { throw ReadError.discontinuity }
            let count = info.st_size - marker.offset
            guard count <= maximumWindowBytes else { throw ReadError.oversize }
            return try read(fd, from: marker.offset, count: Int(count))
        }
    }

    private static func readRegular<T>(_ url: URL, body: (Int32, stat) throws -> T) throws -> T {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW)
        guard fd >= 0 else { throw ReadError.unreadable }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(),
              (info.st_mode & S_IFMT) == S_IFREG else { throw ReadError.unexpectedFile }
        return try body(fd, info)
    }

    private static func read(_ fd: Int32, from offset: off_t, count: Int) throws -> Data {
        guard count > 0 else { return Data() }
        var data = Data(count: count)
        try data.withUnsafeMutableBytes { raw in
            guard let address = raw.baseAddress else { throw ReadError.unreadable }
            var readBytes = 0
            while readBytes < count {
                let next = pread(fd, address.advanced(by: readBytes), count - readBytes, offset + off_t(readBytes))
                if next < 0 && errno == EINTR { continue }
                guard next > 0 else { throw ReadError.discontinuity }
                readBytes += next
            }
        }
        return data
    }
}

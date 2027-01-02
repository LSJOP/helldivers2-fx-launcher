import Darwin
import Foundation

struct Observation: Sendable {
    var failure = false
    var started = false, focused = false, ended = false
    var game: Int?, screen: Int?, fg: Bool?, eventTime: TimeInterval?
    var average: Double?, low: Double?, windowTime: TimeInterval?
    var dimensions: String?
    var layerTime: TimeInterval?
    var windowIndex = 0
    var onEvents = 0, offEvents = 0
    var longCount = 0, maxMS: Double?
    var generation = 0
    mutating func ingest(_ s: String, at time: TimeInterval?) {
        guard s.hasPrefix("[steamac-vm] ") else { return }
        if s.contains(" FX Steam Launcher started (pid ") {
            ended = true
            focused = false
            return
        }
        let focus = "[steamac-vm] input: guest focus "
        if s.hasPrefix(focus) {
            let next = s == focus + "game(553850)"
            if next != focused {
                generation += 1
                eventTime = nil
                windowTime = nil
                layerTime = nil
                game = nil
                screen = nil
                fg = nil
            }
            focused = next
        }
        let prefix = "[steamac-vm] game stats: 553850 "
        if s.hasPrefix(prefix + "started") {
            if ended || started {
                ended = true
                focused = false
                return
            }
            let focus = focused
            self = Self()
            focused = focus
            started = true
        } else if s.hasPrefix(prefix + "ended") {
            ended = true
            focused = false
        }
        guard started, focused, !ended, let time else { return }
        if s.hasPrefix("[steamac-vm] display pacing: perf sample;"), s.contains(" game-visible=true "),
            let r = s.firstMatch(
                of: /game-layers=\[ObjectIdentifier\(0x[0-9a-f]+\) (\d+x\d+) hidden=false [^\]]*\];/)
        {
            dimensions = String(r.1)
            layerTime = time
        } else if let r = s.wholeMatch(
            of:
                /\[steamac-vm\] frame generation: (on|off[^\n]*?), game (\d+) FPS, screen (\d+) FPS, limit (\d+) FPS/
        ),
            let a = Int(r.2), let b = Int(r.3), a <= 2000, b <= 2000
        {
            failure = r.1.contains("failed") || r.1.contains("not supported")
            game = a
            screen = b
            fg = r.1 == "on"
            eventTime = time
            if fg == true { onEvents += 1 } else { offEvents += 1 }
        } else if let r = s.wholeMatch(
            of:
                /\[steamac-vm\] game frames: 30 s ([0-9.]+) FPS avg, p50 [0-9.]+, 1% low ([0-9.]+), hitches>50ms (\d+), long>150ms (\d+), longest ([0-9.]+) ms/
        ),
            let avg = Double(r.1), let one = Double(r.2), avg > 0, one > 0
        {
            average = avg
            low = one
            windowTime = time
            windowIndex += 1
            longCount = Int(r.4) ?? 0
            maxMS = Double(r.5)
        }
    }
}

// Read only this dispatch range. Initial bytes can establish lifecycle,
// but they must not be converted to real-time telemetry.
actor FXLog {
    let path: String
    private var state = Observation()
    private var file: FileHandle?
    private var offset: UInt64 = 0
    private var part = Data()
    private var readClock: TimeInterval?
    private let binding: LogBinding
    init(_ path: String, binding: LogBinding) {
        self.path = path
        self.binding = binding
    }
    func close() {
        try? file?.close()
        file = nil
        part = Data()
    }
    func read() throws -> Observation {
        var st = stat()
        guard lstat(path, &st) == 0, st.st_uid == getuid(), st.st_mode & S_IFMT == S_IFREG, st.st_nlink == 1,
            st.st_size >= Int64(max(offset, binding.offset)),
            st.st_ino == binding.inode, st.st_dev == binding.device
        else { throw CocoaError(.fileReadUnknown) }
        let initial = file == nil
        if initial {
            let fd = open(path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
            file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var fdStat = stat()
            guard fstat(fd, &fdStat) == 0, fdStat.st_ino == st.st_ino, fdStat.st_dev == st.st_dev else {
                throw CocoaError(.fileReadUnknown)
            }
            offset = binding.offset
            try file?.seek(toOffset: offset)
        }
        guard let file else { throw CocoaError(.fileReadUnknown) }
        let now = ProcessInfo.processInfo.systemUptime
        let gap = now - (readClock ?? now) > 2.5
        readClock = now
        let pending = Int(st.st_size) - Int(offset)
        guard pending <= 8 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
        if pending > 0, let data = try file.read(upToCount: pending) {
            offset += UInt64(data.count)
            part.append(data)
            var cursor = part.startIndex
            while let nl = part[cursor...].firstIndex(of: 10) {
                let row = part[cursor..<nl]
                cursor = part.index(after: nl)
                if row.first == 91 && row.count < 8192 {
                    if initial && !row.starts(with: "[steamac-vm] game stats: ".utf8)
                        && !row.starts(with: "[steamac-vm] input: guest focus ".utf8)
                        && !row.starts(with: "[steamac-vm] FX Steam Launcher started".utf8)
                    {
                        continue
                    }
                    let text = String(decoding: row, as: UTF8.self).trimmingCharacters(in: .newlines)
                    state.ingest(text, at: initial || gap ? nil : now)
                }
            }
            part = Data(part[cursor...])
            if part.count > 65536 { part.removeAll() }
        }
        return state
    }
}

import Combine
import CryptoKit
import Darwin
import Foundation

/// Local projection of FX's store and WMTR log. Neither source proves
/// which FX instance owns an observation; callers must independently bind the
/// unique running target, selected image and bridge/exit interval.
enum FXGamePerformance {
    static let appID = 553850
    static let maximumStoreBytes = 2 * 1024 * 1024
    static let maximumWindowBytes = 2 * 1024 * 1024

    enum Renderer: String, Codable, Sendable { case dxmt, vulkan }
    enum ReadError: Error { case unreadable, unexpectedFile, discontinuity, oversize }

    /// Beta release gate. The request never grants runtime authority. Component
    /// admission requires a separately accepted, game-bound Host provider.
    enum FrameGeneration {
        static let preferenceKey = "NativeBetaMetalFXFrameGenerationRequested"
        static let compatibleVersion = "0.3.3-beta.2"
        static let bundledVersion = FXFGComponent.bundledVersion

        // Reuse the game observer. An inactive launcher only needs this check
        // when its status card is visible beside the game.
        static func shouldRefreshStatus(visible: Bool, active: Bool, dashboard: Bool, detail: String?) -> Bool {
            visible && (active || (dashboard && detail == "frameRate"))
        }

        static func quality(defaults: UserDefaults, isBeta: Bool) -> Bool {
            isBeta && defaults.object(forKey: FXFGComponent.qualityKey) as? Bool == true
        }

        static func setQuality(_ quality: Bool, defaults: UserDefaults, isBeta: Bool) {
            guard isBeta else { return }
            defaults.set(quality, forKey: FXFGComponent.qualityKey)
        }

        static func requested(defaults: UserDefaults, isBeta: Bool) -> Bool {
            isBeta && defaults.object(forKey: preferenceKey) as? Bool == true
        }

        static func setRequested(_ requested: Bool, defaults: UserDefaults, isBeta: Bool) {
            guard isBeta else { return }
            defaults.set(requested, forKey: preferenceKey)
        }

        // Remember only the worker for the current game. This routes intent when
        // the launcher takes focus. It never qualifies a window or presentation.
        struct ControlSession {
            private var worker: String?

            mutating func observe(_ current: String?, established: Bool) {
                if worker != current { worker = nil }
                if established { worker = current }
            }

            func canRequest(_ current: String?, playing: Bool) -> Bool {
                playing && worker != nil && current == worker
            }
        }

        enum Route { case live, verifyOnLaunch, switchOnLaunch }

        // A selected tool, an existing game process or an idle lease alone cannot
        // authorize a live switch. Core revalidates the worker on every command.
        static func route(protonFX: Bool, dxmt: Bool, compatible: Bool, admitted: Bool) -> Route {
            guard protonFX, dxmt, compatible else { return .switchOnLaunch }
            return admitted ? .live : .verifyOnLaunch
        }

        enum State: String {
            case off, unconfirmed, configuring, nextLaunch, enabled, waitingForComponent, waitingForGame, running, fallback, unsupported
            case checking, deploying, switching, initializing, incompatibleOff
            case hostFailed, prefixFailed, componentFailed, sessionFailed

            var failed: Bool {
                switch self {
                case .hostFailed, .prefixFailed, .componentFailed, .sessionFailed: true
                default: false
                }
            }
            var localizationKey: String {
                switch self {
                case .checking: "ui.fxfg.state.checking"
                case .deploying: "ui.fxfg.state.deploying"
                case .switching: "ui.fxfg.state.switching"
                case .initializing: "ui.fxfg.state.initializing"
                case .incompatibleOff: "ui.fxfg.state.incompatibleOff"
                case .hostFailed: "ui.fxfg.state.hostFailed"
                case .prefixFailed: "ui.fxfg.state.prefixFailed"
                case .componentFailed: "ui.fxfg.state.componentFailed"
                case .sessionFailed: "ui.fxfg.state.sessionFailed"
                case .configuring: "ui.fxfg.state.configuring"
                case .nextLaunch: "ui.fxfg.state.nextLaunch"
                case .enabled: "ui.fxfg.state.enabled"
                case .off: "ui.fxfg.state.off"
                case .unconfirmed: "ui.fxfg.state.unconfirmed"
                case .waitingForComponent: "ui.fxfg.state.waitingForComponent"
                case .waitingForGame: "ui.fxfg.state.waitingForGame"
                case .running: "ui.fxfg.state.running"
                case .fallback: "ui.fxfg.state.fallback"
                case .unsupported: "ui.fxfg.state.unsupported"
                }
            }
        }

        // Only phases validated by the Core enum reach this projection. A
        // completed dispatch still needs a current, game-bound status reply.
        static func activation(_ phase: String) -> State {
            switch phase {
            case "preparing_components": .deploying
            case "initializing_host", "ticket_ready", "guest_armed": .initializing
            case "monitor_started": .waitingForGame
            case "host_status", "host_lease", "host_observation", "host_topology", "current_worker": .hostFailed
            case "guest_pair", "bundled_dispatcher", "host_library", "host_compatibility", "host_pair": .componentFailed
            case "prefix_dependency": .prefixFailed
            default: .sessionFailed
            }
        }

        // Never promote a command acknowledgement or an old cumulative counter
        // to a presentation. All these facts must come from one fresh reply.
        static func generation(active: Bool, requested: Bool, supported: Bool, admitted: Bool,
                               presented: Bool, qualityMatches: Bool, version: String?) -> State {
            guard version == bundledVersion else { return .componentFailed }
            guard supported else { return .unsupported }
            guard admitted, requested, active, presented, qualityMatches else { return .waitingForGame }
            return .running
        }

        static func launchState(stage: String?, activation: State?) -> State {
            switch stage {
            case "PreparingEnvironment", "InstallingComponents", "DownloadingProtonFX": .deploying
            case "SwitchingEnvironment", "PreparingDXMT", "UpdatingDX11Configuration", "RestartingFX": .switching
            case "LaunchingGame" where activation == .deploying: .initializing
            default: activation ?? (stage == "LaunchingGame" ? .initializing : .checking)
            }
        }

        /// An issued ticket may still be waiting for presentation in the current
        /// session. Only consult the selected tool when there is no live answer.
        static func requestedState(runtime: State?, verifiedVersion: String?, activation: State?,
                                   pending: Bool, needsLaunch: @autoclosure () -> Bool) -> State {
            if runtime == .running {
                return state(requested: true, acceptedRuntime: runtime, verifiedVersion: verifiedVersion)
            }
            if let runtime, runtime.failed || runtime == .fallback || runtime == .unsupported { return runtime }
            if pending { return .nextLaunch }
            if let activation { return activation }
            if runtime == .off || runtime == .nextLaunch || needsLaunch() { return .nextLaunch }
            return state(requested: true, acceptedRuntime: runtime, verifiedVersion: verifiedVersion)
        }

        /// Keep even a verified prior runtime state separate from the current request.
        static func state(requested: Bool, acceptedRuntime: State?, verifiedVersion: String? = nil) -> State {
            guard requested else { return .off }
            guard verifiedVersion == bundledVersion,
                  let acceptedRuntime, acceptedRuntime != .off else { return .waitingForComponent }
            return acceptedRuntime
        }

        /// A future provider must first bind and validate the same completed game
        /// session and actual display evidence. Do not merge from a live/aggregate stream.
        struct CompletedDisplayRates: Equatable, Sendable {
            let sessionRecordID: String
            let minimum, maximum, original, generated, final: Double?

            func matches(_ record: Record?) -> Bool {
                guard let record, sessionRecordID == record.id else { return false }
                let rates = [minimum, maximum, original, generated, final].compactMap { $0 }
                guard rates.allSatisfy({ (0...100_000).contains($0) }) else { return false }
                if let minimum, let maximum, minimum > maximum { return false }
                return true
            }
        }
    }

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

    struct Attempt: Sendable {
        let fxPath, fxVersion, diskIdentity, supervisor, guestBoot: String
        let renderer: Renderer
        let tool: String?
        let started: Date
        fileprivate let device: dev_t
        fileprivate let inode: ino_t
        fileprivate let offset: off_t
        private var observedProcess: String?
        fileprivate private(set) var rendererConflict = false
        fileprivate var rendererConfirmed: Bool { observedProcess != nil && !rendererConflict }

        init?(fxPath: String, fxVersion: String, diskIdentity: String, supervisor: String,
              guestBoot: String, renderer: String, tool: String?, started: Double,
              logDevice: String, logInode: String, logOffset: String) {
            guard fxPath.hasPrefix("/"), safeVersion(fxVersion) != nil,
                  !diskIdentity.isEmpty, !supervisor.isEmpty, UUID(uuidString: guestBoot) != nil,
                  let renderer = Renderer(rawValue: renderer),
                  (86_400...100_000_000_000).contains(started),
                  let device = dev_t(logDevice), let inode = ino_t(logInode), inode > 0,
                  let offset = off_t(logOffset), offset > 0 else { return nil }
            self.fxPath = fxPath
            self.fxVersion = fxVersion
            self.diskIdentity = diskIdentity
            self.supervisor = supervisor
            self.guestBoot = guestBoot.lowercased()
            self.renderer = renderer
            self.tool = safeVersion(tool)
            self.started = Date(timeIntervalSince1970: started)
            self.device = device
            self.inode = inode
            self.offset = offset
        }

        func matches(fxPath: String?, diskIdentity: String?, supervisor: String?, guestBoot: String?) -> Bool {
            self.fxPath == fxPath && self.diskIdentity == diskIdentity && self.supervisor == supervisor
                && guestBoot?.lowercased() == self.guestBoot
        }

        /// The existing dashboard probe reports mapped modules for boot:pid:start.
        /// A launch preference, a VM driver or a process name alone is insufficient.
        mutating func observeRenderer(dxmt: String?, vkd3d: String?, live: [String]) {
            guard fxVersion == "1.14.0", !rendererConflict else { return }
            let metal = dxmt.flatMap { live.contains($0) ? $0 : nil }
            let vulkan = vkd3d.flatMap { live.contains($0) ? $0 : nil }
            guard let process = metal ?? vulkan else { return }
            let fields = process.split(separator: ":", omittingEmptySubsequences: false)
            guard fields.count == 3, fields[0].lowercased() == guestBoot,
                  let pid = Int32(fields[1]), pid > 0, let start = UInt64(fields[2]), start > 0 else { return }
            guard (metal == nil) != (vulkan == nil), renderer == (metal == nil ? .vulkan : .dxmt),
                  observedProcess == nil || observedProcess == process else {
                rendererConflict = true
                return
            }
            observedProcess = process
        }
    }

    /// Only display fields are persisted. The raw upstream session, host and
    /// installation identifiers never enter the launcher preference domain.
    /// FX 1.14 reports settled state changes, not a continuous series. It
    /// resets silently on manual disable. Preserve only the last attributed
    /// event; never use it as a switch, a session mean, or a generated count.
    struct OfficialSample: Codable, Equatable, Sendable {
        let enabled: Bool
        let game, screen, limit: Int

        var valid: Bool {
            [game, screen, limit].allSatisfy { (0...10_000).contains($0) }
                && (!enabled || (game > 0 && screen > 0 && limit > 0))
        }

        static let prefix = "[steamac-vm] frame generation: "
        static func parse(_ line: Substring) -> Self? {
            guard line.utf8.count <= 180, line.hasPrefix(prefix) else { return nil }
            let parts = String(line.dropFirst(prefix.count)).components(separatedBy: ", ")
            guard parts.count >= 4 else { return nil }
            let state = parts.dropLast(3).joined(separator: ", ")
            switch state {
            case "on", "off, the game is too fast", "off, the game is too slow",
                 "off, picture format not supported", "off, MetalFX failed", "off in VR": break
            default: return nil
            }
            func rate(_ item: String, _ name: String) -> Int? {
                guard item.hasPrefix(name), item.hasSuffix(" FPS") else { return nil }
                let digits = item.dropFirst(name.count).dropLast(4)
                guard let value = Int(digits), String(value) == digits else { return nil }
                return value
            }
            guard let game = rate(parts[parts.count - 3], "game "),
                  let screen = rate(parts[parts.count - 2], "screen "),
                  let limit = rate(parts[parts.count - 1], "limit ") else { return nil }
            let sample = Self(enabled: state == "on", game: game, screen: screen, limit: limit)
            return sample.valid ? sample : nil
        }
    }

    struct Record: Codable, Equatable, Sendable, Identifiable {
        let id: String
        let ended: Date
        let renderer: Renderer
        let average: Double
        let median, low1: Double?
        let runSeconds: Int?
        let focusedSurface, protonVersion: String?
        /// Sum over complete, attributed WMTR windows. Never a session total.
        let longFrameCount, longFrameWindowSeconds: Int?
        /// Measured by the same complete WMTR windows, not the whole session.
        /// Optional to preserve records persisted before these fields were shown.
        let hitchCountOver50ms, longestFrameMs: Int?
        var generation: OfficialSample? = nil

        func encoded() -> Data? { try? JSONEncoder().encode(self) }

        static func restore(from data: Data?) -> Record? {
            guard let data, data.count <= 4_096,
                  let record = try? JSONDecoder().decode(Record.self, from: data),
                  record.id.range(of: #"^[a-f0-9]{16}$"#, options: .regularExpression) != nil,
                  (86_400...100_000_000_000).contains(record.ended.timeIntervalSince1970),
                  (0.1...100_000).contains(record.average),
                  [record.median, record.low1].compactMap({ $0 }).allSatisfy({ (0.1...100_000).contains($0) }),
                  record.runSeconds.map({ (0...31_536_000).contains($0) }) != false,
                  record.generation?.valid != false,
                  record.focusedSurface == safeSurface(record.focusedSurface),
                  record.protonVersion == safeVersion(record.protonVersion) else { return nil }
            switch (record.longFrameCount, record.longFrameWindowSeconds) {
            case (nil, nil): break
            case let (count?, seconds?) where record.renderer == .dxmt && count >= 0 && seconds >= 30
                && (record.runSeconds.map { seconds <= $0 } ?? false): break
            default: return nil
            }
            switch (record.hitchCountOver50ms, record.longestFrameMs) {
            case (nil, nil): break
            case let (count?, longest?) where record.renderer == .dxmt
                && (record.longFrameWindowSeconds.map { (0...10_000 * ($0 / 30)).contains(count) } ?? false)
                && (record.runSeconds.map { (1...max(1, $0 * 1_000)).contains(longest) } ?? false): break
            default: return nil
            }
            return record
        }
    }

    private struct Store: Decodable {
        let games: [Game]
        struct Game: Decodable { let appid: Int; let sessions: [Entry] }
        struct Entry: Decodable { let ended: Date; let report: Report }
        struct Report: Decodable {
            struct VM: Decodable { let wmtr: Bool? }
            let v, appid: Int
            let gfx: String?
            let vm: VM?
            let sid, launcher, end: String?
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
        session(in: try readStore(file), ended: ended, renderer: renderer)
    }

    /// A timestamp corroboration, not disk identity. Never guess a latest row.
    static func session(in data: Data, ended: ClosedRange<Date>, renderer: Renderer) -> Session? {
        entry(in: data, ended: ended, renderer: renderer).map { projection($0, renderer: renderer) }
    }

    private static func readStore(_ file: URL) throws -> Data {
        try readRegular(file) { fd, info in
            guard info.st_size >= 0, info.st_size <= maximumStoreBytes else { throw ReadError.oversize }
            return try read(fd, from: 0, count: Int(info.st_size))
        }
    }

    private static func entry(in data: Data, ended: ClosedRange<Date>, renderer: Renderer,
                              rendererConfirmed: Bool = false) -> Store.Entry? {
        guard data.count <= maximumStoreBytes, ended.upperBound.timeIntervalSince(ended.lowerBound) <= 30 else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let store = try? decoder.decode(Store.self, from: data) else { return nil }
        let games = store.games.filter { $0.appid == appID }
        guard games.count == 1, let game = games.first else { return nil }
        let entries = game.sessions.filter { ended.contains($0.ended) }
        guard entries.count == 1, let entry = entries.first, entry.report.v == 2,
              entry.report.appid == appID, entry.report.launched else { return nil }
        // A focus-first FX 1.14 session can omit game-gfx entirely. Require
        // independent, session-bound Guest evidence plus the matching host mode.
        if let gfx = entry.report.gfx {
            guard gfx == renderer.rawValue else { return nil }
        } else {
            guard rendererConfirmed, entry.report.launcher == "1.14.0",
                  entry.report.vm?.wmtr == (renderer == .dxmt) else { return nil }
        }
        return entry
    }

    private static func projection(_ entry: Store.Entry, renderer: Renderer) -> Session {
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
                       protonVersion: safeVersion(row.proton))
    }

    private static func safeVersion(_ text: String?) -> String? {
        guard let text,
              text.range(of: #"^[A-Za-z0-9][A-Za-z0-9+._-]{0,63}$"#, options: .regularExpression) != nil else { return nil }
        return text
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

    /// Called once the launcher has positively observed this launch finish,
    /// or the verified FX host has exited after playing it. A host log end
    /// and the newly ended store row must corroborate each other.
    static func completedRecord(for attempt: Attempt, ended: ClosedRange<Date>, home: URL) throws -> Record? {
        let log = try readRegular(logURL(in: home)) { fd, info in
            guard info.st_dev == attempt.device, info.st_ino == attempt.inode,
                  info.st_size >= attempt.offset else { throw ReadError.discontinuity }
            let count = info.st_size - attempt.offset
            guard count <= maximumWindowBytes else { throw ReadError.oversize }
            return try read(fd, from: attempt.offset - 1, count: Int(count) + 1)
        }
        guard !attempt.rendererConflict, let completed = completedLog(log),
              let entry = entry(in: try readStore(storeURL(in: home)), ended: ended, renderer: attempt.renderer,
                                rendererConfirmed: attempt.rendererConfirmed),
              entry.report.launcher == attempt.fxVersion,
              entry.report.end == completed.reason, entry.report.run_s == Double(completed.run),
              entry.report.play_s == Double(completed.play),
              let rawID = entry.report.sid, let sessionID = UUID(uuidString: rawID),
              entry.ended.timeIntervalSince(attempt.started) >= Double(completed.run) - 2
        else { return nil }
        let session = projection(entry, renderer: attempt.renderer)
        guard let average = session.fps?.average, average >= 0.1,
              abs(average - completed.average) <= 0.051,
              let low = session.fps?.low1, abs(low - completed.low1) <= 0.051 else { return nil }

        let windows = attempt.renderer == .dxmt ? completed.windows : []
        let sampledSeconds = windows.reduce(0) { $0 + $1.seconds }
        let boundedWindows = sampledSeconds > 0 && sampledSeconds <= completed.run
        let longest = windows.map(\.longestMs).max()
        let validHitchStats = boundedWindows && (longest.map { (1...completed.run * 1_000).contains($0) } ?? false)
        let id = SHA256.hash(data: Data(sessionID.uuidString.utf8)).prefix(8)
            .map { String(format: "%02x", $0) }.joined()
        return Record(id: id, ended: session.ended, renderer: session.renderer, average: average,
                      median: session.fps?.median.flatMap { $0 >= 0.1 ? $0 : nil },
                      low1: low >= 0.1 ? low : nil, runSeconds: session.runSeconds,
                      focusedSurface: session.focusedSurface, protonVersion: session.protonVersion,
                      longFrameCount: boundedWindows ? windows.reduce(0) { $0 + $1.longFrames150To2000ms } : nil,
                      longFrameWindowSeconds: boundedWindows ? sampledSeconds : nil,
                      hitchCountOver50ms: validHitchStats ? windows.reduce(0) { $0 + $1.hitchesOver50ms } : nil,
                      longestFrameMs: validHitchStats ? longest : nil,
                      generation: attempt.fxVersion == "1.14.0" ? completed.generation : nil)
    }

    private struct CompletedLog {
        let reason: String
        let run, play: Int
        let average, low1: Double
        let windows: [Window]
        let generation: OfficialSample?
    }

    private static func completedLog(_ data: Data) -> CompletedLog? {
        let prefix = "[steamac-vm] game stats: "
        let opening = prefix + String(appID) + " started"
        let ending = #"^\[steamac-vm\] game stats: 553850 ended \((exit|shutdown|session)\): ran ([0-9]{1,8}) s, played ([0-9]{1,8}) s, window yes, ([0-9]{1,6}\.[0-9]) FPS avg, 1% low ([0-9]{1,6}\.[0-9])(?:, host peak [0-9]{1,8} MiB)?$"#
        guard let regex = try? NSRegularExpression(pattern: ending) else { return nil }
        // The first byte is just before the dispatch bookmark. Skip its line,
        // and never accept a line the FX process is still writing.
        var lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count >= 3 else { return nil }
        lines.removeFirst()
        lines.removeLast()
        var started = false
        var samples = Data()
        var focused = false
        var generation: OfficialSample?
        var match: CompletedLog?
        for line in lines {
            if (line.hasPrefix("---- ") || line.hasPrefix("[steamac-vm] ---- ")) && line.contains("FX Steam Launcher started")
                || line.hasPrefix("[steamac-vm] booting ") {
                // A new FX may boot before a delayed read. Its report belongs
                // elsewhere, so refuse the whole ambiguous observation.
                return nil
            }
            if line.hasPrefix(prefix) {
                // GameStatsStore shares this prefix with lifecycle events.
                // Only known post-exit bookkeeping may follow the unique end.
                if match != nil {
                    let message = line.dropFirst(prefix.count)
                    switch message {
                    case "asking whether to share", "the user chose to share", "the user chose not to share",
                         "sharing on", "sharing off": continue
                    default:
                        if message.count <= 64,
                           message.range(of: #"^session [A-Fa-f0-9]{8} of 553850 sent$"#, options: .regularExpression) != nil {
                            continue
                        }
                        return nil
                    }
                }
                if line == opening || line == opening + " (first focus)" {
                    guard !started else { return nil }
                    started = true
                    continue
                }
                let text = String(line) as NSString
                guard started, let matchResult = regex.firstMatch(in: text as String, range: NSRange(location: 0, length: text.length)),
                      let run = Int(text.substring(with: matchResult.range(at: 2))), (1...31_536_000).contains(run),
                      let play = Int(text.substring(with: matchResult.range(at: 3))), play <= run + 1,
                      let average = Double(text.substring(with: matchResult.range(at: 4))),
                      let low = Double(text.substring(with: matchResult.range(at: 5))) else { return nil }
                match = CompletedLog(reason: text.substring(with: matchResult.range(at: 1)),
                                     run: run, play: play, average: average, low1: low,
                                     windows: completeBridgeWindows(samples), generation: generation)
            } else if match == nil, line.hasPrefix("[steamac-vm] input: guest focus ") {
                focused = line == "[steamac-vm] input: guest focus game(553850)"
            } else if started, match == nil, focused, line.hasPrefix(OfficialSample.prefix) {
                generation = OfficialSample.parse(line)
            } else if started, match == nil, line.hasPrefix("[steamac-vm] game frames: ") {
                samples.append(contentsOf: line.utf8)
                samples.append(10)
            }
        }
        return match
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
                  let hitches = Int(ns.substring(with: match.range(at: 5))), (0...10_000).contains(hitches),
                  let long = Int(ns.substring(with: match.range(at: 6))), (0...200).contains(long),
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
              info.st_nlink == 1, (info.st_mode & S_IFMT) == S_IFREG else { throw ReadError.unexpectedFile }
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

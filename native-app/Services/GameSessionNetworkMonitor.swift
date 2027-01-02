import Foundation

enum NetworkEventKind: String, Codable, Sendable {
    case offline, online, route, mapping, service, manual, rxStopped, rebuild, fxInvalid, targets, steam, wan, session
    var isInterruption: Bool { self == .offline }
    var isAnomaly: Bool { self != .online && self != .route && self != .mapping }
}

struct NetworkIncident: Identifiable, Equatable, Codable, Sendable {
    let at: Date
    let kind: NetworkEventKind
    var id: String { kind.rawValue + "-" + String(at.timeIntervalSince1970) }
}

struct NetworkIncidentRecorder {
    private(set) var events: [NetworkIncident] = []

    @discardableResult
    mutating func mark(_ kind: NetworkEventKind, at time: Date = Date()) -> Bool {
        guard !events.contains(where: { $0.kind == kind && abs($0.at.timeIntervalSince(time)) < 0.01 }) else { return false }
        events.append(.init(at: time, kind: kind))
        if events.count > 256 { events.removeFirst() }
        return true
    }
}

/// Optional, explicitly labelled, anonymous samples from ONE player stream.
/// A new stream ID (including migration) starts a new aggregate. No byte
/// counter, STUN response or player count may synthesize loss or latency.
struct PlayerReading: Codable, Equatable, Sendable {
    enum Origin: String, Codable, Sendable { case hud, gameExport }
    enum Role: String, Codable, Sendable { case host, client }
    var at: Double
    var origin: Origin
    var stream: Int
    var role: Role?
    var teammates: Int?
    var rtt: Double?
    var jitter: Double?
    var lost: Int?
    var sent: Int?
    var time: Date { Date(timeIntervalSince1970: at) }

    var valid: Bool {
        guard role != nil || teammates != nil || rtt != nil || jitter != nil || lost != nil,
              (0...65535).contains(stream), (0...3).contains(teammates ?? 0),
              (0...60_000).contains(jitter ?? 0), rtt.map({ $0 > 0 && $0 <= 60_000 }) != false,
              [lost != nil, sent != nil].allSatisfy({ $0 == (lost != nil) }) else { return false }
        if let lost, let sent, !(1...10_000_000).contains(sent) || lost < 0 || lost > sent { return false }
        return at.isFinite
    }
}

struct NetworkSession: Codable, Equatable, Identifiable {
    let start: Date
    var end: Date?
    var id: Date { start }
    private(set) var events: [NetworkIncident] = []
    private(set) var samples: [NetworkPoint] = []
    private(set) var source: PlayerReading.Origin?
    private(set) var stream: Int?
    private(set) var last: PlayerReading?
    private(set) var mean: Double?
    private(set) var maximum: Double?
    private(set) var p95: Double?
    private(set) var loss: Double?
    private(set) var jitter: Double?
    private(set) var count = 0
    private(set) var interruptions = 0
    private(set) var anomalies = 0
    private var sent: Int64 = 0
    private var lost: Int64 = 0
    private var jitterCount = 0
    private var times: [Double] = []
    private var chartStride: Int?
    var duration: TimeInterval? { end.map { max(0, $0.timeIntervalSince(start)) } }

    init(start: Date) { self.start = start }

    mutating func append(_ incident: NetworkIncident) {
        guard incident.at.timeIntervalSince1970 >= start.timeIntervalSince1970, !events.contains(incident) else { return }
        if incident.kind.isInterruption { interruptions += 1 }
        if incident.kind.isAnomaly { anomalies += 1 }
        events.append(incident)
        if events.count > 256 { events.removeFirst() }
    }

    mutating func add(_ value: PlayerReading, now: Date) {
        // Compare epoch values directly. A Date -> Unix -> Date round trip can
        // otherwise put a same-tick sample a fraction of a microsecond ahead.
        guard end == nil, value.valid, value.at >= start.timeIntervalSince1970,
              (0...15).contains(now.timeIntervalSince1970 - value.at),
              last.map({ value.at > $0.at }) != false else { return }
        if source != value.origin || stream != value.stream {
            mean = nil
            maximum = nil
            p95 = nil
            loss = nil
            jitter = nil
            count = 0
            sent = 0
            lost = 0
            jitterCount = 0
            times.removeAll()
            samples.removeAll()
            chartStride = nil
        }
        last = value
        source = value.origin
        stream = value.stream
        if let rtt = value.rtt {
            count += 1
            mean = (mean ?? 0) + (rtt - (mean ?? 0)) / Double(count)
            maximum = max(maximum ?? 0, rtt)
            if times.count < 28_800 { times.append(rtt) }
            // Decimate the whole stream uniformly. Keep the first, the latest
            // and a real discontinuity bit for each display interval. The
            // stride doubles only when the retained grid becomes full.
            let step = chartStride ?? 1
            var gap = samples.last.map { value.time.timeIntervalSince($0.at) > 15 } ?? false
            if count > 1 && (count - 2) % step != 0 {
                let tail = samples.removeLast()
                gap = gap || tail.beginsAfterGap == true
            }
            samples.append(.init(at: value.time, ms: rtt, beginsAfterGap: gap))
            if samples.count > 600 {
                let old = samples
                samples = stride(from: 0, to: old.count, by: 2).map { i in
                    var point = old[i]
                    if i > 0, old[i - 1].beginsAfterGap == true { point.beginsAfterGap = true }
                    return point
                }
                chartStride = step * 2
            }
        }
        if let ms = value.jitter {
            jitterCount += 1
            jitter = (jitter ?? 0) + (ms - (jitter ?? 0)) / Double(jitterCount)
        }
        if let n = value.sent, let errors = value.lost {
            sent += Int64(n)
            lost += Int64(errors)
            loss = 100 * Double(lost) / Double(sent)
        }
    }

    mutating func finish(at date: Date) {
        end = max(start, date)
        if count == times.count && count >= 20 {
            p95 = times.sorted()[Int(ceil(Double(count) * 0.95)) - 1]
        }
        times = []
    }

    func liveReading(at date: Date) -> PlayerReading? {
        guard let last, (0...15).contains(date.timeIntervalSince1970 - last.at), end == nil else { return nil }
        return last
    }
}

struct NetworkHistoryStore {
    private(set) var sessions: [NetworkSession] = []
    static let key = "DashboardNetwork.SessionSummary.v1"

    mutating func load(_ defaults: UserDefaults) {
        guard let data = defaults.data(forKey: Self.key), data.count <= 1_048_576,
              let decoded = try? JSONDecoder().decode([NetworkSession].self, from: data) else { return }
        var seen = Set<Date>()
        sessions = Array(decoded.filter { item in
            guard let end = item.end, (0...4_102_444_800).contains(item.start.timeIntervalSince1970),
                  (0...604_800).contains(end.timeIntervalSince(item.start)),
                  item.last?.valid != false, item.count >= 0, item.interruptions >= 0, item.anomalies >= 0,
                  (0...100).contains(item.loss ?? 0), item.events.count <= 256, item.samples.count <= 600,
                  item.samples.count <= item.count,
                  [item.mean, item.maximum, item.p95, item.jitter].compactMap({ $0 }).allSatisfy({ (0...60_000).contains($0) }),
                  // Projection timestamps are Unix seconds. Compare at the same
                  // precision used by add() at both edges of the stored session.
                  item.samples.allSatisfy({
                      $0.at.timeIntervalSince1970 >= item.start.timeIntervalSince1970 &&
                      $0.at.timeIntervalSince1970 <= end.timeIntervalSince1970 &&
                      (0...60_000).contains($0.ms ?? 0)
                  }),
                  zip(item.samples, item.samples.dropFirst()).allSatisfy({ $0.at < $1.at }),
                  item.events.allSatisfy({ (0...4_102_444_800).contains($0.at.timeIntervalSince1970) })
            else { return false }
            return seen.insert(item.start).inserted
        }.prefix(8))
    }

    mutating func save(_ session: NetworkSession, to defaults: UserDefaults?) {
        guard session.end != nil else { return }
        sessions.insert(session, at: 0)
        if sessions.count > 8 { sessions.removeLast() }
        if let defaults, let data = try? JSONEncoder().encode(sessions), data.count <= 1_048_576 {
            defaults.set(data, forKey: Self.key)
        }
    }
}

struct GameSessionNetworkMonitor {
    private(set) var live: NetworkSession?
    private(set) var history = NetworkHistoryStore()
    private(set) var recorder = NetworkIncidentRecorder()
    private(set) var selected: Date?
    var viewing: NetworkSession? { live ?? history.sessions.first { $0.id == selected } }

    mutating func load(_ defaults: UserDefaults) {
        history.load(defaults)
        if live == nil { selected = history.sessions.first?.id }
    }

    mutating func loseObservation() {
        live = nil
        selected = nil
    }

    mutating func select(_ date: Date?) {
        if live == nil { selected = date }
    }

    @discardableResult
    mutating func observe(running: Bool?, at date: Date = Date(), defaults: UserDefaults?) -> Bool {
        if running == true && live == nil {
            live = NetworkSession(start: date)
            selected = nil
            return true
        }
        if running == false, var finished = live {
            finished.finish(at: date)
            history.save(finished, to: defaults)
            live = nil
            selected = finished.id
            return true
        }
        return false
    }

    mutating func mark(_ kind: NetworkEventKind, at date: Date = Date()) {
        let entry = NetworkIncident(at: date, kind: kind)
        if recorder.mark(kind, at: date) { live?.append(entry) }
    }

    mutating func accept(_ feed: NetworkCenterClient.Frame, at now: Date) {
        for event in feed.events {
            let time = Date(timeIntervalSince1970: event.at)
            if feed.gameRunning == false, let end = feed.gameAt, event.at > end, live != nil { continue }
            // Both monitors can report the same transition or manual flag.
            if [.offline, .online, .route, .mapping, .manual].contains(event.kind),
               recorder.events.contains(where: { $0.kind == event.kind && abs(time.timeIntervalSince($0.at)) < 1 }) {
                continue
            }
            mark(event.kind, at: time)
        }
        // The writer may publish several discrete HUD observations between
        // reads. Preserve order, but never count the same observation twice.
        for reading in (feed.samples ?? []) + [feed.player].compactMap({ $0 }) {
            if feed.gameRunning == false, let end = feed.gameAt, reading.at > end { continue }
            live?.add(reading, now: now)
        }
    }
}

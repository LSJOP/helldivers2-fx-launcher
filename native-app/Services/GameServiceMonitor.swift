#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Foundation
import Network

/// Connect time includes name resolution and transport setup. It is never
/// reported as player RTT. TLS uses the system trust evaluation, no API calls.
struct GameServiceSample: Equatable, Sendable, Identifiable {
    let id: String
    let result: PathResult
    var at = Date()
    var connectMS: Double?
    var dnsMS: Double?
    var tcpMS: Double?
    var tlsMS: Double?
    var proxy: Bool?
    var http: Int?
    var successful: Bool { result == .passed }
}

struct NetworkPoint: Equatable, Codable, Sendable {
    let at: Date
    let ms: Double?
    // The display may retain only every Nth reading. Preserve real sample gaps.
    var beginsAfterGap: Bool? = nil
}

struct GameServiceMonitor {
    private(set) var readings: [String: GameServiceSample] = [:]
    private(set) var trend: [NetworkPoint] = []
    private var failures: [String: Int] = [:]
    private var unresolved = Set<String>()
    private var attempts: [String: ContinuousClock.Instant] = [:]
    var refreshing = false
    var staleAt: Date?
    var backend: GameServiceSample? { readings["hdapi"] }
    var steam: GameServiceSample? { readings["steam"] }
    var repeatedFailure: Bool {
        backend?.successful == false && (failures["hdapi"] ?? 0) >= 2
    }

    mutating func invalidate() {
        let last = backend?.at ?? staleAt
        self = Self()
        staleAt = last
    }

    /// Attempt time, not completion time, is the limiter. Failed background
    /// probes back off. A manual deep check can add candidates once per minute.
    mutating func reserve(profile: GameServiceCatalog?, detail: Bool, deep: Bool, manual: Bool,
                          now: ContinuousClock.Instant = .now) -> [GameServiceCatalog.Service] {
        guard !refreshing, let profile else { return [] }
        var out: [GameServiceCatalog.Service] = []
        for item in profile.items where item.allowProbe {
            let core = ["hdapi", "steam"].contains(item.id)
            guard core || deep else { continue }
            let wait: Int
            if manual { wait = core ? 30 : 60 }
            else if item.id == "hdapi" { wait = detail ? 60 : 120 }
            else { wait = 300 }
            let retry = manual ? 1 : (1 << min(failures[item.id] ?? 0, 3))
            if let last = attempts[item.id], now < last + .seconds(min(900, wait * retry)) { continue }
            attempts[item.id] = now
            unresolved.insert(item.id)
            out.append(item)
        }
        refreshing = !out.isEmpty
        return out
    }

    mutating func cancel() {
        for id in unresolved where readings[id] == nil { attempts[id] = nil }
        unresolved.removeAll()
        refreshing = false
    }

    mutating func record(_ value: GameServiceSample) {
        guard value.result != .unverified, (readings[value.id]?.at ?? .distantPast) <= value.at else { return }
        unresolved.remove(value.id)
        readings[value.id] = value
        failures[value.id] = value.successful ? 0 : min(5, (failures[value.id] ?? 0) + 1)
        if value.id == "hdapi" {
            staleAt = nil
            trend.removeAll { value.at.timeIntervalSince($0.at) > 300 }
            trend.append(.init(at: value.at, ms: value.successful ? value.connectMS : nil))
            if trend.count > 64 { trend.removeFirst(trend.count - 64) }
        }
    }

    @discardableResult
    mutating func expire(at now: Date) -> Bool {
        let old = (readings.count, trend.count)
        readings = readings.filter { (-2...($0.key == "hdapi" ? 180.0 : 360.0)).contains(now.timeIntervalSince($0.value.at)) }
        trend.removeAll { !(-2...300).contains(now.timeIntervalSince($0.at)) }
        return old != (readings.count, trend.count)
    }

    static func probe(_ item: GameServiceCatalog.Service) async -> GameServiceSample {
        let id = item.id
        guard !Task.isCancelled, item.allowProbe else { return .init(id: id, result: .unverified) }
        switch item.probe {
        case "tls":
            return await Handshake(id: id, host: item.host).measure()
        case "dns":
            let start = ContinuousClock.now
            let result = await DNSLookup().resolve(item.host)
            return .init(id: id, result: result, dnsMS: result == .passed ? milliseconds(start) : nil)
        case "head" where item.host == "store.steampowered.com":
            let response = await NetworkPathChecks.request("https://store.steampowered.com/", head: true)
            return .init(id: id, result: response.result, http: response.httpStatus)
        default: return .init(id: id, result: .unverified)
        }
    }

    private static func milliseconds(_ start: ContinuousClock.Instant) -> Double {
        let parts = start.duration(to: .now).components
        return Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
    }

    /// Mutable fields are touched only on queue. One handshake per host,
    /// including DNS and TCP metrics when the OS supplies them.
    private final class Handshake: @unchecked Sendable {
        let id: String
        let connection: NWConnection
        let queue = DispatchQueue(label: "launcher.game.tls", qos: .utility)
        var waiter: CheckedContinuation<GameServiceSample, Never>?
        var finished = false
        var ready = false
        var start = ContinuousClock.now

        init(id: String, host: String) {
            self.id = id
            connection = NWConnection(host: NWEndpoint.Host(host), port: .https, using: .tls)
        }

        func measure() async -> GameServiceSample {
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    queue.async { [self] in
                        guard !finished else {
                            continuation.resume(returning: .init(id: id, result: .unverified))
                            return
                        }
                        waiter = continuation
                        start = .now
                        connection.stateUpdateHandler = { [weak self] state in self?.observe(state) }
                        connection.start(queue: queue)
                        queue.asyncAfter(deadline: .now() + 4) { [weak self] in self?.finish(.timeout) }
                    }
                }
            } onCancel: {
                self.queue.async { self.finish(.unverified) }
            }
        }

        private func observe(_ state: NWConnection.State) {
            guard !finished, !ready else { return }
            switch state {
            case .ready:
                ready = true
                let time = milliseconds(start)
                connection.requestEstablishmentReport(queue: queue) { [weak self] report in
                    self?.finish(.passed, ms: time, report: report)
                }
                queue.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.finish(.passed, ms: time) }
            case .failed(let error):
                if case .dns = error { finish(.dns) } else { finish(.failed) }
            case .waiting(.dns): finish(.dns)
            case .cancelled: finish(.unverified)
            default: break
            }
        }

        private func finish(_ result: PathResult, ms: Double? = nil, report: NWConnection.EstablishmentReport? = nil) {
            guard !finished, !ready || result != .timeout else { return }
            finished = true
            connection.stateUpdateHandler = nil
            connection.cancel()
            var value = GameServiceSample(id: id, result: result, connectMS: ms, proxy: report?.usedProxy)
            if let report {
                if let resolution = report.resolutions.last, resolution.source == .query {
                    value.dnsMS = resolution.duration * 1000
                }
                for step in report.handshakes where step.handshakeDuration > 0 {
                    if step.definition == NWProtocolTCP.definition { value.tcpMS = step.handshakeDuration * 1000 }
                    if step.definition == NWProtocolTLS.definition { value.tlsMS = step.handshakeDuration * 1000 }
                }
            }
            waiter?.resume(returning: value)
            waiter = nil
        }
    }
}

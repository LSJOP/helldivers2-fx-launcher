import AppKit
import Combine
import Network
import OSLog
import SystemConfiguration

enum HostNetworkStatus: String {
    case passed, failed, checking, unverified
}

struct HostNetworkObservation: Equatable {
    private(set) var status: HostNetworkStatus = .unverified
    private(set) var checkedAt: Date?
    private(set) var rtt: Double?
    private(set) var reason: HostProbeReason?
    private(set) var recentSuccessRate: Double?
    private var confirmedFailures = 0
    private var validSince: ContinuousClock.Instant?
    private var recent: [Bool] = []

    static var checking: Self { .init(status: .checking) }
    static func offline(at date: Date) -> Self { .init(status: .failed, checkedAt: date, reason: .offline) }

    mutating func record(_ outcome: HostProbeOutcome, kind: HostProbeKind, now: ContinuousClock.Instant, date: Date) {
        guard outcome != .cancelled else { return }
        checkedAt = date
        switch outcome {
        case .passed(let rtt, _, _):
            status = .passed
            self.rtt = rtt
            reason = nil
            confirmedFailures = 0
            validSince = now
        case .ipv6Exit:
            status = .failed
            rtt = nil
            reason = .ipv6Only
            confirmedFailures = 2
            validSince = now
        case .rejected(let failure):
            confirmedFailures = min(2, confirmedFailures + 1)
            if confirmedFailures == 2 {
                status = .failed
                rtt = nil
                reason = failure
                validSince = now
            } else {
                if status != .passed { status = .unverified }
                reason = .confirming
            }
        case .inconclusive(let failure):
            if failure == .proxyUnverified || validSince == nil || reason == failure {
                status = .unverified
                rtt = nil
                validSince = nil
            }
            reason = failure
            confirmedFailures = 0
        case .cancelled:
            return
        }

        if kind == .udp {
            switch outcome {
            case .passed: recent.append(true)
            case .rejected: recent.append(false)
            default: return
            }
            if recent.count > 20 { recent.removeFirst() }
            recentSuccessRate = Double(recent.count(where: { $0 })) / Double(recent.count)
        }
    }

    mutating func beginRound() {
        if status == .unverified && (checkedAt == nil || reason == .expired) { status = .checking }
    }

    mutating func expire(at now: ContinuousClock.Instant) {
        guard let validSince, validSince.duration(to: now) >= .seconds(40) else { return }
        status = .unverified
        rtt = nil
        reason = .expired
        self.validSince = nil
        confirmedFailures = 0
    }
}

enum NetworkQuality: String, Equatable {
    case unknown, excellent, good, fair, poor

    init(latency: Double?, loss: Double?, jitter: Double?) {
        guard let latency, let loss, let jitter else { self = .unknown; return }
        if latency >= 200 || loss > 0.03 || jitter >= 40 { self = .poor }
        else if latency >= 100 || loss >= 0.01 || jitter >= 20 { self = .fair }
        else if latency >= 50 || loss > 0 || jitter >= 10 { self = .good }
        else { self = .excellent }
    }
}

struct NetworkSample: Equatable {
    enum UDP: Equatable {
        case reply(Double), failed, unknown

        var latency: Double? {
            if case .reply(let milliseconds) = self { return milliseconds }
            return nil
        }
    }

    let cycle: Int
    let at: Date
    let boundary: Int
    let udp: UDP

    static func cycle(at date: Date) -> Int { Int(floor(date.timeIntervalSinceReferenceDate / 5)) }
}

struct NetworkHistory {
    static let capacity = 720
    private var slots = [NetworkSample?](repeating: nil, count: capacity)
    private(set) var latestCycle: Int?

    mutating func record(_ sample: NetworkSample) {
        if let latestCycle, sample.cycle < latestCycle {
            // A backward wall-clock correction invalidates timestamp ordering.
            self = Self()
        }
        latestCycle = sample.cycle
        slots[index(for: sample.cycle)] = sample
    }

    func sample(in cycle: Int) -> NetworkSample? {
        guard let latestCycle, cycle <= latestCycle, cycle > latestCycle - Self.capacity,
              let sample = slots[index(for: cycle)], sample.cycle == cycle else { return nil }
        return sample
    }

    func samples(endingAt date: Date, minutes: Int) -> [NetworkSample] {
        guard minutes > 0, minutes <= 60 else { return [] }
        let end = NetworkSample.cycle(at: date)
        let cutoff = date.addingTimeInterval(-Double(minutes * 60))
        return ((end - minutes * 12 + 1)...end).compactMap {
            guard let item = sample(in: $0), item.at >= cutoff, item.at <= date else { return nil }
            return item
        }
    }

    private func index(for cycle: Int) -> Int {
        (cycle % Self.capacity + Self.capacity) % Self.capacity
    }
}

struct NetworkMetrics: Equatable {
    var loss: Double?
    var jitter: Double?
    var rating = NetworkQuality.unknown

    init() {}

    init(samples: [NetworkSample], boundary: Int, latency: Double?) {
        var valid = 0
        var missed = 0
        var adjacentPairs = 0
        var variation = 0.0
        var previous: NetworkSample?
        for item in samples where item.boundary == boundary {
            if item.udp != .unknown { valid += 1 }
            if item.udp == .failed { missed += 1 }
            if let previous, item.cycle == previous.cycle + 1,
               let first = previous.udp.latency, let second = item.udp.latency {
                adjacentPairs += 1
                variation += abs(first - second)
            }
            previous = item
        }
        if valid >= 5 { loss = Double(missed) / Double(valid) }
        if adjacentPairs >= 2 { jitter = variation / Double(adjacentPairs) }
        rating = NetworkQuality(latency: latency, loss: loss, jitter: jitter)
        if let loss, loss > 0.03 { rating = .poor }
    }
}

struct HostNetworkSnapshot: Equatable {
    enum Multiplayer: String {
        case available, limited, unavailable, checking, unverified
    }

    var ipv4 = HostNetworkObservation()
    var udp = HostNetworkObservation()
    var guest: HostNetworkStatus? = nil
    var probeAt: Date?
    var latency: Double?
    var exitProtocol: String?
    var probeNode: String?
    var metrics = NetworkMetrics()
    var multiplayer: Multiplayer {
        if ipv4.reason == .ipv6Only { return .unavailable }
        if ipv4.status == .failed && udp.status == .failed { return .unavailable }
        if guest == .failed { return .limited }
        switch (ipv4.status, udp.status) {
        case (.passed, .passed):
            switch guest {
            case .failed: return .limited
            case .checking: return .checking
            case .unverified: return .unverified
            case nil, .passed: return .available
            }
        case (.failed, .failed): return .unavailable
        case (.failed, _), (_, .failed): return .limited
        case (.checking, _), (_, .checking): return .checking
        default: return .unverified
        }
    }

    subscript(kind: HostProbeKind) -> HostNetworkObservation {
        get { kind == .ipv4 ? ipv4 : udp }
        set { if kind == .ipv4 { ipv4 = newValue } else { udp = newValue } }
    }
}

@MainActor
final class HostNetworkMonitor: ObservableObject {
    private static let interval: Duration = .seconds(5)

    private enum NATCapability: String {
        case unverified, noBehaviorAttributes, behaviorAttributesObserved
    }

    @Published private(set) var snapshot = HostNetworkSnapshot()
    private let logger = Logger(subsystem: "com.lsjop.helldivers2fx.native.phase1", category: "host-network")
    private var monitor: NWPathMonitor?
    private var networkSettingsStore: SCDynamicStore?
    private var path: NWPath?
    private var suspended = false
    private var monitorID = UUID()
    private(set) var epoch = UUID()
    private(set) var routeRevision = 0
    private(set) var history = NetworkHistory()
    private var ipv4Route: HostProbeOutcome.Route?
    private var udpRoute: HostProbeOutcome.Route?
    private var manualRound: Task<Void, Never>?
    private var activeRound: UUID?
    private var lastRoundStart: ContinuousClock.Instant?
    private var candidateRating: NetworkQuality?
    private var rating = NetworkQuality.unknown
    private var guestStatus: HostNetworkStatus?
    var pathDidChange: (() -> Void)?

    func recordGuest(_ status: HostNetworkStatus?) {
        guestStatus = status
        var updated = snapshot
        updated.guest = status
        publish(updated)
    }
    private var loop: Task<Void, Never>?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var natCapability: NATCapability = .unverified
    private var needsNATCheck = true

    func start() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        self.monitor = monitor
        let id = monitorID
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.pathChanged(path, monitorID: id) }
        }
        monitor.start(queue: DispatchQueue(label: "com.lsjop.hd2fx.network-path", qos: .utility))

        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.sleep() }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.wake() }
            }
        ]
        observeNetworkSettings()
    }

    func stop() {
        monitorID = UUID()
        invalidate()
        loop = nil
        monitor?.cancel()
        monitor = nil
        path = nil
        suspended = false
        if let networkSettingsStore { SCDynamicStoreSetDispatchQueue(networkSettingsStore, nil) }
        networkSettingsStore = nil
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach { center.removeObserver($0) }
        workspaceObservers.removeAll()
    }

    #if DEBUG
    func configureProbeFixture(ipv6Only: Bool) {
        var sample = HostNetworkSnapshot()
        for _ in 0..<2 {
            sample.ipv4.record(ipv6Only ? .rejected(.ipv6Only) : .passed(), kind: .ipv4, now: .now, date: Date())
            sample.udp.record(.passed(rtt: 100), kind: .udp, now: .now, date: Date())
        }
        publish(sample, log: false)
    }
    #endif

    func refreshNow(inspectNAT: Bool = false) {
        if inspectNAT { requestNATInspection() }
        guard !suspended, path?.status == .satisfied || path?.status == .requiresConnection,
              manualRound == nil, activeRound == nil else { return }
        let id = epoch
        manualRound = Task { [weak self] in
            guard let self, self.epoch == id else { return }
            _ = await self.runRound(epoch: id)
            if self.epoch == id { self.manualRound = nil }
        }
    }

    func requestNATInspection() {
        // The next ordinary UDP round also checks RFC 5780 capability.
        needsNATCheck = true
    }

    var diagnosticSummary: String {
        let rows = HostProbeKind.allCases.map { kind in
            let item = snapshot[kind]
            let rtt = item.rtt.map { String(format: "%.1f ms", $0) } ?? "unverified"
            let rate = item.recentSuccessRate.map { String(format: "%.0f%%", $0 * 100) } ?? "unverified"
            let at = item.checkedAt?.ISO8601Format() ?? "unverified"
            return "- \(kind.rawValue): \(item.status.rawValue), at \(at), reason \(item.reason?.rawValue ?? "none"), RTT \(rtt), recent success \(rate)"
        }
        return (rows + [
            "- Guest game path: \(guestStatus?.rawValue ?? "not in scope"),",
            "- NAT mapping, filtering and traversal: unverified (STUN capability: \(natCapability.rawValue))"
        ]).joined(separator: "\n")
    }

    private func observeNetworkSettings() {
        // The C callback is serialized with this service on the main dispatch queue.
        var context = SCDynamicStoreContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        guard let store = SCDynamicStoreCreate(nil, "HD2FXNative host network" as CFString, { _, _, info in
            guard let info else { return }
            MainActor.assumeIsolated {
                Unmanaged<HostNetworkMonitor>.fromOpaque(info).takeUnretainedValue().networkSettingsChanged()
            }
        }, &context) else { return }
        let keys = [kSCEntNetProxies, kSCEntNetIPv4, kSCEntNetIPv6].compactMap {
            SCDynamicStoreKeyCreateNetworkGlobalEntity(nil, kSCDynamicStoreDomainState, $0)
        }
        guard SCDynamicStoreSetNotificationKeys(store, keys as CFArray, nil),
              SCDynamicStoreSetDispatchQueue(store, .main) else { return }
        networkSettingsStore = store
    }

    private func networkSettingsChanged() {
        guard monitor != nil, !suspended, let path, path.status != .unsatisfied else { return }
        restart(after: .milliseconds(350))
    }

    private func pathChanged(_ next: NWPath, monitorID id: UUID) {
        guard id == monitorID, path != next else { return }
        let first = path == nil
        path = next
        guard !suspended else { return }
        restart(after: first ? .zero : .milliseconds(350))
    }

    private func sleep() {
        suspended = true
        invalidate()
    }

    private func wake() {
        guard let monitor else { return }
        suspended = false
        path = monitor.currentPath
        restart(after: .zero)
    }

    private func invalidate() {
        epoch = UUID()
        markBoundary()
        ipv4Route = nil
        udpRoute = nil
        lastRoundStart = nil
        manualRound?.cancel()
        manualRound = nil
        loop?.cancel()
        natCapability = .unverified
        needsNATCheck = true
        publish(HostNetworkSnapshot(), log: false)
    }

    private func restart(after delay: Duration) {
        let previous = loop
        let previousManual = manualRound
        invalidate()
        switch path?.status {
        case .unsatisfied:
            let offline = HostNetworkObservation.offline(at: Date())
            publish(.init(ipv4: offline, udp: offline))
        case .satisfied, .requiresConnection:
            publish(.init(ipv4: .checking, udp: .checking), log: false)
            let id = epoch
            loop = Task { [weak self] in
                await previous?.value
                await previousManual?.value
                let clock = ContinuousClock()
                var next = clock.now + delay
                while !Task.isCancelled {
                    do { try await clock.sleep(until: next, tolerance: .milliseconds(100)) } catch { return }
                    guard await self?.runRound(epoch: id) == true else { return }
                    next += Self.interval
                    if next < clock.now { next = clock.now + Self.interval }
                }
            }
        default:
            break
        }
    }

    private func markBoundary() {
        routeRevision += 1
        rating = .unknown
        candidateRating = nil
        if guestStatus != nil { guestStatus = .unverified }
        pathDidChange?()
    }

    private func runRound(epoch id: UUID) async -> Bool {
        guard id == epoch, !Task.isCancelled else { return false }
        let now = ContinuousClock.now
        guard activeRound == nil,
              lastRoundStart.map({ $0.duration(to: now) >= .seconds(2) }) != false else { return true }
        lastRoundStart = now
        let round = UUID()
        activeRound = round
        defer { if activeRound == round { activeRound = nil } }
        let started = Date()
        var current = snapshot
        current.ipv4.expire(at: now)
        current.udp.expire(at: now)
        if current.ipv4.reason == .expired { current.exitProtocol = nil }
        current.ipv4.beginRound()
        current.udp.beginRound()
        publish(current)

        let inspectNAT = needsNATCheck
        needsNATCheck = false
        async let exit = HostNetworkProbe.run(.ipv4)
        async let udp = HostNetworkProbe.run(.udp, inspectNAT: inspectNAT)
        let (exitOutcome, udpOutcome) = await (exit, udp)
        guard id == epoch, !Task.isCancelled else { return false }

        if inspectNAT {
            if case .passed(_, let attributes, _) = udpOutcome {
                natCapability = attributes ? .behaviorAttributesObserved : .noBehaviorAttributes
            } else {
                natCapability = .unverified
            }
            logger.info("STUN behavior discovery capability: \(self.natCapability.rawValue, privacy: .public)")
        }

        let nextExit = exitOutcome.verifiedRoute
        let nextUDP = udpOutcome.verifiedRoute
        let routeChanged = (ipv4Route != nil && nextExit != nil && ipv4Route != nextExit) ||
            (udpRoute != nil && nextUDP != nil && udpRoute != nextUDP)
        if routeChanged {
            markBoundary()
            logger.info("Verified network exit or STUN target changed")
        }
        if let nextExit { ipv4Route = nextExit }
        if let nextUDP { udpRoute = nextUDP }

        let result: NetworkSample.UDP
        switch udpOutcome {
        case .passed(let rtt?, _, _): result = .reply(rtt)
        case .rejected: result = .failed
        default: result = .unknown
        }
        let cycle = NetworkSample.cycle(at: started)
        let newCycle = history.latestCycle != cycle
        history.record(.init(cycle: cycle, at: started, boundary: routeRevision, udp: result))

        var updated = routeChanged ? HostNetworkSnapshot() : snapshot
        updated.ipv4.record(exitOutcome, kind: .ipv4, now: .now, date: started)
        updated.udp.record(udpOutcome, kind: .udp, now: .now, date: started)
        updated.probeAt = started
        updated.probeNode = nextUDP?.node ?? udpRoute?.node
        updated.latency = result.latency
        switch exitOutcome {
        case .passed: updated.exitProtocol = "IPv4"
        case .ipv6Exit: updated.exitProtocol = "IPv6"
        default:
            if updated.ipv4.status != .passed && updated.ipv4.reason != .ipv6Only { updated.exitProtocol = nil }
        }
        var metrics = NetworkMetrics(samples: history.samples(endingAt: started, minutes: 5),
                                     boundary: routeRevision, latency: result.latency)
        if newCycle || routeChanged {
            if rating == .unknown || metrics.rating == .unknown || candidateRating == metrics.rating {
                rating = metrics.rating
            }
            candidateRating = metrics.rating
        }
        metrics.rating = rating
        updated.metrics = metrics
        publish(updated)
        return true
    }

    private func publish(_ observation: HostNetworkSnapshot, log: Bool = true) {
        var updated = observation
        updated.guest = guestStatus
        guard updated != snapshot else { return }
        if log && (snapshot.ipv4.status != updated.ipv4.status || snapshot.udp.status != updated.udp.status) {
            logger.info("Host IPv4=\(updated.ipv4.status.rawValue, privacy: .public) UDP=\(updated.udp.status.rawValue, privacy: .public)")
        }
        snapshot = updated
    }
}

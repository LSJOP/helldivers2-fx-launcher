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
        case .passed(let rtt, _):
            status = .passed
            self.rtt = rtt
            reason = nil
            confirmedFailures = 0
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
            if case .passed = outcome { recent.append(true) } else { recent.append(false) }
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

struct HostNetworkSnapshot: Equatable {
    enum Multiplayer: String {
        case available, limited, unavailable, checking, unverified
    }

    var ipv4 = HostNetworkObservation()
    var udp = HostNetworkObservation()
    var guest: HostNetworkStatus? = nil
    var multiplayer: Multiplayer {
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
        if guestStatus != nil { guestStatus = .unverified }
        pathDidChange?()
        loop?.cancel()
        natCapability = .unverified
        needsNATCheck = true
        publish(HostNetworkSnapshot(), log: false)
    }

    private func restart(after delay: Duration) {
        let previous = loop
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

    private func runRound(epoch id: UUID) async -> Bool {
        guard id == epoch, !Task.isCancelled else { return false }
        var current = snapshot
        let now = ContinuousClock.now
        current.ipv4.expire(at: now)
        current.udp.expire(at: now)
        current.ipv4.beginRound()
        current.udp.beginRound()
        publish(current)

        let inspectNAT = needsNATCheck
        needsNATCheck = false
        await withTaskGroup(of: (HostProbeKind, HostProbeOutcome).self) { group in
            for kind in HostProbeKind.allCases {
                group.addTask(priority: .utility) { (kind, await HostNetworkProbe.run(kind, inspectNAT: inspectNAT && kind == .udp)) }
            }
            for await (kind, outcome) in group {
                guard id == epoch, !Task.isCancelled else { group.cancelAll(); return }
                if inspectNAT && kind == .udp {
                    let evidence: NATCapability
                    if case .passed(_, let attributes) = outcome {
                        evidence = attributes ? .behaviorAttributesObserved : .noBehaviorAttributes
                    } else {
                        evidence = .unverified
                    }
                    if evidence != natCapability {
                        natCapability = evidence
                        logger.info("STUN behavior discovery capability: \(evidence.rawValue, privacy: .public)")
                    }
                }
                var updated = snapshot
                updated[kind].record(outcome, kind: kind, now: .now, date: Date())
                publish(updated)
            }
        }
        return id == epoch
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

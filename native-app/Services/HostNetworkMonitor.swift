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
            if validSince == nil {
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

    mutating func expire(at now: ContinuousClock.Instant, after lifetime: Duration = .seconds(40)) {
        guard let validSince, validSince.duration(to: now) >= lifetime else { return }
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
    var reason: HostProbeReason? = nil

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

/// At most one quality trial per recognized CN/HK egress observation.
struct RegionalSTUNQualityTrial {
    enum Decision: Equatable { case stay, switchTo(STUNNode), restore(STUNNode) }

    private enum Stage { case observing, trial(STUNNode), finished }
    private var stage = Stage.observing
    private var poorStreak = 0
    private var betterStreak = 0
    private var trialRounds = 0

    mutating func observe(node: STUNNode, alternative: STUNNode?, measured: NetworkQuality?,
                          failedRounds: Int) -> Decision {
        switch stage {
        case .observing:
            poorStreak = measured == .poor && failedRounds == 0 ? min(poorStreak + 1, 6) : 0
            guard poorStreak == 6, let alternative else { return .stay }
            stage = .trial(node)
            return .switchTo(alternative)
        case .trial(let original):
            trialRounds += 1
            if let measured, measured != .poor, measured != .unknown, failedRounds == 0 {
                betterStreak += 1
            } else {
                betterStreak = 0
            }
            if betterStreak >= 3 {
                stage = .finished
                return .stay
            }
            if failedRounds >= 3 || trialRounds >= 8 {
                stage = .finished
                return .restore(original)
            }
            return .stay
        case .finished:
            return .stay
        }
    }
}

struct HostNetworkSnapshot: Equatable {
    enum Multiplayer: String {
        case available, limited, unavailable, checking, unverified
    }

    var ipv4 = HostNetworkObservation()
    var udp = HostNetworkObservation()
    var guest: HostNetworkStatus?
    var probeAt: Date?
    var latency: Double?
    var probeNode: String?
    var exitCountry: String?
    var metrics = NetworkMetrics()
    var multiplayer: Multiplayer {
        if ipv4.reason == .offline || ipv4.reason == .noRoute { return .unavailable }
        if guest == .failed { return .limited }
        if ipv4.status == .passed && udp.status == .passed { return .available }
        if guest == .checking { return .checking }
        if ipv4.status == .checking || udp.status == .checking { return .checking }
        if udp.status == .failed { return .limited }
        return .unverified
    }
}

@MainActor
final class HostNetworkMonitor: ObservableObject {
    private static let interval: Duration = .seconds(5)

    private enum NATCapability: String {
        case unverified, noBehaviorAttributes, behaviorAttributesObserved
    }

    // The same snapshot backs diagnostics and the dashboard. Keep collecting
    // samples when covered, but don't lay out invisible cards on every reply.
    private(set) var snapshot = HostNetworkSnapshot()
    private var presentationVisible = true
    private var needsPresentation = false
    private var visibilityObserver: AnyCancellable?
    private let logger = Logger(subsystem: "com.lsjop.helldivers2fx.native.phase1", category: "host-network")
    private var monitor: NWPathMonitor?
    private var networkSettingsStore: SCDynamicStore?
    private var path: NWPath?
    private var suspended = false
    private var monitorID = UUID()
    private(set) var epoch = UUID()
    private(set) var routeRevision = 0
    private(set) var history = NetworkHistory()
    private let enabledNodes = STUNNode.bundled()
    var nodes: [STUNNode] { enabledNodes + (custom.map { [$0.node] } ?? []) }
    var globalNodes: [STUNNode] { enabledNodes.filter { $0.region == nil } }
    @Published private(set) var custom = UserDefaults.standard.data(forKey: "DashboardSTUNCustom")
        .flatMap { try? JSONDecoder().decode(STUNNode.Custom.self, from: $0) }
        .flatMap { STUNNode.Custom(host: $0.host, port: String($0.port), seconds: String($0.seconds)) }
    private var nextEndpointStarts: [String: ContinuousClock.Instant] = [:]
    private lazy var geoIP = UDPExitGeoIP.bundled()
    @Published private(set) var selectedRegion = UserDefaults.standard.string(forKey: "DashboardSTUNRegion")
    private var currentNode: STUNNode?
    private var socket: HostNetworkProbe.Socket?
    private var udpRoute: HostProbeOutcome.Route?
    private var cachedLocation: (address: String, expires: ContinuousClock.Instant, result: UDPExitLocation?)?
    private var triedNodes: Set<String> = []
    private var consecutiveFailures = 0
    private var nextAttempt: ContinuousClock.Instant?
    private var backoffSeconds = 15
    private var lastWorkingNode: STUNNode?
    private var qualityTrial = RegionalSTUNQualityTrial()

    var regions: [STUNNode] { STUNNode.menuNodes(enabledNodes) }

    func orderedRegions() -> [STUNNode] {
        guard let location = cachedLocation?.result else {
            return regions.sorted { ($0.country ?? "", $0.city ?? "", $0.id) < ($1.country ?? "", $1.city ?? "", $1.id) }
        }
        return STUNNode.order(regions, region: nil, location: location, countryCenters: geoIP?.centers ?? [:])
    }

    func selectRegion(_ region: String?) {
        guard region != selectedRegion, selectionAvailable(region) else { return }
        selectedRegion = region
        UserDefaults.standard.set(region, forKey: "DashboardSTUNRegion")
        lastWorkingNode = nil
        restart(after: .zero)
    }

    private func selectionAvailable(_ region: String?) -> Bool {
        switch region {
        case nil: true
        case STUNNode.globalSelection: !globalNodes.isEmpty
        case STUNNode.customSelection: custom != nil
        default: regions.contains { $0.manualSelection == region || $0.region == region }
        }
    }

    func canSaveCustom(_ value: STUNNode.Custom) -> Bool {
        !enabledNodes.contains { endpointKey($0) == endpointKey(value.node) }
    }

    func saveCustom(_ value: STUNNode.Custom) {
        guard canSaveCustom(value), let data = try? JSONEncoder().encode(value) else { return }
        custom = value
        UserDefaults.standard.set(data, forKey: "DashboardSTUNCustom")
        if selectedRegion == STUNNode.customSelection {
            lastWorkingNode = nil
            restart(after: .zero)
        } else {
            selectRegion(STUNNode.customSelection)
        }
    }

    func removeCustom() {
        custom = nil
        UserDefaults.standard.removeObject(forKey: "DashboardSTUNCustom")
        if selectedRegion == STUNNode.customSelection { selectRegion(nil) }
    }

    private func endpointKey(_ node: STUNNode) -> String { "\(node.host.lowercased()):\(node.port)" }

    private func readyAt(_ node: STUNNode, now: ContinuousClock.Instant) -> ContinuousClock.Instant {
        max(lastRoundStart.map { $0 + Self.interval } ?? now,
            nextEndpointStarts[endpointKey(node)] ?? now)
    }

    private static let chineseCities: [String: String] = {
        guard let url = Bundle.main.url(forResource: "stun-place-names", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }()

    func countryTitle(_ country: String, locale: Locale) -> String {
        let chinese = locale.identifier.hasPrefix("zh")
        switch country {
        case "CN": return chinese ? "中国大陆" : (locale.identifier.hasPrefix("en") ? "Mainland China" : locale.localizedString(forRegionCode: country) ?? country)
        case "HK": return chinese ? "中国香港" : (locale.identifier.hasPrefix("en") ? "Hong Kong" : locale.localizedString(forRegionCode: country) ?? country)
        case "TW": return chinese ? "中国台湾" : (locale.identifier.hasPrefix("en") ? "Taiwan" : locale.localizedString(forRegionCode: country) ?? country)
        default: return locale.localizedString(forRegionCode: country) ?? country
        }
    }

    func regionTitle(_ node: STUNNode, locale: Locale) -> String {
        if node.runtimeAdmission {
            return Self.localizedTitle(node, locale: locale)
        }
        let chinese = locale.identifier.hasPrefix("zh")
        let provider = chinese ? (["Alibaba Cloud": "阿里云", "Xiaomi": "小米", "Tencent": "腾讯",
                                  "Bilibili": "哔哩哔哩", "Douyu": "斗鱼", "Mango TV": "芒果TV"][node.provider] ?? node.provider) : node.provider
        let city = node.city.map { chinese ? (Self.chineseCities[$0] ?? $0) : $0 }
        guard let country = node.country else { return city ?? provider }
        let area = countryTitle(country, locale: locale)
        guard let city, city != area, !["HK", "SG"].contains(country) else { return area }
        return area + " · " + city
    }

    nonisolated static func localizedTitle(_ node: STUNNode, locale: Locale) -> String {
        guard let country = node.country else { return node.provider }
        let area = locale.localizedString(forRegionCode: country) ?? country
        if node.region == "cn-mainland" || node.region == "derp-hkg", node.runtimeAdmission {
            return regionalNodeTitle(node, localizedCountry: area, locale: locale)
        }
        return node.city.map { city in
            guard locale.language.languageCode?.identifier == "zh" else { return area + " · " + city }
            let names: [String: String] = ["Tokyo": "东京", "Singapore": "新加坡", "Mumbai": "孟买",
                "Frankfurt": "法兰克福", "Dublin": "都柏林", "Ashburn": "阿什本", "Umatilla": "尤马蒂拉",
                "Sydney": "悉尼", "São Paulo": "圣保罗"]
            let simplified = names[city] ?? city
            if locale.language.script?.identifier == "Hant" {
                let traditional: [String: String] = ["东京": "東京", "孟买": "孟買", "法兰克福": "法蘭克福",
                    "尤马蒂拉": "尤馬蒂拉", "悉尼": "雪梨", "圣保罗": "聖保羅"]
                return area + " · " + (traditional[simplified] ?? simplified)
            }
            return area + " · " + simplified
        } ?? area
    }
    private nonisolated static func regionalNodeTitle(_ node: STUNNode, localizedCountry: String, locale: Locale) -> String {
        let language = locale.language.languageCode?.identifier ?? ""
        if node.region == "derp-hkg" {
            let region = language == "zh" ? (locale.language.script?.identifier == "Hant" ? "中國香港" : "中国香港") : localizedCountry
            return region + " · Tailscale " + node.id.dropFirst("tailscale-".count)
        }
        let mainlandNames: [String: String] = ["zh": "中国大陆", "en": "Mainland China", "ja": "中国本土",
            "ko": "중국 본토", "ru": "Материковый Китай", "es": "China continental",
            "de": "Festlandchina", "fr": "Chine continentale", "pt": "China continental"]
        let traditional = locale.language.script?.identifier == "Hant"
        let region = language == "zh" && traditional ? "中國大陸" : mainlandNames[language] ?? localizedCountry
        let zhProviders = ["miwifi": "小米", "qq": traditional ? "騰訊" : "腾讯",
            "bilibili": traditional ? "嗶哩嗶哩" : "哔哩哔哩",
            "douyu": traditional ? "鬥魚" : "斗鱼", "hitv": "芒果 TV"]
        let provider = language == "zh" ? zhProviders[node.id] ?? node.provider : node.provider
        return region + " · " + provider
    }

    private var manualRound: Task<Void, Never>?
    private var activeRound: UUID?
    private var lastRoundStart: ContinuousClock.Instant?
    private var candidateRating: NetworkQuality?
    private var rating = NetworkQuality.unknown
    private var guestStatus: HostNetworkStatus?

    func recordGuest(_ status: HostNetworkStatus?) {
        guard status != guestStatus || status != snapshot.guest else { return }
        guestStatus = status
        publish(snapshot)
    }

    func setPresentationVisible(_ visible: Bool) {
        presentationVisible = visible
        if visible && needsPresentation {
            needsPresentation = false
            objectWillChange.send()
        }
    }
    private var loop: Task<Void, Never>?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var natCapability: NATCapability = .unverified
    private var needsNATCheck = true

    func start() {
        guard monitor == nil else { return }
        if let app = NSApp {
            setPresentationVisible(app.occlusionState.contains(.visible))
            visibilityObserver = NotificationCenter.default.publisher(for: NSApplication.didChangeOcclusionStateNotification, object: app)
                .sink { [weak self] _ in
                    MainActor.assumeIsolated { self?.setPresentationVisible(app.occlusionState.contains(.visible)) }
                }
        }
        if !selectionAvailable(selectedRegion) { selectRegion(nil) }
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
        visibilityObserver = nil
        monitorID = UUID()
        invalidate()
        needsPresentation = false
        presentationVisible = true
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
            sample.ipv4.record(ipv6Only ? .rejected(.noRoute) : .passed(), kind: .ipv4, now: .now, date: Date())
            sample.udp.record(.passed(rtt: 100), kind: .udp, now: .now, date: Date())
        }
        publish(sample, log: false)
    }
    #endif

    func refreshNow(inspectNAT: Bool = false) {
        if inspectNAT { needsNATCheck = true }
        guard currentNode != nil, !suspended, path?.status == .satisfied || path?.status == .requiresConnection,
              manualRound == nil, activeRound == nil else { return }
        let id = epoch
        manualRound = Task { [weak self] in
            guard let self, self.epoch == id else { return }
            _ = await self.runRound(epoch: id)
            if self.epoch == id { self.manualRound = nil }
        }
    }

    var diagnosticSummary: String {
        ["- Host IPv4: \(snapshot.ipv4.status.rawValue)",
         "- Host UDP: \(snapshot.udp.status.rawValue)",
         "- Guest game path: \(guestStatus?.rawValue ?? "unverified")",
         "- NAT mapping and filtering: unverified (STUN capability: \(natCapability.rawValue))"].joined(separator: "\n")
    }

    private func observeNetworkSettings() {
        // The C callback is serialized with this service on the main dispatch queue.
        var context = SCDynamicStoreContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        guard let store = SCDynamicStoreCreate(nil, "HELLDIVERS 2 FX Launcher host network" as CFString, { _, _, info in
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
        lastWorkingNode = nil
        restart(after: .milliseconds(350))
    }

    private func pathChanged(_ next: NWPath, monitorID id: UUID) {
        guard id == monitorID, path != next else { return }
        let first = path == nil
        path = next
        lastWorkingNode = nil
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
        udpRoute = nil
        currentNode = nil
        socket?.close()
        socket = nil
        cachedLocation = nil
        qualityTrial = .init()
        triedNodes.removeAll()
        consecutiveFailures = 0
        nextAttempt = nil
        backoffSeconds = 15
        manualRound?.cancel()
        manualRound = nil
        loop?.cancel()
        activeRound = nil
        natCapability = .unverified
        needsNATCheck = true
        publish(HostNetworkSnapshot(), log: false)
    }

    private func restart(after delay: Duration) {
        invalidate()
        switch path?.status {
        case .unsatisfied:
            let offline = HostNetworkObservation.offline(at: Date())
            publish(.init(ipv4: offline, udp: offline))
        case .satisfied, .requiresConnection:
            guard !nodes.isEmpty else { return }
            currentNode = lastWorkingNode ?? STUNNode.order(nodes, region: selectedRegion, location: nil).first
            guard currentNode != nil else { return }
            publish(.init(ipv4: .checking, udp: .checking, probeNode: currentNode?.id), log: false)
            let id = epoch
            loop = Task { [weak self] in
                let clock = ContinuousClock()
                var next = clock.now + delay
                while !Task.isCancelled {
                    do { try await clock.sleep(until: next, tolerance: .milliseconds(100)) } catch { return }
                    guard await self?.runRound(epoch: id) == true else { return }
                    guard let self else { return }
                    next = max(next + Self.interval, self.currentNode.map { self.readyAt($0, now: clock.now) } ?? clock.now)
                    if let retry = self.nextAttempt { next = max(next, retry) }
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
    }

    private func useNode(_ node: STUNNode) {
        guard node != currentNode else { return }
        currentNode = node
        socket?.close()
        socket = nil
        udpRoute = nil
        consecutiveFailures = 0
        markBoundary()
        publish(.init(ipv4: .checking, udp: .checking, probeNode: node.id, exitCountry: cachedLocation?.result?.country))
    }

    private func runRound(epoch id: UUID) async -> Bool {
        guard id == epoch, !Task.isCancelled else { return false }
        let now = ContinuousClock.now
        guard activeRound == nil, nextAttempt.map({ $0 <= now }) != false,
              let node = currentNode, readyAt(node, now: now) <= now else { return true }
        lastRoundStart = now
        nextEndpointStarts = nextEndpointStarts.filter { $0.value > now }
        nextEndpointStarts[endpointKey(node)] = now + node.interval
        let round = UUID()
        activeRound = round
        defer { if activeRound == round { activeRound = nil } }
        let started = Date()
        if socket == nil { socket = HostNetworkProbe.Socket((node.host, node.port)) }
        guard let socket else { return true }
        let inspectNAT = needsNATCheck
        needsNATCheck = false
        let outcome = await socket.probe(inspectNAT: inspectNAT)
        guard id == epoch, !Task.isCancelled, currentNode == node else { return false }
        if inspectNAT, case .passed(_, let attributes, _) = outcome {
            natCapability = attributes ? .behaviorAttributesObserved : .noBehaviorAttributes
        }
        record(outcome, started: started)
        return true
    }

    private func record(_ outcome: HostProbeOutcome, started: Date) {
        guard outcome != .cancelled, let node = currentNode else { return }
        let route = outcome.verifiedRoute
        var updated = snapshot
        updated.probeAt = started
        updated.probeNode = node.id
        let routeChanged = udpRoute != nil && route != nil && udpRoute != route
        if routeChanged {
            markBoundary()
            updated.ipv4 = .init()
            updated.udp = .init()
        }
        let now = ContinuousClock.now
        let result: NetworkSample.UDP
        if case .passed(let rtt?, _, _) = outcome, let route {
            result = .reply(rtt)
            udpRoute = route
            updated.ipv4.record(.passed(), kind: .ipv4, now: now, date: started)
            let previousLocation = cachedLocation?.result
            let isNewExit = cachedLocation?.address != route.address
            if isNewExit { qualityTrial = .init() }
            if isNewExit || cachedLocation.map({ $0.expires <= now }) != false {
                let location = geoIP?.lookup(route.address)
                cachedLocation = (route.address, now + .seconds(3600), location)
            }
            updated.exitCountry = cachedLocation?.result?.country
            consecutiveFailures = 0
            backoffSeconds = 15
            nextAttempt = nil
            lastWorkingNode = node
            triedNodes.removeAll()
            if selectedRegion == nil, let location = cachedLocation?.result,
               previousLocation?.country != location.country,
               let nearest = STUNNode.order(nodes, region: nil, location: location, countryCenters: geoIP?.centers ?? [:]).first, nearest != node {
                logger.info("STUN exit region \(location.country, privacy: .public) selected \(nearest.id, privacy: .public)")
                publish(updated)
                useNode(nearest)
                return
            }
        } else {
            // Resolution and connection failures occur before a datagram is sent.
            result = outcome == .rejected(.noReply) ? .failed : .unknown
            consecutiveFailures += 1
            updated.ipv4.expire(at: now, after: max(.seconds(40), node.interval * 3))
        }
        let reason: HostProbeReason? = switch outcome {
        case .rejected(let reason), .inconclusive(let reason): reason
        default: nil
        }
        let cycle = NetworkSample.cycle(at: started)
        history.record(.init(cycle: cycle, at: started, boundary: routeRevision, udp: result, reason: reason))
        updated.udp.expire(at: now, after: max(.seconds(40), node.interval * 3))
        updated.udp.record(outcome, kind: .udp, now: now, date: started)
        updated.latency = result.latency
        var metrics = NetworkMetrics(samples: history.samples(endingAt: started, minutes: 5),
                                     boundary: routeRevision, latency: result.latency)
        if rating == .unknown || metrics.rating == .unknown || candidateRating == metrics.rating {
            rating = metrics.rating
        }
        candidateRating = metrics.rating
        let measured = result.latency != nil && metrics.loss != nil && metrics.jitter != nil ? metrics.rating : nil
        metrics.rating = rating
        updated.metrics = metrics
        publish(updated)
        if selectedRegion == nil, let location = cachedLocation?.result, ["CN", "HK"].contains(location.country) {
            let alternative = nodes.first { $0.runtimeAdmission && $0.region == node.region &&
                                            $0.id != node.id && !triedNodes.contains($0.id) }
            switch qualityTrial.observe(node: node, alternative: alternative, measured: measured,
                                        failedRounds: consecutiveFailures) {
            case .stay:
                break
            case .switchTo(let next):
                useNode(next)
                return
            case .restore(let original):
                lastWorkingNode = original
                useNode(original)
                return
            }
        }
        guard consecutiveFailures >= 3 else { return }
        triedNodes.insert(node.id)
        let order = STUNNode.order(nodes, region: selectedRegion, location: cachedLocation?.result,
                                   countryCenters: geoIP?.centers ?? [:])
        if let next = STUNNode.fallback(after: node, tried: triedNodes, order: order) {
            logger.info("STUN node \(node.id, privacy: .public) failed repeatedly. Trying \(next.id, privacy: .public)")
            useNode(next)
        } else {
            triedNodes.removeAll()
            socket?.close()
            socket = nil
            nextAttempt = now + .seconds(backoffSeconds)
            backoffSeconds = min(300, backoffSeconds * 2)
        }
    }

    private func publish(_ observation: HostNetworkSnapshot, log: Bool = true) {
        var updated = observation
        updated.guest = guestStatus
        guard updated != snapshot else { return }
        if log && (snapshot.ipv4.status != updated.ipv4.status || snapshot.udp.status != updated.udp.status) {
            logger.info("Host IPv4=\(updated.ipv4.status.rawValue, privacy: .public) UDP=\(updated.udp.status.rawValue, privacy: .public)")
        }
        if presentationVisible { objectWillChange.send() }
        else { needsPresentation = true }
        snapshot = updated
    }
}

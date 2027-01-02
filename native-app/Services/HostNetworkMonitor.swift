#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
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
    static func failed(_ reason: HostProbeReason) -> Self { .init(status: .failed, checkedAt: Date(), reason: reason) }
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
            case .rejected(.noReply): recent.append(false)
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
    var interval: TimeInterval = 5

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
        return ((end - minutes * 12)...end).compactMap {
            guard let item = sample(in: $0), item.at > cutoff, item.at <= date else { return nil }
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
    var sent = 0
    var received = 0
    var current: Double?
    var median: Double?
    var p95: Double?
    var consecutiveLoss = 0
    var longestLoss = 0

    init() {}

    init(samples: [NetworkSample], boundary: Int, latency: Double?) {
        current = latency
        var variation = 0.0
        var adjacentPairs = 0
        var previous: NetworkSample?
        let cutoff = (samples.last?.at ?? .distantPast).addingTimeInterval(-60)
        var minute: [Double] = []
        for item in samples where item.boundary == boundary {
            guard item.udp != .unknown else { previous = nil; consecutiveLoss = 0; continue }
            sent += 1
            if let rtt = item.udp.latency {
                received += 1
                consecutiveLoss = 0
                if item.at > cutoff { minute.append(rtt) }
                if let previous, let first = previous.udp.latency {
                    let gap = item.at.timeIntervalSince(previous.at)
                    if gap > 0 && gap <= 2 * max(item.interval, previous.interval) + 1 {
                        adjacentPairs += 1
                        variation += abs(first - rtt)
                    }
                }
            } else {
                consecutiveLoss += 1
                longestLoss = max(longestLoss, consecutiveLoss)
            }
            previous = item
        }
        minute.sort()
        if !minute.isEmpty {
            median = (minute[(minute.count - 1) / 2] + minute[minute.count / 2]) / 2
            p95 = minute[Int(ceil(Double(minute.count) * 0.95)) - 1]
        }
        if sent >= 5 && received > 0 { loss = Double(sent - received) / Double(sent) }
        if adjacentPairs >= 2 { jitter = variation / Double(adjacentPairs) }
        rating = NetworkQuality(latency: median, loss: loss, jitter: jitter)
        if let loss, loss > 0.03 || consecutiveLoss >= 2 { rating = .poor }
        if minute.count >= 8, let p95, let median, let jitter, let loss {
            // Treat a sustained slow tail as a risk while limiting one outlier.
            let tail = min(p95, median + 2 * jitter)
            rating = NetworkQuality(latency: tail, loss: loss, jitter: jitter)
        }
    }
}

/// Compare only samples from this path. Candidate trials are never mixed into
/// the selected node's trend or loss denominator.
struct NodePerformance {
    private var samples: [NetworkSample.UDP] = []
    private(set) var failures = 0
    private var latest: ContinuousClock.Instant?
    mutating func append(_ outcome: HostProbeOutcome, now: ContinuousClock.Instant = .now) {
        guard outcome != .cancelled else { return }
        if let latest, latest + .seconds(360) < now { self = .init() }
        latest = now
        if case .passed = outcome { failures = 0 } else { failures = min(failures + 1, 3) }
        if case .passed(let rtt?, _, _) = outcome { samples.append(.reply(rtt)) }
        else if outcome == .rejected(.noReply) { samples.append(.failed) }
        else { return }
        if samples.count > 12 { samples.removeFirst() }
    }
    var score: Double? {
        guard failures == 0, let latest, latest + .seconds(360) >= .now else { return nil }
        let times = samples.compactMap(\.latency)
        guard times.count >= 3, samples.suffix(3).allSatisfy({ $0.latency != nil }) else { return nil }
        let jitter = zip(times, times.dropFirst()).reduce(0.0) { $0 + abs($1.1 - $1.0) } / Double(times.count - 1)
        let loss = Double(samples.count - times.count) / Double(samples.count)
        return times.sorted()[times.count / 2] + jitter + loss * 500
    }
}

/// Route observations are local to a service. Alternating IPs in a proxy
/// pool, a different echo service or a single timeout cannot reset sampling.
struct EgressHistory {
    private var last: [String: String] = [:]
    private var pending: [String: String] = [:]

    mutating func confirmedChange(key: String, value: String) -> Bool {
        guard let previous = last[key], previous != value else {
            pending[key] = nil
            last[key] = value
            return false
        }
        guard pending[key] == value else {
            pending[key] = value
            return false
        }
        pending[key] = nil
        last[key] = value
        return true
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
    var paths = NetworkPaths()
    var fx = GuestPath()
    var link: Link = .unknown
    enum Link { case unknown, wifi, ethernet, other, offline }
    var mode: NetworkPaths.Mode { paths.mode(fx: fx) }
    var multiplayer: Multiplayer {
        if ipv4.reason == .offline || ipv4.reason == .noRoute { return .unavailable }
        if guest == .failed || udp.status == .failed || ipv4.status == .failed ||
            [paths.dns, paths.https, paths.steamLogin, paths.steamNetwork,
             fx.steamLogin, fx.steamNetwork, fx.backend].contains(where: \.failedCheck) { return .limited }
        if guest == .checking || ipv4.status == .checking || udp.status == .checking { return .checking }
        if guest == .passed, ipv4.status == .passed, udp.status == .passed,
           [paths.dns, paths.https, paths.steamLogin, paths.steamNetwork,
            fx.steamLogin, fx.steamNetwork].allSatisfy({ $0 == .passed }) { return .available }
        return .unverified
    }
}

@MainActor
final class HostNetworkMonitor: ObservableObject {
    private static let interval: Duration = .seconds(5)
    private var detail = false
    private var gaming = false
    private var foreground = true
    private(set) var environment = NetworkEnvironmentDetector()
    private(set) var service = GameServiceMonitor()
    private(set) var session = GameSessionNetworkMonitor()
    private(set) var health = UDPHealthMonitor()
    private(set) var nat: NATBehaviorDetector.Report?
    private(set) var feed: NetworkCenterClient.Frame?
    private var feedTask: Task<Void, Never>?
    private var feedPath: String?
    private(set) var feedFailed = false
    var feedSelected: Bool { feedTask != nil }
    private var probesPaused: Bool {
        return gaming
    }
    private var gameChecks: Task<Void, Never>?
    private var natTask: Task<Void, Never>?
    private var natCooldown: Task<Void, Never>?
    private var nextNAT: ContinuousClock.Instant?
    private var regional = false
    private var regionalUntil: ContinuousClock.Instant?
    private var priorRoute: (String?, String?, String?, String?)?
    private var hadRoute: Bool?
    private var historyDefaults: UserDefaults?
    var pausedForGame: Bool { gaming }
    var canCompareNAT: Bool {
        !probesPaused && !suspended && !inspectingNAT && !auxiliaryBusy &&
        manualRound == nil && path?.status == .satisfied && nextNAT.map { $0 <= .now } != false
    }
    var inspectingNAT: Bool { natTask != nil }
    var hasActiveProbe: Bool { service.refreshing || probing || manualRound != nil || inspectingNAT }
    var assessment: NetworkQualityEvaluator.Assessment {
        NetworkQualityEvaluator.assess(host: snapshot, service: service, session: session.viewing, paused: gaming)
    }
    private var samplingRegion: Bool {
        regional && detail && (regionalUntil.map { $0 > .now } ?? false)
    }
    private var cadence: Int { Self.cadence(detail: detail, gaming: probesPaused, active: foreground && presentationVisible,
                                            regional: samplingRegion) }
    nonisolated static func cadence(detail: Bool, gaming: Bool, active: Bool, regional: Bool = false) -> Int {
        // Zero means event-only. There is deliberately no .seconds(0) timer.
        guard active && !gaming else { return 0 }
        if detail && regional { return 5 }
        return detail ? 60 : 120
    }

    @Published private(set) var systemIPv6: SystemIPv6.Snapshot?
    @Published private(set) var applying = false
    private var probing = false
    private var settingsRead: Task<Void, Never>?
    private var basic: Task<Void, Never>?
    private var deep: Task<Void, Never>?
    private var nextCheck: ContinuousClock.Instant?
    private var lastBasicStart: ContinuousClock.Instant?
    private var nextDeep: ContinuousClock.Instant?
    private var comparison = EgressHistory()
    private var cross: Task<Void, Never>?
    private var nextCross: ContinuousClock.Instant?
    private var scores: [String: NodePerformance] = [:]
    private var lastSwitch: ContinuousClock.Instant?
    private var activation: AnyCancellable?
    private var resignation: AnyCancellable?
    private var guestPath = GuestPath()
    private var auxiliaryBusy = false
    private var sparse: [NetworkSample] = []
    private var guestExpiry: Task<Void, Never>?
    private var sampledAt: ContinuousClock.Instant?
    private var confirmedFailures: Set<String> = []
    private var link: HostNetworkSnapshot.Link = .unknown
    private var nextTrial: ContinuousClock.Instant?
    private var trialNodes: [STUNNode] = []
    private var trialIndex = 0

    // Share observations with diagnostics, but coalesce presentation of
    // hidden cards until the window becomes visible.
    private(set) var snapshot = HostNetworkSnapshot()
    private var presentationVisible = true
    private var needsPresentation = false
    private var visibilityObserver: AnyCancellable?
    private let logger = Logger(subsystem: "com.lsjop.helldivers2fx.native.phase1", category: "host-network")
    private var monitor: NWPathMonitor?
    private var networkSettingsStore: SCDynamicStore?
    private var settingsSnapshot: NSDictionary?
    private var changeDebounce: Task<Void, Never>?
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
    private lazy var geoIP = UDPExitGeoIP.bundled()
    @Published private(set) var selectedRegion = UserDefaults.standard.string(forKey: "DashboardSTUNRegion")
    private var currentNode: STUNNode?
    private var socket: HostNetworkProbe.Socket?
    private var cachedLocation: (address: String, expires: ContinuousClock.Instant, result: UDPExitLocation?)?
    private var triedNodes: Set<String> = []
    private var consecutiveFailures = 0
    private var nextAttempt: ContinuousClock.Instant?
    private var backoffSeconds = 15
    private var lastWorkingNode: STUNNode?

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
        changeSelection()
    }

    private func changeSelection() {
        guard regional && !gaming else { return }
        regionalUntil = .now + .seconds(90)
        lastWorkingNode = nil
        guard monitor != nil, !suspended, path?.status != .unsatisfied,
              let node = STUNNode.order(nodes, region: selectedRegion, location: nil).first else { return }
        // Changing measurement endpoints preserves DNS, egress and service checks.
        triedNodes.removeAll()
        nextAttempt = nil
        backoffSeconds = 15
        if node != currentNode {
            manualRound?.cancel()
            manualRound = nil
            activeRound = nil
            sampledAt = nil
            useNode(node)
        }
        reschedule()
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
            changeSelection()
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
            STUNRateLimit.readyAt(node) ?? now)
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

    private func presentChange() {
        if presentationVisible { objectWillChange.send() } else { needsPresentation = true }
    }

    func selectHistory(_ date: Date?) {
        session.select(date)
        presentChange()
    }

    func markIncident() {
        session.mark(.manual)
        presentChange()
        guard feed != nil, let path = feedPath else { return }
        Task.detached(priority: .utility) { _ = NetworkCenterClient.mark(path) }
    }

    private func observeEnvironment(_ value: NetworkEnvironmentDetector) {
        let route = (value.primary, value.primary6, value.gateway, value.gateway6)
        if let priorRoute, priorRoute != route, hadRoute == true { session.mark(.route) }
        priorRoute = route
        if environment != value {
            environment = value
            presentChange()
        }
    }

    /// A local recorder is optional. Its availability never determines
    /// the launcher's own game state or blocks independent diagnostics.
    func selectFeed(_ url: URL?) {
        feedTask?.cancel()
        feedTask = nil
        feedPath = nil
        feed = nil
        feedFailed = false
        defer { presentChange() }
        guard let url else { return }
        guard url.isFileURL, url.host?.isEmpty != false, url.lastPathComponent == "dashboard.json" else {
            feedFailed = true
            return
        }
        let file = url.path
        feedTask = Task { [weak self] in
            while !Task.isCancelled, self != nil {
                let next = await Task.detached(priority: .utility) { NetworkCenterClient.read(file) }.value
                guard !Task.isCancelled else { return }
                if self?.feedPath == nil {
                    guard next != nil else {
                        self?.feedTask = nil
                        self?.feedFailed = true
                        self?.presentChange()
                        return
                    }
                    self?.feedPath = file
                }
                self?.updateFeed(next)
                do { try await Task.sleep(for: .seconds(5), tolerance: .milliseconds(250)) } catch { return }
            }
        }
    }

    private func updateFeed(_ next: NetworkCenterClient.Frame?) {
        guard feed != next else { return }
        feedFailed = next == nil
        if let next { session.accept(next, at: Date()) }
        feed = next
        presentChange()
    }

    /// The exact same dispatcher supplies both cards. At most two game
    /// services are in flight. The public catalogue cannot launch UDP.
    private func checkServices(deep: Bool, manual: Bool) {
        guard gameChecks == nil, !gaming, !suspended else { return }
        let items = service.reserve(profile: GameServiceCatalog.bundled, detail: detail, deep: deep, manual: manual)
        guard !items.isEmpty else { return }
        let id = epoch
        presentChange()
        gameChecks = Task { [weak self] in
            var pending = items.sorted { lhs, rhs in
                func priority(_ id: String) -> Int { id == "hdapi" ? 0 : id == "steam" ? 1 : 2 }
                return priority(lhs.id) < priority(rhs.id)
            }
            await withTaskGroup(of: GameServiceSample.self) { group in
                for _ in 0..<min(2, pending.count) {
                    let item = pending.removeFirst()
                    group.addTask(priority: .utility) { await GameServiceMonitor.probe(item) }
                }
                for await reading in group {
                    guard let self, self.epoch == id, !Task.isCancelled, !self.gaming else { group.cancelAll(); return }
                    let wasFailing = self.service.repeatedFailure
                    self.service.record(reading)
                    if !wasFailing && self.service.repeatedFailure { self.session.mark(.service, at: reading.at) }
                    self.presentChange()
                    if !pending.isEmpty {
                        let next = pending.removeFirst()
                        group.addTask(priority: .utility) { await GameServiceMonitor.probe(next) }
                    }
                }
            }
            guard let self, self.epoch == id, !Task.isCancelled else { return }
            self.gameChecks = nil
            self.service.refreshing = false
            self.presentChange()
        }
    }

    func compareNAT() {
        guard canCompareNAT else { return }
        nextNAT = .now + .seconds(60)
        natCooldown?.cancel()
        natCooldown = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            self?.presentChange()
        }
        let id = epoch
        let targets = globalNodes
        natTask = Task { [weak self] in
            let report = await NATBehaviorDetector.inspect(nodes: targets)
            guard let self, self.epoch == id, !Task.isCancelled, !self.gaming else { return }
            self.nat = report
            self.natTask = nil
            self.presentChange()
        }
        presentChange()
    }

    func setRegional(_ selected: Bool) {
        guard regional != selected else { return }
        regional = selected
        regionalUntil = selected ? .now + .seconds(90) : nil
        if selected && !gaming { changeSelection() }
        else if !selected && !gaming { returnToDefaultSampler() }
    }

    func sampleRegion() {
        guard regional, !gaming else { return }
        regionalUntil = .now + .seconds(90)
        changeSelection()
        requestSample()
    }

    private func returnToDefaultSampler() {
        regionalUntil = nil
        guard monitor != nil, !suspended, path?.status != .unsatisfied else { return }
        if let node = globalNodes.first, node != currentNode {
            manualRound?.cancel()
            activeRound = nil
            manualRound = nil
            useNode(node)
        }
        reschedule()
    }

    func recordGuest(_ status: HostNetworkStatus?) {
        guard status != guestStatus || status != snapshot.guest || guestPath.checkedAt != nil else { return }
        guestStatus = status
        guestPath = .init()
        guestExpiry?.cancel()
        publish(snapshot)
    }

    func setPresentationVisible(_ visible: Bool) {
        let changed = presentationVisible != visible
        presentationVisible = visible
        if changed {
            if visible { expireStale() } else { cancelExtras(); stopSampling() }
            reschedule()
        }
        if visible && needsPresentation {
            needsPresentation = false
            objectWillChange.send()
        }
    }
    private var loop: Task<Void, Never>?
    private var workspaceObservers: [NSObjectProtocol] = []
    private(set) var behaviorAttributes: Bool?
    private var needsNATCheck = true

    func start(persist: Bool = false) {
        guard monitor == nil else { return }
        if persist {
            historyDefaults = .standard
            session.load(.standard)
        }
        if let file = ProcessInfo.processInfo.environment["HD2_NETWORK_FEED"], file.hasPrefix("/") {
            selectFeed(URL(fileURLWithPath: file))
        }
        syncSettings()
        if let app = NSApp {
            foreground = app.isActive
            setPresentationVisible(app.occlusionState.contains(.visible))
            activation = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
                .sink { [weak self] _ in MainActor.assumeIsolated { self?.focus(true) } }
            resignation = NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
                .sink { [weak self] _ in MainActor.assumeIsolated { self?.focus(false) } }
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
        natCooldown?.cancel()
        nextNAT = nil
        feedTask?.cancel()
        feedTask = nil
        feed = nil
        feedFailed = false
        feedPath = nil
        activation = nil
        resignation = nil
        visibilityObserver = nil
        settingsRead?.cancel()
        settingsRead = nil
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
        settingsSnapshot = nil
        changeDebounce?.cancel()
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach { center.removeObserver($0) }
        workspaceObservers.removeAll()
    }


    #if DEBUG
    func previewSetting(_ status: SystemIPv6.Status) {
        systemIPv6 = .init(status: status, canRestore: status == .disabled || status == .mixed)
    }

    func configureProbeFixture(ipv6Only: Bool) {
        var sample = HostNetworkSnapshot()
        for _ in 0..<2 {
            sample.ipv4.record(ipv6Only ? .rejected(.noRoute) : .passed(), kind: .ipv4, now: .now, date: Date())
            sample.udp.record(.passed(rtt: 100), kind: .udp, now: .now, date: Date())
        }
        publish(sample, log: false)
    }
    #endif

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
        let keys = [kSCEntNetProxies, kSCEntNetIPv4, kSCEntNetIPv6, kSCEntNetDNS].compactMap {
            SCDynamicStoreKeyCreateNetworkGlobalEntity(nil, kSCDynamicStoreDomainState, $0)
        }
        let patterns = ["(Setup|State):/Network/Service/[^/]+/(DNS|IPv[46]|PPP|Proxies|VPN|IPSec)",
                        "State:/Network/Interface/[^/]+/(AirPort|Link|IPv[46])"]
        guard SCDynamicStoreSetNotificationKeys(store, keys as CFArray, patterns as CFArray),
              SCDynamicStoreSetDispatchQueue(store, .main) else { return }
        networkSettingsStore = store
        settingsSnapshot = Self.routeSettings(store)
    }

    private static func routeSettings(_ store: SCDynamicStore) -> NSDictionary? {
        let patterns = ["State:/Network/Global/(DNS|IPv[46]|Proxies)",
                        "(Setup|State):/Network/Service/[^/]+/(DNS|IPv[46]|PPP|Proxies|VPN|IPSec)",
                        "State:/Network/Interface/[^/]+/(AirPort|Link|IPv[46])"]
        guard let values = SCDynamicStoreCopyMultiple(store, nil, patterns as CFArray) as? [String: Any] else { return nil }
        return effectiveSettings(values)
    }

    // A private VM may come and go without changing the Mac default route.
    // Keep DNS, VPN, proxy, explicit routes and the primary interface in scope.
    nonisolated static func effectiveSettings(_ values: [String: Any]) -> NSDictionary {
        let primary = Set(["IPv4", "IPv6"].compactMap {
            (values["State:/Network/Global/" + $0] as? [String: Any])?["PrimaryInterface"] as? String
        })
        guard !primary.isEmpty else { return values as NSDictionary }
        return values.filter { key, value in
            let parts = key.split(separator: "/")
            guard parts.count == 5, parts[0] == "State:", ["Link", "IPv4", "IPv6"].contains(parts.last) else { return true }
            let fields = value as? [String: Any] ?? [:]
            let device = parts[2] == "Interface" ? String(parts[3]) : fields["InterfaceName"] as? String
            guard let device, !primary.contains(device),
                  device.hasPrefix("bridge") || device.hasPrefix("vmenet") else { return true }
            return ["Router", "AdditionalRoutes", "ExcludedRoutes", "OverridePrimary"].contains { fields[$0] != nil }
        } as NSDictionary
    }

    private func networkSettingsChanged() {
        guard monitor != nil, !suspended, let store = networkSettingsStore else { return }
        changeDebounce?.cancel()
        changeDebounce = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard let self, !self.suspended, self.networkSettingsStore === store else { return }
            let current = Self.routeSettings(store)
            guard current != self.settingsSnapshot else {
                self.syncSettings()
                return
            }
            self.settingsSnapshot = current
            self.lastWorkingNode = nil
            self.restart(after: .zero)
        }
    }

    private func pathChanged(_ next: NWPath, monitorID id: UUID) {
        guard id == monitorID, path != next else { return }
        let first = path == nil
        if let prior = path, let store = networkSettingsStore, let old = settingsSnapshot,
           next.status == prior.status, next.isExpensive == prior.isExpensive,
           next.isConstrained == prior.isConstrained, next.supportsDNS == prior.supportsDNS,
           next.supportsIPv4 == prior.supportsIPv4, next.supportsIPv6 == prior.supportsIPv6,
           next.gateways == prior.gateways,
           [NWInterface.InterfaceType.wiredEthernet, .wifi, .cellular, .other].allSatisfy({
               prior.usesInterfaceType($0) == next.usesInterfaceType($0)
           }), Self.routeSettings(store) == old {
            path = next
            syncSettings()
            return
        }
        path = next
        let online = next.status == .satisfied
        if next.status != .requiresConnection {
            if let hadRoute, hadRoute != online { session.mark(online ? .online : .offline) }
            self.hadRoute = online
        }
        if let store = networkSettingsStore { settingsSnapshot = Self.routeSettings(store) }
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

    func setGaming(_ value: Bool, running: Bool? = nil) {
        if session.observe(running: running, defaults: historyDefaults) { presentChange() }
        guard value != gaming else { return }
        gaming = value
        if value {
            cancelExtras()
            stopSampling()
            service = .init()
            nat = nil
            presentChange()
            regionalUntil = nil
            forgetGuestEvidence()
        } else {
            expireStale()
            returnToDefaultSampler()
        }
        reschedule()
    }

    private func stopSampling() {
        manualRound?.cancel()
        manualRound = nil
        activeRound = nil
        loop?.cancel()
        loop = nil
        socket?.close()
        socket = nil
        health = .init()
        sampledAt = nil
    }

    func setDetail(_ value: Bool) {
        guard detail != value else { return }
        detail = value
        reschedule()
    }

    private func focus(_ active: Bool) {
        foreground = active
        if active { expireStale(); syncSettings() }
        else { cancelExtras(); stopSampling() }
        reschedule()
    }

    private func syncSettings() {
        guard !applying else { return }
        settingsRead?.cancel()
        settingsRead = Task { [weak self] in
            let (live, network) = await Task.detached(priority: .utility) {
                (SystemIPv6.read(), NetworkEnvironmentDetector.read())
            }.value
            guard let self, !Task.isCancelled, !self.applying else { return }
            self.observeEnvironment(network)
            let changed = self.systemIPv6.map { $0.services != live.services } ?? false
            if self.systemIPv6 != live { self.systemIPv6 = live }
            self.settingsRead = nil
            if changed, self.monitor != nil { self.restart(after: .milliseconds(350)) }
        }
    }

    func applyIPv6(_ action: SystemIPv6.Action) {
        guard let expected = systemIPv6, !applying, !gaming, monitor != nil else { return }
        settingsRead?.cancel()
        applying = true
        Task { [weak self] in
            // Never cancel a transaction between commit and readback.
            let live = await Task.detached(priority: .userInitiated) {
                SystemIPv6.apply(action, expected: expected)
            }.value
            guard let self else { return }
            self.systemIPv6 = live
            self.applying = false
            if self.monitor != nil, !self.suspended {
                self.lastBasicStart = nil
                self.restart(after: .milliseconds(350), reread: false)
            }
        }
    }

    func finishGuest(_ value: GuestPath) {
        guestPath = value
        guestStatus = value.status
        publish(snapshot)
        guestExpiry?.cancel()
        guestExpiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(300)) } catch { return }
            self?.recordGuest(.unverified)
        }
    }

    private func forgetGuestEvidence() {
        if guestStatus != nil {
            guestExpiry?.cancel()
            guestPath = .init()
            guestStatus = .unverified
            publish(snapshot)
        }
    }

    func refreshNow(inspectNAT: Bool = false) {
        guard !probesPaused else { return }
        if inspectNAT { needsNATCheck = true }
        syncSettings()
        guard !suspended, path?.status == .satisfied || path?.status == .requiresConnection else { return }
        runChecks(force: true)
        requestSample()
    }

    // Immediate measurement and timer ticks share one in-flight request.
    // Neither a duplicate click nor a replaced timer can cancel it.
    private func requestSample() {
        guard !gaming, natTask == nil, manualRound == nil, activeRound == nil, currentNode != nil else { return }
        let id = epoch
        manualRound = Task { [weak self] in
            guard let self, self.epoch == id, !Task.isCancelled else { return }
            await self.runRound(epoch: id)
            if !Task.isCancelled, self.epoch == id {
                self.manualRound = nil
                self.presentChange()
            }
        }
    }

    #if DEBUG
    func reviewSample() {
        guard !suspended, path?.status == .satisfied else { return }
        requestSample()
    }
    #endif

    /// The Guest must use a different endpoint from the live sampler. Wait
    /// outside the SSH transaction for any on-demand host comparison to finish.
    func awaitGuestReference() async throws {
        await cross?.value
        try Task.checkCancellation()
        let now = ContinuousClock.now
        let other = globalNodes.filter { $0 != currentNode }
        if let first = other.map({ STUNRateLimit.readyAt($0) ?? now }).min(), first > now,
           first <= now + .seconds(7) {
            try await ContinuousClock().sleep(until: first)
        }
    }

    func runDeepChecks() {
        guard !probesPaused, !suspended, !inspectingNAT, deep == nil, path?.status == .satisfied,
              nextDeep.map({ $0 <= .now }) != false else { return }
        runChecks(force: true, expanded: true)
        nextDeep = .now + .seconds(30)
        let id = epoch
        deep = Task { [weak self] in
            guard let self else { return }
            let (login, network) = await NetworkPathChecks.steam()
            guard !Task.isCancelled, id == self.epoch else { return }
            var updated = self.snapshot
            updated.paths.steamLogin = login
            updated.paths.steamNetwork = network
            updated.paths.servicesAt = Date()
            self.publish(updated)
            self.deep = nil
            self.probing = self.basic != nil || self.cross != nil
        }
        probing = true
    }

    /// Allow-listed export only. No addresses, FQDNs, device identifiers,
    /// player names, credentials, interface names or user-supplied strings.
    var redactedReport: Data {
        let selected = session.viewing
        let events = selected?.events ?? session.recorder.events
        let observations = service.readings.values.map { item -> [String: Any] in
            var data: [String: Any] = ["target": item.id, "result": item.result.rawValue, "time": item.at.timeIntervalSince1970]
            if let ms = item.connectMS { data["connectMS"] = ms }
            if let code = item.http { data["http"] = code }
            if let ms = item.dnsMS { data["dnsMS"] = ms }
            if let ms = item.tcpMS { data["tcpMS"] = ms }
            if let ms = item.tlsMS { data["tlsMS"] = ms }
            return data
        }.sorted { ($0["target"] as? String ?? "") < ($1["target"] as? String ?? "") }
        let networkMode = "standard"
        var output: [String: Any] = [
            "schema": 1, "at": Date().timeIntervalSince1970, "clock": "Unix seconds",
            "currentHost": ["link": String(describing: snapshot.link), "UDP": (snapshot.link == .offline ? .unverified : snapshot.udp.status).rawValue,
                            "mode": networkMode, "filtering": "unknown",
                            "mapping": nat?.comparison.rawValue ?? "insufficient"],
            "currentServices": observations,
            "events": events.map { ["at": $0.at.timeIntervalSince1970, "kind": $0.kind.rawValue] as [String: Any] }
        ]
        if let feed {
            if let n = feed.nasOK, let total = feed.nasTotal {
                var sample: [String: Any] = ["ok": n, "total": total, "asOfFrame": feed.at]
                if let offset = feed.offsetMS, let uncertainty = feed.uncertaintyMS {
                    sample["offsetMS"] = offset
                    sample["uncertaintyMS"] = uncertainty
                }
                output["nas"] = sample
            }
            if let code = feed.wanCode, feed.wanObserved == true {
                output["observedWAN"] = ["code": code, "scope": "router", "addressClass": feed.wanSpace ?? "unknown"] as [String: Any]
            }
            if let rx = feed.rxBytes, let tx = feed.txBytes {
                output["recentUDP"] = ["rxBytes": rx, "txBytes": tx, "scope": "forwarder", "at": feed.at] as [String: Any]
            }
        }
        if let selected {
            var record: [String: Any] = ["start": selected.start.timeIntervalSince1970, "count": selected.count,
                                         "observedHostOutages": selected.interruptions, "source": selected.source?.rawValue ?? "unknown"]
            if let end = selected.end { record["end"] = end.timeIntervalSince1970 }
            if let mean = selected.mean { record["meanMS"] = mean }
            if let p95 = selected.p95 { record["p95MS"] = p95 }
            if let max = selected.maximum { record["maxMS"] = max }
            if let jitter = selected.jitter { record["jitterMS"] = jitter }
            record["observedAnomalies"] = selected.anomalies
            if let loss = selected.loss { record["lossPercent"] = loss }
            output["session"] = record
        }
        if let feed, let total = feed.nasTotal, let ok = feed.nasOK {
            var nas: [String: Any] = ["at": feed.at, "current": total, "reachable": ok, "scope": "NAS"]
            if let offset = feed.offsetMS { nas["offsetMS"] = offset }
            if let tolerance = feed.uncertaintyMS { nas["uncertaintyMS"] = tolerance }
            output["independentProbes"] = nas
        }
        return (try? JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }

    var diagnosticSummary: String {
        ["- Host IPv4: \(snapshot.ipv4.status.rawValue)",
         "- DNS: \(snapshot.paths.dns.rawValue), HTTPS: \(snapshot.paths.https.rawValue)",
         "- IPv6: \(snapshot.paths.ipv6.rawValue)",
         "- Host UDP: \(snapshot.udp.status.rawValue), sent: \(snapshot.metrics.sent)",
         "- Guest probes: \(guestStatus?.rawValue ?? "unverified")",
         "- NAT filtering, game path and multiplayer: unverified"].joined(separator: "\n")
    }

    private func cancelExtras() {
        let wasChecking = hasActiveProbe
        gameChecks?.cancel()
        gameChecks = nil
        service.cancel()
        natTask?.cancel()
        natTask = nil
        if wasChecking { presentChange() }
        cross?.cancel()
        cross = nil
        basic?.cancel()
        basic = nil
        deep?.cancel()
        deep = nil
        if probing { probing = false }
    }

    private func invalidate() {
        epoch = UUID()
        changeDebounce?.cancel()
        changeDebounce = nil
        sampledAt = nil
        sparse.removeAll()
        auxiliaryBusy = false
        cancelExtras()
        settingsRead?.cancel()
        service.invalidate()
        health = .init()
        nat = nil
        markBoundary()
        forgetGuestEvidence()
        link = .unknown
        history = .init()
        comparison = EgressHistory()
        nextCross = nil
        nextDeep = nil
        scores.removeAll()
        confirmedFailures.removeAll()
        nextCheck = nil
        nextTrial = nil
        lastSwitch = nil
        trialNodes.removeAll()
        trialIndex = 0
        currentNode = nil
        socket?.close()
        socket = nil
        cachedLocation = nil
        triedNodes.removeAll()
        consecutiveFailures = 0
        nextAttempt = nil
        backoffSeconds = 15
        manualRound?.cancel()
        manualRound = nil
        loop?.cancel()
        activeRound = nil
        behaviorAttributes = nil
        needsNATCheck = true
        publish(HostNetworkSnapshot(), log: false)
    }

    private func restart(after delay: Duration, reread: Bool = true) {
        invalidate()
        if reread { syncSettings() }
        guard let path else { return }
        if path.status == .unsatisfied {
            link = .offline
            let offline = HostNetworkObservation.offline(at: Date())
            publish(.init(ipv4: offline, udp: offline))
            return
        }
        link = path.usesInterfaceType(.wiredEthernet) ? .ethernet :
            path.usesInterfaceType(.wifi) ? .wifi : .other
        currentNode = samplingRegion ? STUNNode.order(nodes, region: selectedRegion, location: nil).first : globalNodes.first
        publish(.init(ipv4: .checking, udp: currentNode == nil ? .init() : .checking, probeNode: currentNode?.id), log: false)
        reschedule(after: delay)
    }

    private func reschedule(after delay: Duration = .zero) {
        loop?.cancel()
        guard cadence > 0, !suspended, let path, path.status != .unsatisfied else { return }
        let id = epoch
        loop = Task { [weak self] in
            var next = ContinuousClock.now + delay
            while !Task.isCancelled {
                do { try await ContinuousClock().sleep(until: next, tolerance: .milliseconds(50)) } catch { return }
                guard let self, id == self.epoch, self.cadence > 0 else { return }
                if self.regionalUntil != nil && !self.samplingRegion {
                    self.returnToDefaultSampler()
                    return
                }
                self.expireStale()
                self.runChecks(force: false)
                let now = ContinuousClock.now
                if self.sampledAt.map({ $0 + .seconds(self.cadence) <= now }) != false,
                   self.manualRound == nil, self.activeRound == nil {
                    // The timer may be replaced on a visibility change. Keep
                    // the actual socket round alive until its path changes.
                    self.requestSample()
                    await self.manualRound?.value
                }
                guard !Task.isCancelled, id == self.epoch else { return }
                let due = self.sampledAt.map { $0 + .seconds(self.cadence) } ?? now
                next = max(now + .seconds(1), due)
                if let node = self.currentNode { next = max(next, self.readyAt(node, now: now)) }
                if let retry = self.nextAttempt { next = max(next, retry) }
                // A slow custom endpoint must not suppress system rechecks.
                if !self.gaming && self.foreground && self.presentationVisible,
                   self.nextCheck == nil, let recent = self.lastBasicStart, recent + .seconds(5) > now {
                    next = min(next, recent + .seconds(5))
                }
                if !self.gaming && self.foreground && self.presentationVisible,
                   let check = self.nextCheck, check > now { next = min(next, check) }
                next = min(next, now + .seconds(self.detail ? 60 : 120))
            }
        }
    }

    private func expireStale() {
        var value = snapshot
        let now = Date()
        if service.expire(at: now) { presentChange() }
        if let at = nat?.at, now.timeIntervalSince(at) > 300 { nat = nil; presentChange() }
        if let at = value.paths.servicesAt, now.timeIntervalSince(at) > 300 {
            value.paths.steamLogin = .unverified
            value.paths.steamNetwork = .unverified
            value.paths.servicesAt = nil
        }
        if !gaming && !probing && value.udp.status == .checking && currentNode == nil { value.udp = .init() }
        if value.ipv4.status == .checking && (gaming || (!probing && !foreground)) { value.ipv4 = .init() }
        if let at = value.paths.checkedAt, now.timeIntervalSince(at) > 360 {
            value.paths.domesticHTTPS = nil
            value.paths.internationalHTTPS = nil
            value.paths.https = .unverified
            value.paths.ipv4 = .unverified
            value.paths.checkedAt = nil
            value.ipv4 = .init()
        }
        if let at = value.paths.v6At, now.timeIntervalSince(at) > 360 {
            value.paths.v6At = nil
            value.paths.ipv6Country = nil
            value.paths.ipv6 = .unverified
            value.paths.hasGlobalIPv6 = false
        }
        if let at = value.paths.dnsAt, now.timeIntervalSince(at) > 360 {
            value.paths.dns = .unverified
            value.paths.dnsAt = nil
        }
        if let at = value.paths.domesticUDPAt, now.timeIntervalSince(at) > 360 {
            value.paths.domesticUDP = nil
            value.paths.domesticUDPAt = nil
        }
        value.paths.expireReferences(at: now)
        let period = max(cadence, currentNode?.minimumIntervalSeconds ?? 5)
        value.udp.expire(at: .now, after: .seconds(max(40, 3 * period)))
        if let at = value.probeAt, now.timeIntervalSince(at) > Double(max(60, 3 * period)) {
            value.metrics = .init()
            value.latency = nil
            value.exitCountry = nil
            markBoundary()
            value.probeAt = nil
        }
        publish(value)
    }

    private func markBoundary() {
        routeRevision += 1
        sparse.removeAll()
        rating = .unknown
        candidateRating = nil
    }

    private func useNode(_ node: STUNNode) {
        guard node != currentNode else { return }
        currentNode = node
        health = .init()
        trialNodes.removeAll()
        trialIndex = 0
        nextTrial = .now + .seconds(45)
        socket?.close()
        socket = nil
        consecutiveFailures = 0
        needsNATCheck = true
        behaviorAttributes = nil
        markBoundary()
        var next = snapshot
        if next.udp.status != .passed { next.udp = .checking }
        next.metrics = .init()
        next.latency = nil
        next.exitCountry = nil
        next.probeNode = node.id
        publish(next)
    }

    private func runChecks(force: Bool, expanded: Bool = false) {
        guard !probesPaused, force || (foreground && presentationVisible) else { return }
        checkServices(deep: expanded, manual: force)
        // The public website, egress and regional cross-checks are optional controls.
        guard expanded else { return }
        let id = epoch
        if cross == nil, nextCross.map({ $0 <= .now }) != false,
           force || nextCheck.map({ $0 <= .now }) != false {
            nextCross = .now + .seconds(30)
            cross = Task { [weak self] in
                guard let self else { return }
                await self.crossCheck(id: id)
                guard !Task.isCancelled, self.epoch == id else { return }
                self.cross = nil
                self.probing = self.basic != nil || self.deep != nil
            }
            probing = true
        }
        guard basic == nil, lastBasicStart.map({ $0 + .seconds(5) <= .now }) != false,
              force || nextCheck.map({ $0 <= .now }) != false else { return }
        lastBasicStart = .now
        let v6 = path?.supportsIPv6 == true
        basic = Task { [weak self] in
            guard let self, !Task.isCancelled, id == self.epoch else { return }
            async let dns: Void = self.updateDNS(id)
            async let https: Void = self.updateHTTPS(id)
            async let ipv6: Void = self.updateIPv6(id, supported: v6)
            _ = await (dns, https, ipv6)
            guard !Task.isCancelled, id == self.epoch else { return }
            let paths = self.snapshot.paths
            self.nextCheck = .now + .seconds(paths.ipv4.failedCheck || paths.dns.failedCheck ? 60 : 300)
            self.basic = nil
            self.probing = self.deep != nil || self.cross != nil
        }
        probing = true
    }

    private func updateDNS(_ id: UUID) async {
        let result = await NetworkPathChecks.dns()
        guard !Task.isCancelled, id == epoch else { return }
        var updated = snapshot
        updated.paths.dns = result
        updated.paths.dnsAt = Date()
        publish(updated)
    }

    private func updateIPv6(_ id: UUID, supported: Bool) async {
        await settingsRead?.value
        guard !Task.isCancelled, id == epoch else { return }
        let report = await NetworkPathChecks.v6(disabled: systemIPv6?.status == .disabled,
                                                supportsV6: supported, geo: geoIP)
        guard !Task.isCancelled, id == epoch else { return }
        var updated = snapshot
        updated.paths.ipv6 = report.paths.ipv6
        updated.paths.ipv6Country = report.paths.ipv6Country
        updated.paths.hasGlobalIPv6 = report.paths.hasGlobalIPv6
        updated.paths.v6At = report.paths.v6At
        publish(updated)
    }

    private func updateHTTPS(_ id: UUID) async {
        let report = await NetworkPathChecks.https(geo: geoIP)
        guard !Task.isCancelled, id == epoch else { return }
        for (key, address) in report.exits where comparison.confirmedChange(key: key, value: address) {
            // Rotating HTTPS exits don't invalidate real STUN samples.
            trialNodes.removeAll()
            nextTrial = nil
        }
        var updated = snapshot
        let paths = report.paths
        updated.paths.https = paths.https
        updated.paths.ipv4 = paths.ipv4
        updated.paths.internationalHTTPS = paths.internationalHTTPS
        updated.paths.domesticHTTPS = paths.domesticHTTPS
        updated.paths.domesticTCP = paths.domesticTCP
        updated.paths.internationalTCP = paths.internationalTCP
        updated.paths.checkedAt = paths.checkedAt
        let reason: HostProbeReason = switch paths.ipv4 {
        case .timeout: .timeout
        case .dns: .dns
        case .noRoute: .noRoute
        default: .endpoint
        }
        updated.ipv4 = .init()
        if paths.ipv4 == .passed {
            updated.ipv4.record(.passed(), kind: .ipv4, now: .now, date: Date())
        } else if paths.ipv4.failedCheck {
            updated.ipv4 = .failed(reason)
        }
        publish(updated)
    }

    private func crossCheck(id: UUID) async {
        // Compare destinations separately. The global fallback can be
        // routed domestically even when the primary exits through Hong Kong.
        let domestic = enabledNodes.filter { $0.country == "CN" }
        if currentNode?.country != "CN" {
            for node in domestic.prefix(2) {
                guard !Task.isCancelled, epoch == id else { return }
                guard let result = await probeOther(node, epoch: id),
                      let route = result.verifiedRoute else { continue }
                var updated = snapshot
                updated.paths.domesticUDP = geoIP?.country(route.address)
                updated.paths.domesticUDPAt = Date()
                publish(updated)
                break
            }
        }
        for node in globalNodes.prefix(2) where node != currentNode {
            guard !Task.isCancelled, epoch == id else { return }
            guard let result = await probeOther(node, epoch: id),
                  let route = result.verifiedRoute else { continue }
            var updated = snapshot
            updated.paths.recordReference(node, country: geoIP?.country(route.address), at: Date())
            publish(updated)
        }
    }

    private func probeOther(_ node: STUNNode, epoch id: UUID) async -> HostProbeOutcome? {
        guard !gaming, !inspectingNAT, !auxiliaryBusy, !Task.isCancelled, epoch == id, node != currentNode,
              STUNRateLimit.reserve(node, extra: .milliseconds(1400)) else { return nil }
        auxiliaryBusy = true
        defer { if epoch == id { auxiliaryBusy = false } }
        let test = HostNetworkProbe.Socket((node.host, node.port), node: node)
        defer { test.close() }
        let result = await test.probe()
        guard !Task.isCancelled, epoch == id else { return nil }
        scores[node.id, default: .init()].append(result)
        observeEndpoint(node, result)
        return result
    }

    private func observeEndpoint(_ node: STUNNode, _ result: HostProbeOutcome) {
        if result.verifiedRoute != nil {
            confirmedFailures.removeAll()
            var next = snapshot
            next.udp.record(.passed(), kind: .udp, now: .now, date: Date())
            publish(next)
        } else if result == .rejected(.noReply) || result == .rejected(.noRoute) {
            confirmedFailures.insert(node.provider)
        }
    }

    private func locationFor(_ country: String) -> UDPExitLocation? {
        guard let center = geoIP?.centers[country], center.count == 2 else { return nil }
        return .init(country: country, latitude: center[0], longitude: center[1])
    }

    private func trial(epoch id: UUID) async {
        guard samplingRegion, selectedRegion == nil, !gaming, foreground, presentationVisible, detail,
              let node = currentNode, let exit = snapshot.paths.internationalUDP ?? snapshot.paths.internationalHTTPS ?? cachedLocation?.result?.country,
              let primary = scores[node.id]?.score, nextTrial.map({ $0 <= .now }) != false else { return }
        if trialNodes.isEmpty {
            let nearest = cachedLocation?.result.map {
                STUNNode.order(enabledNodes, region: nil, location: $0, countryCenters: geoIP?.centers ?? [:])
            } ?? []
            let targets = [exit, snapshot.paths.internationalHTTPS].compactMap { $0 } +
                (["CN", "HK", "TW"].contains(exit) ? ["JP", "SG"] : nearest.compactMap(\.country))
            var seen = Set<String>()
            trialNodes = Array(targets.compactMap { country -> STUNNode? in
                guard country != node.country, seen.insert(country).inserted else { return nil }
                let options = enabledNodes.filter { $0.country == country && (!$0.runtimeAdmission || country == exit) }
                return options.min { (scores[$0.id]?.failures ?? 0) < (scores[$1.id]?.failures ?? 0) }
            }.prefix(3))
            trialIndex = 0
        }
        guard !trialNodes.isEmpty else { nextTrial = .now + .seconds(300); return }
        let candidate = trialNodes[trialIndex % trialNodes.count]
        guard await probeOther(candidate, epoch: id) != nil else { return }
        guard !Task.isCancelled, epoch == id, node == currentNode, selectedRegion == nil,
              !gaming, foreground, detail, samplingRegion, !trialNodes.isEmpty else { return }
        trialIndex += 1
        nextTrial = .now + .seconds(4)
        guard trialIndex >= trialNodes.count * 3 else { return }
        defer { trialNodes.removeAll(); nextTrial = .now + .seconds(300) }
        guard lastSwitch.map({ $0 + .seconds(45) <= .now }) != false else { return }
        var best = primary - max(8, primary * 0.15)
        var winner: STUNNode?
        for alternative in trialNodes {
            guard let score = scores[alternative.id]?.score, score < best else { continue }
            winner = alternative
            best = score
        }
        if let winner {
            lastSwitch = .now
            lastWorkingNode = winner
            useNode(winner)
        }
    }

    private func runRound(epoch id: UUID) async {
        guard !gaming, id == epoch, !Task.isCancelled else { return }
        let now = ContinuousClock.now
        guard activeRound == nil, nextAttempt.map({ $0 <= now }) != false,
              let node = currentNode, readyAt(node, now: now) <= now,
              STUNRateLimit.reserve(node) else { return }
        sampledAt = now
        lastRoundStart = now
        let round = UUID()
        activeRound = round
        defer { if activeRound == round { activeRound = nil } }
        let started = Date()
        if socket == nil { socket = HostNetworkProbe.Socket((node.host, node.port), node: node) }
        guard let socket else { return }
        let outcome = await socket.probe(inspectNAT: needsNATCheck)
        guard id == epoch, !Task.isCancelled, currentNode == node, outcome != .cancelled else { return }
        if needsNATCheck, case .passed(_, let attributes, _) = outcome {
            behaviorAttributes = attributes
            needsNATCheck = false
        }
        record(outcome, started: started)
        guard id == epoch, currentNode == node else { return }
        if consecutiveFailures == 1, !samplingRegion || selectedRegion != STUNNode.customSelection {
            if let backup = globalNodes.first(where: { $0.provider != node.provider }) {
                _ = await probeOther(backup, epoch: id)
            }
        } else if outcome.verifiedRoute != nil { await trial(epoch: id) }
    }

    private func record(_ outcome: HostProbeOutcome, started: Date) {
        guard let node = currentNode else { return }
        scores[node.id, default: .init()].append(outcome)
        var updated = snapshot
        updated.probeAt = started
        updated.probeNode = node.id
        let now = ContinuousClock.now
        let result: NetworkSample.UDP
        if case .passed(let rtt?, _, let route?) = outcome {
            if health.record(route, at: started) { session.mark(.mapping, at: started) }
            if comparison.confirmedChange(key: "udp/" + node.id, value: route.address) {
                // Keep this valid reply. No recursive restart or new requests
                // when a load-balanced endpoint uses multiple public addresses.
                markBoundary()
                epoch = UUID()
                auxiliaryBusy = false
                service.invalidate()
                nat = nil
                manualRound = nil
                cancelExtras()
                nextCross = nil
                nextDeep = nil
                reschedule()
                scores.removeAll()
                trialNodes.removeAll()
                nextTrial = nil
                nextCheck = nil
                forgetGuestEvidence()
                updated.paths = .init()
                updated.ipv4 = .init()
                updated.udp = .init()
            }
            result = .reply(rtt)
            let location = cachedLocation?.address == route.address && cachedLocation.map({ $0.expires > now }) == true
                ? cachedLocation?.result : geoIP?.lookup(route.address)
            cachedLocation = (route.address, now + .seconds(3600), location)
            updated.exitCountry = location?.country
            if node.country == "CN" {
                updated.paths.domesticUDP = location?.country
                updated.paths.domesticUDPAt = started
            }
            updated.paths.recordReference(node, country: location?.country, at: started)
            confirmedFailures.removeAll()
            consecutiveFailures = 0
            backoffSeconds = 15
            nextAttempt = nil
            lastWorkingNode = node
            triedNodes.removeAll()
        } else {
            result = outcome == .rejected(.noReply) ? .failed : .unknown
            consecutiveFailures += 1
            if outcome == .rejected(.noReply) || outcome == .rejected(.noRoute) { confirmedFailures.insert(node.provider) }
            if consecutiveFailures >= 2 {
                updated.exitCountry = nil
                if node.country == "CN" { updated.paths.domesticUDP = nil }
                updated.paths.recordReference(node, country: nil, at: started)
            }
        }
        let reason: HostProbeReason? = switch outcome {
        case .rejected(let reason), .inconclusive(let reason): reason
        default: nil
        }
        let sample = NetworkSample(cycle: NetworkSample.cycle(at: started), at: started, boundary: routeRevision,
                                   udp: result, reason: reason, interval: Double(max(cadence, node.minimumIntervalSeconds ?? 5)))
        history.record(sample)
        // A custom interval can exceed the chart's entire one-hour horizon.
        // Keep only enough extra observations for confidence in that case.
        if sample.interval >= 600 {
            sparse.append(sample)
            if sparse.count > 8 { sparse.removeFirst() }
        }
        updated.udp.expire(at: now, after: max(.seconds(max(40, cadence * 3)), node.interval * 3))
        if let reason, confirmedFailures.count < 2 {
            updated.udp.record(.inconclusive(reason), kind: .udp, now: now, date: started)
        } else {
            updated.udp.record(outcome, kind: .udp, now: now, date: started)
        }
        let minutes = min(60, max(5, (node.minimumIntervalSeconds ?? 5) / 10 + 1))
        var metrics = NetworkMetrics(samples: sparse.isEmpty ? history.samples(endingAt: started, minutes: minutes) : sparse,
                                     boundary: routeRevision, latency: result.latency)
        updated.latency = consecutiveFailures < 3 ? metrics.median : nil
        if rating == .unknown || metrics.rating == .unknown || candidateRating == metrics.rating {
            rating = metrics.rating
        }
        candidateRating = metrics.rating
        metrics.rating = rating
        updated.metrics = metrics
        publish(updated)
        guard consecutiveFailures >= 3 else { return }
        triedNodes.insert(node.id)
        let order = STUNNode.order(samplingRegion ? nodes : globalNodes, region: samplingRegion ? selectedRegion : nil, location: cachedLocation?.result ?? snapshot.paths.internationalHTTPS.flatMap { locationFor($0) },
                                   countryCenters: geoIP?.centers ?? [:])
        let eligible = !samplingRegion || selectedRegion == nil ? (globalNodes + order).filter {
            (scores[$0.id]?.failures ?? 0) < 3 || $0.region == nil
        } : order
        if selectedRegion != node.id,
           let next = STUNNode.fallback(after: node, tried: triedNodes, order: eligible) {
            logger.info("STUN fallback after repeated failures")
            useNode(next)
        } else {
            triedNodes.removeAll()
            socket?.close()
            socket = nil
            health = .init()
            nextAttempt = now + .seconds(backoffSeconds)
            backoffSeconds = min(300, backoffSeconds * 2)
        }
    }

    private func publish(_ observation: HostNetworkSnapshot, log: Bool = true) {
        var updated = observation
        updated.guest = guestStatus
        updated.fx = guestPath
        updated.link = link
        guard updated != snapshot else { return }
        if log && (snapshot.ipv4.status != updated.ipv4.status || snapshot.udp.status != updated.udp.status) {
            logger.info("Host IPv4=\(updated.ipv4.status.rawValue, privacy: .public) UDP=\(updated.udp.status.rawValue, privacy: .public)")
        }
        if presentationVisible { objectWillChange.send() }
        else { needsPresentation = true }
        snapshot = updated
    }
}

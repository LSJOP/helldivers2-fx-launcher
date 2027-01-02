#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Foundation
import Network
import Combine

@main struct HostNetworkChecks {
    static func main() async throws {
        try checkCatalogAndServices()
        try checkPlayerProjection()
        try await checkOptInFeed()
        checkNATAndInterfaces()
        checkHiddenUpdates()
        checkStateMatrix()
        checkPublicExitEvidence()
        checkHistory()
        try checkEgress()
        checkCadenceAndStats()
        checkLifecycle()
        checkObservationHistory()
        try checkRegionalOrder()
        try checkRuntimeCatalog()
        checkGeoIP()
        try await checkUDP()
        print("PASS host network evidence, ring history, regional fallback, local GeoIP, and reused IPv4 STUN socket")
    }

    static func checkCatalogAndServices() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: "Resources/game-network-v1.json"))
        let manifest = GameServiceCatalog.validated(data)!
        precondition(manifest.candidates.count == 6)
        precondition(manifest.group(for: "API.live.prod.thehelldiversgame.com.") == "game")
        precondition(manifest.group(for: "service.signalr.net") == "notify")
        precondition(manifest.group(for: "west.cloudapp.azure.com") == "azure")
        for invalid in ["thehelldiversgame.com", "playfabapi.com", "unrelated.azure.com", "evilsteamserver.net",
                        "foo.steamserver.net.com", "user@a.playfabapi.com", "*.thehelldiversgame.com", "10.0.0.1"] {
            precondition(manifest.group(for: invalid) == nil)
        }
        for replacement in ["*.playfabapi.com", "arbitrary.azure.com", "127.0.0.1", "user@unknown.example"] {
            let bad = String(decoding: data, as: UTF8.self)
                .replacingOccurrences(of: "974a9.playfabapi.com", with: replacement)
            precondition(GameServiceCatalog.validated(Data(bad.utf8)) == nil)
        }
        let t = ContinuousClock.now
        let wall = Date()
        var services = GameServiceMonitor()
        let list = services.reserve(profile: manifest, detail: true, deep: false, manual: false, now: t)
        precondition(list.map(\.id) == ["hdapi", "steam"])
        precondition(services.reserve(profile: manifest, detail: true, deep: true, manual: true, now: t).isEmpty)
        services.record(.init(id: "hdapi", result: .timeout, at: wall))
        services.record(.init(id: "steam", result: .passed, http: 404))
        services.cancel()
        var host = HostNetworkSnapshot(link: .ethernet)
        host.udp.record(.passed(), kind: .udp, now: t, date: wall)
        host.paths.domesticHTTPS = "CN"
        host.paths.internationalHTTPS = "SG"
        func status() -> NetworkQualityEvaluator.State {
            NetworkQualityEvaluator.assess(host: host, service: services).state
        }
        precondition(!services.repeatedFailure && status() == .unknown)
        precondition(services.reserve(profile: manifest, detail: true, deep: false,
                                      manual: false, now: t + .seconds(61)).isEmpty)
        let more = services.reserve(profile: manifest, detail: true, deep: true, manual: true, now: t + .seconds(62))
        precondition(more.count == 9 && !more.contains { $0.group == "legacy" })
        services.record(.init(id: "hdapi", result: .timeout, at: wall.addingTimeInterval(62)))
        precondition(services.repeatedFailure && status() == .limited)
        var old = services
        precondition(old.expire(at: wall.addingTimeInterval(260)) && !old.repeatedFailure)
        services.record(.init(id: "hdapi", result: .passed, at: wall.addingTimeInterval(63), connectMS: 111))
        services.record(.init(id: "hdapi", result: .timeout, at: wall))
        precondition(services.backend?.connectMS == 111 && status() == .reachable)
        precondition(NetworkQualityEvaluator.assess(host: host, service: services, paused: true).state == .paused)
        host.link = .offline
        precondition(NetworkQualityEvaluator.assess(host: host, service: services, paused: true).state == .offline)
        precondition(status() == .offline)
        services.invalidate()
        precondition(services.backend == nil && services.staleAt != nil && services.trend.isEmpty)
    }

    static func checkPlayerProjection() throws {
        var monitor = GameSessionNetworkMonitor()
        let date = Date()
        let base = date.timeIntervalSince1970
        precondition(!monitor.observe(running: nil, at: date, defaults: nil))
        precondition(monitor.observe(running: true, at: date, defaults: nil))
        for i in 1...20 {
            let reading = PlayerReading(at: base + Double(i), origin: .hud, stream: 1, role: .host,
                                        teammates: 3, rtt: Double(i), jitter: 3, lost: 1, sent: 100)
            let frame = NetworkCenterClient.Frame(schema: 1, at: reading.at, player: reading)
            precondition(frame.valid(at: reading.time))
            monitor.accept(frame, at: reading.time)
            monitor.accept(frame, at: reading.time)
        }
        precondition(monitor.live?.count == 20 && monitor.live?.mean == 10.5 && monitor.live?.loss == 1)
        precondition(monitor.live?.liveReading(at: date.addingTimeInterval(36)) == nil)
        let end = date.addingTimeInterval(41)
        monitor.mark(.offline, at: end)
        monitor.mark(.manual, at: end)
        monitor.accept(.init(schema: 1, at: base + 41, events: [.init(at: base + 40.9, kind: .offline)]), at: end)
        precondition(monitor.observe(running: false, at: end, defaults: nil))
        precondition(monitor.viewing?.p95 == 19 && monitor.viewing?.maximum == 20 && monitor.viewing?.anomalies == 2)
        precondition(monitor.viewing?.interruptions == 1)
        monitor.select(nil)
        precondition(monitor.viewing == nil)
        monitor.observe(running: true, at: date, defaults: nil)
        for i in 1...2 {
            monitor.accept(.init(schema: 1, at: base+2, player: .init(at: base+Double(i), origin: .gameExport,
                           stream: i, rtt: Double(i))), at: date.addingTimeInterval(2))
        }
        precondition(monitor.live?.count == 1 && monitor.live?.mean == 2)
        monitor.loseObservation()
        precondition(monitor.viewing == nil && monitor.history.sessions.count == 1)
        // Test submicrosecond rounding, closely-spaced observations, replay,
        // and an exit arriving before the next five-second dashboard refresh.
        for i in 0..<32 {
            let start = Date(timeIntervalSinceReferenceDate: 820_000_000 + Double(i) * 0.000_000_12)
            let at = start.timeIntervalSince1970
            var row = NetworkSession(start: start)
            row.add(.init(at: at, origin: .gameExport, stream: 1, rtt: 20), now: start)
            precondition(row.count == 1 && row.liveReading(at: start)?.rtt == 20)
            row.add(.init(at: at + 0.01, origin: .gameExport, stream: 1, rtt: 20), now: start)
            precondition(row.count == 1)
        }
        monitor.observe(running: true, at: date, defaults: nil)
        let sequence = (1...5).map { PlayerReading(at: base + Double($0), origin: .hud, stream: 1, rtt: Double($0)) }
        let observed = date.addingTimeInterval(6)
        var batch = NetworkCenterClient.Frame(schema: 1, at: base + 6, samples: sequence,
                                               gameRunning: false, gameAt: base + 4)
        precondition(batch.valid(at: observed))
        monitor.accept(batch, at: observed)
        monitor.accept(batch, at: observed)
        precondition(monitor.live?.count == 4 && monitor.live?.mean == 2.5)
        batch.samples = sequence.reversed()
        precondition(!batch.valid(at: observed))
        batch.samples = Array(repeating: sequence[0], count: 49)
        precondition(!batch.valid(at: observed))
        // Four hours of five-second observations. A gap at the UTC midpoint
        // must survive downsampling, with equal resolution in early and late play.
        var marathon = NetworkSession(start: date)
        for n in 0..<2880 {
            let at = base + Double(n * 5 + (n >= 1443 ? 120 : 0))
            marathon.add(.init(at: at, origin: .hud, stream: 7, rtt: Double(n + 1)),
                         now: Date(timeIntervalSince1970: at))
            precondition(marathon.samples.count <= 600 && marathon.samples.last?.ms == Double(n + 1))
        }
        marathon.finish(at: date.addingTimeInterval(14_521))
        let chart = marathon.samples
        precondition(chart.count == 361 && chart.first?.ms == 1 && chart.last?.ms == 2880)
        precondition(chart.filter { $0.beginsAfterGap == true }.map(\.ms) == [1449])
        precondition(chart[1].ms == 9 && chart[350].ms == 2801)
        precondition(marathon.mean == 1440.5 && marathon.p95 == 2736)
        let encoded = try JSONEncoder().encode(marathon)
        let decoded = try JSONDecoder().decode(NetworkSession.self, from: encoded)
        precondition(decoded == marathon && encoded.count < 131072)
        // Test a persisted private history without writing to a real defaults domain.
        let memory = UserDefaults(suiteName: UUID().uuidString)!
        var store = NetworkHistoryStore()
        var invalid = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        invalid["mean"] = 1e99
        let mixed = try JSONSerialization.data(withJSONObject: [invalid, invalid])
        memory.setVolatileDomain([NetworkHistoryStore.key: mixed], forName: UserDefaults.argumentDomain)
        store.load(memory)
        precondition(store.sessions.isEmpty)
        let rows = try JSONEncoder().encode([marathon, marathon])
        memory.setVolatileDomain([NetworkHistoryStore.key: rows], forName: UserDefaults.argumentDomain)
        store.load(memory)
        precondition(store.sessions.count == 1 && store.sessions[0] == marathon)

        // One reference-date ULP on either side of a Unix timestamp.
        // Both boundary samples are valid, but a later sample must still fail.
        let left = Date(timeIntervalSinceReferenceDate: 820_500_000.0.nextUp)
        let right = Date(timeIntervalSinceReferenceDate: 820_500_005.0.nextUp.nextUp.nextUp)
        var edges = NetworkSession(start: left)
        for stamp in [left, right] {
            let sample = PlayerReading(at: stamp.timeIntervalSince1970, origin: .hud, stream: 1, rtt: 25)
            edges.add(sample, now: stamp)
        }
        edges.append(.init(at: Date(timeIntervalSince1970: left.timeIntervalSince1970), kind: .manual))
        precondition(edges.samples.first!.at < left && edges.samples.last!.at > right && edges.events.count == 1)
        var overrun = edges
        overrun.finish(at: right.addingTimeInterval(-0.001))
        edges.finish(at: right)
        let stored = try JSONEncoder().encode([overrun, edges])
        memory.setVolatileDomain([NetworkHistoryStore.key: stored], forName: UserDefaults.argumentDomain)
        store.load(memory)
        precondition(store.sessions == [edges])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("dashboard.json")
        let ready = folder.appendingPathComponent("ready")
        var feed = NetworkCenterClient.Frame(schema: 1, at: base, nasOK: 1, nasTotal: 1, gameRunning: true, gameAt: base)
        try JSONEncoder().encode(feed).write(to: path)
        try Data("joint-v2".utf8).write(to: ready)
        for url in [path, ready] { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path) }
        precondition(NetworkCenterClient.read(path.path, now: date) == feed)
        precondition(NetworkCenterClient.read(path.path, now: end) == nil)
        try Data("bad-data".utf8).write(to: ready)
        precondition(!NetworkCenterClient.mark(path.path, now: date))
        try Data("joint-v2".utf8).write(to: ready)
        precondition(NetworkCenterClient.mark(path.path, now: date))
        precondition(!NetworkCenterClient.mark(path.path, now: date))
        let marker = try Data(contentsOf: folder.appendingPathComponent("mark"))
        precondition(marker == Data("mark".utf8))
        feed.nasOK = 2
        precondition(!feed.valid(at: date))
        feed.nasOK = 1
        feed.gameAt = nil
        precondition(!feed.valid(at: date))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path.path)
        precondition(NetworkCenterClient.read(path.path, now: date) == nil)
        try FileManager.default.removeItem(at: path)
        try FileManager.default.createSymbolicLink(at: path, withDestinationURL: ready)
        precondition(NetworkCenterClient.read(path.path, now: date) == nil)
    }

    @MainActor static func checkOptInFeed() async throws {
        let monitor = HostNetworkMonitor()
        defer { monitor.stop() }
        precondition(!monitor.feedSelected && !monitor.feedFailed)
        monitor.markIncident()
        precondition(monitor.session.recorder.events.count == 1)
        monitor.selectFeed(URL(string: "https://example.invalid/dashboard.json"))
        precondition(monitor.feedFailed && !monitor.feedSelected)
        monitor.selectFeed(URL(fileURLWithPath: "/invalid.json"))
        precondition(monitor.feedFailed && !monitor.feedSelected)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("dashboard.json")
        let now = Date().timeIntervalSince1970
        let flag = monitor.session.recorder.events[0].at.timeIntervalSince1970
        let frame = NetworkCenterClient.Frame(schema: 1, at: now, events: [.init(at: flag + 0.1, kind: .manual)],
                                              nasOK: 2, nasTotal: 3, gameRunning: true, gameAt: now)
        try JSONEncoder().encode(frame).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        monitor.selectFeed(file)
        for _ in 0..<200 where monitor.feed == nil { try await Task.sleep(for: .milliseconds(10)) }
        precondition(monitor.feed?.nasOK == 2 && !monitor.feedFailed && !monitor.pausedForGame)
        precondition(monitor.session.recorder.events.count == 1)
        let data = try JSONSerialization.jsonObject(with: monitor.redactedReport) as! [String: Any]
        precondition((data["currentHost"] as? [String: Any])?["mode"] as? String == "standard")
        precondition(!String(decoding: monitor.redactedReport, as: UTF8.self).contains(dir.lastPathComponent))
        monitor.selectFeed(file)
        monitor.selectFeed(nil)
        await Task.yield()
        precondition(!monitor.feedSelected && !monitor.feedFailed && monitor.feed == nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        monitor.selectFeed(file)
        for _ in 0..<200 where monitor.feedSelected { try await Task.sleep(for: .milliseconds(10)) }
        precondition(monitor.feedFailed && !monitor.feedSelected && monitor.feed == nil)
        monitor.markIncident()
        precondition(monitor.session.recorder.events.count == 2)
    }


    static func checkNATAndInterfaces() {
        var nat = NATBehaviorDetector.Report()
        let p = NATBehaviorDetector.Reply(provider: "a", destination: IPv4Address("192.0.2.1")!,
                                         mapping: .init(text: "192.0.2.4", port: 45550, family: 1), behaviorHint: true)
        nat.replies = [p, p]
        precondition(nat.comparison == .insufficient && nat.filtering == .unknown)
        nat.replies[1] = .init(provider: "b", destination: IPv4Address("192.0.2.2")!, mapping: p.mapping, behaviorHint: true)
        precondition(nat.comparison == .same && nat.filtering == .unknown)
        nat.replies[1] = .init(provider: "b", destination: IPv4Address("192.0.2.2")!,
                               mapping: .init(text: "192.0.2.4", port: 45551, family: 1), behaviorHint: true)
        precondition(nat.comparison == .different && nat.filtering == .unknown)
        var health = UDPHealthMonitor()
        precondition(!health.record(.init(address: "a", node: "1", port: 1), at: Date()))
        precondition(health.record(.init(address: "a", node: "1", port: 2), at: Date()))
        precondition(!health.record(.init(address: "b", node: "2", port: 2), at: Date()) && health.changes == 0)
        var e = NetworkEnvironmentDetector()
        e.ipv4 = "100.64.2.1"
        precondition(e.sharedRange == .suspected && e.publicInterface(e.ipv4) == .unknown)
        e.physical = [.init(id: "en4", medium: .wired, linked: true)]
        e.ipv4 = "192.168.0.5"
        e.primary = "en4"
        e.gateway = "192.168.0.1"
        precondition(e.additionalNAT(wan: "private", observed: "1.1.1.1") == .suspected)
        e.vpnConnected = true
        precondition(e.additionalNAT(wan: "private", observed: "1.1.1.1") == .unknown)
        let usual = ["State:/Network/Global/IPv4": ["PrimaryInterface": "en4"]]
        var virtual = usual
        virtual["State:/Network/Interface/bridge105/IPv4"] = ["Address": "192.168.90.1"]
        precondition(HostNetworkMonitor.effectiveSettings(usual) == HostNetworkMonitor.effectiveSettings(virtual))
        virtual["State:/Network/Interface/bridge105/IPv4"] = ["Router": "192.168.90.1"]
        precondition(HostNetworkMonitor.effectiveSettings(usual) != HostNetworkMonitor.effectiveSettings(virtual))
        precondition(e.physical.first?.id == e.primary && e.physical.first?.linked == true)
    }

    @MainActor static func checkHiddenUpdates() {
        let monitor = HostNetworkMonitor()
        var changes = 0
        let token = monitor.objectWillChange.sink { changes += 1 }
        defer { token.cancel() }
        monitor.setPresentationVisible(false)
        for _ in 0..<4 {
            monitor.recordGuest(.passed)
            monitor.recordGuest(.unverified)
        }
        precondition(changes == 0 && monitor.snapshot.guest == .unverified)
        monitor.setPresentationVisible(true)
        monitor.setPresentationVisible(true)
        monitor.recordGuest(.unverified)
        precondition(changes == 1)
        monitor.recordGuest(.failed)
        precondition(changes == 2 && monitor.snapshot.guest == .failed)
        monitor.setPresentationVisible(false)
        monitor.recordGuest(.passed)
        monitor.stop()
        monitor.setPresentationVisible(true)
        precondition(changes == 2)
    }

    static func checkEgress() throws {
        let catalog = try JSONDecoder().decode([STUNNode].self, from: Data(contentsOf:
            URL(fileURLWithPath: "Resources/stun-nodes-v1.json")))
        let primary = catalog.first { $0.id == "cloudflare-global" }!
        let alternate = catalog.first { $0.id == "twilio-global" }!
        var p = NetworkPaths()
        precondition(p.mode() == .unknown)
        p.internationalHTTPS = "HK"
        precondition(p.mode() == .unknown)
        p.recordReference(primary, country: "HK", at: .now)
        p.domesticUDP = "HK"
        p.domesticHTTPS = "HK"
        precondition(p.mode(fx: .init(exitCountry: "HK", exitNode: primary.id, checkedAt: .now)) == .global)
        p.domesticHTTPS = "CN"
        p.domesticUDP = "CN"
        precondition(p.mode(fx: .init(exitCountry: "HK", exitNode: primary.id, checkedAt: .now)) == .split)
        precondition(p.mode(fx: .init(exitCountry: "JP", exitNode: primary.id, checkedAt: .now)) == .fxMismatch)
        p.ipv6Country = "CN"
        precondition(p.mode() == .familyMismatch)
        p.recordReference(primary, country: "CN", at: .now)
        precondition(p.mode() == .protocolMismatch)
        p.internationalHTTPS = "CN"
        precondition(p.mode() == .direct)
        var passed = HostNetworkObservation()
        passed.record(.passed(), kind: .ipv4, now: .now, date: .now)
        var sample = HostNetworkSnapshot(ipv4: passed, udp: passed, guest: .passed, paths: p)
        precondition(sample.multiplayer == .unverified)
        sample.paths.dns = .passed
        sample.paths.https = .passed
        sample.paths.steamLogin = .passed
        sample.paths.steamNetwork = .passed
        sample.fx.steamLogin = .passed
        sample.fx.steamNetwork = .passed
        for ipv6 in [PathResult.disabled, .noAddress, .passed, .timeout] {
            sample.paths.ipv6 = ipv6
            precondition(sample.multiplayer == .available)
        }
        sample.paths.dns = .timeout
        precondition(sample.multiplayer == .limited)
        sample.paths.dns = .passed
        sample.fx.steamNetwork = .failed
        precondition(sample.multiplayer == .limited)
        precondition(NetworkPathChecks.address("当前 IP：8.8.4.4  来自于：test", domestic: true, ipv6: false) == "8.8.4.4")
        for spoof in ["10.2.3.4", "2001:db8::123", "<body>8.8.8.8", "1.1.1.1 8.8.4.4"] {
            precondition(NetworkPathChecks.address(spoof, domestic: false, ipv6: false) == nil)
        }
        for local in ["fe80::1", "::1", "2001:db8::1", "fd00::1", "ff02::1", "::ffff:8.8.4.4"] {
            precondition(NetworkPathChecks.address(local, domestic: false, ipv6: true) == nil)
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: "Resources/geoip-v6-country.bin"), options: .mappedIfSafe)
        let geo = UDPExitGeoIP(ranges: Data(), centers: [:], ipv6: data)
        precondition(data.count == 344469 * 18)
        precondition(geo.country("2001:4860:4860::8888") != nil && geo.country("fe80::1") == nil)
        p.domesticHTTPS = "CN"
        p.domesticUDP = "CN"
        p.internationalHTTPS = "SG"
        p.recordReference(primary, country: "HK", at: .now)
        p.recordReference(alternate, country: "CN", at: .now)
        precondition(p.mode() == .split && p.differentProtocols && p.internationalUDP == "HK")
        precondition(!p.differsFromGuest(.init(exitCountry: "CN", exitNode: alternate.id, checkedAt: .now)))
        precondition(!p.differsFromGuest(.init(exitCountry: "JP", exitNode: alternate.id, checkedAt: .now.addingTimeInterval(-80))))
        precondition(!p.differsFromGuest(.init(exitCountry: "JP", checkedAt: .now)))
        precondition(p.differsFromGuest(.init(exitCountry: "CN", exitNode: primary.id, checkedAt: .now)))
        var stale = p
        stale.expireReferences(at: .now.addingTimeInterval(361))
        precondition(stale.references.isEmpty)
        sample.paths = p
        sample.paths.dns = .passed
        sample.paths.https = .passed
        sample.paths.steamLogin = .passed
        sample.paths.steamNetwork = .passed
        sample.fx = .init(dns: .passed, ipv4: .passed, udp: .passed, steamLogin: .passed,
                          steamNetwork: .passed, exitCountry: "HK", steamPeerCountry: "US")
        precondition(sample.mode == .split && sample.multiplayer == .available)
        sample.fx.steamPeerCountry = "HK"
        precondition(sample.mode == .split && sample.multiplayer == .available)
        sample.paths.internationalHTTPS = "JP"
        precondition(sample.mode == .split && sample.multiplayer == .available)
        sample.paths.steamNetwork = .timeout
        precondition(sample.mode == .split && sample.multiplayer == .limited && sample.udp.status == .passed)
        var watch = EgressHistory()
        for value in ["A", "B", "A", "B", "A", "B"] {
            precondition(!watch.confirmedChange(key: "udp/a", value: value))
        }
        precondition(!watch.confirmedChange(key: "udp/b", value: "A"))
        precondition(watch.confirmedChange(key: "udp/a", value: "B"))
        precondition(!watch.confirmedChange(key: "udp/a", value: "B"))
    }

    static func checkCadenceAndStats() {
        precondition(HostNetworkMonitor.cadence(detail: true, gaming: false, active: true, regional: true) == 5)
        precondition(HostNetworkMonitor.cadence(detail: true, gaming: false, active: true) == 60)
        precondition(HostNetworkMonitor.cadence(detail: false, gaming: false, active: true) == 120)
        precondition(HostNetworkMonitor.cadence(detail: true, gaming: true, active: true) == 0)
        precondition(HostNetworkMonitor.cadence(detail: true, gaming: false, active: false) == 0)
        func sample(_ time: Int, _ result: NetworkSample.UDP, _ boundary: Int = 1) -> NetworkSample {
            .init(cycle: time / 5, at: Date(timeIntervalSinceReferenceDate: Double(time)), boundary: boundary,
                  udp: result, interval: 30)
        }
        var observations = [sample(0, .reply(1000), 0), sample(30, .reply(20)), sample(60, .reply(30)),
                            sample(90, .reply(35)), sample(120, .unknown), sample(150, .reply(40))]
        let partial = NetworkMetrics(samples: observations, boundary: 1, latency: 40)
        precondition(partial.sent == 4 && partial.loss == nil && partial.jitter == 7.5)
        observations.append(sample(180, .reply(44)))
        let five = NetworkMetrics(samples: observations, boundary: 1, latency: 44)
        precondition(five.loss == 0 && five.median == 42 && five.p95 == 44)
        observations += [sample(210, .failed), sample(240, .failed)]
        let burst = NetworkMetrics(samples: observations, boundary: 1, latency: nil)
        precondition(burst.loss == 2.0 / 7 && burst.longestLoss == 2 && burst.consecutiveLoss == 2)
        let gap = NetworkMetrics(samples: [sample(0, .reply(50)), sample(400, .reply(35)), sample(430, .reply(30))],
                                 boundary: 1, latency: 30)
        precondition(gap.jitter == nil && gap.median == 32.5)
        precondition(NetworkMetrics(samples: (0...6).map { sample($0 * 5, .failed) }, boundary: 1, latency: nil).loss == nil)
        precondition(NetworkQuality(latency: 49, loss: 0, jitter: 9) == .excellent)
        precondition(NetworkQuality(latency: 50, loss: 0, jitter: 10) == .good)
        precondition(NetworkQuality(latency: 100, loss: 0.03, jitter: 20) == .fair)
        precondition(NetworkQuality(latency: 200, loss: 0, jitter: 1) == .poor)
        var score = NodePerformance()
        score.append(.inconclusive(.dns))
        score.append(.passed(rtt: 30))
        score.append(.passed(rtt: 30))
        precondition(score.score == nil)
        score.append(.passed(rtt: 30))
        precondition(score.score == 30)
        score.append(.rejected(.noReply))
        precondition(score.score == nil)
        for _ in 0..<3 { score.append(.passed(rtt: 30)) }
        precondition(score.score! > 30)
        score.append(.inconclusive(.dns))
        precondition(score.score == nil)
        let now = ContinuousClock.now
        var stale = NodePerformance()
        for _ in 0..<3 { stale.append(.passed(rtt: 10), now: now - .seconds(380)) }
        precondition(stale.score == nil)
        let custom = (0...6).map { n -> NetworkSample in
            var v = sample(n * 3600, .reply(Double(30 + n)))
            v.interval = 3600
            return v
        }
        let long = NetworkMetrics(samples: custom, boundary: 1, latency: 36)
        precondition(long.jitter == 1 && long.median == 36 && long.loss == 0)
        let owned = STUNNode.Custom(host: "example.org", port: "9999", seconds: "60")!.node
        precondition(STUNRateLimit.reserve(owned) && !STUNRateLimit.reserve(owned))
    }

    @MainActor static func checkLifecycle() {
        let monitor = HostNetworkMonitor()
        let old = monitor.epoch
        monitor.finishGuest(.init(dns: .passed, ipv4: .passed, udp: .passed, exitCountry: "HK"))
        precondition(monitor.snapshot.guest == .passed)
        monitor.setGaming(true)
        precondition(monitor.snapshot.guest == .unverified && monitor.snapshot.fx.exitCountry == nil)
        monitor.stop()
        precondition(monitor.epoch != old && monitor.history.latestCycle == nil)
        precondition(!monitor.diagnosticSummary.contains("8.8.4.4"))
    }

    static func checkStateMatrix() {
        let blocked = HostNetworkObservation.offline(at: Date())
        let idle = HostNetworkObservation()
        let working = HostNetworkObservation.checking
        var passed = HostNetworkObservation()
        passed.record(.passed(), kind: .ipv4, now: .now, date: Date())
        let inputs = [passed, blocked, working, idle]
        let expected: [[HostNetworkSnapshot.Multiplayer]] = [
            [.unverified, .limited, .checking, .unverified],
            [.unavailable, .unavailable, .unavailable, .unavailable],
            [.checking, .limited, .checking, .checking],
            [.unverified, .limited, .checking, .unverified]
        ]
        for (i, ipv4) in inputs.enumerated() {
            for (j, udp) in inputs.enumerated() {
                precondition(HostNetworkSnapshot(ipv4: ipv4, udp: udp).multiplayer == expected[i][j])
            }
        }
    }

    static func checkHistory() {
        var history = NetworkHistory()
        func sample(_ cycle: Int, _ result: NetworkSample.UDP, boundary: Int = 1) -> NetworkSample {
            .init(cycle: cycle, at: Date(timeIntervalSinceReferenceDate: Double(cycle * 5)), boundary: boundary, udp: result)
        }
        for cycle in 1...725 where cycle != 704 {
            history.record(sample(cycle, .reply(30), boundary: cycle < 700 ? 0 : 1))
        }
        history.record(sample(725, .reply(180)))
        let end = sample(725, .unknown).at
        precondition(history.samples(endingAt: end, minutes: 60).count == 719)
        precondition(history.samples(endingAt: end, minutes: 1).count == 12)
        precondition(history.sample(in: 5) == nil && history.sample(in: 704) == nil)
        precondition(history.sample(in: 725)?.udp.latency == 180)
        let metric = NetworkMetrics(samples: history.samples(endingAt: end, minutes: 5),
                                    boundary: 1, latency: 180)
        precondition(metric.loss == 0 && metric.median == 30 && metric.p95 == 180 && metric.current == 180 && metric.rating == .excellent)
        precondition(NetworkMetrics(samples: [sample(1, .failed), sample(2, .unknown)],
                                    boundary: 1, latency: nil).loss == nil)
        history.record(sample(726, .failed))
        let next = NetworkMetrics(samples: history.samples(endingAt: sample(726, .failed).at, minutes: 5),
                                  boundary: 1, latency: nil)
        precondition(next.loss == 1.0 / 26.0 && next.rating == .poor)
    }

    static func checkPublicExitEvidence() {
        precondition(PublicNetworkAddress.isIPv4(IPv4Address("8.8.4.4")!))
        for privateAddress in ["192.168.1.1", "100.64.0.1", "198.18.0.1", "192.0.2.1"] {
            precondition(!PublicNetworkAddress.isIPv4(IPv4Address(privateAddress)!))
        }
        var passed = HostNetworkObservation()
        passed.record(.passed(), kind: .ipv4, now: .now, date: Date())
        precondition(HostNetworkSnapshot(ipv4: passed, udp: passed, guest: .failed).multiplayer == .limited)
        precondition(HostNetworkSnapshot(ipv4: passed, udp: passed, guest: .unverified).multiplayer == .unverified)
        precondition(HostNetworkSnapshot(ipv4: passed, udp: passed, guest: .checking).multiplayer == .checking)
        precondition(HostNetworkSnapshot(ipv4: passed, udp: .checking, guest: .unverified).multiplayer == .checking)
        var ipv6Only = HostNetworkObservation()
        for _ in 0..<2 { ipv6Only.record(.rejected(.noRoute), kind: .ipv4, now: .now, date: Date()) }
        precondition(HostNetworkSnapshot(ipv4: ipv6Only, udp: passed).multiplayer == .unavailable)

        let nonce = Array(repeating: UInt8(0), count: 12)
        var message = STUNBinding.requestBytes(transaction: nonce)
        message[0] = 1
        precondition(!STUNBinding.publicMapping(Data(message), transaction: nonce))
        message[3] = 12
        let ipv4Attribute: [UInt8] = [0, 0x20, 0, 8, 0, 1, 0x21, 0x13, 8 ^ 0x21, 8 ^ 0x12, 4 ^ 0xa4, 4 ^ 0x42]
        message += ipv4Attribute
        precondition(STUNBinding.publicMapping(Data(message), transaction: nonce))

        let address = IPv6Address("2001:4860:4860::8844")!
        let mask = Array(message[4..<20])
        message = Array(message[..<20])
        message[3] = 24
        message += [0, 0x20, 0, 20, 0, 2, 0x21, 0x13] + zip(address.rawValue, mask).map { $0 ^ $1 }
        precondition(!STUNBinding.publicMapping(Data(message), transaction: nonce))
    }

    static func checkObservationHistory() {
        var item = HostNetworkObservation.checking
        let start = ContinuousClock.now
        let date = Date()
        item.record(.passed(rtt: 20), kind: .udp, now: start, date: date)
        precondition(item.status == .passed && item.rtt == 20 && item.recentSuccessRate == 1)
        item.record(.rejected(.denied), kind: .udp, now: start + .seconds(15), date: date)
        precondition(item.status == .passed && item.reason == .confirming && item.recentSuccessRate == 1)
        item.record(.rejected(.denied), kind: .udp, now: start + .seconds(30), date: date)
        precondition(item.status == .failed && item.reason == .denied)
        item.record(.passed(rtt: 45), kind: .udp, now: start + .seconds(45), date: date)
        precondition(item.status == .passed && item.rtt == 45 && item.recentSuccessRate == 1)
        item.record(.inconclusive(.noReply), kind: .udp, now: start + .seconds(60), date: date)
        precondition(item.status == .passed && item.reason == .noReply && item.rtt == 45)
        item.record(.inconclusive(.noReply), kind: .udp, now: start + .seconds(65), date: date)
        precondition(item.status == .passed && item.reason == .noReply && item.rtt == 45)
        item.record(.rejected(.noRoute), kind: .udp, now: start + .seconds(75), date: date)
        precondition(item.status == .passed && item.reason == .confirming)
        for _ in 0..<20 { item.record(.passed(rtt: 1), kind: .udp, now: start, date: date) }
        precondition(item.recentSuccessRate == 1)
        item.expire(at: start + .seconds(39))
        precondition(item.status == .passed)
        item.expire(at: start + .seconds(40))
        precondition(item.status == .unverified && item.reason == .expired)
        item.record(.passed(rtt: 1), kind: .udp, now: start, date: date)
        item.record(.inconclusive(.dns), kind: .udp, now: start, date: date)
        precondition(item.status == .passed && item.reason == .dns)
        item.beginRound()
        precondition(item.status == .passed)
        let expired = item
        item.record(.cancelled, kind: .udp, now: .now, date: Date())
        precondition(item == expired)
    }

    static func checkRegionalOrder() throws {
        let source = URL(string: "https://example.org/")!
        func node(_ id: String, _ region: String?, _ lat: Double?, _ lon: Double?, role: String = "primary") -> STUNNode {
            .init(id: id, provider: "Fixture", region: region, country: nil, city: nil, latitude: lat, longitude: lon,
                  host: "localhost", port: 3478, ipv4: true, stun: true, role: role,
                  source: source, permission: source, available: true)
        }
        let global = node("global", nil, nil, nil)
        let east = node("tokyo", "jp", 35.7, 139.7)
        let backup = node("tokyo-backup", "jp", 35.7, 139.7, role: "backup")
        let south = node("singapore", "sg", 1.29, 103.85)
        let catalog = [south, backup, east, global]
        let location = UDPExitLocation(country: "JP", latitude: 35.7, longitude: 139.7)
        let auto = STUNNode.order(catalog, region: nil, location: location)
        precondition(auto == [east, backup, south, global])
        let custom = STUNNode.Custom(host: " STUN.Example.org ", port: "3478", seconds: "30")!
        precondition(custom.host == "stun.example.org" && custom.node.interval == .seconds(30))
        precondition(STUNNode.Custom(host: "::1", port: "3478", seconds: "5") == nil)
        precondition(STUNNode.Custom(host: "999.0.0.1", port: "3478", seconds: "5") == nil)
        precondition(STUNNode.Custom(host: "localhost", port: "3478", seconds: "4") == nil)
        precondition(STUNNode.order(catalog + [custom.node], region: nil, location: location) == auto)
        precondition(STUNNode.order(catalog + [custom.node], region: STUNNode.customSelection, location: location) == [custom.node])
        precondition(STUNNode.order(catalog, region: STUNNode.globalSelection, location: location) == [global])
        precondition(STUNNode.order(catalog, region: nil, location: nil) == [global])
        precondition(STUNNode.order(catalog, region: "sg", location: location) == [south])
        precondition(STUNNode.fallback(after: east, tried: [east.id], order: auto) == backup)
        precondition(STUNNode.fallback(after: backup, tried: [east.id, backup.id], order: auto) == south)
        precondition(STUNNode.fallback(after: south, tried: [south.id], order: [south]) == nil)
        let otherGlobal = node("global-backup", nil, nil, nil, role: "backup")
        precondition(STUNNode.fallback(after: global, tried: [global.id], order: auto + [otherGlobal]) == east)
        let mainland = UDPExitLocation(country: "CN", latitude: 36.617, longitude: 103.806)
        let tokyo = node("tokyo", "tokyo", 35.6764, 139.65)
        let mumbai = node("mumbai", "mumbai", 19.076, 72.8777)
        let singapore = node("singapore", "singapore", 1.3521, 103.8198)
        precondition(STUNNode.order([mumbai, singapore, tokyo], region: nil, location: mainland) == [tokyo, mumbai, singapore])

    }

    static func checkRuntimeCatalog() throws {
        let resources = URL(fileURLWithPath: "Resources", isDirectory: true)
        func resource(_ name: String) throws -> [STUNNode] {
            try JSONDecoder().decode([STUNNode].self, from: Data(contentsOf: resources.appendingPathComponent(name)))
        }
        let catalog = STUNNode.usableCatalog(try resource("stun-nodes-v1.json"))
        let runtime = catalog.filter(\.runtimeAdmission)
        let ids: Set<String> = ["miwifi", "qq", "bilibili", "douyu", "hitv", "tailscale-20b", "tailscale-20c", "tailscale-20d"]
        precondition(catalog.count == 19)
        precondition(Set(runtime.map(\.id)) == ids && runtime.allSatisfy { !$0.available && $0.permission == nil })
        precondition(Set(STUNNode.menuNodes(catalog).compactMap(\.manualSelection)).isSuperset(of: ids))
        let candidateOnly = try resource("stun-candidates-v1.json").filter { $0.catalogStatus != "enabled" }
        precondition(Set(candidateOnly.map(\.id)).isDisjoint(with: ids))
        let centers = try JSONDecoder().decode([String: [Double]].self,
            from: Data(contentsOf: resources.appendingPathComponent("geoip-country-centers.json")))
        let cn = UDPExitLocation(country: "CN", latitude: 39.9, longitude: 116.4)
        let hk = UDPExitLocation(country: "HK", latitude: 22.3, longitude: 114.2)
        func automatic(_ location: UDPExitLocation) -> [STUNNode] {
            STUNNode.order(catalog, region: nil, location: location, countryCenters: centers)
        }
        precondition(automatic(cn).prefix(8).map(\.country) == Array(repeating: "CN", count: 5) + Array(repeating: "HK", count: 3))
        precondition(automatic(hk).prefix(8).map(\.country) == Array(repeating: "HK", count: 3) + Array(repeating: "CN", count: 5))
        for node in runtime {
            let manual = STUNNode.order(catalog, region: node.manualSelection, location: cn, countryCenters: centers)
            precondition(manual.first == node && manual.allSatisfy { $0.region == node.region })
            precondition(STUNNode.fallback(after: node, tried: [node.id], order: manual)?.region == node.region)
            precondition(node.interval == .seconds(5))
        }
        let mainland = runtime.first { $0.id == "miwifi" }!
        let hongKong = runtime.first { $0.id == "tailscale-20d" }!
        precondition(HostNetworkMonitor.localizedTitle(mainland, locale: Locale(identifier: "zh-Hans")) == "中国大陆 · 小米")
        precondition(HostNetworkMonitor.localizedTitle(hongKong, locale: Locale(identifier: "zh-Hans")) == "中国香港 · Tailscale 20d")
        precondition(HostNetworkMonitor.localizedTitle(mainland, locale: Locale(identifier: "en")) == "Mainland China · Xiaomi")
        precondition(HostNetworkMonitor.localizedTitle(hongKong, locale: Locale(identifier: "en")).hasSuffix(" · Tailscale 20d"))
        var rejected = NodePerformance()
        for _ in 1...8 { rejected.append(.rejected(.noReply)) }
        precondition(rejected.score == nil)
        for _ in 1...2 { rejected.append(.passed(rtt: 10)) }
        precondition(rejected.score == nil)
        rejected.append(.passed(rtt: 10))
        precondition(rejected.score! > 300)
    }

    static func checkGeoIP() {
        let data = Data([8, 8, 4, 0, 8, 8, 4, 255, 74, 80, 9, 0, 0, 0, 9, 0, 0, 255, 83, 71])
        let lookup = UDPExitGeoIP(ranges: data, centers: ["JP": [36, 138], "SG": [1.29, 103.85]])
        precondition(lookup.lookup("8.8.4.255")?.country == "JP")
        precondition(lookup.lookup("8.8.5.0") == nil)
        precondition(lookup.lookup("9.0.0.0")?.country == "SG")
    }

    static func checkUDP() async throws {
        let server = try UDPFixture()
        let port = try await server.start()
        defer { server.listener.cancel() }
        let endpoint: HostNetworkProbe.Endpoint = ("127.0.0.1", port)
        let socket = HostNetworkProbe.Socket(endpoint)
        defer { socket.close() }
        let successful = await socket.probe(inspectNAT: true)
        guard case .passed(let rtt?, behaviorAttributes: true, _) = successful else {
            preconditionFailure("Expected a nonce-matched response with RFC 5780 attributes")
        }
        precondition(rtt >= 0)
        let timeout = await socket.probe()
        precondition(timeout == .rejected(.noReply), "The second request receives an invalid nonce")
        let pending = Task { await socket.probe() }
        pending.cancel()
        let cancelled = await pending.value
        precondition(cancelled == .cancelled)
    }
}

private final class UDPFixture: @unchecked Sendable {
    let listener: NWListener
    private let queue = DispatchQueue(label: "host-network-udp-fixture")
    private var requests = 0

    init() throws {
        let parameters = NWParameters.udp
        parameters.requiredInterfaceType = .loopback
        listener = try NWListener(using: parameters)
    }

    func start() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { continuation in
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else { connection.cancel(); return }
                connection.start(queue: self.queue)
                connection.receiveMessage { data, _, _, _ in
                    defer { self.requests += 1 }
                    guard let data, data.count == 20 else { connection.cancel(); return }
                    var unrelated = Array(data)
                    unrelated[0] = 1
                    unrelated[19] ^= 1
                    var response = Array(data)
                    response[0] = 1
                    response[3] = 36
                    response += [0x00, 0x01, 0, 8, 0, 1, 0x0d, 0x96, 8, 8, 4, 4]
                    response += [0x80, 0x2b, 0, 8, 0, 1, 0x0d, 0x96, 192, 0, 2, 1]
                    response += [0x80, 0x2c, 0, 8, 0, 1, 0x0d, 0x97, 192, 0, 2, 2]
                    let sendValid = self.requests == 0
                    let payload = Data(response)
                    connection.send(content: Data(unrelated), completion: .contentProcessed { _ in
                        guard sendValid else { connection.cancel(); return }
                        connection.send(content: payload, completion: .contentProcessed { _ in connection.cancel() })
                    })
                }
            }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.listener.stateUpdateHandler = nil
                    continuation.resume(returning: self.listener.port!.rawValue)
                case .failed(let error):
                    self.listener.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }
}

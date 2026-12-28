import Foundation
import Network
import Combine

@main struct HostNetworkChecks {
    static func main() async throws {
        checkHiddenUpdates()
        checkStateMatrix()
        checkPublicExitEvidence()
        checkHistory()
        checkObservationHistory()
        try checkRegionalOrder()
        try checkRuntimeCatalog()
        checkGeoIP()
        try await checkUDP()
        print("PASS host network evidence, ring history, regional fallback, local GeoIP, and reused IPv4 STUN socket")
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

    static func checkStateMatrix() {
        let blocked = HostNetworkObservation.offline(at: Date())
        let idle = HostNetworkObservation()
        let working = HostNetworkObservation.checking
        var passed = HostNetworkObservation()
        passed.record(.passed(), kind: .ipv4, now: .now, date: Date())
        let inputs = [passed, blocked, working, idle]
        let expected: [[HostNetworkSnapshot.Multiplayer]] = [
            [.available, .limited, .checking, .unverified],
            [.unavailable, .unavailable, .unavailable, .unavailable],
            [.checking, .checking, .checking, .checking],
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
        precondition(metric.loss == 0 && metric.rating == .fair)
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
        precondition(HostNetworkSnapshot(ipv4: passed, udp: passed, guest: .unverified).multiplayer == .available)
        precondition(HostNetworkSnapshot(ipv4: passed, udp: passed, guest: .checking).multiplayer == .available)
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
        precondition(item.status == .passed && item.reason == .confirming && item.recentSuccessRate == 0.5)
        item.record(.rejected(.denied), kind: .udp, now: start + .seconds(30), date: date)
        precondition(item.status == .failed && item.reason == .denied)
        item.record(.passed(rtt: 45), kind: .udp, now: start + .seconds(45), date: date)
        precondition(item.status == .passed && item.rtt == 45 && item.recentSuccessRate == 0.5)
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
        let alternate = runtime.first { $0.id == "qq" }!
        func startQualityTrial() -> RegionalSTUNQualityTrial {
            var trial = RegionalSTUNQualityTrial()
            for _ in 1...5 {
                precondition(trial.observe(node: mainland, alternative: alternate, measured: .poor, failedRounds: 0) == .stay)
            }
            precondition(trial.observe(node: mainland, alternative: alternate, measured: nil, failedRounds: 0) == .stay)
            for _ in 1...5 {
                precondition(trial.observe(node: mainland, alternative: alternate, measured: .poor, failedRounds: 0) == .stay)
            }
            precondition(trial.observe(node: mainland, alternative: alternate, measured: .poor, failedRounds: 0) == .switchTo(alternate))
            return trial
        }
        var improved = startQualityTrial()
        for _ in 1...3 {
            precondition(improved.observe(node: alternate, alternative: mainland, measured: .fair, failedRounds: 0) == .stay)
        }
        for _ in 1...8 {
            precondition(improved.observe(node: alternate, alternative: mainland, measured: .poor, failedRounds: 0) == .stay)
        }
        var noImprovement = startQualityTrial()
        for _ in 1...7 {
            precondition(noImprovement.observe(node: alternate, alternative: mainland, measured: nil, failedRounds: 0) == .stay)
        }
        precondition(noImprovement.observe(node: alternate, alternative: mainland, measured: .poor, failedRounds: 0) == .restore(mainland))
        var noResponse = startQualityTrial()
        precondition(noResponse.observe(node: alternate, alternative: mainland, measured: nil, failedRounds: 2) == .stay)
        precondition(noResponse.observe(node: alternate, alternative: mainland, measured: nil, failedRounds: 3) == .restore(mainland))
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

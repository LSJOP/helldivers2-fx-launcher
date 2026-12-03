import Foundation
import Network

@main struct HostNetworkChecks {
    static func main() async throws {
        checkStateMatrix()
        checkPublicExitEvidence()
        checkHistory()
        checkObservationHistory()
        try await checkFallback()
        try await checkUDP()
        try await checkPlainTCPIsInsufficient()
        print("PASS host network matrix, failure confirmation, expiry, rate, fallback, native UDP and authenticated IPv4")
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
            [.limited, .unavailable, .limited, .limited],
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
        precondition(metric.loss == 0 && metric.rating == .fair)
        precondition(NetworkMetrics(samples: [sample(1, .failed), sample(2, .unknown)],
                                    boundary: 1, latency: nil).loss == nil)
        history.record(sample(726, .failed))
        let next = NetworkMetrics(samples: history.samples(endingAt: sample(726, .failed).at, minutes: 5),
                                  boundary: 1, latency: nil)
        precondition(next.loss == 1.0 / 26.0 && next.rating == .poor)
    }

    static func checkPublicExitEvidence() {
        let endpoint = HostNetworkProbe.ExitEndpoint(host: "example.org", path: "/", trace: false)
        func result(_ address: String) -> HostProbeOutcome {
            endpoint.outcome(Data("\(address)\n".utf8))
        }
        precondition(result("8.8.4.4") == .passed(route: .init(address: "8.8.4.4")))
        precondition(result("2001:4860:4860::8844") == .ipv6Exit("2001:4860:4860::8844"))
        for privateAddress in ["192.168.1.1", "100.64.0.1", "198.18.0.1", "192.0.2.1", "2001:db8::1", "::ffff:8.8.4.4"] {
            precondition(result(privateAddress) == .inconclusive(.exitUnverified))
        }
        var passed = HostNetworkObservation()
        passed.record(.passed(), kind: .ipv4, now: .now, date: Date())
        precondition(HostNetworkSnapshot(ipv4: passed, udp: passed, guest: .failed).multiplayer == .limited)
        precondition(HostNetworkSnapshot(ipv4: passed, udp: passed, guest: .unverified).multiplayer == .unverified)
        var ipv6Only = HostNetworkObservation()
        for _ in 0..<2 { ipv6Only.record(.rejected(.ipv6Only), kind: .ipv4, now: .now, date: Date()) }
        precondition(HostNetworkSnapshot(ipv4: ipv6Only, udp: passed).multiplayer == .unavailable)

        let nonce = Array(repeating: UInt8(0), count: 12)
        var message = STUNBinding.requestBytes(transaction: nonce)
        message[0] = 1
        precondition(!STUNBinding.publicMapping(Data(message), transaction: nonce))
        message[3] = 12
        message += [0, 0x20, 0, 8, 0, 1, 0x21, 0x13, 8 ^ 0x21, 8 ^ 0x12, 4 ^ 0xa4, 4 ^ 0x42]
        precondition(STUNBinding.publicMapping(Data(message), transaction: nonce))

        let address = IPv6Address("2001:4860:4860::8844")!
        let mask = Array(message[4..<20])
        message = Array(message[..<20])
        message[3] = 24
        message += [0, 0x20, 0, 20, 0, 2, 0x21, 0x13] + zip(address.rawValue, mask).map { $0 ^ $1 }
        precondition(STUNBinding.mappedPublicAddress(Data(message), transaction: nonce)?.family == 6)
        precondition(!STUNBinding.publicMapping(Data(message), transaction: nonce))
        precondition(HostNetworkSnapshot(udp: passed, udpFamily: 6).multiplayer == .limited)
        precondition(HostNetworkSnapshot(udp: passed, udpFamily: 4).multiplayer == .available)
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
        item.record(.inconclusive(.proxyUnverified), kind: .udp, now: start, date: date)
        precondition(item.status == .passed && item.reason == .proxyUnverified)
        item.beginRound()
        precondition(item.status == .passed)
        let expired = item
        item.record(.cancelled, kind: .udp, now: .now, date: Date())
        precondition(item == expired)
    }

    static func checkFallback() async throws {
        var calls: [Bool] = []
        let success = await HostNetworkProbe.run { backup in
            calls.append(backup)
            return .passed(rtt: 11)
        }
        precondition(success == .passed(rtt: 11) && calls == [false])

        calls.removeAll()
        let fallback = await HostNetworkProbe.run { backup in
            calls.append(backup)
            return backup ? .passed(rtt: 22) : .inconclusive(.noReply)
        }
        precondition(fallback == .passed(rtt: 22) && calls == [false, true])
        precondition(HostProbeOutcome.combine(.inconclusive(.dns), .rejected(.denied)) == .inconclusive(.dns))
        precondition(HostProbeOutcome.combine(.rejected(.noRoute), .rejected(.noRoute)) == .rejected(.noRoute))
        precondition(HostProbeOutcome.combine(.inconclusive(.noReply), .inconclusive(.noReply)) == .inconclusive(.noReply))
    }

    static func checkPlainTCPIsInsufficient() async throws {
        let options = NWParameters.tcp
        options.requiredInterfaceType = .loopback
        let listener = try NWListener(using: options)
        let queue = DispatchQueue(label: "host-network-plain-tcp-fixture")
        defer { listener.cancel() }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            listener.newConnectionHandler = { connection in
                connection.start(queue: queue)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { _, _, _, _ in
                    connection.send(content: Data("HTTP/1.0 200 OK\r\n\r\n".utf8),
                                    completion: .contentProcessed { _ in connection.cancel() })
                }
            }
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    continuation.resume(returning: listener.port!.rawValue)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
        let result = await HostNetworkProbe.probeExit(.init(host: "127.0.0.1:\(port)", path: "/", trace: false))
        if case .passed = result { preconditionFailure("A plain TCP server must not verify IPv4 reachability") }
    }

    static func checkUDP() async throws {
        let server = try UDPFixture()
        let port = try await server.start()
        defer { server.listener.cancel() }
        let endpoint: HostNetworkProbe.Endpoint = ("127.0.0.1", port)
        let successful = await HostNetworkProbe.probeUDP(endpoint, inspectNAT: true)
        guard case .passed(let rtt?, behaviorAttributes: true, _) = successful else {
            preconditionFailure("Expected a nonce-matched response with RFC 5780 attributes")
        }
        precondition(rtt >= 0)
        let timeout = await HostNetworkProbe.probeUDP(endpoint, inspectNAT: false)
        precondition(timeout == .inconclusive(.noReply), "The second request receives an invalid nonce")
        let pending = Task { await HostNetworkProbe.probeUDP(endpoint, inspectNAT: false) }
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

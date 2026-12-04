import Foundation
import Network
import os

enum HostProbeKind: String, CaseIterable, Sendable {
    case ipv4, udp
}

enum HostProbeReason: String, Sendable {
    case offline, noRoute, denied, dns, noReply, endpoint, confirming, expired, invalidMapping, timeout
}

enum HostProbeOutcome: Equatable, Sendable {
    case passed(rtt: Double? = nil, behaviorAttributes: Bool = false, route: Route? = nil)
    case rejected(HostProbeReason)
    case inconclusive(HostProbeReason)
    case cancelled

    struct Route: Equatable, Sendable {
        let address: String
        let node: String
    }

    var verifiedRoute: Route? {
        if case .passed(_, _, let route) = self { return route }
        return nil
    }
}

struct STUNNode: Decodable, Equatable, Sendable {
    let id: String
    let provider: String
    let region: String?
    let country: String?
    let city: String?
    let latitude: Double?
    let longitude: Double?
    let host: String
    let port: UInt16
    let ipv4: Bool
    let stun: Bool
    let role: String
    let source: URL
    let permission: URL
    let available: Bool

    static func bundled() -> [Self] {
        guard let url = Bundle.main.url(forResource: "stun-nodes-v1", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode([Self].self, from: data) else { return [] }
        return catalog.filter { $0.available && $0.ipv4 && $0.stun && $0.port > 0 }
    }

    static func order(_ nodes: [Self], region: String?, location: UDPExitLocation?) -> [Self] {
        func priority(_ node: Self) -> Int { node.role == "backup" ? 1 : 0 }
        if let region {
            return nodes.filter { $0.region == region }.sorted { priority($0) < priority($1) }
        }
        let global = nodes.filter { $0.region == nil }.sorted { priority($0) < priority($1) }
        guard let location else { return global }
        let regions = Dictionary(grouping: nodes.filter { $0.region != nil }, by: \.region)
        let regional = regions.values.map { $0.sorted { (priority($0), $0.id) < (priority($1), $1.id) } }
            .sorted { lhs, rhs in
                let left = lhs[0], right = rhs[0]
                return (location.distance(to: left), left.id) < (location.distance(to: right), right.id)
            }.flatMap { $0 }
        return regional + global
    }
    static func fallback(after node: Self, tried: Set<String>, order: [Self]) -> Self? {
        order.first { $0.region == node.region && !tried.contains($0.id) } ??
            order.first { !tried.contains($0.id) }
    }

}

struct UDPExitLocation: Equatable, Sendable {
    let country: String
    let latitude: Double
    let longitude: Double

    func distance(to node: STUNNode) -> Double {
        guard let latitude = node.latitude, let longitude = node.longitude else { return .infinity }
        let radians = Double.pi / 180
        let a = pow(sin((latitude - self.latitude) * radians / 2), 2) +
            cos(latitude * radians) * cos(self.latitude * radians) *
            pow(sin((longitude - self.longitude) * radians / 2), 2)
        return 2 * asin(sqrt(min(1, a)))
    }
}

/// Each record is two big-endian IPv4 bounds followed by a two-byte ISO country code.
/// The file is memory-mapped and searched in place. No address leaves the launcher.
struct UDPExitGeoIP: Sendable {
    private let ranges: Data
    private let centers: [String: [Double]]

    init(ranges: Data, centers: [String: [Double]]) {
        self.ranges = ranges
        self.centers = centers
    }

    static func bundled() -> Self? {
        guard let url = Bundle.main.url(forResource: "geoip-v4-country", withExtension: "bin"),
              let data = try? Data(contentsOf: url, options: .alwaysMapped),
              let centerURL = Bundle.main.url(forResource: "geoip-country-centers", withExtension: "json"),
              let centers = try? JSONDecoder().decode([String: [Double]].self, from: Data(contentsOf: centerURL)),
              data.count.isMultiple(of: 10) else { return nil }
        return .init(ranges: data, centers: centers)
    }

    func lookup(_ address: String) -> UDPExitLocation? {
        guard let ip = IPv4Address(address) else { return nil }
        let value = ip.rawValue.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        var low = 0, high = ranges.count / 10
        while low < high {
            let index = (low + high) / 2
            let offset = index * 10
            let start = ranges[offset..<(offset + 4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            let end = ranges[(offset + 4)..<(offset + 8)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            if value < start { high = index }
            else if value > end { low = index + 1 }
            else {
                let country = String(decoding: ranges[(offset + 8)..<(offset + 10)], as: UTF8.self)
                guard let center = centers[country], center.count == 2 else { return nil }
                return .init(country: country, latitude: center[0], longitude: center[1])
            }
        }
        return nil
    }
}

enum HostNetworkProbe {
    typealias Endpoint = (host: String, port: UInt16)

    // Network.framework owns IPv4 DNS resolution and its system TTL cache.
    // All connection, continuation and timer mutations use the same utility queue.
    final class Socket: @unchecked Sendable {
        private static let queue = DispatchQueue(label: "com.lsjop.hd2fx.host-network", qos: .utility)
        private let connection: NWConnection
        private let host: String
        private var connected = false
        private var receiving = false
        private var terminalOutcome: HostProbeOutcome?
        private var closed = false
        private var active: Round?

        private struct Round {
            let id: UUID
            let nonce: [UInt8]
            let inspectNAT: Bool
            let continuation: CheckedContinuation<HostProbeOutcome, Never>
            let timeout: DispatchWorkItem
            var sentAt: ContinuousClock.Instant?
        }

        init(_ endpoint: Endpoint) {
            host = endpoint.host
            let parameters = NWParameters.udp
            (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
            connection = NWConnection(host: NWEndpoint.Host(endpoint.host),
                                      port: NWEndpoint.Port(rawValue: endpoint.port)!, using: parameters)
            connection.stateUpdateHandler = { [weak self] state in self?.observe(state) }
            connection.start(queue: Self.queue)
        }

        deinit { connection.cancel() }

        func probe(inspectNAT: Bool = false) async -> HostProbeOutcome {
            let id = UUID()
            let cancelled = OSAllocatedUnfairLock(initialState: false)
            return await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    Self.queue.async { [self] in
                        guard !cancelled.withLock({ $0 }), self.active == nil else {
                            continuation.resume(returning: .cancelled)
                            return
                        }
                        if let terminalOutcome = self.terminalOutcome {
                            continuation.resume(returning: terminalOutcome)
                            return
                        }
                        guard !self.closed else { continuation.resume(returning: .cancelled); return }
                        let timeout = DispatchWorkItem { [weak self] in
                            guard let self, let round = self.active, round.id == id else { return }
                            self.finish(round.sentAt == nil ? .inconclusive(.timeout) : .rejected(.noReply))
                        }
                        self.active = Round(id: id, nonce: (0..<12).map { _ in UInt8.random(in: .min ... .max) },
                                            inspectNAT: inspectNAT, continuation: continuation, timeout: timeout)
                        Self.queue.asyncAfter(deadline: .now() + .milliseconds(1400), execute: timeout)
                        if self.connected { self.send() }
                    }
                }
            } onCancel: {
                cancelled.withLock { $0 = true }
                Self.queue.async {
                    if self.active?.id == id { self.finish(.cancelled) }
                }
            }
        }

        func close() {
            Self.queue.async {
                self.closed = true
                self.connection.cancel()
                self.finish(.cancelled)
            }
        }

        private func observe(_ state: NWConnection.State) {
            guard !closed else { return }
            switch state {
            case .ready:
                if !receiving { receive() }
                connected = true
                send()
            case .failed(let error), .waiting(let error):
                connected = false
                let result: HostProbeOutcome = switch error {
                case .dns: .inconclusive(.dns)
                case .posix(.ENETDOWN), .posix(.ENETUNREACH), .posix(.EAFNOSUPPORT): .rejected(.noRoute)
                case .posix(.EACCES), .posix(.EPERM): .rejected(.denied)
                default: .inconclusive(.endpoint)
                }
                if case .failed = state {
                    closed = true
                    terminalOutcome = result
                    connection.cancel()
                }
                finish(result)
            case .cancelled:
                closed = true
                finish(.cancelled)
            default: break
            }
        }

        private func send() {
            guard let round = active, round.sentAt == nil else { return }
            active?.sentAt = .now
            connection.send(content: Data(STUNBinding.requestBytes(transaction: round.nonce)),
                            completion: .contentProcessed { [weak self] error in
                if error != nil, self?.active?.id == round.id { self?.finish(.inconclusive(.endpoint)) }
            })
        }

        private func receive() {
            receiving = true
            connection.receiveMessage { [weak self] data, _, _, error in
                guard let self, !self.closed else { return }
                if let data, let round = self.active, let sentAt = round.sentAt,
                   STUNBinding.matchesSuccess(data, transaction: round.nonce),
                   let address = STUNBinding.mappedPublicAddress(data, transaction: round.nonce), address.family == 4 {
                    let elapsed = sentAt.duration(to: .now).components
                    let rtt = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
                    self.finish(.passed(rtt: rtt,
                                        behaviorAttributes: round.inspectNAT && STUNBinding.hasBehaviorAttributes(data),
                                        route: .init(address: address.text, node: self.host)))
                }
                self.receiving = false
                if error == nil { self.receive() }
                else {
                    self.connection.cancel()
                    self.closed = true
                    self.terminalOutcome = .inconclusive(.endpoint)
                    self.finish(.inconclusive(.endpoint))
                }
            }
        }

        private func finish(_ result: HostProbeOutcome) {
            guard let round = active else { return }
            active = nil
            round.timeout.cancel()
            round.continuation.resume(returning: result)
        }
    }
}

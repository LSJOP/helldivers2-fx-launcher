import Foundation
import Network
import OSLog

enum HostProbeKind: String, CaseIterable, Sendable {
    case ipv4, ipv6, udp
}

enum HostProbeReason: String, Sendable {
    case offline, noRoute, denied, dns, noReply, endpoint, confirming, expired, proxyUnverified, ipv6Only, invalidMapping, exitUnverified, udpUnreachable, tls, timeout
}

enum HostProbeOutcome: Equatable, Sendable {
    case passed(rtt: Double? = nil, behaviorAttributes: Bool = false, route: Route? = nil)
    case ipv6Exit(String)

    struct Route: Equatable, Sendable {
        let address: String
        var node: String? = nil
        var family: Int? = nil
    }

    var verifiedRoute: Route? {
        switch self {
        case .passed(_, _, let route): route
        case .ipv6Exit(let address): Route(address: address)
        default: nil
        }
    }
    case rejected(HostProbeReason)
    case inconclusive(HostProbeReason)
    case cancelled

    static func combine(_ primary: Self, _ backup: Self) -> Self {
        if case .passed = backup { return backup }
        if case .ipv6Exit = backup { return backup }
        if case .cancelled = backup { return backup }
        if case .rejected = primary, case .rejected = backup { return backup }
        if case .inconclusive(let reason) = backup { return .inconclusive(reason) }
        if case .inconclusive(let reason) = primary { return .inconclusive(reason) }
        return .inconclusive(.endpoint)
    }
}

enum HostNetworkProbe {
    typealias Endpoint = (host: String, port: UInt16)
    private static let logger = Logger(subsystem: "com.lsjop.helldivers2fx.native.phase1", category: "host-network")

    struct ExitEndpoint: Sendable {
        let host: String
        let path: String
        let trace: Bool

        func outcome(_ data: Data) -> HostProbeOutcome {
            guard data.count <= 8192, let body = String(data: data, encoding: .utf8) else {
                return .inconclusive(.exitUnverified)
            }
            let address: String
            if trace {
                let fields = body.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("ip=") }
                guard fields.count == 1 else { return .inconclusive(.exitUnverified) }
                address = String(fields[0].dropFirst(3))
            } else {
                address = body.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let ipv4 = IPv4Address(address), PublicNetworkAddress.isIPv4(ipv4) {
                return .passed(route: .init(address: ipv4.debugDescription))
            }
            if let ipv6 = IPv6Address(address), PublicNetworkAddress.isIPv6(ipv6) {
                return .ipv6Exit(ipv6.debugDescription)
            }
            return .inconclusive(.exitUnverified)
        }
    }

    private final class ExitDelegate: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func run(_ kind: HostProbeKind, inspectNAT: Bool = false) async -> HostProbeOutcome {
        switch kind {
        case .udp:
            let primary = await probeUDP(STUNBinding.primary, inspectNAT: inspectNAT)
            if case .passed = primary { return primary }
            guard primary != .cancelled, !Task.isCancelled else { return .cancelled }
            let backup = await probeUDP(STUNBinding.backup, inspectNAT: inspectNAT)
            if primary == .inconclusive(.noReply) && backup == .inconclusive(.noReply) {
                return .inconclusive(.timeout)
            }
            return .combine(primary, backup)
        case .ipv4:
            return await run { backup in
                await probeExit(backup ? .init(host: "1.1.1.1", path: "/cdn-cgi/trace", trace: true)
                                       : .init(host: "api.ipify.org", path: "/", trace: false))
            }
        case .ipv6:
            let result = await probeExit(.init(host: "api6.ipify.org", path: "/", trace: false))
            if case .ipv6Exit(let address) = result { return .passed(route: .init(address: address, family: 6)) }
            if case .passed = result { return .inconclusive(.exitUnverified) }
            return result
        }
    }

    static func probeExit(_ endpoint: ExitEndpoint) async -> HostProbeOutcome {
        guard !Task.isCancelled else { return .cancelled }
        guard let url = URL(string: "https://" + endpoint.host + endpoint.path) else { return .inconclusive(.endpoint) }
        // A fresh session uses current system proxy/PAC settings and cannot reuse an old connection.
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 2
        config.timeoutIntervalForResource = 2
        let session = URLSession(configuration: config, delegate: ExitDelegate(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let start = ContinuousClock.now
        let outcome: HostProbeOutcome
        do {
            let (data, response) = try await session.data(for: request)
            outcome = (response as? HTTPURLResponse)?.statusCode == 200 ? endpoint.outcome(data) : .inconclusive(.endpoint)
        } catch let error as URLError {
            outcome = switch error.code {
            case .cancelled: .cancelled
            case .dnsLookupFailed, .cannotFindHost: .inconclusive(.dns)
            case .timedOut: .inconclusive(.timeout)
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid: .inconclusive(.tls)
            case .notConnectedToInternet: .rejected(.noRoute)
            default: .inconclusive(.endpoint)
            }
        } catch {
            outcome = .inconclusive(.endpoint)
        }
        logger.debug("HTTPS \(endpoint.host, privacy: .public) \(summary(outcome), privacy: .public) \(start.duration(to: .now).description, privacy: .public)")
        return outcome
    }

    private static func summary(_ outcome: HostProbeOutcome) -> String {
        switch outcome {
        case .passed: "passed"
        case .ipv6Exit: "IPv6 exit"
        case .rejected(let reason), .inconclusive(let reason): reason.rawValue
        case .cancelled: "cancelled"
        }
    }

    static func run(attempt: (Bool) async -> HostProbeOutcome) async -> HostProbeOutcome {
        guard !Task.isCancelled else { return .cancelled }
        let primary = await attempt(false)
        if case .passed = primary { return primary }
        if case .ipv6Exit = primary { return primary }
        guard primary != .cancelled, !Task.isCancelled else { return .cancelled }
        return .combine(primary, await attempt(true))
    }

    private static let queue = DispatchQueue(label: "com.lsjop.hd2fx.host-network", qos: .utility)

    static func probeUDP(_ endpoint: Endpoint, inspectNAT: Bool) async -> HostProbeOutcome {
        guard !Task.isCancelled else { return .cancelled }
        let start = ContinuousClock.now
        let probe = Attempt(endpoint: endpoint, inspectNAT: inspectNAT)
        let outcome: HostProbeOutcome = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async { probe.start(continuation) }
            }
        } onCancel: {
            queue.async { probe.finish(.cancelled) }
        }
        logger.debug("STUN \(endpoint.host, privacy: .public) \(summary(outcome), privacy: .public) \(start.duration(to: .now).description, privacy: .public)")
        return outcome
    }

    // All socket and timer callbacks use the same serial utility queue.
    private final class Attempt: @unchecked Sendable {
        private let connection: NWConnection
        private let inspectNAT: Bool
        private let probeNode: String
        private let nonce = (0..<12).map { _ in UInt8.random(in: .min ... .max) }
        private var continuation: CheckedContinuation<HostProbeOutcome, Never>?
        private var timeout: DispatchWorkItem?
        private var completed = false
        private var sentAt: DispatchTime?

        init(endpoint: Endpoint, inspectNAT: Bool) {
            self.inspectNAT = inspectNAT
            probeNode = endpoint.host
            connection = NWConnection(host: NWEndpoint.Host(endpoint.host),
                                      port: NWEndpoint.Port(rawValue: endpoint.port)!, using: .udp)
        }

        func start(_ continuation: CheckedContinuation<HostProbeOutcome, Never>) {
            guard !completed else { continuation.resume(returning: .cancelled); return }
            self.continuation = continuation
            let timeout = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.finish(.inconclusive(self.sentAt == nil ? .timeout : .noReply))
            }
            self.timeout = timeout
            queue.asyncAfter(deadline: .now() + .milliseconds(1400), execute: timeout)
            connection.stateUpdateHandler = { [weak self] state in self?.observe(state) }
            connection.start(queue: queue)
        }

        private func observe(_ state: NWConnection.State) {
            guard !completed else { return }
            switch state {
            case .ready:
                guard sentAt == nil else { return }
                sentAt = .now()
                connection.send(content: Data(STUNBinding.requestBytes(transaction: nonce)),
                                completion: .contentProcessed { [weak self] error in
                    if let error { self?.finish(Self.classify(error)) }
                })
                receive()
            case .failed(let error), .waiting(let error):
                finish(Self.classify(error))
            case .cancelled:
                finish(.cancelled)
            default:
                break
            }
        }

        private func receive() {
            connection.receiveMessage { [weak self] data, _, _, error in
                guard let self, !self.completed else { return }
                if let data, let sentAt = self.sentAt, STUNBinding.matchesSuccess(data, transaction: self.nonce) {
                    guard let address = STUNBinding.mappedPublicAddress(data, transaction: self.nonce) else {
                        self.finish(.inconclusive(.invalidMapping))
                        return
                    }
                    let elapsed = DispatchTime.now().uptimeNanoseconds - sentAt.uptimeNanoseconds
                    self.finish(.passed(rtt: Double(elapsed) / 1_000_000,
                                        behaviorAttributes: self.inspectNAT && STUNBinding.hasBehaviorAttributes(data),
                                        route: .init(address: address.text, node: self.probeNode, family: address.family)))
                } else if let data, STUNBinding.matchesError(data, transaction: self.nonce) {
                    self.finish(.inconclusive(.endpoint))
                } else if let error {
                    self.finish(Self.classify(error))
                } else {
                    self.receive()
                }
            }
        }

        private static func classify(_ error: NWError) -> HostProbeOutcome {
            switch error {
            case .posix(.ENETDOWN), .posix(.ENETUNREACH), .posix(.EAFNOSUPPORT):
                return .rejected(.noRoute)
            case .posix(.EACCES), .posix(.EPERM):
                return .rejected(.denied)
            case .posix(.ETIMEDOUT):
                return .inconclusive(.noReply)
            case .dns:
                return .inconclusive(.dns)
            default:
                return .inconclusive(.endpoint)
            }
        }

        func finish(_ result: HostProbeOutcome) {
            guard !completed else { return }
            completed = true
            timeout?.cancel()
            timeout = nil
            connection.stateUpdateHandler = nil
            connection.cancel()
            continuation?.resume(returning: result)
            continuation = nil
        }
    }
}

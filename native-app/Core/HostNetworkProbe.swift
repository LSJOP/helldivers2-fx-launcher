import CFNetwork
import Darwin
import Foundation
import Network
import Security

enum HostProbeKind: String, CaseIterable, Sendable {
    case ipv4, udp
}

enum HostProbeReason: String, Sendable {
    case offline, noRoute, denied, dns, noReply, endpoint, confirming, expired, proxyUnverified
}

enum HostProbeOutcome: Equatable, Sendable {
    case passed(rtt: Double? = nil, behaviorAttributes: Bool = false)
    case rejected(HostProbeReason)
    case inconclusive(HostProbeReason)
    case cancelled

    static func combine(_ primary: Self, _ backup: Self) -> Self {
        if case .passed = backup { return backup }
        if case .cancelled = backup { return backup }
        if case .rejected = primary, case .rejected = backup { return backup }
        if case .inconclusive(let reason) = backup { return .inconclusive(reason) }
        if case .inconclusive(let reason) = primary { return .inconclusive(reason) }
        return .inconclusive(.endpoint)
    }
}

enum HostNetworkProbe {
    typealias Endpoint = (host: String, port: UInt16)

    static func run(_ kind: HostProbeKind, inspectNAT: Bool = false) async -> HostProbeOutcome {
        let endpoints: (Endpoint, Endpoint)
        switch kind {
        case .ipv4:
            endpoints = ((host: "1.1.1.1", port: 443), (host: "9.9.9.9", port: 443))
        case .udp:
            endpoints = (STUNBinding.primary, STUNBinding.backup)
        }
        let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue()
        return await run { backup in
            let endpoint = backup ? endpoints.1 : endpoints.0
            let serverName = kind == .ipv4 ? (backup ? "dns.quad9.net" : "cloudflare-dns.com") : nil
            guard let settings else { return .inconclusive(.proxyUnverified) }
            if kind == .udp {
                return await probe(kind, endpoint, inspectNAT: inspectNAT,
                                   requireTunnel: hasSystemProxy(settings))
            }
            guard let destination = URL(string: "https://" + endpoint.host),
                  let rules = CFNetworkCopyProxiesForURL(destination as CFURL, settings)
                    .takeRetainedValue() as? [[String: Any]],
                  let proxy = rules.first, let type = proxy[kCFProxyTypeKey as String] as? String else {
                return .inconclusive(.proxyUnverified)
            }
            if type == kCFProxyTypeNone as String {
                return await probe(kind, endpoint, serverName: serverName, inspectNAT: false)
            }
            guard [kCFProxyTypeHTTPS as String, kCFProxyTypeHTTP as String, kCFProxyTypeSOCKS as String].contains(type),
                  let host = proxy[kCFProxyHostNameKey as String] as? String, !host.isEmpty,
                  let number = proxy[kCFProxyPortNumberKey as String] as? Int,
                  let rawPort = UInt16(exactly: number), let port = NWEndpoint.Port(rawValue: rawPort) else {
                // PAC and per-app routes require evidence from the operating system.
                return .inconclusive(.proxyUnverified)
            }
            let proxyEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: port)
            var configuration = type == kCFProxyTypeSOCKS as String
                ? ProxyConfiguration(socksv5Proxy: proxyEndpoint)
                : ProxyConfiguration(httpCONNECTProxy: proxyEndpoint)
            configuration.allowFailover = false
            return await probe(kind, endpoint, serverName: serverName, inspectNAT: false, proxy: configuration)
        }
    }

    private static func hasSystemProxy(_ settings: CFDictionary) -> Bool {
        let values = settings as NSDictionary
        let flags = ["HTTPEnable", "HTTPSEnable", "SOCKSEnable", "ProxyAutoConfigEnable", "ProxyAutoDiscoveryEnable"]
        return flags.contains { (values[$0] as? NSNumber)?.boolValue == true }
    }

    private static func usesIPv4Tunnel(_ path: NWPath?) -> Bool {
        guard let path, case .hostPort(let host, _) = path.localEndpoint, case .ipv4(let address) = host else { return false }
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let interfaces else { return false }
        defer { freeifaddrs(interfaces) }
        var next: UnsafeMutablePointer<ifaddrs>? = interfaces
        while let item = next {
            next = item.pointee.ifa_next
            guard let name = item.pointee.ifa_name, let source = item.pointee.ifa_addr,
                  source.pointee.sa_family == AF_INET else { continue }
            let interface = String(cString: name)
            guard interface.hasPrefix("utun") || interface.hasPrefix("tun") || interface.hasPrefix("ipsec") ||
                  interface.hasPrefix("ppp") else { continue }
            let ipv4 = source.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            if withUnsafeBytes(of: ipv4, { Data($0) }) == address.rawValue { return true }
        }
        return false
    }

    static func run(attempt: (Bool) async -> HostProbeOutcome) async -> HostProbeOutcome {
        guard !Task.isCancelled else { return .cancelled }
        let primary = await attempt(false)
        if case .passed = primary { return primary }
        guard primary != .cancelled, !Task.isCancelled else { return .cancelled }
        return .combine(primary, await attempt(true))
    }

    private static let queue = DispatchQueue(label: "com.lsjop.hd2fx.host-network", qos: .utility)

    static func probe(_ kind: HostProbeKind, _ endpoint: Endpoint, serverName: String? = nil, inspectNAT: Bool,
                      proxy: ProxyConfiguration? = nil, requireTunnel: Bool = false) async -> HostProbeOutcome {
        guard !Task.isCancelled else { return .cancelled }
        let probe = Attempt(kind: kind, endpoint: endpoint, serverName: serverName, inspectNAT: inspectNAT,
                            proxy: proxy, requireTunnel: requireTunnel)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async { probe.start(continuation) }
            }
        } onCancel: {
            queue.async { probe.finish(.cancelled) }
        }
    }

    // All socket and timer callbacks use the same serial utility queue.
    private final class Attempt: @unchecked Sendable {
        private let kind: HostProbeKind
        private let connection: NWConnection
        private let inspectNAT: Bool
        private let requireTunnel: Bool
        private let explicitProxy: Bool
        private let nonce = (0..<12).map { _ in UInt8.random(in: .min ... .max) }
        private var continuation: CheckedContinuation<HostProbeOutcome, Never>?
        private var timeout: DispatchWorkItem?
        private var completed = false
        private var sentAt: DispatchTime?

        init(kind: HostProbeKind, endpoint: Endpoint, serverName: String?, inspectNAT: Bool,
             proxy: ProxyConfiguration?, requireTunnel: Bool) {
            self.kind = kind
            self.inspectNAT = inspectNAT
            self.requireTunnel = requireTunnel
            explicitProxy = proxy != nil
            let parameters: NWParameters
            switch kind {
            case .ipv4:
                // A captive portal or VPN can accept a TCP SYN for an unreachable destination.
                let tls = NWProtocolTLS.Options()
                sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, serverName ?? endpoint.host)
                sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
                parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
            case .udp:
                parameters = .udp
            }
            (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
            if let proxy {
                let privacy = NWParameters.PrivacyContext(description: "Host IPv4 TLS")
                privacy.proxyConfigurations = [proxy]
                parameters.setPrivacyContext(privacy)
            }
            connection = NWConnection(host: NWEndpoint.Host(endpoint.host),
                                      port: NWEndpoint.Port(rawValue: endpoint.port)!, using: parameters)
        }

        func start(_ continuation: CheckedContinuation<HostProbeOutcome, Never>) {
            guard !completed else { continuation.resume(returning: .cancelled); return }
            self.continuation = continuation
            let timeout = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.finish(.inconclusive(self.requireTunnel && self.sentAt == nil ? .proxyUnverified : .noReply))
            }
            self.timeout = timeout
            queue.asyncAfter(deadline: .now() + .milliseconds(1400), execute: timeout)
            connection.stateUpdateHandler = { [weak self] state in self?.observe(state) }
            connection.start(queue: queue)
        }

        private func observe(_ state: NWConnection.State) {
            guard !completed else { return }
            switch state {
            case .ready where kind == .ipv4:
                finish(.passed())
            case .ready:
                guard sentAt == nil else { return }
                guard !requireTunnel || HostNetworkProbe.usesIPv4Tunnel(connection.currentPath) else {
                    finish(.inconclusive(.proxyUnverified))
                    return
                }
                sentAt = .now()
                connection.send(content: Data(STUNBinding.requestBytes(transaction: nonce)),
                                completion: .contentProcessed { [weak self] error in
                    if let error { self?.finish(Self.classify(error)) }
                })
                receive()
            case .failed(let error), .waiting(let error):
                if requireTunnel && sentAt == nil { finish(.inconclusive(.proxyUnverified)) }
                else if explicitProxy { finish(.inconclusive(.endpoint)) }
                else { finish(Self.classify(error)) }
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
                    let elapsed = DispatchTime.now().uptimeNanoseconds - sentAt.uptimeNanoseconds
                    self.finish(.passed(rtt: Double(elapsed) / 1_000_000,
                                        behaviorAttributes: self.inspectNAT && STUNBinding.hasBehaviorAttributes(data)))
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

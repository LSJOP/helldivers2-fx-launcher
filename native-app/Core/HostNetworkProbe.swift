import CFNetwork
import Darwin
import Foundation
import Network
import Security

enum HostProbeKind: String, CaseIterable, Sendable {
    case ipv4, udp
}

enum HostProbeReason: String, Sendable {
    case offline, noRoute, denied, dns, noReply, endpoint, confirming, expired, proxyUnverified, ipv6Only, invalidMapping, exitUnverified, udpUnreachable
}

enum HostProbeOutcome: Equatable, Sendable {
    case passed(rtt: Double? = nil, behaviorAttributes: Bool = false, route: Route? = nil)
    case ipv6Exit(String)

    struct Route: Equatable, Sendable {
        let address: String
        var node: String? = nil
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
    private static let ipv4RouteAnchor = IPv4Address("1.1.1.1")!

    struct ExitEndpoint: Sendable {
        let host: String
        let path: String
        let trace: Bool

        func outcome(_ response: Data) -> HostProbeOutcome {
            guard let text = String(data: response, encoding: .utf8),
                  let boundary = text.range(of: "\r\n\r\n"),
                  let status = text[..<boundary.lowerBound].split(separator: "\n").first,
                  status.split(separator: " ").dropFirst().first == "200" else {
                return .inconclusive(.endpoint)
            }
            let body = text[boundary.upperBound...]
            let address: String
            if trace {
                let fields = body.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("ip=") }
                guard fields.count == 1 else { return .inconclusive(.exitUnverified) }
                address = String(fields[0].dropFirst(3))
            } else {
                address = body.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let ipv4 = IPv4Address(address), PublicNetworkAddress.isIPv4(ipv4) { return .passed(route: .init(address: ipv4.debugDescription)) }
            if let ipv6 = IPv6Address(address), PublicNetworkAddress.isIPv6(ipv6) { return .ipv6Exit(ipv6.debugDescription) }
            return .inconclusive(.exitUnverified)
        }
    }

    static func run(_ kind: HostProbeKind, inspectNAT: Bool = false) async -> HostProbeOutcome {
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() else {
            return .inconclusive(.proxyUnverified)
        }
        let hasProxy = hasSystemProxy(settings)
        if kind == .udp {
            let primary = await probe(.udp, STUNBinding.primary, inspectNAT: inspectNAT, requireTunnel: hasProxy)
            if case .passed = primary { return primary }
            guard primary != .cancelled, !Task.isCancelled else { return .cancelled }
            let backup = await probe(.udp, STUNBinding.backup, inspectNAT: inspectNAT, requireTunnel: hasProxy)
            if primary == .inconclusive(.noReply) && backup == .inconclusive(.noReply) {
                return .rejected(.udpUnreachable)
            }
            return .combine(primary, backup)
        }
        let primary = ExitEndpoint(host: "1.1.1.1", path: "/cdn-cgi/trace", trace: true)
        let backup = ExitEndpoint(host: "api.ipify.org", path: "/", trace: false)
        let ipv4 = await run { isBackup in
            await probeExit(isBackup ? backup : primary, settings: settings, forceIPv4: true)
        }
        if ipv4 == .rejected(.noRoute) {
            let dual = await probeExit(.init(host: "api64.ipify.org", path: "/", trace: false),
                                       settings: settings, forceIPv4: false)
            if case .ipv6Exit = dual { return dual }
        }
        return ipv4
    }

    private static func probeExit(_ endpoint: ExitEndpoint, settings: CFDictionary, forceIPv4: Bool) async -> HostProbeOutcome {
        guard let destination = URL(string: "https://" + endpoint.host + endpoint.path),
              let rules = CFNetworkCopyProxiesForURL(destination as CFURL, settings)
                .takeRetainedValue() as? [[String: Any]],
              let proxy = rules.first, let type = proxy[kCFProxyTypeKey as String] as? String else {
            return .inconclusive(.proxyUnverified)
        }
        if type == kCFProxyTypeNone as String {
            if hasSystemProxy(settings) { return await probeTunnelExit(endpoint) }
            return await probe(.ipv4, (endpoint.host, 443), inspectNAT: false, exit: endpoint, forceIPv4: forceIPv4)
        }
        guard [kCFProxyTypeHTTP as String, kCFProxyTypeHTTPS as String, kCFProxyTypeSOCKS as String].contains(type),
              let host = proxy[kCFProxyHostNameKey as String] as? String, !host.isEmpty,
              let number = proxy[kCFProxyPortNumberKey as String] as? Int,
              let rawPort = UInt16(exactly: number), let port = NWEndpoint.Port(rawValue: rawPort) else {
            return .inconclusive(.proxyUnverified)
        }
        let proxyEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: port)
        var configuration = type == kCFProxyTypeSOCKS as String
            ? ProxyConfiguration(socksv5Proxy: proxyEndpoint)
            : ProxyConfiguration(httpCONNECTProxy: proxyEndpoint)
        configuration.allowFailover = false
        if !forceIPv4 {
            return await probe(.ipv4, (endpoint.host, 443), inspectNAT: false, proxy: configuration,
                               exit: endpoint, forceIPv4: false)
        }
        let requiredProxy = configuration
        async let proxied = probe(.ipv4, (endpoint.host, 443), inspectNAT: false, proxy: requiredProxy,
                                  exit: endpoint, forceIPv4: false)
        // FX forwards game traffic over sockets. An explicit proxy alone cannot
        // establish the path used by those sockets. Send the second request
        // only after Network.framework confirms it selected the active tunnel.
        async let socket = probeTunnelExit(endpoint)
        let (proxyResult, socketResult) = await (proxied, socket)
        return alignProxyExit(proxyResult, socketResult: socketResult)
    }

    private static func probeTunnelExit(_ endpoint: ExitEndpoint) async -> HostProbeOutcome {
        // The UDP route lookup does not transmit application data. Bind the TLS
        // source to the same tunnel address before Network.framework dials.
        guard let source = tunnelSource(toward: IPv4Address(endpoint.host) ?? Self.ipv4RouteAnchor) else {
            return .inconclusive(.proxyUnverified)
        }
        return await probe(.ipv4, (endpoint.host, 443), inspectNAT: false, requireTunnel: true,
                           exit: endpoint, localSource: source)
    }

    private static func tunnelSource(toward destination: IPv4Address) -> IPv4Address? {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var remote = sockaddr_in()
        remote.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        remote.sin_family = sa_family_t(AF_INET)
        remote.sin_port = UInt16(443).bigEndian
        remote.sin_addr = destination.rawValue.withUnsafeBytes { $0.loadUnaligned(as: in_addr.self) }
        let connected = withUnsafePointer(to: &remote) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard connected == 0 else { return nil }
        var local = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let result = withUnsafeMutablePointer(to: &local) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        guard result == 0, let source = withUnsafeBytes(of: &local.sin_addr, { IPv4Address(Data($0)) }),
              isTunnelAddress(source) else { return nil }
        return source
    }

    static func alignProxyExit(_ proxyResult: HostProbeOutcome, socketResult: HostProbeOutcome) -> HostProbeOutcome {
        guard proxyResult != .cancelled, socketResult != .cancelled else { return .cancelled }
        if case .passed = proxyResult, case .passed = socketResult { return socketResult }
        if case .ipv6Exit = proxyResult, case .ipv6Exit = socketResult { return socketResult }
        // The proxy observation still establishes IPv6 for that route even
        // when the native game socket cannot be proven to follow it.
        if case .ipv6Exit = proxyResult { return proxyResult }
        if socketResult == .rejected(.noRoute) { return socketResult }
        return .inconclusive(.proxyUnverified)
    }

    private static func hasSystemProxy(_ settings: CFDictionary) -> Bool {
        let values = settings as NSDictionary
        let flags = ["HTTPEnable", "HTTPSEnable", "SOCKSEnable", "ProxyAutoConfigEnable", "ProxyAutoDiscoveryEnable"]
        return flags.contains { (values[$0] as? NSNumber)?.boolValue == true }
    }

    private static func usesIPv4Tunnel(_ path: NWPath?) -> Bool {
        guard let path, case .hostPort(let host, _) = path.localEndpoint, case .ipv4(let address) = host else { return false }
        return isTunnelAddress(address)
    }

    private static func isTunnelAddress(_ address: IPv4Address) -> Bool {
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
        if case .ipv6Exit = primary { return primary }
        guard primary != .cancelled, !Task.isCancelled else { return .cancelled }
        return .combine(primary, await attempt(true))
    }

    private static let queue = DispatchQueue(label: "com.lsjop.hd2fx.host-network", qos: .utility)

    static func probe(_ kind: HostProbeKind, _ endpoint: Endpoint, serverName: String? = nil, inspectNAT: Bool,
                      proxy: ProxyConfiguration? = nil, requireTunnel: Bool = false,
                      exit: ExitEndpoint? = nil, forceIPv4: Bool = true, localSource: IPv4Address? = nil) async -> HostProbeOutcome {
        guard !Task.isCancelled else { return .cancelled }
        let probe = Attempt(kind: kind, endpoint: endpoint, serverName: serverName, inspectNAT: inspectNAT,
                            proxy: proxy, requireTunnel: requireTunnel, exit: exit, forceIPv4: forceIPv4, localSource: localSource)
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
        private let boundTunnel: Bool
        private let exit: ExitEndpoint?
        private let probeNode: String
        private var response = Data()
        private let nonce = (0..<12).map { _ in UInt8.random(in: .min ... .max) }
        private var continuation: CheckedContinuation<HostProbeOutcome, Never>?
        private var timeout: DispatchWorkItem?
        private var completed = false
        private var sentAt: DispatchTime?

        init(kind: HostProbeKind, endpoint: Endpoint, serverName: String?, inspectNAT: Bool,
             proxy: ProxyConfiguration?, requireTunnel: Bool, exit: ExitEndpoint?, forceIPv4: Bool, localSource: IPv4Address?) {
            self.kind = kind
            self.inspectNAT = inspectNAT
            self.requireTunnel = requireTunnel
            explicitProxy = proxy != nil
            boundTunnel = localSource != nil
            self.exit = exit
            probeNode = endpoint.host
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
            if let localSource {
                parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(localSource), port: .any)
            }
            if forceIPv4 {
                (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
            }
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
            case .ready:
                guard sentAt == nil else { return }
                guard !requireTunnel || HostNetworkProbe.usesIPv4Tunnel(connection.currentPath) else {
                    finish(.inconclusive(.proxyUnverified))
                    return
                }
                sentAt = .now()
                if kind == .ipv4 {
                    guard let exit else { finish(.inconclusive(.exitUnverified)); return }
                    let request = "GET \(exit.path) HTTP/1.0\r\nHost: \(exit.host)\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n"
                    connection.send(content: Data(request.utf8), completion: .contentProcessed { [weak self] error in
                        if let error { self?.finish(Self.classify(error)) }
                        else { self?.receiveExit(exit) }
                    })
                    return
                }
                connection.send(content: Data(STUNBinding.requestBytes(transaction: nonce)),
                                completion: .contentProcessed { [weak self] error in
                    if let error { self?.finish(Self.classify(error)) }
                })
                receive()
            case .failed(let error), .waiting(let error):
                if requireTunnel && sentAt == nil && !boundTunnel { finish(.inconclusive(.proxyUnverified)) }
                else if explicitProxy { finish(.inconclusive(.endpoint)) }
                else { finish(Self.classify(error)) }
            case .cancelled:
                finish(.cancelled)
            default:
                break
            }
        }

        private func receiveExit(_ exit: ExitEndpoint) {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, complete, error in
                guard let self, !self.completed else { return }
                if let data { self.response.append(data) }
                guard self.response.count <= 8_192, error == nil else {
                    self.finish(.inconclusive(.endpoint))
                    return
                }
                if complete { self.finish(exit.outcome(self.response)) }
                else { self.receiveExit(exit) }
            }
        }

        private func receive() {
            connection.receiveMessage { [weak self] data, _, _, error in
                guard let self, !self.completed else { return }
                if let data, let sentAt = self.sentAt, STUNBinding.matchesSuccess(data, transaction: self.nonce) {
                    guard let address = STUNBinding.mappedPublicIPv4(data, transaction: self.nonce) else {
                        self.finish(.inconclusive(.invalidMapping))
                        return
                    }
                    let elapsed = DispatchTime.now().uptimeNanoseconds - sentAt.uptimeNanoseconds
                    self.finish(.passed(rtt: Double(elapsed) / 1_000_000,
                                        behaviorAttributes: self.inspectNAT && STUNBinding.hasBehaviorAttributes(data),
                                        route: .init(address: address.debugDescription, node: self.probeNode)))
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

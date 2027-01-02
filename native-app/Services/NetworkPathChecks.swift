#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Foundation
import Network
import dnssd
import os

enum PathResult: String, Equatable, Sendable {
    case unverified, passed, failed, timeout, dns, noRoute, noAddress, disabled

    var failedCheck: Bool { [.failed, .timeout, .dns, .noRoute].contains(self) }
    var status: HostNetworkStatus { self == .passed ? .passed : failedCheck ? .failed : .unverified }
}

struct GuestPath: Equatable {
    var dns = PathResult.unverified
    var ipv4 = PathResult.unverified
    var udp = PathResult.unverified
    var steamLogin = PathResult.unverified
    var steamNetwork = PathResult.unverified
    var backend = PathResult.unverified
    var exitCountry: String?
    var steamPeerCountry: String?
    var exitNode: String?
    var checkedAt: Date?

    var status: HostNetworkStatus {
        let checks = [dns, ipv4, udp]
        if checks.contains(where: \.failedCheck) { return .failed }
        return checks.allSatisfy { $0 == .passed } ? .passed : .unverified
    }
}

struct NetworkPaths: Equatable, Sendable {
    enum Mode: Equatable { case unknown, direct, global, split, protocolMismatch, fxMismatch, familyMismatch }
    var dns = PathResult.unverified
    var https = PathResult.unverified
    var ipv4 = PathResult.unverified
    var hasGlobalIPv6 = false
    var ipv6 = PathResult.unverified
    var domesticTCP = false
    var internationalTCP = false
    var domesticHTTPS: String?
    var internationalHTTPS: String?
    var ipv6Country: String?
    var domesticUDP: String?
    struct UDPExit: Equatable, Sendable {
        let node: String
        let provider: String
        let country: String
        let checkedAt: Date
        let preferred: Bool
    }
    private(set) var udpExits: [String: UDPExit] = [:]
    var references: [UDPExit] {
        udpExits.values.sorted { ($0.preferred ? 0 : 1, $0.node) < ($1.preferred ? 0 : 1, $1.node) }
    }
    var internationalUDP: String? { references.first?.country }
    var internationalUDPAt: Date? { references.first?.checkedAt }

    mutating func recordReference(_ node: STUNNode, country: String?, at date: Date) {
        guard node.region == nil else { return }
        udpExits[node.id] = country.map {
            .init(node: node.id, provider: node.provider, country: $0, checkedAt: date, preferred: node.role != "backup")
        }
    }

    mutating func expireReferences(at date: Date) {
        for (node, check) in udpExits where date.timeIntervalSince(check.checkedAt) > 360 {
            udpExits[node] = nil
        }
    }

    func differsFromGuest(_ fx: GuestPath) -> Bool {
        guard let node = fx.exitNode, let host = udpExits[node], let country = fx.exitCountry,
              let checkedAt = fx.checkedAt, abs(checkedAt.timeIntervalSince(host.checkedAt)) <= 60 else { return false }
        return host.country != country
    }
    var steamLogin = PathResult.unverified
    var steamNetwork = PathResult.unverified
    var checkedAt: Date?
    var servicesAt: Date?
    var dnsAt: Date?
    var v6At: Date?
    var domesticUDPAt: Date?

    var differentProtocols: Bool {
        (internationalHTTPS != nil && internationalUDP != nil && internationalHTTPS != internationalUDP)
        || (domesticHTTPS != nil && domesticUDP != nil && domesticHTTPS != domesticUDP)
    }

    // All comparisons are of measured regions with mainland China as the
    // reference. Nothing here can identify a proxy, physical location or lobby.
    func mode(fx: GuestPath = .init()) -> Mode {
        if let local = domesticHTTPS, domesticUDP == local,
           let remote = internationalHTTPS, let udp = internationalUDP,
           local != remote && local != udp && remote != udp { return .split }
        if let https = internationalHTTPS, let udp = internationalUDP, https != udp { return .protocolMismatch }
        if differsFromGuest(fx) { return .fxMismatch }
        if let v6 = ipv6Country, let v4 = internationalHTTPS, v6 != v4 { return .familyMismatch }
        if let http = domesticHTTPS, let udp = domesticUDP, http != udp { return .protocolMismatch }
        guard let local = domesticHTTPS, let remote = internationalHTTPS, let udp = internationalUDP,
              udp == remote else { return .unknown }
        if local != remote || references.contains(where: { $0.country != udp }) { return .split }
        guard let domesticUDP, domesticUDP == local else { return .unknown }
        return remote == "CN" ? .direct : .global
    }
}

/// DNSServiceGetAddrInfo respects the system resolver including scoped DNS.
/// State and lifetime of the unretained C callback are confined to this queue.
final class DNSLookup: @unchecked Sendable {
    private static let queue = DispatchQueue(label: "launcher.network.dns", qos: .utility)
    private var service: DNSServiceRef?
    private var callback: CheckedContinuation<(PathResult, IPv4Address?), Never>?
    private var done = false

    func resolve(_ name: String) async -> PathResult { await resolveIPv4(name).0 }

    func resolveIPv4(_ name: String) async -> (PathResult, IPv4Address?) {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                Self.queue.async { [self] in
                    guard !done else { continuation.resume(returning: (.unverified, nil)); return }
                    callback = continuation
                    let status = DNSServiceGetAddrInfo(&service, 0, 0, UInt32(kDNSServiceProtocol_IPv4), name,
                        { _, _, _, error, _, address, _, info in
                            guard let info else { return }
                            let lookup = Unmanaged<DNSLookup>.fromOpaque(info).takeUnretainedValue()
                            guard error == 0, let address, address.pointee.sa_family == AF_INET else {
                                lookup.finish(.dns)
                                return
                            }
                            var raw = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr
                            lookup.finish(.passed, address: IPv4Address(Data(bytes: &raw, count: 4)))
                        }, Unmanaged.passUnretained(self).toOpaque())
                    guard status == 0, DNSServiceSetDispatchQueue(service, Self.queue) == 0 else {
                        finish(.dns)
                        return
                    }
                    Self.queue.asyncAfter(deadline: .now() + 2) { self.finish(.timeout) }
                }
            }
        } onCancel: {
            Self.queue.async { self.finish(.unverified) }
        }
    }

    private func finish(_ result: PathResult, address: IPv4Address? = nil) {
        guard !done else { return }
        done = true
        if let service { DNSServiceRefDeallocate(service) }
        service = nil
        callback?.resume(returning: (result, address))
        callback = nil
    }
}

/// Never follow an egress service to another origin. A proxy-side v6 address
/// is insufficient to establish that this Mac can use IPv6.
private final class HTTPProbeDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    let family = OSAllocatedUnfairLock(initialState: 0)
    let tcp = OSAllocatedUnfairLock(initialState: false)
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard let transaction = metrics.transactionMetrics.last else { return }
        tcp.withLock { $0 = ["http/1.0", "http/1.1", "h2"].contains(transaction.networkProtocolName ?? "") }
        guard !transaction.isProxyConnection,
              let peer = transaction.remoteAddress else { return }
        if let address = IPv6Address(peer), PublicNetworkAddress.isIPv6(address) {
            family.withLock { $0 = 6 }
        } else if IPv4Address(peer) != nil {
            // A system tunnel can use a synthetic local IPv4 endpoint. Still
            // require independent public v4 echo evidence before passing.
            family.withLock { $0 = 4 }
        }
    }
}

enum NetworkPathChecks {
    struct Report: Sendable {
        var paths = NetworkPaths()
        // Only retained in memory to notice router-side changes, never exported.
        var exits: [String: String] = [:]
    }

    static func globalAddress() -> Bool {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return false }
        defer { freeifaddrs(first) }
        for current in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = current.pointee
            guard entry.ifa_flags & UInt32(IFF_UP) != 0, let addr = entry.ifa_addr,
                  addr.pointee.sa_family == AF_INET6 else { continue }
            var address = UnsafeRawPointer(addr).assumingMemoryBound(to: sockaddr_in6.self).pointee.sin6_addr
            if let ip = IPv6Address(Data(bytes: &address, count: 16)), PublicNetworkAddress.isIPv6(ip) { return true }
        }
        return false
    }

    static func dns() async -> PathResult {
        let primary = await DNSLookup().resolve("api.steampowered.com")
        if primary == .passed || Task.isCancelled { return primary }
        let other = await DNSLookup().resolve("myip4.ipip.net")
        if other == .passed { return other }
        return primary == .timeout || other == .timeout ? .timeout : .dns
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 4
        config.httpMaximumConnectionsPerHost = 1
        return URLSession(configuration: config)
    }()

    static func address(_ text: String, domestic: Bool, ipv6: Bool) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if domestic {
            guard value.hasPrefix("当前 IP：") else { return nil }
            value = String(value.dropFirst("当前 IP：".count).prefix { !$0.isWhitespace })
        }
        if ipv6 {
            guard let ip = IPv6Address(value), PublicNetworkAddress.isIPv6(ip) else { return nil }
            return ip.debugDescription
        }
        guard let ip = IPv4Address(value), PublicNetworkAddress.isIPv4(ip) else { return nil }
        return ip.debugDescription
    }

    struct Response {
        var httpStatus: Int? = nil
        var result: PathResult
        var body: String = ""
        var family = 0
        var tcp = false
    }

    static func request(_ endpoint: String, head: Bool = false) async -> Response {
        guard let url = URL(string: endpoint), !Task.isCancelled else { return .init(result: .unverified) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = head ? "HEAD" : "GET"
        request.setValue("NetworkCheck/1", forHTTPHeaderField: "User-Agent")
        let observer = HTTPProbeDelegate()
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: observer)
            if head, let http = response as? HTTPURLResponse, http.url == url {
                bytes.task.cancel()
                return .init(httpStatus: http.statusCode, result: .passed)
            }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url,
                  head || http.expectedContentLength <= 2048 else {
                bytes.task.cancel()
                return .init(result: .failed)
            }
            var body = Data()
            for try await byte in bytes {
                guard body.count < 2048, !Task.isCancelled else {
                    bytes.task.cancel()
                    return .init(result: .failed)
                }
                body.append(byte)
            }
            return .init(result: .passed, body: String(decoding: body, as: UTF8.self),
                         family: observer.family.withLock { $0 }, tcp: observer.tcp.withLock { $0 })
        } catch let error as URLError {
            switch error.code {
            case .cancelled: return .init(result: .unverified)
            case .timedOut: return .init(result: .timeout)
            case .cannotFindHost, .dnsLookupFailed: return .init(result: .dns)
            case .notConnectedToInternet: return .init(result: .noRoute)
            default: return .init(result: .failed)
            }
        } catch { return .init(result: .failed) }
    }

    // Each result is published independently. A slow DNS or IPv6 result never
    // holds up the first UDP sample, the HTTPS checks or the Steam checks.
    static func https(geo: UDPExitGeoIP?) async -> Report {
        var result = Report()
        async let local = request("https://myip4.ipip.net/")
        var foreign = await request("https://api.ipify.org/")
        var provider = "ipify"
        if address(foreign.body, domestic: false, ipv6: false) == nil {
            foreign = await request("https://checkip.amazonaws.com/")
            provider = "aws"
        }
        let domestic = await local
        if let value = address(domestic.body, domestic: true, ipv6: false) {
            result.exits["cn"] = value
            result.paths.domesticHTTPS = geo?.country(value)
        }
        if let value = address(foreign.body, domestic: false, ipv6: false) {
            result.exits[provider] = value
            result.paths.internationalHTTPS = geo?.country(value)
        }
        result.paths.domesticTCP = domestic.tcp
        result.paths.internationalTCP = foreign.tcp
        result.paths.https = [domestic.result, foreign.result].contains(.passed) ? .passed : foreign.result
        let v4 = (domestic.family == 4 && result.exits["cn"] != nil) ||
            (foreign.family == 4 && result.exits[provider] != nil)
        result.paths.ipv4 = v4 ? .passed : result.paths.https == .passed ? .unverified : result.paths.https
        result.paths.checkedAt = Date()
        return result
    }

    static func v6(disabled: Bool, supportsV6: Bool, geo: UDPExitGeoIP?) async -> Report {
        var result = Report()
        result.paths.hasGlobalIPv6 = globalAddress()
        if disabled { result.paths.ipv6 = .disabled }
        else if !result.paths.hasGlobalIPv6 { result.paths.ipv6 = .noAddress }
        else if !supportsV6 { result.paths.ipv6 = .noRoute }
        else {
            let response = await request("https://api6.ipify.org/")
            if response.family == 6, let value = address(response.body, domestic: false, ipv6: true) {
                result.exits["v6"] = value
                result.paths.ipv6Country = geo?.country(value)
                result.paths.ipv6 = .passed
            } else { result.paths.ipv6 = response.result == .passed ? .unverified : response.result }
        }
        result.paths.v6At = Date()
        return result
    }

    static func steam() async -> (PathResult, PathResult) {
        let login = await request("https://store.steampowered.com/login/", head: true)
        let network = await request("https://api.steampowered.com/ISteamWebAPIUtil/GetServerInfo/v1/")
        var status = network.result
        if status == .passed {
            let body = try? JSONSerialization.jsonObject(with: Data(network.body.utf8)) as? [String: Any]
            if body?["servertime"] as? NSNumber == nil { status = .failed }
        }
        return (login.result, status)
    }
}

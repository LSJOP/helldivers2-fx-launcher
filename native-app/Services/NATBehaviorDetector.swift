#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Foundation
import Network
import os

/// Same endpoint AND same live socket. A changed mapping is an event,
/// not packet loss or evidence of a change in a particular router.
struct UDPHealthMonitor {
    private(set) var last: HostProbeOutcome.Route?
    private(set) var firstAt: Date?
    private(set) var lastAt: Date?
    private(set) var samples = 0
    private(set) var changes = 0
    private(set) var longestInterval: TimeInterval = 0

    @discardableResult
    mutating func record(_ route: HostProbeOutcome.Route, at: Date) -> Bool {
        if last?.node != route.node { self = Self() }
        guard route.port != nil else { return false }
        let changed = last != nil && last != route
        if changed { changes += 1 }
        if let lastAt, !changed { longestInterval = max(longestInterval, at.timeIntervalSince(lastAt)) }
        firstAt = firstAt ?? at
        lastAt = at
        samples += 1
        last = route
        return changed
    }
}

enum NATBehaviorDetector {
    enum Comparison: String { case same, different, insufficient }
    struct Reply: Sendable, Equatable {
        let provider: String
        let destination: IPv4Address
        let mapping: STUNBinding.Mapping
        let behaviorHint: Bool
    }
    struct Report {
        var replies: [Reply] = []
        var at = Date()
        var comparison: Comparison {
            guard let first = replies.first, let other = replies.last, first.provider != other.provider,
                  first.destination != other.destination else { return .insufficient }
            return first.mapping == other.mapping ? .same : .different
        }
        // No allow-listed RFC 5780 test pair with a trusted alternate. Never
        // send to OTHER-ADDRESS learned from an unauthenticated STUN packet.
        var filtering: NetworkEnvironmentDetector.Confidence { .unknown }
    }

    /// User-initiated only. One bound source port, two reviewed public nodes,
    /// no retries, no arbitrary alternate targets and no local routing changes.
    static func inspect(nodes: [STUNNode]) async -> Report {
        var report = Report()
        let targets = nodes.filter { $0.region == nil && $0.port == 3478 &&
            ["stun.cloudflare.com", "global.stun.twilio.com"].contains($0.host) }
        guard targets.count == 2, targets.first?.provider != targets.last?.provider else { return report }
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return report }
        defer { Darwin.close(fd) }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var local = sockaddr_in()
        local.sin_family = sa_family_t(AF_INET)
        local.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        guard withSocketAddress(&local, { bind(fd, $0, $1) }) == 0 else { return report }
        for node in targets {
            if Task.isCancelled { break }
            if let earliest = STUNRateLimit.readyAt(node), earliest > .now {
                guard earliest <= ContinuousClock.now + .seconds(8) else { continue }
                do { try await ContinuousClock().sleep(until: earliest) } catch { break }
            }
            let (status, ip) = await DNSLookup().resolveIPv4(node.host)
            guard !Task.isCancelled, status == .passed, let ip, PublicNetworkAddress.isIPv4(ip),
                  STUNRateLimit.reserve(node, extra: .milliseconds(1400)) else { continue }
            let cancelled = OSAllocatedUnfairLock(initialState: false)
            let response: Reply? = await withTaskCancellationHandler {
                await withCheckedContinuation { done in
                    DispatchQueue.global(qos: .utility).async {
                        done.resume(returning: exchange(fd: fd, ip: ip, node: node, cancelled: cancelled))
                    }
                }
            } onCancel: { cancelled.withLock { $0 = true } }
            if let response { report.replies.append(response) }
        }
        report.at = Date()
        return report
    }

    private static func withSocketAddress<T>(_ addr: inout sockaddr_in,
                                             _ action: (UnsafeMutablePointer<sockaddr>, socklen_t) -> T) -> T {
        withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { action($0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
    }

    private static func exchange(fd: Int32, ip: IPv4Address, node: STUNNode,
                                 cancelled: OSAllocatedUnfairLock<Bool>) -> Reply? {
        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        target.sin_port = node.port.bigEndian
        target.sin_addr.s_addr = ip.rawValue.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        let nonce = (0..<12).map { _ in UInt8.random(in: 0...255) }
        let packet = STUNBinding.requestBytes(transaction: nonce)
        guard !cancelled.withLock({ $0 }), withSocketAddress(&target, {
            sendto(fd, packet, packet.count, MSG_DONTWAIT, $0, $1)
        }) == packet.count else { return nil }
        STUNRateLimit.didSend(node)
        var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let until = ContinuousClock.now + .milliseconds(1400)
        var buffer = [UInt8](repeating: 0, count: 1536)
        while ContinuousClock.now < until && !cancelled.withLock({ $0 }) {
            let count = poll(&pfd, 1, 80)
            if count < 0 { return nil }
            if count == 0 { continue }
            guard pfd.revents & Int16(POLLIN) != 0 else { return nil }
            var peer = sockaddr_in()
            let n = withSocketAddress(&peer) { address, size in
                var length = size
                return recvfrom(fd, &buffer, 1536, MSG_DONTWAIT, address, &length)
            }
            guard n > 0 && n < buffer.count, peer.sin_family == AF_INET,
                  peer.sin_addr.s_addr == target.sin_addr.s_addr, peer.sin_port == target.sin_port else { continue }
            let data = Data(buffer.prefix(n))
            guard let mapping = STUNBinding.mappedPublicAddress(data, transaction: nonce) else { continue }
            return .init(provider: node.provider, destination: ip, mapping: mapping,
                         behaviorHint: STUNBinding.hasBehaviorAttributes(data))
        }
        return nil
    }
}

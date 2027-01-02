#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Foundation
import Network
import SystemConfiguration

/// Values containing addresses stay in memory. The diagnostic export uses a
/// separate allow-list and never encodes this struct.
struct NetworkEnvironmentDetector: Equatable, Sendable {
    enum Confidence: String { case confirmed, suspected, unknown, inapplicable }
    enum Medium: String, Sendable { case wired, wifi, usb }
    struct Port: Identifiable, Equatable, Sendable {
        let id: String
        let medium: Medium
        let linked: Bool
    }

    var physical: [Port] = []
    var primary: String?
    var primary6: String?
    var gateway: String?
    var gateway6: String?
    var resolvers: [String] = []
    var ipv4: String?
    var hasGlobalIPv6 = false
    var tunnels: [String] = []
    var vpnConnected = false
    var proxyConfigured: Bool?
    var extensionConfigured = false
    var primaryPort: Port? { physical.first { $0.id == primary || (primary == nil && $0.id == primary6) } }
    var tunnelDefault: Bool { tunnels.contains { $0 == primary || $0 == primary6 } }
    var sharedRange: Confidence {
        guard let ipv4 else { return .inapplicable }
        let bytes = ipv4.split(separator: ".").compactMap { UInt8($0) }
        return bytes.count == 4 && bytes[0] == 100 && (64...127).contains(bytes[1]) ? .suspected : .unknown
    }

    func publicInterface(_ observed: String?) -> Confidence {
        guard let ipv4, let local = IPv4Address(ipv4) else { return .inapplicable }
        return PublicNetworkAddress.isIPv4(local) && observed == ipv4 && !tunnelDefault ? .confirmed : .unknown
    }

    func additionalNAT(wan: String, observed: String?) -> Confidence {
        guard let ipv4, let local = IPv4Address(ipv4) else { return .inapplicable }
        guard !tunnelDefault, !vpnConnected, gateway != nil, primaryPort?.linked == true,
              let observed, let remote = IPv4Address(observed), PublicNetworkAddress.isIPv4(remote),
              !PublicNetworkAddress.isIPv4(local) else { return .unknown }
        return ["private", "shared"].contains(wan) ? .suspected : .unknown
    }

    static func read() -> Self {
        var e = Self()
        guard let store = SCDynamicStoreCreate(nil, "NetworkEnvironment" as CFString, nil, nil) else { return e }
        func values(_ key: String) -> [String: Any] {
            SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any] ?? [:]
        }
        let v4 = values("State:/Network/Global/IPv4")
        let v6 = values("State:/Network/Global/IPv6")
        e.primary = v4["PrimaryInterface"] as? String
        e.primary6 = v6["PrimaryInterface"] as? String
        e.gateway = v4["Router"] as? String
        e.gateway6 = v6["Router"] as? String
        e.resolvers = values("State:/Network/Global/DNS")["ServerAddresses"] as? [String] ?? []
        if let primary = e.primary {
            let addresses = values("State:/Network/Interface/\(primary)/IPv4")["Addresses"] as? [String]
            e.ipv4 = addresses?.first
        }
        e.hasGlobalIPv6 = NetworkPathChecks.globalAddress()
        if let proxies = SCDynamicStoreCopyProxies(store) as? [String: Any] {
            let keys = ["HTTPEnable", "HTTPSEnable", "SOCKSEnable", "ProxyAutoConfigEnable", "ProxyAutoDiscoveryEnable"]
            e.proxyConfigured = keys.contains { (proxies[$0] as? NSNumber)?.boolValue == true }
        }
        // Presence alone does not establish use by the Guest, a VPN or a game.
        if let names = values("State:/Network/Interface")["Interfaces"] as? [String] {
            e.tunnels = names.filter { $0.hasPrefix("utun") || $0.hasPrefix("tun") || $0.hasPrefix("tap") }
        }
        let serviceData = SCDynamicStoreCopyMultiple(store, nil, [
            "State:/Network/Service/[^/]+/(VPN|IPSec|PPP)",
            "Setup:/Network/Service/[^/]+/Interface"
        ] as CFArray) as? [String: [String: Any]] ?? [:]
        for (key, value) in serviceData {
            if key.hasSuffix("/Interface") {
                if value["Type"] as? String == "VPN", value["SubType"] != nil { e.extensionConfigured = true }
            } else if !key.hasSuffix("/PPP"), let serviceID = key.split(separator: "/").dropLast().last,
                      let connection = SCNetworkConnectionCreateWithServiceID(nil, String(serviceID) as CFString, nil, nil),
                      SCNetworkConnectionGetStatus(connection) == .connected { e.vpnConnected = true }
        }
        for iface in SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [] {
            guard let device = SCNetworkInterfaceGetBSDName(iface) as String?,
                  let kind = SCNetworkInterfaceGetInterfaceType(iface) as String? else { continue }
            let classes = SystemIPv6.hardware(device)
            guard SystemIPv6.eligible(kind: kind, device: device,
                                      layered: SCNetworkInterfaceGetInterface(iface) != nil, classes: classes) else { continue }
            let medium: Medium = kind == kSCNetworkInterfaceTypeIEEE80211 as String ? .wifi :
                classes.contains("IOUSBHostDevice") ? .usb : .wired
            let linked = (values("State:/Network/Interface/\(device)/Link")["Active"] as? NSNumber)?.boolValue ?? false
            e.physical.append(.init(id: device, medium: medium, linked: linked))
        }
        e.physical.sort { $0.id < $1.id }
        return e
    }
}

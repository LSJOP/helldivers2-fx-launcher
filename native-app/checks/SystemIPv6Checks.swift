#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Foundation
import SystemConfiguration

@main
struct SystemIPv6Checks {
    typealias IPv6 = SystemIPv6
    typealias Service = IPv6.Service
    static let automatic = ["ConfigMethod": "Automatic"]
    static let manual: [String: Any] = [
        "ConfigMethod": "Manual", "Addresses": ["2001:db8::3"],
        "PrefixLength": [64], "Router": "2001:db8::1",
    ]

    static func check(_ condition: Bool, _ name: String) {
        guard condition else { fatalError("FAIL \(name)") }
        print("PASS \(name)")
    }

    static func main() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("host-ipv6-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        setenv("HD2FX_NATIVE_TEST_ROOT", root.path, 1)
        defer { try? FileManager.default.removeItem(at: root) }
        check(IPv6.receipt.path.hasPrefix(root.path + "/"), "receipt isolated")
        try testNativeStaging(root)
        try testTransactions()
    }

    static func testTransactions() throws {
        func physical(_ kind: String, _ device: String, _ classes: [String], layered: Bool = false) -> Bool {
            IPv6.eligible(kind: kind, device: device, layered: layered, classes: classes)
        }
        let pci = ["IOEthernetInterface", "IOPCIDevice"]
        check(physical("IEEE80211", "en1", pci) && physical("Ethernet", "en0", pci), "physical Wi-Fi and Ethernet")
        check(physical("Ethernet", "en5", ["IOUSBHostDevice"]) &&
              physical("Ethernet", "en6", pci + ["IOThunderboltController"]), "USB and Thunderbolt PCIe adapters")
        for excluded in ["VPN", "Bridge", "IPSec", "PPP", "VLAN", "Bond"] {
            check(!physical(excluded, "en1", pci), "exclude \(excluded)")
        }
        check(!physical("Ethernet", "utun2", pci) && !physical("Ethernet", "en4", pci, layered: true) &&
              !physical("Ethernet", "en4", []) && !physical("Ethernet", "en4", ["AppleThunderboltIPPort"] + pci) &&
              !physical("Ethernet", "en4", ["AppleUSBDeviceNCM11Data"] + pci) &&
              !physical("Ethernet", "en4", ["VirtualEthernetController"] + pci),
              "exclude tunnels, layered, unconfirmed, internal and virtual adapters")

        let wifi = try Service(device: "en1", kind: "IEEE80211", enabled: true, settings: automatic)
        let ethernet = try Service(device: "en0", kind: "Ethernet", enabled: true, settings: manual)
        let link = try Service(device: "en4", kind: "Ethernet", enabled: true, settings: ["ConfigMethod": "LinkLocal"])
        let off = try Service(device: "en5", kind: "Ethernet", enabled: false, settings: automatic)
        let baseline = ["wifi": wifi, "lan": ethernet, "usb": link, "old": off]
        var live = baseline
        func read() -> IPv6.Table { live }
        func snapshot() -> IPv6.Snapshot { IPv6.inspect(read) }
        var writes = 0
        func run(_ action: IPv6.Action, _ expected: IPv6.Snapshot? = nil) -> IPv6.Snapshot {
            IPv6.transact(action, expected: expected ?? snapshot(), read: read) { before, changes, prepare in
                check(before == live, "expected inventory checked before mutation")
                try prepare()
                if action == .disable {
                    let saved = try IPv6.load()
                    check(changes.allSatisfy { saved[$0.key] == live[$0.key] }, "durable original before write")
                }
                writes += 1
                live.merge(changes) { _, changed in changed }
            }
        }

        check(IPv6.inspect { [:] }.status == .unsupported, "unsupported without eligible network service")
        check(IPv6.inspect { throw IPv6.Issue.readFailed }.status == .readFailed, "read failure")
        check(IPv6.inspect { throw IPv6.Issue.authorizationRequired }.status == .authorizationRequired,
              "permission failure")
        check(snapshot().status == .mixed && !snapshot().canRestore, "mixed state without backup")
        for error in [IPv6.Issue.cancelled, .authorizationRequired, .applyFailed] {
            let state = IPv6.transact(.disable, expected: snapshot(), read: read) { _, _, _ in throw error }
            check(state.issue == error && state.status == .mixed && live == baseline &&
                  !FileManager.default.fileExists(atPath: IPv6.receipt.path), "\(error) preserves original state")
        }
        let stale = snapshot()
        live["lan"] = link
        check(run(.disable, stale).issue == .changed && writes == 0, "same aggregate state cannot mask adapter change")
        live = baseline
        let disabled = run(.disable)
        check(disabled.status == .disabled && disabled.canRestore && !disabled.canAutomaticallyEnable,
              "disabled statuses come from readback")
        let saved = try Data(contentsOf: IPv6.receipt)
        let attrs = try FileManager.default.attributesOfItem(atPath: IPv6.receipt.path)
        check((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600, "private receipt")
        let second = run(.disable)
        let current = try Data(contentsOf: IPv6.receipt)
        check(second == disabled && writes == 1 && current == saved, "duplicate disable preserves first backup")
        check(run(.automatic).issue == .changed && writes == 1, "automatic cannot supersede backup")
        live.removeValue(forKey: "usb")
        check(run(.restore).status == .mixed && live["old"] == off && live["lan"] == ethernet && live["wifi"] == wifi,
              "manual and automatic restored, original off left alone")
        live["usb"] = link.disabled
        check(snapshot().canRestore && run(.restore).issue == nil && live == baseline,
              "disconnected adapter retains its own link-local recovery")

        _ = run(.disable)
        let newer = try Service(device: "en0", kind: "Ethernet", enabled: true, settings: ["ConfigMethod": "LinkLocal"])
        live["lan"] = newer
        check(run(.restore).issue == nil && live["lan"] == newer && live["usb"] == link,
              "external edit left intact while other adapters restore")
        live["lan"] = newer.disabled
        check(!snapshot().canRestore && !snapshot().canAutomaticallyEnable && snapshot().issue == .changed &&
              run(.restore).issue == .changed && live["lan"] == newer.disabled,
              "changed disabled configuration protected")
        live["lan"] = newer
        _ = run(.disable)
        check(run(.restore).issue == nil && live["lan"] == newer, "new explicit disable protects latest external settings")

        let failed = IPv6.transact(.disable, expected: snapshot(), read: read) { _, changes, prepare in
            try prepare()
            live["wifi"] = changes["wifi"]
            throw IPv6.Issue.applyFailed
        }
        check(failed.issue == .applyFailed && failed.canRestore && failed.status == .mixed, "partial failure remains recoverable")
        check(run(.restore).issue == nil && live["wifi"] == wifi, "restore only applied services")
        let drift = IPv6.transact(.disable, expected: snapshot(), read: read) { _, _, prepare in try prepare() }
        check(drift.issue == .verifyFailed && !drift.canRestore, "no successful write without readback")

        live["wifi"] = wifi.disabled
        check(!snapshot().canRestore && run(.restore).issue == nil && live["wifi"] == wifi.disabled,
              "failed commit cannot claim a later external disable")
        live = ["old": off, "lan": ethernet]
        check(snapshot().canAutomaticallyEnable && run(.automatic).status == .enabled &&
              live["lan"] == ethernet, "explicit automatic action touches only services without history")
        let bad = Data("bad backup".utf8)
        try CoreFS.atomicWrite(bad, to: IPv6.receipt)
        let prior = writes
        check(snapshot().issue == .backupFailed && run(.disable).issue == .backupFailed && writes == prior,
              "corrupt backup fails closed")
        try FileManager.default.removeItem(at: IPv6.receipt)
        try FileManager.default.createSymbolicLink(at: IPv6.receipt, withDestinationURL: IPv6.receipt.appendingPathExtension("missing"))
        check(run(.disable).issue == .backupFailed && writes == prior, "symlink receipt rejected")
    }

    // A synthetic private file, never a system session. Exercise the real SCNetworkProtocol
    // mutations in memory with no authorization, commit, apply or live network changes.
    static func testNativeStaging(_ root: URL) throws {
        let path = root.appendingPathComponent("synthetic.plist")
        let id = UUID().uuidString
        let service: [String: Any] = [
            "Interface": ["DeviceName": "en9999", "Hardware": "Ethernet", "Type": "Ethernet"],
            "IPv6": manual, "IPv4": ["ConfigMethod": "DHCP"],
            "Proxies": ["HTTPEnable": 0], "DNS": ["ServerAddresses": ["192.0.2.1"]]
        ]
        let missingID = UUID().uuidString
        var absent = service
        absent.removeValue(forKey: "IPv6")
        let fixture = ["NetworkServices": [id: service, missingID: absent]]
        let raw = try PropertyListSerialization.data(fromPropertyList: fixture, format: .xml, options: 0)
        try raw.write(to: path)
        guard let preferences = SCPreferencesCreate(nil, "IPv6 Fixture" as CFString, path.path as CFString),
              let ref = SCNetworkServiceCopy(preferences, id as CFString) else { fatalError("isolated SC service") }
        let original = try IPv6.configuration(ref, device: "en9999", kind: "Ethernet")
        check(original.enabled, "read synthetic enabled IPv6")
        try IPv6.stage(ref, before: original, target: original.disabled)
        try IPv6.stage(ref, before: original.disabled, target: original)
        guard let settings = SCPreferencesGetValue(preferences, "NetworkServices" as CFString) as? [String: NSDictionary]
        else { fatalError("isolated SC preferences") }
        check(settings[id] == service as NSDictionary, "SC disable and restore preserve every setting")
        try IPv6.stage(ref, before: original, target: original.disabled)
        let auto = try Service(device: "en9999", kind: "Ethernet", enabled: true, settings: automatic)
        try IPv6.stage(ref, before: original.disabled, target: auto)
        guard let missing = SCNetworkServiceCopy(preferences, missingID as CFString) else { fatalError("missing service fixture") }
        let unconfigured = try IPv6.configuration(missing, device: "en9999", kind: "Ethernet")
        check(!unconfigured.enabled && unconfigured.configuration == nil, "absent IPv6 protocol is off")
        try IPv6.stage(missing, before: unconfigured, target: auto)
        check(try Data(contentsOf: path) == raw, "no commit or apply during isolated test")
    }
}

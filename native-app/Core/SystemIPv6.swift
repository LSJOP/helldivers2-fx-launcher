import Foundation
import IOKit
import Security
import SystemConfiguration

/// Only the Dashboard's explicit action may enter apply. Reads never request authorization.
/// Both entry points are synchronous and belong off the main thread.
enum SystemIPv6 {
    enum Status: String, Sendable {
        case enabled, disabled, mixed, applying, readFailed, unsupported, authorizationRequired
    }
    enum Issue: String, Error, Sendable {
        case cancelled, authorizationRequired, changed, backupFailed, applyFailed, verifyFailed, readFailed
    }
    enum Action: Sendable { case disable, restore, automatic }

    struct Snapshot: Equatable, Sendable {
        var status: Status
        var canRestore = false
        var canAutomaticallyEnable = false
        var issue: Issue?
        // Compare the actual services the user saw, not just "enabled" or "mixed".
        var services: Table = [:]
    }

    struct Service: Codable, Equatable, Sendable {
        let device: String
        let kind: String
        var enabled: Bool
        // Full IPv6 property list, including manual addresses, prefix lengths and router.
        // nil denotes a supported but absent protocol. The enabled bit is stored separately.
        var configuration: Data?

        init(device: String, kind: String, enabled: Bool, settings: [String: Any]?) throws {
            self.device = device
            self.kind = kind
            self.enabled = enabled
            if var settings {
                settings.removeValue(forKey: kSCResvInactive as String)
                configuration = try PropertyListSerialization.data(fromPropertyList: settings, format: .xml, options: 0)
            }
        }

        var disabled: Self {
            var value = self
            value.enabled = false
            return value
        }
    }
    typealias Table = [String: Service]

    static func read() -> Snapshot { inspect(current) }

    static func apply(_ action: Action, expected: Snapshot) -> Snapshot {
        guard ProcessInfo.processInfo.environment["HD2FX_NATIVE_TEST_ROOT"] == nil else {
            var snapshot = read()
            snapshot.issue = .applyFailed
            return snapshot
        }
        return transact(action, expected: expected, read: current, write: commit)
    }

    // Only an exact match of service ID, network location, adapter, protocol and complete
    // disabled configuration qualifies for restore. Never replay settings from a file.
    static func inspect(_ read: () throws -> Table) -> Snapshot {
        do {
            let values = try read()
            guard !values.isEmpty else { return Snapshot(status: .unsupported) }
            let off = values.filter { !$0.value.enabled }
            var state = Snapshot(status: off.isEmpty ? .enabled : (off.count == values.count ? .disabled : .mixed),
                                 services: values)
            guard let original = try? load() else {
                state.issue = .backupFailed
                return state
            }
            state.canRestore = off.contains { original[$0.key]?.disabled == $0.value }
            let conflict = off.contains { original[$0.key] != nil && original[$0.key]?.disabled != $0.value }
            if conflict { state.issue = .changed }
            state.canAutomaticallyEnable = !off.isEmpty && !state.canRestore && !conflict
            return state
        } catch Issue.authorizationRequired {
            return Snapshot(status: .authorizationRequired, issue: .authorizationRequired)
        } catch {
            return Snapshot(status: .readFailed, issue: .readFailed)
        }
    }

    static func transact(_ action: Action, expected: Snapshot, read: () throws -> Table,
                         write: (Table, Table, () throws -> Void) throws -> Void) -> Snapshot {
        var failure: Issue?
        do {
            guard !expected.services.isEmpty else { throw Issue.changed }
            guard CoreFS.noSymlink(receipt),
                  let lock = try? CoreFileLock.acquire(receipt.deletingLastPathComponent().appendingPathComponent("system-ipv6.lock"))
            else { throw Issue.backupFailed }
            defer { lock.release() }
            let before = try read()
            guard before == expected.services else { throw Issue.changed }
            var original = try load()
            var changes: Table = [:]
            for (id, service) in before {
                switch action {
                case .disable:
                    guard service.enabled else { continue } // Includes already-disabled, previously backed-up services.
                    original[id] = service
                    changes[id] = service.disabled
                case .restore:
                    guard !service.enabled, let saved = original[id] else { continue }
                    guard saved.disabled == service else { failure = .changed; continue }
                    changes[id] = saved
                case .automatic:
                    guard !service.enabled else { continue }
                    guard expected.canAutomaticallyEnable, original[id] == nil else { throw Issue.changed }
                    changes[id] = try Service(device: service.device, kind: service.kind, enabled: true,
                                              settings: automaticConfiguration)
                }
            }
            if !changes.isEmpty {
                var prepared = false
                do {
                    try write(before, changes) {
                        // Staged edits are still private. Persist before the single system commit.
                        if action == .disable { try save(original) }
                        prepared = true
                    }
                } catch {
                    guard prepared else { throw error }
                    failure = error as? Issue ?? .applyFailed
                }
                let observed = try read()
                // Also reconcile partial failures. Don't claim a later external disable as
                // ours if a service never changed, or was already restored on this attempt.
                let finished = changes.keys.filter { observed[$0] != nil && observed[$0] == original[$0] }
                if !finished.isEmpty {
                    for id in finished { original.removeValue(forKey: id) }
                    try save(original)
                }
                if failure == nil, !changes.allSatisfy({ observed[$0.key] == $0.value }) { failure = .verifyFailed }
            }
        } catch {
            failure = error as? Issue ?? .applyFailed
        }
        var state = inspect(read)
        if let failure { state.issue = failure }
        return state
    }

    static var receipt: URL {
        CoreFS.nativeData().appendingPathComponent("network-changes/system-ipv6-v1.plist")
    }

    static func load() throws -> Table {
        guard CoreFS.noSymlink(receipt) else { throw Issue.backupFailed }
        var info = stat()
        guard lstat(receipt.path, &info) == 0 else {
            if errno == ENOENT { return [:] }
            throw Issue.backupFailed
        }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(), info.st_mode & 0o077 == 0,
              info.st_size <= CoreLimits.maxSmallFile, let data = try? Data(contentsOf: receipt),
              let table = try? PropertyListDecoder().decode(Table.self, from: data),
              table.values.allSatisfy({ $0.enabled && $0.configuration != nil })
        else { throw Issue.backupFailed }
        return table
    }

    private static func save(_ table: Table) throws {
        guard let data = try? PropertyListEncoder().encode(table), data.count <= CoreLimits.maxSmallFile,
              CoreFS.noSymlink(receipt), (try? CoreFS.atomicWrite(data, to: receipt)) != nil,
              (try? load()) == table else { throw Issue.backupFailed }
    }

    // A BSD name or service label alone is insufficient. Require a leaf Wi-Fi or Ethernet
    // interface backed by a PCI controller (including Thunderbolt PCIe) or USB host adapter.
    static func eligible(kind: String, device: String, layered: Bool, classes: [String]) -> Bool {
        guard !layered, [kSCNetworkInterfaceTypeEthernet, kSCNetworkInterfaceTypeIEEE80211].contains(kind as CFString),
              device.hasPrefix("en"), device.count > 2, device.dropFirst(2).allSatisfy({ $0.isASCII && $0.isNumber }),
              !classes.contains(where: { name in
                  ["ThunderboltIP", "USBDeviceNCM", "iPhone", "iPad", "Virtual", "VirtIO", "VMNet", "VMware", "Tether", "RNDIS"]
                      .contains(where: { name.localizedCaseInsensitiveContains($0) })
              }) else { return false }
        return classes.contains("IOPCIDevice") || classes.contains("IOUSBHostDevice")
    }

    static func hardware(_ device: String) -> [String] {
        var entry = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, device))
        guard entry != 0 else { return [] }
        defer { if entry != 0 { IOObjectRelease(entry) } }
        guard IOObjectConformsTo(entry, "IOEthernetInterface") != 0 else { return [] }
        var classes: [String] = []
        for _ in 0..<12 {
            guard let name = IOObjectCopyClass(entry)?.takeRetainedValue() as String? else { return [] }
            classes.append(name)
            for type in ["IOPCIDevice", "IOUSBHostDevice"] where IOObjectConformsTo(entry, type) != 0 {
                return classes + [type]
            }
            var parent = io_registry_entry_t()
            guard IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS else { break }
            IOObjectRelease(entry)
            entry = parent
        }
        return classes
    }

    private static var process: CFString { "HELLDIVERS 2 FX Launcher" as CFString }
    private static var automaticConfiguration: [String: String] {
        [kSCPropNetIPv6ConfigMethod as String: kSCValNetIPv6ConfigMethodAutomatic as String]
    }

    private static func current() throws -> Table {
        guard let preferences = SCPreferencesCreate(nil, process, nil) else { throw scIssue(.readFailed) }
        return try inventory(preferences).values
    }

    static func configuration(_ service: SCNetworkService, device: String, kind: String) throws -> Service {
        guard let protocols = SCNetworkServiceCopyProtocols(service) as? [SCNetworkProtocol] else {
            throw scIssue(.readFailed)
        }
        guard let ipv6 = protocols.first(where: { SCNetworkProtocolGetProtocolType($0) == kSCNetworkProtocolTypeIPv6 }) else {
            return try Service(device: device, kind: kind, enabled: false, settings: nil)
        }
        let enabled = SCNetworkProtocolGetEnabled(ipv6)
        let settings = SCNetworkProtocolGetConfiguration(ipv6) as? [String: Any] ?? [:]
        guard !enabled || settings[kSCPropNetIPv6ConfigMethod as String] is String else { throw Issue.readFailed }
        return try Service(device: device, kind: kind, enabled: enabled, settings: settings)
    }

    private static func inventory(_ preferences: SCPreferences) throws -> (values: Table, refs: [String: SCNetworkService]) {
        guard let location = SCNetworkSetCopyCurrent(preferences),
              let locationID = SCNetworkSetGetSetID(location) as String?,
              let list = SCNetworkSetCopyServices(location) as? [SCNetworkService] else { throw scIssue(.readFailed) }
        var values: Table = [:]
        var refs: [String: SCNetworkService] = [:]
        for service in list {
            guard let interface = SCNetworkServiceGetInterface(service),
                  let kind = SCNetworkInterfaceGetInterfaceType(interface) as String?,
                  let device = SCNetworkInterfaceGetBSDName(interface) as String?,
                  eligible(kind: kind, device: device, layered: SCNetworkInterfaceGetInterface(interface) != nil,
                           classes: hardware(device)),
                  let supported = SCNetworkInterfaceGetSupportedProtocolTypes(interface) as? [String],
                  supported.contains(kSCNetworkProtocolTypeIPv6 as String) else { continue }
            guard let serviceID = SCNetworkServiceGetServiceID(service) as String? else { throw Issue.readFailed }
            let id = locationID + "/" + serviceID
            values[id] = try configuration(service, device: device, kind: kind)
            refs[id] = service
        }
        return (values, refs)
    }

    private static func scIssue(_ fallback: Issue) -> Issue {
        switch Int(SCError()) {
        case kSCStatusAccessError: return .authorizationRequired
        case kSCStatusStale, kSCStatusPrefsBusy: return .changed
        default: return fallback
        }
    }

    static func stage(_ service: SCNetworkService, before: Service, target: Service) throws {
        let type = kSCNetworkProtocolTypeIPv6
        if before.configuration == nil, !SCNetworkServiceAddProtocolType(service, type) { throw scIssue(.applyFailed) }
        guard let ipv6 = SCNetworkServiceCopyProtocol(service, type) else { throw scIssue(.applyFailed) }
        // Disable/restore only changes the protocol enable bit. Never write arbitrary saved data.
        if before.configuration != target.configuration,
           !SCNetworkProtocolSetConfiguration(ipv6, automaticConfiguration as CFDictionary) { throw scIssue(.applyFailed) }
        guard SCNetworkProtocolSetEnabled(ipv6, target.enabled) else { throw scIssue(.applyFailed) }
        guard try configuration(service, device: before.device, kind: before.kind) == target else { throw Issue.verifyFailed }
    }

    private static func commit(before: Table, changes: Table, prepare: () throws -> Void) throws {
        // Preauthorize the network preferences right used by Apple's SCPreferences helper.
        // A cancelled native prompt is observable here before that helper maps it to access denied.
        guard !Task.isCancelled else { throw Issue.cancelled }
        var auth: AuthorizationRef?
        let status = "system.services.systemconfiguration.network".withCString { name in
            var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
            return withUnsafeMutablePointer(to: &item) { pointer in
                var rights = AuthorizationRights(count: 1, items: pointer)
                return AuthorizationCreate(&rights, nil, [.interactionAllowed, .extendRights, .preAuthorize], &auth)
            }
        }
        guard status != errAuthorizationCanceled else { throw Issue.cancelled }
        guard status == errAuthorizationSuccess, let auth else { throw Issue.authorizationRequired }
        defer { AuthorizationFree(auth, []) }
        guard let preferences = SCPreferencesCreateWithAuthorization(nil, process, nil, auth),
              SCPreferencesLock(preferences, false) else { throw scIssue(.applyFailed) }
        defer { SCPreferencesUnlock(preferences) }
        let live = try inventory(preferences)
        guard live.values == before else { throw Issue.changed }
        for (id, target) in changes {
            guard let service = live.refs[id], let previous = before[id] else { throw Issue.changed }
            try stage(service, before: previous, target: target)
        }
        guard !Task.isCancelled else { throw Issue.cancelled }
        try prepare()
        guard SCPreferencesCommitChanges(preferences), SCPreferencesApplyChanges(preferences) else {
            throw scIssue(.applyFailed)
        }
    }
}

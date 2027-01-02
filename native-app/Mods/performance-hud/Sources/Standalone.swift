#if HUD_STANDALONE
import AppKit
import Darwin
import Security

/// Observe a new game from a visible, signed FX window. This entry point
/// accepts no PID, image, log path, historical offset or graphics claims.
enum Standalone {
    static func startPoint(_ url: URL) -> LogBinding? {
        var st = stat()
        guard let url = ManagedPath.url(url), lstat(url.path, &st) == 0,
              st.st_uid == getuid(), st.st_mode & S_IFMT == S_IFREG,
              st.st_size >= 0, st.st_nlink == 1 else { return nil }
        return LogBinding("\(st.st_dev):\(st.st_ino):\(st.st_size)")
    }

    static func validPublisher(_ pid: pid_t) -> Bool {
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        let rule = #"anchor apple generic and identifier "es.fxgam.steamac" and certificate leaf[subject.OU] = "V25VKGTW55""#
        var code: SecCode?
        var requirement: SecRequirement?
        return SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess
            && SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess
            && code.map { SecCodeCheckValidity($0, [], requirement) == errSecSuccess } == true
            && requirement != nil
    }

    @MainActor static func observe() -> FXWindow? {
        guard ProcessInfo.processInfo.environment["HD2FX_NATIVE_TEST_ROOT"] == nil,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                as? [[String: Any]] else { return nil }
        let owners = Set(rows.compactMap { row -> pid_t? in
            guard row[kCGWindowLayer as String] as? Int == 0,
                  let raw = row[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: raw as CFDictionary),
                  bounds.width >= 560, bounds.height >= 330 else { return nil }
            return row[kCGWindowOwnerPID as String] as? pid_t
        })
        let workers = owners.compactMap { NSRunningApplication(processIdentifier: $0) }
            .filter { $0.bundleIdentifier == "es.fxgam.steamac" }
        guard workers.count == 1, let worker = workers.first, !worker.isTerminated,
              let exe = worker.executableURL, let bundle = worker.bundleURL,
              ManagedPath.url(exe)?.path == bundle.appendingPathComponent("Contents/MacOS/steamac-vm").path,
              Bundle(url: bundle)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == "1.15.1",
              validPublisher(worker.processIdentifier),
              let log = ManagedPath.url(Session.expectedLog), let binding = startPoint(log),
              !worker.isTerminated else { return nil }
        return FXWindow(observing: worker, window: 0, log: log, binding: binding)
    }
}
#endif

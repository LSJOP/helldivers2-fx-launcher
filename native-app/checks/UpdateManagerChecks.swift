import Foundation

@main struct UpdateManagerChecks {
    @MainActor static func main() async throws {
        var passed = 0
        func check(_ value: Bool, _ message: String) throws {
            guard value else { throw NSError(domain: message,code:1) }
            passed += 1; print("PASS " + message)
        }
        let name = "com.lsjop.update-fixture." + UUID().uuidString
        let preferences = UserDefaults(suiteName:name)!
        defer { preferences.removePersistentDomain(forName:name) }
        let manager = AppUpdateManager(preferences:preferences)
        try check(manager.canCheck && !manager.isConfigured && manager.status == .unconfigured,"manual check available while unsigned install is blocked")
        manager.setAutomaticChecks(true)
        try check(!manager.automaticChecks,"unconfigured automatic checks remain disabled")
        manager.selectChannel("preview")
        try check(manager.channel == "stable","preview remains closed without verified publishing setup")
        try check(manager.service.publicKey == nil, "empty public key remains unconfigured, never a signature failure")
        try check(!manager.canInstall && !manager.canDownload,"unsigned test bundle cannot install or download an unverified candidate")
        try check(!manager.canStartInstall && !manager.canCancelOperation, "one-click install and cancellation stay unavailable without a verified candidate or active operation")
        let valid: [String:Any] = ["HD2UpdateServiceEnabled":"YES","SUFeedURL":"https://lsjop.github.io/helldivers2-fx-launcher/updates/stable/appcast.xml","SUPublicEDKey":Data(repeating:1,count:32).base64EncodedString()]
        try check(UpdateConfiguration(info:valid).isValid,"official HTTPS feed and correctly sized public key accepted")
        try check(UpdateConfiguration(info: valid.merging(["SUFeedURL": "https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest/download/appcast.xml"]) { _, value in value }).isValid,
                  "official stable GitHub Release appcast accepted")
        let github = "https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest/download/appcast.xml"
        let githubConfig = UpdateConfiguration(info: valid.merging(["SUFeedURL": github]) { _, value in value })
        try check(githubConfig.resolvedFeed(channel: "stable")?.absoluteString == github, "delegate retains configured GitHub feed")
        try check(githubConfig.resolvedFeed(channel: "preview") == nil, "unconfigured preview fails closed")
        for feed in ["http://lsjop.github.io/helldivers2-fx-launcher/updates/stable/appcast.xml","https://evil.example/appcast.xml","https://lsjop.github.io/helldivers2-fx-launcher/updates/stable/appcast.xml?override=1"] {
            try check(!UpdateConfiguration(info:valid.merging(["SUFeedURL":feed]) { _,new in new }).isValid,"unsafe feed rejected")
        }
        let betaInfo: [String: Any] = [
            "CFBundleIdentifier": NativeReleaseService.bundleID + ".beta",
            "HD2UpdateChannel": "beta",
            "CFBundleShortVersionString": "1.6.0",
            "HD2BetaReleaseVersion": "1.6.0-beta.2"
        ]
        let beta = AppUpdateManager(preferences: preferences, info: valid.merging(betaInfo) { _, new in new },
                                    lookupBeta: {
            LauncherManualRelease(tag: "v1.6.0-beta.10",
                                  notes: URL(string: "https://github.com/notes")!,
                                  download: URL(string: "https://github.com/manual.dmg")!)
        })
        try check(beta.channel == "beta" && beta.automaticChecks && beta.isConfigured && !beta.configuration.isValid,
                  "Beta defaults to automatic discovery without enabling signed installation")
        beta.selectChannel("stable")
        try check(beta.channel == "beta", "Beta cannot switch into Stable")
        beta.checkForUpdates()
        for _ in 0..<100 where beta.canCancelOperation {
            try await Task.sleep(for: .milliseconds(10))
        }
        try check(beta.status == .available && beta.betaRelease?.tag == "v1.6.0-beta.10",
                  "Beta discovers newer prereleases by numeric suffix")
        try check(!beta.canDownload && !beta.canStartInstall && !beta.canInstall && beta.candidate == nil,
                  "Manual metadata cannot enter the signed download or install path")
        try check(preferences.object(forKey: "NativeBetaUpdateLastCheck") != nil &&
                  preferences.object(forKey: "NativeStableUpdateLastCheck") == nil,
                  "Beta and Stable check history are separate")
        beta.setAutomaticChecks(false)
        let reopened = AppUpdateManager(preferences: preferences, info: betaInfo)
        try check(!reopened.automaticChecks, "an explicit Beta opt-out survives restart")
        var deferredAttempts = 0
        let throttled = AppUpdateManager(preferences: preferences, info: betaInfo, lookupBeta: {
            deferredAttempts += 1
            if deferredAttempts == 1 {
                let response = HTTPURLResponse(url: NativeReleaseService.api, statusCode: 429,
                                               httpVersion: "HTTP/2", headerFields: ["Retry-After": "1"])!
                throw BetaUpdateHTTPFailure(response: response)
            }
            return nil
        })
        throttled.checkForUpdates()
        for _ in 0..<100 where throttled.canCancelOperation { try await Task.sleep(for: .milliseconds(5)) }
        try check(throttled.status == .rateLimited && !throttled.canRequestUpdateCheck &&
                  throttled.estimatedCheckRetryAt == throttled.checkCooldownUntil &&
                  throttled.checkCooldownUntil != nil, "confirmed throttling shows a reliable retry date and disables repeat checks")
        throttled.checkForUpdates()
        try check(deferredAttempts == 1 && !throttled.canCancelOperation, "manual entry makes no request during cooldown")
        for _ in 0..<150 where !throttled.canRequestUpdateCheck { try await Task.sleep(for: .milliseconds(12)) }
        try check(throttled.canRequestUpdateCheck && throttled.status == .ready &&
                  throttled.estimatedCheckRetryAt == nil, "single deadline wake clears throttling and restores Check")
        throttled.checkForUpdates()
        for _ in 0..<100 where throttled.canCancelOperation { try await Task.sleep(for: .milliseconds(5)) }
        try check(deferredAttempts == 2 && throttled.status == .noReleases &&
                  throttled.errorCode == nil, "retry after cooldown reaches the original Beta discovery path")
        // A stopped updater should not wake itself, but cannot bypass a retry deadline on restart.
        let paused = AppUpdateManager(preferences: preferences, info: betaInfo, lookupBeta: {
            throw BetaUpdateHTTPFailure(response: HTTPURLResponse(url: NativeReleaseService.api, statusCode: 429,
                httpVersion: "HTTP/2", headerFields: ["Retry-After": "1"])!)
        })
        paused.checkForUpdates()
        for _ in 0..<100 where paused.canCancelOperation { try await Task.sleep(for: .milliseconds(5)) }
        let deadline = paused.checkCooldownUntil
        paused.stop()
        try check(deadline != nil && paused.checkCooldownUntil == deadline && !paused.canRequestUpdateCheck,
                  "shutdown keeps the Beta rate limit intact")
        paused.start()
        defer { paused.stop() }
        for _ in 0..<150 where !paused.canRequestUpdateCheck { try await Task.sleep(for: .milliseconds(12)) }
        try check(paused.canRequestUpdateCheck && paused.status == .ready, "restart observes the original retry deadline")
        let refused = AppUpdateManager(preferences: preferences, info: betaInfo, lookupBeta: {
            let response = HTTPURLResponse(url: NativeReleaseService.api, statusCode: 403,
                                           httpVersion: "HTTP/2", headerFields: nil)!
            throw BetaUpdateHTTPFailure(response: response)
        })
        refused.checkForUpdates()
        for _ in 0..<100 where refused.canCancelOperation { try await Task.sleep(for: .milliseconds(5)) }
        try check(refused.status == .network && refused.estimatedCheckRetryAt == nil && !refused.canRequestUpdateCheck,
                  "ordinary HTTP 403 keeps generic copy, suppressing repeated requests without inventing a reset")
        let signedBetaInfo = betaInfo.merging([
            "HD2UpdateServiceEnabled": "YES", "HD2UpdateDistributionReady": "YES",
            "HD2PreviewServiceReady": "NO", "SUPublicEDKey": Data(repeating: 2, count: 32).base64EncodedString()
        ]) { _, new in new }
        let signedBetaConfig = UpdateConfiguration(info: signedBetaInfo)
        try check(signedBetaConfig.betaSigningReady && !signedBetaConfig.isValid && signedBetaConfig.resolvedFeed(channel: "stable") == nil,
                  "signed Beta uses only its separate manifest route")
        let reusedStableKey = signedBetaInfo.merging(["SUPublicEDKey": "JS/1dpmKP98EkSUxJU5BTnBpiMiQWgRVGdpx9anV9GI="]) { _, new in new }
        try check(!UpdateConfiguration(info: reusedStableKey).betaSigningReady, "Stable trust root rejected in Beta")
        let mismatched = betaInfo.merging(["CFBundleIdentifier": NativeReleaseService.bundleID]) { _, new in new }
        try check(UpdateConfiguration(info: mismatched).betaVersion == nil, "Stable identity cannot request Beta")
        try check(!UpdateConfiguration.trustedDistribution(),"standalone test executable is not the signed launcher bundle")
        let last = Date(timeIntervalSince1970: 123_456)
        try check(AppUpdateManager.delay(untilNextCheck: nil, interval: .six, now: last) == 0, "missing last check is due")
        for interval in UpdateCheckInterval.allCases {
            let due = last.addingTimeInterval(interval.seconds)
            try check(AppUpdateManager.delay(untilNextCheck: last, interval: interval, now: due.addingTimeInterval(-1)) == 1,
                      "checks use the configured schedule")
            try check(AppUpdateManager.delay(untilNextCheck: last, interval: interval, now: due) == 0, "wake after the deadline is due")
        }
        let snooze = UpdateReminderPreference(version: "1.2.0", remindAfter: last.addingTimeInterval(6 * 3600))
        try check(!snooze.allows("1.2.0", now: last) && snooze.allows("1.2.0", now: last.addingTimeInterval(6 * 3600))
                  && snooze.allows("1.3.0", now: last), "six-hour snooze and next-version reminder")
        let skip = UpdateReminderPreference(version: "1.2.0", remindAfter: nil)
        let restored = try JSONDecoder().decode(UpdateReminderPreference.self, from: JSONEncoder().encode(skip))
        try check(!restored.allows("1.2.0", now: last) && restored.allows("1.3.0", now: last),
                  "skip survives persistence and applies to one version")
        let notes = "## English\nEnglish notes\n## 简体中文\n中文说明"
        try check(NativeUpdateCandidate.localizedNotes(notes, language: "zh-CN") == "中文说明"
                  && NativeUpdateCandidate.localizedNotes(notes, language: "de") == "English notes",
                  "notes match the current language, with English fallback")
        print("\(passed) update manager checks PASS")
    }
}

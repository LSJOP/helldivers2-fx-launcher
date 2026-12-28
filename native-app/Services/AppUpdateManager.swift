import AppKit
import Combine
import Security
import OSLog

enum UpdateString: String {
    case section, currentVersion, automaticChecks, checkNow, unconfigured, ready, checking
    case available, finished, failed, scope, languageRestart, automaticOff, automaticOn
    case build, channel, stable, preview, lastCheck, never, noReleases, upToDate, releaseNotes
    case downloadOnly, downloadInstall, downloading, downloaded, verifying, installing, restarting, retryUpdate, cancelled, cancel
    case trustBlocked, previewBlocked, network, rateLimited, malformed, missingAsset, incompatible, signature, integrity, diskSpace, permission, download, installFailed, remindLater, details
    var key: String {
        switch self {
        case .section: return "ui.312"
        case .currentVersion: return "ui.085"
        case .automaticChecks: return "ui.031"
        case .checkNow: return "ui.051"
        case .unconfigured: return "ui.372"
        case .ready: return "ui.373"
        case .checking: return "ui.056"
        case .available: return "ui.015"
        case .finished: return "ui.369"
        case .failed: return "ui.370"
        case .scope: return "ui.374"
        case .languageRestart: return "ui.171"
        case .automaticOff: return "ui.029"
        case .automaticOn: return "ui.030"
        case .build: return "ui.integrated.046"
        case .channel: return "ui.integrated.047"
        case .stable: return "ui.314"
        case .preview: return "ui.232"
        case .lastCheck: return "ui.integrated.048"
        case .never: return "ui.208"
        case .noReleases: return "ui.integrated.049"
        case .upToDate: return "ui.integrated.050"
        case .releaseNotes: return "ui.integrated.051"
        case .downloadOnly: return "ui.integrated.052"
        case .downloadInstall: return "ui.integrated.053"
        case .downloading: return "ui.integrated.054"
        case .downloaded: return "ui.integrated.055"
        case .verifying: return "ui.update.verifying"
        case .restarting: return "ui.update.restarting"
        case .retryUpdate: return "ui.update.retry"
        case .installing: return "ui.integrated.056"
        case .cancelled: return "ui.integrated.057"
        case .cancel: return "ui.037"
        case .trustBlocked: return "ui.integrated.058"
        case .previewBlocked: return "ui.integrated.059"
        case .network: return "ui.integrated.060"
        case .rateLimited: return "ui.update.rateLimited"
        case .malformed: return "ui.integrated.061"
        case .missingAsset: return "ui.integrated.062"
        case .incompatible: return "ui.integrated.063"
        case .signature: return "ui.integrated.064"
        case .integrity: return "ui.integrated.065"
        case .diskSpace: return "ui.integrated.066"
        case .permission: return "ui.update.permission"
        case .details: return "ui.update.details"
        case .download: return "ui.integrated.067"
        case .installFailed: return "ui.integrated.068"
        case .remindLater: return "ui.integrated.069"
        }
    }
    var english: String { NativeStrings.text(key, language: "en") }
    func text(_ language: String) -> String { NativeStrings.text(key, language: language) }
}

struct UpdateConfiguration {
    let enabled: Bool
    let feed: URL?
    let publicKey: String
    let previewEnabled: Bool
    let distributionReady: Bool
    let betaVersion: String?
    let betaSigningReady: Bool
    init(info: [String: Any]) {
        let betaID = NativeReleaseService.betaBundleID
        let betaChannel = info["HD2UpdateChannel"] as? String == "beta"
        let betaIdentity = info["CFBundleIdentifier"] as? String == betaID
        enabled = !betaChannel && !betaIdentity && info["HD2UpdateServiceEnabled"] as? String == "YES"
        if betaChannel, betaIdentity, let numeric = info["CFBundleShortVersionString"] as? String,
           let beta = info["HD2BetaReleaseVersion"] as? String, beta.hasPrefix(numeric + "-beta."),
           NativeReleaseService.isBetaVersion(beta) {
            betaVersion = beta
        } else {
            betaVersion = nil
        }
        feed = (info["SUFeedURL"] as? String).flatMap(URL.init(string:))
        publicKey = info["SUPublicEDKey"] as? String ?? ""
        previewEnabled = info["HD2PreviewServiceReady"] as? String == "YES"
        distributionReady = info["HD2UpdateDistributionReady"] as? String == "YES"
        betaSigningReady = betaVersion != nil && distributionReady
            && info["HD2PreviewServiceReady"] as? String == "NO"
            && info["HD2UpdateServiceEnabled"] as? String == "YES"
            && (info["SUFeedURL"] as? String ?? "").isEmpty
            && NativeReleaseService.validBetaPublicKey(publicKey)
    }
    var isValid: Bool {
        if Bundle.main.bundleIdentifier == NativeReleaseService.testBundleID {
            return enabled && previewEnabled && Data(base64Encoded: publicKey)?.count == 32
        }
        guard enabled, let feed, feed.scheme == "https", feed.user == nil, feed.password == nil, feed.port == nil,
              (feed == NativeReleaseService.api || (feed.host == "lsjop.github.io" && feed.path == "/helldivers2-fx-launcher/updates/stable/appcast.xml") ||
               (feed.host == "github.com" && feed.path == "/LSJOP/helldivers2-fx-launcher/releases/latest/download/appcast.xml")),
              (feed == NativeReleaseService.api || feed.query == nil), feed.fragment == nil, Data(base64Encoded: publicKey)?.count == 32 else { return false }
        return true
    }
    func resolvedFeed(channel: String) -> URL? {
        guard isValid else { return nil }
        if channel == "preview" {
            guard previewEnabled else { return nil }
            return URL(string: "https://lsjop.github.io/helldivers2-fx-launcher/updates/preview/appcast.xml")
        }
        return feed
    }
    static func trustedDistribution() -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess, let code else { return false }
        var requirement: SecRequirement?
        guard let identifier = Bundle.main.bundleIdentifier,
              [NativeReleaseService.bundleID, NativeReleaseService.testBundleID, NativeReleaseService.betaBundleID].contains(identifier) else { return false }
        let rule = "identifier \"\(identifier)\""
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckNestedCode), requirement) == errSecSuccess else { return false }
        // Ed25519 verifies publisher authority. This gate checks local code structure.
        // Stable ad hoc builds are supported without a Developer ID requirement.
        return true
    }
}

enum UpdateCheckInterval: Int, CaseIterable {
    case six = 6, twelve = 12, daily = 24

    var titleKey: String {
        switch self {
        case .six: return "ui.update.frequency.6"
        case .twelve: return "ui.update.frequency.12"
        case .daily: return "ui.update.frequency.24"
        }
    }
    var seconds: TimeInterval { TimeInterval(rawValue * 3600) }
}

struct UpdateReminderPreference: Codable {
    let version: String
    let remindAfter: Date?

    func allows(_ version: String, now: Date) -> Bool {
        self.version != version || remindAfter.map { $0 <= now } == true
    }
}

// Updates only the current Launcher. No Python/Core/FX or Guest update calls.
/// Keep progress and remaining bytes from the same transfer sample.
struct UpdateDownloadProgress: Equatable, Sendable {
    let fraction: Double
    let remainingBytes: Int64

    init?(received: Int64, total: Int64, limit: Int64) {
        guard total > 0, received >= 0, total <= limit else { return nil }
        fraction = min(1, Double(received) / Double(total))
        remainingBytes = max(0, total - received)
    }
}

@MainActor final class AppUpdateManager: NSObject, ObservableObject {
    @Published private(set) var canCheck = true
    @Published private(set) var automaticChecks = false
    @Published private(set) var interval: UpdateCheckInterval = .six
    @Published private(set) var reminder: NativeUpdateCandidate?
    @Published private(set) var awaitingReminder = false
    @Published private(set) var status: UpdateString = .unconfigured
    @Published private(set) var errorCode: String?
    @Published private(set) var lastCheck: Date?
    @Published private(set) var checkCooldownUntil: Date?
    @Published private(set) var estimatedCheckRetryAt: Date?
    var canRequestUpdateCheck: Bool { canCheck && checkCooldownUntil == nil }
    private var checkCooldownTask: Task<Void, Never>?
    @Published private(set) var candidate: NativeUpdateCandidate?
    @Published private(set) var betaRelease: LauncherManualRelease?
    @Published private(set) var cachedArchive: URL?
    @Published private var transfer: UpdateDownloadProgress?
    private var downloadID: UUID?
    var downloadProgress: Double? { transfer?.fraction }
    var remainingDownloadBytes: Int64? { transfer?.remainingBytes }
    @Published private(set) var channel = "stable"
    let configuration: UpdateConfiguration
    private let lookupBeta: () async throws -> LauncherManualRelease?
    private var operation: Task<Void, Never>?
    private var distributionCheck: Task<Void, Never>?
    @Published private var verifiedLocalDistribution = false
    var canCancelOperation: Bool { operation != nil }
    private var automaticTask: Task<Void, Never>?
    private var reminderTimer: Task<Void, Never>?
    private var reminderCandidate: NativeUpdateCandidate?
    private var reminderPreference: UpdateReminderPreference?
    private var lastStableCheck: Date?
    private var wakeObserver: NSObjectProtocol?
    private var automaticOperation = false
    private var running = false
    private var gameplayActive = false
    @Published private var installationScopeUnverified = false
    private var maintenanceResumedAt: Date?
    private var reminderBlocked = true
    private var reminderIsPresentable: Bool {
        automaticChecks && !reminderBlocked && !CoreWorkerStatus.isActive && canCheck
    }
    private let preferences: UserDefaults
    var isConfigured: Bool { configuration.betaVersion != nil || verifiedLocalDistribution }
    var canDownload: Bool {
        (channel != "beta" || verifiedLocalDistribution) && !gameplayActive && !installationScopeUnverified && candidate?.signatureVerified == true && cachedArchive == nil && canCheck
    }
    var canInstall: Bool {
        guard (channel != "beta" || verifiedLocalDistribution), !gameplayActive, !installationScopeUnverified, [2, 3].contains(candidate?.manifest.schema ?? 0), let cachedArchive,
              FileManager.default.fileExists(atPath: cachedArchive.path),
              isConfigured, canCheck, !CoreWorkerStatus.isActive else { return false }
        return FileManager.default.isWritableFile(atPath: Bundle.main.bundleURL.deletingLastPathComponent().path)
    }
    var canStartInstall: Bool {
        guard (channel != "beta" || verifiedLocalDistribution), !gameplayActive, !installationScopeUnverified, candidate?.signatureVerified == true, [2, 3].contains(candidate?.manifest.schema ?? 0),
              isConfigured, canCheck, operation == nil, !CoreWorkerStatus.isActive else { return false }
        return FileManager.default.isWritableFile(atPath: Bundle.main.bundleURL.deletingLastPathComponent().path)
    }
    var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }
    var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?" }
    var service: NativeReleaseService {
        let key = Data(base64Encoded: configuration.publicKey).flatMap { $0.count == 32 ? $0 : nil }
        #if DEBUG
        if Bundle.main.bundleIdentifier == NativeReleaseService.testBundleID,
           let port = Bundle.main.object(forInfoDictionaryKey: "HD2UpdateFixturePort") as? Int,
           (1024...65535).contains(port) {
            return NativeReleaseService(transport: LoopbackUpdateFixture(port: port), publicKey: key)
        }
        #endif
        return NativeReleaseService(transport: NativeUpdateHTTP(beta: channel == "beta"), publicKey: key)
    }
    override convenience init() { self.init(preferences: .standard) }
    init(preferences: UserDefaults, info: [String: Any] = Bundle.main.infoDictionary ?? [:],
         lookupBeta: @escaping () async throws -> LauncherManualRelease? = { try await LauncherManualRelease.latest(beta: true, transport: NativeUpdateHTTP(beta: true)) }) {
        self.preferences = preferences
        self.configuration = UpdateConfiguration(info: info)
        self.lookupBeta = lookupBeta
        super.init()
        if Bundle.main.bundleIdentifier == NativeReleaseService.testBundleID { channel = NativeReleaseService.testChannel }
        if configuration.betaVersion != nil {
            channel = "beta"
            status = .ready
            automaticChecks = preferences.object(forKey: "NativeAutomaticUpdateChecks") as? Bool ?? true
        }
        lastCheck = preferences.object(forKey: channel == "beta" ? "NativeBetaUpdateLastCheck" : "NativeUpdateLastCheck") as? Date
        interval = UpdateCheckInterval(rawValue: preferences.integer(forKey: "NativeUpdateCheckHours")) ?? .six
        lastStableCheck = preferences.object(forKey: "NativeStableUpdateLastCheck") as? Date ?? lastCheck
        if let data = preferences.data(forKey: "NativeUpdateReminder") {
            reminderPreference = try? JSONDecoder().decode(UpdateReminderPreference.self, from: data)
        }
    }

    func start() {
        guard !gameplayActive, !running, distributionCheck == nil else { return }
        if checkCooldownUntil != nil { refreshCheckCooldown() }
        // Public prerelease discovery remains available when independent signing is not provisioned.
        let beta = configuration.betaVersion != nil
        if beta && !configuration.betaSigningReady {
            startAutomaticChecks()
            return
        }
        guard beta || (configuration.isValid && configuration.distributionReady) else { return }
        distributionCheck = Task { [weak self] in
            let verifier = Task.detached(priority: .utility) { UpdateConfiguration.trustedDistribution() }
            let trusted = await verifier.value
            guard let self, !Task.isCancelled else { return }
            self.distributionCheck = nil
            guard trusted else {
                if beta { self.startAutomaticChecks() }
                return
            }
            self.verifiedLocalDistribution = true
            if self.status == .unconfigured { self.status = .ready }
            self.automaticChecks = self.preferences.object(forKey: "NativeAutomaticUpdateChecks") as? Bool ?? true
            guard self.channel != NativeReleaseService.testChannel else { return }
            self.startAutomaticChecks()
        }
    }

    private func startAutomaticChecks() {
        running = true
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshCheckCooldown()
                self?.scheduleCheck()
                self?.refreshReminder()
            }
        }
        let last = channel == "beta" ? lastCheck : lastStableCheck
        scheduleCheck(firstLaunchDelay: last == nil ? 5 : 0)
    }

    func stop() {
        running = false
        checkCooldownTask?.cancel()
        checkCooldownTask = nil
        distributionCheck?.cancel()
        distributionCheck = nil
        verifiedLocalDistribution = false
        automaticTask?.cancel()
        automaticTask = nil
        reminderTimer?.cancel()
        reminderTimer = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        operation?.cancel()
    }

    // Mirror meaningful updater transitions in the existing bounded session log.
    // Never include asset URLs, paths, raw errors, or trust material.
    var onSessionLog: ((SessionLogSeverity, String) -> Void)?

    func checkForUpdates() {
        check(automatic: false)
    }

    private func check(automatic: Bool) {
        if let cooldown = checkCooldownUntil, cooldown <= Date() { refreshCheckCooldown() }
        guard !gameplayActive, canRequestUpdateCheck, operation == nil else { return }
        let requestedChannel = channel == "beta" ? "beta" : automatic ? "stable" : channel
        onSessionLog?(.info, "Update check started (" + requestedChannel + ")")
        if !automatic {
            errorCode = nil
            status = .checking
        }
        lastCheck = Date()
        preferences.set(lastCheck, forKey: requestedChannel == "beta" ? "NativeBetaUpdateLastCheck" : "NativeUpdateLastCheck")
        if requestedChannel == "stable" {
            lastStableCheck = lastCheck
            preferences.set(lastCheck, forKey: "NativeStableUpdateLastCheck")
        }
        canCheck = false
        automaticOperation = automatic
        operation = Task { [weak self] in
            guard let self else { return }
            defer {
                self.operation = nil
                self.automaticOperation = false
                self.canCheck = true
                self.refreshReminder()
                self.scheduleCheck()
            }
            do {
                if requestedChannel == "beta", let installed = self.configuration.betaVersion {
                    if self.verifiedLocalDistribution {
                        let os = ProcessInfo.processInfo.operatingSystemVersion
                        do {
                            let result = try await self.service.check(version: installed, build: Int(self.build) ?? 0,
                                channel: "beta", osVersion: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
                                architecture: "arm64")
                            try Task.checkCancellation()
                            if case .available(var found) = result {
                                found.estimatedDownloadBytes = await self.estimateBytes(for: found)
                                try Task.checkCancellation()
                                self.betaRelease = nil
                                self.reminderCandidate = found
                                self.selectCandidate(found)
                                self.onSessionLog?(.success, "Signed Beta update manifest verified")
                                return
                            }
                        } catch {
                            // A manual link is not an in-app trust decision. A failed signature
                            // never exposes an install action or keeps an old candidate armed.
                            try Task.checkCancellation()
                            self.candidate = nil
                            self.cachedArchive = nil
                            self.reminderCandidate = nil
                            self.betaRelease = nil
                            // An index failure cannot be repaired by requesting the
                            // same index again (especially after rate limiting).
                            if let response = error as? BetaUpdateHTTPFailure, response.endpoint == .releaseIndex {
                                throw error
                            }
                            if error is URLError || (error as? NativeUpdateFailure) == .network { throw error }
                            self.onSessionLog?(.warning, "Signed Beta update unavailable; checking manual release metadata")
                            Logger(subsystem: NativeReleaseService.betaBundleID, category: "updates")
                                .notice("Signed Beta update is unavailable; checking manual release metadata")
                        }
                        self.candidate = nil
                        self.cachedArchive = nil
                        self.reminderCandidate = nil
                    }
                    let release = try await self.lookupBeta()
                    try Task.checkCancellation()
                    if let release, try release.isNewer(than: installed) {
                        self.betaRelease = release
                        self.status = .available
                    } else {
                        self.betaRelease = nil
                        self.status = release == nil ? .noReleases : .upToDate
                    }
                    return
                }
                let os = ProcessInfo.processInfo.operatingSystemVersion
                #if arch(arm64)
                let architecture = "arm64"
                #else
                let architecture = "x86_64"
                #endif
                let result = try await self.service.check(version: self.version, build: Int(self.build) ?? 0,
                    channel: requestedChannel, osVersion: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
                    architecture: architecture)
                try Task.checkCancellation()
                let resolved: NativeReleaseResult
                if case .available(var found) = result {
                    found.estimatedDownloadBytes = await self.estimateBytes(for: found)
                    try Task.checkCancellation()
                    resolved = .available(found)
                } else {
                    resolved = result
                }
                if requestedChannel == "stable" {
                    if case .available(let found) = resolved { self.reminderCandidate = found }
                    else { self.reminderCandidate = nil }
                }
                if !automatic || self.channel == "stable" {
                    switch resolved {
                    case .noReleases: self.candidate = nil; self.cachedArchive = nil; self.status = .noReleases
                    case .upToDate: self.candidate = nil; self.cachedArchive = nil; self.status = .upToDate
                    case .available(let found): self.selectCandidate(found)
                    }
                }
            } catch {
                if requestedChannel == "beta" {
                    let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
                    self.onSessionLog?(cancelled ? .info : automatic ? .warning : .error,
                                       cancelled ? "Beta update check cancelled" : "Beta release discovery failed")
                    let httpFailure = error as? BetaUpdateHTTPFailure
                    if let response = httpFailure {
                        self.checkCooldownUntil = response.notBefore
                        self.estimatedCheckRetryAt = response.estimatedRetryAt
                        self.refreshCheckCooldown()
                        self.onSessionLog?(.warning, "Beta update transport: " + response.diagnostics)
                        if !automatic {
                            self.errorCode = "BETA_HTTP_\(response.status)_\(response.reason.uppercased())"
                        }
                    } else if let transport = error as? URLError, !cancelled {
                        self.onSessionLog?(.warning, "Beta update transport URL error code=\(transport.errorCode)")
                        if !automatic { self.errorCode = "BETA_URL_\(transport.errorCode)" }
                    }
                    if httpFailure?.isRateLimited == true {
                        self.status = .rateLimited
                    } else if !automatic {
                        self.status = cancelled ? .cancelled : .network
                    }
                } else if !automatic { self.record(error) }
                else if !Task.isCancelled { self.onSessionLog?(.warning, "Background update check unavailable") }
            }
        }
    }

    private func estimateBytes(for candidate: NativeUpdateCandidate) async -> Int64? {
        let service = self.service
        let installed = Bundle.main.bundleURL
        let task = Task.detached(priority: .utility) {
            await service.estimatedDownloadBytes(candidate, installed: installed)
        }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    private func selectCandidate(_ found: NativeUpdateCandidate) {
        if candidate?.manifestBytes != found.manifestBytes { cachedArchive = nil }
        candidate = found
        status = cachedArchive == nil ? .available : .downloaded
    }

    func selectChannel(_ channel: String) {
        guard self.channel != "beta", self.channel != NativeReleaseService.testChannel, operation == nil, canCheck, channel == "stable" || (channel == "preview" && isConfigured && configuration.previewEnabled) else { return }
        self.channel = channel; candidate = nil; cachedArchive = nil; status = isConfigured ? .ready : .unconfigured
    }

    func setAutomaticChecks(_ enabled: Bool) {
        guard isConfigured else { return }
        automaticChecks = enabled
        preferences.set(enabled, forKey: "NativeAutomaticUpdateChecks")
        if !enabled && automaticOperation { operation?.cancel() }
        scheduleCheck()
        refreshReminder()
    }

    func setInterval(_ interval: UpdateCheckInterval) {
        self.interval = interval
        preferences.set(interval.rawValue, forKey: "NativeUpdateCheckHours")
        scheduleCheck()
    }

    static func delay(untilNextCheck last: Date?, interval: UpdateCheckInterval, now: Date) -> TimeInterval {
        guard let last else { return 0 }
        return min(interval.seconds, max(0, last.addingTimeInterval(interval.seconds).timeIntervalSince(now)))
    }

    private func refreshCheckCooldown() {
        checkCooldownTask?.cancel()
        checkCooldownTask = nil
        guard let deadline = checkCooldownUntil else { return }
        let remaining = deadline.timeIntervalSinceNow
        guard remaining > 0 else {
            checkCooldownUntil = nil
            estimatedCheckRetryAt = nil
            if status == .rateLimited { status = .ready }
            return
        }
        // One wake at the retry deadline; no in-card polling or timer ticks.
        checkCooldownTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            self?.refreshCheckCooldown()
        }
    }

    private func scheduleCheck(firstLaunchDelay: TimeInterval = 0) {
        automaticTask?.cancel()
        automaticTask = nil
        guard running, automaticChecks, !gameplayActive else { return }
        let lastScheduled = [channel == "beta" ? lastCheck : lastStableCheck, maintenanceResumedAt].compactMap { $0 }.max()
        let delay = max(firstLaunchDelay, Self.delay(untilNextCheck: lastScheduled, interval: interval, now: Date()),
                        checkCooldownUntil?.timeIntervalSinceNow ?? 0)
        automaticTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self, self.running, self.automaticChecks else { return }
            if !self.canCheck || self.operation != nil {
                // Keep this due check pending while another updater action ends.
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                self.scheduleCheck()
                return
            }
            self.check(automatic: true)
        }
    }

    // A remembered selection alone is not active gameplay. Permit read-only
    // update discovery, but never install while a running Guest is unobserved.
    func setInstallationScopeUnverified(_ unverified: Bool) {
        if installationScopeUnverified != unverified { installationScopeUnverified = unverified }
    }

    func setGameplayActive(_ active: Bool) {
        guard gameplayActive != active else { return }
        gameplayActive = active
        if active {
            if automaticOperation { operation?.cancel() }
        } else {
            maintenanceResumedAt = Date()
            if !verifiedLocalDistribution { start() }
        }
        scheduleCheck()
    }

    func setReminderBlocked(_ blocked: Bool) {
        guard reminderBlocked != blocked else { return }
        reminderBlocked = blocked
        refreshReminder()
    }

    private func refreshReminder() {
        reminderTimer?.cancel()
        reminderTimer = nil
        guard automaticChecks, let candidate = reminderCandidate else {
            awaitingReminder = false
            reminder = nil
            return
        }
        let now = Date()
        let version = candidate.manifest.version
        if reminderPreference?.allows(version, now: now) == false {
            awaitingReminder = false
            reminder = nil
            if let date = reminderPreference?.remindAfter {
                reminderTimer = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(max(0, date.timeIntervalSince(now)))) } catch { return }
                    self?.refreshReminder()
                }
            }
            return
        }
        awaitingReminder = true
        if reminderIsPresentable {
            if reminder?.manifestBytes != candidate.manifestBytes { reminder = candidate }
        } else if reminder != nil {
            reminder = nil
        }
    }

    func deferReminder(skip: Bool) {
        guard let reminder else { return }
        let preference = UpdateReminderPreference(version: reminder.manifest.version,
            remindAfter: skip ? nil : Date().addingTimeInterval(UpdateCheckInterval.six.seconds))
        reminderPreference = preference
        preferences.set(try? JSONEncoder().encode(preference), forKey: "NativeUpdateReminder")
        refreshReminder()
    }

    func installFromReminder() {
        guard let reminder, reminderIsPresentable else { return }
        if channel != "stable" && channel != "beta" { selectChannel("stable") }
        selectCandidate(reminder)
        guard canStartInstall else { return }
        deferReminder(skip: false)
        downloadAndInstall()
    }

    func downloadVerifiedArchive(installAfterDownload: Bool = false) {
        guard canDownload, let candidate, operation == nil else { return }
        let id = UUID()
        let limit = candidate.manifest.length
        downloadID = id
        canCheck = false
        status = .checking
        errorCode = nil
        if transfer != nil { transfer = nil }
        onSessionLog?(.info, "Verified update preparation started")
        operation = Task { [weak self] in
            guard let self else { return }
            var readyToInstall = false
            do {
                let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent(NativeReleaseService.cachePath(Bundle.main.bundleIdentifier ?? ""), isDirectory: true)
                self.cachedArchive = try await self.service.prepareUpdate(candidate, installed: Bundle.main.bundleURL, to: base) { [weak self] received, total in
                    guard let sample = UpdateDownloadProgress(received: received, total: total, limit: limit) else { return }
                    Task { @MainActor [weak self] in
                        // A URLSession callback may outlive a cancelled download or its retry.
                        guard let self, self.downloadID == id, self.operation?.isCancelled == false,
                              [.checking, .downloading, .verifying].contains(self.status) else { return }
                        if self.status != .downloading { self.status = .downloading }
                        if self.transfer != sample { self.transfer = sample }
                    }
                } verifying: {
                    await MainActor.run {
                        guard self.downloadID == id, !Task.isCancelled,
                              [.checking, .downloading].contains(self.status) else { return }
                        self.status = .verifying
                    }
                }
                try Task.checkCancellation()
                self.status = .downloaded
                self.onSessionLog?(.success, "Update payload verified and staged")
                readyToInstall = installAfterDownload
            } catch { self.record(error) }
            self.downloadID = nil
            self.operation = nil
            self.canCheck = true
            if readyToInstall { self.handoffInstallation() }
            self.refreshReminder()
        }
    }
    func downloadAndInstall() {
        guard canStartInstall else { return }
        if let cachedArchive, FileManager.default.fileExists(atPath: cachedArchive.path) {
            handoffInstallation()
        } else {
            cachedArchive = nil
            downloadVerifiedArchive(installAfterDownload: true)
        }
    }
    private func handoffInstallation() {
        guard canInstall, let candidate, let cachedArchive else { return }
        guard UpdateConfiguration.trustedDistribution() else {
            verifiedLocalDistribution = false
            status = .unconfigured
            return
        }
        canCheck = false
        status = .installing
        onSessionLog?(.info, "Update installer handoff started")
        errorCode = nil
        do {
            let assembled = cachedArchive.hasDirectoryPath
            if !assembled { try service.verifyForInstallation(candidate, archive: cachedArchive) }
            let parent = cachedArchive.deletingLastPathComponent()
            let request = (assembled ? parent.deletingLastPathComponent() : parent).appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: request, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            do {
                try candidate.manifestBytes.write(to: request.appendingPathComponent("manifest.json"))
                try candidate.manifestSignature.write(to: request.appendingPathComponent("manifest.sig"))
                if assembled {
                    try FileManager.default.moveItem(at: cachedArchive, to: request.appendingPathComponent(ComponentUpdate.archiveRoot(channel: candidate.manifest.channel), isDirectory: true))
                    try? FileManager.default.removeItem(at: cachedArchive.deletingLastPathComponent())
                    self.cachedArchive = nil
                } else {
                    try FileManager.default.linkItem(at: cachedArchive, to: request.appendingPathComponent("archive.zip"))
                    try? FileManager.default.removeItem(at: cachedArchive)
                    self.cachedArchive = nil
                }
                let helper = Process()
                helper.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/HD2UpdateInstaller")
                helper.arguments = [request.path, String(ProcessInfo.processInfo.processIdentifier)]
                helper.terminationHandler = { [weak self] process in
                    try? FileManager.default.removeItem(at: request)
                    guard process.terminationStatus != 0 else { return }
                    Task { @MainActor [weak self] in
                        self?.status = .installFailed
                        self?.errorCode = "UPDATE_INSTALLER_FAILED"
                        self?.onSessionLog?(.error, "Update installer failed")
                        self?.canCheck = true
                    }
                }
                try helper.run()
                Task { @MainActor [weak self] in
                    while helper.isRunning {
                        if FileManager.default.fileExists(atPath: request.appendingPathComponent("prepared").path) {
                            guard !CoreWorkerStatus.isActive else {
                                self?.status = .installFailed
                                self?.errorCode = "UPDATE_WORKER_ACTIVE"
                                self?.onSessionLog?(.warning, "Update blocked by an active Core operation")
                                return
                            }
                            self?.status = .restarting
                            self?.onSessionLog?(.info, "Update helper prepared; restarting requested")
                            NSApp.terminate(nil)
                            return
                        }
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    self?.canCheck = true
                }
            } catch {
                try? FileManager.default.removeItem(at: request)
                throw error
            }
        } catch {
            if let failure = error as? NativeUpdateFailure, failure == .integrity || failure == .signature {
                try? FileManager.default.removeItem(at: cachedArchive)
                self.cachedArchive = nil
            }
            record(error)
            if !(error is NativeUpdateFailure) { status = .installFailed }
            canCheck = true
        }
    }
    func cancel() { operation?.cancel() }
    private func record(_ error: Error) {
        if error is CancellationError || (error as? URLError)?.code == .cancelled {
            status = .cancelled
            onSessionLog?(.info, "Update operation cancelled")
            return
        }
        let underlying = error as NSError
        if error is UpdateArchivePathError {
            status = .integrity
            errorCode = "ZIP_PATH_POLICY_\(String(describing: error))"
        } else if let failure = error as? NativeUpdateFailure {
            status = UpdateString(rawValue: failure.rawValue) ?? .failed
            errorCode = failure.rawValue
        } else if error is URLError {
            status = .network
            errorCode = "URL_\(underlying.code)"
        } else if (underlying.domain == NSPOSIXErrorDomain && [Int(EACCES), Int(EPERM)].contains(underlying.code))
                    || (underlying.domain == NSCocoaErrorDomain && underlying.code == NSFileWriteNoPermissionError) {
            status = .permission
            errorCode = "PERMISSION_\(underlying.code)"
        } else if underlying.domain == NSPOSIXErrorDomain && underlying.code == Int(ENOSPC) {
            status = .diskSpace
            errorCode = "DISK_SPACE_\(underlying.code)"
        } else {
            status = .download
            errorCode = "ERROR_\(underlying.domain)_\(underlying.code)"
        }
        onSessionLog?(.error, "Update operation failed (" + status.rawValue + ")")
        Logger(subsystem: "com.lsjop.helldivers2fx.native.phase1", category: "updates")
            .error("Update failure: \(self.errorCode ?? "unknown", privacy: .public)")
    }
}

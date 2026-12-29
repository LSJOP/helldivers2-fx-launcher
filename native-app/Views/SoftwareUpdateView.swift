import AppKit
import SwiftUI

struct SoftwareUpdateView: View {
    @ObservedObject var manager: AppUpdateManager
    let language: String
    let protonFXVersion: String
    let protonFXStatus: String?
    let checkProtonFX: () -> Void
    private func text(_ key: UpdateString) -> String { key.text(language) }
    private var checkDisabledReason: String? {
        guard !manager.canRequestUpdateCheck else { return nil }
        guard manager.checkCooldownUntil != nil else { return text(.checking) }
        return text(manager.status == .rateLimited ? .rateLimited : .network)
    }
    private var installTitle: String {
        switch manager.status {
        case .downloading:
            guard let progress = manager.downloadProgress else { return text(.downloading) }
            return text(.downloading) + " " + progress.formatted(.percent.precision(.fractionLength(0)))
        case .verifying: return text(.verifying)
        case .installing: return text(.installing)
        case .restarting: return text(.restarting)
        case .available, .downloaded: return text(.downloadInstall)
        default: return text(.retryUpdate)
        }
    }
    var body: some View {
        TacticalPanel(number: "3", title: text(.section), symbol: "arrow.down.circle") {
            let installed = LauncherDistribution.version ?? manager.version
            TacticalInfoRow(title: text(.channel), value: LauncherDistribution.isBeta ? "Beta" : "Stable")
            versionDetails(title: text(.currentVersion), version: installed,
                           highlights: LauncherUpdateHighlights.installed(installed, language: language))
                .accessibilityIdentifier("updates.current-version")
            updateControls(installed)
            TacticalDivider()
            TacticalInfoRow(title: "Proton-FX", value: [protonFXVersion, protonFXStatus].compactMap { $0 }.joined(separator: " · "))
                .accessibilityIdentifier("updates.proton-fx")
        }
    }

    @ViewBuilder private func updateControls(_ installed: String) -> some View {
        if !LauncherDistribution.isBeta && manager.configuration.previewEnabled {
            Picker(text(.channel), selection: Binding(get: { manager.channel }, set: { manager.selectChannel($0) })) {
                if manager.channel == NativeReleaseService.testChannel {
                    Text(text(.preview)).tag(NativeReleaseService.testChannel)
                } else {
                    Text(text(.stable)).tag("stable")
                    Text(text(.preview)).tag("preview")
                }
            }.tacticalMenuPicker().disabled(!manager.canCheck)
        }
        let frequencyTitle = NativeStrings.text("ui.update.frequency", language: language)
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text(text(.automaticChecks))
                Toggle(text(.automaticChecks), isOn: Binding(get: { manager.automaticChecks }, set: { manager.setAutomaticChecks($0) }))
                    .labelsHidden().tacticalSwitch().disabled(!manager.isConfigured)
                    .accessibilityIdentifier("updates.automatic")
            }
            GridRow {
                Text(frequencyTitle)
                Picker(frequencyTitle, selection: Binding(get: { manager.interval }, set: { manager.setInterval($0) })) {
                    ForEach(UpdateCheckInterval.allCases, id: \.self) { interval in
                        Text(NativeStrings.text(interval.titleKey, language: language)).tag(interval)
                    }
                }
                .labelsHidden().tacticalMenuPicker()
                .disabled(!manager.automaticChecks)
                .accessibilityIdentifier("updates.frequency")
            }
        }

        if let reminder = manager.reminder {
            reminderDetails(reminder)
        } else if let release = manager.betaRelease, LauncherDistribution.isBeta {
            versionDetails(title: latestTitle, version: release.tag, highlights: release.summary(language: language))
                .accessibilityIdentifier("updates.latest-version")
        } else if let candidate = manager.candidate {
            latestDetails(candidate)
        }

        LauncherOtherChannelView(language: language) {
            if manager.reminder != nil {
                TacticalButton(title: text(.downloadInstall), symbol: "arrow.down.app", primary: true,
                               disabledReason: manager.isConfigured ? nil : text(.trustBlocked)) {
                    manager.installFromReminder()
                }.accessibilityIdentifier("updates.install")
                TacticalButton(title: text(.remindLater), symbol: "clock") { manager.deferReminder(skip: false) }
                TacticalButton(title: NativeStrings.text("ui.update.skipVersion", language: language), symbol: "forward.end") {
                    manager.deferReminder(skip: true)
                }
            } else if let release = manager.betaRelease, LauncherDistribution.isBeta {
                TacticalLink(title: text(.downloadOnly), destination: release.download,
                             symbol: "arrow.down.circle", presentation: .primary)
            } else if manager.candidate != nil {
                TacticalButton(title: installTitle, symbol: "arrow.down.app", primary: true,
                               disabledReason: manager.canStartInstall ? nil : text(manager.canCheck ? .trustBlocked : manager.status)) {
                    manager.downloadAndInstall()
                }.accessibilityIdentifier("updates.install")
            }
            TacticalButton(title: text(.checkNow), symbol: "arrow.clockwise",
                           primary: manager.reminder == nil && manager.candidate == nil && manager.betaRelease == nil,
                           disabledReason: checkDisabledReason) {
                manager.checkForUpdates()
                checkProtonFX()
            }.accessibilityIdentifier("updates.check")
            if manager.canCancelOperation {
                TacticalButton(title: text(.cancel), symbol: "xmark") { manager.cancel() }
            }
            if let notes = manager.betaRelease?.notes ?? manager.candidate?.release.html_url ??
                URL(string: "https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v" + installed) {
                releaseLink(notes)
            }
        }
        if manager.status != .ready && manager.status != .available {
            Text(text(manager.status)).accessibilityIdentifier("updates.status")
        }
        if manager.status == .rateLimited, let retry = manager.estimatedCheckRetryAt {
            let date = retry.formatted(.dateTime.month(.abbreviated).day().hour().minute()
                .locale(Locale(identifier: language)))
            TacticalInfoRow(title: NativeStrings.text("ui.update.rateLimitRetryTime", language: language), value: date)
                .accessibilityIdentifier("updates.rate-limit-retry-time")
        }
        if manager.status == .downloading {
            ProgressView(value: manager.downloadProgress)
            if let bytes = manager.remainingDownloadBytes, bytes > 0 {
                let size = ByteCountFormatStyle(style: .file).locale(Locale(identifier: language)).format(bytes)
                TacticalInfoRow(title: NativeStrings.text("ui.update.estimatedSize", language: language), value: size)
            }
        }
        if !manager.isConfigured && !LauncherDistribution.isBeta {
            TacticalWarningBanner(text: text(.trustBlocked))
        }
    }

    private func releaseLink(_ url: URL) -> some View {
        TacticalLink(title: NativeStrings.text("ui.update.fullNotes", language: language), destination: url,
                     presentation: .secondary)
    }

    private var latestTitle: String { NativeStrings.text("ui.update.latestVersion", language: language) }

    private func versionDetails(title: String, version: String, highlights: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TacticalInfoRow(title: title, value: version)
            if !highlights.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(highlights.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("•").accessibilityHidden(true)
                            Text(verbatim: item)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                }
                .font(TacticalTypography.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func latestDetails(_ candidate: NativeUpdateCandidate) -> some View {
        versionDetails(title: latestTitle,
                       version: "\(candidate.manifest.version) (\(candidate.manifest.build))",
                       highlights: candidate.summary(language: language))
            .accessibilityIdentifier("updates.latest-version")
    }

    private func reminderDetails(_ reminder: NativeUpdateCandidate) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            latestDetails(reminder)
            if let bytes = reminder.estimatedDownloadBytes {
                let size = ByteCountFormatStyle(style: .file).locale(Locale(identifier: language)).format(bytes)
                TacticalInfoRow(title: NativeStrings.text("ui.update.estimatedSize", language: language), value: size)
            }
        }
        .accessibilityIdentifier("updates.reminder")
    }

}


/// A separate, read-only channel chooser. It does not alter the current app's updater
/// channel or install anything. Launch Services resolves registered app locations.
@MainActor private struct LauncherOtherChannelView<Actions: View>: View {
    let language: String
    @ViewBuilder let actions: () -> Actions
    @State private var apps: [URL] = []
    @State private var opening = false
    @State private var openFailed = false
    @State private var showsOptions = false
    @State private var lookup = ReleaseLookup.idle
    private var otherIsBeta: Bool { !LauncherDistribution.isBeta }
    private var channelName: String { otherIsBeta ? "Beta" : "Stable" }
    private var bundleID: String { otherIsBeta ? LauncherDistribution.betaID : LauncherDistribution.stableID }

    private enum ReleaseLookup {
        case idle, loading, found(LauncherManualRelease), missing, failed
    }

    var body: some View {
        let label = NativeStrings.text(otherIsBeta ? "ui.update.getBeta" : "ui.update.openStable", language: language)
        VStack(alignment: .leading, spacing: 8) {
            TacticalActionRow {
                actions()
                TacticalButton(title: label, symbol: "macwindow", loading: opening,
                               disabledReason: lookupInProgress ? UpdateString.checking.text(language) : nil) {
                    if showsOptions { showsOptions = false }
                    else { Task { await chooseOtherChannel() } }
                }
                .accessibilityIdentifier("updates.other-channel")
            }
            if showsOptions {
                TacticalDivider()
                otherChannelOptions(label)
            }
        }
    }

    private func otherChannelOptions(_ label: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(!otherIsBeta && apps.isEmpty ? NativeStrings.text("ui.update.getStable", language: language) : label)
                .font(TacticalTypography.caption).bold()
            if apps.count > 1 {
                ForEach(apps, id: \.self) { app in
                    TacticalButton(title: app.path, symbol: "macwindow",
                                   disabledReason: opening ? UpdateString.checking.text(language) : nil) {
                        Task { await open(app) }
                    }
                }
            }
            if apps.isEmpty || openFailed { downloadOptions }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("updates.other-channel-options")
    }

    private var lookupInProgress: Bool {
        if case .loading = lookup { return true }
        return false
    }

    @ViewBuilder private var downloadOptions: some View {
        if openFailed {
            Text(UpdateString.installFailed.text(language)).font(TacticalTypography.caption)
        }
        switch lookup {
        case .idle, .loading:
            ProgressView().controlSize(.small)
        case .found(let release):
            let getTitle = otherIsBeta ? UpdateString.downloadOnly.text(language) + " " + channelName
                : NativeStrings.text("ui.update.getStable", language: language)
            TacticalLink(title: getTitle + " · " + release.tag, destination: release.download,
                         symbol: "arrow.down.circle", presentation: .secondary)
            TacticalLink(title: NativeStrings.text("ui.update.fullNotes", language: language), destination: release.notes)
        case .missing, .failed:
            Text((lookupFailed ? UpdateString.network : .noReleases).text(language))
                .font(TacticalTypography.caption)
            if !otherIsBeta {
                TacticalLink(title: NativeStrings.text("ui.update.getStable", language: language),
                             destination: LauncherManualRelease.stableNotes)
            }
        }
    }

    private var lookupFailed: Bool {
        if case .failed = lookup { return true }
        return false
    }

    private func chooseOtherChannel() async {
        guard !opening, !lookupInProgress else { return }
        openFailed = false
        lookup = .idle
        var visited = Set<URL>()
        apps = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID)
            .map { $0.resolvingSymlinksInPath().standardizedFileURL }
            .filter { matchesBundle($0) && visited.insert($0).inserted }
        if apps.count == 1, let app = apps.first {
            await open(app)
        } else {
            showsOptions = true
            if apps.isEmpty { await findRelease() }
        }
    }

    private func matchesBundle(_ url: URL) -> Bool {
        url.isFileURL && url.pathExtension.lowercased() == "app" && Bundle(url: url)?.bundleIdentifier == bundleID
    }

    private func open(_ url: URL) async {
        guard !opening else { return }
        opening = true
        defer { opening = false }
        do {
            guard matchesBundle(url) else { throw NativeUpdateFailure.incompatible }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.allowsRunningApplicationSubstitution = false
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            showsOptions = false
        } catch {
            openFailed = true
            showsOptions = true
            await findRelease()
        }
    }

    private func findRelease() async {
        if case .loading = lookup { return }
        lookup = .loading
        do {
            let result = try await LauncherManualRelease.latest(beta: otherIsBeta)
            lookup = result.map(ReleaseLookup.found) ?? .missing
        } catch { lookup = .failed }
    }
}

enum LauncherUpdateHighlights {
    static func installed(_ version: String, language: String) -> [String] {
        let keys: [String]
        switch version {
        case "1.3.1":
            keys = ["ui.update.highlights.1.3.1.1", "ui.update.highlights.1.3.1.2",
                    "ui.update.highlights.1.3.1.3", "ui.update.highlights.1.3.1.4"]
        case "1.4.0":
            keys = ["ui.update.highlights.1.4.0.1", "ui.update.highlights.1.4.0.2", "ui.update.highlights.1.4.0.3"]
        case "1.5.2":
            keys = ["ui.update.highlights.1.5.2.1", "ui.update.highlights.1.5.2.2", "ui.update.highlights.1.5.2.3"]
        case "1.6.4":
            keys = ["ui.update.highlights.1.6.4.1", "ui.update.highlights.1.6.4.2", "ui.update.highlights.1.6.4.3"]
        case "1.6.3":
            keys = ["ui.update.highlights.1.6.3.1", "ui.update.highlights.1.6.3.2",
                    "ui.update.highlights.1.6.3.3", "ui.update.highlights.1.6.3.4"]
        case "1.6.2":
            keys = ["ui.update.highlights.1.6.2.1", "ui.update.highlights.1.6.2.2",
                    "ui.update.highlights.1.6.2.3", "ui.update.highlights.1.6.2.4"]
        case "1.6.1":
            keys = ["ui.update.highlights.1.6.1.1", "ui.update.highlights.1.6.1.2", "ui.update.highlights.1.6.1.3"]
        case "1.6.4-beta.16":
            keys = ["ui.update.highlights.1.6.4-beta.16.1", "ui.update.highlights.1.6.4-beta.16.2",
                    "ui.update.highlights.1.6.4-beta.16.3"]
        case "1.6.1-beta.15":
            keys = ["ui.update.highlights.1.6.1-beta.15.1", "ui.update.highlights.1.6.1-beta.15.2",
                    "ui.update.highlights.1.6.1-beta.15.3"]
        case "1.6.1-beta.14":
            keys = ["ui.update.highlights.1.6.1-beta.14.1", "ui.update.highlights.1.6.1-beta.14.2",
                    "ui.update.highlights.1.6.1-beta.14.3"]
        case "1.6.1-beta.13":
            keys = ["ui.update.highlights.1.6.1-beta.13.1", "ui.update.highlights.1.6.1-beta.13.2",
                    "ui.update.highlights.1.6.1-beta.13.3"]
        case "1.6.1-beta.12":
            keys = ["ui.update.highlights.1.6.1-beta.12.1", "ui.update.highlights.1.6.1-beta.12.2",
                    "ui.update.highlights.1.6.1-beta.12.3"]
        case "1.6.1-beta.11":
            keys = ["ui.update.highlights.1.6.1-beta.11.1", "ui.update.highlights.1.6.1-beta.11.2",
                    "ui.update.highlights.1.6.1-beta.11.3"]
        case "1.6.1-beta.10":
            keys = ["ui.update.highlights.1.6.1-beta.10.1", "ui.update.highlights.1.6.1-beta.10.2",
                    "ui.update.highlights.1.6.1-beta.10.3"]
        case "1.6.1-beta.8":
            keys = ["ui.update.highlights.1.6.1-beta.8.1", "ui.update.highlights.1.6.1-beta.8.2",
                    "ui.update.highlights.1.6.1-beta.8.3"]
        case "1.6.1-beta.7":
            keys = ["ui.update.highlights.1.6.1-beta.7.1", "ui.update.highlights.1.6.1-beta.7.2",
                    "ui.update.highlights.1.6.1-beta.7.3", "ui.update.highlights.1.6.1-beta.7.4"]
        case "1.6.1-beta.6":
            keys = ["ui.update.highlights.1.6.1-beta.6.1", "ui.update.highlights.1.6.1-beta.6.2",
                    "ui.update.highlights.1.6.1-beta.6.3"]
        case "1.6.1-beta.5":
            keys = ["ui.update.highlights.1.6.1-beta.5.1", "ui.update.highlights.1.6.1-beta.5.2",
                    "ui.update.highlights.1.6.1-beta.5.3", "ui.update.highlights.1.6.1-beta.5.4",
                    "ui.update.highlights.1.6.1-beta.5.5"]
        case "1.6.1-beta.3":
            keys = ["ui.update.highlights.1.6.1-beta.3.1", "ui.update.highlights.1.6.1-beta.3.2",
                    "ui.update.highlights.1.6.1-beta.3.3", "ui.update.highlights.1.6.1-beta.3.4"]
        case "1.6.1-beta.2":
            keys = ["ui.update.highlights.1.6.1-beta.2.1", "ui.update.highlights.1.6.1-beta.2.2",
                    "ui.update.highlights.1.6.1-beta.2.3", "ui.update.highlights.1.6.1-beta.2.4",
                    "ui.update.highlights.1.6.1-beta.2.5"]
        case "1.6.1-beta.1":
            keys = ["ui.update.highlights.beta161.1", "ui.update.highlights.beta161.2"]
        case "1.6.0-beta.10":
            keys = ["ui.update.highlights.beta10.1", "ui.update.highlights.beta10.2"]
        case "1.6.0-beta.9":
            keys = ["ui.update.highlights.beta9.1", "ui.update.highlights.beta9.2"]
        case "1.6.0-beta.8":
            keys = ["ui.update.highlights.beta8.1", "ui.update.highlights.beta8.2",
                    "ui.update.highlights.beta8.3"]
        case "1.5.1":
            keys = ["ui.update.highlights.1.5.1.1", "ui.update.highlights.1.5.1.2", "ui.update.highlights.1.5.1.3"]
        case "1.5.0":
            keys = ["ui.update.highlights.1.5.0.1", "ui.update.highlights.1.5.0.2", "ui.update.highlights.1.5.0.3"]
        case "1.4.2":
            keys = ["ui.update.highlights.1.4.2.1", "ui.update.highlights.1.4.2.2", "ui.update.highlights.1.4.2.3"]
        case "1.4.1":
            keys = ["ui.update.highlights.1.4.1.1", "ui.update.highlights.1.4.1.2", "ui.update.highlights.1.4.1.3"]
        default:
            return []
        }
        return keys.map { NativeStrings.text($0, language: language) }
    }

}

struct UpdateReminderPresenter: View {
    @ObservedObject var manager: AppUpdateManager
    let language: String
    let blocked: Bool
    @State private var appIsActive = false

    var body: some View {
        Color.clear
            .onAppear { appIsActive = NSApp.isActive; updateAvailability() }
            .onChange(of: blocked) { _, _ in updateAvailability() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                appIsActive = true
                updateAvailability()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                appIsActive = false
                updateAvailability()
            }
    }

    private func updateAvailability() {
        manager.setReminderBlocked(blocked || !appIsActive)
    }
}

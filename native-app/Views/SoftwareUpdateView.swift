import AppKit
import SwiftUI

struct SoftwareUpdateView: View {
    @ObservedObject var manager: AppUpdateManager
    let language: String
    let protonFXVersion: String
    let protonFXStatus: String?
    let checkProtonFX: () -> Void
    private func text(_ key: UpdateString) -> String { key.text(language) }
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
            TacticalInfoRow(title: text(.currentVersion), value: installed)
            TacticalInfoRow(title: text(.channel), value: LauncherDistribution.isBeta ? "Beta" : "Stable")
            let highlights = StableUpdateHighlights.installed(installed, language: language)
            if !highlights.isEmpty { summary(highlights) }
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

        if let release = manager.betaRelease, LauncherDistribution.isBeta {
            TacticalInfoRow(title: text(.available), value: release.tag)
        } else if let candidate = manager.candidate {
            TacticalInfoRow(title: text(.available), value: candidate.manifest.version + " (" + String(candidate.manifest.build) + ")")
            summary(StableUpdateHighlights.remote(candidate.release.body, language: language))
        }

        TacticalActionRow {
            if let release = manager.betaRelease, LauncherDistribution.isBeta {
                TacticalLink(title: text(.downloadOnly), destination: release.download,
                             symbol: "arrow.down.circle", presentation: .primary)
            } else if manager.candidate != nil {
                TacticalButton(title: installTitle, symbol: "arrow.down.app", primary: true,
                               disabledReason: manager.canStartInstall ? nil : text(manager.canCheck ? .trustBlocked : manager.status)) {
                    manager.downloadAndInstall()
                }.accessibilityIdentifier("updates.install")
            }
            TacticalButton(title: text(.checkNow), symbol: "arrow.clockwise",
                           primary: manager.candidate == nil && manager.betaRelease == nil,
                           disabledReason: manager.canCheck ? nil : text(.checking)) {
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
            LauncherOtherChannelView(language: language)
        }
        if manager.status != .ready && manager.status != .available {
            Text(text(manager.status)).accessibilityIdentifier("updates.status")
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

    private func summary(_ items: [String]) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
            Text("• " + item).font(TacticalTypography.caption).fixedSize(horizontal: false, vertical: true)
        }
    }

}


/// A separate, read-only channel chooser. It does not alter the current app's updater
/// channel or install anything. Launch Services resolves registered app locations.
@MainActor private struct LauncherOtherChannelView: View {
    let language: String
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
        TacticalButton(title: label, symbol: "macwindow", loading: opening) {
            Task { await chooseOtherChannel() }
        }
        .accessibilityIdentifier("updates.other-channel")
        .popover(isPresented: $showsOptions, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text(!otherIsBeta && apps.isEmpty ? NativeStrings.text("ui.update.getStable", language: language) : label)
                    .font(TacticalTypography.caption).bold()
                if apps.count > 1 {
                    ForEach(apps, id: \.self) { app in
                        Button {
                            Task { await open(app) }
                        } label: {
                            Text(app.path).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        .disabled(opening)
                        .help(app.path)
                    }
                }
                if apps.isEmpty || openFailed { downloadOptions }
            }
            .padding(14)
            .frame(minWidth: 300, maxWidth: 480, alignment: .leading)
        }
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
        guard !opening else { return }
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

private enum StableUpdateHighlights {
    static func installed(_ version: String, language: String) -> [String] {
        let keys: [String]
        switch version {
        case "1.3.1":
            keys = ["ui.update.highlights.1.3.1.1", "ui.update.highlights.1.3.1.2",
                    "ui.update.highlights.1.3.1.3", "ui.update.highlights.1.3.1.4"]
        case "1.4.0":
            keys = ["ui.update.highlights.1.4.0.1", "ui.update.highlights.1.4.0.2", "ui.update.highlights.1.4.0.3"]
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

    static func remote(_ body: String?, language: String) -> [String] {
        let code = language == "zh-CN" ? "zh-CN" : "en"
        guard let body, let start = body.range(of: "<!-- highlights-\(code):start -->"),
              let end = body.range(of: "<!-- highlights-\(code):end -->",
                                   range: start.upperBound..<body.endIndex) else { return [] }
        let items = body[start.upperBound..<end.lowerBound].split(whereSeparator: \.isNewline)
            .filter { $0.hasPrefix("- ") }.map { String($0.dropFirst(2)) }
        return (3...5).contains(items.count) && items.allSatisfy { $0.count <= 240 } ? items : []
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
            .sheet(isPresented: Binding(get: { manager.reminder != nil }, set: { showing in
                if !showing { manager.deferReminder(skip: false) }
            })) {
                if let reminder = manager.reminder {
                    reminderView(reminder)
                }
            }
    }

    private func updateAvailability() {
        manager.setReminderBlocked(blocked || !appIsActive)
    }

    private func reminderView(_ reminder: NativeUpdateCandidate) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(UpdateString.available.text(language)).font(.title2.bold())
            TacticalInfoRow(title: UpdateString.currentVersion.text(language), value: manager.version)
            TacticalInfoRow(title: NativeStrings.text("ui.update.latestVersion", language: language),
                            value: reminder.manifest.version)
            if let bytes = reminder.estimatedDownloadBytes {
                let size = ByteCountFormatStyle(style: .file).locale(Locale(identifier: language)).format(bytes)
                TacticalInfoRow(title: NativeStrings.text("ui.update.estimatedSize", language: language), value: size)
            }
            let notes = reminder.notes(language: language)
            if !notes.isEmpty {
                ScrollView {
                    Text(notes).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }
                .tacticalHiddenScrollIndicators()
                .frame(maxHeight: 220)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions }
                VStack(alignment: .leading, spacing: 8) { actions }
            }
        }
        .padding(24)
        .frame(width: 550)
        .accessibilityIdentifier("updates.reminder")
    }

    @ViewBuilder private var actions: some View {
        TacticalButton(title: UpdateString.downloadInstall.text(language), symbol: "arrow.down.app", primary: true,
                       disabledReason: manager.isConfigured ? nil : UpdateString.trustBlocked.text(language)) {
            manager.installFromReminder()
        }
        TacticalButton(title: UpdateString.remindLater.text(language), symbol: "clock") { manager.deferReminder(skip: false) }
        TacticalButton(title: NativeStrings.text("ui.update.skipVersion", language: language), symbol: "forward.end") {
            manager.deferReminder(skip: true)
        }
    }
}

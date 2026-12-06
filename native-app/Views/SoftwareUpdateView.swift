import AppKit
import SwiftUI

struct SoftwareUpdateView: View {
    @ObservedObject var manager: AppUpdateManager
    let language: String
    let protonFXVersion: String
    let protonFXStatus: String?
    let checkProtonFX: () -> Void
    @Environment(\.colorScheme) private var scheme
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
            if LauncherDistribution.isBeta {
                TacticalInfoRow(title: text(.automaticChecks), value: text(.automaticOff))
            } else {
                stableUpdateControls(installed)
            }
            LauncherOtherChannelView(language: language)
            TacticalDivider()
            TacticalInfoRow(title: "Proton-FX", value: [protonFXVersion, protonFXStatus].compactMap { $0 }.joined(separator: " · "))
                .accessibilityIdentifier("updates.proton-fx")
        }
    }

    @ViewBuilder private func stableUpdateControls(_ installed: String) -> some View {
        if let current = URL(string: "https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v" + installed) {
            releaseLink(current)
        }
        if manager.configuration.previewEnabled {
            Picker(text(.channel), selection: Binding(get: { manager.channel }, set: { manager.selectChannel($0) })) {
                if manager.channel == NativeReleaseService.testChannel {
                    Text(text(.preview)).tag(NativeReleaseService.testChannel)
                } else {
                    Text(text(.stable)).tag("stable")
                    Text(text(.preview)).tag("preview")
                }
            }.disabled(!manager.canCheck)
        }
        Toggle(text(.automaticChecks), isOn: Binding(get: { manager.automaticChecks }, set: { manager.setAutomaticChecks($0) }))
            .toggleStyle(.switch).tint(TacticalColors(scheme: scheme).yellow)
            .disabled(!manager.isConfigured).accessibilityIdentifier("updates.automatic")
        Picker(NativeStrings.text("ui.update.frequency", language: language), selection: Binding(
            get: { manager.interval }, set: { manager.setInterval($0) }
        )) {
            ForEach(UpdateCheckInterval.allCases, id: \.self) { interval in
                Text(NativeStrings.text(interval.titleKey, language: language)).tag(interval)
            }
        }
        .disabled(!manager.automaticChecks)
        .accessibilityIdentifier("updates.frequency")
        HStack {
            TacticalButton(title: text(.checkNow), symbol: "arrow.clockwise", disabledReason: manager.canCheck ? nil : text(.checking)) {
                manager.checkForUpdates()
                checkProtonFX()
            }
                .accessibilityIdentifier("updates.check")
            if manager.canCancelOperation { Button(text(.cancel)) { manager.cancel() } }
        }
        if manager.status != .ready {
            Text(text(manager.status)).accessibilityIdentifier("updates.status")
        }
        if let candidate = manager.candidate {
            TacticalInfoRow(title: text(.available), value: candidate.manifest.version + " (" + String(candidate.manifest.build) + ")")
            summary(StableUpdateHighlights.remote(candidate.release.body, language: language))
            releaseLink(candidate.release.html_url)
            TacticalButton(title: installTitle, symbol: "arrow.down.app", primary: true,
                           disabledReason: manager.canStartInstall ? nil : text(manager.canCheck ? .trustBlocked : manager.status)) {
                manager.downloadAndInstall()
            }.accessibilityIdentifier("updates.install")
        }
        if manager.status == .downloading {
            ProgressView(value: manager.downloadProgress)
            if let bytes = manager.remainingDownloadBytes, bytes > 0 {
                let size = ByteCountFormatStyle(style: .file).locale(Locale(identifier: language)).format(bytes)
                TacticalInfoRow(title: NativeStrings.text("ui.update.estimatedSize", language: language), value: size)
            }
        }
        if manager.cachedArchive != nil { Text(text(.downloaded)) }
        if !manager.isConfigured { TacticalWarningBanner(text: text(.trustBlocked)) }
    }

    private func releaseLink(_ url: URL) -> some View {
        Link(destination: url) {
            Label(NativeStrings.text("ui.update.fullNotes", language: language), systemImage: "arrow.up.right.square")
        }
        .tint(TacticalColors(scheme: scheme).accent)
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
    @State private var apps: [URL]?
    @State private var selectedApp: URL?
    @State private var opening = false
    @State private var openFailed = false
    @State private var lookup = ReleaseLookup.idle
    private var otherIsBeta: Bool { !LauncherDistribution.isBeta }
    private var channelName: String { otherIsBeta ? "Beta" : "Stable" }
    private var bundleID: String { otherIsBeta ? LauncherDistribution.betaID : LauncherDistribution.stableID }

    private enum ReleaseLookup {
        case idle, loading, found(LauncherManualRelease), missing, failed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TacticalDivider()
            if let apps, !apps.isEmpty {
                if apps.count == 1, let app = apps.first {
                    TacticalInfoRow(title: channelName, value: installedVersion(at: app) ?? app.lastPathComponent)
                        .help(app.path)
                } else {
                    Picker(channelName, selection: $selectedApp) {
                        Text(copy("Choose an installed app", "选择要打开的 App", "選擇要開啟的 App")).tag(nil as URL?)
                        ForEach(apps, id: \.self) { app in
                            Text(app.path).tag(Optional(app))
                        }
                    }
                    .disabled(opening)
                }
                TacticalButton(title: copy("Open " + channelName, "打开 " + channelName, "開啟 " + channelName),
                               symbol: "macwindow", loading: opening,
                               disabledReason: selectedApp == nil
                                ? copy("Choose an installed app", "选择要打开的 App", "選擇要開啟的 App") : nil) {
                    Task { await openSelection() }
                }
                .accessibilityIdentifier("updates.other-channel.open")
            } else if apps != nil {
                Text(channelName + " · " + NativeStrings.text("ui.graphics.toolMissing", language: language))
                    .accessibilityIdentifier("updates.other-channel.missing")
                releaseControls
            }
            if openFailed {
                Text(copy("Could not open the selected app.", "无法打开所选 App。", "無法開啟所選 App。"))
                    .font(TacticalTypography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear { if apps == nil { refreshApps() } }
        .accessibilityIdentifier("updates.other-channel")
    }

    @ViewBuilder private var releaseControls: some View {
        switch lookup {
        case .found(let release):
            Link(destination: release.download) {
                let label = copy("Download " + channelName + " DMG", "下载 " + channelName + " DMG", "下載 " + channelName + " DMG")
                Label(label + " · " + release.tag, systemImage: "arrow.down.circle")
            }
            Link(destination: release.notes) {
                Label(NativeStrings.text("ui.update.fullNotes", language: language), systemImage: "arrow.up.right.square")
            }
        default:
            let loading = if case .loading = lookup { true } else { false }
            TacticalButton(title: copy("Find " + channelName + " download", "查找 " + channelName + " 下载",
                                       "尋找 " + channelName + " 下載"),
                           symbol: "arrow.down.circle", loading: loading) {
                refreshApps()
                if apps?.isEmpty == true { Task { await findRelease() } }
            }
            switch lookup {
            case .missing:
                Text(copy("No published DMG found.", "未找到已发布的 DMG。", "找不到已發布的 DMG。"))
                    .font(TacticalTypography.caption)
            case .failed:
                Text(UpdateString.network.text(language)).font(TacticalTypography.caption)
            default: EmptyView()
            }
            if !otherIsBeta {
                Link(NativeStrings.text("ui.update.fullNotes", language: language),
                     destination: LauncherManualRelease.stableNotes)
            }
        }
    }

    private func refreshApps() {
        var visited = Set<URL>()
        let matches = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID)
            .map { $0.resolvingSymlinksInPath().standardizedFileURL }
            .filter { matchesBundle($0) && visited.insert($0).inserted }
        apps = matches
        if matches.count == 1 { selectedApp = matches.first }
        else if selectedApp.map({ !matches.contains($0) }) == true { selectedApp = nil }
    }

    private func matchesBundle(_ url: URL) -> Bool {
        url.isFileURL && url.pathExtension.lowercased() == "app" && Bundle(url: url)?.bundleIdentifier == bundleID
    }

    private func installedVersion(at url: URL) -> String? {
        guard let bundle = Bundle(url: url) else { return nil }
        if otherIsBeta, let release = bundle.object(forInfoDictionaryKey: "HD2BetaReleaseVersion") as? String,
           release.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*$"#, options: .regularExpression) != nil {
            return release
        }
        return bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    private func openSelection() async {
        guard !opening, let selectedApp else { return }
        openFailed = false
        guard matchesBundle(selectedApp) else {
            refreshApps()
            openFailed = true
            return
        }
        opening = true
        defer { opening = false }
        do {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.allowsRunningApplicationSubstitution = false
            _ = try await NSWorkspace.shared.openApplication(at: selectedApp, configuration: configuration)
        } catch { openFailed = true }
    }

    private func findRelease() async {
        if case .loading = lookup { return }
        lookup = .loading
        do {
            let result = try await LauncherManualRelease.latest(beta: otherIsBeta)
            lookup = result.map(ReleaseLookup.found) ?? .missing
        } catch { lookup = .failed }
    }

    private func copy(_ english: String, _ simplified: String, _ traditional: String) -> String {
        switch language {
        case "zh-CN": simplified
        case "zh-TW": traditional
        default: english
        }
    }
}

/// The GitHub metadata is only used for browser links, never for an update or install.
private struct LauncherManualRelease {
    private static let releases = "/" + NativeUpdateHTTP.repository + "/releases"
    static let stableNotes = URL(string: "https://github.com" + releases + "/latest")!
    let tag: String
    let notes: URL
    let download: URL

    static func latest(beta: Bool, transport: NativeUpdateTransport = NativeUpdateHTTP()) async throws -> Self? {
        let bytes = try await transport.data(from: NativeReleaseService.api, limit: 2_097_152)
        let releases = try JSONDecoder().decode([NativeRelease].self, from: bytes)
        let pattern = beta ? #"^v[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*$"# : #"^v[0-9]+\.[0-9]+\.[0-9]+$"#
        // Stable/archive metadata is independent from the signed in-app updater.
        let matches = releases.compactMap { release -> (NativeVersion, Self)? in
            guard !release.draft, release.prerelease == beta,
                  release.tag_name.range(of: pattern, options: .regularExpression) != nil,
                  let version = try? NativeVersion(String(release.tag_name.dropFirst())),
                  github(release.html_url, path: Self.releases + "/tag/" + release.tag_name) else { return nil }
            let name = "HELLDIVERS2-FX-Launcher-" + release.tag_name + "-arm64.dmg"
            let assets = release.assets.filter { $0.name == name }
            guard assets.count == 1, let asset = assets.first, asset.size > 0,
                  github(asset.browser_download_url, path: Self.releases + "/download/" + release.tag_name + "/" + name) else { return nil }
            return (version, Self(tag: release.tag_name, notes: release.html_url, download: asset.browser_download_url))
        }
        return matches.max { $0.0 < $1.0 }?.1
    }

    private static func github(_ url: URL, path: String) -> Bool {
        url.scheme == "https" && url.host == "github.com" && url.path == path
            && url.user == nil && url.password == nil && url.port == nil && url.query == nil && url.fragment == nil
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
        Button(UpdateString.remindLater.text(language)) { manager.deferReminder(skip: false) }
        Button(NativeStrings.text("ui.update.skipVersion", language: language)) { manager.deferReminder(skip: true) }
    }
}

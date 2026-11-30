import AppKit
import SwiftUI

struct SoftwareUpdateView: View {
    @ObservedObject var manager: AppUpdateManager
    let language: String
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
        TacticalPanel(number: "4", title: text(.section), symbol: "arrow.down.circle") {
            TacticalInfoRow(title: text(.currentVersion), value: manager.version)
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
                TacticalButton(title: text(.checkNow), symbol: "arrow.clockwise", disabledReason: manager.canCheck ? nil : text(.checking)) { manager.checkForUpdates() }
                    .accessibilityIdentifier("updates.check")
                if manager.canCancelOperation { Button(text(.cancel)) { manager.cancel() } }
            }
            Text(text(manager.status)).accessibilityIdentifier("updates.status")
            if let candidate = manager.candidate {
                Text(candidate.manifest.version + " (" + String(candidate.manifest.build) + ")").font(.headline)
                Link(text(.releaseNotes), destination: candidate.release.html_url)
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

import SwiftUI

struct ModRefreshButton: View {
    let manager: ModManager
    let copy: ModCopy
    let enabled: Bool
    @State private var remaining = 0

    var body: some View {
        let feeds = manager.recommendations
        let deadline = feeds.snapshot.manualAvailable
        Button {
            InterfaceSound.shared.play(.click)
            manager.refresh()
        } label: {
            HStack(spacing: 3) {
                if feeds.refreshing { ProgressView().controlSize(.small) }
                else { Image(systemName: "arrow.clockwise") }
                if remaining > 0 { Text(verbatim: "\(remaining)s").font(.caption.monospacedDigit()) }
            }
            .frame(width: 40, height: 16)
        }
        .buttonStyle(TacticalButtonStyle())
        .disabled(!enabled || remaining > 0 || feeds.refreshing || feeds.revision == nil)
        .accessibilityLabel(copy("ui.262")).help(copy("ui.262"))
        .accessibilityValue(remaining > 0 ? "\(remaining)s" : "")
        .accessibilityIdentifier("mods.scan")
        .task(id: enabled ? deadline : nil) {
            remaining = 0
            guard enabled else { return }
            while !Task.isCancelled {
                let interval = deadline.timeIntervalSinceNow
                remaining = Int(ceil(min(60, max(0, interval))))
                guard remaining > 0 else { return }
                do { try await Task.sleep(for: .seconds(min(1.0, interval))) }
                catch { return }
            }
        }
    }
}

struct ModHistoryView: View {
    let manager: ModManager
    let copy: ModCopy
    @State private var count = 6

    var body: some View {
        let events = manager.history.events
        TacticalPanel(number: "", title: copy("ui.mod.history"), symbol: "clock.arrow.circlepath") {
            TacticalActionRow {
                Text(copy("ui.mod.cached") + " · " + copy.size(manager.cacheBytes))
                TacticalButton(title: copy("ui.mod.clearCache"), symbol: "trash") {
                    Task { await manager.measureCache(clear: true) }
                }.disabled(!manager.canLoadMedia || manager.working || manager.cacheBytes == 0)
            }.task { await manager.measureCache() }
            if events.isEmpty { Text(copy("ui.mod.noResults")).foregroundStyle(.secondary) }
            ForEach(events.prefix(count)) { event in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(event.name + (event.version.isEmpty ? "" : " · " + event.version))
                            .font(TacticalTypography.module).textSelection(.enabled)
                        Spacer()
                        Text(event.date.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    let total = manager.history.totals[event.modID] ?? 0
                    Text([copy.source(event.source), copy.size(event.bytes), download(event.download),
                          copy("ui.mod.install") + " · " + install(event.installation),
                          copy("ui.mod.localCount") + " " + total.formatted()].joined(separator: "   ·   "))
                        .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
                }.font(TacticalTypography.caption)
                TacticalDivider()
            }
            TacticalActionRow {
                if events.count > count {
                    Button(copy("ui.mod.moreCandidates")) { count += 12 }.buttonStyle(TacticalButtonStyle())
                }
                Button(copy("ui.mod.less")) { manager.showHistory = false }.buttonStyle(TacticalButtonStyle())
            }
        }
    }

    private func download(_ result: ModHistory.Download) -> String {
        let key: String = switch result {
        case .verified: "ui.mod.verified"
        case .failed: "ui.125"
        case .cancelled: "ui.039"
        case .local: "ui.mod.skipped"
        case .cached: "ui.mod.cached"
        }
        return copy("ui.mod.download") + " · " + copy(key)
    }

    private func install(_ result: ModHistory.Install) -> String {
        switch result {
        case .notRequested: copy("ui.mod.skipped")
        case .succeeded: copy("ui.326")
        case .failed: copy("ui.125")
        case .cancelled: copy("ui.039")
        }
    }
}

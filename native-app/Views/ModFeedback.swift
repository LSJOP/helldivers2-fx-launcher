import SwiftUI

struct ModFeedback: View {
    @Bindable var manager: ModManager
    let copy: ModCopy
    let available: Bool

    var body: some View {
        if let batch = manager.batchProgress, manager.working {
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: "\(batch.current) / \(batch.total) · " + batch.name)
                    .lineLimit(1).font(TacticalTypography.caption.monospacedDigit())
                ProgressView(value: Double(batch.current - 1), total: Double(max(1, batch.total)))
            }
        } else if let summary = manager.batchSummary {
            TacticalActionRow {
                if summary.cancelled { Text(copy("ui.039")) }
                Label(copy("ui.326") + " · \(summary.successful)", systemImage: "checkmark.circle")
                Label(copy("ui.125") + " · \(summary.failed)", systemImage: "exclamationmark.circle")
                Label(copy("ui.mod.skipCount") + " · \(summary.skipped)", systemImage: "forward.end")
            }
            .font(TacticalTypography.body.monospacedDigit()).accessibilityIdentifier("mods.batchSummary")
            if manager.firstSetup { Text(copy("ui.mod.mdl3Use")).font(TacticalTypography.body) }
        }
        if let phase = manager.phase {
            HStack(spacing: TacticalSpacing.small) {
                if phase == .downloading, let progress = manager.progress {
                    ProgressView(value: Double(progress.received), total: Double(progress.expected))
                        .frame(width: 106).accessibilityLabel(progress.name)
                    Text(progress.name + " · " + copy.size(progress.received) + " / " + copy.size(progress.expected))
                        .font(TacticalTypography.caption).monospacedDigit()
                } else { ProgressView().controlSize(.small) }
                Text(copy(manager.stopBatch ? "ui.mod.finishing" : phaseKey(phase))).font(TacticalTypography.body)
                Spacer()
                if manager.batchProgress != nil || phase == .reading || phase == .downloading {
                    Button(copy("ui.037")) { manager.cancel() }.buttonStyle(TacticalButtonStyle())
                        .disabled(manager.stopBatch)
                }
            }
        } else if let request = manager.confirmation {
            review(request)
        } else if manager.inventory?.pending == true {
            TacticalWarningBanner(text: copy("ui.mod.errRecovery"), isError: true)
            TacticalButton(title: copy("ui.mod.recover"), symbol: "arrow.uturn.backward") { manager.run(.recover) }
                .disabled(!available).accessibilityIdentifier("mods.recover")
        } else if let failure = manager.failure {
            TacticalWarningBanner(text: copy.message(failure), isError: true).textSelection(.enabled)
            if let retry = manager.retry {
                TacticalButton(title: copy("ui.graphics.session.retry"), symbol: "arrow.clockwise", primary: true) { retry() }
                    .accessibilityIdentifier("mods.retry")
            }
        } else if let native = manager.nativeError {
            TacticalWarningBanner(text: native.message(copy.language), isError: true)
        } else if let name = manager.cachedName {
            Label(copy("ui.mod.cached") + " · " + name, systemImage: "internaldrive")
                .foregroundStyle(.secondary).font(TacticalTypography.body)
        } else if manager.success {
            Label(copy("ui.mod.success"), systemImage: "checkmark.circle")
                .foregroundStyle(.secondary).font(TacticalTypography.body).accessibilityIdentifier("mods.success")
            if manager.firstSetup {
                Text(copy("ui.mod.mdl3Use")).font(TacticalTypography.body)
            }
        }
    }

    private func phaseKey(_ phase: ModManager.Phase) -> String {
        switch phase {
        case .reading: "ui.mod.reading"
        case .checking: "ui.mod.checking"
        case .downloading: "ui.mod.downloading"
        case .transferring: "ui.mod.transferring"
        case .applying: "ui.mod.applying"
        }
    }

    private func review(_ request: ModRequest) -> some View {
        let ids = request.operation == .restore ? manager.managed.map(\.id) : request.ids
        let list = ids.compactMap { manager.inventory?[$0]?.name }
        let unused = manager.unusedComponents(removing: ids)
        let action = switch request.operation {
        case .adopt: "ui.mod.adopt"
        case .release: "ui.mod.release"
        case .restore: "ui.mod.restore"
        case .clearBackups: "ui.mod.clearBackups"
        case .pruneHistory: "ui.mod.pruneHistory"
        default: "ui.mod.remove"
        }
        let note = switch request.operation {
        case .adopt: "ui.mod.adoptNote"
        case .release, .restore: "ui.mod.restoreNote"
        case .clearBackups: "ui.mod.backupNote"
        case .pruneHistory: "ui.mod.retainRollback"
        default: "ui.mod.removeNote"
        }
        let title = copy(request.acceptOverlap ? "ui.mod.overlap" : action)
        return TacticalPanel(number: "", title: title, symbol: "shield.lefthalf.filled") {
            if !list.isEmpty { Text(list.joined(separator: " · ")).font(TacticalTypography.module) }
            if request.acceptOverlap {
                TacticalWarningBanner(text: copy("ui.mod.overlapNote"))
                if let failure = manager.failure { Text(failure.detail).textSelection(.enabled) }
            } else { Text(copy(note)).fixedSize(horizontal: false, vertical: true) }
            if request.operation == .remove {
                if ids.contains(where: { manager.inventory?[$0]?.adopted == true }) {
                    TacticalWarningBanner(text: copy("ui.mod.adoptedRemoval"))
                }
                if !unused.isEmpty {
                    Toggle(copy("ui.mod.unused") + " · " + unused.map(\.name).joined(separator: " + "), isOn: $manager.includeUnused)
                        .tacticalSwitch(size: .small).accessibilityIdentifier("mods.unused")
                }
                if manager.inventory?.canClean == true && manager.inventory?.external == false &&
                    (ids.contains("mdl3") || (manager.includeUnused && unused.contains { $0.id == "mdl3" })) {
                    Toggle(copy("ui.mod.cleanConfig"), isOn: $manager.cleanConfig)
                        .tacticalSwitch(size: .small).accessibilityIdentifier("mods.clean")
                }
            }
            TacticalActionRow {
                TacticalButton(title: title, symbol: "checkmark", primary: true) { manager.confirm() }
                    .disabled(!available).accessibilityIdentifier("mods.confirm")
                TacticalButton(title: copy("ui.037"), symbol: "xmark") { manager.clearDecision() }
            }
        }.font(TacticalTypography.body)
    }
}

struct ModPreview: View {
    @Bindable var manager: ModManager
    let copy: ModCopy
    let batch: ModImport
    let available: Bool

    private var confirmOverlap: Bool {
        manager.overlapRequest?.operation == .install && manager.overlapRequest?.token == manager.inventory?.token
    }

    private var required: Int {
        let dependency = manager.needed.flatMap(\.files).reduce(0) { $0 + $1.bytes }
        return (batch.size + dependency) * 3 + (8 << 20)
    }

    var body: some View {
        let replacing = batch.replacesFiles(in: manager.inventory)
        let insufficient = (manager.inventory?.free ?? .max) < required
        let issue = manager.previewIssue
        TacticalPanel(number: "", title: copy("ui.mod.preview"), symbol: "shippingbox") {
            ForEach(batch.packages) { package in
                let old = manager.inventory?[package.id]
                VStack(alignment: .leading, spacing: 4) {
                    Text(package.name).font(TacticalTypography.module)
                    Text([copy.category(package.category), package.author.isEmpty ? copy("ui.366") : package.author,
                          package.version.isEmpty ? copy("ui.366") : package.version, copy.size(package.size),
                          copy("ui.mod.files") + " · \(package.files.count)"].joined(separator: "   ·   "))
                        .foregroundStyle(.secondary)
                    if let old {
                        Text([copy.status(old), old.name, old.version].joined(separator: " · "))
                    }
                    if package.id.hasPrefix("asset-") {
                        ModTargetDetails(manager: manager, copy: copy, scope: manager.scopeForPackage(package, in: batch),
                                         preview: true, available: available)
                    }
                    if let info = manager.entry(for: package.id) {
                        if !info.requires.isEmpty || package.requires != nil {
                            Text(copy.requirements(package.requires ?? info.requires, catalog: manager.catalog))
                                .font(TacticalTypography.caption)
                        }
                        if !info.usage.isEmpty { Text(copy(info.usage)).fixedSize(horizontal: false, vertical: true) }
                        if let inventory = manager.inventory {
                            let level = manager.compatibility(of: package)
                            Text(copy.compatibility(level) + " · Build " + inventory.build)
                                .foregroundStyle(level == .incompatible ? Color.orange : Color.secondary)
                        }
                    } else {
                        if let deps = package.requires {
                            Text(copy.requirements(deps, catalog: manager.catalog)).font(TacticalTypography.caption)
                        }
                        Text(copy("ui.mod.unverified")).foregroundStyle(.secondary)
                    }
                }
            }
            if let snapshot = manager.inventory, let catalog = manager.catalog {
                let resuming = batch.reactivating(in: snapshot, catalog: catalog)
                if !resuming.isEmpty {
                    Label(copy("ui.mod.enable") + " · " + resuming.map(\.name).joined(separator: " + "),
                          systemImage: "power").font(TacticalTypography.body)
                }
            }
            if !manager.needed.isEmpty {
                Text(copy("ui.mod.adding")).font(TacticalTypography.module)
                ForEach(manager.needed) { entry in
                    Label([entry.name, entry.version, copy.size(entry.displaySize ?? -1),
                           copy(entry.bundled ? "ui.mod.bundled" : "ui.mod.download")].joined(separator: " · "),
                          systemImage: entry.bundled ? "shippingbox" : "arrow.down.circle")
                    .font(TacticalTypography.caption)
                }
            }
            if manager.needed.contains(where: { !$0.bundled }) {
                Text(copy("ui.mod.downloadNote")).fixedSize(horizontal: false, vertical: true)
                if let url = manager.catalog?["mdl3"]?.source { TacticalLink(title: copy("ui.mod.source"), destination: url) }
            }
            Text(verbatim: "Helldivers 2/data  ·  \(copy("ui.mod.space")) \(copy.size(required))")
                .font(TacticalTypography.caption).foregroundStyle(.secondary)
            if insufficient { TacticalWarningBanner(text: copy("ui.mod.errSpace"), isError: true) }
            if let issue { TacticalWarningBanner(text: copy.message(issue), isError: true) }
            if confirmOverlap { TacticalWarningBanner(text: copy("ui.mod.overlapNote")) }
            TacticalActionRow {
                if !manager.live {
                    TacticalButton(title: copy("ui.mod.inspect"), symbol: "arrow.clockwise", primary: true) {
                        manager.run(.scan)
                    }.disabled(!manager.canInspect).help(copy(manager.canInspect ? "ui.mod.inspect" : "ui.mod.offline"))
                } else {
                    TacticalButton(title: copy(confirmOverlap ? "ui.mod.overlap" : replacing ? "ui.mod.replace" : "ui.mod.install"),
                                   symbol: "square.and.arrow.down", primary: true) {
                        manager.run(.install, acceptOverlap: confirmOverlap)
                    }.disabled(!available || insufficient || issue != nil || manager.inventory?.pending == true)
                        .accessibilityIdentifier("mods.apply")
                }
                TacticalButton(title: copy("ui.mod.add"), symbol: "plus") {
                    manager.pick()
                }.disabled(manager.working).keyboardShortcut("o", modifiers: .command)
                TacticalButton(title: copy("ui.037"), symbol: "xmark") { manager.clearImport() }
                    .disabled(manager.working).accessibilityIdentifier("mods.clear")
            }
        }
        .font(TacticalTypography.body)
    }
}

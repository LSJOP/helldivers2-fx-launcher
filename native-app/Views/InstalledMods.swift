import SwiftUI
import UniformTypeIdentifiers

private struct ModPriorityDrag: Codable, Transferable {
    let key: String
    let session: UUID
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "com.lsjop.hd2fx.mod-priority"))
            .visibility(.ownProcess)
    }
}

struct InstalledMods: View {
    @Bindable var manager: ModManager
    let copy: ModCopy
    let available: Bool

    var body: some View {
        if let inventory = manager.inventory {
            if inventory.external {
                TacticalWarningBanner(text: copy("ui.mod.externalNote"))
            }
            if !manager.external.isEmpty {
                TacticalButton(title: copy("ui.mod.adopt"), symbol: "tray.and.arrow.down") {
                    manager.review(.adopt, ids: manager.external.map(\.id))
                }.disabled(!available || inventory.pending)
            }
            if manager.hasAttention {
                TacticalActionRow {
                    Text(copy("ui.mod.recheckNote")).font(TacticalTypography.body)
                    TacticalButton(title: copy("ui.mod.reapply"), symbol: "arrow.triangle.2.circlepath") {
                        manager.run(.reapply)
                    }.disabled(!available || inventory.pending)
                }
            }
            let incompatible = manager.incompatibleIDs
            let affected = manager.managed.filter { $0.enabled && incompatible.contains($0.id) }
            if !affected.isEmpty {
                TacticalActionRow {
                    Text(affected.map(\.name).joined(separator: " · ")).font(TacticalTypography.body)
                    TacticalButton(title: copy("ui.mod.disableIncompatible"), symbol: "pause") {
                        manager.run(.disable, ids: affected.map(\.id))
                    }.disabled(!available || inventory.pending)
                }
            }
            let availableUpdates = manager.updates
            let updates = availableUpdates.filter { $0.canStage && !$0.ignored }
            if !updates.isEmpty {
                TacticalButton(title: copy("ui.mod.updateAll") + " · " + String(updates.count),
                               symbol: "arrow.down.circle") {
                    manager.stageUpdates(updates.map(\.id))
                }.disabled(!available || inventory.pending || manager.hasImport)
            }
            if !manager.managed.isEmpty && manager.selected.isEmpty && manager.confirmation == nil {
                TacticalActionRow {
                    TacticalButton(title: copy(manager.canReturnToVanilla ? "ui.mod.vanilla" : "ui.mod.disableAll"),
                                   symbol: "power") {
                        manager.run(.disableAll)
                    }.disabled(!manager.managed.contains(where: \.enabled))
                        .accessibilityIdentifier("mods.disableAll")
                    TacticalButton(title: copy("ui.mod.restore"), symbol: "arrow.uturn.backward") {
                        manager.review(.restore, ids: [])
                    }.accessibilityIdentifier("mods.restore")
                    TacticalButton(title: copy("ui.mod.removeAll"), symbol: "trash") {
                        manager.review(.remove, ids: manager.managed.map(\.id))
                    }.accessibilityIdentifier("mods.removeAll")
                }.disabled(!available || inventory.pending)
            }
            if inventory.items.isEmpty && manager.hostItem == nil {
                ModEmpty(message: copy("ui.mod.empty"))
            } else if manager.visible.isEmpty && manager.components.isEmpty {
                Text(copy("ui.mod.noResults")).foregroundStyle(.secondary)
            } else {
                if available && manager.visible.contains(where: manager.allowDrag) {
                    Label(copy("ui.mod.orderHint"), systemImage: "line.3.horizontal")
                        .font(TacticalTypography.caption).foregroundStyle(.secondary)
                }
                if !manager.selected.isEmpty {
                    TacticalActionRow {
                        Text("\(copy("ui.mod.selected")) · \(manager.selected.count)").monospacedDigit()
                        TacticalButton(title: copy("ui.mod.enable"), symbol: "power") {
                            manager.run(.enable, ids: manager.selected.sorted())
                        }
                        TacticalButton(title: copy("ui.mod.disable"), symbol: "pause") {
                            manager.run(.disable, ids: manager.selected.sorted())
                        }
                        TacticalButton(title: copy("ui.mod.remove"), symbol: "trash") {
                            manager.review(.remove, ids: manager.selected.sorted())
                        }.accessibilityIdentifier("mods.removeBatch")
                    }.disabled(!available || inventory.pending)
                }
                let page = manager.page(for: manager.visible.count)
                if page.count > 0 {
                    ModInstalledColumns(items: page.slice(manager.visible)) { item in
                        row(item, availableUpdates, incompatible)
                    }
                    if page.total > 1 || manager.currentPage > 1 {
                        ModPagination(page: page, manager: manager, copy: copy)
                    }
                }
                Group {
                    if !manager.components.isEmpty {
                        DisclosureGroup(isExpanded: $manager.showComponents) {
                            ForEach(manager.components) { item in row(item, availableUpdates, incompatible) }
                        } label: {
                            Label(copy("ui.mod.components") + " · \(manager.components.count)", systemImage: "square.stack.3d.up")
                                .font(TacticalTypography.module)
                                .accessibilityIdentifier("mods.components")
                        }
                        .padding(.top, 6)
                    }
                }
            }
        } else if let host = manager.hostItem {
            if manager.visible.contains(where: { $0.id == host.id }) {
                FXHUDInstalled(manager: manager, item: host, copy: copy, available: false)
            } else { Text(copy("ui.mod.noResults")) }
        } else if !manager.working && !manager.scanFailed && manager.failure == nil {
            ModEmpty(message: copy("ui.mod.checkFirst"))
        }
    }

    @ViewBuilder private func row(_ item: ModInventory.Item, _ updates: [ModUpdate], _ incompatible: Set<String>) -> some View {
        if item.id == FXModRelease.host {
            FXHUDInstalled(manager: manager, item: item, copy: copy, available: available && manager.inventory?.pending != true)
        } else {
        InstalledModRow(manager: manager, item: item, update: updates.first { $0.id == item.id },
                        blocked: incompatible.contains(item.id), copy: copy,
                        available: available && manager.inventory?.pending != true)
        }
    }
}

private struct ModEmpty: View {
    let message: String
    var body: some View {
        Label(message, systemImage: "shippingbox")
            .font(TacticalTypography.body).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(TacticalSpacing.panel)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { TacticalPanelMaterial(cornerRadius: TacticalSpacing.corner) }
            .accessibilityIdentifier("mods.empty")
    }
}

private struct InstalledModRow: View {
    @Bindable var manager: ModManager
    let item: ModInventory.Item
    private var unconfirmed: Bool { manager.catalog?[item.id]?.needsAttribution == true }
    private var displayName: String { unconfirmed ? manager.catalog?[item.id]?.name ?? item.name : item.name }
    let update: ModUpdate?
    let blocked: Bool
    let copy: ModCopy
    let available: Bool
    @Environment(\.interfaceTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @State private var dropTarget = false
    @State private var showingDetails = false
    private var issue: Bool { item.changed || item.stale || item.dependencyIssue }
    private var checked: Binding<Bool> {
        .init(get: { manager.selected.contains(item.id) }, set: {
            if $0 { manager.selected.insert(item.id) } else { manager.selected.remove(item.id) }
        })
    }
    private var enabled: Binding<Bool> {
        .init(get: { item.enabled }, set: { enabled in
            InterfaceSound.shared.playToggle(enabled)
            manager.run(enabled ? .enable : .disable, ids: [item.id])
        })
    }

    var body: some View {
        if available && manager.allowDrag(item) {
            panel
                .overlay {
                    if dropTarget {
                        RoundedRectangle(cornerRadius: TacticalSpacing.corner)
                            .strokeBorder(.tint, lineWidth: 2).allowsHitTesting(false)
                    }
                }
                .dropDestination(for: ModPriorityDrag.self) { values, _ in
                    guard values.count == 1, let drag = values.first, drag.session == manager.dragSession,
                          manager.allowDrag(item) else { return false }
                    return manager.move(drag.key, to: item)
                } isTargeted: { dropTarget = $0 }
        } else { panel }
    }

    private var panel: some View {
        let c = TacticalColors(scheme: scheme, theme: theme)
        return VStack(alignment: .leading, spacing: TacticalSpacing.small) {
            HStack(spacing: 8) {
                if item.managed {
                    if available && manager.allowDrag(item) {
                        Image(systemName: "line.3.horizontal")
                            .padding(.vertical, 6).contentShape(.rect)
                            .draggable(ModPriorityDrag(key: item.id, session: manager.dragSession)) {
                                Text(item.name).padding(8).background(.regularMaterial, in: .rect(cornerRadius: 6))
                            }
                            .accessibilityLabel(copy("ui.mod.priority") + " · " + item.name)
                            .help(copy("ui.mod.orderHint"))
                    }
                    Toggle(item.name, isOn: checked).toggleStyle(.checkbox).labelsHidden()
                        .disabled(!available)
                        .accessibilityIdentifier("mods.select." + item.id)
                    Text(String(format: "%02d", item.order + 1)).font(.body.monospacedDigit()).foregroundStyle(c.accent)
                } else {
                    Image(systemName: "lock").foregroundStyle(c.muted)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(displayName).font(TacticalTypography.module).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if manager.official(item) { FXOfficialBadge(copy: copy) }
                }
                Spacer(minLength: 2)
                if let offer = manager.offer(for: item.id) {
                    ModFavoriteButton(entry: offer.entry, manager: manager, copy: copy)
                }
                if item.managed {
                    Toggle(copy("ui.mod.enable") + " " + displayName, isOn: enabled).labelsHidden().tacticalSwitch(size: .small)
                        .disabled(!available || item.changed || (item.stale && !item.enabled) ||
                            (!item.enabled && blocked))
                        .help(!available ? copy("ui.mod.offline") : copy("ui.mod.enable"))
                        .accessibilityIdentifier("mods.enabled." + item.id)
                    menu.disabled(!available).help(!available ? copy("ui.mod.offline") : copy("ui.mod.more"))
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text([unconfirmed ? copy("ui.mod.thirdParty") : copy.source(manager.source(of: item)), copy.category(manager.categoryKey(for: item)), unconfirmed ? "" : item.author, item.version,
                      item.size < 0 ? copy("ui.mod.sizeUnknown") : copy.size(item.size)]
                    .filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .font(TacticalTypography.caption).foregroundStyle(c.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                TacticalStatusBadge(text: copy.status(item), tone: issue ? .warning : item.enabled && item.managed ? .success : .neutral)
            }
            let level = manager.compatibility(of: item)
            Text([copy.compatibility(level), copy.requirements(item.requires ?? [:], catalog: manager.catalog)]
                .filter { !$0.isEmpty }.joined(separator: "   ·   "))
                .font(TacticalTypography.caption)
                .foregroundStyle(level == .tested ? c.success : level == .incompatible ? c.warning : c.muted)
            if issue {
                Text(copy(item.changed ? "ui.mod.modified" : item.stale ? "ui.mod.recheck" : "ui.mod.depsBroken"))
                    .font(TacticalTypography.caption).foregroundStyle(c.warning)
            }
            if let update {
                ModUpdateRow(manager: manager, update: update, copy: copy, available: available)
            }
            details
            if item.repairable == true {
                TacticalButton(title: copy("ui.mod.repair"), symbol: "wrench.and.screwdriver") {
                    manager.run(.repair, ids: [item.id])
                }.disabled(!available).accessibilityIdentifier("mods.repair." + item.id)
            }
            if !item.requiredBy.isEmpty {
                Text(copy("ui.mod.requiredBy") + "  " + item.requiredBy.joined(separator: ", "))
                    .font(TacticalTypography.caption).foregroundStyle(c.muted)
            }
            if item.adopted || item.localized {
                Text([item.adopted ? copy("ui.mod.backedUp") : "", item.localized ? copy("ui.mod.localized") : ""]
                    .filter { !$0.isEmpty }.joined(separator: " · ")).font(TacticalTypography.caption)
            }
            if !item.files.isEmpty {
                DisclosureGroup(copy("ui.mod.files") + " · \(item.files.count)") {
                    Text(item.files.joined(separator: "\n")).font(TacticalTypography.log).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.font(TacticalTypography.caption).foregroundStyle(c.muted)
            }
        }
        .padding(TacticalSpacing.panel)
        .background { TacticalPanelMaterial(cornerRadius: TacticalSpacing.corner) }
    }

    private var details: some View {
        let offer = manager.offer(for: item.id)
        let listing = offer?.listing ?? manager.savedListings[item.id]
        return DisclosureGroup(copy("ui.mod.details"), isExpanded: $showingDetails) {
            VStack(alignment: .leading, spacing: 7) {
                dates
                if showingDetails, item.id.hasPrefix("asset-") {
                    ModTargetDetails(manager: manager, copy: copy, scope: manager.scopeForItem(item))
                }
                if manager.official(item) { Text(copy("ui.mod.officialHelp")).foregroundStyle(.secondary) }
                if let offer, offer.latest == item.version { Text(copy("ui.mod.current")) }
                if let offer, offer.entry.version == item.version, !copy.summary(offer).isEmpty { Text(copy.summary(offer)) }
                else if let listing { Text(listing.summary.value(copy.language)) }
                ModEvidenceDetails(manager: manager, copy: copy, id: item.sourceID ?? item.id, item: item,
                                   target: listing?.gameBuild ?? offer?.entry.gameBuild)
                if showingDetails, let listing, !listing.images.isEmpty {
                    ModPhotoStrip(listing: listing, manager: manager, copy: copy)
                }
                if unconfirmed {
                    Text(copy("ui.mod.unconfirmedSource")).foregroundStyle(.secondary)
                } else if let url = listing?.originalURL ?? offer?.entry.source, ModDirectory.safe(url) {
                    TacticalLink(title: copy("ui.mod.source"), destination: url)
                }
                if let backups = item.backups, !backups.isEmpty {
                    ForEach(backups) { backup in
                        TacticalActionRow {
                            Text(verbatim: "v" + backup.version + " · Build " + backup.build + " · " + copy.size(backup.size))
                            Button(copy("ui.mod.rollback")) {
                                manager.run(.rollback, ids: [item.id], backupID: backup.id)
                            }.disabled(!available || !backup.restorable)
                        }
                    }
                    Button(copy("ui.mod.clearBackups"), role: .destructive) {
                        manager.review(.clearBackups, ids: [item.id])
                    }.disabled(!available)
                }
            }.padding(.top, 5).frame(maxWidth: .infinity, alignment: .leading)
        }.font(TacticalTypography.caption)
        .onChange(of: showingDetails) { _, opened in
            if opened, let offer { manager.viewed(offer) }
        }
    }

    @ViewBuilder private var dates: some View {
        if item.installedAt != nil || item.updatedAt != nil {
            TacticalActionRow {
                if let date = item.installedAt {
                    Text(copy("ui.mod.installedOn") + " · " + Date(timeIntervalSince1970: date)
                        .formatted(date: .abbreviated, time: .shortened))
                }
                if let date = item.updatedAt, date != item.installedAt {
                    Text(copy("ui.mod.modifiedOn") + " · " + Date(timeIntervalSince1970: date)
                        .formatted(date: .abbreviated, time: .shortened))
                }
            }.font(TacticalTypography.caption).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private var menu: some View {
        Menu {
            if let prior = manager.neighbor(item, above: true) {
                Button(copy("ui.mod.up")) { manager.move(item.id, to: prior) }
            }
            if let next = manager.neighbor(item, above: false) {
                Button(copy("ui.mod.down")) { manager.move(item.id, to: next) }
            }
            if let entry = manager.catalog?[item.id], entry.bundled || entry.component {
                if !entry.bundled {
                    Button(copy("ui.mod.fromFile")) { manager.pick(entry: item.id) }.disabled(manager.hasImport)
                }
            } else {
                Button(copy("ui.mod.replace")) {
                    if item.id.hasPrefix("asset-") { manager.pick(replacing: item.id) }
                    else { manager.pick(entry: item.id) }
                }.disabled(manager.hasImport)
            }
            if item.enabled && !item.version.isEmpty && item.filesOK == true && !item.dependencyIssue && !item.stale {
                Button(copy("ui.mod.recordPass")) { manager.record(.compatible, item: item) }
                Button(copy("ui.mod.recordIssue")) { manager.record(.incompatible, item: item) }
            }
            if item.adopted {
                Button(copy("ui.mod.release")) { manager.review(.release, ids: manager.managed.filter(\.adopted).map(\.id)) }
            }
            Divider()
            Button(copy("ui.mod.remove"), role: .destructive) { manager.review(.remove, ids: [item.id]) }
        } label: { Image(systemName: "ellipsis.circle") }
        .menuStyle(.borderlessButton).fixedSize()
        .accessibilityLabel(copy("ui.mod.more") + " " + item.name)
        .accessibilityIdentifier("mods.actions." + item.id)
    }
}

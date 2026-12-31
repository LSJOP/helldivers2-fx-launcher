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
            if inventory.items.isEmpty {
                ModEmpty(copy: copy, message: copy("ui.mod.empty"))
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
                LazyVStack(alignment: .leading, spacing: TacticalSpacing.small) {
                    ForEach(manager.visible) { item in row(item) }
                    if !manager.components.isEmpty {
                        DisclosureGroup(isExpanded: $manager.showComponents) {
                            ForEach(manager.components) { item in row(item) }
                        } label: {
                            Label(copy("ui.mod.components") + " · \(manager.components.count)", systemImage: "square.stack.3d.up")
                                .font(TacticalTypography.module)
                                .accessibilityIdentifier("mods.components")
                        }
                        .padding(.top, 6)
                    }
                }
            }
        } else if !manager.working && manager.failure == nil {
            ModEmpty(copy: copy, message: copy("ui.mod.checkFirst"))
        }
    }

    private func row(_ item: ModInventory.Item) -> some View {
        InstalledModRow(manager: manager, item: item, copy: copy)
            .disabled(!available || manager.inventory?.pending == true)
    }
}

private struct ModEmpty: View {
    let copy: ModCopy
    let message: String
    var body: some View {
        VStack(spacing: TacticalSpacing.medium) {
            Image(systemName: "shippingbox").font(.largeTitle).accessibilityHidden(true)
            Text(message).font(TacticalTypography.module)
            Text(copy("ui.mod.drop")).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: 165)
        .background { TacticalPanelMaterial(cornerRadius: TacticalSpacing.corner) }
    }
}

private struct InstalledModRow: View {
    @Bindable var manager: ModManager
    let item: ModInventory.Item
    let copy: ModCopy
    @Environment(\.interfaceTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @State private var dropTarget = false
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
        if manager.allowDrag(item) {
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
            HStack(spacing: 12) {
                if item.managed {
                    if manager.allowDrag(item) {
                        Image(systemName: "line.3.horizontal")
                            .padding(.vertical, 6).contentShape(.rect)
                            .draggable(ModPriorityDrag(key: item.id, session: manager.dragSession)) {
                                Text(item.name).padding(8).background(.regularMaterial, in: .rect(cornerRadius: 6))
                            }
                            .accessibilityLabel(copy("ui.mod.priority") + " · " + item.name)
                            .help(copy("ui.mod.orderHint"))
                    }
                    Toggle(item.name, isOn: checked).toggleStyle(.checkbox).labelsHidden()
                        .accessibilityIdentifier("mods.select." + item.id)
                    Text(String(format: "%02d", item.order + 1)).font(.body.monospacedDigit()).foregroundStyle(c.accent)
                } else {
                    Image(systemName: "lock").foregroundStyle(c.muted)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name).font(TacticalTypography.module).textSelection(.enabled)
                    Text([copy.source(manager.source(of: item)), copy.category(item.category), item.author, item.version,
                          item.size < 0 ? copy("ui.mod.sizeUnknown") : copy.size(item.size)]
                        .filter { !$0.isEmpty }.joined(separator: "  ·  "))
                        .font(TacticalTypography.caption).foregroundStyle(c.muted)
                }
                Spacer(minLength: 2)
                TacticalStatusBadge(text: copy.status(item), tone: issue ? .warning : item.enabled && item.managed ? .success : .neutral)
                if item.managed {
                    Toggle(copy("ui.mod.enable") + " " + item.name, isOn: enabled).labelsHidden().tacticalSwitch(size: .small)
                        .disabled(item.changed || (item.stale && !item.enabled))
                        .accessibilityIdentifier("mods.enabled." + item.id)
                    menu
                }
            }
            dates
            if let offer = manager.offer(for: item.id), offer.entry.version == item.version {
                Text(copy.summary(offer)).font(TacticalTypography.body)
                Text([copy.compatibility(offer, build: manager.inventory?.build),
                      copy.requirements(item.requires ?? offer.entry.requires, catalog: manager.catalog)]
                    .filter { !$0.isEmpty }.joined(separator: "   ·   "))
                    .font(TacticalTypography.caption).foregroundStyle(c.muted)
            } else if let entry = manager.catalog?[item.id], item.version == entry.version {
                Text(copy(entry.summary)).font(TacticalTypography.body)
                Text([copy.compatibility(entry, build: manager.inventory?.build),
                      copy.requirements(item.requires ?? entry.requires, catalog: manager.catalog)].filter { !$0.isEmpty }.joined(separator: "   ·   "))
                    .font(TacticalTypography.caption).foregroundStyle(c.muted)
            } else {
                if let deps = item.requires, !deps.isEmpty {
                    Text(copy.requirements(deps, catalog: manager.catalog)).font(TacticalTypography.caption)
                }
                Text(copy("ui.mod.unverified")).font(TacticalTypography.caption).foregroundStyle(c.muted)
            }
            if item.repairable == true {
                TacticalButton(title: copy("ui.mod.repair"), symbol: "wrench.and.screwdriver") {
                    manager.run(.repair, ids: [item.id])
                }.accessibilityIdentifier("mods.repair." + item.id)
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
            if let offer = manager.offer(for: item.id), let catalog = manager.catalog,
               offer.entry.version.compare(item.version, options: .numeric) == .orderedDescending,
               offer.canDownload(catalog, build: manager.inventory?.build) {
                Button(copy("ui.mod.replace") + " · " + offer.entry.version) {
                    manager.fetch(offer, direct: false)
                }.disabled(manager.staged != nil)
            }
            if let entry = manager.catalog?[item.id], entry.bundled || entry.component {
                Button(item.version == entry.version ? copy("ui.mod.current") :
                        copy("ui.mod.replace") + " · " + entry.version) {
                    manager.fetch(entry, direct: false)
                }.disabled(manager.staged != nil || item.version == entry.version)
                if !entry.bundled {
                    Button(copy("ui.mod.fromFile")) { manager.pick(entry: item.id) }.disabled(manager.staged != nil)
                }
            } else {
                Button(copy("ui.mod.replace")) {
                    if item.id.hasPrefix("asset-") { manager.pick(replacing: item.id) }
                    else { manager.pick(entry: item.id) }
                }.disabled(manager.staged != nil)
            }
            if item.rollback {
                Button(copy("ui.mod.rollback")) { manager.run(.rollback, ids: [item.id]) }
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

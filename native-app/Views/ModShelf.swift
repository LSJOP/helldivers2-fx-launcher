import SwiftUI

struct ModShelf: View {
    @Bindable var manager: ModManager
    let copy: ModCopy
    let blocked: Bool
    let available: Bool

    var body: some View {
        if manager.catalog != nil {
            let all = manager.results
            let components = all.filter(\.entry.component)
            let rows = all.filter { !$0.entry.component }
            let page = manager.page(for: rows.count)
            if !components.isEmpty {
                DisclosureGroup(isExpanded: $manager.showPrerequisites) {
                    if manager.showPrerequisites { cards(components).padding(.top, TacticalSpacing.small) }
                } label: {
                    HStack(spacing: TacticalSpacing.medium) {
                        Label(copy("ui.mod.components") + " · \(components.count)", systemImage: "square.stack.3d.up")
                            .font(TacticalTypography.module)
                        Text(components.map(\.entry.name).joined(separator: "   ·   "))
                            .font(TacticalTypography.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .accessibilityIdentifier("mods.prerequisites")
                }
            }
            if rows.isEmpty {
                if manager.recommendations.refreshing { ProgressView().controlSize(.small) }
                else if components.isEmpty { Text(copy("ui.mod.noResults")).foregroundStyle(.secondary) }
            } else {
                cards(page.slice(rows))
                if page.total > 1 || manager.currentPage > 1 {
                    ModPagination(page: page, manager: manager, copy: copy)
                }
            }
        } else if manager.failure == nil {
            ProgressView().controlSize(.small)
        }
    }

    private func cards(_ entries: [ModOffer]) -> some View {
        ModColumns(entries: entries, manager: manager, copy: copy, blocked: blocked, available: available)
    }
}

private struct ModColumns: View {
    let entries: [ModOffer]
    let manager: ModManager
    let copy: ModCopy
    let blocked: Bool
    let available: Bool
    @State private var heights: [String: CGFloat] = [:]

    var body: some View {
        // Interleave the sorted list once. Expansion reflows only the cards
        // below it in that column, without re-sorting or replacing its peers.
        HStack(alignment: .top, spacing: 14) {
            ForEach(0..<2, id: \.self) { column in
                let items = stride(from: column, to: entries.count, by: 2).map { index in
                    let peer = index + (column == 0 ? 1 : -1)
                    return (offer: entries[index], peer: entries.indices.contains(peer) ? entries[peer].id : nil)
                }
                LazyVStack(spacing: 14) {
                    ForEach(items, id: \.offer.id) { item in
                        ModCard(manager: manager, offer: item.offer, copy: copy, blocked: blocked, available: available,
                                height: $heights[item.offer.id], peerHeight: item.peer.flatMap { heights[$0] })
                    }
                }.frame(minWidth: 0, maxWidth: .infinity, alignment: .top)
            }
        }
    }
}

extension ModCopy {
    func summary(_ offer: ModOffer) -> String {
        if let remote = offer.listing, !remote.summary.en.isEmpty,
           offer.entry.summary.isEmpty || language == "en" || language == "zh-CN" {
            return remote.summary.value(language)
        }
        if !offer.entry.summary.isEmpty { return self(offer.entry.summary) }
        return self("ui.mod.noDescription")
    }

    func compatibility(_ level: ModCompatibility) -> String {
        switch level {
        case .tested: return self("ui.mod.tested")
        case .historical: return self("ui.mod.historical")
        case .targeted: return self("ui.mod.targeted")
        case .unknown: return self("ui.mod.unverified")
        case .incompatible: return self("ui.mod.incompatible")
        }
    }
}

private struct ModCard: View {
    @Bindable var manager: ModManager
    let offer: ModOffer
    let copy: ModCopy
    let blocked: Bool
    let available: Bool
    @Binding var height: CGFloat?
    let peerHeight: CGFloat?
    @State private var translated: String?
    @Environment(\.interfaceTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var c: TacticalColors { TacticalColors(scheme: scheme, theme: theme) }
    private var entry: ModCatalog.Entry { offer.entry }
    private var item: ModInventory.Item? { entry.hostHUD ? manager.hostItem : manager.inventory?[entry.installID] }
    private var expanded: Bool { manager.expanded.contains(entry.id) }
    private var level: ModCompatibility { manager.compatibility(of: offer) }
    private var direct: Bool { available && manager.canInstallDirectly(entry) }
    private var canDownload: Bool {
        guard let catalog = manager.catalog else { return false }
        return offer.canDownload(catalog, build: manager.inventory?.build)
    }

    // Align folded action bars for a wrapped title or a dependency line.
    // Never use an open card's details or pad a peer to an arbitrary height.
    private var alignedHeight: CGFloat? {
        guard let height, let peerHeight, peerHeight - height <= 48 else { return nil }
        return peerHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ModCover(offer: offer, manager: manager, copy: copy)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(entry.name).font(TacticalTypography.value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        ModFavoriteButton(entry: entry, manager: manager, copy: copy)
                        if let version = offer.displayVersion {
                            Text(verbatim: version).font(TacticalTypography.caption).monospacedDigit()
                                .foregroundStyle(c.muted).lineLimit(1).help(version)
                        }
                    }
                    let text = translated ?? copy.summary(offer)
                    if !expanded && !text.isEmpty {
                        Text(text).foregroundStyle(c.text).font(TacticalTypography.body)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            .help(text)
                    }
                    metadata
                }
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { size in
                    if !expanded && size > 0 && height != size { height = size }
                }
                .frame(minHeight: expanded ? nil : alignedHeight, alignment: .topLeading)
                if expanded { details }
                TacticalDivider().padding(.top, 2)
                actions
                if manager.reviewID == entry.id {
                    if let variants = manager.localImport {
                        ModBatchPreview(manager: manager, copy: copy, batch: variants, available: available)
                    } else if let batch = manager.staged {
                        ModPreview(manager: manager, copy: copy, batch: batch, available: available)
                    }
                }
            }.padding(TacticalSpacing.panel)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background { TacticalPanelMaterial(cornerRadius: TacticalSpacing.corner) }
        .clipShape(.rect(cornerRadius: TacticalSpacing.corner))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mods.card." + entry.id)
        .task(id: translationKey) {
            translated = nil
            guard let listing = offer.listing, copy.language.hasPrefix("zh"), listing.summary.zhCN.isEmpty,
                  manager.canLoadMedia else { return }
            let value = await ModTranslation.shared.text(for: listing, language: copy.language, translate: expanded)
            if !Task.isCancelled { translated = value }
        }
    }

    private var translationKey: String {
        [entry.id, copy.language, String(expanded), String(manager.canLoadMedia),
         offer.listing?.summary.zhCN ?? "", offer.listing?.originalDescription ?? offer.listing?.summary.en ?? ""]
            .joined(separator: "|")
    }

    @ViewBuilder private var metadata: some View {
        HStack(alignment: .firstTextBaseline) {
            if entry.official { FXOfficialBadge(copy: copy) }
            if expanded, let profile = offer.listing?.authorURL {
                TacticalLink(title: entry.author, destination: profile)
                    .help(copy("ui.mod.authorPage"))
            } else { Text(entry.needsAttribution ? copy("ui.mod.thirdParty") : entry.author).foregroundStyle(c.muted) }
            Spacer(minLength: 0)
            if let size = offer.size {
                Text((entry.listedBytes == nil ? "" : "≈ ") + copy.size(size))
                    .monospacedDigit().foregroundStyle(c.muted)
            }
        }.font(TacticalTypography.caption)
        if offer.downloads != nil || offer.rank != nil || manager.history.totals[entry.id] != nil {
            TacticalActionRow {
                if let count = offer.downloads {
                    Label(offer.platform.brand + " · " + copy("ui.mod.count") + " " + count.formatted(),
                          systemImage: "arrow.down.circle")
                }
                if let rank = offer.rank {
                    Label(copy("ui.mod.likes") + " #" + String(rank), systemImage: "heart")
                }
                if let local = manager.history.totals[entry.id] {
                    Text(copy("ui.mod.localCount") + " " + local.formatted())
                }
            }.font(TacticalTypography.caption).monospacedDigit()
        }
        if !expanded { status }
        if offer.listing?.unavailable == true || offer.listing?.discontinued == true {
            Text(copy(offer.listing?.unavailable == true ? "ui.mod.unavailable" : "ui.mod.discontinued"))
                .font(TacticalTypography.caption).foregroundStyle(c.warning)
        }
        if let version = offer.newerVersion {
            Text(copy("ui.mod.newVersion") + " · " + version).font(TacticalTypography.caption)
        }
        if !expanded && !entry.requires.isEmpty {
            Text(copy.requirements(entry, catalog: manager.catalog))
                .font(TacticalTypography.caption).foregroundStyle(c.muted)
        }
        if direct && manager.needsDownload(entry) {
            Label(copy("ui.mod.firstDownload"), systemImage: "arrow.down.circle")
                .font(TacticalTypography.caption).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var status: some View {
        TacticalActionRow {
            Label(copy.compatibility(level),
                  systemImage: level == .tested ? "checkmark.seal" :
                    level == .incompatible ? "exclamationmark.triangle" : "questionmark.circle")
                .foregroundStyle(level == .tested ? c.success : level == .incompatible ? c.warning : c.muted)
            if manager.inventory != nil || entry.hostHUD { Text(copy.status(item)) }
            if entry.hostHUD, let key = manager.hostNotice {
                Text(copy(key)).foregroundStyle(c.warning).help(copy("ui.mod.hostSummary"))
            } else if manager.transferringID == entry.id {
                Text(copy(manager.phase == .downloading ? "ui.mod.downloading" :
                            manager.phase == .reading || manager.phase == .checking ? "ui.mod.reading" : "ui.mod.applying"))
            } else if let task = manager.ticket(entry.id) {
                if !task.review { Text(copy(manager.waitKey(task))).foregroundStyle(c.warning) }
                if let reason = task.error.flatMap(ModFailure.Code.init(rawValue:)) {
                    Text(copy.message(.init(reason))).foregroundStyle(c.warning)
                }
            } else if item == nil, manager.archive(for: offer) != nil {
                Text(copy("ui.mod.downloaded")).foregroundStyle(c.accent)
            } else if item == nil, manager.history.events.first(where: { $0.modID == entry.id && $0.version == entry.version })?.download == .failed {
                Text(copy("ui.mod.errDownload")).foregroundStyle(c.warning)
            }
        }.font(TacticalTypography.caption)
    }

    private func heading(_ key: String) -> some View {
        HStack(spacing: 9) {
            Text(copy(key)).font(TacticalTypography.body.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            TacticalDivider().frame(minWidth: 8)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 13) {
            overview
            if entry.official {
                Text(copy("ui.mod.officialHelp")).font(TacticalTypography.caption).foregroundStyle(c.muted)
            }
            if entry.needsAttribution {
                Text(copy("ui.mod.unconfirmedSource")).foregroundStyle(c.muted)
            }
            if entry.hostHUD && offer.release != nil { FXHUDOptions(manager: manager, copy: copy) }
            if let update = manager.updates.first(where: { $0.id == entry.installID }) {
                ModUpdateRow(manager: manager, update: update, copy: copy, available: available)
            }
            if entry.installID.hasPrefix("asset-") {
                let keys = item?.version == entry.version ? item?.resourceKeys.map(Set.init) : nil
                ModTargetDetails(manager: manager, copy: copy,
                                 scope: ModScope(id: entry.installID, name: entry.name, actual: keys,
                                                 listing: offer.listing, index: manager.recommendations.targetIndex))
            }
            dependencies
            VStack(alignment: .leading, spacing: 6) {
                heading("ui.news.compatibility")
                status
                ModEvidenceDetails(manager: manager, copy: copy, id: entry.id, item: item,
                                   target: offer.listing?.gameBuild ?? entry.gameBuild, listedRequirements: entry.requires)
                if !entry.bundled && (entry.license == "author" || offer.platform == .nexus) {
                    Text(copy(entry.license == "author" ? "ui.mod.authorOnly" : "ui.mod.nexus"))
                        .font(TacticalTypography.caption).foregroundStyle(c.muted)
                }
            }
            related
            if offer.publishedAt != nil || offer.updatedAt != nil {
                TacticalActionRow {
                    if let date = offer.publishedAt {
                        Text(copy("ui.mod.releaseDate") + " · " + date.formatted(date: .abbreviated, time: .omitted))
                    }
                    if let date = offer.updatedAt {
                        Text(copy("ui.mod.updated") + " · " + date.formatted(date: .abbreviated, time: .omitted))
                    }
                }.font(TacticalTypography.caption).foregroundStyle(c.muted)
            }
        }.padding(.top, 3)
    }

    @ViewBuilder private var overview: some View {
        let summary = translated ?? copy.summary(offer)
        let original = offer.listing?.originalDescription ?? offer.listing?.summary.en ?? ""
        let usage = entry.usage.isEmpty ? "" : copy(entry.usage)
        let notes = offer.releaseNotes?.value(copy.language) ?? ""
        let photo = offer.listing.flatMap { $0.thumbnail == nil ? nil : $0 }
        let hasText = !summary.isEmpty || !usage.isEmpty || !notes.isEmpty
        if hasText || photo != nil {
            HStack(alignment: .top, spacing: 0) {
                if let photo {
                    ModPhotoStrip(listing: photo, manager: manager, copy: copy, compact: hasText)
                }
                if hasText {
                    VStack(alignment: .leading, spacing: 7) {
                        heading("ui.mod.description")
                        if !summary.isEmpty { Text(summary) }
                        if translated != nil { Text(copy("ui.mod.translated")).foregroundStyle(c.muted) }
                        if !original.isEmpty && original != summary {
                            DisclosureGroup(copy("ui.mod.original")) {
                                Text(verbatim: original).textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }.font(TacticalTypography.caption)
                        }
                        if !usage.isEmpty && usage != summary { Text(usage).foregroundStyle(c.muted) }
                        if !notes.isEmpty {
                            Text(copy("ui.mod.changes") + " · " + notes).foregroundStyle(c.muted)
                        }
                    }
                    .font(TacticalTypography.body).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private var dependencies: some View {
        let required = copy.requiredIDs(entry.requires, catalog: manager.catalog)
        let optional = (entry.recommends ?? []).filter { !required.contains($0) && manager.catalog?[$0] != nil }
        if !required.isEmpty || !optional.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                heading("ui.mod.components")
                dependencyRow(required, label: "ui.mod.required")
                dependencyRow(optional, label: "ui.mod.optional")
            }
        }
    }

    @ViewBuilder private func dependencyRow(_ ids: [String], label: String) -> some View {
        if !ids.isEmpty {
            HStack(alignment: .top, spacing: 10) {
                Text(copy(label)).foregroundStyle(c.muted)
                TacticalActionRow {
                    ForEach(ids, id: \.self) { id in
                        if let component = manager.catalog?[id] {
                            TacticalLink(title: component.name + " " + (entry.requires[id] ?? component.version),
                                         destination: component.source)
                        } else {
                            Text(id + " " + (entry.requires[id] ?? "")).foregroundStyle(c.warning)
                        }
                    }
                }
            }.font(TacticalTypography.caption)
        }
    }

    @ViewBuilder private var related: some View {
        let rows = manager.related(to: offer)
        recommendations(rows.equipment, title: "ui.mod.sameGear")
        recommendations(rows.author, title: "ui.mod.byAuthor")
        recommendations(rows.similar, title: "ui.mod.similar")
        recommendations(rows.popular, title: "ui.mod.hotSimilar")
        recommendations(rows.ready, title: "ui.mod.depsReady")
    }

    @ViewBuilder private func recommendations(_ entries: [ModOffer], title: String) -> some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                heading(title)
                HStack(alignment: .top, spacing: 7) {
                    ForEach(entries) { other in
                        Button {
                            manager.show(other)
                        } label: {
                            HStack(spacing: 4) {
                                Text(other.entry.name).lineLimit(3).multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                            }
                            .font(TacticalTypography.caption).foregroundStyle(c.accent)
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .frame(minHeight: 37, maxHeight: .infinity)
                            .background(c.accent.opacity(0.08), in: .rect(cornerRadius: 5))
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain).help(other.entry.name + " · " + other.entry.author)
                        .accessibilityIdentifier("mods.related." + entry.id + "." + other.id)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var actions: some View {
        TacticalActionRow {
            if item != nil {
                TacticalButton(title: copy("ui.mod.manage"), symbol: "slider.horizontal.3") {
                    manager.tab = .installed
                    manager.showComponents = entry.component
                    manager.query = item?.name ?? ""
                    manager.category = ""
                    manager.platform = nil
                    manager.officialOnly = false
                    manager.filter = .all
                    manager.favoritesOnly = false
                }
            } else if let task = manager.ticket(entry.id) {
                ModPendingActions(manager: manager, task: task, copy: copy)
            } else if entry.needsAttribution {
                TacticalButton(title: copy("ui.mod.fromFile"), symbol: "folder") {
                    manager.pick(entry: entry.id)
                }.disabled(blocked || manager.hasImport)
            } else if entry.hostHUD && (manager.hostNotice != nil || offer.release == nil) {
                // The card remains discoverable without granting installation.
                EmptyView()
            } else if !manager.canOffer(entry) {
                Label(copy("ui.mod.depsBroken"), systemImage: "exclamationmark.triangle").font(TacticalTypography.caption)
            } else if entry.bundled {
                TacticalButton(title: copy("ui.mod.install"), symbol: "plus", primary: true) {
                    manager.fetch(entry, direct: direct)
                }.disabled(blocked || manager.hasImport || level == .incompatible || !available)
                    .accessibilityIdentifier("mods.install." + entry.id)
                    .help(!manager.live ? copy("ui.mod.offline") : copy(direct ? "ui.mod.install" : "ui.mod.reviewInstall"))
            } else if entry.hostHUD || entry.component || canDownload {
                TacticalButton(title: copy("ui.mod.install"), symbol: "square.and.arrow.down", primary: true) {
                    manager.requestInstall(offer)
                }.disabled(!manager.canQueue || level == .incompatible || offer.listing?.unavailable == true ||
                           (entry.hostHUD && manager.hostOffer?.local != nil && !available))
                    .accessibilityIdentifier("mods.install." + entry.id)
                    .help(copy(manager.archive(for: offer) == nil && (!entry.hostHUD || manager.hostOffer?.local == nil)
                               ? "ui.mod.get" : "ui.mod.install"))
            } else {
                TacticalLink(title: copy("ui.mod.openDownload"), destination: entry.source, presentation: .secondary)
                if expanded {
                    Button(copy("ui.mod.fromFile")) { manager.pickDownload(for: offer) }
                        .disabled(blocked || manager.hasImport)
                }
            }
            Button {
                InterfaceSound.shared.play(.card)
                var transition = Transaction(animation: reduceMotion ? nil : .easeOut(duration: 0.16))
                if #available(macOS 15, *) {
                    // The two lazy columns have different heights. Keep the
                    // viewport fixed when one column grows or shrinks.
                    transition.scrollContentOffsetAdjustmentBehavior = .disabled
                }
                withTransaction(transition) {
                    if expanded { manager.expanded.remove(entry.id) }
                    else {
                        manager.expanded.insert(entry.id)
                        manager.viewed(offer)
                    }
                }
            } label: {
                Label(copy(expanded ? "ui.mod.less" : "ui.mod.details"), systemImage: expanded ? "chevron.up" : "chevron.down")
                    .frame(minHeight: TacticalControlMetrics.buttonHeight).contentShape(.rect)
            }
            .buttonStyle(.plain).foregroundStyle(c.accent).font(TacticalTypography.body)
            .accessibilityIdentifier("mods.details." + entry.id)
            if !entry.needsAttribution && (item != nil || entry.component || entry.bundled || canDownload || entry.hostHUD) {
                TacticalLink(title: copy(entry.bundled ? "ui.mod.project" : "ui.mod.source"), destination: entry.source)
                    .frame(minHeight: TacticalControlMetrics.buttonHeight)
            }
            if expanded, item == nil, !entry.needsAttribution, !entry.hostHUD, !entry.bundled, level != .incompatible, manager.canOffer(entry) {
                TacticalButton(title: copy("ui.mod.fromFile"), symbol: "folder") {
                    manager.pick(entry: entry.id)
                }.disabled(blocked || manager.hasImport)
            }
        }
    }
}

private struct ModCover: View {
    let offer: ModOffer
    let manager: ModManager
    let copy: ModCopy

    private var badge: some View {
        let source = (offer.entry.needsAttribution ? copy("ui.mod.thirdParty") : offer.entry.bundled ? copy("ui.mod.bundled") : copy.source(offer.platform)).uppercased()
        let category = copy.category(offer.categoryKey).uppercased()
        return ViewThatFits(in: .horizontal) {
            Text(source + " · " + category).fixedSize()
            Text(source + "\n" + category).fixedSize(horizontal: false, vertical: true)
        }
        .font(TacticalTypography.caption.weight(.bold)).tracking(1.1)
        .foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 5)
        .background(.black.opacity(0.68))
        .overlay(alignment: .leading) { Rectangle().fill(offer.function.tint).frame(width: 2) }
    }

    var body: some View {
        ModIconCover(id: offer.id, function: offer.function, tokenName: offer.listing?.cover)
            .equatable()
            .overlay {
                ModPhoto(id: offer.id, listing: offer.listing, manager: manager, copy: copy)
            }
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    badge.frame(width: proxy.size.width * 0.52, height: proxy.size.height, alignment: .leading)
                        .padding(.leading, 16)
                }.allowsHitTesting(false)
            }
            .frame(height: 86).clipped()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mods.cover." + offer.id)
    }
}

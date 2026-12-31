import SwiftUI

struct ModShelf: View {
    @Bindable var manager: ModManager
    let copy: ModCopy
    let blocked: Bool
    let available: Bool

    var body: some View {
        if manager.catalog != nil {
            let all = manager.results
            let grouped = manager.tab == .featured && !manager.filtered && manager.sort == .standard
            let rows = grouped ? all.filter { !$0.entry.component && $0.recommended } : all
            if grouped {
                let components = all.filter(\.entry.component)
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
                else { Text(copy("ui.mod.noResults")).foregroundStyle(.secondary) }
            } else { cards(rows) }
            if grouped {
                let references = all.filter { !$0.entry.component && !$0.recommended }
                if !references.isEmpty {
                    DisclosureGroup(isExpanded: $manager.showReferences) {
                        if manager.showReferences { cards(references).padding(.top, TacticalSpacing.small) }
                    } label: {
                        Label(copy("ui.mod.moreCandidates") + " · \(references.count)", systemImage: "square.stack")
                            .font(TacticalTypography.module)
                    }
                }
            }
        } else if manager.failure == nil {
            ProgressView().controlSize(.small)
        }
    }

    private func cards(_ entries: [ModOffer]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: 2), spacing: 14) {
            ForEach(entries) { item in
                ModCard(manager: manager, offer: item, copy: copy, blocked: blocked, available: available)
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
        return offer.platformSummary ?? self("ui.mod.externalInfo")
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
    @Environment(\.interfaceTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var c: TacticalColors { TacticalColors(scheme: scheme, theme: theme) }
    private var entry: ModCatalog.Entry { offer.entry }
    private var item: ModInventory.Item? { manager.inventory?[entry.installID] }
    private var expanded: Bool { manager.expanded.contains(entry.id) }
    private var level: ModCompatibility { manager.compatibility(of: offer) }
    private var direct: Bool { available && manager.canInstallDirectly(entry, online: offer.listing) }
    private var canDownload: Bool {
        guard let catalog = manager.catalog else { return false }
        return offer.canDownload(catalog, build: manager.inventory?.build)
    }
    private var label: String {
        let source = entry.bundled ? copy("ui.mod.bundled") : copy.source(offer.platform)
        return entry.category == "unknown" ? source : source + " · " + copy.category(entry.category)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ModCover(entry: entry, category: label, theme: theme, listing: offer.listing,
                     manager: manager, copy: copy)
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.name).font(TacticalTypography.value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    ModFavoriteButton(entry: entry, manager: manager, copy: copy)
                    if !entry.version.isEmpty {
                        Text(verbatim: "v\(entry.version)").font(TacticalTypography.caption).monospacedDigit().foregroundStyle(c.muted)
                    }
                }
                let text = copy.summary(offer)
                Text(text).foregroundStyle(c.text).font(TacticalTypography.body)
                    .lineLimit(expanded ? nil : 2).fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 36, alignment: .topLeading).help(text)
                metadata
                if expanded { details }
                Spacer(minLength: 1)
                TacticalDivider()
                actions
            }.padding(TacticalSpacing.panel)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { TacticalPanelMaterial(cornerRadius: TacticalSpacing.corner) }
        .clipShape(.rect(cornerRadius: TacticalSpacing.corner))
    }

    @ViewBuilder private var metadata: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(entry.author).foregroundStyle(c.muted)
            Spacer(minLength: 0)
            Text(offer.size.map { (entry.listedBytes == nil ? "" : "≈ ") + copy.size($0) } ?? copy("ui.mod.sizeUnknown"))
                .monospacedDigit().foregroundStyle(c.muted)
        }.font(TacticalTypography.caption)
        if offer.downloads != nil || offer.rank != nil || manager.history.totals[entry.id] != nil {
            TacticalActionRow {
                if let count = offer.downloads {
                    Label(offer.platform.brand + " · " + copy("ui.mod.count") + " " + count.formatted(),
                          systemImage: "arrow.down.circle")
                }
                if let rank = offer.rank {
                    Text(copy("ui.mod.likes") + " #" + String(rank))
                }
                if let local = manager.history.totals[entry.id] {
                    Text(copy("ui.mod.localCount") + " " + local.formatted())
                }
            }.font(TacticalTypography.caption).monospacedDigit()
        }
        TacticalActionRow {
            Label(copy.compatibility(level),
                  systemImage: level == .tested ? "checkmark.seal" :
                    level == .incompatible ? "exclamationmark.triangle" : "questionmark.circle")
                .foregroundStyle(level == .tested ? c.success : level == .incompatible ? c.warning : c.muted)
            Text(manager.inventory == nil ? copy("ui.mod.syncPending") : copy.status(item))
        }.font(TacticalTypography.caption)
        if offer.listing?.unavailable == true || offer.listing?.discontinued == true {
            Text(copy(offer.listing?.unavailable == true ? "ui.mod.unavailable" : "ui.mod.discontinued"))
                .font(TacticalTypography.caption).foregroundStyle(c.warning)
        }
        if let version = offer.newerVersion {
            Text(copy("ui.mod.newVersion") + " · " + version).font(TacticalTypography.caption)
        }
        if !entry.requires.isEmpty {
            Text(copy.requirements(entry, catalog: manager.catalog))
                .font(TacticalTypography.caption).foregroundStyle(c.muted)
        }
        if direct && manager.needsDownload(entry) {
            Label(copy("ui.mod.firstDownload"), systemImage: "arrow.down.circle")
                .font(TacticalTypography.caption).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var details: some View {
        TacticalDivider()
        if let listing = offer.listing, !listing.images.isEmpty {
            ModPhotoStrip(listing: listing, manager: manager, copy: copy)
        }
        ModEvidenceDetails(manager: manager, copy: copy, id: entry.id, item: item,
                           target: offer.listing?.gameBuild ?? entry.gameBuild)
        if let notes = offer.releaseNotes {
            Text(copy("ui.mod.changes") + " · " + notes.value(copy.language)).font(TacticalTypography.body)
        }
        related
        if !entry.usage.isEmpty {
            Text(copy(entry.usage)).fixedSize(horizontal: false, vertical: true).font(TacticalTypography.body)
        }
        if let release = offer.publishedAt {
            Text(copy("ui.mod.releaseDate") + " · " + release.formatted(date: .abbreviated, time: .omitted))
                .font(TacticalTypography.caption)
        }
        if let update = offer.updatedAt {
            Text(copy("ui.mod.updated") + " · " + update.formatted(date: .abbreviated, time: .omitted))
                .font(TacticalTypography.caption)
        }
        ForEach((Array(entry.requires.keys).sorted() + (entry.recommends ?? [])), id: \.self) { id in
            if let component = manager.catalog?[id] {
                TacticalActionRow {
                    TacticalLink(title: component.name + " " + (entry.requires[id] ?? component.version),
                                 destination: component.source)
                    Text(copy(entry.requires[id] == nil ? "ui.mod.optional" : "ui.mod.required"))
                        .font(TacticalTypography.caption)
                }
            }
        }
        if !entry.bundled && (entry.license == "author" || offer.platform == .nexus) {
            Text(copy(entry.license == "author" ? "ui.mod.authorOnly" : "ui.mod.nexus"))
                .font(TacticalTypography.caption).foregroundStyle(c.muted)
        }
        TacticalActionRow {
            if let author = offer.listing?.authorURL {
                TacticalLink(title: copy("ui.mod.authorPage"), destination: author)
            }
            if item == nil && !entry.bundled && level != .incompatible && manager.canOffer(entry) {
                TacticalButton(title: copy("ui.mod.fromFile"), symbol: "folder") {
                    manager.pick(entry: entry.id)
                }.disabled(blocked || manager.staged != nil)
            }
        }
    }

    @ViewBuilder private var related: some View {
        let similar = manager.recommendations.offers.filter {
            $0.id != entry.id && !$0.entry.component && $0.listing?.unavailable != true &&
            ($0.entry.author == entry.author || ($0.entry.category == entry.category && entry.category != "unknown"))
        }
        ForEach(similar.prefix(3)) { other in
            Button {
                manager.tab = .featured
                manager.query = other.entry.name
                manager.expanded.insert(other.id)
                manager.platform = nil
                manager.category = ""
                manager.filter = .all
                manager.favoritesOnly = false
            } label: {
                Text((other.entry.author == entry.author ? entry.author : copy.category(entry.category)) +
                     " · " + other.entry.name)
            }.buttonStyle(.link).font(TacticalTypography.caption)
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
                    manager.filter = .all
                    manager.favoritesOnly = false
                }
            } else if !manager.canOffer(entry) {
                Label(copy("ui.mod.depsBroken"), systemImage: "exclamationmark.triangle").font(TacticalTypography.caption)
            } else if entry.component || entry.bundled || canDownload {
                let title = copy(entry.bundled ? "ui.mod.install" : manager.live ? "ui.mod.get" : "ui.mod.download")
                TacticalButton(title: title, symbol: entry.bundled ? "plus" : "square.and.arrow.down", primary: true) {
                    if !manager.live { manager.cacheOnly(offer) }
                    else if canDownload { manager.fetch(offer, direct: direct) }
                    else { manager.fetch(entry, direct: direct) }
                }.disabled(blocked || manager.staged != nil || level == .incompatible ||
                           (entry.bundled && !available) || offer.listing?.unavailable == true)
                    .accessibilityIdentifier("mods.install." + entry.id)
                    .help(!manager.live && entry.bundled ? copy("ui.mod.offline") :
                            direct || !manager.live ? title : copy("ui.mod.reviewInstall"))
            } else {
                TacticalLink(title: copy("ui.mod.openDownload"), destination: entry.source, presentation: .secondary)
            }
            Button {
                InterfaceSound.shared.play(.card)
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                    if expanded { manager.expanded.remove(entry.id) } else { manager.expanded.insert(entry.id) }
                }
            } label: {
                Label(copy(expanded ? "ui.mod.less" : "ui.mod.details"), systemImage: expanded ? "chevron.up" : "chevron.down")
            }
            .buttonStyle(.plain).foregroundStyle(c.text).font(TacticalTypography.body)
            .accessibilityIdentifier("mods.details." + entry.id)
            if item != nil || entry.component || entry.bundled || canDownload {
                TacticalLink(title: copy(entry.bundled ? "ui.mod.project" : "ui.mod.source"), destination: entry.source)
            }
        }
    }
}

/// Original static vector thumbnails. The graph is a motif, not live telemetry.
private struct ModCover: View {
    let entry: ModCatalog.Entry
    let category: String
    let theme: InterfaceTheme
    let listing: ModListing?
    let manager: ModManager
    let copy: ModCopy

    var body: some View {
        let c = TacticalColors(scheme: .dark, theme: theme)
        ModIconCover(id: entry.id, tokenName: listing?.cover, theme: theme)
            .overlay {
                if let listing, let url = listing.thumbnail {
                    Button {
                        manager.galleryIndex = 0
                        manager.gallery = listing
                    } label: {
                        ModPhoto(listing: listing, url: url, manager: manager).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityLabel(copy("ui.mod.previewImage"))
                }
            }
            .overlay(alignment: .leading) {
                Text(category.uppercased()).font(TacticalTypography.caption.weight(.bold)).tracking(1.1)
                    .foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 5)
                    .background(.black.opacity(0.68)).overlay(alignment: .leading) { Rectangle().fill(c.accent).frame(width: 2) }
                    .padding(.leading, 16).allowsHitTesting(false)
            }
            .frame(height: 86).clipped().background(c.sidebarShadow)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mods.cover." + entry.id)
    }
}

/// Preserve the same approved drawing in the card, detail and gallery fallback.
struct ModIconCover: View {
    let id: String
    let tokenName: String?
    let theme: InterfaceTheme
    private var directorySymbol: String? {
        guard let token = tokenName, !token.contains("/") else { return nil }
        return token
    }
    private var symbol: String {
        switch id {
        case "ping": "antenna.radiowaves.left.and.right"
        case "session": "stopwatch"
        case "supplies": "cross.case"
        case "camo": "scope"
        case "hudkit": "rectangle.on.rectangle.angled"
        case "hub": "cylinder.split.1x2"
        default: directorySymbol ?? "shippingbox"
        }
    }

    var body: some View {
        let c = TacticalColors(scheme: .dark, theme: theme)
        ZStack {
            LinearGradient(colors: [c.sidebarShadow, c.sidebarHighlight, c.hud.opacity(0.45)],
                           startPoint: .leading, endPoint: .trailing)
            Canvas { ctx, size in
                var grid = Path()
                for x in stride(from: 0, to: size.width + 1, by: 15) {
                    grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height))
                }
                for y in stride(from: 0, to: size.height, by: 15) {
                    grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y))
                }
                ctx.stroke(grid, with: .color(.white.opacity(0.07)), lineWidth: 0.6)
                let center = CGPoint(x: size.width * 0.72, y: size.height / 2)
                if id == "ping" {
                    var wave = Path()
                    for i in 0...80 {
                        let x = CGFloat(i) * size.width / 80
                        let y = sin(CGFloat(i) * 1.4) * (8 + 14 * pow(cos(CGFloat(i) * 0.29), 4))
                        let p = CGPoint(x: x, y: center.y - y)
                        if i == 0 { wave.move(to: p) } else { wave.addLine(to: p) }
                    }
                    ctx.stroke(wave, with: .color(c.accent.opacity(0.43)), lineWidth: 1.4)
                } else if id == "session" {
                    for tick in 0..<60 {
                        let angle = Double(tick) * .pi / 30
                        let outer: CGFloat = 86
                        let inner: CGFloat = tick.isMultiple(of: 5) ? 62 : 76
                        var marks = Path()
                        marks.move(to: CGPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
                        marks.addLine(to: CGPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
                        ctx.stroke(marks, with: .color(c.accent.opacity(0.5)), lineWidth: tick.isMultiple(of: 5) ? 3 : 1)
                    }
                } else if id == "supplies" {
                    for row in 0..<3 {
                        for index in 0..<(8 - row * 2) {
                            let box = CGRect(x: center.x - 67 - CGFloat(index * 11),
                                             y: center.y - 23 + CGFloat(row * 18), width: 8, height: 11)
                            ctx.fill(Path(box), with: .color(c.accent.opacity(0.54 - Double(row) * 0.12)))
                        }
                    }
                } else {
                    for i in 0..<8 {
                        let x = center.x - 112 + CGFloat(i * 27)
                        var stripe = Path()
                        stripe.move(to: CGPoint(x: x - 24, y: size.height))
                        stripe.addLine(to: CGPoint(x: x + 24, y: 0))
                        ctx.stroke(stripe, with: .color(c.hud.opacity(0.19)), lineWidth: CGFloat(4 + i * 2))
                    }
                }
                for radius: CGFloat in [32, 39, 58] {
                    let ring = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                       width: radius * 2, height: radius * 2))
                    if radius == 32 { ctx.fill(ring, with: .color(c.sidebarShadow)) }
                    ctx.stroke(ring, with: .color(c.accent.opacity(radius == 32 ? 0.8 : 0.46)),
                               style: StrokeStyle(lineWidth: 1, dash: radius == 39 ? [1, 3] : []))
                }
                if let icon = ctx.resolveSymbol(id: 1) { ctx.draw(icon, at: center) }
            } symbols: {
                Image(systemName: symbol).font(.system(size: 29, weight: .medium)).foregroundStyle(c.accent).tag(1)
            }
            .accessibilityHidden(true)
        }
        .clipped()
    }
}

import SwiftUI

struct ModShelf: View {
    @Bindable var manager: ModManager
    let copy: ModCopy
    let blocked: Bool
    let available: Bool

    var body: some View {
        if let catalog = manager.catalog {
            let filtering = !manager.category.isEmpty || !manager.query.isEmpty
            let rows = catalog.items.filter {
                (filtering || ($0.role != "reference" && !$0.component)) &&
                    manager.matches($0.name, author: $0.author, section: $0.category)
            }
            if !filtering {
                let components = catalog.items.filter(\.component)
                DisclosureGroup(isExpanded: $manager.showPrerequisites) {
                    if manager.showPrerequisites { cards(components).padding(.top, TacticalSpacing.small) }
                } label: {
                    HStack(spacing: TacticalSpacing.medium) {
                        Label(copy("ui.mod.components") + " · \(components.count)", systemImage: "square.stack.3d.up")
                            .font(TacticalTypography.module)
                        Text(components.map(\.name).joined(separator: "   ·   "))
                            .font(TacticalTypography.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .accessibilityIdentifier("mods.prerequisites")
                }
            }
            if rows.isEmpty {
                Text(copy("ui.mod.noResults")).foregroundStyle(.secondary)
            } else {
                cards(rows)
            }
            if !filtering {
                let references = catalog.items.filter { $0.role == "reference" }
                DisclosureGroup(isExpanded: $manager.showReferences) {
                    if manager.showReferences { cards(references).padding(.top, TacticalSpacing.small) }
                } label: {
                    Label(copy("ui.mod.moreCandidates") + " · \(references.count)", systemImage: "square.stack")
                        .font(TacticalTypography.module)
                }
            }
        } else if manager.failure == nil {
            ProgressView().controlSize(.small)
        }
    }

    private func cards(_ entries: [ModCatalog.Entry]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14, alignment: .top)], spacing: 14) {
            ForEach(entries) { item in
                ModCard(manager: manager, entry: item, copy: copy, blocked: blocked, available: available)
            }
        }
    }
}

private struct ModCard: View {
    @Bindable var manager: ModManager
    let entry: ModCatalog.Entry
    let copy: ModCopy
    let blocked: Bool
    let available: Bool
    @Environment(\.interfaceTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var item: ModInventory.Item? {
        manager.inventory?[entry.files.isEmpty ? ModManager.referenceID(entry.id) : entry.id]
    }
    private var expanded: Bool { manager.expanded.contains(entry.id) }
    private var tested: Bool { entry.build != nil && (manager.inventory == nil || manager.inventory?.build == entry.build) }
    private var direct: Bool { available && manager.canInstallDirectly(entry) }
    private var license: String {
        if entry.bundled { return copy("ui.mod.bundled") }
        return copy(entry.license == "author" ? "ui.mod.authorOnly" : "ui.mod.nexus")
    }

    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: theme)
        VStack(alignment: .leading, spacing: 0) {
            let label = (entry.bundled ? copy("ui.mod.bundled") + " · " : "") + copy.category(entry.category)
            ModCover(entry: entry, category: label, theme: theme)
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.name).font(TacticalTypography.value).textSelection(.enabled)
                    Spacer(minLength: 4)
                    Text(verbatim: "v\(entry.version)").font(TacticalTypography.caption).monospacedDigit().foregroundStyle(c.muted)
                }
                Text(copy(entry.summary)).foregroundStyle(c.text).font(TacticalTypography.body)
                    .lineLimit(expanded ? nil : 2).fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 36, alignment: .topLeading).help(copy(entry.summary))
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.author).foregroundStyle(c.muted)
                    Spacer(minLength: 0)
                    Text(entry.displaySize.map { (entry.listedBytes == nil ? "" : "≈ ") + copy.size($0) } ?? copy("ui.mod.sizeUnknown"))
                        .monospacedDigit().foregroundStyle(c.muted)
                }.font(TacticalTypography.caption)
                TacticalActionRow {
                    Label(copy.compatibility(entry, build: manager.inventory?.build),
                          systemImage: tested ? "checkmark.seal" : "questionmark.circle")
                        .font(TacticalTypography.caption).foregroundStyle(tested ? c.success : c.muted)
                    Text(manager.inventory == nil ? copy("ui.mod.unchecked") : copy.status(item))
                        .font(TacticalTypography.caption)
                }
                if !entry.requires.isEmpty {
                    Text(copy.requirements(entry, catalog: manager.catalog))
                        .font(TacticalTypography.caption).foregroundStyle(c.muted)
                }
                if direct && manager.needsDownload(entry) {
                    Label(copy("ui.mod.firstDownload"), systemImage: "arrow.down.circle")
                        .font(TacticalTypography.caption).fixedSize(horizontal: false, vertical: true)
                }
                if expanded {
                    TacticalDivider()
                    Text(copy(entry.usage)).fixedSize(horizontal: false, vertical: true).font(TacticalTypography.body)
                    if !entry.requires.isEmpty || entry.recommends != nil {
                        ForEach((Array(entry.requires.keys).sorted() + (entry.recommends ?? [])), id: \.self) { id in
                            if let component = manager.catalog?[id] {
                                HStack {
                                    TacticalLink(title: component.name + " " + (entry.requires[id] ?? component.version),
                                                 destination: component.source)
                                    Text(copy(entry.requires[id] == nil ? "ui.mod.optional" : "ui.mod.required"))
                                        .font(TacticalTypography.caption)
                                }
                            }
                        }
                    }
                    if !entry.bundled {
                        Text(license).font(TacticalTypography.caption).foregroundStyle(c.muted)
                    }
                }
                Spacer(minLength: 1)
                TacticalDivider()
                TacticalActionRow {
                    if item != nil {
                        TacticalButton(title: copy("ui.mod.manage"), symbol: "slider.horizontal.3") {
                            manager.tab = .installed
                            manager.showComponents = entry.component
                            manager.query = ""
                            manager.category = ""
                            manager.filter = .all
                        }
                    } else if manager.canOffer(entry) {
                        let title = entry.bundled ? (direct ? "ui.mod.install" : "ui.mod.reviewInstall") :
                            entry.component ? "ui.mod.download" : "ui.mod.fromFile"
                        TacticalButton(title: copy(title), symbol: direct ? "plus" : "square.and.arrow.down", primary: entry.bundled) {
                            if entry.component || entry.bundled { manager.fetch(entry, direct: direct) }
                            else { manager.pick(entry: entry.id) }
                        }.disabled(blocked || manager.staged != nil).accessibilityIdentifier("mods.install." + entry.id)
                    } else {
                        Label(copy("ui.mod.depsBroken"), systemImage: "exclamationmark.triangle")
                            .font(TacticalTypography.caption).help(copy(entry.usage))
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
                    TacticalLink(title: copy(entry.bundled ? "ui.mod.project" : "ui.mod.source"), destination: entry.source)
                }
            }.padding(TacticalSpacing.panel)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { TacticalPanelMaterial(cornerRadius: TacticalSpacing.corner) }
        .clipShape(.rect(cornerRadius: TacticalSpacing.corner))
    }
}

/// Original static vector thumbnails. The graph is a motif, not live telemetry.
private struct ModCover: View {
    let entry: ModCatalog.Entry
    let category: String
    let theme: InterfaceTheme
    private var symbol: String {
        switch entry.id {
        case "ping": "antenna.radiowaves.left.and.right"
        case "session": "stopwatch"
        case "supplies": "cross.case"
        case "camo": "scope"
        case "feedback": "waveform"
        case "hudkit": "rectangle.on.rectangle.angled"
        case "hub": "cylinder.split.1x2"
        default: "shippingbox"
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
                if entry.id == "ping" || entry.id == "feedback" {
                    var wave = Path()
                    for i in 0...80 {
                        let x = CGFloat(i) * size.width / 80
                        let y = sin(CGFloat(i) * 1.4) * (8 + 14 * pow(cos(CGFloat(i) * 0.29), 4))
                        let p = CGPoint(x: x, y: center.y - y)
                        if entry.id == "feedback" {
                            wave.move(to: p); wave.addLine(to: CGPoint(x: x, y: center.y + y))
                        } else if i == 0 { wave.move(to: p) } else { wave.addLine(to: p) }
                    }
                    ctx.stroke(wave, with: .color(c.accent.opacity(0.43)), lineWidth: entry.id == "ping" ? 1.4 : 2.6)
                } else if entry.id == "session" {
                    for tick in 0..<60 {
                        let angle = Double(tick) * .pi / 30
                        let outer: CGFloat = 86
                        let inner: CGFloat = tick.isMultiple(of: 5) ? 62 : 76
                        var marks = Path()
                        marks.move(to: CGPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
                        marks.addLine(to: CGPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
                        ctx.stroke(marks, with: .color(c.accent.opacity(0.5)), lineWidth: tick.isMultiple(of: 5) ? 3 : 1)
                    }
                } else if entry.id == "supplies" {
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
            .overlay(alignment: .leading) {
                Text(category.uppercased()).font(TacticalTypography.caption.weight(.bold)).tracking(1.1)
                    .foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 5)
                    .background(.black.opacity(0.68)).overlay(alignment: .leading) { Rectangle().fill(c.accent).frame(width: 2) }
                    .padding(.leading, 16)
            }
        }
        .frame(height: 86).clipped().background(c.sidebarShadow)
    }
}

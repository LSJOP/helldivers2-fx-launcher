import SwiftUI

/// Use the existing page scroll view. Capture its position only on navigation,
/// not on every scroll or every frame. The anchor excludes the page banner.
struct ModListPosition: NSViewRepresentable {
    let manager: ModManager
    let ticket: Int
    @Binding var viewport: CGFloat

    final class Anchor: NSView {
        var applied = 0
        var distance: CGFloat? {
            guard let scroll = enclosingScrollView, let doc = scroll.documentView else { return nil }
            let visible = scroll.contentView.bounds
            return doc.isFlipped ? visible.minY : doc.bounds.height - visible.maxY
        }
    }

    func makeNSView(context: Context) -> Anchor {
        let anchor = Anchor()
        manager.readPosition = { [weak anchor] in anchor?.distance }
        return anchor
    }

    func updateNSView(_ anchor: Anchor, context: Context) {
        let move = anchor.applied != ticket
        anchor.applied = ticket
        guard move || viewport == 0 || viewport != anchor.enclosingScrollView?.contentSize.height else { return }
        let offset = manager.restoreOffset
        // A short tab (e.g. local import) can leave the clip view with a
        // zero scroll range until SwiftUI commits its parent layout. Wait for
        // that commit before clamping. Never correct a user's later scrolling.
        DispatchQueue.main.async { [weak anchor] in
            guard let anchor, anchor.applied == ticket, let scroll = anchor.enclosingScrollView,
                  let doc = scroll.documentView else { return }
            let clip = scroll.contentView
            if viewport != clip.bounds.height { viewport = clip.bounds.height }
            guard move else { return }
            scroll.window?.contentView?.layoutSubtreeIfNeeded()
            doc.layoutSubtreeIfNeeded()
            guard anchor.applied == ticket, anchor.enclosingScrollView === scroll else { return }
            let position = anchor.convert(anchor.bounds, to: doc)
            let start = doc.isFlipped ? position.minY : doc.bounds.height - position.maxY
            let maximum = max(0, doc.bounds.height - clip.bounds.height)
            let y = min(maximum, max(0, offset ?? (start - 24)))
            clip.scroll(to: CGPoint(x: clip.bounds.minX, y: doc.isFlipped ? y : maximum - y))
            scroll.reflectScrolledClipView(clip)
        }
    }
}

struct ModPageSize: View {
    let manager: ModManager
    let copy: ModCopy

    var body: some View {
        Picker(copy("ui.mod.perPage"), selection: Binding(get: { manager.pageSize }, set: manager.resizePages)) {
            ForEach(ModPage.sizes, id: \.self) { size in
                Text(verbatim: String(size)).tag(size)
            }
        }
        .accessibilityIdentifier("mods.page.size")
    }
}

struct ModPagination: View {
    let page: ModPage
    let manager: ModManager
    let copy: ModCopy
    @Environment(\.interfaceTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            if page.total > 1 {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        summary
                        Spacer(minLength: 0)
                        navigation
                        Spacer(minLength: 0)
                        size
                    }
                    VStack(spacing: 8) {
                        navigation
                        HStack(spacing: 16) { summary; size }
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("mods.pagination")
            }
        }
        .onChange(of: page, initial: true) { _, value in
            // A refresh or uninstall can shrink the final page. Never reset a
            // retained page while the catalog is still being loaded.
            if value.count > 0 { manager.turn(to: value.number) }
        }
    }

    private var summary: some View {
        Text(verbatim: "\(page.number) / \(page.total)  ·  \(page.count) MOD")
            .monospacedDigit().font(TacticalTypography.caption).foregroundStyle(.secondary)
            .fixedSize().accessibilityIdentifier("mods.page.summary")
    }
    private var size: some View {
        HStack(spacing: 4) {
            Text(copy("ui.mod.perPage")).font(TacticalTypography.caption).foregroundStyle(.secondary)
            ModPageSize(manager: manager, copy: copy).labelsHidden().tacticalMenuPicker()
        }.fixedSize()
    }
    private var navigation: some View {
        HStack(spacing: 5) {
            step(-1)
            ForEach(Array(page.numbers.enumerated()), id: \.element) { index, number in
                if index > 0 && number > page.numbers[index - 1] + 1 {
                    Text("…").foregroundStyle(.secondary).accessibilityHidden(true)
                }
                let active = number == page.number
                let accent = TacticalColors(scheme: scheme, theme: theme).accent
                Button { manager.turn(to: number) } label: {
                    Text(verbatim: String(number)).monospacedDigit()
                        .font(TacticalTypography.body.weight(active ? .bold : .medium))
                        .foregroundStyle(active ? accent : .primary)
                        .padding(.horizontal, 5).frame(minWidth: 30, minHeight: 30)
                        .background(active ? accent.opacity(0.14) : .clear, in: .rect(cornerRadius: 5))
                        .overlay { if active { RoundedRectangle(cornerRadius: 5).strokeBorder(accent.opacity(0.65)) } }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("mods.page." + String(number))
            }
            step(1)
        }.fixedSize()
    }

    private func step(_ delta: Int) -> some View {
        Button {
            manager.turn(to: page.number + delta)
        } label: {
            HStack(spacing: 4) {
                if delta < 0 { Image(systemName: "chevron.left") }
                Text(copy(delta < 0 ? "ui.mod.pageBack" : "ui.mod.pageNext"))
                if delta > 0 { Image(systemName: "chevron.right") }
            }
            .font(TacticalTypography.body).padding(.horizontal, 6).frame(minHeight: 32).contentShape(.rect)
        }.buttonStyle(.plain).disabled(!(1...page.total).contains(page.number + delta))
            .accessibilityIdentifier(delta < 0 ? "mods.page.previous" : "mods.page.next")
    }
}

/// Each column independently lays out its rows. Pagination changes neither
/// the underlying file order nor the displayed peer's expansion height.
struct ModInstalledColumns<Row: View>: View {
    let items: [ModInventory.Item]
    @ViewBuilder let row: (ModInventory.Item) -> Row
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(0..<2, id: \.self) { column in
                LazyVStack(spacing: 14) {
                    ForEach(stride(from: column, to: items.count, by: 2).map { items[$0] }) { item in
                        row(item)
                    }
                }.frame(minWidth: 0, maxWidth: .infinity, alignment: .top)
            }
        }
    }
}

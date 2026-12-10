import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension View {
    func tacticalHiddenScrollIndicators() -> some View {
        scrollIndicators(.hidden)
            .background(ScrollIndicatorPolicy().allowsHitTesting(false).accessibilityHidden(true))
    }
}

/// Applies the same policy to native scroll views hosted within this window.
private struct ScrollIndicatorPolicy: NSViewRepresentable {
    func makeNSView(context: Context) -> Marker { Marker() }

    func updateNSView(_ view: Marker, context: Context) {
        view.scheduleUpdate()
    }

    final class Marker: NSView {
        private var updateScheduled = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            scheduleUpdate()
        }

        override func layout() {
            super.layout()
            scheduleUpdate()
        }

        func scheduleUpdate() {
            guard !updateScheduled else { return }
            updateScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.updateScheduled = false
                guard let root = self.window?.contentView else { return }
                Self.hideScrollers(in: root)
            }
        }

        private static func hideScrollers(in view: NSView) {
            if let scroll = view as? NSScrollView {
                if scroll.hasVerticalScroller { scroll.hasVerticalScroller = false }
                if scroll.hasHorizontalScroller { scroll.hasHorizontalScroller = false }
            }
            for child in view.subviews { hideScrollers(in: child) }
        }
    }
}

/// Selected FX plus app-bundled launch resources; no user script directory is required.
struct RuntimeTargetPanel: View {
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    private var status: String {
        if state.fxSelection.selectedPath == nil { return state.t("ui.fx.choose") }
        if state.inspectingTarget { return state.t("ui.053") }
        if state.targetInspectionError != nil { return state.t("ui.041") }
        if state.targetInspection["archive_files_match"]?.boolean == true && state.targetInspection["fx_executable_present"]?.boolean == true {
            return state.t("ui.ux.files")
        }
        return state.targetInspection.isEmpty ? state.t("ui.208") : state.t("ui.ux.incomplete")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if state.fxSelection.selectedPath != nil {
                Text(state.fxVersion + " · " + state.fxStatus).font(TacticalTypography.body)
            }
            Text(status).font(TacticalTypography.caption)
            if let error = state.targetInspectionError { Text(error.message(state.languageCode)) }
            Button(state.t("ui.262")) { state.inspectTargetIfNeeded(force: true) }
                .disabled(tasks.busy || state.fxSelection.selectedPath == nil)
        }
        .padding(10).background(.primary.opacity(0.035))
        .accessibilityIdentifier("runtime.target")
    }

}

/// Draws a tinted background only, not a blur or an opacity on the card contents.
struct TacticalPanelMaterial: View {
    enum Level {
        case main, nested, reading

        var opacity: Double {
            switch self {
            case .main: 0.76
            case .nested: 0.70
            case .reading: 0.80
            }
        }
    }

    let cornerRadius: CGFloat
    var level: Level = .main
    var showsBorder = true
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let colors = TacticalColors(scheme: scheme, theme: interfaceTheme)
        let opaque = reduceTransparency || contrast == .increased
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        let fill = LinearGradient(colors: [
            colors.panelHighlight.opacity(opaque ? 1 : level.opacity),
            colors.panel.opacity(opaque ? 1 : level.opacity),
            colors.panelShade.opacity(opaque ? 1 : level.opacity)
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
        let border = colors.panelOutline.opacity(contrast == .increased ? 0.83 : 0.39)
        shape
            .fill(fill)
            .shadow(color: level == .nested ? .clear : colors.panelShadow, radius: 4, y: 2)
            .overlay { if showsBorder { shape.strokeBorder(border) } }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct TacticalDivider: View {
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        Rectangle()
            .fill(TacticalColors(scheme: scheme, theme: interfaceTheme).line.opacity(contrast == .increased ? 1 : 0.65))
            .frame(height: 1)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct TacticalSectionHeader: View {
    let number: String
    let title: String
    let symbol: String
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        HStack(spacing: TacticalSpacing.small) {
            Text(number).foregroundStyle(c.accent)
            Image(systemName: symbol).foregroundStyle(c.muted).accessibilityHidden(true)
            Text(title).foregroundStyle(c.text)
        }.font(TacticalTypography.module).accessibilityElement(children: .combine)
    }
}

struct TacticalPanel<Content: View>: View {
    let number: String
    let title: String
    let symbol: String
    @ViewBuilder let content: Content
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        VStack(alignment: .leading, spacing: TacticalSpacing.medium) {
            TacticalSectionHeader(number: number, title: title, symbol: symbol)
            TacticalDivider()
            content
        }
        .padding(TacticalSpacing.panel).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { TacticalPanelMaterial(cornerRadius: TacticalSpacing.corner) }
        .overlay(alignment: .topLeading) {
            Rectangle().fill(c.accent.opacity(0.58)).frame(width: 24, height: 2)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

enum TacticalTone { case neutral, checking, warning, error, success }

struct TacticalStatusBadge: View {
    let text: String
    var tone: TacticalTone = .neutral
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        let color = tone == .error ? c.error : tone == .warning ? c.warning : tone == .checking ? c.accent : tone == .success ? c.success : c.muted
        Label(text, systemImage: tone == .neutral ? "circle.dashed" : tone == .error ? "exclamationmark.circle" : tone == .success ? "checkmark.circle" : "clock")
            .font(TacticalTypography.caption).foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(color.opacity(0.08)).overlay(Rectangle().stroke(color.opacity(0.5), lineWidth: 1))
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct TacticalInfoRow: View {
    let title: String
    let value: String
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).foregroundStyle(c.muted).fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 6)
                Text(value).foregroundStyle(c.text).multilineTextAlignment(.trailing).fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).foregroundStyle(c.muted)
                Text(value).foregroundStyle(c.text)
            }
        }.font(TacticalTypography.body).frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            .accessibilityElement(children: .combine)
    }
}

struct TacticalWarningBanner: View {
    let text: String
    var isError = false
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        Label(text, systemImage: isError ? "exclamationmark.triangle" : "lock.shield")
            .font(TacticalTypography.caption).foregroundStyle(isError ? c.error : c.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background((isError ? c.error : c.accent).opacity(0.06))
            .overlay(alignment: .leading) { Rectangle().fill(isError ? c.error : c.accent).frame(width: 2) }
    }
}

enum TacticalControlMetrics {
    static let cardRadius: CGFloat = 12
    static let buttonRadius: CGFloat = 8
    static let buttonHeight: CGFloat = 40
    static let iconWidth: CGFloat = 16
    static let horizontalInset: CGFloat = 12
    static let border: CGFloat = 1
    static let emphasisBorder: CGFloat = 2
    static let transition: Double = 0.2
}

struct TacticalCommandFrame: Shape {
    var accentsOnly = false

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: 1, dy: 1)
        let cut: CGFloat = 12
        let arm: CGFloat = 30
        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: r.minY + (accentsOnly ? arm : cut)))
        if accentsOnly { path.addLine(to: CGPoint(x: r.minX, y: r.minY + cut)) }
        path.addLine(to: CGPoint(x: r.minX + cut, y: r.minY))
        path.addLine(to: CGPoint(x: r.minX + (accentsOnly ? arm : r.width - cut), y: r.minY))
        if accentsOnly {
            path.move(to: CGPoint(x: r.maxX, y: r.maxY - arm))
        } else {
            path.addLine(to: CGPoint(x: r.maxX, y: r.minY + cut))
        }
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - cut))
        path.addLine(to: CGPoint(x: r.maxX - cut, y: r.maxY))
        path.addLine(to: CGPoint(x: r.maxX - (accentsOnly ? arm : r.width - cut), y: r.maxY))
        if !accentsOnly {
            path.addLine(to: CGPoint(x: r.minX, y: r.maxY - cut))
            path.closeSubpath()
        }
        return path
    }
}

struct TacticalButtonStyle: ButtonStyle {
    var primary = false
    var emphasized = false
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        let surface = if !enabled { c.disabled }
            else if primary { configuration.isPressed ? c.primaryPressed : hovered ? c.primaryHover : c.yellow }
            else if configuration.isPressed { c.pressed }
            else if hovered { c.hover }
            else { emphasized ? c.selected : c.elevated }
        let fill: AnyShapeStyle
        if interfaceTheme == .annihilation, primary, enabled {
            fill = AnyShapeStyle(LinearGradient(colors: [surface, c.primaryPressed], startPoint: .top, endPoint: .bottom))
        } else {
            fill = AnyShapeStyle(surface)
        }
        let shape = RoundedRectangle(cornerRadius: TacticalControlMetrics.buttonRadius)
        return configuration.label.font(TacticalTypography.body.weight(.semibold))
            .foregroundStyle(primary && enabled ? c.ink : enabled ? c.text : c.muted)
            .padding(.horizontal, TacticalControlMetrics.horizontalInset).padding(.vertical, 8)
            .frame(minHeight: TacticalControlMetrics.buttonHeight)
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(focused || (emphasized && enabled) ? c.accent :
                                        interfaceTheme == .annihilation && primary && enabled ? c.accent.opacity(0.52) : c.line,
                                        lineWidth: focused ? TacticalControlMetrics.emphasisBorder : TacticalControlMetrics.border))
            .contentShape(shape)
            .onHover { hovered = $0 }
            .scaleEffect(configuration.isPressed && enabled && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct TacticalButton: View {
    let title: String
    let symbol: String
    var primary = false
    var loading = false
    var disabledReason: String? = nil
    var fillsWidth = false
    var emphasized = false
    var playsClick = true
    let action: () -> Void
    var body: some View {
        Button {
            if playsClick { InterfaceSound.shared.play(.click) }
            action()
        } label: {
            HStack(spacing: 8) {
                if loading { ProgressView().controlSize(.mini) }
                else { TacticalControlIcon(symbol: symbol) }
                Text(title)
            }
            .frame(maxWidth: fillsWidth ? .infinity : nil)
        }
        .buttonStyle(TacticalButtonStyle(primary: primary, emphasized: emphasized))
        .disabled(loading || disabledReason != nil)
        .help(disabledReason ?? title)
        .accessibilityLabel(title).accessibilityHint(disabledReason ?? "")
    }
}

// Keep native menu, switch and link semantics. These styles change the shared
// chrome, not how the controls open, receive keyboard focus or resolve actions.
private struct TacticalMenuChrome: ViewModifier {
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @State private var hovered = false

    func body(content: Content) -> some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        let shape = RoundedRectangle(cornerRadius: TacticalControlMetrics.buttonRadius)
        content.pickerStyle(.menu)
            .tint(enabled ? c.text : c.muted)
            .foregroundStyle(enabled ? c.text : c.muted)
            .padding(.horizontal, 8)
            .frame(minHeight: 32, alignment: .leading)
            .background(!enabled ? c.disabled : hovered ? c.hover : c.elevated, in: shape)
            .overlay(shape.strokeBorder(focused && enabled ? c.accent : c.line,
                                        lineWidth: focused && enabled ? TacticalControlMetrics.emphasisBorder : TacticalControlMetrics.border)
                .allowsHitTesting(false))
            .onHover { hovered = $0 }
    }
}

extension View {
    func tacticalMenuPicker() -> some View { modifier(TacticalMenuChrome()) }
}

private struct TacticalSwitchChrome: ViewModifier {
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var size: ControlSize
    func body(content: Content) -> some View {
        content.toggleStyle(.switch).controlSize(size).tint(TacticalColors(scheme: scheme, theme: interfaceTheme).yellow)
    }
}

extension View {
    func tacticalSwitch(size: ControlSize = .regular) -> some View {
        modifier(TacticalSwitchChrome(size: size))
    }
}

private struct TacticalControlIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .frame(width: TacticalControlMetrics.iconWidth)
            .accessibilityHidden(true)
    }
}

struct TacticalLink: View {
    let title: String
    let destination: URL
    var symbol = "arrow.up.right.square"
    var presentation: Presentation = .inline
    enum Presentation { case inline, secondary, primary }
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @State private var hovered = false

    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        if presentation == .inline {
            Link(destination: destination) {
                HStack(spacing: 6) {
                    TacticalControlIcon(symbol: symbol)
                    Text(title).underline()
                }.font(TacticalTypography.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(enabled ? c.accent : c.muted)
            .opacity(hovered && enabled && !focused ? 0.82 : 1)
            .onHover { hovered = $0 }
            .accessibilityLabel(title)
        } else {
            Link(destination: destination) {
                HStack(spacing: 8) {
                    TacticalControlIcon(symbol: symbol)
                    Text(title)
                }
            }
            .buttonStyle(TacticalButtonStyle(primary: presentation == .primary))
            .accessibilityLabel(title)
        }
    }
}

// Wrap translated actions into the next row without recreating each control's
// identity (e.g. an open channel chooser) when the available width changes.
struct TacticalActionRow<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { TacticalActionLayout().callAsFunction(content) }
}

private struct TacticalActionLayout: Layout {
    private let gap = TacticalSpacing.small

    private func placements(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        var frames: [CGRect] = []
        for item in subviews {
            let ideal = item.sizeThatFits(.unspecified)
            let itemWidth = min(ideal.width, width)
            let size = item.sizeThatFits(ProposedViewSize(width: itemWidth, height: nil))
            if x > 0 && x + itemWidth > width {
                x = 0
                y += rowHeight + gap
                rowHeight = 0
            }
            frames.append(CGRect(x: x, y: y, width: itemWidth, height: size.height))
            usedWidth = max(usedWidth, x + itemWidth)
            x += itemWidth + gap
            rowHeight = max(rowHeight, size.height)
        }
        return (frames, CGSize(width: usedWidth, height: y + rowHeight))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        placements(width: max(1, proposal.width ?? .greatestFiniteMagnitude), subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (item, frame) in zip(subviews, placements(width: max(1, bounds.width), subviews: subviews).frames) {
            item.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}

struct TacticalNavigationItem: View {
    let title: String
    let symbol: String
    var selected = false
    var shortcut: String = ""
    var compact = false
    let action: () -> Void
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isFocused) private var focused
    @State private var hovered = false

    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        let shape = RoundedRectangle(cornerRadius: 9)
        let selectionMotion: Animation? = reduceMotion ? nil : .easeInOut(duration: 0.16)
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: selected && symbol == "square.grid.2x2" ? "square.grid.2x2.fill" : symbol)
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 22).accessibilityHidden(true)
                if !compact {
                    Text(title).font(.system(size: 15, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .foregroundStyle(selected ? c.ink : c.text)
            .animation(selectionMotion, value: selected)
            .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
            .padding(.horizontal, compact ? 4 : 15).padding(.vertical, 7)
            .frame(minHeight: 42)
            .background {
                shape.fill(.white.opacity(hovered ? 0.07 : 0))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
            }
            .background {
                shape.fill(LinearGradient(colors: [c.primaryHover, c.yellow, c.sidebarGoldEnd],
                                          startPoint: .leading, endPoint: .trailing))
                    .overlay { shape.strokeBorder(c.primaryHover.opacity(0.42)) }
                    .opacity(selected ? 1 : 0)
                    .animation(selectionMotion, value: selected)
            }
            .overlay {
                shape.strokeBorder(focused ? c.primaryHover : .clear, lineWidth: 2)
            }
            .contentShape(shape)
        }
        .buttonStyle(DashboardPressStyle(showsHover: false))
        .onHover { hovered = $0 }
        .help(title + " " + shortcut)
        .accessibilityLabel(title).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Expose the bounds, not the visual drawing, from each page. A single detail
/// surface draws the existing art behind the page and the native titlebar.
struct TacticalHeroAnchorKey: PreferenceKey {
    struct Value {
        var header: Anchor<CGRect>?
        var viewport: Anchor<CGRect>?
    }

    static let defaultValue = Value()

    static func reduce(value: inout Value, nextValue: () -> Value) {
        let next = nextValue()
        if let header = next.header { value.header = header }
        if let viewport = next.viewport { value.viewport = viewport }
    }
}

extension View {
    func tacticalHeroAnchor() -> some View {
        anchorPreference(key: TacticalHeroAnchorKey.self, value: .bounds) {
            .init(header: $0)
        }
    }
}

struct TacticalHeroBackdrop: View {
    let anchors: TacticalHeroAnchorKey.Value
    let dashboard: Bool
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geometry in
            if let header = anchors.header, let viewport = anchors.viewport {
                let bounds = geometry[header]
                let margin = max(0, geometry[viewport].minY) + TacticalSpacing.page
                // Keep the true page bounds for scroll positioning, but extend the
                // art to y=0 at rest. The title/buttons still live in the safe area.
                let top = min(0, bounds.minY - margin)
                let height = max(0, bounds.maxY - top)
                let region = TacticalEffectProfile.headerRegion(in: CGSize(width: bounds.width, height: height))
                if bounds.maxY > 0 && !region.isEmpty {
                    ZStack {
                        artwork(size: region.size)
                        TacticalParticleBackground(region: .header, canvasHeight: region.height)
                    }
                    .frame(width: region.width, height: region.height)
                    .position(x: bounds.midX, y: top + region.height / 2)
                }
            }
        }
        .clipped()
    }

    @ViewBuilder private func artwork(size: CGSize) -> some View {
        let horizontalFeather = min(0.035, 22 / max(1, size.width))
        let topFeather = min(0.038, 9 / max(1, size.height))
        let bottomFeather = min(0.18, 38 / max(1, size.height))
        Group {
            if dashboard {
                TacticalColors(scheme: scheme, theme: interfaceTheme).panel
                    .overlay { SoldierBackdrop() }
            } else {
                Image(TacticalPageHeader.artwork(for: interfaceTheme))
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
            }
        }
        .mask {
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .white, location: horizontalFeather),
                .init(color: .white, location: 1 - horizontalFeather),
                .init(color: .clear, location: 1)
            ], startPoint: .leading, endPoint: .trailing)
        }
        .mask {
            LinearGradient(stops: [
                .init(color: .white.opacity(0.85), location: 0),
                .init(color: .white, location: topFeather),
                .init(color: .white, location: 1 - bottomFeather),
                .init(color: .clear, location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
    }
}

// Shared secondary-page bridge. Dashboard and first-run poster artwork are independent.
struct TacticalPageHeader: View {
    let title: String

    static func artwork(for theme: InterfaceTheme) -> String {
        theme == .annihilation ? "AnnihilationBridgeHeader" : "SuperEarthBridgeHeader"
    }

    var body: some View {
        TacticalBridgeHeaderLayout {
            Color.clear
                .overlay(alignment: .leading) {
                    Text(title)
                        .font(TacticalTypography.page)
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .background { titleScrim }
                        .accessibilityIdentifier("page.title")
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, TacticalSpacing.page)
                }
        }
        .tacticalHeroAnchor()
    }

    private var titleScrim: some View {
        EllipticalGradient(
            colors: [.black.opacity(0.42), .black.opacity(0.27), .clear],
            center: .center, startRadiusFraction: 0.32, endRadiusFraction: 0.55
        )
        .padding(.horizontal, -45)
        .padding(.vertical, -22)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct TacticalBridgeHeaderLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = max(1, proposal.width ?? 820)
        // Both source illustrations are ~3:1. Stay near that proportion from
        // compact to wide; cap height to keep controls and logs within reach.
        return CGSize(width: width, height: min(320, max(178, width / 3.65)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

// Workflow illustrations never compete with controls in a narrow content area.
struct TacticalFlowArtwork<Content: View>: View {
    let asset: String
    @ViewBuilder let content: Content
    @State private var availableWidth: CGFloat = 0
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        let controlsWidth: CGFloat = 440
        let minimumArtworkWidth: CGFloat = 168
        let reservedWidth = controlsWidth + 24 + 36
        let artWidth = min(420, availableWidth * 0.36, availableWidth - reservedWidth)
        let showArt = artWidth >= minimumArtworkWidth
        HStack(alignment: .top, spacing: 24) {
            content.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .topLeading)
            if showArt {
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 5) {
                        Rectangle().fill(c.accent).frame(width: 40, height: 3)
                        Rectangle().fill(c.line).frame(height: 1)
                        Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(c.accent)
                    }
                    Image(asset).resizable().scaledToFit().frame(width: artWidth)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(c.line, lineWidth: 1))
                    TacticalHazardBand().frame(width: 106, height: 9)
                }
                .frame(width: artWidth)
                .accessibilityHidden(true).allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                TacticalPanelMaterial(cornerRadius: 0)
                TacticalFlowBackdrop().foregroundStyle(c.accent.opacity(scheme == .dark ? 0.035 : 0.055))
                GeometryReader { geometry in
                    Color.clear
                    .onAppear { availableWidth = geometry.size.width }
                    .onChange(of: geometry.size.width) { _, width in availableWidth = width }
                }
            }
        }
        .overlay(alignment: .topLeading) {
            Rectangle().fill(c.accent.opacity(0.48)).frame(width: 58, height: 3)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// Background graphics are decorative and carry no state or interaction.
private struct TacticalFlowBackdrop: View {
    var body: some View {
        Canvas { context, size in
            for index in 0..<7 {
                let x = CGFloat(index) * 105
                var path = Path(); path.move(to: CGPoint(x: x, y: size.height)); path.addLine(to: CGPoint(x: x + size.height * 0.55, y: 0))
                context.stroke(path, with: .foreground, lineWidth: 1)
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct TacticalHazardBand: View {
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Canvas { context, size in
            let color = TacticalColors(scheme: scheme, theme: interfaceTheme).accent
            for index in 0..<18 {
                let x = CGFloat(index) * 16
                var path = Path(); path.move(to: CGPoint(x: x, y: size.height)); path.addLine(to: CGPoint(x: x + 6, y: 0)); path.addLine(to: CGPoint(x: x + 13, y: 0)); path.addLine(to: CGPoint(x: x + 7, y: size.height)); path.closeSubpath()
                context.fill(path, with: .color(color))
            }
        }.clipped().accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct TacticalFlowFooter: View {
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                TacticalHazardBand().frame(width: 132, height: 13)
                Rectangle().fill(c.accent).frame(width: 92, height: 3)
                Rectangle().fill(c.line).frame(width: 148, height: 1)
            }
            Image(systemName: "shield.lefthalf.filled").font(.system(size: 23, weight: .bold)).foregroundStyle(c.accent)
            Rectangle().fill(c.line).frame(maxWidth: .infinity).frame(height: 1)
        }.padding(.top, 12).accessibilityHidden(true).allowsHitTesting(false)
    }
}

// Decorative marks are independent of the workflow's actual state.
struct TacticalFlowMark: View {
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { _ in
                Rectangle().fill(c.accent).frame(width: 12, height: 5).rotationEffect(.degrees(-25))
            }
            Rectangle().fill(c.line).frame(height: 1)
            Image(systemName: "shield.lefthalf.filled").font(.system(size: 11)).foregroundStyle(c.accent)
        }
        .frame(maxWidth: 180)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct TacticalFlowStep: View {
    let number: String
    let title: String
    let symbol: String
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        HStack(spacing: 12) {
            Text(verbatim: number).font(TacticalTypography.log).foregroundStyle(c.accent).accessibilityHidden(true)
            Image(systemName: symbol).frame(width: 22).foregroundStyle(c.accent).accessibilityHidden(true)
            Text(title).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
    }
}

struct TacticalMetric: View {
    let title: String
    let value: String
    var detail: String? = nil
    let symbol: String
    var minimumHeight: CGFloat = 64
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 21)).foregroundStyle(c.accent).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(TacticalTypography.caption).foregroundStyle(c.muted)
                Text(value).font(TacticalTypography.body.weight(.semibold)).foregroundStyle(c.text)
                if let detail { Text(detail).font(TacticalTypography.caption).foregroundStyle(c.muted) }
            }
        }.padding(14).frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: .leading)
            .background { TacticalPanelMaterial(cornerRadius: 5, level: .nested) }
            .accessibilityElement(children: .combine)
    }
}

// Presentation of existing evidence only. File presence never becomes runtime health.
@MainActor enum TacticalEvidence {
    static func dependency(_ value: String, _ state: AppState) -> String {
        switch value {
        case "running_bridge": return state.t("ui.167")
        case "file_present_unverified": return state.t("ui.126")
        case "missing": return state.t("ui.210")
        case "invalid": return state.t("ui.127")
        default: return state.t("ui.368")
        }
    }
    static func name(_ name: String, _ state: AppState) -> String {
        switch name {
        case "Game components": return state.t("ui.135")
        case "FX runtime": return state.t("ui.122")
        case "gvproxy runtime": return state.t("ui.387")
        case "SSH connection": return state.t("ui.287")
        case "Multiplayer": return state.t("ui.191")
        default: return name
        }
    }
}

/// Keeps complete rows across the proposed width; never reserves empty grid slots.
struct TacticalAdaptiveLayout: Layout {
    static let compactWidth: CGFloat = 760
    var minimumWidth: CGFloat
    var maximumColumns: Int
    var fillsPartialRows = true
    var compactColumns: Int? = nil
    private let gap: CGFloat = 12
    private func columns(_ width: CGFloat, count: Int) -> Int {
        let limit = width < Self.compactWidth ? compactColumns ?? maximumColumns : maximumColumns
        let n = min(count, limit, max(1, Int((width + gap) / (minimumWidth + gap))))
        if count == 4 && n == 3 { return 2 }
        if count == 5 && n == 4 { return 3 }
        if count == 6 && n > 3 && n < 6 { return 3 }
        return max(1, n)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 700
        let cols = columns(width, count: subviews.count)
        var height: CGFloat = 0
        for start in stride(from: 0, to: subviews.count, by: cols) {
            let row = start..<min(start+cols, subviews.count)
            let usedColumns = fillsPartialRows ? row.count : cols
            let w = (width - gap * CGFloat(usedColumns - 1)) / CGFloat(usedColumns)
            let h = row.map { subviews[$0].sizeThatFits(ProposedViewSize(width: w, height: nil)).height }.max() ?? 0
            height += h + (start == 0 ? 0 : gap)
        }
        return CGSize(width: width, height: height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cols = columns(bounds.width, count: subviews.count)
        var y = bounds.minY
        for start in stride(from: 0, to: subviews.count, by: cols) {
            let row = start..<min(start+cols, subviews.count)
            let w = (bounds.width-gap*CGFloat(row.count-1))/CGFloat(row.count)
            let h = row.map { subviews[$0].sizeThatFits(ProposedViewSize(width: w, height: nil)).height }.max() ?? 0
            for i in row {
                subviews[i].place(at: CGPoint(x: bounds.minX+CGFloat(i-start)*(w+gap), y: y), anchor: .topLeading, proposal: ProposedViewSize(width: w, height: h))
            }
            y += h+gap
        }
    }
}

// Every page refresh uses the same read-only snapshot transaction as Dashboard / Cmd-R.
struct TacticalRefreshButton: View {
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    var body: some View {
        HStack {
            Spacer(minLength: 0)
            TacticalButton(title: state.t("ui.262"), symbol: "arrow.clockwise",
                           loading: state.refreshing,
                           disabledReason: tasks.busy ? state.t("ui.016") : nil) {
                state.refresh()
            }
            .help(state.t("ui.263"))
            .accessibilityIdentifier("refresh")
        }
    }
}

// Presentation of the bounded snapshot only; missing runtime probes never become health.
enum InspectionStatus {
    case unchecked, checking, normal, action, failed, uncertain
    var tone: TacticalTone {
        switch self {
        case .unchecked, .uncertain: return .neutral
        case .checking: return .checking
        case .normal: return .success
        case .action: return .warning
        case .failed: return .error
        }
    }
    @MainActor func title(_ state: AppState) -> String {
        switch self {
        case .unchecked: return state.t("ui.208")
        case .checking: return state.t("ui.053")
        case .normal: return state.t("ui.206")
        case .action: return state.t("ui.006")
        case .failed: return state.t("ui.050")
        case .uncertain: return state.t("ui.041")
        }
    }
    static func dependency(_ raw: String?) -> Self {
        switch raw {
        case nil: return .unchecked
        case "running_bridge": return .normal
        case "missing", "invalid": return .action
        default: return .uncertain
        }
    }
}


struct GUIActionFeedback: View {
    @ObservedObject var state: AppState
    let methods: [String]
    private var record: GUIOperationRecord? { state.guiRecords.values.filter { $0.target == state.runtimeRoot && methods.contains($0.method) }.max { $0.startedAt < $1.startedAt } }
    var body: some View {
        if let record {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    if record.status == .running { ProgressView().controlSize(.small) }
                    Text(GUIAction(rawValue: record.method).map { state.t($0.labelKey) } ?? record.method).font(TacticalTypography.body.weight(.semibold))
                    TacticalStatusBadge(text: record.status.title(state), tone: record.status == .succeeded ? .success : record.error == nil ? .neutral : .error)
                    Spacer()
                    if record.status == .running { Button(state.t("ui.037")) { state.tasks.cancel() } }
                }
                if let error = record.error {
                    Text(error.message(state.languageCode)).font(TacticalTypography.body)
                    if AppState.credentialErrorCodes.contains(error.code) {
                        Button(state.t("ui.271")) { state.openCredentialSettings() }
                    }
                }
                Button(state.t("ui.380")) { state.selection = .logs }
            }.padding(14).background(.primary.opacity(0.035))
        }
    }
}

extension GUIOperationStatus {
    @MainActor func title(_ state: AppState) -> String {
        switch self {
        case .idle: return state.t("ui.216")
        case .running: return state.t("ui.281")
        case .succeeded: return state.t("ui.325")
        case .failed: return state.t("ui.125")
        case .cancelled: return state.t("ui.039")
        case .timedOut: return state.t("ui.359")
        }
    }
}

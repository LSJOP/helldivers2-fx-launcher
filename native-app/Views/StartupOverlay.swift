import SwiftUI

/// Resolve anchors in the overlay's coordinate space every time the scroll view,
/// split view or adaptive layout moves. Only the active step contributes anchors.
struct TourAnchors: PreferenceKey {
    static let defaultValue: [Anchor<CGRect>] = []
    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) {
        value.append(contentsOf: nextValue())
    }
}

private struct TourTarget: ViewModifier {
    let target: TourStep
    @Environment(\.tourStep) private var active

    func body(content: Content) -> some View {
        content.transformAnchorPreference(key: TourAnchors.self, value: .bounds) { anchors, rect in
            if active == target { anchors.append(rect) }
        }
    }
}

extension View {
    func tourTarget(_ target: TourStep) -> some View { modifier(TourTarget(target: target)) }
}

struct StartupOverlay: View {
    let welcome: StartupPresentation
    let language: String
    let needsFXUpdate: Bool
    let anchors: [Anchor<CGRect>]
    @Environment(\.interfaceTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @State private var bubbleHeight: CGFloat = 185
    @State private var newsHeight: CGFloat = 300
    @AccessibilityFocusState private var focused: Bool
    @FocusState private var keyboardFocus: Bool

    private var colors: TacticalColors { TacticalColors(scheme: scheme, theme: theme) }
    private func t(_ key: String) -> String { NativeStrings.text(key, language: language) }

    var body: some View {
        GeometryReader { proxy in
            let bounds = CGRect(origin: .zero, size: proxy.size)
            ZStack {
                switch welcome.presented {
                case .guide(let step):
                    let target = anchors.map { proxy[$0] }.reduce(CGRect.null) { $0.union($1) }
                        .insetBy(dx: -6, dy: -5).intersection(bounds.insetBy(dx: 4, dy: 4))
                    spotlight(target, bounds: bounds)
                    bubble(step)
                        .frame(width: min(408, bounds.width - 32))
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bubbleHeight = $0 }
                        .position(Self.position(target, in: bounds, height: bubbleHeight))
                case let .news(previous, entries):
                    Color.black.opacity(0.58)
                    if let current = entries.first {
                        news(previous, current: current, entries: entries, viewport: proxy.size)
                    }
                case nil: EmptyView()
                }
            }
            .frame(width: bounds.width, height: bounds.height)
            .contentShape(.rect)
            .font(TacticalTypography.body)
            .foregroundStyle(colors.text)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .onChange(of: welcome.step, initial: true) { focused = true }
        }
        .ignoresSafeArea(.container, edges: .top)
        // Mouse and accessibility isolation do not move the keyboard focus
        // out of the underlying split view. Route cancellation to this overlay.
        .focusable()
        .focusEffectDisabled()
        .focused($keyboardFocus)
        .task { keyboardFocus = true }
        .onKeyPress(.escape) {
            welcome.dismiss()
            return .handled
        }
        .onExitCommand { welcome.dismiss() }
    }

    private func spotlight(_ target: CGRect, bounds: CGRect) -> some View {
        ZStack {
            Path { path in
                path.addRect(bounds)
                if !target.isEmpty {
                    path.addRoundedRect(in: target, cornerSize: CGSize(width: 11, height: 11))
                }
            }.fill(.black.opacity(0.62), style: FillStyle(eoFill: true))
            if !target.isEmpty {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(colors.accent, lineWidth: 2)
                    .frame(width: target.width, height: target.height)
                    .position(x: target.midX, y: target.midY)
                    .shadow(color: colors.accent.opacity(0.3), radius: 6)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    static func position(_ target: CGRect, in bounds: CGRect, height: CGFloat) -> CGPoint {
        guard !target.isEmpty else { return CGPoint(x: bounds.midX, y: bounds.midY) }
        let clearance = height / 2 + 16
        let below = bounds.maxY - target.maxY >= target.minY - bounds.minY
        let y = below ? target.maxY + clearance : target.minY - clearance
        let x = min(bounds.maxX - 220, max(bounds.minX + 220, target.midX))
        return CGPoint(x: x, y: max(bounds.minY + clearance, min(bounds.maxY - clearance, y)))
    }

    private func bubble(_ step: TourStep) -> some View {
        let last = step == .launch
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Text(verbatim: "\(step.rawValue + 1) / \(TourStep.allCases.count)")
                    .font(TacticalTypography.caption.monospacedDigit()).foregroundStyle(colors.accent)
                HStack(spacing: 4) {
                    ForEach(TourStep.allCases, id: \.self) { segment in
                        Capsule().fill(segment.rawValue <= step.rawValue ? colors.accent : colors.line)
                            .frame(height: 3)
                    }
                }.accessibilityHidden(true)
                Button(t("ui.guide.skip"), action: welcome.dismiss)
                    .buttonStyle(.plain).foregroundStyle(colors.text)
                    .padding(.leading, 6).keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("guide.skip")
            }
            ZStack(alignment: .leading) {
                VStack(alignment: .leading, spacing: 7) {
                    Label(t(step.copy.title), systemImage: step.symbol)
                        .font(TacticalTypography.value).foregroundStyle(colors.accent)
                        .accessibilityAddTraits(.isHeader).accessibilityFocused($focused)
                    Text(t(step.copy.body))
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    if needsFXUpdate && (step == .graphics || step == .metalFX) {
                        Text(t("ui.fx.upgrade")).foregroundStyle(colors.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if step == .fx, let url = URL(string: "https://github.com/fxgl/steamac/releases") {
                        Link(destination: url) {
                            Label(t("ui.guide.download"), systemImage: "arrow.up.right.square")
                                .foregroundStyle(colors.accent).font(TacticalTypography.body.weight(.semibold))
                        }
                    }
                }.id(step).transition(.opacity)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: step)
            HStack(spacing: 10) {
                TacticalButton(title: t("ui.guide.back"), symbol: "chevron.left") { welcome.move(back: true) }
                    .disabled(step == .fx).accessibilityIdentifier("guide.back")
                Spacer()
                TacticalButton(title: t(last ? "ui.guide.finish" : "ui.guide.next"),
                               symbol: last ? "checkmark" : "chevron.right", primary: true) { welcome.move() }
                    .keyboardShortcut(.defaultAction).accessibilityIdentifier("guide.next")
            }
        }
        .padding(18)
        .background { surface }
    }

    private var surface: some View {
        let shape = RoundedRectangle(cornerRadius: TacticalControlMetrics.cardRadius, style: .continuous)
        return shape.fill(colors.panel)
            .overlay { shape.strokeBorder(colors.panelOutline.opacity(0.74)) }
            .shadow(color: .black.opacity(0.28), radius: 22, y: 8)
    }

    private func news(_ previous: LauncherRun?, current: ReleaseNotes,
                      entries: [ReleaseNotes], viewport: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 34)).foregroundStyle(colors.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(format: t("ui.news.title"), "v" + current.release.version))
                        .font(.title2.bold()).accessibilityAddTraits(.isHeader).accessibilityFocused($focused)
                    Text(previous.map { String(format: t("ui.news.previous"), "v" + $0.version) }
                         ?? t("ui.news.legacy")).foregroundStyle(colors.muted)
                }
            }
            TacticalDivider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(entries) { note in
                        if note.id != current.id {
                            Text(verbatim: "v" + note.release.version)
                                .font(TacticalTypography.module).foregroundStyle(colors.muted)
                        }
                        ForEach(note.groups) { group in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(t(group.kind.title))
                                    .font(TacticalTypography.caption.weight(.bold))
                                    .foregroundStyle(group.kind == .important ? colors.warning : colors.accent)
                                    .padding(.horizontal, 9).padding(.vertical, 4)
                                    .background(colors.accent.opacity(0.10), in: .capsule)
                                    .frame(minWidth: language.hasPrefix("zh") ? 64 : 96, alignment: .leading)
                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(group.changes) { change in
                                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                                            Text("•").foregroundStyle(colors.accent).accessibilityHidden(true)
                                            Text(t(change.key))
                                                .fixedSize(horizontal: false, vertical: true).lineSpacing(3)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { newsHeight = $0 }
            }
            .frame(height: min(ceil(newsHeight), 340, viewport.height - 248))
            .scrollBounceBehavior(.basedOnSize)
            TacticalDivider()
            HStack {
                TacticalButton(title: t("ui.news.full"), symbol: "arrow.up.right.square") {
                    openURL(current.url)
                }.accessibilityIdentifier("news.full")
                Spacer()
                TacticalButton(title: t("ui.news.close"), symbol: "checkmark", primary: true, action: welcome.dismiss)
                    .keyboardShortcut(.cancelAction).accessibilityIdentifier("news.close")
            }
        }
        .padding(24)
        .frame(width: min(viewport.width - 56, 568))
        .background { surface }
    }
}

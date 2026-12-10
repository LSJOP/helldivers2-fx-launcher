import SwiftUI
import AppKit

struct TacticalEyebrow: View {
    let text: String
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Text(text).font(TacticalTypography.log.weight(.semibold)).tracking(1.4)
            .foregroundStyle(TacticalColors(scheme: scheme, theme: interfaceTheme).muted)
    }
}

// Original vector geometry. A static identity graphic, never network/game telemetry.
struct TacticalGlobe: View {
    var chinese = false
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        Canvas { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let radius = min(size.width, size.height) * 0.34
            // Fine drafting grid, clipped to this graphic's own bounds.
            var grid = Path()
            for x in stride(from: CGFloat(0), to: size.width, by: 22) {
                grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: CGFloat(0), to: size.height, by: 22) {
                grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(c.line.opacity(0.25)), lineWidth: 0.5)
            let earth = CGRect(x: center.x-radius, y: center.y-radius, width: radius*2, height: radius*2)
            context.fill(Path(ellipseIn: earth), with: .color(c.accent.opacity(0.07)))
            context.stroke(Path(ellipseIn: earth), with: .color(c.accent), lineWidth: 1.5)
            for ratio in [0.35, 0.7] {
                context.stroke(Path(ellipseIn: CGRect(x: center.x-radius*ratio, y: center.y-radius, width: radius*ratio*2, height: radius*2)), with: .color(c.accent.opacity(0.45)), lineWidth: 0.7)
            }
            for ratio in [-0.5, 0.0, 0.5] {
                let half = radius * sqrt(1-ratio*ratio)
                context.stroke(Path(ellipseIn: CGRect(x: center.x-half, y: center.y+radius*ratio-radius*0.12, width: half*2, height: radius*0.24)), with: .color(c.accent.opacity(0.4)), lineWidth: 0.7)
            }
            // An original angular landmass silhouette, not traced game artwork.
            var land = Path()
            let points: [CGPoint] = [CGPoint(x: -0.50,y: -0.54),CGPoint(x: -0.12,y: -0.67),CGPoint(x: 0.12,y: -0.42),CGPoint(x: -0.04,y: -0.16),CGPoint(x: 0.22,y: 0.02),CGPoint(x: 0.06,y: 0.30),CGPoint(x: -0.06,y: 0.61),CGPoint(x: -0.27,y: 0.30),CGPoint(x: -0.34,y: 0.02),CGPoint(x: -0.65,y: -0.13)]
            land.addLines(points.map { CGPoint(x: center.x+$0.x*radius,y: center.y+$0.y*radius) }); land.closeSubpath()
            context.fill(land, with: .color(c.accent.opacity(0.35)))
            let orbit = CGRect(x: center.x-radius*1.35,y: center.y-radius*1.35,width:radius*2.7,height:radius*2.7)
            context.stroke(Path(ellipseIn: orbit), with: .color(c.accent.opacity(0.4)), style: StrokeStyle(lineWidth: 0.7, dash: [4,6]))
            for degrees in stride(from: 0, to: 360, by: 15) {
                let angle = Double(degrees) * .pi / 180
                let a = radius * 1.43, b = radius * (degrees % 90 == 0 ? 1.58 : 1.48)
                var tick = Path(); tick.move(to: CGPoint(x: center.x+cos(angle)*a,y:center.y+sin(angle)*a))
                tick.addLine(to: CGPoint(x:center.x+cos(angle)*b,y:center.y+sin(angle)*b))
                context.stroke(tick, with: .color(c.accent.opacity(0.7)), lineWidth: 1)
            }
            // Wing-like industrial bars carry the old emblem's horizontal rhythm.
            for side in [-1.0,1.0] {
                for row in 0..<3 {
                    let x = center.x+side*radius*1.72
                    let y = center.y+CGFloat(row-1)*12
                    var bar = Path();bar.move(to:CGPoint(x:x,y:y));bar.addLine(to:CGPoint(x:x+side*CGFloat(26-row*6),y:y))
                    context.stroke(bar,with:.color(c.accent),lineWidth:4)
                }
            }
        }
        .overlay(alignment: .topLeading) { TacticalEyebrow(text: "SE / 01").padding(10) }
        .overlay(alignment: .bottomTrailing) { TacticalEyebrow(text: chinese ? "超级地球" : "SUPER EARTH").padding(10) }
        .accessibilityHidden(true)
    }
}

// Width comes from the proposed content region, so language does not choose a layout.
struct TacticalStatusLayout: Layout {
    private let gap: CGFloat = 12
    private func columns(_ width: CGFloat) -> Int { width >= 700 ? 3 : width >= 440 ? 2 : 1 }
    private func itemWidth(_ index: Int, count: Int, width: CGFloat, columns: Int) -> CGFloat {
        if columns == 2 && index == count - 1 && index % columns == 0 { return width }
        return (width - gap * CGFloat(columns - 1)) / CGFloat(columns)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 700
        let cols = columns(width)
        var height: CGFloat = 0
        for start in stride(from: 0, to: subviews.count, by: cols) {
            let rowHeight = (start..<min(start + cols, subviews.count)).map { i in
                subviews[i].sizeThatFits(ProposedViewSize(width: itemWidth(i, count: subviews.count, width: width, columns: cols), height: nil)).height
            }.max() ?? 0
            height += rowHeight + (start == 0 ? 0 : gap)
        }
        return CGSize(width: width, height: height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cols = columns(bounds.width)
        let cellWidth = (bounds.width-gap*CGFloat(cols-1))/CGFloat(cols)
        var y = bounds.minY
        for start in stride(from: 0, to: subviews.count, by: cols) {
            let row = start..<min(start+cols, subviews.count)
            let height = row.map { i in
                subviews[i].sizeThatFits(ProposedViewSize(width: itemWidth(i, count: subviews.count, width: bounds.width, columns: cols), height: nil)).height
            }.max() ?? 0
            for i in row {
                subviews[i].place(at: CGPoint(x: bounds.minX + CGFloat(i % cols)*(cellWidth+gap), y: y), anchor: .topLeading,
                                 proposal: ProposedViewSize(width: itemWidth(i, count: subviews.count, width: bounds.width, columns: cols), height: height))
            }
            y += height + gap
        }
    }
}

// Reserved for a separately licensed, standalone soldier asset. Never uses a UI screenshot.
struct SoldierBackdrop: View {
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
        let blend = scheme == .light ? c.background : c.panel
        GeometryReader { geometry in
            if interfaceTheme == .annihilation, let art = LocalThemeArtwork.image("hero_battle.png") {
                // One transition over the image's own dark left side. The opacity floor is
                // in image space, not a title-area width or a second dark overlay.
                Image(nsImage: art).resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topTrailing)
                    .clipped()
                    .mask(LinearGradient(stops: [
                        .init(color: .white.opacity(0.05), location: 0),
                        .init(color: .white.opacity(0.22), location: 0.22),
                        .init(color: .white.opacity(0.72), location: 0.43),
                        .init(color: .white, location: 0.61)
                    ], startPoint: .leading, endPoint: .trailing))
            } else {
                // Preserve the existing black/gold and redistribution-safe fallback rendering.
                Image(interfaceTheme.hero).resizable()
                    .id(interfaceTheme)
                    .transition(.opacity)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: geometry.size.height * (interfaceTheme == .superEarth ? 1672 / 941 : 2172 / 724), height: geometry.size.height)
                    .mask(LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .white, location: 0.48),
                        .init(color: .white, location: 1)
                    ], startPoint: .leading, endPoint: .trailing))
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .trailing)
                    .overlay(LinearGradient(stops: [
                        .init(color: blend.opacity(0.94), location: 0),
                        .init(color: blend.opacity(scheme == .dark ? 0.70 : 0.50), location: 0.25),
                        .init(color: blend.opacity(scheme == .dark ? 0.08 : 0.05), location: 0.62),
                        .init(color: .clear, location: 0.82)
                    ], startPoint: .leading, endPoint: .trailing))
                    .overlay(LinearGradient(stops: [
                        .init(color: .clear, location: 0.60),
                        .init(color: blend.opacity(scheme == .dark ? 0.35 : 0.08), location: 0.83),
                        .init(color: blend.opacity(scheme == .dark ? 1 : 0.28), location: 1)
                    ], startPoint: .top, endPoint: .bottom))
                    .clipped()
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

// Decoration is static, noninteractive, and remains behind all operational cards.
struct TacticalHUDBackdrop: View {
    let colors: TacticalColors
    var body: some View {
        Group {
            if colors.theme == .annihilation, let hud = LocalThemeArtwork.image("hud_grid.svg") {
                GeometryReader { size in
                    Image(nsImage: hud).resizable().scaledToFill()
                        .frame(width: size.size.width, height: size.size.height).clipped()
                }
            } else { nativeGrid }
        }
        .overlay(alignment: .bottomTrailing) {
            Group {
                if colors.theme == .annihilation {
                    if let emblem = LocalThemeArtwork.image("super_earth_emblem.png") {
                        Image(nsImage: emblem).renderingMode(.template).resizable().scaledToFit()
                            .foregroundStyle(colors.hud)
                    } else { RedCommandInsignia().fill(colors.hud).aspectRatio(1, contentMode: .fit) }
                } else {
                    Image("SidebarSuperEarthEmblem").renderingMode(.template).resizable().scaledToFit()
                        .foregroundStyle(colors.hud)
                }
            }
            .opacity(0.06).frame(width: 210, height: 195).padding(28)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private var nativeGrid: some View {
        Canvas { context, size in
            let step: CGFloat = 36
            var grid = Path()
            for x in stride(from: step, to: size.width, by: step) {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: step, to: size.height, by: step) {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(colors.hud.opacity(0.065)), lineWidth: 0.6)
            var marks = Path()
            for p in [CGPoint(x: 36, y: 36), CGPoint(x: size.width - 36, y: size.height - 36)] {
                marks.move(to: CGPoint(x: p.x - 5, y: p.y)); marks.addLine(to: CGPoint(x: p.x + 5, y: p.y))
                marks.move(to: CGPoint(x: p.x, y: p.y - 5)); marks.addLine(to: CGPoint(x: p.x, y: p.y + 5))
            }
            context.stroke(marks, with: .color(colors.hud.opacity(0.13)), lineWidth: 0.8)
        }
    }
}

struct InterfaceThemeCard: View {
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.interfaceTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DashboardCardTitle(title: state.t("ui.theme.title"), symbol: "paintpalette")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    ForEach(InterfaceTheme.allCases) { themeButton($0).frame(minWidth: 160, maxWidth: .infinity) }
                }
                VStack(spacing: 10) {
                    ForEach(InterfaceTheme.allCases) { themeButton($0) }
                }
            }
            DashboardDivider()
            effectControls
        }
        .modifier(DashboardSurface(inset: 14))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dashboard.interfaceTheme")
    }

    private typealias Control = TacticalVisualEffectTuning.Control

    private var effectControls: some View {
        let colors = TacticalColors(scheme: scheme, theme: theme)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(state.t("ui.theme.effects.title"), systemImage: "sparkles")
                    .font(TacticalTypography.caption.weight(.semibold))
                    .foregroundStyle(colors.muted)
                Spacer(minLength: 0)
                Button(state.t("ui.theme.effects.reset"), action: state.resetVisualEffectTuning)
                    .buttonStyle(.borderless)
                    .disabled(state.visualEffectTuning == .defaults)
                    .accessibilityIdentifier("settings.visualEffects.reset")
            }
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    borderFlowToggle
                    VStack(spacing: 4) {
                        tuningSlider(.borderBrightness)
                        tuningSlider(.borderSpeed)
                    }
                    .disabled(!state.dynamicBorderEnabled)
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    particlesToggle
                    VStack(spacing: 4) {
                        tuningSlider(.particleDensity)
                        tuningSlider(.particleSpeed)
                        tuningSlider(.particleSize)
                    }
                    .disabled(!state.backgroundParticlesEnabled)
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(TacticalTypography.caption)
        .tint(colors.accent)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dashboard.visualEffects")
    }

    private func tuningTitle(_ control: Control) -> String {
        switch control {
        case .borderBrightness: return state.t("ui.theme.effects.borderBrightness")
        case .borderSpeed: return state.t("ui.theme.effects.borderSpeed")
        case .particleDensity: return state.t("ui.theme.effects.particleDensity")
        case .particleSpeed: return state.t("ui.theme.effects.particleSpeed")
        case .particleSize: return state.t("ui.theme.effects.particleSize")
        }
    }

    private func tuningSlider(_ control: Control) -> some View {
        let title = tuningTitle(control)
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(title)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Text(state.visualEffectTuning[control], format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .fixedSize()
                    .accessibilityHidden(true)
            }
            Slider(value: Binding(get: { state.visualEffectTuning[control] },
                                  set: { state.setVisualEffectTuning(control, value: $0) }),
                   in: control.range, step: 0.05) {
                Text(title)
            }
            .labelsHidden()
            .controlSize(.small)
            .accessibilityLabel(title)
            .accessibilityIdentifier("settings.visualEffects." + control.rawValue)
        }
    }

    private var borderFlowToggle: some View {
        Toggle(state.t("ui.theme.effects.border"), isOn: Binding(
            get: { state.dynamicBorderEnabled }, set: state.setDynamicBorderEnabled))
            .tacticalSwitch(size: .small)
            .accessibilityIdentifier("dashboard.visualEffects.border")
    }

    private var particlesToggle: some View {
        Toggle(state.t("ui.theme.effects.particles"), isOn: Binding(
            get: { state.backgroundParticlesEnabled }, set: state.setBackgroundParticlesEnabled))
            .tacticalSwitch(size: .small)
            .accessibilityIdentifier("dashboard.visualEffects.particles")
    }

    private func themeButton(_ choice: InterfaceTheme) -> some View {
        let active = theme == choice
        let colors = TacticalColors(scheme: scheme, theme: theme)
        let sample = TacticalColors(scheme: .dark, theme: choice)
        let silhouette = RoundedRectangle(cornerRadius: 8)
        return Button {
            state.selectInterfaceTheme(choice)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                GeometryReader { size in
                    ZStack(alignment: .topTrailing) {
                        if let preview = choice.previewImage {
                            Image(nsImage: preview).resizable().scaledToFit()
                                .frame(width: size.size.width, height: size.size.height)
                                .background(sample.sidebar)
                        } else {
                            LinearGradient(colors: [sample.sidebar, sample.panel, sample.hud.opacity(0.66)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                        }
                        if active {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(colors.yellow)
                                .padding(6).background(.black.opacity(0.7), in: Circle()).padding(5)
                        }
                    }
                }
                .modifier(ThemePreviewGeometry(usesFullArt: LocalThemeArtwork.active))
                .clipShape(RoundedRectangle(cornerRadius: 5))
                Text(state.t(choice.titleKey)).font(TacticalTypography.body.weight(.semibold))
                    .foregroundStyle(colors.text)
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { TacticalPanelMaterial(cornerRadius: 8, level: .nested, showsBorder: false) }
            .overlay(silhouette.strokeBorder(active ? colors.accent : colors.line, lineWidth: active ? 1.5 : 1))
            .contentShape(silhouette)
        }
        .buttonStyle(DashboardPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.t(choice.titleKey))
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : [.isButton])
        .accessibilityIdentifier("dashboard.theme.\(choice.rawValue)")
    }
}

private struct ThemePreviewGeometry: ViewModifier {
    let usesFullArt: Bool
    func body(content: Content) -> some View {
        if usesFullArt { content.aspectRatio(3, contentMode: .fit) }
        else { content.frame(height: 64) }
    }
}

/// Original geometric badge for the red theme, not a trace of a game insignia.
struct RedCommandInsignia: Shape {
    func path(in rect: CGRect) -> Path {
        func project(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        return Path { p in
            p.move(to: project(0.50, 0.02)); p.addLine(to: project(0.94, 0.23))
            p.addLine(to: project(0.84, 0.71)); p.addLine(to: project(0.50, 0.98))
            p.addLine(to: project(0.16, 0.71)); p.addLine(to: project(0.06, 0.23)); p.closeSubpath()
        }.strokedPath(StrokeStyle(lineWidth: max(1, rect.width * 0.039), lineJoin: .round))
        .union(Path { p in
            p.move(to: project(0.5, 0.18)); p.addLine(to: project(0.58, 0.42))
            p.addLine(to: project(0.81, 0.50)); p.addLine(to: project(0.58, 0.58))
            p.addLine(to: project(0.5, 0.83)); p.addLine(to: project(0.42, 0.58))
            p.addLine(to: project(0.19, 0.50)); p.addLine(to: project(0.42, 0.42)); p.closeSubpath()
        })
    }
}

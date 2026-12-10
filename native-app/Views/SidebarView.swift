import SwiftUI

struct SidebarView: View, Equatable {
    let selection: Page
    let language: String
    let compact: Bool
    var theme: InterfaceTheme = .superEarth
    let selectPage: (Page) -> Void

    @FocusState private var focusedPage: Page?

    private var colors: TacticalColors { TacticalColors(scheme: .dark, theme: theme) }
    private let version = LauncherDistribution.version

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.selection == rhs.selection && lhs.language == rhs.language && lhs.compact == rhs.compact && lhs.theme == rhs.theme
    }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let artHeight = compact ? 53 : min(height * 0.45, max(0, height - 394))
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        if !compact { brand }
                        navigation
                    }
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: .infinity, alignment: .top)
                .zIndex(1) // Keep navigation above noninteractive artwork and sparks.
                if compact {
                    Group {
                        if theme == .annihilation { redEmblem }
                        else { Image("SidebarSuperEarthEmblem").resizable().scaledToFit() }
                    }
                        .frame(width: 28, height: 28)
                        .frame(maxWidth: .infinity)
                        .frame(height: artHeight)
                        .accessibilityHidden(true)
                } else if artHeight >= 72 {
                    let region = TacticalEffectProfile.sidebarRegion(
                        width: geometry.size.width, sidebarHeight: height, artworkHeight: artHeight)
                    artwork(particleHeight: region.height).frame(height: artHeight)
                }
            }
            .frame(width: geometry.size.width, height: height)
        }
        .background {
            LinearGradient(stops: [
                .init(color: colors.sidebarHighlight, location: 0),
                .init(color: colors.sidebar, location: 0.38),
                .init(color: colors.sidebarShadow, location: 1)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()
        }
        .tint(colors.yellow)
    }

    private var navigation: some View {
        VStack(spacing: 2) {
            ForEach(Array(Page.navigationPages.enumerated()), id: \.element) { index, page in
                TacticalNavigationItem(title: page.title(language), symbol: symbol(for: page),
                                       selected: selection == page, shortcut: "⌘" + String(index + 1), compact: compact) {
                    if selection != page { selectPage(page) }
                }
                .focused($focusedPage, equals: page)
                .accessibilityIdentifier("nav.\(page.rawValue)")
            }
        }
        .padding(.horizontal, compact ? 6 : 10)
        .padding(.top, compact ? 7 : 12)
        .padding(.bottom, 4)
        .onMoveCommand { direction in
            guard direction == .up || direction == .down else { return }
            let pages = Page.navigationPages
            let current = pages.firstIndex(of: focusedPage ?? selection) ?? 0
            let next = pages[(current + (direction == .up ? pages.count - 1 : 1)) % pages.count]
            focusedPage = next
            if selection != next { selectPage(next) }
        }
    }

    private func symbol(for page: Page) -> String {
        switch page {
        case .setup: "cube"
        case .performance: "slider.horizontal.3"
        default: page.symbol
        }
    }

    private var brand: some View {
        VStack(spacing: 6) {
            if theme == .superEarth && !language.hasPrefix("zh") {
                Image("SidebarLauncherLogoEnglish").resizable().scaledToFit()
                    .frame(width: 195, height: 195 * 130 / 475 + 114 * 80 / 325)
                    .accessibilityLabel(NativeStrings.text("ui.dashboard.fxLauncher", language: language))
            } else {
                themedBrand
            }
            Text(NativeStrings.text("ui.brand.name", language: language))
                .font(.system(size: 14, weight: .medium))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let version, !version.isEmpty {
                Text(verbatim: "v" + version)
                    .font(.system(size: 13, weight: .medium)).monospacedDigit()
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(.white.opacity(0.075), in: Capsule())
                    .overlay { Capsule().strokeBorder(.white.opacity(0.08)) }
                    .accessibilityIdentifier("sidebar.version")
                    .padding(.top, 3)
            }
        }
        .foregroundStyle(colors.text)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 4)
    }

    private var themedBrand: some View {
        VStack(spacing: 0) {
            Image("SidebarHelldiversLogo").resizable().scaledToFit()
                .frame(maxWidth: 195).accessibilityHidden(true)
            Group {
                if theme == .annihilation {
                    Text(NativeStrings.text("ui.dashboard.fxLauncher", language: language))
                        .font(.system(size: 12, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.76)
                        .foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            let red = Color(red: 0.69, green: 0.16, blue: 0.13)
                            if let badge = LocalThemeArtwork.image("fx_badge.png") {
                                ZStack {
                                    Image(nsImage: badge).renderingMode(.template).resizable().scaledToFit()
                                        .foregroundStyle(red)
                                    GeometryReader { size in
                                        Rectangle().fill(red)
                                            .frame(width: size.size.width * 0.71, height: size.size.height * 0.64)
                                            .position(x: size.size.width * 0.50, y: size.size.height * 0.50)
                                    }
                                }.accessibilityHidden(true)
                            } else { RedBadgeOutline().fill(red) }
                        }
                        .aspectRatio(4.06, contentMode: .fit)
                } else {
                    Image("SidebarFXBadge").resizable().scaledToFit()
                }
            }
                .frame(maxWidth: 114)
                .accessibilityLabel(NativeStrings.text("ui.dashboard.fxLauncher", language: language))
        }
    }

    private func artwork(particleHeight: CGFloat) -> some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack(alignment: .bottom) {
                let englishSuperEarth = theme == .superEarth && !language.hasPrefix("zh")
                let local = theme == .annihilation ? LocalThemeArtwork.image("sidebar_battle.png") : nil
                Group {
                    if let local { Image(nsImage: local).resizable().scaledToFill() }
                    else if englishSuperEarth { Image("SidebarArtworkEnglish").resizable().scaledToFill() }
                    else { Image(theme.sidebarArtwork).resizable().scaledToFill() }
                }
                    .frame(width: width, height: height, alignment: theme == .annihilation || englishSuperEarth ? .bottom : .center)
                    .clipped()
                    .offset(y: theme == .annihilation || englishSuperEarth ? 0 : -height * 0.065)
                    .id(theme)
                    .transition(.opacity)
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .white.opacity(0.32), location: 0.13),
                            .init(color: .white, location: 0.30),
                            .init(color: .white, location: 0.50),
                            .init(color: .white.opacity(local == nil ? 0.62 : 0.90), location: 0.68),
                            .init(color: .white.opacity(local == nil ? 0.14 : 0.36), location: 0.86),
                            .init(color: .clear, location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                    }
                if particleHeight > 0 {
                    TacticalParticleBackground(region: .sidebar, canvasHeight: particleHeight)
                        .frame(width: width, height: particleHeight)
                        .position(x: width / 2, y: height - particleHeight / 2)
                }
                Group {
                    if theme == .annihilation { nativeRedWordmark }
                    else if !englishSuperEarth { Image("SidebarSuperEarthWordmark").resizable().scaledToFit() }
                }
                    .frame(maxWidth: width * 0.86, maxHeight: height * 0.33)
                    .padding(.bottom, min(20, height * 0.07))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    private var redEmblem: some View {
        Group {
            if let emblem = LocalThemeArtwork.image("super_earth_emblem.png") {
                Image(nsImage: emblem).renderingMode(.template).resizable().scaledToFit()
                    .foregroundStyle(.white.opacity(0.87))
            } else { RedCommandInsignia().fill(.white.opacity(0.87)) }
        }
    }
    private var nativeRedWordmark: some View {
        VStack(spacing: 3) {
            redEmblem.frame(width: 53, height: 53)
            if language.hasPrefix("zh") {
                Text(language == "zh-TW" ? "超級地球" : "超级地球").font(.system(size: 11, weight: .semibold))
            }
            HStack(spacing: 7) {
                RedBadgeOutline().fill(colors.hud).frame(width: 16, height: 4)
                Text(verbatim: "SUPER EARTH").font(.system(size: 8, weight: .semibold)).tracking(1)
                RedBadgeOutline().fill(colors.hud).frame(width: 16, height: 4)
            }
        }
        .foregroundStyle(.white)
    }
}

private struct RedBadgeOutline: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            let inset = min(rect.width * 0.16, rect.height * 0.65)
            p.move(to: CGPoint(x: inset, y: 0))
            p.addLine(to: CGPoint(x: rect.width, y: 0))
            p.addLine(to: CGPoint(x: rect.width - inset, y: rect.height))
            p.addLine(to: CGPoint(x: 0, y: rect.height))
            p.closeSubpath()
        }
    }
}

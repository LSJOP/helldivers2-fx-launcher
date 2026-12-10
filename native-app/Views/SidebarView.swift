import SwiftUI

struct SidebarView: View, Equatable {
    let selection: Page
    let language: String
    let compact: Bool
    let selectPage: (Page) -> Void

    @FocusState private var focusedPage: Page?

    private var chineseArtwork: Bool { language.hasPrefix("zh") }

    private let colors = TacticalColors(scheme: .dark)
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.selection == rhs.selection && lhs.language == rhs.language && lhs.compact == rhs.compact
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
                if compact {
                    Image("SidebarSuperEarthEmblem").resizable().scaledToFit()
                        .frame(width: 28, height: 28)
                        .frame(maxWidth: .infinity)
                        .frame(height: artHeight)
                        .accessibilityHidden(true)
                } else if artHeight >= 72 {
                    artwork.frame(height: artHeight)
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
            if chineseArtwork {
                VStack(spacing: 0) {
                    Image("SidebarHelldiversLogo").resizable().scaledToFit()
                        .frame(maxWidth: 195).accessibilityHidden(true)
                    Image("SidebarFXBadge").resizable().scaledToFit()
                        .frame(maxWidth: 114)
                        .accessibilityLabel(NativeStrings.text("ui.dashboard.fxLauncher", language: language))
                }
            } else {
                Image("SidebarLauncherLogoEnglish").resizable().scaledToFit()
                    .frame(width: 195, height: 195 * 130 / 475 + 114 * 80 / 325)
                    .accessibilityLabel(NativeStrings.text("ui.dashboard.fxLauncher", language: language))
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

    private var artwork: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack(alignment: .bottom) {
                if chineseArtwork {
                    chineseSidebar(width: width, height: height)
                } else {
                    Image("SidebarArtworkEnglish").resizable().scaledToFill()
                        .frame(width: width, height: height, alignment: .bottom)
                        .clipped()
                        .mask {
                            LinearGradient(stops: [.init(color: .clear, location: 0),
                                                   .init(color: .white, location: 0.21)],
                                           startPoint: .top, endPoint: .bottom)
                        }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func chineseSidebar(width: CGFloat, height: CGFloat) -> some View {
        Image("SidebarSoldiers").resizable().scaledToFill()
            .frame(width: width, height: height, alignment: .center)
            .clipped()
            .offset(y: -height * 0.065)
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .white, location: 0.21),
                    .init(color: .white, location: 0.54),
                    .init(color: .white.opacity(0.20), location: 0.84),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
        Image("SidebarSuperEarthWordmark").resizable().scaledToFit()
            .frame(maxWidth: width * 0.86, maxHeight: height * 0.33)
            .padding(.bottom, min(20, height * 0.07))
    }
}

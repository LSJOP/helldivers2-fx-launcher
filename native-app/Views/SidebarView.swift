import SwiftUI

struct SidebarView: View {
    @ObservedObject var state: AppState
    var compact = false
    @FocusState private var focusedPage: Page?
    @Environment(\.colorScheme) private var scheme

    private var colors: TacticalColors { TacticalColors(scheme: scheme) }
    private var visibleSelection: Page { state.selection ?? .dashboard }
    private var version: String? { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    if !compact { brand }
                    VStack(spacing: 5) {
                        ForEach(Page.navigationPages) { page in
                            TacticalNavigationItem(title: state.pageTitle(page), symbol: page.symbol,
                                                   selected: visibleSelection == page,
                                                   shortcut: "⌘" + String(index(page) + 1), compact: compact) {
                                state.selection = page
                            }
                            .focused($focusedPage, equals: page)
                            .accessibilityIdentifier("nav.\(page.rawValue)")
                        }
                    }
                    .padding(compact ? 6 : 12)
                    .onMoveCommand { direction in
                        guard direction == .up || direction == .down else { return }
                        let pages = Page.navigationPages
                        let current = index(focusedPage ?? visibleSelection)
                        let next = pages[(current + (direction == .up ? pages.count - 1 : 1)) % pages.count]
                        focusedPage = next
                        state.selection = next
                    }
                    Spacer(minLength: 12)
                    if compact { emblem.frame(maxWidth: 58).padding(.bottom, 12) }
                    else { artwork }
                }
                .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)
            }
            .scrollIndicators(.hidden)
        }
        .background(colors.sidebar).tint(colors.accent)
    }

    private var brand: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().scaledToFit()
                    .frame(width: 35, height: 35).accessibilityHidden(true)
                Text(verbatim: "HELLDIVERS 2")
                    .font(.system(size: 21, weight: .black).width(.condensed).italic())
                    .lineLimit(1).minimumScaleFactor(0.75).accessibilityHidden(true)
            }
            Text(state.t("ui.dashboard.fxLauncher"))
                .font(TacticalTypography.caption.weight(.black))
                .foregroundStyle(colors.ink)
                .padding(.horizontal, 10).padding(.vertical, 3)
                .background(colors.yellow, in: RoundedRectangle(cornerRadius: 4))
                .accessibilityHidden(true)
            Text(state.t("ui.brand.name"))
                .font(TacticalTypography.caption.weight(.semibold))
                .multilineTextAlignment(.center).lineLimit(2)
            if let version, !version.isEmpty {
                Text(verbatim: "v" + version).font(TacticalTypography.caption.weight(.medium)).monospacedDigit()
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(colors.line.opacity(0.36), in: Capsule())
                    .accessibilityIdentifier("sidebar.version")
            }
        }
        .foregroundStyle(colors.text)
        .frame(maxWidth: .infinity).padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 5)
    }

    private var artwork: some View {
        VStack(spacing: 4) {
            Image("HelldiverHero").resizable().scaledToFit()
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.20),
                                           .init(color: .white, location: 0.70), .init(color: .clear, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .accessibilityHidden(true)
            emblem.frame(maxWidth: 105).padding(.top, -19)
            Image("OverviewHazardStripes").resizable().scaledToFit()
                .frame(width: 72, height: 7).padding(.top, 2)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity).padding(.bottom, 16)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private var emblem: some View {
        Image("super_earth_command_emblem").resizable().scaledToFit().accessibilityHidden(true)
    }

    private func index(_ page: Page) -> Int { Page.navigationPages.firstIndex(of: page) ?? 0 }
}

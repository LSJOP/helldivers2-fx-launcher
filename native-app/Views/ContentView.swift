import SwiftUI

struct ContentView: View {
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    private var mods: ModManager { state.review.mods }
    @State private var compactSidebar = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    @State private var windowID = UUID()
    private var presenting: Bool { state.welcome.windows.first == windowID && state.welcome.presented != nil }
    private var step: TourStep? { presenting ? state.welcome.step : nil }
    private var page: Page { step?.page ?? state.selection ?? .dashboard }
    private var sidebarWidth: CGFloat { compactSidebar ? 64 : 240 }
    private var managesRecommendations: Bool {
        state.welcome.windows.first == windowID && state.welcome.step == nil && (state.canRequestFXAction || mods.recommendations.userRequested)
    }
    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(selection: page, language: state.languageCode, compact: compactSidebar, theme: interfaceTheme) {
                state.navigateToPage($0)
            }
            .equatable()
            .environment(\.colorScheme, .dark)
            .navigationSplitViewColumnWidth(min: sidebarWidth, ideal: sidebarWidth, max: sidebarWidth)
        } detail: {
            VStack(alignment: .leading, spacing: 16) {
                if let error = state.error, state.selection != .dashboard {
                    Label(error.message(state.languageCode), systemImage: error.code == "BUSY" ? "clock" : "exclamationmark.triangle")
                        .foregroundStyle(error.code == "BUSY" ? Color.secondary : Color.red).textSelection(.enabled)
                        .accessibilityIdentifier("bridge.error")
                }
                if state.stale && state.selection != .dashboard {
                    Label(state.t("ui.309"), systemImage: "clock.badge.exclamationmark")
                        .font(.callout).foregroundStyle(.orange)
                }
                if page == .logs {
                    LogsView(state: state)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .transition(.asymmetric(insertion: .opacity, removal: .identity))
                } else {
                    pageScrollView
                }
                if tasks.busy && !(page == .mods && mods.working) && !(state.selection == .dashboard && state.environmentWorkflow.active) {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(state.inspectingTarget ? state.t("ui.ux.checking") : state.refreshing ? state.t("ui.255") : state.t("ui.225"))
                            .font(TacticalTypography.caption)
                        Spacer()
                        Button(state.t("ui.038")) { tasks.cancel() }
                    }
                }
            }
            .padding(TacticalSpacing.page)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transformAnchorPreference(key: TacticalHeroAnchorKey.self, value: .bounds) { anchors, viewport in
                anchors.viewport = viewport
            }
            .backgroundPreferenceValue(TacticalHeroAnchorKey.self) { anchors in
                TacticalHeroBackdrop(anchors: anchors, dashboard: page == .dashboard)
                    .ignoresSafeArea(.container, edges: .top)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .background {
                let colors = TacticalColors(scheme: scheme, theme: interfaceTheme)
                colors.background.overlay { TacticalHUDBackdrop(colors: colors) }
                    .ignoresSafeArea(.container, edges: .top)
            }
            .navigationTitle("")
            .tint(TacticalColors(scheme: scheme, theme: interfaceTheme).accent)

        }
        .onAppear { state.welcome.register(windowID) }
        .onDisappear { state.welcome.unregister(windowID) }
        .environment(\.tourStep, step)
        .allowsHitTesting(!presenting)
        .accessibilityHidden(presenting)
        .overlayPreferenceValue(TourAnchors.self) { anchors in
            if presenting {
                StartupOverlay(welcome: state.welcome, language: state.languageCode,
                               needsFXUpdate: state.needsFXUpdate, anchors: anchors)
            }
        }
        .tacticalVisualEffects(borderEnabled: state.dynamicBorderEnabled, particlesEnabled: state.backgroundParticlesEnabled,
                               gameplayBlocked: state.visualEffectsGameplayBlocked, tuning: state.visualEffectTuning)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: interfaceTheme)
        .onGeometryChange(for: Bool.self) { $0.size.width < 1040 } action: { compact in
            if compactSidebar != compact { compactSidebar = compact }
        }
        .background {
            UpdateReminderPresenter(manager: state.updates, language: state.languageCode,
                                    blocked: state.welcome.deciding || state.welcome.presented != nil || state.updateReminderBlocked ||
                                             state.operationSelection != nil)
        }
        .sheet(item: $state.operationSelection) { item in
            LegacyOperationSheet(state: state, operation: item.method)
        }
        .task(id: [state.credentialConnectionStatus, state.selectedFXRunning == true ? "fx" : "",
                    state.canRequestFXAction ? "idle" : "", tasks.busy ? "busy" : "",
                    state.credentialDisk ?? "", state.targetInspectionIdentity,
                    mods.installReviewBusy ? "review" : "", state.welcome.step == nil ? "ready" : ""]) {
            await mods.resumeInstalls(state)
        }
        .onChange(of: state.targetInspectionIdentity) { mods.changedTarget(state) }
        .onChange(of: state.credentialDisk) { mods.changedTarget(state) }
        .onChange(of: state.credentialConnectionStatus) {
            if state.credentialConnectionStatus != "connected" { mods.invalidateSnapshot() }
        }
        .onChange(of: state.selectedFXRunning) {
            if state.selectedFXRunning != true { mods.invalidateSnapshot() }
        }
        .task(id: managesRecommendations ? mods.recommendations.revision : nil) {
            guard managesRecommendations else { return }
            await mods.recommendations.schedule(mods.factoryCatalog, state: state)
        }
        .onChange(of: state.canRequestFXAction) {
            if !state.canRequestFXAction { mods.invalidateSnapshot() }
            if mods.catalog != nil {
                Task { await ModImageCache.shared.pause(!state.canRequestFXAction) }
            }
        }
    }

    private var pageScrollView: some View {
        TacticalPageViewport(page: page, reduceMotion: reduceMotion,
            revealFeedback: page == .mods && (mods.working || mods.confirmation != nil || mods.gallery != nil),
            diagnosis: page == .dashboard && !state.checkingFXEnvironment && state.review.report?.needsAttention == true
                ? state.review.report?.date : nil) { currentPage }
    }

    @ViewBuilder private var currentPage: some View {
        switch page {
        case .dashboard: DashboardView(state: state, tasks: tasks) {
            mods.tab = .installed
            mods.query = ""
            mods.category = ""
            mods.filter = .all
            mods.platform = nil
            mods.favoritesOnly = false
            state.navigateToPage(.mods)
        }
        case .performance: GamePerformanceView(state: state)
        case .mods: ModManagerView(manager: mods, state: state, tasks: tasks)
        case .logs: EmptyView() // logs owns its scrolling text viewport
        case .settings: SettingsView(state: state)
        }
    }
}

/// The mask belongs to the scroll viewport, not the window chrome or the
/// page content. Only crossing the top threshold changes this view's state.
private struct TacticalPageViewport<Content: View>: View {
    let page: Page
    let reduceMotion: Bool
    let revealFeedback: Bool
    let diagnosis: Date?
    @ViewBuilder let content: () -> Content
    @Environment(\.tourStep) private var tourStep
    @Namespace private var scrollSpace
    @State private var scrolled = false

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0)
                        .onGeometryChange(for: Bool.self) { proxy in
                            proxy.frame(in: .named(scrollSpace)).minY < -2
                        } action: { active in
                            scrolled = active
                        }
                        .id("page-top").accessibilityHidden(true)
                    content()
                        .id(page)
                        .transition(.asymmetric(insertion: .opacity, removal: .identity))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom)
                // The dashboard switches from paired to stacked cards one
                // layout pass after the window resizes. Follow its final height
                // as well as the viewport, without observing the scroll offset.
                .onGeometryChange(for: CGSize.self) { tourStep == nil ? .zero : $0.size } action: { size in
                    if let tourStep, size.height > 0 { reveal(tourStep, in: scroll) }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: page)
            }
            .coordinateSpace(name: scrollSpace)
            // In "Always show scroll bars", .hidden reserves a gutter only
            // on long tabs. Keep the MOD header at the same width on all three.
            .scrollIndicators(page == .mods ? .never : .hidden, axes: .vertical)
            .tacticalHiddenScrollIndicators()
            .mask(alignment: .top) {
                VStack(spacing: 0) {
                    LinearGradient(colors: [scrolled ? .clear : .white, .white],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 18)
                    Rectangle().fill(.white)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: scrolled)
            .onChange(of: tourStep, initial: true) { before, after in
                if before != nil || after != nil { reveal(after, in: scroll) }
            }
            .onGeometryChange(for: CGSize.self) { tourStep == nil ? .zero : $0.size } action: { _ in
                if let tourStep { reveal(tourStep, in: scroll) }
            }
            .onChange(of: revealFeedback) { if revealFeedback { scroll.scrollTo("page-top", anchor: .top) } }
            .onChange(of: diagnosis) {
                if diagnosis != nil && tourStep == nil { scroll.scrollTo("environment-feedback", anchor: .center) }
            }
            .onChange(of: page) {
                guard tourStep == nil else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { scroll.scrollTo("page-top", anchor: .top) }
            }
        }
    }

    private func reveal(_ step: TourStep?, in scroll: ScrollViewProxy) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if let step {
                scroll.scrollTo(step == .environment ? TourStep.fx : step,
                                anchor: UnitPoint(x: 0.5, y: step == .fx || step == .environment ? 0.72 : 0.25))
            } else {
                scroll.scrollTo("page-top", anchor: .top)
            }
        }
    }
}

struct CredentialSettingsLink: View {
    @ObservedObject var state: AppState
    let error: ErrorState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TacticalWarningBanner(text: error.message(state.languageCode), isError: true)
            CredentialRecoveryAction(state: state, error: error)
        }
    }
}

/// Put this action next to the one error for the active operation, never above the page.
struct CredentialRecoveryAction: View {
    @ObservedObject var state: AppState
    let error: ErrorState

    var body: some View {
        if error.offersCredentialSettings {
            Button(state.t("ui.credentials.openSettings")) { state.openCredentialSettings() }
                .buttonStyle(.borderless).controlSize(.small)
                .accessibilityIdentifier("credentials.recovery.settings")
        }
    }
}

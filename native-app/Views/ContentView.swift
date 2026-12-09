import SwiftUI

struct ContentView: View {
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @State private var compactSidebar = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    private var page: Page { state.selection ?? .dashboard }
    private var sidebarWidth: CGFloat { compactSidebar ? 64 : 240 }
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
                if tasks.busy && !(state.selection == .dashboard && state.environmentWorkflow.active) {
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
            .background {
                let colors = TacticalColors(scheme: scheme, theme: interfaceTheme)
                colors.background.overlay { TacticalHUDBackdrop(colors: colors) }
            }
            .navigationTitle("")
            .tint(TacticalColors(scheme: scheme, theme: interfaceTheme).accent)

        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: interfaceTheme)
        .onGeometryChange(for: Bool.self) { $0.size.width < 1040 } action: { compact in
            if compactSidebar != compact { compactSidebar = compact }
        }
        .background {
            UpdateReminderPresenter(manager: state.updates, language: state.languageCode,
                                    blocked: state.updateReminderBlocked ||
                                             state.operationSelection != nil)
        }
        .sheet(item: $state.operationSelection) { item in
            LegacyOperationSheet(state: state, operation: item.method)
        }
    }

    private var pageScrollView: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id("page-top").accessibilityHidden(true)
                    currentPage
                        .id(page)
                        .transition(.asymmetric(insertion: .opacity, removal: .identity))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: page)
            }
            .tacticalHiddenScrollIndicators()
            .onChange(of: page) {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { scroll.scrollTo("page-top", anchor: .top) }
            }
        }
    }

    @ViewBuilder private var currentPage: some View {
        switch page {
        case .setup: FirstRunSetupView(state: state, tasks: tasks)
        case .dashboard: DashboardView(state: state, tasks: tasks)
        case .performance: GamePerformanceView(state: state)
        case .logs: EmptyView() // logs owns its scrolling text viewport
        case .settings: SettingsView(state: state)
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

struct FactRow: View {
    let title: String
    let value: String
    var body: some View {
        LabeledContent(title) { Text(value).textSelection(.enabled) }
            .padding(.vertical, 5)
    }
}

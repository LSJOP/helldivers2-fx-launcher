import SwiftUI

struct ContentView: View {
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var compactSidebar = false
    var body: some View {
        NavigationSplitView {
            SidebarView(state: state, compact: compactSidebar)
                .navigationSplitViewColumnWidth(compactSidebar ? 64 : 240)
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
                if let issue = state.credentialIssue, state.selection != .settings {
                    CredentialSettingsLink(state: state, error: issue)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch state.selection ?? .dashboard {
                        case .setup: FirstRunSetupView(state: state, tasks: tasks)
                        case .dashboard: DashboardView(state: state, tasks: tasks)
                        case .performance: GamePerformanceView(state: state)
                        case .logs: LogsView(state: state)
                        case .settings: SettingsView(state: state)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom)
                }
                .tacticalHiddenScrollIndicators()
                .id(state.selection)
                .transition(.opacity.combined(with: .offset(y: 5)))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: state.selection)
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
            .background(TacticalColors(scheme: scheme).background)
            .navigationTitle("")
            .tint(TacticalColors(scheme: scheme).accent)

        }
        .onGeometryChange(for: Bool.self) { $0.size.width < 1040 } action: { compactSidebar = $0 }
        .task(id: state.targetInspectionIdentity + (tasks.busy ? "|busy" : "|idle")) {
            state.inspectTargetIfNeeded()
        }
        .confirmationDialog(state.t("ui.075"), isPresented: Binding(get: { state.pendingAction != nil }, set: { if !$0 { state.pendingAction = nil } }), titleVisibility: .visible) {
            if let action = state.pendingAction {
                Button(state.t(action.labelKey)) { state.confirmPendingAction(action) }
            }
            Button(state.t("ui.037"), role: .cancel) { state.pendingAction = nil }
        } message: {
            Text(state.t(state.pendingAction == .startFX ? "ui.dashboard.confirmFX" : "ui.358"))
        }
        .background {
            UpdateReminderPresenter(manager: state.updates, language: state.languageCode,
                                    blocked: state.updateReminderBlocked ||
                                             state.pendingAction != nil || state.operationSelection != nil)
        }
        .sheet(item: $state.operationSelection) { item in
            LegacyOperationSheet(state: state, operation: item.method)
        }
    }
}

struct CredentialSettingsLink: View {
    @ObservedObject var state: AppState
    let error: ErrorState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TacticalWarningBanner(text: error.message(state.languageCode), isError: true)
            TacticalButton(title: state.t("ui.credentials.openSettings"), symbol: "gearshape") {
                state.openCredentialSettings()
            }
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

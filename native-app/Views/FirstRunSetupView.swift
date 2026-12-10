import SwiftUI
import AppKit

struct FirstRunSetupView: View {
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    private var plan: DeploymentPlan? { state.firstRunPlan }
    private func statusKey(_ operation: DeploymentOperation) -> String {
        if operation.component == "fex", let plan, plan.setupObservationVerified(operation) { return "ui.net.pass" }
        switch operation.observation {
        case .advisory: return "ui.setup.status.advisory"
        case .passed: return "ui.net.pass"
        case .found: return "ui.setup.status.found"
        case .unverified: return "ui.368"
        case .blocked: return "ui.setup.blocked"
        case .unchanged: return "ui.setup.skip"
        case .change: return "ui.setup.change"
        }
    }
    private var verifiedCompletion: DeploymentPlan? {
        guard let plan else { return nil }
        let workflow = state.environmentWorkflow
        let required = plan.operations.filter { !$0.advisory }
        guard workflow.canShowSetupCompletion(busy: tasks.busy, deploymentCompleted: state.firstRunState == .Completed,
                                              hasCurrentBinding: state.fxSelection.selected != nil && state.fxSelection.selectedPath == state.runtimeRoot && !plan.snapshot.boot.isEmpty && state.credentials.guestBoot == plan.snapshot.boot,
                                              hasRequiredObservations: !required.isEmpty,
                                              inspectionReady: plan.firstUnverifiedSetupOperation == nil) else { return nil }
        return plan
    }
    private var setupStatusKey: String {
        if state.environmentWorkflow.active || state.environmentWorkflow.phase == .cancelled { return state.environmentWorkflow.phase.titleKey }
        return state.firstRunState == .NotChecked ? "ui.workflow.idle" : "ui.setup.state." + state.firstRunState.rawValue
    }
    private var welcomeContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            TacticalFlowMark()
            Text(state.t("ui.art.welcomeTitle"))
                .font(.system(size: 29, weight: .heavy)).fixedSize(horizontal: false, vertical: true)
            Text(state.t("ui.art.welcomeDetail")).font(.body).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "checkmark.shield").font(.title2).foregroundStyle(TacticalColors(scheme: scheme, theme: interfaceTheme).accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(state.t("ui.workflow.environment")).font(.headline)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .top) { Text(verbatim: "FX"); Text(state.t(state.fxSelection.selected != nil ? "ui.219" : "ui.210")) }
                        HStack(alignment: .top) { Text(state.t("ui.144")); Text(state.t(state.credentials.guestBoot != nil ? "ui.credentials.status.connected" : "ui.credentials.status.idle")) }
                    }.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Text(state.t(setupStatusKey)).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 4)
            if state.environmentWorkflow.phase == .idle || state.environmentWorkflow.launchesGame {
                TacticalButton(title: state.t("ui.workflow.begin"), symbol: "play.fill", primary: true, disabledReason: tasks.busy ? state.t("ui.014") : nil, fillsWidth: true) {
                    state.startEnvironmentWorkflow(launchGame: false)
                }
            }
            EnvironmentWorkflowProgressView(state: state, tasks: tasks)
            TacticalFlowFooter()
        }
    }
    private func completionContent(_ plan: DeploymentPlan) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            TacticalFlowMark()
            HStack(alignment: .center, spacing: 16) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 48)).foregroundStyle(TacticalColors(scheme: scheme, theme: interfaceTheme).accent).accessibilityHidden(true)
                Text(state.t("ui.art.completedTitle")).font(.system(size: 27, weight: .heavy))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(state.t("ui.setup.acceptance")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 0) {
                Text(state.t("ui.workflow.environment")).font(.headline).padding(.bottom, 9)
                ForEach(plan.operations.filter { !$0.advisory }, id: \.id) { operation in
                    HStack(spacing: 10) {
                        Text(state.t("ui.setup.component." + operation.component)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text(state.t(statusKey(operation))).font(.caption.weight(.semibold)).multilineTextAlignment(.trailing)
                    }.padding(.vertical, 7)
                    TacticalDivider()
                }
            }
            TacticalButton(title: state.t("ui.176"), symbol: "play.fill", primary: true, disabledReason: tasks.busy ? state.t("ui.014") : nil, fillsWidth: true) {
                state.selection = .dashboard
                state.perform(.game)
            }
            TacticalButton(title: state.t("ui.workflow.retry"), symbol: "arrow.clockwise", primary: false, disabledReason: tasks.busy ? state.t("ui.014") : nil) {
                state.startEnvironmentWorkflow(launchGame: false)
            }
            TacticalFlowFooter()
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            TacticalPageHeader(title: state.t("ui.setup.title"))
            if let completed = verifiedCompletion {
                TacticalFlowArtwork(asset: "MOTR7SuperEarth") { completionContent(completed) }
            } else {
                TacticalFlowArtwork(asset: "MOTR7Democracy") { welcomeContent }
            }
        }
    }
}

struct EnvironmentWorkflowProgressView: View {
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    var showIdle = false
    var showStepsInline = false
    var returnToDashboard: (() -> Void)? = nil
    private var workflow: EnvironmentWorkflow { state.environmentWorkflow }
    @State private var diagnosticCopied = false
    private var stepRows: some View {
        ForEach(Array([EnvironmentWorkflowPhase.startingFX, .connecting, .detecting, .deploying, .verifying, .launching].prefix(workflow.totalSteps).enumerated()), id: \.offset) { index, phase in
            let stepKeys = ["ui.setup.fx", "ui.setup.connect", "ui.setup.detect", "ui.setup.deploy", "ui.workflow.result", "ui.176"]
            let done = index < workflow.completedSteps
            let current = workflow.active && phase == workflow.phase
            HStack(spacing: 10) {
                Label(state.t(stepKeys[index]), systemImage: done ? "checkmark.circle.fill" : current ? "arrow.right.circle.fill" : "circle.dashed")
                    .foregroundStyle(done ? TacticalColors(scheme: scheme, theme: interfaceTheme).success : current ? TacticalColors(scheme: scheme, theme: interfaceTheme).accent : Color.secondary)
                    .font(TacticalTypography.caption.weight(current ? .bold : .regular))
                Spacer(minLength: 0)
            }.padding(.vertical, 5)
        }
    }
    private var workflowContent: some View {
        VStack(alignment: .leading, spacing: 12) {
                HStack {
                    if workflow.active, let graphics = state.graphicsProgressKey {
                        Text(state.t(graphics))
                    } else if workflow.active, let component = workflow.archiveComponent, let phase = workflow.archivePhase {
                        if component == "steam-runtime" {
                            Text(state.steamRuntimePhaseTitle(phase))
                        } else {
                            Text(state.t("ui.workflow.deploying"))
                        }
                    } else if !showStepsInline || workflow.phase == .launching {
                        Text(workflow.phase == .launching ? state.launchSession.current.title(state.languageCode) :
                             state.t(workflow.launchesGame && workflow.phase == .failed ? "ui.179" : workflow.phase.titleKey))
                    }
                    Spacer()
                    if workflow.showsProgress && workflow.archivePhase == nil { Text(workflow.fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit() }
                }
                if workflow.active {
                    if workflow.archivePhase != nil {
                        ProgressView().controlSize(.small).tint(TacticalColors(scheme: scheme, theme: interfaceTheme).accent)
                    } else {
                        ProgressView(value: workflow.fraction).tint(TacticalColors(scheme: scheme, theme: interfaceTheme).accent)
                    }
                }
                if let failure = workflow.failure {
                    Text(["ARTIFACT_UNAVAILABLE", "ARTIFACT_UNAPPROVED"].contains(failure.code) && failure.details["component"]?.text == "fex"
                         ? "FX · " + state.t("ui.setup.artifactUnavailable")
                         : failure.message(state.languageCode))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    TacticalActionRow {
                        CredentialRecoveryAction(state: state, error: failure)
                        Button(state.t("ui.workflow.retry")) { state.startEnvironmentWorkflow(launchGame: workflow.launchesGame) }.disabled(tasks.busy)
                        if state.graphicsError != nil {
                            Button(state.t("ui.graphics.restore")) { state.recoverDX12() }.disabled(tasks.busy)
                        }
                        Button(state.t(diagnosticCopied ? "ui.setup.diagnosticCopied" : "ui.setup.copyDiagnostic")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(state.firstRunDiagnosticReport(), forType: .string)
                            diagnosticCopied = true
                        }
                        Button(state.t("ui.setup.launch")) {
                            if let returnToDashboard { returnToDashboard() } else { state.selection = .dashboard }
                        }
                    }
                }
                if workflow.active { stepRows }
                if workflow.active {
                    Button(state.t("ui.038")) { tasks.cancel() }
                } else if workflow.phase != .idle && workflow.failure == nil {
                    Button(state.t(workflow.launchesGame ? "ui.176" : "ui.workflow.retry")) {
                        state.startEnvironmentWorkflow(launchGame: workflow.launchesGame)
                    }.disabled(tasks.busy)
                }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    var body: some View {
        if showIdle || workflow.phase != .idle {
            Group {
                if showStepsInline {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 12) {
                            Image(systemName: "scope").font(.system(size: 32)).foregroundStyle(TacticalColors(scheme: scheme, theme: interfaceTheme).accent).accessibilityHidden(true)
                            Text(state.t(workflow.phase.titleKey)).font(.system(size: 25, weight: .heavy))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        TacticalDivider()
                        workflowContent
                    }
                    .padding(18)
                    .background { TacticalPanelMaterial(cornerRadius: 0, level: .nested) }
                    .overlay(alignment: .leading) { Rectangle().fill(TacticalColors(scheme: scheme, theme: interfaceTheme).accent).frame(width: 3) }
                } else {
                    TacticalPanel(number: "", title: state.t(workflow.launchesGame ? "ui.176" : "ui.workflow.result"), symbol: workflow.launchesGame ? "play.rectangle" : "gearshape.2") {
                        workflowContent
                    }
                }
            }

        }
    }
}

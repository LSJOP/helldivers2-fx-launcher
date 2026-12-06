import SwiftUI
import UniformTypeIdentifiers

struct DashboardView: View {
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var compactOverview = false
    @State private var wideOverview = false
    @Namespace private var runtimeSelection
    @State private var locatingFX = false
    @State private var checkedEnvironmentPath: String?
    private var c: TacticalColors { TacticalColors(scheme: scheme) }
    var body: some View {
        overview
        .foregroundStyle(c.text).font(TacticalTypography.body)
        .fileImporter(isPresented: $locatingFX, allowedContentTypes: [.applicationBundle]) { result in
            if case .success(let url) = result { state.scanFX(manualPath: url.path) }
        }
    }
    private var overview: some View {
        VStack(alignment: .leading, spacing: compactOverview ? 12 : TacticalSpacing.panel) {
            hero
            DashboardCards(network: state.hostNetwork, memory: state.hostMemory, language: state.languageCode,
                           compact: compactOverview, detail: $state.dashboardDetail, graphics: graphicsCard)
            let layout = wideOverview
                ? AnyLayout(DashboardPairedLayout(spacing: 12))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            layout {
                graphicsDetail
                detailCard
            }
            launchControls
            fxControl
            ViewThatFits(in: .horizontal) {
                cityBanner.frame(minWidth: 760)
                Color.clear.frame(height: 0).accessibilityHidden(true)
            }
            if let error = state.error {
                TacticalWarningBanner(text: error.message(state.languageCode), isError: true)
                    .accessibilityIdentifier("bridge.error")
            }
            if state.stale { TacticalWarningBanner(text: state.t("ui.309")) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            compactOverview = width < TacticalAdaptiveLayout.compactWidth
            wideOverview = width >= 850
        }
    }

    private var detailCard: some View {
        Group {
            switch state.dashboardDetail {
            case .memory:
                DashboardMemoryCard(monitor: state.hostMemory, state: state, tasks: tasks, fillsHeight: wideOverview)
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            case .network:
                DashboardNetworkDetail(monitor: state.hostNetwork, state: state, tasks: tasks, fillsHeight: wideOverview)
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: state.dashboardDetail)
    }

    private var graphicsCard: some View {
        let status = state.graphicsDashboardStatus
        return DashboardSummary(title: state.t("ui.graphics.title"), symbol: "display", compact: compactOverview, statusBelowTitle: true) {
            EmptyView()
        } status: {
            DashboardStatusPill(title: state.t(status.textKey), level: status.level)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("dashboard.graphics-status")
    }

    private var compatibilitySegments: some View {
        HStack(spacing: 2) {
            ForEach(AppState.CompatibilityTool.allCases, id: \.self) { tool in
                let selected = state.compatibilityTool == tool
                Button {
                    state.selectCompatibilityTool(tool)
                } label: {
                    Text(tool.rawValue)
                        .font(TacticalTypography.body.weight(.semibold))
                        .foregroundStyle(selected ? c.ink : c.text)
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background {
                            if selected {
                                Capsule().fill(c.yellow)
                                    .matchedGeometryEffect(id: "runtime", in: runtimeSelection)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(DashboardPressStyle())
                .accessibilityIdentifier("graphics.tool.\(tool.rawValue)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(c.secondary, in: Capsule())
        .disabled(!state.canSelectCompatibilityTool)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(state.t("ui.graphics.tool"))
    }

    private var graphicsDetail: some View {
        VStack(alignment: .leading, spacing: 12) {
            DashboardCardTitle(title: state.t("ui.graphics.title"), symbol: "display")
            compatibilitySegments.padding(.bottom, 6)
            graphicsSwitchFeedback
            if let tool = state.compatibilityTool {
                HStack(spacing: 8) {
                    Text(state.t("ui.dashboard.graphics.field")).foregroundStyle(c.muted)
                    Spacer(minLength: 2)
                    Text(tool == .protonFX || state.effectiveDXMT ? "DirectX 11 (DXMT)" : "DirectX 12")
                        .font(TacticalTypography.body.weight(.medium))
                    if tool == .protonJE {
                        Toggle(state.t("ui.graphics.toggle"), isOn: Binding(
                            get: { state.effectiveDXMT }, set: state.selectDXMT
                        ))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(c.yellow)
                        .disabled(!state.canSelectCompatibilityTool)
                        .accessibilityIdentifier("graphics.dxmt")
                    }
                }
                .frame(minHeight: 26)
                DashboardDivider()
                HStack(spacing: 8) {
                    Text(state.t("ui.graphics.toolVersion")).foregroundStyle(c.muted)
                    Spacer(minLength: 2)
                    Text(state.compatibilityVersionText)
                        .font(TacticalTypography.caption.weight(.semibold)).monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(c.secondary, in: Capsule())
                        .textSelection(.enabled)
                    if tool == .protonFX, state.protonFXUpdateAvailable == true || state.protonFXRollbackAvailable {
                        Menu {
                            if state.protonFXUpdateAvailable == true {
                                Button(state.t("ui.graphics.installFXUpdate")) { state.manageProtonFX(rollback: false) }
                            }
                            if state.protonFXRollbackAvailable {
                                Button(state.t("ui.graphics.rollbackFXUpdate")) { state.manageProtonFX(rollback: true) }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton).fixedSize()
                        .disabled(!state.canSelectCompatibilityTool)
                        .accessibilityLabel("Proton-FX")
                        .accessibilityIdentifier("graphics.proton-fx-actions")
                    }
                }
                .frame(minHeight: 26)
                if tool == .protonFX, let status = state.protonFXUpdateStatus {
                    Text(status).font(TacticalTypography.caption)
                        .foregroundStyle(state.protonFXUpdateAvailable == true ? c.accent : c.muted)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityIdentifier("graphics.proton-fx-update-status")
                }
            } else if let steamTool = state.externalSteamTool {
                TacticalInfoRow(title: state.t("ui.graphics.steamTool"), value: steamTool)
            }
            if state.graphicsPreservedTool && state.compatibilityTool != .protonFX {
                Text(state.t("ui.graphics.customTool")).font(TacticalTypography.caption)
                TacticalButton(title: state.t("ui.graphics.restoreTool"), symbol: "arrow.uturn.backward",
                               disabledReason: tasks.busy ? state.t("ui.224") : nil) {
                    state.startEnvironmentWorkflow(launchGame: false, restoreTool: true)
                }
            }

        }
        .modifier(DashboardSurface(fillsHeight: wideOverview))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: state.compatibilityTool)
        .accessibilityIdentifier("dashboard.graphics-configuration")
    }

    private var graphicsSwitchFeedback: some View {
        Group {
            if state.graphicsSwitching, let target = state.graphicsTarget {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(state.t("ui.graphics.session.switching") + " · " + target)
                            .fontWeight(.semibold)
                        Spacer(minLength: 2)
                        if let fraction = state.graphicsFraction {
                            Text(fraction.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                        }
                    }
                    if let fraction = state.graphicsFraction {
                        ProgressView(value: fraction).progressViewStyle(.linear).tint(c.yellow)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: fraction)
                    } else if reduceMotion {
                        Capsule().fill(c.yellow.opacity(0.65)).frame(height: 4)
                    } else {
                        ProgressView().progressViewStyle(.linear).tint(c.yellow)
                    }
                    if let stage = state.graphicsProgressKey { Text(state.t(stage)).foregroundStyle(c.muted) }
                }
                .accessibilityIdentifier("graphics.switch-progress")
            } else if let error = state.graphicsError, state.graphicsTarget != nil {
                VStack(alignment: .leading, spacing: 2) {
                    Text([state.graphicsTarget, state.t("ui.graphics.failure")].compactMap { $0 }.joined(separator: " · "))
                        .fontWeight(.semibold)
                    Text(error.message(state.languageCode)).foregroundStyle(c.muted)
                        .lineLimit(1).help(error.message(state.languageCode))
                    HStack {
                        if let recovery = error.details["recovery"]?.text {
                            Text(state.t(recovery == "restored" ? "ui.graphics.session.restored" : "ui.graphics.session.unchanged"))
                        } else if state.graphicsRecoveryRequired {
                            Text(state.t("ui.graphics.session.unconfirmed")).foregroundStyle(c.warning)
                        }
                        Spacer(minLength: 2)
                        if state.graphicsTarget != nil && state.canRetryGraphicsSwitch {
                            Button(state.t("ui.graphics.session.retry")) { state.retryGraphicsSwitch() }
                                .controlSize(.small)
                        }
                    }
                }
                .accessibilityIdentifier("graphics.switch-error")
            }
        }
        .font(TacticalTypography.caption)
        .transition(.opacity)
        .frame(height: 62, alignment: .topLeading)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: state.graphicsSwitching)
    }

    private var statusInputs: (LaunchSession, EnvironmentWorkflow, [String: JSONValue]) {
        DashboardStatus.boundInputs(root: state.runtimeRoot, session: state.launchSession,
                                    workflow: state.environmentWorkflow, evidence: state.latestGUIEvidence)
    }
    private var statusSession: LaunchSession { statusInputs.0 }
    private var statusWorkflow: EnvironmentWorkflow { statusInputs.1 }
    private var statusEvidence: [String: JSONValue] { statusInputs.2 }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: compactOverview ? 10 : 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("HELLDIVERS 2").font(TacticalTypography.brand).foregroundStyle(c.accent).lineLimit(1).minimumScaleFactor(0.75)
                        .accessibilityIdentifier("page.title").accessibilityAddTraits(.isHeader)
                    Text(state.t("ui.brand.name")).font(.system(size: 18, weight: .semibold)).foregroundStyle(c.text)
                        .lineLimit(2).minimumScaleFactor(0.75)
                }.frame(maxWidth: 380, alignment: .leading)
                HStack(spacing: 10) {
                    Text(state.t("ui.291")).font(TacticalTypography.caption.weight(.bold))
                        .foregroundStyle(c.ink).padding(.horizontal, 12).padding(.vertical, 6)
                        .background(c.yellow)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: compactOverview ? 178 : 214, alignment: .leading)
            .background { SoldierBackdrop() }
        }
        .background(c.panel).overlay(Rectangle().stroke(c.line, lineWidth: 1))
        .overlay(alignment: .top) { Rectangle().fill(c.yellow).frame(height: 3) }
    }
    private var fxControl: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack { fxHeading; Spacer(minLength: 16); fxScanActions.fixedSize(horizontal: true, vertical: false) }
                VStack(alignment: .leading, spacing: 10) {
                    fxHeading
                    ViewThatFits(in: .horizontal) {
                        fxScanActions.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 8) { scanButton; locateButton }
                    }
                }
            }
            TacticalDivider()
            if let scan = state.results["list_fx_versions"], scan["scan_incomplete"]?.boolean == true,
               scan["scope"]?.text != "remembered_application_metadata_only" {
                TacticalWarningBanner(text: scanWarning + " " + state.t("ui.357"))
            }
            if state.fxSelectionIssue { TacticalWarningBanner(text: state.t("ui.fx.invalid")) }
            if state.fxSelection.candidates.isEmpty {
                Text(state.fxSelection.scanned ? state.fxStatus : state.t("ui.089"))
                    .font(TacticalTypography.body).foregroundStyle(c.muted)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
            } else {
                TacticalAdaptiveLayout(minimumWidth: 285, maximumColumns: 3, fillsPartialRows: false, compactColumns: 1) {
                    ForEach(state.fxSelection.candidates, id: \.overviewCandidatePath) { candidate in
                        fxCandidate(candidate)
                    }
                }
            }
            TacticalDivider()
            Label(operationTarget, systemImage: "scope")
                .font(TacticalTypography.body.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .help(state.fxSelection.selectedPath ?? "")
                .accessibilityIdentifier("dashboard.fx-target")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { fxActions; checkEnvironmentButton }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 8) { fxActions; checkEnvironmentButton }
            }
            .accessibilityIdentifier("dashboard.fx-actions")
            if state.checkingFXEnvironment {
                ProgressView(value: state.environmentWorkflow.fraction)
                    .accessibilityLabel(state.t(state.environmentWorkflow.phase.titleKey))
            } else if let error = checkEnvironmentFailure {
                TacticalWarningBanner(text: error.message(state.languageCode), isError: true)
                    .accessibilityIdentifier("dashboard.fx-check-environment.error")
            }
            GUIActionFeedback(state: state, methods: [GUIAction.startFX.rawValue])
        }
        .modifier(DashboardSurface(inset: TacticalSpacing.panel))
        .accessibilityIdentifier("dashboard.fx-control")
    }
    private var fxHeading: some View {
        HStack(spacing: 10) {
            Image("OverviewFXCube").renderingMode(.template).resizable().scaledToFit().frame(width: 30, height: 30)
                .foregroundStyle(c.accent).accessibilityHidden(true)
            Text(state.t("ui.dashboard.fxControl")).font(TacticalTypography.value.weight(.bold))
        }
    }
    private var fxScanActions: some View {
        HStack(spacing: 8) { scanButton; locateButton }
    }
    private var scanButton: some View {
        TacticalButton(title: state.t("ui.fx.rescan"), symbol: "arrow.clockwise", loading: state.scanningFX) { state.scanFX() }
    }
    private var locateButton: some View {
        TacticalButton(title: state.t("ui.fx.locate"), symbol: "folder.badge.plus",
                       disabledReason: tasks.busy ? state.t("ui.224") : nil) { locatingFX = true }
    }
    private var checkEnvironmentFailure: ErrorState? {
        guard let checkedEnvironmentPath, checkedEnvironmentPath == state.fxSelection.selectedPath,
              state.checkedFXEnvironmentTask == state.environmentWorkflow.taskID,
              state.environmentWorkflow.phase == .failed else { return nil }
        return state.environmentWorkflow.failure
    }
    private var checkEnvironmentButton: some View {
        let key: String
        if state.checkingFXEnvironment {
            key = state.environmentWorkflow.phase == .deploying ? "ui.fx.environment.configuring" : "ui.fx.environment.checking"
        } else if checkEnvironmentFailure != nil {
            key = "ui.fx.environment.retry"
        } else {
            key = "ui.fx.environment.check"
        }
        return TacticalButton(title: state.t(key), symbol: "checkmark.shield",
                              loading: state.checkingFXEnvironment,
                              disabledReason: state.canCheckFXEnvironment ? nil : state.t("ui.224")) {
            checkedEnvironmentPath = state.fxSelection.selectedPath
            state.checkFXEnvironment()
        }
        .accessibilityIdentifier("dashboard.fx-check-environment")
    }
    private func fxCandidate(_ candidate: [String: JSONValue]) -> some View {
        let path = candidate["path"]?.text ?? ""
        let selected = !path.isEmpty && state.fxSelection.selectedPath == path
        let version = displayVersion(candidate)
        let unavailable = candidate["unavailable"]?.boolean == true
        let configured = state.hasRememberedEnvironment(path)
        let configurationKey = configured ? "ui.fx.environment.configured" : "ui.fx.environment.notConfigured"
        let liveStatus = selected && !unavailable
            ? DashboardStatus.resolve(key: "fx_host_running", stage: .startingFX, session: statusSession,
                                      workflow: statusWorkflow, evidence: statusEvidence, stale: state.stale)
            : nil
        let liveStatusKey: String? = liveStatus.flatMap { $0.tone == .unknown ? nil : $0.textKey }
        var accessibilityStatus = [candidate["name"]?.text ?? "FX Steam Launcher", version, state.t(configurationKey)]
        if unavailable { accessibilityStatus.append(state.t("ui.dashboard.unavailable")) }
        if let liveStatusKey { accessibilityStatus.append(state.t(liveStatusKey)) }
        accessibilityStatus.append(path)
        return Button {
            guard !path.isEmpty else { return }
            state.selectFX(path)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 8) {
                    Image("OverviewFXCube").renderingMode(.template).resizable().scaledToFit().frame(width: 23, height: 23)
                        .foregroundStyle(c.accent).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(candidate["name"]?.text ?? "FX Steam Launcher").font(TacticalTypography.body.weight(.bold)).lineLimit(2)
                        Text(version).font(TacticalTypography.caption).foregroundStyle(c.muted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? c.accent : c.muted)
                        .accessibilityHidden(true)
                }
                HStack(spacing: 5) {
                    DashboardLED(tone: configured ? .success : .unknown)
                    Text(state.t(configurationKey)).font(TacticalTypography.caption).foregroundStyle(c.text)
                }
                if unavailable {
                    Text(state.t("ui.dashboard.unavailable"))
                        .font(TacticalTypography.caption)
                        .foregroundStyle(c.muted)
                } else if let liveStatus, let liveStatusKey {
                    HStack(spacing: 5) {
                        DashboardLED(tone: liveStatus.tone)
                        Text(state.t(liveStatusKey)).font(TacticalTypography.caption).foregroundStyle(c.text)
                    }
                }
                Text(state.t("ui.dashboard.selected")).font(TacticalTypography.caption.weight(.semibold))
                    .foregroundStyle(c.ink)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(c.yellow, in: RoundedRectangle(cornerRadius: 4))
                    .opacity(selected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .buttonStyle(FXCandidateStyle(selected: selected))
        .disabled(tasks.busy || unavailable || path.isEmpty)
        .help(path)
        .accessibilityLabel(accessibilityStatus.joined(separator: ", "))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    @ViewBuilder private var fxActions: some View {
        TacticalButton(title: state.t("ui.316"), symbol: "play.fill",
                       loading: state.guiRecords[GUIAction.startFX.rawValue]?.status == .running,
                       disabledReason: actionDisabledReason, emphasized: true) { state.perform(.startFX) }
        TacticalButton(title: state.t("ui.323"), symbol: "stop.fill", disabledReason: state.t("ui.363")) {}
        TacticalButton(title: state.t("ui.272"), symbol: "arrow.clockwise", disabledReason: state.t("ui.363")) {}
    }
    private var actionDisabledReason: String? {
        if tasks.busy { return state.t("ui.224") }
        if state.fxSelection.selected == nil { return state.t("ui.fx.choose") }
        return nil
    }
    private var scanWarning: String {
        let issues = state.results["list_fx_versions"]?["issues"]?.array.compactMap(\.text) ?? []
        return state.t(issues.contains("DIRECTORY_UNAVAILABLE") ? "ui.227" : "ui.228")
    }
    private var cityBanner: some View {
        GeometryReader { geometry in
            Image("SuperEarthCityCinematic")
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .offset(y: geometry.size.width * 0.026)
                .clipped()
                .mask {
                    LinearGradient(stops: [.init(color: .white, location: 0.88), .init(color: .white.opacity(0.7), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
        }
        .frame(height: 160)
        .clipShape(RoundedRectangle(cornerRadius: TacticalControlMetrics.cardRadius))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
    private var operationTarget: String {
        guard let target = state.fxSelection.selected else { return state.t("ui.fx.choose") }
        let name = target["name"]?.text ?? "FX Steam Launcher"
        return state.t("ui.dashboard.operationTarget") + " " + name + " · " + displayVersion(target)
    }
    private func displayVersion(_ candidate: [String: JSONValue]) -> String {
        guard let version = candidate["version"]?.text, !version.isEmpty, version != "unknown" else {
            return state.t("ui.366")
        }
        return version
    }
    private var launchControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            launchButton.frame(maxWidth: .infinity)
            let workflow = state.environmentWorkflow
            if workflow.launchesGame && (workflow.active || workflow.failure != nil) {
                LaunchProgressView(state: state)
            }
        }
    }
    private var launchButton: some View {
        TacticalButton(title: state.t("ui.176"), symbol: "play.fill", primary: true, loading: state.environmentWorkflow.active && state.environmentWorkflow.launchesGame, fillsWidth: true) { state.perform(.game) }
            .accessibilityIdentifier("dashboard.launch")
            .disabled(!state.canStartDashboardGame)
    }

}

private extension Dictionary where Key == String, Value == JSONValue {
    var overviewCandidatePath: String { self["path"]?.text ?? "" }
}

private struct FXCandidateStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isFocused) private var focused
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let c = TacticalColors(scheme: scheme)
        let shape = RoundedRectangle(cornerRadius: TacticalControlMetrics.cardRadius)
        let fill = if selected { enabled && configuration.isPressed ? c.pressed : enabled && hovered ? c.selectedHover : c.selected }
            else if enabled && configuration.isPressed { c.pressed }
            else if enabled && hovered { c.hover }
            else { c.elevated }
        configuration.label
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(selected || focused ? c.accent : c.line,
                                        lineWidth: focused ? TacticalControlMetrics.emphasisBorder : TacticalControlMetrics.border))
            .contentShape(shape)
            .onHover { hovered = $0 }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovered)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selected)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

enum DashboardDetail {
    case memory, network
}

private struct DashboardCards<Graphics: View>: View {
    @ObservedObject var network: HostNetworkMonitor
    @ObservedObject var memory: HostMemoryMonitor
    let language: String
    let compact: Bool
    @Binding var detail: DashboardDetail
    let graphics: Graphics

    var body: some View {
        let snapshot = network.snapshot
        let display = memory.display
        let locale = Locale(identifier: language)
        TacticalAdaptiveLayout(minimumWidth: 162, maximumColumns: 4, fillsPartialRows: false, compactColumns: 2) {
            detailButton(.memory) {
                DashboardSummary(title: t("ui.memory.short"), symbol: "memorychip", compact: compact,
                                 selected: detail == .memory) {
                    DashboardMemoryReading(display: display, language: language, prominent: false)
                } status: {
                    DashboardStatusPill(title: t(display.pressure.dashboardPressureKey), level: display.pressure)
                }
            }
            .accessibilityIdentifier("dashboard.memory-card")
            graphics
            detailButton(.network) {
                DashboardSummary(title: t("ui.hostNet.title"), symbol: "network", compact: compact,
                                 selected: detail == .network) {
                    let latency = DashboardValue(number: snapshot.latency.map { networkNumber($0, language: language) },
                                                 unit: "ms", fallback: t("ui.dashboard.notMeasured"), size: 16)
                    let measuredLoss = snapshot.dashboardLoss.map {
                        $0.formatted(.percent.precision(.fractionLength(1)).locale(locale))
                    }
                    let loss = Text(t("ui.dashboard.probeLoss") + " " + (measuredLoss ?? t("ui.dashboard.notMeasured")))
                        .font(TacticalTypography.caption).monospacedDigit()
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            latency.fixedSize()
                            Spacer(minLength: 0)
                            loss.fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            latency
                            loss.fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    HStack(spacing: 12) {
                        DashboardNetworkLight(title: "IPv4", status: snapshot.dashboardIPv4, language: language)
                        DashboardNetworkLight(title: "UDP", status: snapshot.udp.status, language: language)
                    }
                } status: {
                    DashboardStatusPill(title: t(snapshot.dashboardQuality.key), level: snapshot.dashboardQuality.level)
                }
            }
            .accessibilityIdentifier("dashboard.host-network")

            let multiplayer = snapshot.multiplayer
            DashboardSummary(title: t("ui.191"), symbol: "person.2", compact: compact, statusBelowTitle: true) {
                if multiplayer.badgeKey != multiplayer.textKey {
                    Text(t(multiplayer.textKey)).font(TacticalTypography.caption.weight(.medium))
                        .lineLimit(2).minimumScaleFactor(0.8)
                }
            } status: {
                DashboardStatusPill(title: t(multiplayer.badgeKey), level: multiplayer.level)
            }
            .help(t("ui.hostNet.scope"))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("dashboard.multiplayer")
        }
    }

    private func detailButton<Card: View>(_ selection: DashboardDetail, @ViewBuilder card: () -> Card) -> some View {
        Button {
            if detail != selection { detail = selection }
        } label: {
            card()
        }
        .buttonStyle(DashboardPressStyle())
        .accessibilityAddTraits(detail == selection ? .isSelected : [])
    }

    private func t(_ key: String) -> String { NativeStrings.text(key, language: language) }
}

private struct DashboardSummary<Content: View, Status: View>: View {
    let title: String
    let symbol: String
    let compact: Bool
    var selected = false
    var statusBelowTitle = false
    @ViewBuilder let content: () -> Content
    @ViewBuilder let status: () -> Status

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if statusBelowTitle {
                DashboardCardTitle(title: title, symbol: symbol, summary: true)
                content()
                status()
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        DashboardCardTitle(title: title, symbol: symbol, summary: true).fixedSize()
                        Spacer(minLength: 0)
                        status().fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        DashboardCardTitle(title: title, symbol: symbol, summary: true)
                        status()
                    }
                }
                content()
            }
            Spacer(minLength: 0)
        }
        .modifier(DashboardSurface(minimumHeight: compact ? 91 : 98, fillsHeight: true, inset: 10, selected: selected))
        .contentShape(RoundedRectangle(cornerRadius: TacticalControlMetrics.cardRadius))
    }
}

extension HostNetworkStatus {
    var indicatorLevel: HostMemoryLevel {
        switch self {
        case .passed: .normal
        case .failed: .critical
        case .checking: .warning
        case .unverified: .unknown
        }
    }

    var textKey: String {
        switch self {
        case .passed: return "ui.hostNet.status.passed"
        case .failed: return "ui.hostNet.status.failed"
        case .checking: return "ui.hostNet.status.checking"
        case .unverified: return "ui.hostNet.status.unverified"
        }
    }
}

private extension HostNetworkSnapshot.Multiplayer {
    var level: HostMemoryLevel {
        switch self {
        case .available: .normal
        case .limited, .checking: .warning
        case .unavailable: .critical
        case .unverified: .unknown
        }
    }

    var badgeKey: String {
        switch self {
        case .available: "ui.dashboard.available"
        case .limited: "ui.dashboard.limited"
        case .unavailable: "ui.dashboard.unavailable"
        case .checking, .unverified: textKey
        }
    }

    var textKey: String {
        switch self {
        case .available: return "ui.hostNet.multiplayer.available"
        case .limited: return "ui.hostNet.multiplayer.limited"
        case .unavailable: return "ui.hostNet.multiplayer.unavailable"
        case .checking: return "ui.hostNet.multiplayer.checking"
        case .unverified: return "ui.hostNet.multiplayer.unverified"
        }
    }
}

extension HostProbeReason {
    var textKey: String {
        switch self {
        case .offline: return "ui.hostNet.reason.offline"
        case .noRoute: return "ui.hostNet.reason.noRoute"
        case .denied: return "ui.hostNet.reason.denied"
        case .dns: return "ui.hostNet.reason.dns"
        case .noReply: return "ui.hostNet.reason.noReply"
        case .endpoint: return "ui.hostNet.reason.endpoint"
        case .confirming: return "ui.hostNet.reason.confirming"
        case .expired: return "ui.hostNet.reason.expired"
        case .invalidMapping: return "ui.hostNet.reason.endpoint"
        case .timeout: return "ui.hostNet.reason.noReply"
        }
    }
}

private struct DashboardLED: View {
    let tone: DashboardStatus.Tone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private var color: Color {
        let c = TacticalColors(scheme: scheme)
        switch tone {
        case .success: return c.success
        case .working, .pending: return c.accent
        case .failed: return c.error
        case .unknown: return c.unknown
        }
    }

    var body: some View {
        ZStack {
            Circle().fill(color.opacity(tone == .unknown ? 0 : 0.12)).frame(width: 20, height: 20)
            Circle().fill(color).frame(width: 12, height: 12)
        }
        .frame(width: 20, height: 20)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: tone)
        .accessibilityHidden(true)
    }
}

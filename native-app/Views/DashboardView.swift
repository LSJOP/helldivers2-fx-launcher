import SwiftUI
import UniformTypeIdentifiers

struct DashboardView: View {
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var compactOverview = false
    @State private var locatingFX = false
    @State private var scanningFX = false
    private var c: TacticalColors { TacticalColors(scheme: scheme) }
    var body: some View {
        overview
        .foregroundStyle(c.text).font(TacticalTypography.body)
        .fileImporter(isPresented: $locatingFX, allowedContentTypes: [.applicationBundle]) { result in
            if case .success(let url) = result { state.scanFX(manualPath: url.path) }
        }
        .onChange(of: tasks.busy) { _, busy in
            if !busy { scanningFX = false }
        }
    }
    private var overview: some View {
        VStack(alignment: .leading, spacing: compactOverview ? 12 : TacticalSpacing.panel) {
            hero
            DashboardCards(network: state.hostNetwork, memory: state.hostMemory, language: state.languageCode,
                           compact: compactOverview, detail: $state.dashboardDetail, dx11: dx11Card)
            ZStack(alignment: .topLeading) {
                switch state.dashboardDetail {
                case .memory: DashboardMemoryCard(monitor: state.hostMemory, state: state, tasks: tasks).transition(.opacity)
                case .dx11: graphicsDetail.transition(.opacity)
                case .network: DashboardNetworkDetail(monitor: state.hostNetwork, state: state, tasks: tasks).transition(.opacity)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .frame(height: state.dashboardDetail == .dx11 ? nil : (compactOverview ? 328 : 318), alignment: .topLeading)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: state.dashboardDetail)
            .background(c.panel, in: RoundedRectangle(cornerRadius: TacticalControlMetrics.cardRadius))
            .overlay(RoundedRectangle(cornerRadius: TacticalControlMetrics.cardRadius)
                .strokeBorder(c.line, lineWidth: TacticalControlMetrics.border))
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
        .onGeometryChange(for: Bool.self) { $0.size.width < TacticalAdaptiveLayout.compactWidth } action: { compactOverview = $0 }
    }
    private var dx11Card: some View {
        let status = state.dx11DashboardStatus
        return DashboardStatusCard(title: "DX11", value: state.t(status.textKey), symbol: "cpu", tone: status.tone,
                                   compact: compactOverview)
            .accessibilityIdentifier("dashboard.dx11")
    }
    private var compatibilityPicker: some View {
        let label = state.t("ui.graphics.tool")
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(label).foregroundStyle(c.muted).fixedSize()
                Spacer(minLength: 0)
                compatibilitySegments
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(label).foregroundStyle(c.muted)
                compatibilitySegments
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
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
                        .padding(.horizontal, 12)
                        .frame(minHeight: 26)
                        .background(selected ? c.yellow : c.elevated, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(c.secondary, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(c.line))
        .fixedSize()
        .disabled(!state.canSelectCompatibilityTool)
    }

    private var graphicsDetail: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(state.t("ui.graphics.title"), systemImage: "display").font(TacticalTypography.module)
            compatibilityPicker
            if let tool = state.compatibilityTool {
                HStack(spacing: 12) {
                    Text(state.t("ui.graphics.toggle")).foregroundStyle(c.muted)
                    Spacer(minLength: 6)
                    switch tool {
                    case .protonJE:
                        Toggle(state.t("ui.graphics.toggle"), isOn: Binding(
                            get: { state.effectiveDXMT }, set: state.selectDXMT
                        ))
                        .labelsHidden().toggleStyle(.switch).tint(c.yellow)
                        .disabled(!state.canSelectCompatibilityTool)
                        .accessibilityIdentifier("graphics.dxmt")
                        .transition(.opacity)
                    case .protonFX:
                        Text(state.t("ui.graphics.enabled")).foregroundStyle(c.text)
                            .fixedSize().transition(.opacity)
                    }
                }
                .frame(minHeight: 26)
                HStack(spacing: 12) {
                    Text(state.t("ui.graphics.toolVersion")).foregroundStyle(c.muted)
                    Spacer(minLength: 6)
                    Text(state.compatibilityVersionText).monospacedDigit()
                    if tool == .protonFX, state.protonFXUpdateAvailable == true {
                        Text(state.t("ui.graphics.updateAvailable"))
                            .font(TacticalTypography.caption.weight(.semibold))
                            .foregroundStyle(c.accent)
                    }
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
                .frame(minHeight: 20)
                .textSelection(.enabled)
                .accessibilityElement(children: .combine)
            } else if let steamTool = state.externalSteamTool {
                TacticalInfoRow(title: state.t("ui.graphics.steamTool"), value: steamTool)
            }
            if state.compatibilityTool == .protonFX, let error = state.graphicsError {
                let message = switch error.details["reason"]?.text {
                case "proton_fx_not_installed": "ui.graphics.toolMissing"
                case "proton_fx_runtime_missing": "ui.graphics.fxRuntimeMissing"
                case "proton_fx_wmtr_unavailable": "ui.graphics.fxMetalMissing"
                default: "ui.graphics.failure"
                }
                TacticalWarningBanner(text: state.t(message), isError: true)
            } else if state.compatibilityTool != .protonFX {
                if state.graphicsPreservedTool {
                    Text(state.t("ui.graphics.customTool")).font(TacticalTypography.caption)
                    TacticalButton(title: state.t("ui.graphics.restoreTool"), symbol: "arrow.uturn.backward",
                                   disabledReason: tasks.busy ? state.t("ui.224") : nil) {
                        state.startEnvironmentWorkflow(launchGame: false, restoreTool: true)
                    }
                }
                if let error = state.graphicsError {
                    TacticalWarningBanner(text: state.t(error.code == "PROTON_FX_HANDOFF_REQUIRED"
                                                        ? "ui.graphics.fxHandoff" : "ui.graphics.failure"), isError: true)
                }
                if state.compatibilityTool == .protonJE
                    && (state.graphicsError != nil || (state.graphicsChoice == .dx12 && state.graphicsHasTransaction)) {
                    TacticalButton(title: state.t("ui.graphics.restore"), symbol: "arrow.uturn.backward",
                                   disabledReason: tasks.busy ? state.t("ui.224") : nil) { state.recoverDX12() }
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: state.compatibilityTool)
        .accessibilityIdentifier("dashboard.dx11-detail")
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
            if state.results["list_fx_versions"]?["scan_incomplete"]?.boolean == true {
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
                HStack(spacing: 8) { fxActions }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 8) { fxActions }
            }
            .accessibilityIdentifier("dashboard.fx-actions")
            GUIActionFeedback(state: state, methods: [GUIAction.startFX.rawValue])
        }
        .padding(TacticalSpacing.panel)
        .background { TacticalCommandFrame().fill(c.panel) }
        .overlay {
            TacticalCommandFrame().stroke(c.line, lineWidth: TacticalControlMetrics.border)
                .overlay { TacticalCommandFrame(accentsOnly: true).stroke(c.yellow, lineWidth: TacticalControlMetrics.emphasisBorder) }
                .allowsHitTesting(false).accessibilityHidden(true)
        }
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
        TacticalButton(title: state.t("ui.fx.rescan"), symbol: "arrow.clockwise", loading: scanningFX && tasks.busy,
                       disabledReason: tasks.busy ? state.t("ui.224") : nil) { scanningFX = true; state.scanFX() }
    }
    private var locateButton: some View {
        TacticalButton(title: state.t("ui.fx.locate"), symbol: "folder.badge.plus",
                       disabledReason: tasks.busy ? state.t("ui.224") : nil) { locatingFX = true }
    }
    private func fxCandidate(_ candidate: [String: JSONValue]) -> some View {
        let path = candidate["path"]?.text ?? ""
        let selected = !path.isEmpty && state.fxSelection.selectedPath == path
        let version = displayVersion(candidate)
        let status = selected ? DashboardStatus.resolve(key: "fx_host_running", stage: .startingFX, session: statusSession,
                                                        workflow: statusWorkflow, evidence: statusEvidence,
                                                        stale: state.stale) : DashboardStatus(tone: .unknown, textKey: "ui.368")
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
                    DashboardLED(tone: status.tone)
                    Text(state.t(status.textKey)).font(TacticalTypography.caption).foregroundStyle(c.text)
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
        .disabled(tasks.busy || path.isEmpty)
        .help(path)
        .accessibilityLabel((candidate["name"]?.text ?? "FX Steam Launcher") + ", " + version + ", " + state.t(status.textKey) + ", " + path)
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
            if state.environmentWorkflow.launchesGame || state.operationError != nil {
                LaunchProgressView(state: state)
            }
        }
    }
    private var launchButton: some View {
        TacticalButton(title: state.t("ui.176"), symbol: "play.fill", primary: true, loading: state.environmentWorkflow.active && state.environmentWorkflow.launchesGame, fillsWidth: true) { state.perform(.game) }
            .accessibilityIdentifier("dashboard.launch")
            .disabled(tasks.busy)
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
    case memory, dx11, network
}

private struct DashboardCards<DX11: View>: View {
    @ObservedObject var network: HostNetworkMonitor
    @ObservedObject var memory: HostMemoryMonitor
    let language: String
    let compact: Bool
    @Binding var detail: DashboardDetail
    @Environment(\.colorScheme) private var scheme
    let dx11: DX11

    var body: some View {
        let snapshot = network.snapshot
        let multiplayer = snapshot.multiplayer
        let title = t("ui.191")
        let value = t(multiplayer.textKey)
        let help = value + "\n" + t("ui.hostNet.scope")
        TacticalAdaptiveLayout(minimumWidth: 125, maximumColumns: 4, fillsPartialRows: false) {
            detailButton(.memory) {
                DashboardCard(title: t("ui.memory.short"), symbol: "memorychip", compact: compact,
                              selected: detail == .memory) {
                    Text(memoryValue(memory.display.used, locale: Locale(identifier: language), includeUnit: false) + " / " +
                         memoryValue(memory.display.physical, locale: Locale(identifier: language)))
                        .font(TacticalTypography.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    MemoryProgress(fraction: memory.display.fraction, level: memory.display.pressure, thickness: 3)
                } trailing: {
                    DashboardMetricLight(level: memory.display.pressure)
                }
            }
            .accessibilityIdentifier("dashboard.memory-card")
            .accessibilityValue(t(memory.display.pressure.pressureKey))
            detailButton(.dx11) { dx11 }
            detailButton(.network) {
                DashboardCard(title: t("ui.hostNet.title"), symbol: "network", compact: compact,
                              selected: detail == .network) {
                    HStack(spacing: compact ? 4 : 8) {
                        probe("IPv4", snapshot.udpFamily == 4 ? snapshot.udp : snapshot.ipv4,
                              override: snapshot.ipv6Only ? .failed : nil)
                        probe("UDP", snapshot.udp)
                    }
                    Text(snapshot.latency.map { networkMilliseconds($0, language: language) } ?? "—")
                        .font(TacticalTypography.caption).monospacedDigit().lineLimit(1)
                }
            }
            .accessibilityIdentifier("dashboard.host-network")

            DashboardStatusCard(title: title, value: value, symbol: "person.2", tone: tone(multiplayer),
                                compact: compact, tooltip: help)
                .accessibilityIdentifier("dashboard.multiplayer")
        }
    }

    private func detailButton<Card: View>(_ selection: DashboardDetail, @ViewBuilder card: () -> Card) -> some View {
        Button {
            if detail != selection { detail = selection }
        } label: {
            card()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(detail == selection ? .isSelected : [])
    }

    private func probe(_ label: String, _ item: HostNetworkObservation, override: HostNetworkStatus? = nil) -> some View {
        let status = override ?? item.status
        let result = t(status.textKey)
        let time = item.checkedAt.map { $0.formatted(.dateTime.month().day().hour().minute().second().locale(Locale(identifier: language))) }
        let latency = item.rtt.map { $0.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: language))) + " ms" }
        let rate = item.recentSuccessRate.map { $0.formatted(.percent.precision(.fractionLength(0)).locale(Locale(identifier: language))) }
        var lines = [label + " · " + result, t("ui.hostNet.checkedAt") + " · " + (time ?? "—")]
        if label == "UDP" {
            lines.append(t("ui.hostNet.rtt") + " · " + (latency ?? "—"))
            lines.append(t("ui.hostNet.successRate") + " · " + (rate ?? "—"))
        }
        if let reason = item.reason { lines.append(t(reason.textKey)) }
        return HStack(spacing: compact ? 0 : 5) {
            DashboardMetricLight(level: status.indicatorLevel)
            Text(verbatim: label).font(.system(size: compact ? 10 : 13, weight: .medium)).fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: result))
        .help(lines.joined(separator: "\n"))
        .accessibilityIdentifier("dashboard.network." + label.lowercased())
    }

    private func t(_ key: String) -> String { NativeStrings.text(key, language: language) }

    private func tone(_ status: HostNetworkSnapshot.Multiplayer) -> DashboardStatus.Tone {
        switch status {
        case .available: return .success
        case .limited: return .working
        case .unavailable: return .failed
        case .checking: return .working
        case .unverified: return .unknown
        }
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
        case .proxyUnverified: return "ui.hostNet.reason.proxyUnverified"
        case .ipv6Only: return "ui.hostNet.reason.noRoute"
        case .exitUnverified, .invalidMapping: return "ui.hostNet.reason.endpoint"
        case .udpUnreachable, .timeout: return "ui.hostNet.reason.noReply"
        case .tls: return "ui.hostNet.reason.tls"
        }
    }
}

private struct DashboardStatusCard: View {
    let title: String
    let value: String
    let symbol: String
    let tone: DashboardStatus.Tone
    let compact: Bool
    var tooltip: String? = nil
    var selected = false

    var body: some View {
        let card = DashboardCard(title: title, symbol: symbol, compact: compact, selected: selected) {
            Text(value).font(.system(size: 13, weight: .medium)).lineLimit(2).minimumScaleFactor(0.8)
        } trailing: {
            DashboardLED(tone: tone, animateWorking: title == "DX11")
        }
        .accessibilityElement(children: .combine)

        if let tooltip { card.help(tooltip) } else { card }
    }
}

private struct DashboardCard<Content: View, Trailing: View>: View {
    let title: String
    let symbol: String
    let compact: Bool
    let content: Content
    let trailing: Trailing
    let selected: Bool
    init(title: String, symbol: String, compact: Bool, selected: Bool = false, @ViewBuilder content: () -> Content,
         @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.symbol = symbol
        self.compact = compact
        self.selected = selected
        self.content = content()
        self.trailing = trailing()
    }
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let c = TacticalColors(scheme: scheme)
        let iconSize: CGFloat = compact ? 22 : 28
        HStack(spacing: compact ? 5 : 8) {
            Image(systemName: symbol).font(.system(size: compact ? 17 : 22))
                .frame(width: iconSize).foregroundStyle(title == "DX11" ? c.yellow : c.accent).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: compact ? 2 : 5) {
                Text(title).font(TacticalTypography.caption).foregroundStyle(c.muted).lineLimit(2).minimumScaleFactor(0.8)
                content.foregroundStyle(c.text)
            }
            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, compact ? 8 : 12).padding(.vertical, compact ? 6 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: compact ? 56 : 72, alignment: .leading)
        .background(c.panel, in: RoundedRectangle(cornerRadius: TacticalControlMetrics.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: TacticalControlMetrics.cardRadius)
            .strokeBorder(selected ? c.yellow : c.line, lineWidth: TacticalControlMetrics.border))
    }
}

private extension DashboardCard where Trailing == EmptyView {
    init(title: String, symbol: String, compact: Bool, selected: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(title: title, symbol: symbol, compact: compact, selected: selected, content: content, trailing: { EmptyView() })
    }
}

private struct DashboardLED: View {
    let tone: DashboardStatus.Tone
    var animateWorking = false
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
            let halo = Circle().fill(color.opacity(tone == .unknown ? 0 : 0.12)).frame(width: 20, height: 20)
            if animateWorking && tone == .working && !reduceMotion {
                halo.phaseAnimator([false, true]) { shape, expanded in
                    shape.scaleEffect(expanded ? 1.25 : 1)
                        .opacity(expanded ? 0.4 : 1)
                } animation: { _ in .easeInOut(duration: 0.65) }
            } else {
                halo
            }
            Circle().fill(color).frame(width: 12, height: 12)
        }
        .frame(width: 20, height: 20)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: tone)
        .accessibilityHidden(true)
    }
}

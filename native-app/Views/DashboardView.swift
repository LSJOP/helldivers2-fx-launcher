import SwiftUI
import UniformTypeIdentifiers

struct DashboardView: View {
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var compactOverview = false
    @State private var wideOverview = false
    @State private var locatingFX = false
    @State private var checkedEnvironmentPath: String?
    @AppStorage("DashboardLeftDetail") private var leftDetail: DashboardLeftDetail = .graphics
    @AppStorage(DashboardRightDetail.preferenceKey) private var rightDetail: DashboardRightDetail = .memory
    private var c: TacticalColors { TacticalColors(scheme: scheme, theme: interfaceTheme) }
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
                           compact: compactOverview, left: $leftDetail, right: $rightDetail,
                           graphicsStatus: state.graphicsDashboardStatus, frameRate: state.lastFrameRateRecord)
            let layout = wideOverview
                ? AnyLayout(DashboardPairedLayout(spacing: 12))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            layout {
                DashboardDetailPanel(showFirst: leftDetail == .graphics) {
                    graphicsDetail
                } second: {
                    DashboardFrameRateDetail(record: state.lastFrameRateRecord, language: state.languageCode,
                        fillsHeight: wideOverview,
                        official: state.showsOfficialMetalFX, fxRunning: state.selectedFXRunning == true,
                        focusFX: state.focusOfficialFX,
                        metalFX: state.showsMetalFXPreference
                            ? Binding(get: { state.metalFXRequested }, set: { state.requestMetalFX($0) }) : nil,
                        quality: Binding(get: { state.metalFXQuality }, set: { state.selectMetalFXQuality($0) }),
                        metalFXState: state.metalFXPresentationState,
                        completedDisplayRates: state.metalFXCompletedDisplayRates)
                }
                DashboardDetailPanel(showFirst: rightDetail == .network) {
                    DashboardNetworkDetail(monitor: state.hostNetwork, state: state, tasks: tasks,
                                           fillsHeight: wideOverview, active: rightDetail == .network)
                } second: {
                    DashboardMemoryCard(monitor: state.hostMemory, state: state, tasks: tasks,
                                        fillsHeight: wideOverview, active: rightDetail == .memory)
                }
            }
            launchControls
            fxControl
            InterfaceThemeCard(state: state)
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

    private var compatibilitySegments: some View {
        HStack(spacing: 8) {
            ForEach(CompatibilityTool.allCases, id: \.self) { tool in
                graphicsOption(tool.rawValue, selected: state.compatibilityTool == tool,
                               enabled: state.canSelectCompatibilityTool, identifier: "graphics.tool.\(tool.rawValue)") {
                    state.selectCompatibilityTool(tool)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(state.t("ui.graphics.tool"))
    }

    private var directXOptions: some View {
        HStack(spacing: 8) {
            ForEach([GraphicsMode.dx11, .dx12], id: \.self) { mode in
                graphicsOption(mode == .dx11 ? "DirectX 11" : "DirectX 12",
                               selected: state.selectedGraphicsMode == mode,
                               enabled: state.canSelectGraphicsMode(mode), identifier: "graphics.directx.\(mode.rawValue)") {
                    state.selectGraphicsMode(mode)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(state.t("ui.dashboard.graphics.field"))
    }

    private func graphicsOption(_ title: String, selected: Bool, enabled: Bool,
                                identifier: String, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return Button(action: action) {
            Text(verbatim: title)
                .font(TacticalTypography.body.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 24)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 34)
                .overlay(alignment: .leading) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.leading, 10)
                        .opacity(selected ? 1 : 0)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(selected ? c.ink : enabled ? c.text : c.muted)
                .background(selected ? c.yellow : enabled ? c.secondary : c.disabled, in: shape)
                .overlay { shape.strokeBorder(selected ? c.accent.opacity(0.45) : c.line, lineWidth: 1) }
                .opacity(selected && !enabled ? 0.84 : 1)
                .contentShape(shape)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: selected)
        }
        .buttonStyle(DashboardPressStyle())
        .disabled(!enabled)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func graphicsChoiceGroup<Options: View>(_ title: String, @ViewBuilder options: () -> Options) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(TacticalTypography.caption.weight(.semibold))
                .foregroundStyle(c.muted)
                // Each options row already supplies this group name to VoiceOver.
                .accessibilityHidden(true)
            options()
        }
    }

    @ViewBuilder private var graphicsSectionGap: some View {
        if wideOverview {
            Spacer(minLength: 14)
        } else {
            Color.clear.frame(height: 14).accessibilityHidden(true).allowsHitTesting(false)
        }
    }

    private var graphicsDetail: some View {
        VStack(alignment: .leading, spacing: 0) {
            DashboardCardTitle(title: state.t("ui.graphics.title"), symbol: "display")
                .padding(.bottom, 14)
            graphicsChoiceGroup(state.t("ui.graphics.tool")) { compatibilitySegments }
            // Share surplus height between the options and their metadata, so
            // the paired card can grow without leaving a single empty band.
            graphicsSectionGap
            graphicsChoiceGroup(state.t("ui.dashboard.graphics.field")) { directXOptions }
            graphicsSectionGap
            VStack(alignment: .leading, spacing: 10) {
                DashboardDivider()
                graphicsRuntimeVersion
                graphicsSwitchFeedback
                if state.showsMetalFXPreference && state.metalFXPresentationState == .incompatibleOff {
                    Text(state.t("ui.fxfg.state.incompatibleOff"))
                        .font(TacticalTypography.caption)
                        .foregroundStyle(c.muted)
                }
                if state.graphicsPreservedTool && state.compatibilityTool != .protonFX {
                    Text(state.t("ui.graphics.customTool")).font(TacticalTypography.caption)
                    TacticalButton(title: state.t("ui.graphics.restoreTool"), symbol: "arrow.uturn.backward",
                                   disabledReason: tasks.busy ? state.t("ui.224") : nil) {
                        state.startEnvironmentWorkflow(launchGame: false, restoreTool: true)
                    }
                }
            }
        }
        .modifier(DashboardSurface(fillsHeight: wideOverview))
        .accessibilityIdentifier("dashboard.graphics-configuration")
    }

    @ViewBuilder private var graphicsRuntimeVersion: some View {
        if let tool = state.compatibilityTool {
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
        } else if let steamTool = state.externalSteamTool {
            TacticalInfoRow(title: state.t("ui.graphics.steamTool"), value: steamTool)
        }
    }

    private var graphicsSwitchFeedback: some View {
        ZStack(alignment: .topLeading) {
            if state.graphicsSwitching, let target = state.graphicsTarget {
                GraphicsSwitchProgress(target: target, language: state.languageCode, progress: state.graphicsProgress,
                                       colors: c, reduceMotion: reduceMotion)
            } else if let error = state.graphicsError, state.graphicsTarget != nil,
                      !state.environmentWorkflow.launchesGame {
                let message = error.message(state.languageCode)
                let unconfirmed = state.t("ui.graphics.session.unconfirmed")
                VStack(alignment: .leading, spacing: 2) {
                    Text([state.graphicsTarget, state.t("ui.graphics.failure")].compactMap { $0 }.joined(separator: " · "))
                        .fontWeight(.semibold)
                    Text(message).foregroundStyle(state.graphicsRecoveryRequired && message == unconfirmed ? c.warning : c.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    TacticalActionRow {
                        if let recovery = error.details["recovery"]?.text {
                            Text(state.t(recovery == "restored" ? "ui.graphics.session.restored" : "ui.graphics.session.unchanged"))
                        } else if state.graphicsRecoveryRequired && message != unconfirmed {
                            Text(unconfirmed).foregroundStyle(c.warning)
                        }
                        CredentialRecoveryAction(state: state, error: error)
                        if state.canRetryGraphicsSwitch {
                            Button(state.t("ui.graphics.session.retry")) { state.retryGraphicsSwitch() }
                                .controlSize(.small)
                        }
                    }
                }
                .accessibilityIdentifier("graphics.switch-error")
            } else {
                let status = state.graphicsConfigurationStatus
                let title = [state.t(status.textKey), status.tone == .success ? state.t("ui.dashboard.dx11.active") : nil]
                    .compactMap { $0 }.joined(separator: " · ")
                // Keep the generic unverified state once if the runtime
                // row already shows it. A real configuration, renderer, or
                // update signal must still appear independently.
                let unverified = status.textKey == "ui.graphics.toolUnverified"
                let genericUnverified = state.t("ui.368")
                let repeatsVersion = unverified && state.compatibilityTool != nil &&
                    state.compatibilityVersionText == genericUnverified
                let update = state.compatibilityTool == .protonFX ? state.protonFXUpdateStatus : nil
                let repeatsConfiguration = unverified && update == genericUnverified
                if !repeatsVersion || (update != nil && !repeatsConfiguration) {
                    VStack(alignment: .leading, spacing: 4) {
                        if !repeatsVersion {
                            DashboardStatusPill(title: title, level: status.level)
                                .accessibilityIdentifier("graphics.configuration-status")
                        }
                        if let update, !repeatsConfiguration {
                            Text(update)
                                .foregroundStyle(state.protonFXUpdateAvailable == true ? c.accent : c.muted)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .accessibilityIdentifier("graphics.proton-fx-update-status")
                        }
                    }
                }
            }
        }
        .font(TacticalTypography.caption)
        .transition(.opacity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: state.graphicsSwitching)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: compactOverview ? 10 : 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("HELLDIVERS 2").font(TacticalTypography.brand)
                        .foregroundStyle(interfaceTheme == .annihilation && LocalThemeArtwork.active ? Color.white : c.accent)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .accessibilityIdentifier("page.title").accessibilityAddTraits(.isHeader)
                    Text(state.t("ui.brand.name")).font(.system(size: 18, weight: .semibold)).foregroundStyle(c.text)
                        .lineLimit(2).minimumScaleFactor(0.75)
                }.frame(maxWidth: 380, alignment: .leading)
                HStack(spacing: 10) {
                    Text(state.t(interfaceTheme == .superEarth ? "ui.291" : "ui.theme.annihilationTerminal")).font(TacticalTypography.caption.weight(.bold))
                        .foregroundStyle(c.ink).padding(.horizontal, 12).padding(.vertical, 6)
                        .background(c.yellow)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: compactOverview ? 178 : 214, alignment: .leading)
            .tacticalHeroAnchor()
        }
    }
    private var fxControl: some View {
        VStack(alignment: .leading, spacing: 14) {
            fxHeading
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
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    fxManagementActions.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 12)
                    fxScanActions.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 8) {
                    ViewThatFits(in: .horizontal) {
                        fxManagementActions.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 8) {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 8) { startFXButton; stopFXButton; restartFXButton }
                                    .fixedSize(horizontal: true, vertical: false)
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 8) { startFXButton; stopFXButton }
                                    restartFXButton
                                }
                            }
                            checkEnvironmentButton
                        }
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack { Spacer(minLength: 0); fxScanActions.fixedSize(horizontal: true, vertical: false) }
                        VStack(alignment: .trailing, spacing: 8) { scanButton; locateButton }
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
            .accessibilityIdentifier("dashboard.fx-actions")
            if state.checkingFXEnvironment {
                let stage = state.t(state.environmentCheckProgressKey ?? state.environmentWorkflow.phase.titleKey)
                VStack(alignment: .leading, spacing: 5) {
                    Text(stage).font(TacticalTypography.caption).foregroundStyle(c.muted)
                    ProgressView(value: state.environmentWorkflow.fraction)
                        .accessibilityLabel(stage)
                }
                .accessibilityIdentifier("dashboard.fx-check-environment.progress")
            } else if let error = checkEnvironmentFailure {
                TacticalWarningBanner(text: error.message(state.languageCode), isError: true)
                    .accessibilityIdentifier("dashboard.fx-check-environment.error")
                CredentialRecoveryAction(state: state, error: error)
            }
            GUIActionFeedback(state: state, methods: [GUIAction.startFX.rawValue, GUIAction.stopFX.rawValue, GUIAction.restartFX.rawValue])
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
        } else if let result = state.checkFXEnvironmentSuccessKey {
            key = result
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
        let configuration = state.environmentStatus(path)
        let configured = configuration == .configured
        let configurationKey = unavailable ? "ui.dashboard.unavailable"
            : configured ? "ui.fx.environment.configured"
            : configuration == .unverified ? "ui.fx.environment.unverified"
            : configuration == .incomplete ? "ui.fx.environment.incomplete" : "ui.fx.environment.notConfigured"
        let accessibilityStatus = [candidate["name"]?.text ?? "FX Steam Launcher", version, state.t(configurationKey), path]
        return Button {
            guard !path.isEmpty else { return }
            state.selectFX(path, userInitiated: true)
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
                    DashboardLED(tone: unavailable ? .unknown : configured ? .success : configuration == .incomplete ? .failed : .unknown)
                    Text(state.t(configurationKey)).font(TacticalTypography.caption).foregroundStyle(c.text)
                }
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
    private var fxManagementActions: some View {
        HStack(spacing: 8) { startFXButton; stopFXButton; restartFXButton; checkEnvironmentButton }
    }
    private var startFXButton: some View {
        TacticalButton(title: state.t("ui.316"), symbol: "play.fill",
                       loading: state.guiRecords[GUIAction.startFX.rawValue]?.status == .running,
                       disabledReason: actionDisabledReason, emphasized: true) { state.perform(.startFX) }
            .accessibilityIdentifier("dashboard.fx-start")
    }
    private var stopFXButton: some View {
        TacticalButton(title: state.t("ui.323"), symbol: "stop.fill",
                       loading: state.guiRecords[GUIAction.stopFX.rawValue]?.status == .running,
                       disabledReason: lifecycleDisabledReason) { state.perform(.stopFX) }
            .accessibilityIdentifier("dashboard.fx-stop")
    }
    private var restartFXButton: some View {
        TacticalButton(title: state.t("ui.272"), symbol: "arrow.clockwise",
                       loading: state.guiRecords[GUIAction.restartFX.rawValue]?.status == .running,
                       disabledReason: lifecycleDisabledReason) { state.perform(.restartFX) }
            .accessibilityIdentifier("dashboard.fx-restart")
    }
    private var lifecycleDisabledReason: String? {
        actionDisabledReason ?? (state.canManageFXLifecycle ? nil : state.t("ui.fx.lifecycle.waiting"))
    }
    private var actionDisabledReason: String? {
        if tasks.busy { return state.t("ui.224") }
        if state.fxSelection.selected == nil { return state.t("ui.fx.choose") }
        if !state.canRequestFXAction { return state.t("ui.fx.lifecycle.waiting") }
        return nil
    }
    private var scanWarning: String {
        let issues = state.results["list_fx_versions"]?["issues"]?.array.compactMap(\.text) ?? []
        return state.t(issues.contains("DIRECTORY_UNAVAILABLE") ? "ui.227" : "ui.228")
    }
    private var cityBanner: some View {
        Group {
            if interfaceTheme == .annihilation, let art = LocalThemeArtwork.image("footer_battle.png") {
                GeometryReader { geometry in
                    Image(nsImage: art).resizable().scaledToFit()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
                .aspectRatio(3, contentMode: .fit)
            } else {
                GeometryReader { geometry in
                    Group {
                        if interfaceTheme == .annihilation {
                            battlefieldFooter(size: geometry.size)
                        } else {
                            Image(interfaceTheme.footer)
                                .resizable()
                                .scaledToFill()
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .offset(y: geometry.size.width * 0.026)
                        }
                    }
                    .clipped()
                }
                .frame(height: 160)
            }
        }
        .id(interfaceTheme)
        .transition(.opacity)
        .mask {
            LinearGradient(stops: [.init(color: .white, location: 0.88), .init(color: .white.opacity(0.7), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .clipShape(RoundedRectangle(cornerRadius: TacticalControlMetrics.cardRadius))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
    private func battlefieldFooter(size: CGSize) -> some View {
        let drawnHeight = max(size.height, size.width * 724 / 2172)
        let cropFromTop = max(0, drawnHeight - size.height) * 0.25
        return Image(interfaceTheme.footer)
            .resizable()
            .scaledToFill()
            .frame(width: size.width, height: drawnHeight)
            .offset(y: -cropFromTop)
            .frame(width: size.width, height: size.height, alignment: .top)
    }

    private func displayVersion(_ candidate: [String: JSONValue]) -> String {
        guard let version = candidate["version"]?.text, !version.isEmpty, version != "unknown" else {
            return state.t("ui.366")
        }
        return version
    }
    private var launchControls: some View {
        let workflow = state.environmentWorkflow
        let launchActive = workflow.launchesGame && workflow.active
        return VStack(alignment: .leading, spacing: 6) {
            ZStack {
                if launchActive {
                    LaunchProgressView(state: state)
                        .transition(.opacity)
                } else {
                    launchButton
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: launchActive)
            if workflow.launchesGame, let failure = workflow.failure {
                TacticalWarningBanner(text: failure.message(state.languageCode), isError: true)
                    .accessibilityIdentifier("dashboard.launch.error")
                CredentialRecoveryAction(state: state, error: failure)
            }
        }
    }
    private var launchButton: some View {
        TacticalButton(title: state.t("ui.176"), symbol: "play.fill", primary: true, fillsWidth: true, playsClick: false) { state.perform(.game) }
            .accessibilityIdentifier("dashboard.launch")
            .tacticalLaunchFlow(enabled: state.canStartDashboardGame, cornerRadius: TacticalControlMetrics.buttonRadius)
            .disabled(!state.canStartDashboardGame)
    }

}

private extension Dictionary where Key == String, Value == JSONValue {
    var overviewCandidatePath: String { self["path"]?.text ?? "" }
}

private struct FXCandidateStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isFocused) private var focused
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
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

private struct GraphicsSwitchProgress: View {
    let target: String
    let language: String
    let progress: GraphicsProgress
    let colors: TacticalColors
    let reduceMotion: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(NativeStrings.text("ui.graphics.session.switching", language: language) + " · " + target)
                    .fontWeight(.semibold)
                Spacer(minLength: 2)
                if let fraction = progress.fraction {
                    Text(fraction.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                }
            }
            if let fraction = progress.fraction {
                ProgressView(value: fraction).progressViewStyle(.linear).tint(colors.yellow)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: fraction)
            } else if reduceMotion {
                Capsule().fill(colors.yellow.opacity(0.65)).frame(height: 4)
            } else {
                ProgressView().progressViewStyle(.linear).tint(colors.yellow)
            }
            if let stage = progress.titleKey {
                Text(NativeStrings.text(stage, language: language)).foregroundStyle(colors.muted)
            }
        }
        .frame(minHeight: 46, alignment: .topLeading)
        .accessibilityIdentifier("graphics.switch-progress")
    }
}

enum DashboardLeftDetail: String {
    case graphics, frameRate
}

enum DashboardRightDetail: String {
    case network, memory

    static let preferenceKey = "DashboardRightDetail"
}

/// Both cards contribute their natural height so selecting a different one
/// does not move the launch action. Only the visible card can be interacted with.
private struct DashboardDetailPanel<First: View, Second: View>: View {
    let showFirst: Bool
    @ViewBuilder let first: () -> First
    @ViewBuilder let second: () -> Second
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            first()
                .opacity(showFirst ? 1 : 0)
                .allowsHitTesting(showFirst)
                .disabled(!showFirst)
                .accessibilityHidden(!showFirst)
            second()
                .opacity(showFirst ? 0 : 1)
                .allowsHitTesting(!showFirst)
                .disabled(showFirst)
                .accessibilityHidden(showFirst)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: showFirst)
    }
}

private struct DashboardCards: View {
    @ObservedObject var network: HostNetworkMonitor
    @ObservedObject var memory: HostMemoryMonitor
    let language: String
    let compact: Bool
    @Binding var left: DashboardLeftDetail
    @Binding var right: DashboardRightDetail
    let graphicsStatus: DashboardStatus
    let frameRate: FXGamePerformance.Record?

    var body: some View {
        let snapshot = network.snapshot
        let display = memory.display
        let locale = Locale(identifier: language)
        TacticalAdaptiveLayout(minimumWidth: 162, maximumColumns: 4, fillsPartialRows: false) {
            detailButton($left, .graphics, id: "graphics") {
                DashboardSummary(title: t("ui.graphics.title"), symbol: "display", compact: compact,
                                 selected: left == .graphics, statusBelowTitle: true) {
                    EmptyView()
                } status: {
                    DashboardStatusPill(title: t(graphicsStatus.textKey), level: graphicsStatus.level)
                }
            }
            .accessibilityIdentifier("dashboard.graphics-status")

            detailButton($left, .frameRate, id: "frame-rate") {
                DashboardSummary(title: t("ui.fps.title"), symbol: "speedometer", compact: compact,
                                 selected: left == .frameRate, statusBelowTitle: true) {
                    DashboardValue(number: frameRate.map { formatFPS($0.average, language: language) },
                                   unit: "FPS", fallback: t("ui.fps.empty"), size: compact ? 22 : 24)
                } status: {
                    if frameRate != nil {
                        Text(t("ui.fps.lastGame")).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
                .font(TacticalTypography.caption)
            }
            .accessibilityIdentifier("dashboard.frame-rate")

            detailButton($right, .network, id: "network") {
                DashboardSummary(title: t("ui.hostNet.title"), symbol: "network", compact: compact,
                                 selected: right == .network) {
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
                    HStack(spacing: 10) {
                        DashboardNetworkLight(title: "IPv4", status: snapshot.dashboardIPv4, language: language)
                        DashboardNetworkLight(title: "UDP", status: snapshot.udp.status, language: language)
                        Spacer(minLength: 0)
                        Text(t(snapshot.dashboardQuality.key)).font(TacticalTypography.caption)
                            .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
                    }
                } status: {
                    DashboardMultiplayerLight(status: snapshot.multiplayer, language: language)
                }
            }
            .accessibilityIdentifier("dashboard.host-network")

            detailButton($right, .memory, id: "memory") {
                DashboardSummary(title: t("ui.memory.short"), symbol: "memorychip", compact: compact,
                                 selected: right == .memory) {
                    DashboardMemoryReading(display: display, language: language, prominent: false)
                } status: {
                    DashboardStatusPill(title: t(display.pressure.dashboardPressureKey), level: display.pressure)
                }
            }
            .accessibilityIdentifier("dashboard.memory-card")
        }
    }

    private func detailButton<Selection: Equatable, Card: View>(_ binding: Binding<Selection>, _ selection: Selection,
                                                               id: String, @ViewBuilder card: () -> Card) -> some View {
        let selected = binding.wrappedValue == selection
        return Button {
            if !selected { binding.wrappedValue = selection }
        } label: {
            card().tacticalSelectedCardFlow(isSelected: selected, cornerRadius: TacticalControlMetrics.cardRadius + 3,
                                            selectionID: id)
        }
        .buttonStyle(DashboardPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func t(_ key: String) -> String { NativeStrings.text(key, language: language) }
}

private func formatFPS(_ value: Double, language: String) -> String {
    value.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: language)))
}

private struct DashboardFrameRateDetail: View {
    let record: FXGamePerformance.Record?
    let language: String
    let fillsHeight: Bool
    let official, fxRunning: Bool
    let focusFX: () -> Void
    let metalFX: Binding<Bool>?
    let quality: Binding<Bool>
    let metalFXState: FXGamePerformance.FrameGeneration.State
    let completedDisplayRates: FXGamePerformance.FrameGeneration.CompletedDisplayRates?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.interfaceTheme) private var interfaceTheme

    private var c: TacticalColors { TacticalColors(scheme: scheme, theme: interfaceTheme) }
    private var locale: Locale { Locale(identifier: language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DashboardCardTitle(title: t("ui.fps.title"), symbol: "speedometer")
            if official {
                officialFrameGeneration
            } else if let metalFX {
                frameGenerationControl(metalFX)
                Picker(t("ui.fxfg.mode"), selection: quality) {
                    Text(t("ui.fxfg.performance")).tag(false)
                    Text(t("ui.fxfg.quality")).tag(true)
                }
                .pickerStyle(.menu)
                .tint(c.accent)
                .accessibilityIdentifier("dashboard.metalfx-mode")
            }
            if let record {
                readings(record)
                Divider().overlay(c.line.opacity(0.35))
                sessionMetrics(record)
                footer(record)
            } else {
                Text(t("ui.fps.empty")).foregroundStyle(.secondary)
            }
            if let metalFX {
                if record == nil {
                    TacticalInfoRow(title: t("ui.fps.average"), value: "—")
                }
                let rates = completedDisplayRates?.matches(record) == true ? completedDisplayRates : nil
                TacticalInfoRow(title: t("ui.fxfg.minimum"), value: fps(rates?.minimum))
                TacticalInfoRow(title: t("ui.fxfg.maximum"), value: fps(rates?.maximum))
                if metalFX.wrappedValue {
                    TacticalInfoRow(title: t("ui.fxfg.original"), value: fps(rates?.original))
                    TacticalInfoRow(title: t("ui.fxfg.generated"), value: fps(rates?.generated))
                    TacticalInfoRow(title: t("ui.fxfg.final"), value: fps(rates?.final))
                }
            }
        }
        .modifier(DashboardSurface(fillsHeight: fillsHeight))
        .accessibilityIdentifier("dashboard.frame-rate-detail")
    }

    @ViewBuilder private var officialFrameGeneration: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(t("ui.fg.official"), systemImage: "film.stack")
                .font(TacticalTypography.body).foregroundStyle(c.text)
            Text(t("ui.fg.settings")).font(TacticalTypography.caption).foregroundStyle(c.muted)
                .fixedSize(horizontal: false, vertical: true)
            if fxRunning {
                TacticalButton(title: t("ui.fg.focus"), symbol: "arrow.up.forward.app") { focusFX() }
                    .accessibilityIdentifier("dashboard.official-fx")
            }
            if let sample = record?.generation {
                Divider().overlay(c.line.opacity(0.35))
                TacticalInfoRow(title: t("ui.fg.snapshot"),
                                value: t(sample.enabled ? "ui.fxfg.state.enabled" : "ui.fxfg.state.off"))
                TacticalInfoRow(title: t("ui.fxfg.original"), value: fps(Double(sample.game)))
                TacticalInfoRow(title: t("ui.fg.screen"), value: fps(Double(sample.screen)))
            }
        }
        .accessibilityIdentifier("dashboard.official-metalfx")
    }

    private func frameGenerationControl(_ preference: Binding<Bool>) -> some View {
        let level: HostMemoryLevel = switch metalFXState {
        case .off, .unsupported, .incompatibleOff: .unknown
        case .waitingForComponent, .waitingForGame, .configuring, .nextLaunch, .enabled,
             .checking, .deploying, .switching, .initializing: .warning
        case .running: .normal
        case .fallback, .unconfirmed, .hostFailed, .prefixFailed, .componentFailed, .sessionFailed: .critical
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                generationToggle(preference).fixedSize()
                Spacer(minLength: 0)
                generationStatus(level).fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                generationToggle(preference)
                generationStatus(level)
            }
        }
    }

    private func generationToggle(_ preference: Binding<Bool>) -> some View {
        Toggle(t("ui.fxfg.toggle"), isOn: preference)
            .toggleStyle(.switch)
            .tint(c.accent)
            .font(TacticalTypography.body.weight(.semibold))
            .accessibilityIdentifier("dashboard.metalfx-request")
    }

    private func generationStatus(_ level: HostMemoryLevel) -> some View {
        DashboardStatusPill(title: t(metalFXState.localizationKey), level: level)
            .accessibilityIdentifier("dashboard.metalfx-status")
    }

    private func fps(_ value: Double?) -> String {
        value.map { formatFPS($0, language: language) + " FPS" } ?? "—"
    }

    private func readings(_ record: FXGamePerformance.Record) -> some View {
        let ceiling = ([120.0, record.average] + [record.median, record.low1].compactMap { $0 }).max() ?? 120
        let scale = (ceiling / 30).rounded(.up) * 30
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                averageDial(record.average, scale: scale)
                comparison(record, scale: scale).frame(minWidth: 130)
            }
            VStack(alignment: .leading, spacing: 12) {
                averageDial(record.average, scale: scale).frame(maxWidth: .infinity)
                comparison(record, scale: scale)
            }
        }
    }

    private func averageDial(_ average: Double, scale: Double) -> some View {
        ZStack {
            Circle().stroke(c.line.opacity(0.6), lineWidth: 7)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0, average / scale))))
                .stroke(c.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(formatFPS(average, language: language))
                    .font(.system(size: 35, weight: .semibold, design: .rounded))
                    .monospacedDigit().minimumScaleFactor(0.65).lineLimit(1)
                Text(t("ui.fps.average"))
                    .font(TacticalTypography.caption).foregroundStyle(c.muted)
                    .minimumScaleFactor(0.7).lineLimit(1)
            }.padding(.horizontal, 11)
        }
        .frame(width: 122, height: 122)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t("ui.fps.average"))
        .accessibilityValue(formatFPS(average, language: language) + " FPS")
    }

    private func comparison(_ record: FXGamePerformance.Record, scale: Double) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            metricBar("ui.fps.median", value: record.median, scale: scale)
            metricBar("ui.fps.low", value: record.low1, scale: scale)
        }
    }

    private func metricBar(_ key: String, value: Double?, scale: Double) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(t(key)).font(TacticalTypography.caption).foregroundStyle(c.muted)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Text(value.map { formatFPS($0, language: language) } ?? "—")
                    .font(.system(size: 17, weight: .semibold)).monospacedDigit().fixedSize()
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(c.line.opacity(0.6))
                    if let value {
                        Capsule().fill(c.accent)
                            .frame(width: geometry.size.width * CGFloat(min(1, max(0, value / scale))))
                    }
                }
            }.frame(height: 4).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func sessionMetrics(_ record: FXGamePerformance.Record) -> some View {
        TacticalAdaptiveLayout(minimumWidth: 85, maximumColumns: 3, fillsPartialRows: false) {
            sessionMetric("ui.fps.hitches", symbol: "waveform.path",
                          value: record.hitchCountOver50ms.map { $0.formatted(.number.locale(locale)) },
                          scope: record.hitchCountOver50ms == nil ? nil : measuredScope(record, hitches: true))
            sessionMetric("ui.fps.longest", symbol: "hourglass",
                          value: record.longestFrameMs.map { $0.formatted(.number.locale(locale)) + " ms" },
                          scope: record.longestFrameMs == nil ? nil : measuredScope(record, hitches: false))
            sessionMetric("ui.fps.runTime", symbol: "clock", value: record.runSeconds.map(duration))
        }
    }

    private func measuredScope(_ record: FXGamePerformance.Record, hitches: Bool) -> String? {
        guard let seconds = record.longFrameWindowSeconds else { return nil }
        let scope = t("ui.fps.longFrames") + " · " + duration(seconds)
        return hitches ? t("ui.fps.hitchScope") + "\n" + scope : scope
    }

    private func sessionMetric(_ key: String, symbol: String, value: String?, scope: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(TacticalTypography.caption).foregroundStyle(c.accent)
                    .accessibilityHidden(true)
                Text(value ?? "—").font(TacticalTypography.body.weight(.semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
            Text(t(key))
                .font(TacticalTypography.caption).foregroundStyle(c.muted)
                .lineLimit(2).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .help(scope ?? "")
        .accessibilityHint(scope ?? "")
    }

    private func footer(_ record: FXGamePerformance.Record) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                tags(record)
                Spacer(minLength: 0)
                sourceLabel.fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                tags(record)
                sourceLabel
            }
        }
    }

    private func tags(_ record: FXGamePerformance.Record) -> some View {
        HStack(spacing: 6) {
            // FX reports the Guest Prefix version, not the Thin JE wrapper version.
            if let proton = record.protonVersion {
                tag("Proton " + proton).help(t("ui.fps.protonSource"))
                    .accessibilityHint(t("ui.fps.protonSource"))
            }
            tag(record.renderer == .dxmt ? "DX11 · DXMT" : "DX12 · Vulkan")
        }
    }

    private func tag(_ text: String) -> some View {
        Text(verbatim: text).font(TacticalTypography.caption.weight(.semibold))
            .foregroundStyle(c.accent).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.75)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(c.accent.opacity(0.10), in: Capsule())
            .overlay { Capsule().strokeBorder(c.accent.opacity(0.35)) }
    }

    private var sourceLabel: some View {
        Label(t("ui.fps.official"), systemImage: "checkmark.seal")
            .font(TacticalTypography.caption).foregroundStyle(c.muted)
            .lineLimit(1).minimumScaleFactor(0.75)
    }

    private func t(_ key: String) -> String { NativeStrings.text(key, language: language) }
    private func duration(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)
            .locale(locale))
    }
}

private struct DashboardMultiplayerLight: View {
    let status: HostNetworkSnapshot.Multiplayer
    let language: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let description = NativeStrings.text(status.textKey, language: language)
        Group {
            if status == .checking && !reduceMotion {
                ProgressView().controlSize(.mini)
            } else {
                DashboardMetricLight(level: status.level)
            }
        }
        .frame(width: 14, height: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description)
        .accessibilityIdentifier("dashboard.multiplayer")
        .help(description + " · " + NativeStrings.text("ui.hostNet.scope", language: language))
    }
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
        case .checking: .warning
        case .limited, .unavailable: .critical
        case .unverified: .unknown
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
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme

    private var color: Color {
        let c = TacticalColors(scheme: scheme, theme: interfaceTheme)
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

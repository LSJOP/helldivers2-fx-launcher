import OSLog
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    let welcome = StartupPresentation()
    let review = EnvironmentReview()
    let hostNetwork = HostNetworkMonitor()
    let hostMemory = HostMemoryMonitor()
    @Published private(set) var autoReclaimMemory = UserDefaults.standard.object(forKey: "AutoReclaimMemoryOnGameExit") as? Bool ?? true
    @Published private(set) var memoryReclaimRunning = false
    @Published private(set) var memoryReclaimResult: String?

    @Published private(set) var interfaceTheme: InterfaceTheme = {
        let saved = UserDefaults.standard.string(forKey: "NativeInterfaceTheme")
            .flatMap(InterfaceTheme.init(rawValue:)) ?? .annihilation
        return saved.artworkAvailable ? saved : .superEarth
    }()
    @Published private(set) var dynamicBorderEnabled = UserDefaults.standard.object(forKey: "NativeDynamicBorderEnabled") as? Bool ?? true
    @Published private(set) var backgroundParticlesEnabled = UserDefaults.standard.object(forKey: "NativeBackgroundParticlesEnabled") as? Bool ?? true
    @Published private(set) var visualEffectTuning = TacticalVisualEffectTuning(
        saved: NativeLocalization.isolatedUXSmoke && !NativeLocalization.isolatedBetaUITuningPersistence ? [:]
            : UserDefaults.standard.dictionary(forKey: TacticalVisualEffectTuning.preferenceKey) ?? [:])

    func setVisualEffectTuning(_ control: TacticalVisualEffectTuning.Control, value: Double) {
        var tuning = visualEffectTuning
        tuning.set(control, to: value)
        saveVisualEffectTuning(tuning)
    }

    func resetVisualEffectTuning() {
        saveVisualEffectTuning(.defaults)
    }

    private func saveVisualEffectTuning(_ tuning: TacticalVisualEffectTuning) {
        guard tuning != visualEffectTuning else { return }
        visualEffectTuning = tuning
        if !NativeLocalization.isolatedUXSmoke || NativeLocalization.isolatedBetaUITuningPersistence {
            UserDefaults.standard.set(tuning.preferences, forKey: TacticalVisualEffectTuning.preferenceKey)
        }
    }

    #if DEBUG
    @Published private var visualFixtureGameplayBlocked = false
    func setVisualFixtureGameplayBlocked(_ blocked: Bool) {
        guard NativeLocalization.isolatedUXSmoke else { return }
        visualFixtureGameplayBlocked = blocked
    }
    #endif

    var visualEffectsGameplayBlocked: Bool {
        #if DEBUG
        if visualFixtureGameplayBlocked { return true }
        #endif
        return activeOrUnverified || launchSession.running || (environmentWorkflow.active && environmentWorkflow.launchesGame)
    }

    func setDynamicBorderEnabled(_ enabled: Bool) {
        guard dynamicBorderEnabled != enabled else { return }
        dynamicBorderEnabled = enabled
        InterfaceSound.shared.playToggle(enabled)
        if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(enabled, forKey: "NativeDynamicBorderEnabled") }
        if enabled { scheduleStartupGameObservation() }
    }

    func setBackgroundParticlesEnabled(_ enabled: Bool) {
        guard backgroundParticlesEnabled != enabled else { return }
        backgroundParticlesEnabled = enabled
        InterfaceSound.shared.playToggle(enabled)
        if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(enabled, forKey: "NativeBackgroundParticlesEnabled") }
        if enabled { scheduleStartupGameObservation() }
    }

    @Published private(set) var interfaceSounds = UserDefaults.standard.object(forKey: "NativeInterfaceSounds") as? Bool ?? true
    @Published private(set) var interfaceVolume = (UserDefaults.standard.object(forKey: "NativeInterfaceVolume") as? Double)
        .map { $0.isFinite ? min(1, max(0, $0)) : 0.25 } ?? 0.25

    @Published private(set) var interfaceSoundTheme = UserDefaults.standard.string(forKey: "NativeInterfaceSoundTheme")
        .flatMap(InterfaceSound.Theme.init(rawValue:)) ?? .command
    @Published private(set) var soundPreviewing = false
    var canPreviewInterfaceSound: Bool { interfaceSounds && interfaceVolume > 0 && !activeOrUnverified }

    func setInterfaceSoundTheme(_ choice: InterfaceSound.Theme) {
        guard choice != interfaceSoundTheme else { return }
        interfaceSoundTheme = choice
        if !NativeLocalization.isolatedUXSmoke {
            UserDefaults.standard.set(choice.rawValue, forKey: "NativeInterfaceSoundTheme")
        }
        InterfaceSound.shared.selectTheme(choice)
    }

    func toggleInterfaceSoundPreview() {
        guard canPreviewInterfaceSound || soundPreviewing else { return }
        InterfaceSound.shared.togglePreview()
    }

    func stopInterfaceSoundPreview() { InterfaceSound.shared.stopPreview() }

    func selectInterfaceTheme(_ requested: InterfaceTheme) {
        guard requested != interfaceTheme, requested.artworkAvailable else { return }
        interfaceTheme = requested
        if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(requested.rawValue, forKey: "NativeInterfaceTheme") }
        InterfaceSound.shared.play(.card)
    }

    func setInterfaceSounds(_ enabled: Bool) {
        guard interfaceSounds != enabled else { return }
        interfaceSounds = enabled
        if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(enabled, forKey: "NativeInterfaceSounds") }
        InterfaceSound.shared.configure(enabled: enabled, volume: interfaceVolume, theme: interfaceSoundTheme)
        if enabled { InterfaceSound.shared.playToggle(true) }
    }

    func setInterfaceVolume(_ value: Double) {
        guard value.isFinite else { return }
        let adjusted = min(1, max(0, value))
        guard adjusted != interfaceVolume else { return }
        interfaceVolume = adjusted
        if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(adjusted, forKey: "NativeInterfaceVolume") }
        InterfaceSound.shared.configure(enabled: interfaceSounds, volume: adjusted, theme: interfaceSoundTheme)
    }

    func navigateToPage(_ destination: Page) {
        guard welcome.presented == nil, destination != (selection ?? .dashboard) else { return }
        selection = destination
        InterfaceSound.shared.play(.sidebar)
    }

    func playInterfaceStartup() {
        refreshGameplaySideEffects()
        // The installer has a separate confirmed-update cue. A reopened
        // launcher must not play into an existing unobserved game session.
        guard !ProcessInfo.processInfo.arguments.contains("--confirm-update-startup"),
              NSRunningApplication.runningApplications(withBundleIdentifier: FXDiscoveryService.officialBundleIdentifier)
                .allSatisfy(\.isTerminated) else {
            InterfaceSound.shared.skipStartup()
            return
        }
        InterfaceSound.shared.play(.startup)
    }

    private var activeOrUnverified: Bool {
        gameRuntime.locked || (selectedFXRunning == true && gameRuntime == .unobserved)
    }

    private func refreshGameplaySideEffects() {
        InterfaceSound.shared.setGameMuted(activeOrUnverified)
        // Shares the existing game observer, never starts another timer or SSH probe.
        hostMemory.setGameplayActive(activeOrUnverified)
    }

    init() {
        InterfaceSound.shared.configure(enabled: interfaceSounds, volume: interfaceVolume, theme: interfaceSoundTheme)
        InterfaceSound.shared.previewChanged = { [weak self] in self?.soundPreviewing = $0 }
        updates.onSessionLog = { [weak self] severity, message in
            self?.appendLog(severity, message, source: "Updates")
        }
    }

    @Published private var gameRuntime: GameRuntime = .unobserved {
        didSet {
            if gameRuntime.locked { review.clear() }
            refreshGameplaySideEffects()
        }
    }
    let displaySettings = DisplaySettings(defaults: NativeLocalization.isolatedUXSmoke ? nil : .standard)
    var displayScope: String? { NativeLocalization.isolatedUXSmoke ? "fixture" : visibleGraphicsChoiceScope }
    var metalFXRequested: Bool {
        displaySettings.entry(displayScope).pending?.generation ?? displaySettings.profile?.enabled ?? false
    }
    var needsFXUpdate: Bool { fxSelection.selected != nil && !FXSupport.accepts(fxSelection.selected?["version"]?.text) }
    var canEditDisplay: Bool {
        NativeLocalization.isolatedUXSmoke || (canSelectGraphicsMode && canPrepareEnvironment && graphicsChoice == .dx11 &&
            fxSelection.selected != nil && displaySettings.profile != nil && !graphicsRecoveryRequired)
    }

    func refreshMetalFXPreference() {
        guard !NativeLocalization.isolatedUXSmoke, !NativeLocalization.artworkPreviewRequested else { return }
        displaySettings.refresh(selected: !needsFXUpdate && fxSelection.selected != nil)
    }

    func requestMetalFX(_ requested: Bool) {
        guard requested != metalFXRequested else { return }
        editDisplay(DisplayChange(generation: requested))
    }

    func editDisplay(_ edit: DisplayChange?) {
        guard canEditDisplay else { return }
        if edit?.plan != nil {
            InterfaceSound.shared.play(.card)
        } else if let toggle = edit?.spatial ?? edit?.generation {
            InterfaceSound.shared.playToggle(toggle)
        } else {
            InterfaceSound.shared.play(.click)
        }
        if NativeLocalization.isolatedUXSmoke { displaySettings.stage(edit, scope: "fixture"); return }
        let visible = displayScope
        savePendingGraphicsChoice { [weak self] scope in
            guard let self, visible == nil || scope == visible, self.preference(in: scope) == .dx11 else { return }
            self.displaySettings.stage(edit, scope: scope)
        }
    }

    // FX owns the live and per-title setting. Focus its existing window
    // only. A second launch could bypass our explicit disk binding.
    func focusOfficialFX() {
        guard !needsFXUpdate, selectedFXRunning == true, !NativeLocalization.isolatedUXSmoke else { return }
        let executable = LaunchService.normalizedExecutable(URL(fileURLWithPath: runtimeRoot))
        let matches = NSRunningApplication.runningApplications(withBundleIdentifier: FXDiscoveryService.officialBundleIdentifier)
            .filter { !$0.isTerminated && $0.activationPolicy == .regular &&
                $0.bundleURL?.standardizedFileURL.path == runtimeRoot &&
                $0.executableURL?.standardizedFileURL.path == executable }
        guard matches.count == 1, let app = matches.first else { return }
        app.activate()
    }

    private static let frameRateRecordKey = "NativeLastOfficialFrameRateRecordV1"
    @Published private(set) var lastFrameRateRecord = FXGamePerformance.Record.restore(
        from: NativeLocalization.isolatedUXSmoke ? nil : UserDefaults.standard.data(forKey: AppState.frameRateRecordKey))
    #if DEBUG
    func setFrameRateReviewFixture(_ data: Data) -> Bool {
        guard NativeLocalization.isolatedUXSmoke,
              Bundle.main.bundleIdentifier?.hasPrefix("com.lsjop.helldivers2fx.native.readme.") == true,
              Bundle.main.object(forInfoDictionaryKey: "HD2UpdateServiceEnabled") as? String == "NO",
              runtimeRoot.isEmpty,
              UserDefaults.standard.bool(forKey: "NativeCredentialAutoLoadDisabled"),
              let record = FXGamePerformance.Record.restore(from: data) else { return false }
        lastFrameRateRecord = record
        return true
    }
    #endif

    private var hudBuild: String?
    private var hudHost: Process?
    private var frameRateAttempt: (attempt: FXGamePerformance.Attempt, lastSeen: Date?)?
    private var frameRateRead: Task<Void, Never>?

    private func beginFrameRateAttempt(_ event: [String: JSONValue]) {
        hudBuild = event["hud_build"]?.text
        frameRateRead?.cancel()
        frameRateRead = nil
        frameRateAttempt = nil
        guard let evidence = event["frame_rate_dispatch"]?.object,
              let fx = evidence["fx_path"]?.text, fx == runtimeRoot,
              let version = evidence["fx_version"]?.text,
              let disk = evidence["disk_file_identity"]?.text,
              let supervisor = evidence["fx_supervisor"]?.text,
              let boot = evidence["guest_boot"]?.text,
              let renderer = evidence["renderer"]?.text,
              let started = evidence["started"]?.double,
              let device = evidence["log_device"]?.text,
              let inode = evidence["log_inode"]?.text,
              let offset = evidence["log_offset"]?.text,
              let attempt = FXGamePerformance.Attempt(fxPath: fx, fxVersion: version, diskIdentity: disk,
                  supervisor: supervisor, guestBoot: boot, renderer: renderer, tool: evidence["tool"]?.text,
                  started: started, logDevice: device, logInode: inode, logOffset: offset) else { return }
        frameRateAttempt = (attempt, nil)
    }

    private func observeFrameRateScope(_ binding: [String: JSONValue], game: Bool?, hostRunning: Bool) {
        guard let evidence = frameRateAttempt, hostRunning else { return }
        if let disk = binding["disk_file_identity"]?.text, disk != evidence.attempt.diskIdentity {
            frameRateAttempt = nil
            return
        }
        if let supervisor = binding["fx_supervisor"]?.text, supervisor != evidence.attempt.supervisor {
            frameRateAttempt = nil
            return
        }
        if let boot = binding["observed_game_boot"]?.text, boot.lowercased() != evidence.attempt.guestBoot {
            frameRateAttempt = nil
            return
        }
        if game == true,
           evidence.attempt.matches(fxPath: runtimeRoot, diskIdentity: binding["disk_file_identity"]?.text,
                                    supervisor: binding["fx_supervisor"]?.text, guestBoot: binding["observed_game_boot"]?.text) {
            if let processes = binding["game_renderer_processes"]?.array {
                frameRateAttempt?.attempt.observeRenderer(dxmt: dxmtProcess, vkd3d: dashboardDX12Process,
                                                         live: processes.compactMap { $0.text })
            }
            frameRateAttempt?.lastSeen = Date()
            if let build = hudBuild, let confirmed = frameRateAttempt?.attempt {
                hudBuild = nil
                if !NativeLocalization.isolatedUXSmoke && hudHost?.isRunning != true {
                    Task { [weak self] in
                        let host = await Task.detached(priority: .utility) {
                            try? FXHUDStore().launch(confirmed, build: build)
                        }.value
                        self?.hudHost = host
                        if host == nil { self?.review.mods.hostLaunchFailed() }
                    }
                }
            }
        }
    }

    private func readCompletedFrameRate() {
        defer { frameRateAttempt = nil }
        guard let evidence = frameRateAttempt, let lastSeen = evidence.lastSeen, evidence.attempt.fxPath == runtimeRoot,
              !NativeLocalization.isolatedUXSmoke else { return }
        let confirmedEnd = Date()
        let home = CoreFS.fxEvidenceHome()
        frameRateRead?.cancel()
        frameRateRead = Task(priority: .utility) { [weak self] in
            for seconds in FXGamePerformance.completionRetryDelays {
                if seconds > 0 {
                    do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
                }
                guard let self, !Task.isCancelled, !self.gameMaintenancePaused,
                      !self.environmentWorkflow.active, self.runtimeRoot == evidence.attempt.fxPath,
                      let endWindow = FXGamePerformance.completionWindow(
                          lastSeen: lastSeen, confirmedEnd: confirmedEnd, now: Date(), attempt: evidence.attempt) else { return }
                let result = await Task.detached(priority: .utility) {
                    try? FXGamePerformance.completedRecord(for: evidence.attempt, ended: endWindow, home: home)
                }.value
                guard !Task.isCancelled, !self.gameMaintenancePaused,
                      !self.environmentWorkflow.active, self.runtimeRoot == evidence.attempt.fxPath else { return }
                guard let result else { continue }
                if (self.lastFrameRateRecord.map { result.ended > $0.ended && result.id != $0.id } ?? true),
                   let data = result.encoded() {
                    self.lastFrameRateRecord = result
                    UserDefaults.standard.set(data, forKey: Self.frameRateRecordKey)
                }
                return
            }
            if !Task.isCancelled { self?.appendLog(.debug, "No attributable completed FX frame-rate record") }
        }
    }

    private var terminalDispatchFailed = false
    private var liveGameBinding: [String: JSONValue]?
    private var gameMaintenancePaused: Bool { gameRuntime.locked }
    private var canPrepareEnvironment: Bool {
        !gameMaintenancePaused && (selectedFXRunning != true || gameRuntime == .idle)
    }
    var canRequestFXAction: Bool { canPrepareEnvironment }
    var canManageFXLifecycle: Bool { selectedFXRunning == true && !tasks.busy && canPrepareEnvironment }

    private func observeGame(running: Bool?, hostRunning: Bool) {
        guard !endingSession else { return }
        updates.setInstallationScopeUnverified(running == nil && hostRunning)
        let next = gameRuntime.observing(running: running, hostRunning: hostRunning,
                                         dispatchFailed: terminalDispatchFailed, now: .now)
        guard running != nil else {
            if next != gameRuntime {
                gameRuntime = next
                updates.setGameplayActive(true)
            }
            return
        }
        switch next {
        case .running:
            if !gameRuntime.locked { suspendGameMaintenance() }
            if gameRuntime != .running { gameRuntime = .running }
        case .exiting:
            gameRuntime = .exiting
        case .idle:
            let didPlay = gameRuntime.gameRunning == true
            if gameRuntime != .idle { gameRuntime = .idle }
            terminalDispatchFailed = false
            updates.setGameplayActive(false)
            if didPlay {
                readCompletedFrameRate()
                if autoReclaimMemory { reclaimMemory(automatic: true) }
            }
        case .dispatching, .unobserved:
            break
        }
    }

    private func suspendGameMaintenance() {
        frameRateRead?.cancel()
        frameRateRead = nil
        cancelGuestProbe()
        updates.setGameplayActive(true)
    }

    private func consumeLaunchEvent(_ event: [String: JSONValue]) {
        if event["kind"]?.text == "game_dispatch", launchSession.running {
            terminalDispatchFailed = false
            if environmentWorkflow.active {
                appendLog(.debug, String(format: "Launcher workflow to game dispatch: %.1f ms",
                    (ProcessInfo.processInfo.systemUptime - workflowStarted) * 1000))
            }
            gameRuntime = .dispatching(.now + .seconds(30))
            suspendGameMaintenance()
            beginFrameRateAttempt(event)
        }
        launchSession.consume(event)
    }

    func setAutoReclaimMemory(_ enabled: Bool) {
        guard autoReclaimMemory != enabled else { return }
        autoReclaimMemory = enabled
        InterfaceSound.shared.playToggle(enabled)
        if !NativeLocalization.isolatedUXSmoke {
            UserDefaults.standard.set(enabled, forKey: "AutoReclaimMemoryOnGameExit")
        }
    }

    var canReclaimMemory: Bool { !memoryReclaimRunning && !tasks.busy && canPrepareEnvironment }

    func reclaimMemory(automatic: Bool = false) {
        guard canReclaimMemory else { return }
        memoryReclaimRunning = true
        memoryReclaimResult = nil
        // The ready plan is an App-owned, reconstructible inspection cache. Leave
        // the active connection and all Guest resources with their verified owner.
        let releasedPlan = recentReadyPlan != nil
        if releasedPlan { recentReadyPlan = nil }
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self else { return }
            // The lifecycle monitor already refreshes once on confirmed exit.
            // A manual inspection still requests one fresh snapshot, not a
            // made-up before/after delta. FX independently owns Guest reclaim.
            if !automatic { self.hostMemory.refresh() }
            self.memoryReclaimRunning = false
            self.memoryReclaimResult = releasedPlan ? "ui.memory.reclaimed" : "ui.memory.none"
            self.appendLog(.info, "App cache (\(automatic ? "game exit" : "manual")): \(releasedPlan ? "released cached inspection" : "no eligible app cache"); no FX or SteamOS memory operation")
        }
    }
    @Published var selection: Page? = .dashboard
    @Published private var graphicsPreference: GraphicsPreference = {
        if NativeLocalization.isolatedUXSmoke || NativeLocalization.artworkPreviewRequested {
            return .init(defaultDX11: ProcessInfo.processInfo.arguments.contains("--dashboard-graphics"))
        }
        return .read(.standard, domain: Bundle.main.bundleIdentifier)
    }()

    private func preference(in scope: String?) -> GraphicsMode {
        scope.flatMap { graphicsPreference.byEnvironment[$0] }.flatMap(GraphicsMode.init(rawValue:))
            ?? .savedChoice(graphicsPreference.defaultDX11)
    }
    var graphicsChoice: GraphicsMode { preference(in: visibleGraphicsChoiceScope) }
    let graphicsProgress = GraphicsProgress()
    @Published private(set) var graphicsSwitching = false
    @Published private(set) var graphicsTarget: String?
    @Published private(set) var graphicsRecoveryRequired = false
    private var retryGraphicsMode: GraphicsMode?

    var canStartDashboardGame: Bool {
        !tasks.busy && !gameMaintenancePaused && !graphicsRecoveryRequired && !needsFXUpdate
    }

    var canSelectGraphicsMode: Bool { !tasks.busy && !gameMaintenancePaused && !needsFXUpdate }
    var canRetryGraphicsSwitch: Bool { canSelectGraphicsMode && retryGraphicsMode != nil }

    func retryGraphicsSwitch() {
        guard canRetryGraphicsSwitch else { return }
        startEnvironmentWorkflow(launchGame: false, modeChange: retryGraphicsMode)
    }
    @Published private(set) var graphicsError: ErrorState?
    private func graphicsChoiceScope(fx: String?, stamp: String?) -> String? {
        guard let fx, !fx.isEmpty, let stamp, !stamp.isEmpty else { return nil }
        return CoreHash.sha256(Data((fx + "|" + stamp).utf8))
    }

    private var visibleGraphicsChoiceScope: String? {
        let candidate = capturedFXAction(root: runtimeRoot)
        // Keep implicit disk evidence out of action parameters. Each launch binds again.
        let stamp = candidate["expected_disk_stamp"]?.text
            ?? (selectedFXRunning == false ? fxSelection.stoppedDefaultDiskStamp(for: runtimeRoot) : nil)
        return graphicsChoiceScope(fx: candidate["expected_fx_file"]?.text, stamp: stamp)
    }

    @Published private var dxmtProcess: String?
    @Published private var dxmtBackendMismatch = false
    @Published private var dashboardDX12Process: String?

    var dashboardRenderer: DashboardStatus.Renderer? {
        DashboardStatus.Renderer.observed(dxmt: dxmtProcess != nil, vkd3d: dashboardDX12Process != nil, stale: stale)
    }

    var graphicsDashboardStatus: DashboardStatus {
        if graphicsRecoveryRequired && !graphicsSwitching {
            return .init(tone: .failed, textKey: "ui.dashboard.abnormal")
        }
        if graphicsProgress.stage == "WaitingForSteamOSLogin" || environmentWorkflow.active && !environmentWorkflow.launchesGame && !graphicsSwitching {
            return .init(tone: .working, textKey: "ui.graphics.session.preparing")
        }
        if graphicsSwitching { return .init(tone: .working, textKey: "ui.graphics.session.switching") }
        if environmentWorkflow.active && environmentWorkflow.launchesGame {
            return .init(tone: .working, textKey: "ui.workflow.launching")
        }
        if gameRuntime == .running || gameRuntime == .exiting {
            return .activeRenderer(dashboardRenderer, mismatch: dxmtBackendMismatch)
        }
        if selectedFXRunning == true && gameRuntime == .unobserved {
            return .init(tone: .unknown, textKey: "ui.hostNet.status.unverified")
        }
        return .init(tone: .unknown, textKey: "ui.graphics.session.idle")
    }

    private func resetGraphicsObservation() {
        if dxmtProcess != nil { dxmtProcess = nil }
        if dxmtBackendMismatch { dxmtBackendMismatch = false }
        if dashboardDX12Process != nil { dashboardDX12Process = nil }
    }

    var environmentCheckProgressKey: String? {
        guard checkingFXEnvironment else { return nil }
        return graphicsProgress.titleKey ?? environmentWorkflow.phase.titleKey
    }

    private func consumeGraphicsProgress(_ event: [String: JSONValue]) {
        guard environmentWorkflow.active, let stage = event["graphics_stage"]?.text else { return }
        if graphicsProgress.stage != stage { graphicsProgress.stage = stage }
        let fraction = event["graphics_fraction"]?.double
        if graphicsProgress.fraction != fraction { graphicsProgress.fraction = fraction }
    }

    func selectGraphicsMode(_ requested: GraphicsMode) {
        guard canSelectGraphicsMode, requested != graphicsChoice || graphicsRecoveryRequired else { return }
        InterfaceSound.shared.play(.card)
        if fxSelection.selected == nil || NativeLocalization.isolatedUXSmoke {
            saveGraphicsChoice(requested, scope: nil)
        } else if selectedFXRunning == false {
            savePendingGraphicsChoice { [weak self] scope in
                self?.saveGraphicsChoice(requested, scope: scope)
            }
        } else {
            startEnvironmentWorkflow(launchGame: false, modeChange: requested)
        }
    }

    private func saveGraphicsChoice(_ choice: GraphicsMode, scope: String?) {
        graphicsPreference.select(dx11: choice == .dx11, scope: scope,
            defaults: NativeLocalization.isolatedUXSmoke || NativeLocalization.artworkPreviewRequested ? nil : .standard)
    }

    private func applyGraphics(_ mode: GraphicsMode, launch: Bool, input: [String: JSONValue], taskID: UUID,
                               connectionRequest: [String: JSONValue], connection: CredentialInput) async throws {
        var params = input
        params["graphics_mode"] = .string(mode.rawValue)
        params["graphics_launch"] = .bool(launch)
        graphicsError = nil
        workflowPhase(.deploying)
        if launch { launchSession.begin(root: runtimeRoot, taskID: taskID) }
        let onEvent: @Sendable ([String: JSONValue]) -> Void = { [weak self] event in
            Task { @MainActor in
                guard let self, self.environmentWorkflow.taskID == taskID else { return }
                self.recordMeasurements(event, taskID: taskID)
                if event["graphics_stage"] != nil { self.consumeGraphicsProgress(event) }
                else if launch { self.consumeLaunchEvent(event) }
                self.workflowEvent(event, taskID: taskID, operation: "graphics_apply")
            }
        }
        let (reply, used, rebound) = try await requestLaunchRebindingBeforeDispatch("graphics_apply", timeout: 1_050,
            params: params, launch: connectionRequest, previous: connection, onEvent: onEvent)
        await recordGraphicsCredentialSuccess(reply, parameters: used, connection: rebound ?? connection)
        guard reply.result["state"]?.text == "configured", reply.result["tool"]?.text == mode.tool else {
            throw ErrorState("GRAPHICS_TRANSACTION_FAILED")
        }
        try bindGraphicsReboot(reply.result, input: used)
        if diagnosticTask?.id == taskID {
            diagnosticTask?.metadata["graphics_applied"] = .string(mode.rawValue)
            diagnosticTask?.observations["Graphics apply"] = .passed
        }
        graphicsProgress.stage = nil
        environmentWorkflow.evidence.merge(reply.result) { _, value in value }
        checkFXEnvironmentChanged = checkFXEnvironmentChanged || reply.result["changed"]?.boolean == true
        if launch { try completeGraphicsLaunch(reply) }
    }

    #if DEBUG
    func previewEnvironmentFeedback(offline: Bool) async {
        guard NativeLocalization.isolatedUXSmoke, runtimeRoot.isEmpty,
              let profile = try? EnvironmentProfile.bundled() else { return }
        let root = "/ui-review-fixture/FX.app"
        let boot = UUID().uuidString.lowercased()
        let launch: [String: JSONValue] = ["expected_fx_file": .string("fixture"), "expected_disk_file": .string("fixture"),
                                           "expected_disk_stamp": .string("stamp")]
        guard let binding = EnvironmentHealth.Binding(launch: launch, image: "fixture", generation: "fixture",
                                                       boot: boot, scope: "fixture", mode: .dx11) else { return }
        fxSelection.reconcile([["path": .string(root), "name": .string("FX (Fixture)"), "version": .string(FXSupport.minimum),
                                "identity_valid": .bool(true), "structure": .string("metadata_valid"),
                                "file_identity": .string("fixture")]], incomplete: false)
        fxSelection.select(root)
        runtimeRoot = root
        fxSelection.observeEnvironmentImage(for: root, binding: ["disk": .string("/ui-review-fixture/SteamOS.img"),
            "disk_stamp": .string("stamp"), "ssh_image_identity": .string("fixture"), "fx_running": .bool(!offline)])
        let snapshot = DeploymentSnapshot(target: "fixture", boot: boot, revision: "fixture",
            fxVersion: FXSupport.minimum, osVersion: "0.4.5", architecture: profile.architecture,
            steamRunning: true, gameRunning: false, freeBytes: 80 << 30,
            facts: ["steam": "present", "steam_api": "available", "game": "present", "game_library_count": "1",
                    "game_build": "700", "game_build_state": "ready", "game_manifest_hash": "fixture",
                    "graphics_backend": "dxmt", "fex_status": "normal", "fex_runtime": "ready"],
            values: ["tool": GraphicsMode.dx11.tool, "launch": "%command%"])
        let host = EnvironmentHealth.Host(os: "26.1", architecture: "arm64", chip: "Apple Silicon",
            pressure: "normal", memory: 16 << 30, free: 80 << 30, access: true, spatial: true, generation: true)
        selectedFXRunning = true
        gameRuntime = .idle
        review.publish(root: root, binding: binding, evidence: .init(host: host, mode: .dx11,
            plan: DeploymentPlanBuilder.build(snapshot, profile: profile),
            graphics: ["review_id": .string(String(repeating: "0", count: 64)), "boot": .string(boot),
                "game_manifest_hash": .string("fixture"),
                "tool": .string(GraphicsMode.dx11.tool), "graphics": .string("dxmt"), "migration": .bool(false),
                "runtime": .bool(true), "compatible": .string("verified"), "prefix": .string("ready")],
            mods: .init(build: "700", token: CoreHash.sha256(Data(boot.utf8))),
            previousBuild: "699", requestedGeneration: false, history: nil))
        if offline {
            // Simulate the live-to-offline transition after displaying the
            // findings, including the normal removal of the repair proposal.
            try? await Task.sleep(for: .milliseconds(650))
            if !Task.isCancelled, runtimeRoot == root { selectedFXRunning = false }
        }
    }

    // Only the isolated fixture host calls this. These values do not represent a real
    // scan, deployment, guest, or game launch; the host labels and disables its UI.
    func configureArtworkFixture(scenario: String, language: String, appearance: Appearance) {
        guard NativeLocalization.artworkPreviewAllowed else { return }
        languageCode = language == "zh-CN" ? "zh-CN" : "en"
        self.appearance = appearance
        if scenario == "switch-auth-failure" {
            let failure = ErrorState("SSH_AUTH_FAILED", method: "graphics_apply",
                                     details: ["recovery": .string("unchanged")])
            graphicsTarget = "DirectX 11"
            graphicsSwitching = false
            graphicsError = failure
            retryGraphicsMode = .dx11
            // Exercise both former owners of the same error without running an action.
            credentialIssue = failure
            environmentWorkflow = EnvironmentWorkflow(phase: .failed, failure: failure)
            selection = .dashboard
        } else if scenario == "switch-login" || scenario == "switch-download" {
            graphicsTarget = "DirectX 11"
            graphicsSwitching = true
            graphicsProgress.stage = scenario == "switch-login" ? "WaitingForSteamOSLogin" : "DownloadingProtonJE"
            graphicsProgress.fraction = scenario == "switch-download" ? 0.56 : nil
            environmentWorkflow = EnvironmentWorkflow(phase: .connecting)
            selection = .dashboard
        } else if scenario == "network-ipv4" || scenario == "network-ipv6" {
            saveGraphicsChoice(.dx11, scope: nil)
            hostNetwork.configureProbeFixture(ipv6Only: scenario == "network-ipv6")
            selection = .dashboard
        } else if scenario == "dx11-migration" {
            graphicsProgress.stage = "UpdatingDX11Configuration"
            environmentWorkflow = EnvironmentWorkflow(phase: .deploying, completedSteps: 3, launchesGame: true)
            selection = .dashboard
        } else if scenario == "completion" || scenario == "failure" {
            let root = "/ui-preview-fixture/FX.app"
            let boot = "ui-preview-fixture-boot"
            fxSelection.reconcile([["path": .string(root), "identity_valid": .bool(true), "structure": .string("metadata_valid")]], incomplete: false)
            runtimeRoot = root
            try? credentials.bindGuest(boot)
            if scenario == "failure" {
                environmentWorkflow = EnvironmentWorkflow(phase: .failed, completedSteps: 3,
                    failure: ErrorState("ARTIFACT_UNAVAILABLE", details: ["component": .string("fex"), "diagnostic_reason": .string("RF_BUNDLE_PAYLOAD_UNAVAILABLE")]),
                    evidence: ["fx_runtime_repair_attempted": .bool(true), "fx_runtime_resource_source": .string("bundle-first")])
            } else {
                environmentWorkflow = EnvironmentWorkflow(phase: .completed, completedSteps: 5)
            }
            selection = .dashboard
        } else if scenario == "fx" || scenario.hasPrefix("fx-") {
            let fixtures: [[String: JSONValue]] = [
                ["path": .string("/ui-preview-fixture/One/FX Steam Launcher.app"), "name": .string("FX Steam Launcher"), "version": .string(FXSupport.minimum), "identity_valid": .bool(true), "structure": .string("metadata_valid")],
                ["path": .string("/ui-preview-fixture/Two/FX Steam Launcher.app"), "name": .string("FX Steam Launcher"), "version": .string(FXSupport.minimum), "identity_valid": .bool(true), "structure": .string("metadata_valid")],
                ["path": .string("/ui-preview-fixture/Three/FX Steam Launcher.app"), "name": .string("FX Steam Launcher"), "version": .string("1.13.0"), "identity_valid": .bool(true), "structure": .string("metadata_valid")]
            ]
            let count = ["fx", "fx-switch"].contains(scenario) ? 3 : min(5, max(0, Int(scenario.dropFirst(3)) ?? 1))
            let additional: [[String: JSONValue]] = (4...5).map { index in
                ["path": .string("/ui-preview-fixture/Archive/\(index)/FX Steam Launcher.app"),
                 "name": .string("FX Steam Launcher Archive \(index)"), "version": .string("1.13.0"),
                 "identity_valid": .bool(true), "structure": .string("metadata_valid")]
            }
            let rows = Array((fixtures + additional).prefix(count))
            fxSelection.reconcile(rows, incomplete: false)
            fxSelection.select(rows.first?["path"]?.text)
            if scenario == "fx-loading", let target = fxSelection.selectedPath {
                let method = GUIAction.startFX.rawValue
                guiRecords[method] = GUIOperationRecord(method: method, target: target)
            }
            runtimeRoot = fxSelection.selectedPath ?? ""
            if scenario == "fx-switch", let path = rows.last?["path"]?.text { selectFX(path) }
            results["list_fx_versions"] = ["candidates": .array(rows.map(JSONValue.object)), "scan_incomplete": .bool(false)]
            selection = .dashboard
        } else if scenario == "launch" {
            environmentWorkflow = EnvironmentWorkflow(phase: .detecting, completedSteps: 2, launchesGame: true)
            selection = .dashboard
        }
    }
    #endif
    @Published var languageCode = NativeLocalization.initialLanguage
    @Published var languagePreference = NativeLocalization.savedLanguage {
        didSet {
            NativeLocalization.saveLanguage(languagePreference)
            languageCode = NativeLocalization.preferredLanguage(languagePreference)
        }
    }
    let updates = AppUpdateManager()
    var chinese: Bool {
        get { languageCode.hasPrefix("zh") }
        set { languagePreference = newValue ? "zh-CN" : "en" }
    }
    @Published var operationSelection: NativeOperation?
    @Published private(set) var networkIPv6: [String: JSONValue] = [:]
    @Published private(set) var networkError: ErrorState?
    @Published private(set) var networkApplyingIPv6 = false
    @Published private(set) var guestNetworkConnected = false
    @Published var guestRestorePath = ""
    @Published private(set) var credentialIssue: ErrorState?
    static let credentialErrorCodes: Set<String> = ["AUTH_REQUIRED", "SSH_AUTH_FAILED", "SUDO_AUTH_FAILED", "CREDENTIAL_SCOPE_CHANGED"]

    private func handleCredentialFailure(_ failure: ErrorState) {
        guard Self.credentialErrorCodes.contains(failure.code) else { return }
        if failure.code == "SSH_AUTH_FAILED", failure.details["password_challenged"]?.boolean == true { credentials.reject(.ssh) }
        if failure.code == "SUDO_AUTH_FAILED" { credentials.reject(.sudo) }
        let kind = failure.details["credential_kind"]
        let code = failure.code == "AUTH_REQUIRED" && kind?.text == "sudo_password" && credentials.rejected.contains(.sudo)
            ? "SUDO_AUTH_FAILED" : failure.code
        var evidence = kind.map { ["credential_kind": $0] } ?? [:]
        if let challenged = failure.details["password_challenged"]?.boolean {
            evidence["password_challenged"] = .bool(challenged)
        }
        credentialIssue = ErrorState(code, method: failure.method, details: evidence)
    }

    func openCredentialSettings() {
        operationSelection = nil
        selection = .settings
    }
    let credentials: SessionCredentialManager = {
        guard !NativeLocalization.isolatedUXSmoke else { return SessionCredentialManager() }
        let mode = UserDefaults.standard.string(forKey: "SteamOSCredentialMode").flatMap(CredentialMode.init(rawValue:)) ?? .automatic
        let storage = CoreFS.nativeData().appendingPathComponent("saved-credentials-v1", isDirectory: true)
        return SessionCredentialManager(store: LocalCredentialStore(root: storage), mode: mode)
    }()
    private var recentReadyPlan: (plan: DeploymentPlan, scope: String, observed: TimeInterval)?
    private func recordCheckReuse(_ reason: String) {
        diagnosticTask?.reusedChecks.append(reason)
    }

    private func recordMeasurements(_ event: [String: JSONValue], taskID: UUID) {
        guard event["kind"]?.text == "work_measurements", let metrics = event["measurements"]?.object else { return }
        let measurement = metrics.filter { $0.value.double != nil }.merging(["operation": event["method"] ?? .null]) { _, new in new }
        if diagnosticTask?.id == taskID {
            diagnosticTask?.measurements.append(measurement)
            if diagnosticTask?.endAt == nil || (diagnosticTask?.result == "Passed" && diagnosticTask?.operation == nil) {
                diagnosticTask?.operation = event["method"]?.text
            }
        }
    }

    private func workflowMeasurements(_ taskID: UUID) -> @Sendable ([String: JSONValue]) -> Void {
        { [weak self] event in
            Task { @MainActor in
                guard let self, self.environmentWorkflow.taskID == taskID else { return }
                self.recordMeasurements(event, taskID: taskID)
                if event["graphics_stage"] != nil { self.consumeGraphicsProgress(event) }
                self.workflowEvent(event, taskID: taskID)
            }
        }
    }

    private func deploymentEvents(_ taskID: UUID, input: [String: JSONValue], target: String,
                                  trackStage: Bool) -> @Sendable ([String: JSONValue]) -> Void {
        { [weak self] event in
            if event["kind"]?.text == "credential_status", event["status"]?.text == "authenticated",
               let role = event["credential_kind"]?.text.flatMap(CredentialKind.init(rawValue:)),
               let value = input[role.bridgeField]?.text {
                Task { @MainActor in await self?.credentials.authenticated(role, value: value, target: target) }
            }
            Task { @MainActor in
                guard let self, self.environmentWorkflow.taskID == taskID else { return }
                self.recordMeasurements(event, taskID: taskID)
                self.workflowEvent(event, taskID: taskID)
                if trackStage, self.environmentWorkflow.phase == .deploying,
                   let stage = event["deployment_state"]?.text, DeploymentState(rawValue: stage) != nil {
                    self.environmentWorkflow.deploymentStage = stage
                }
            }
        }
    }

    private func retainReadyPlan(_ plan: DeploymentPlan, scope: String) {
        recentReadyPlan = plan.executable.isEmpty && plan.firstUnverifiedSetupOperation == nil
            ? (plan, scope, ProcessInfo.processInfo.systemUptime) : nil
    }

    @Published private(set) var fxSelection: FXSelectionManager = {
        let defaults: UserDefaults? = NativeLocalization.isolatedUXSmoke ? nil : .standard
        let stableHistory: Data?
        if LauncherDistribution.isBeta, ProcessInfo.processInfo.environment["HD2FX_NATIVE_TEST_ROOT"] == nil {
            stableHistory = defaults?.persistentDomain(forName: LauncherDistribution.stableID)?[FXSelectionManager.stableEnvironmentHistoryKey] as? Data
        } else {
            stableHistory = nil
        }
        return FXSelectionManager(defaults: defaults, stableHistoryData: stableHistory)
    }()
    @Published private(set) var fxSelectionIssue = false
    var fxStatus: String {
        if needsFXUpdate { return t("ui.fx.upgrade") }
        guard fxSelection.selected != nil else {
            return t(!fxSelection.scanned ? "ui.208" : fxSelection.candidates.isEmpty ? "ui.fx.none" : "ui.fx.choose")
        }
        return t(fxSelection.automatic ? "ui.fx.autoPending" : "ui.fx.defaultPending")
    }
    var fxVersion: String { fxSelection.selected?["version"]?.text ?? t("ui.366") }
    @Published private(set) var checkingFXEnvironment = false
    @Published private(set) var checkedFXEnvironmentTask: UUID?
    @Published private(set) var checkFXEnvironmentSuccessKey: String?
    private var checkFXEnvironmentFeedback: Task<Void, Never>?
    private var checkFXEnvironmentChanged = false
    @Published private var observedEnvironmentImage: String?
    var canCheckFXEnvironment: Bool { !tasks.busy && !scanningFX && canPrepareEnvironment }

    var offlineDiagnosis: EnvironmentHealth? {
        guard selectedFXRunning == false, !checkingFXEnvironment, !gameMaintenancePaused else { return nil }
        return review.last(fx: fxSelection.instanceIdentity(for: runtimeRoot),
                           image: fxSelection.associatedImage(for: runtimeRoot))
    }

    func checkFXEnvironment() {
        guard canCheckFXEnvironment, !checkingFXEnvironment else { return }
        if fxSelection.selected == nil || needsFXUpdate {
            review.clear()
            scanFX()
            let scan = fxDiscoveryCompletion
            Task { @MainActor [weak self] in
                await scan?.value
                guard let self, !self.tasks.busy, self.canPrepareEnvironment else { return }
                let host = await self.review.host(pressure: self.hostMemory.display.pressure.rawValue)
                guard !self.tasks.busy, self.canPrepareEnvironment else { return }
                let code: String
                if self.needsFXUpdate { code = "FX_UPDATE_REQUIRED" }
                else if self.fxSelection.selected != nil { code = "FX_LOCATED" }
                else if self.fxSelection.candidates.contains(where: { $0["unavailable"]?.boolean != true }) {
                    code = "FX_SELECTION_REQUIRED"
                } else { code = "FX_UNAVAILABLE" }
                self.review.unavailable(root: self.runtimeRoot, host: host, failure: ErrorState(code))
                self.appendLog(.info, "macOS \(host.os) · \(host.chip) · \(host.memory) B · \(host.pressure) · \(code)")
            }
            return
        }
        startEnvironmentWorkflow(launchGame: false, explicitCheck: true)
    }

    func confirmEnvironmentRepair(_ id: UUID) {
        guard !NativeLocalization.isolatedUXSmoke, canCheckFXEnvironment, !checkingFXEnvironment, fxSelection.selected != nil, !needsFXUpdate,
              review.path == runtimeRoot, let approval = review.take(id) else { return }
        startEnvironmentWorkflow(launchGame: false, explicitCheck: true, approval: approval)
    }

    private func environmentProfile(at path: String) -> EnvironmentProfile? {
        let version = fxSelection.candidates.first { $0["path"]?.text == path }?["version"]?.text
        return try? EnvironmentProfile.bundled(forFXVersion: version)
    }

    func environmentStatus(_ path: String) -> FXSelectionManager.EnvironmentStatus {
        guard let profile = environmentProfile(at: path) else { return .unverified }
        let current = path == runtimeRoot
        let mode = current ? graphicsChoice : nil
        return fxSelection.environmentStatus(for: path, imageIdentity: current ? observedEnvironmentImage : nil,
            tool: mode?.tool, mode: mode?.rawValue, profileID: profile.id,
            currentGeneration: GuestMutationCoordinator.currentGeneration(forDiskFileIdentity:))
    }

    func hasRememberedEnvironment(_ path: String) -> Bool {
        environmentStatus(path) == .configured
    }

    private func rememberEnvironment(_ binding: [String: JSONValue], root: String, tool: String,
                                     mode: GraphicsMode, evidence: [String: JSONValue]? = nil,
                                     result: FXSelectionManager.EnvironmentStatus = .configured) {
        guard root == runtimeRoot, !tool.isEmpty, let disk = binding["disk"]?.text,
              let file = binding["disk_file_identity"]?.text,
              let image = binding["ssh_image_identity"]?.text,
              let profile = environmentProfile(at: root) else { return }
        let scoped = evidence ?? environmentWorkflow.evidence
        let generation = scoped["guest_mutation_disk"]?.text == file ? scoped["guest_mutation_generation"]?.text : nil
        // A safety token from a different image or a later write cannot attest
        // to the completed operation. Incomplete evidence never becomes green.
        let proven = result != .configured ||
            (generation != nil && GuestMutationCoordinator.currentGeneration(forDiskFileIdentity: file) == generation)
        guard proven else { return }
        fxSelection.rememberEnvironment(.init(fxPath: root, fxVersion: fxVersion, diskPath: disk,
            imageIdentity: image, tool: tool, mode: mode.rawValue, checkedAt: Date(),
            diskFileIdentity: file, diskStamp: binding["disk_stamp"]?.text, profileID: profile.id,
            profileRevision: profile.dx11ConfigurationRevision, guestIdentity: binding["guest_machine_identity"]?.text,
            mutationGeneration: generation, result: result))
    }

    private func finishFXEnvironmentFeedback(taskID: UUID) {
        guard !endingSession, checkedFXEnvironmentTask == taskID, environmentWorkflow.phase == .completed,
              review.report?.environmentVerified == true, review.report?.needsAttention == false else { return }
        checkFXEnvironmentSuccessKey = checkFXEnvironmentChanged
            ? "ui.fx.environment.repairSucceeded" : "ui.fx.environment.ready"
        checkFXEnvironmentFeedback?.cancel()
        checkFXEnvironmentFeedback = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, self?.checkedFXEnvironmentTask == taskID else { return }
            self?.checkFXEnvironmentSuccessKey = nil
        }
    }

    @Published private(set) var scanningFX = false
    private var startupFXDiscoveryStarted = false
    private let fxInitialReadUptime = ProcessInfo.processInfo.systemUptime
    private var fxDiscovery: Task<[String: JSONValue], Never>?
    private var fxDiscoveryCompletion: Task<Void, Never>?
    private var startupGameObservation: StartupGameObservationAttempt?
    private var startupGameObservationTask: Task<Void, Never>?


    func startInitialFXDiscovery() {
        guard !NativeLocalization.isolatedUXSmoke, !startupFXDiscoveryStarted else { return }
        startupFXDiscoveryStarted = true
        if let path = fxSelection.selectedPath {
            runtimeRoot = path
            if let fxFile = fxSelection.instanceIdentity(for: path) {
                startupGameObservation = StartupGameObservationAttempt(root: path, fxFile: fxFile)
            }
        }
        updates.setInstallationScopeUnverified(fxSelection.selectedPath != nil)
        appendLog(.info, String(format: "Host FX selection restored (+%.1f ms since state initialization)",
                         (ProcessInfo.processInfo.systemUptime - fxInitialReadUptime) * 1000))
        scanFX()
        scheduleStartupGameObservation()
    }

    private func acceptsStartupGameObservation(root: String) -> Bool {
        startupGameObservation?.matches(selectedRoot: fxSelection.selectedPath,
                                        selectedFile: fxSelection.instanceIdentity(for: root)) == true &&
            root == runtimeRoot && gameRuntime == .unobserved && !tasks.busy &&
            !launchSession.running && !environmentWorkflow.active && !Task.isCancelled
    }

    private func scheduleStartupGameObservation() {
        guard !NativeLocalization.isolatedUXSmoke, !NativeLocalization.artworkPreviewRequested,
              startupGameObservationTask == nil, let root = startupGameObservation?.root,
              dynamicBorderEnabled || backgroundParticlesEnabled else { return }
        let discovery = fxDiscoveryCompletion
        startupGameObservationTask = Task { [weak self] in
            await discovery?.value
            // Let the ordinary host-only startup snapshot yield the existing
            // Core lane. This local wait does not poll FX or SteamOS.
            for _ in 0..<12 {
                guard let self, !Task.isCancelled else { return }
                if !self.tasks.busy { break }
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
            guard let self, self.acceptsStartupGameObservation(root: root),
                  self.selectedFXRunning == true,
                  FXDiscoveryService.isShallowApp(root, in: FXDiscoveryService.applicationsDirectories()),
                  self.dynamicBorderEnabled || self.backgroundParticlesEnabled,
                  self.startupGameObservation?.take(selectedRoot: self.fxSelection.selectedPath,
                      selectedFile: self.fxSelection.instanceIdentity(for: root)) == true,
                  let fxFile = self.startupGameObservation?.fxFile else { return }
            var request = self.fxSelection.launchParameters(runtimeRoot: root)
            request["expected_fx_file"] = .string(fxFile)
            request["observe_only"] = .bool(true)
            request["observe_game"] = .bool(true)
            do {
                let binding = try await self.core.request("credential_target", timeout: 8,
                                                          params: request, background: true).result
                guard self.acceptsStartupGameObservation(root: root),
                      binding["fx_running"]?.boolean == true else { return }
                let observation: [String: JSONValue]
                if binding["game_running"]?.boolean != nil, binding["ssh_master"] != nil {
                    observation = binding
                } else {
                    guard let scope = binding["persistence_identity"]?.text,
                          binding["ssh_image_identity"] != nil,
                          let secret = self.credentials.savedSSHForReadOnlyObservation(scope: scope),
                          let restored = try await self.core.reopenKnownGameObservation(request, binding: binding,
                                                                                       savedPassword: secret)
                    else { return }
                    observation = restored
                }
                guard self.acceptsStartupGameObservation(root: root),
                      let running = observation["game_running"]?.boolean,
                      observation["ssh_master"] != nil, observation["observed_endpoint"] != nil else { return }
                self.liveGameBinding = observation
                self.observeGame(running: running, hostRunning: true)
                // Same owned monitor and existing cadence. Do not immediately
                // repeat the startup process query we just completed.
                self.observeFXConnection(initialDelay: running ? .seconds(3) : .seconds(10))
                self.appendLog(.debug, "Reopened verified FX game observation")
            } catch {
                // Failure must not retry, clear the saved credential, or infer
                // that the selected Guest is idle. Normal explicit actions keep their own auth flow.
                guard self.acceptsStartupGameObservation(root: root) else { return }
                self.appendLog(.debug, "Startup FX game observation unavailable")
            }
        }
    }

    private func applyFXScan(_ result: [String: JSONValue]) {
        let previous = fxSelection.selectedPath
        var updated = fxSelection
        let directories = FXDiscoveryService.applicationsDirectories()
        let rowsChanged = updated.reconcile(result["candidates"]?.array.map(\.object) ?? [],
                                            incomplete: result["scan_incomplete"]?.boolean != false,
                                            covered: { FXDiscoveryService.isShallowApp($0, in: directories) })
        if rowsChanged { fxSelection = updated }
        let path = updated.selectedPath ?? ""
        if previous != updated.selectedPath || runtimeRoot != path { runtimeRoot = path }
        refreshMetalFXPreference()
    }

    func selectFX(_ path: String, userInitiated: Bool = false) {
        guard !tasks.busy, !gameMaintenancePaused else { return }
        if fxSelection.selectedPath != path {
            if userInitiated { InterfaceSound.shared.play(.card) }
            // Cancel the old instance's passive observer; it must not own the
            // new instance's state or stop the new observer from starting.
            stopFXConnectionObservation()
            clearSessionCredentials()
            credentialIssue = nil
            performanceConfigurationState = PerformanceConfigurationState()
        }
        fxSelection.select(path)
        runtimeRoot = fxSelection.selectedPath ?? ""
        inspectedTarget = nil
        refreshMetalFXPreference()
        observeFXConnection()
        if let destination = pendingEnvironmentDestination, fxSelection.selected != nil {
            pendingEnvironmentDestination = nil
            selection = .dashboard
            startEnvironmentWorkflow(launchGame: destination == .game, explicitCheck: destination == .setup)
        }
    }
    func scanFX(manualPath: String? = nil, openingLaunch: Bool = false, workflow: EnvironmentWorkflowDestination? = nil) {
        guard !gameMaintenancePaused else { return }
        if fxDiscovery == nil {
            let scanStartedAt = ProcessInfo.processInfo.systemUptime
            let discovered = Task.detached(priority: .utility) {
                FXDiscoveryService.scan()
            }
            fxDiscovery = discovered
            scanningFX = true
            fxDiscoveryCompletion = Task { @MainActor [weak self] in
                let result = await discovered.value
                guard let self, !Task.isCancelled else { return }
                self.applyFXScan(result)
                self.appendLog(.debug, String(format: "Host FX metadata scan: %.1f ms (no Guest operations)",
                    (ProcessInfo.processInfo.systemUptime - scanStartedAt) * 1000))
                if self.results["list_fx_versions"] != result { self.results["list_fx_versions"] = result }
                self.scanningFX = false
                self.fxDiscovery = nil
                self.fxDiscoveryCompletion = nil
                if self.connectionMonitor == nil, let path = self.fxSelection.selectedPath {
                    let host = try? await self.core.request("observe_host_fx_only", timeout: 8,
                        params: self.fxSelection.launchParameters(runtimeRoot: path), background: true)
                    if self.fxSelection.selectedPath == path,
                       let running = host?.result["fx_host_running"]?.boolean {
                        self.selectedFXRunning = running
                        self.updates.setInstallationScopeUnverified(running)
                    }
                } else if self.fxSelection.selectedPath == nil {
                    self.updates.setInstallationScopeUnverified(false)
                }
            }
        }
        let destination = workflow ?? (openingLaunch ? .game : nil)
        let confirmedPathBeforeScan = fxSelection.selected?["path"]?.text
        guard manualPath != nil || destination != nil else { return }
        let completion = fxDiscoveryCompletion
        Task { @MainActor [weak self] in
            await completion?.value
            guard let self, !Task.isCancelled, !self.tasks.busy, !self.gameMaintenancePaused else { return }
            if let rawPath = manualPath {
                let row = await Task.detached(priority: .utility) {
                    let path = URL(fileURLWithPath: rawPath).resolvingSymlinksInPath().path
                    return FXDiscoveryService.identity(of: path).flatMap { $0.valid ? FXDiscoveryService.candidate($0) : nil }
                }.value
                guard !self.tasks.busy, !self.gameMaintenancePaused else { return }
                self.fxSelectionIssue = row == nil
                if let row, let path = row["path"]?.text {
                    self.applyFXScan(["candidates": .array([.object(row)]), "scan_incomplete": .bool(true)])
                    self.selectFX(path, userInitiated: true)
                }
            }
            if let destination {
                if let current = self.fxSelection.selectedPath, self.fxSelection.selected != nil,
                   (current == confirmedPathBeforeScan || manualPath != nil && !self.fxSelectionIssue) {
                    self.startEnvironmentWorkflow(launchGame: destination == .game, explicitCheck: destination == .setup)
                } else {
                    // Discovery is not consent to boot a newly found or moved target.
                    self.pendingEnvironmentDestination = destination
                    self.selection = .dashboard
                }
            }
        }
    }
    @Published var runtimeRoot = "" {
        didSet {
            if oldValue != runtimeRoot {
                review.clear()
                displaySettings.refresh(selected: false)
                observedEnvironmentImage = nil
                checkFXEnvironmentSuccessKey = nil
                stopFXConnectionObservation()
                clearSessionCredentials(); clearNetworkState(); performanceConfigurationState = PerformanceConfigurationState(); targetInspection = [:]; targetInspectionError = nil; inspectedTarget = nil
                if !runtimeRoot.isEmpty, !NativeLocalization.isolatedUXSmoke {
                    UserDefaults.standard.set(runtimeRoot, forKey: "NativeRememberedRuntimeRoot")
                }
            }
        }
    }
    @Published private(set) var targetInspection: [String: JSONValue] = [:]
    @Published private(set) var targetInspectionError: ErrorState?
    @Published private(set) var inspectingTarget = false
    private var inspectedTarget: String?
    var targetInspectionIdentity: String { runtimeRoot + "|" + (fxSelection.selectedPath ?? "") + "|" + fxVersion }
    func inspectTargetIfNeeded(force: Bool = false) {
        let root = runtimeRoot, identity = targetInspectionIdentity, launchParameters = fxSelection.launchParameters(runtimeRoot: runtimeRoot)
        guard (hasLoaded || error != nil), !root.isEmpty, !tasks.busy, !gameMaintenancePaused,
              gameRunningForUpdate == false, force || inspectedTarget != identity else { return }
        inspectingTarget = true
        targetInspection = [:]; targetInspectionError = nil
        tasks.start { [weak self] in
            guard let self else { return }
            defer { self.inspectingTarget = false }
            do {
                let reply = try await self.core.request("inspect_launch_target", params: launchParameters)
                guard self.targetInspectionIdentity == identity else { return }
                guard reply.result["scope"]?.text == "selected_target_file_metadata_only",
                      reply.result["archive_files_match"]?.boolean != nil,
                      reply.result["fx_executable_present"]?.boolean != nil else { throw ErrorState("PROTOCOL_ERROR") }
                self.targetInspection = reply.result
                self.inspectedTarget = identity
            } catch {
                guard self.targetInspectionIdentity == identity else { return }
                self.targetInspectionError = error as? ErrorState ?? ErrorState("CORE_UNAVAILABLE")
                self.inspectedTarget = identity
            }
        }
    }
    @Published private(set) var performanceConfigurationState = PerformanceConfigurationState()
    var performanceConfiguration: [String: JSONValue] { performanceConfigurationState.snapshot }
    var performancePreview: [String: JSONValue] { performanceConfigurationState.preview }
    var currentPerformance: [String: JSONValue] {
        performanceConfiguration["current"]?.object ?? performanceSnapshot["current"]?.object ?? [:]
    }
    var latestPerformanceOperation: GUIOperationRecord? {
        guiRecords.values.lazy.filter { $0.method.hasPrefix("performance_") }.max { $0.startedAt < $1.startedAt }
    }
    var editedPerformance: [String: JSONValue] {
        get { performanceConfigurationState.edited }
        set { performanceConfigurationState.edited = newValue; performanceConfigurationState.preview = [:] }
    }
    @Published private(set) var performanceSnapshot: [String: JSONValue] = [:]
    @Published private(set) var guiRecords: [String: GUIOperationRecord] = [:]
    @Published private(set) var sshConfiguration: [String: JSONValue] = [:]
    @Published private(set) var sshConnectionTarget: [String: JSONValue] = [:]
    @Published private(set) var operationResult: [String: JSONValue] = [:]
    @Published private(set) var operationError: ErrorState?
    @Published private(set) var operationEvents: [[String: JSONValue]] = []
    @Published private(set) var launchSession = LaunchSession()
    private var operationGeneration = UUID()
    @Published var appearance = UserDefaults.standard.string(forKey: "NativeAppearance")
        .flatMap(Appearance.init(rawValue:)) ?? .dark {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "NativeAppearance") }
    }
    @Published private(set) var results: [String: [String: JSONValue]] = [:]
    @Published private(set) var observedAt: String?
    @Published private(set) var error: ErrorState?
    let logs = SessionLogs()
    @Published private(set) var hasLoaded = false
    @Published private(set) var stale = false
    @Published private(set) var refreshing = false
    @Published private(set) var fieldErrors: [String: String] = [:]
    let tasks = TaskManager()
    private let core = NativeCoreService()

    func t(_ key: String) -> String { NativeStrings.text(key, language: languageCode) }
    func pageTitle(_ page: Page) -> String { page.title(languageCode) }
    /// Freeze the installation presented to the user immediately. A read-only
    /// Host preflight resolves the physical image before any launch or writes.
    func capturedFXAction(root: String) -> [String: JSONValue] {
        var result = fxSelection.launchParameters(runtimeRoot: root)
        if let expected = fxSelection.instanceIdentity(for: root) { result["expected_fx_file"] = .string(expected) }
        if let path = selectedFXRunning == true ? credentialDisk : fxSelection.selected?["preferred_disk_path"]?.text {
            result["expected_disk_path"] = .string(path)
            if let observed = observedActionDisk, observed.fx == root, observed.disk == path {
                result["expected_disk_stamp"] = .string(observed.stamp)
            } else if let stamp = fxSelection.inspectedStamp(for: path) {
                result["expected_disk_stamp"] = .string(stamp)
            }
        }
        return result
    }

    /// Saving an offline choice explicitly may validate only the selected image.
    /// This never starts FX or connects to SteamOS.
    private func savePendingGraphicsChoice(_ save: @escaping (String) -> Void) {
        let captured = capturedFXAction(root: runtimeRoot)
        tasks.start { [weak self] in
            guard let self else { return }
            do {
                let bound = try await self.bindFXAction(captured).parameters
                guard let scope = self.graphicsChoiceScope(fx: bound["expected_fx_file"]?.text,
                                                             stamp: bound["expected_disk_stamp"]?.text) else {
                    throw ErrorState("FX_IDENTITY_UNVERIFIED", details: ["reason": .string("selected_image_unavailable")])
                }
                save(scope)
                self.graphicsError = nil
            } catch {
                self.graphicsError = error as? ErrorState ?? ErrorState("CORE_UNAVAILABLE")
            }
        }
    }

    func bindFXAction(_ captured: [String: JSONValue]) async throws
        -> (parameters: [String: JSONValue], imageIdentity: String) {
        guard let path = captured["fx_path"]?.text, !path.isEmpty else { throw ErrorState("FX_UNAVAILABLE") }
        guard captured["expected_fx_file"]?.text != nil else { throw ErrorState("FX_IDENTITY_UNVERIFIED") }
        var probe = captured
        probe["observe_only"] = .bool(true)
        probe["strict_action_disk"] = .bool(true)
        let evidence = try await core.request("credential_target", timeout: 30, params: probe).result
        try Task.checkCancellation()
        guard path == runtimeRoot, path == fxSelection.selectedPath else { throw ErrorState("TARGET_CHANGED") }
        guard let disk = evidence["disk_file_identity"]?.text else {
            throw ErrorState("FX_IDENTITY_UNVERIFIED", details: ["reason": .string("selected_image_unavailable")])
        }
        guard evidence["disk_guid"]?.text != nil, let imageIdentity = evidence["ssh_image_identity"]?.text else {
            throw ErrorState("FX_IDENTITY_UNVERIFIED", details: ["reason": .string("selected_image_gpt_unverified")])
        }
        if let currentPath = evidence["disk"]?.text, let stamp = evidence["disk_stamp"]?.text {
            var selection = fxSelection
            let observed = selection.observeEnvironmentImage(for: path, binding: evidence)
            let stampChanged = selection.observeDiskMetadata([currentPath: .string(stamp)])
            let imported = selection.inheritVerifiedStableHistory(currentGeneration: GuestMutationCoordinator.currentGeneration(forDiskFileIdentity:))
            if observed || stampChanged || imported { fxSelection = selection }
        }
        var bound = captured
        bound["expected_disk_file"] = .string(disk)
        if let currentPath = evidence["disk"]?.text { bound["expected_disk_path"] = .string(currentPath) }
        bound["expected_disk_stamp"] = evidence["disk_stamp"]
        return (bound, imageIdentity)
    }

    func runOperation(_ method: String, params: [String: JSONValue] = [:], audibleResult: Bool = false) {
        guard !tasks.busy else { return }
        guard canPrepareEnvironment || ["get_logs", "read_configuration"].contains(method) else {
            operationError = ErrorState("GAME_RUNNING", method: method)
            return
        }
        let generation = UUID(); operationGeneration = generation
        if !["get_logs", "read_configuration"].contains(method) {
            beginDiagnostic(generation, intent: method, launchesGame: method == "launch_game")
        }
        workflowLog(generation, "\(method): \(logStatus("started"))", operation: method, status: "started")
        let selectedRoot = runtimeRoot
        let requiresBoundFX = ["start_fx", "stop_fx", "restart_fx", "start_steam", "launch_game"].contains(method)
        let queuedLaunchParameters = requiresBoundFX ? capturedFXAction(root: selectedRoot) : fxSelection.launchParameters(runtimeRoot: selectedRoot)
        var redactor = credentials.redactor
        if method == "launch_game" { launchSession.begin(root: selectedRoot, taskID: generation); recordLaunch() }
        if method == "observe_launch", selectedRoot != launchSession.root { launchSession.begin(root: selectedRoot) }
        guiRecords[method] = GUIOperationRecord(method: method, target: selectedRoot)
        operationError = nil; operationResult = [:]; operationEvents = []
        credentialIssue = nil
        if method.hasPrefix("performance_") { performanceConfigurationState.preview = [:] }
        tasks.start { [weak self] in
            guard let self else { return }
            do {
                var input: [String: JSONValue] = params.filter { !["password","passphrase","sudo_password"].contains($0.key) }
                let launchParameters: [String: JSONValue]
                if requiresBoundFX {
                    launchParameters = try await self.bindFXAction(queuedLaunchParameters).parameters
                } else {
                    launchParameters = queuedLaunchParameters
                }
                if !selectedRoot.isEmpty { input["runtime_root"] = .string(selectedRoot) }
                if ["launch_game", "preflight_launch", "observe_launch", "connect_fx", "inspect_guest_environment", "check_fx_state", "start_fx", "stop_fx", "restart_fx", "start_steam", "test_ssh", "test_guest_sudo", "inspect_guest", "save_network_snapshot", "restore_guest_ipv6", "read_steamos_ipv6", "preview_steamos_ipv6", "apply_steamos_ipv6", "run_network_diagnostics"].contains(method) {
                    input.merge(launchParameters) { _, selected in selected }
                }
                if method == "start_fx" {
                    input["graphics_mode"] = .string(self.graphicsChoice.rawValue)
                }
                if let note = input["note"]?.text { input["note"] = .string(redactor.text(note)) }
                if method == "save_configuration", let value = input["configuration"], redactor.containsSecret(value) { throw ErrorState("SENSITIVE_CONFIGURATION") }
                if ["launch_game","test_ssh","test_guest_sudo","restore_guest_ipv6","connect_fx","inspect_guest_environment","start_steam","stop_fx","restart_fx","inspect_guest","apply_performance","save_network_snapshot","apply_steamos_ipv6"].contains(method) {
                    input.merge(launchParameters) { _, selected in selected }
                    if method == "test_ssh" {
                        self.sshConnectionTarget = [:]
                    }
                    let connection = try await self.credentialInput(launchParameters)
                    if method == "test_ssh" {
                        self.sshConnectionTarget = connection.binding["effective_ssh"]?.object.filter {
                            ["host", "port", "username"].contains($0.key)
                        } ?? [:]
                    }
                    input.merge(connection.parameters) { _, value in value }
                    redactor = self.credentials.redactor
                }
                let eventRedactor = redactor
                let authInput = input
                let revision = input["credential_revision"]?.text ?? ""
                let hostIdentity = input["credential_host_identity"]?.text ?? ""
                let credentialTarget = [selectedRoot, revision, hostIdentity].joined(separator: "|")
                let operationTimeout: TimeInterval
                switch method {
                case "launch_game": operationTimeout = 600
                case "restart_fx": operationTimeout = 320
                case "stop_fx": operationTimeout = 200
                case "start_steam": operationTimeout = 220
                case "performance_apply", "performance_restore": operationTimeout = 900
                default: operationTimeout = 90
                }
                if method == "read_performance" { self.appendLog(.info, "read_performance: started") }
                let onEvent: @Sendable ([String: JSONValue]) -> Void = { [weak self] event in
                    Task { @MainActor in
                        guard let self, self.operationGeneration == generation else { return }
                        self.recordMeasurements(event, taskID: generation)
                        if method == "launch_game" { self.consumeLaunchEvent(event) }
                        if event["kind"]?.text == "credential_status",
                           let role = event["credential_kind"]?.text.flatMap(CredentialKind.init(rawValue:)) {
                            if event["status"]?.text == "rejected" { self.credentials.reject(role) }
                            else if event["status"]?.text == "authenticated", let value = authInput[role.bridgeField]?.text {
                                await self.credentials.authenticated(role, value: value, target: credentialTarget)

                            }
                        }
                        let safeEvent = eventRedactor.event(event)
                        self.operationEvents.append(safeEvent)
                        var logEvent = safeEvent
                        logEvent["id"] = .string(UUID().uuidString)
                        logEvent["task_id"] = .string(generation.uuidString)
                        logEvent["operation"] = .string(method)
                        self.diagnosticTask?.append(logEvent)
                        if self.diagnosticTask?.id == generation, let stage = safeEvent["stage"]?.text {
                            self.diagnosticTask?.observe(stage: stage, status: safeEvent["status"]?.text)
                        }
                        if method == "launch_game" { logEvent["message"] = .string("[\(generation.uuidString)] " + (safeEvent["message"]?.text ?? "")) }
                        self.logs.appendRuntime(logEvent)
                        if self.operationEvents.count > 200 { self.operationEvents.removeFirst(self.operationEvents.count - 200) }
                    }
                }
                let reply = try await self.core.request(method, timeout: operationTimeout, params: input, onEvent: onEvent)
                if let action = GUIAction(rawValue: method), !action.accepts(reply.result) { throw ErrorState("PROTOCOL_ERROR", method: method) }
                if ["stop_fx", "restart_fx"].contains(method) {
                    self.clearSessionCredentials()
                    self.selectedFXRunning = reply.result["fx_host_running"]?.boolean
                    if self.selectedFXRunning == true {
                        self.observeFXConnection()
                    }
                } else if let boot = reply.result["guest_boot"]?.text {
                    try self.credentials.observeGuest(boot)
                }
                for role in CredentialKind.allCases {
                    if reply.result[role.rawValue + "_password_verified"]?.boolean == true, let value = authInput[role.bridgeField]?.text {
                        await self.credentials.authenticated(role, value: value, target: credentialTarget)
                    }
                }
                if method == "read_configuration" { self.sshConfiguration = reply.result }
                if ["save_configuration", "restore_configuration"].contains(method) {
                    self.clearSessionCredentials()
                    self.sshConnectionTarget = [:]
                    self.clearNetworkState()
                    self.sshConfiguration = try await self.core.request("read_configuration").result
                }
                self.operationResult = reply.result
                if method == "read_performance" { self.performanceSnapshot = reply.result }
                if ["performance_read", "performance_apply", "performance_restore"].contains(method), self.runtimeRoot == selectedRoot {
                    self.performanceConfigurationState.acceptSnapshot(reply.result)
                }
                if ["performance_preview", "performance_restore_preview"].contains(method), self.runtimeRoot == selectedRoot { self.performanceConfigurationState.acceptPreview(reply.result) }
                self.guiRecords[method]?.finish()
                if audibleResult { InterfaceSound.shared.finish(taskID: generation, succeeded: true) }
                self.finishDiagnostic(generation, evidence: reply.result)
                self.recordGUIOperation(method)
                if method == "launch_game" || method == "observe_launch" { self.launchSession.complete(reply.result, at: reply.observedAt); self.recordLaunch() }
                if method == "launch_game", reply.result["game_process_detected"]?.boolean == true,
                   !Task.isCancelled, self.operationGeneration == generation,
                   self.operationSelection?.method == method {
                    self.operationSelection = nil
                }
            } catch {
                let failure = error as? ErrorState ?? ErrorState("PROTOCOL_ERROR", method: method)
                self.operationError = ErrorState(failure.code, method: failure.method, details: redactor.diagnostic(failure.details))
                if ["CREDENTIAL_SCOPE_CHANGED", "FX_ENTRY_MISMATCH", "FX_IDENTITY_UNVERIFIED", "FX_INSTANCE_MISMATCH"].contains(failure.code) { self.clearSessionCredentials() }
                self.handleCredentialFailure(failure)
                if method == "launch_game" || method == "observe_launch", let failure = self.operationError {
                    if method == "launch_game" { self.terminalDispatchFailed = true }
                    if method == "observe_launch" { self.launchSession = LaunchSession() }
                    self.launchSession.fail(failure)
                    self.recordLaunch()
                }
                self.guiRecords[method]?.finish(self.operationError)
                if audibleResult, failure.code != "CANCELLED" { InterfaceSound.shared.finish(taskID: generation, succeeded: false) }
                self.finishDiagnostic(generation, failure: self.operationError)
                self.recordGUIOperation(method)
            }
        }
    }
    func discardPerformancePreview() { performanceConfigurationState.preview = [:] }
    func previewPerformance(restore: Bool = false) {
        guard let revision = performanceConfiguration["revision"]?.text else { return }
        runOperation(restore ? "performance_restore_preview" : "performance_preview", params: [
            "expected_revision": .string(revision), "values": .object(editedPerformance)])
    }
    func confirmPerformance() {
        guard let plan = performancePreview["plan"]?.object,
              let token = performancePreview["token"]?.text,
              let revision = plan["revision"]?.text,
              let after = plan["after"] else { return }
        runOperation(plan["restore"]?.boolean == true ? "performance_restore" : "performance_apply", params: [
            "confirmed": .bool(true), "expected_revision": .string(revision), "values": after, "preview_token": .string(token)])
    }
    func perform(_ action: GUIAction) {
        guard !tasks.busy else { return }
        operationError = nil; operationResult = [:]; operationEvents = []
        if action == .game {
            guard canStartDashboardGame else { return }
            InterfaceSound.shared.play(.launch)
            if fxSelection.selected != nil { startEnvironmentWorkflow(launchGame: true) }
            else { scanFX(); selection = .dashboard }
            return
        }
        // An explicit control click supplies consent; Core still verifies the target,
        // operation authorization, readiness and conflicting work independently.
        runOperation(action.rawValue, params: ["confirmed": .bool(true)], audibleResult: true)
    }
    private func recordGUIOperation(_ method: String) {
        guard let record = guiRecords[method] else { return }
        let details: [String: JSONValue] = ["task_id": .string(operationGeneration.uuidString), "operation": .string(method), "started_at": .string(ISO8601DateFormatter().string(from: record.startedAt)),
            "ended_at": .string(ISO8601DateFormatter().string(from: record.endedAt ?? Date())), "status": .string(record.status.rawValue),
            "error_code": .string(record.error?.code ?? "none")]
        let severity: SessionLogSeverity
        switch record.status {
        case .failed, .timedOut: severity = .error
        case .succeeded:
            switch GUIAction(rawValue: method) {
            case .connect, .startFX, .stopFX, .restartFX, .steam: severity = .success
            default: severity = .info // A validated reply or observed process does not prove gameplay.
            }
        default: severity = .info
        }
        if let data = try? JSONEncoder().encode(JSONValue.object(details)), let text = String(data: data, encoding: .utf8) {
            logs.appendRuntime(["id": .string(UUID().uuidString), "at": .string(CoreClock.stamp(precise: true)),
                                "source": .string("Native action"), "level": .string(severity.rawValue),
                                "message": .string(credentials.redactor.text(text))])
        }
    }
    private var pendingEnvironmentDestination: EnvironmentWorkflowDestination?
    @Published var environmentWorkflow = EnvironmentWorkflow()
    private var workflowPhaseStarted = ProcessInfo.processInfo.systemUptime
    private var workflowStarted = ProcessInfo.processInfo.systemUptime
    private var workflowEventIDs = Set<String>()
    private var workflowStageStarted: [String: TimeInterval] = [:]
    private var diagnosticTask: TaskDiagnosticRecord?

    private func beginDiagnostic(_ id: UUID, intent: String, launchesGame: Bool,
                                 requestedGraphics: GraphicsMode? = nil) {
        let candidate = fxSelection.selected
        let bundle = fxSelection.selectedPath.flatMap { Bundle(url: URL(fileURLWithPath: $0)) }
        let build = bundle?.object(forInfoDictionaryKey: "SteamacGitCommit") as? String
            ?? bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        let graphics = requestedGraphics ?? graphicsChoice
        var metadata: [String: JSONValue] = [
            "fx_instance": candidate?["name"] ?? .null,
            "fx_version": candidate?["version"] ?? .null,
            "fx_build": build.map(JSONValue.string) ?? .null,
            "proton_requested": .string(graphics.tool),
            "graphics_requested": .string(graphics.rawValue),
            "environment_history": fxSelection.selectedPath.map {
                .string(hasRememberedEnvironment($0) ? "configured_at_task_start" : "no_matching_receipt_at_task_start")
            } ?? .null
        ]
        if let path = fxSelection.selectedPath {
            metadata["fx_instance_id"] = .string(String(CoreHash.sha256(Data(path.utf8)).prefix(12)))
        }
        diagnosticTask = .init(id: id, intent: intent, launchedGame: launchesGame,
                               startUptime: ProcessInfo.processInfo.systemUptime,
                               startAt: CoreClock.stamp(precise: true), metadata: metadata)
    }

    private func bindDiagnosticEnvironment(_ id: UUID, binding: [String: JSONValue]) {
        guard diagnosticTask?.id == id else { return }
        diagnosticTask?.metadata["image_id_redacted"] = binding["ssh_image_identity"]?.text.map {
            .string(String(CoreHash.sha256(Data($0.utf8)).prefix(12)))
        }
    }

    private func finishDiagnostic(_ id: UUID, failure: ErrorState? = nil, stage: String? = nil,
                                  plan: DeploymentPlan? = nil, evidence: [String: JSONValue] = [:]) {
        guard var task = diagnosticTask, task.id == id, task.endAt == nil else { return }
        task.recordComponents(plan, evidence: evidence)
        let allow = ["reason", "diagnostic_reason", "summary", "stage", "component", "exit_code", "steam_exit_code",
                     "status", "recovery", "recovery_reason", "recovery_code", "original_code", "timeout_ms", "expected", "actual"]
        let safe = failure.map { error in
            ErrorState(error.code, method: error.method,
                       details: credentials.redactor.diagnostic(error.details.filter { allow.contains($0.key) }))
        }
        let at = CoreClock.stamp(precise: true)
        task.finish(safe, fallbackStage: stage, at: at, uptime: ProcessInfo.processInfo.systemUptime)
        let findings = task.intent == "check_environment" && safe == nil && review.report?.needsAttention == true
        if findings { task.result = "Needs attention" }
        diagnosticTask = task
        let result = [task.result, safe?.code, safe?.details["reason"]?.text ?? safe?.details["diagnostic_reason"]?.text]
            .compactMap { $0 }.joined(separator: " · ")
        let level: SessionLogSeverity = findings ? .warning : safe == nil ? .success : safe?.code == "CANCELLED" ? .info : .error
        workflowLog(id, result, level: level, at: at,
                    operation: task.operation, stage: task.stage, status: "finished",
                    elapsedMS: task.taskElapsedMS)
    }

    private func logStatus(_ value: String) -> String {
        switch value {
        case "running": return t("ui.157")
        case "failed": return t("ui.125")
        case "waiting": return t("ui.logs.waiting")
        case "deferred": return t("ui.logs.deferred")
        case "done", "passed", "completed": return t("ui.logs.completed")
        case "started": return t("ui.logs.started")
        default: return value
        }
    }

    private static let launchLogger = Logger(subsystem: "com.lsjop.helldivers2fx.native.phase1", category: "launch")

    private func workflowLog(_ id: UUID, _ message: String, level: SessionLogSeverity = .info, at: String? = nil,
                             operation: String? = nil, stage: String? = nil, status: String? = nil,
                             elapsedMS: Int? = nil) {
        let safe = credentials.redactor.text(message)
        if environmentWorkflow.launchesGame {
            Self.launchLogger.notice("task=\(id.uuidString, privacy: .public) level=\(level.rawValue, privacy: .public) \(safe, privacy: .private)")
        }
        var row: [String: JSONValue] = ["id": .string(UUID().uuidString),
            "at": .string(at ?? CoreClock.stamp(precise: true)), "source": .string("Workflow"),
            "level": .string(level.rawValue), "message": .string("[\(id.uuidString)] " + safe),
            "task_id": .string(id.uuidString)]
        if let operation { row["operation"] = .string(operation) }
        if let stage { row["stage"] = .string(stage) }
        if let status { row["status"] = .string(status) }
        if let elapsedMS { row["elapsed_ms"] = .number(Double(elapsedMS)) }
        if diagnosticTask?.id == id, let stage, status != "finished" {
            diagnosticTask?.observe(stage: stage, status: status)
        }
        diagnosticTask?.append(row)
        logs.appendRuntime(row)
    }
    private func workflowPhase(_ phase: EnvironmentWorkflowPhase) {
        let now = ProcessInfo.processInfo.systemUptime
        let id = environmentWorkflow.taskID
        workflowLog(id, "\(t(environmentWorkflow.phase.titleKey)): \(logStatus("completed")) (\(Int(max(0, now - workflowPhaseStarted)))s)")
        environmentWorkflow.archiveComponent = nil
        environmentWorkflow.archivePhase = nil
        environmentWorkflow.phase = phase
        workflowPhaseStarted = now
        workflowLog(id, "\(t(phase.titleKey)): \(logStatus("started"))", stage: phase.rawValue, status: "running")
    }
    func steamRuntimePhaseTitle(_ phase: String) -> String {
        switch phase {
        case "login": return t("ui.steamRuntime.login")
        case "requesting": return t("ui.steamRuntime.requesting")
        case "downloading": return t("ui.steamRuntime.downloading")
        case "installing": return t("ui.steamRuntime.installing")
        case "verifying": return t("ui.steamRuntime.verifying")
        case "ready": return t("ui.steamRuntime.ready")
        default: return t("ui.steamRuntime.checking")
        }
    }
    private func workflowEvent(_ event: [String: JSONValue], taskID: UUID, operation: String? = nil) {
        guard environmentWorkflow.taskID == taskID else { return }
        let request = event["request_id"]?.text ?? ""
        let sequence = event["sequence"]?.integer ?? -1
        let key = request + ":" + String(sequence)
        guard !request.isEmpty, sequence >= 0, workflowEventIDs.insert(key).inserted else { return }
        if workflowEventIDs.count > 1000 { workflowEventIDs.removeAll(keepingCapacity: true); workflowEventIDs.insert(key) }
        let at = event["at"]?.text
        let method = operation ?? event["method"]?.text
        if let stage = event["graphics_stage"]?.text {
            let reason = event["reason"]?.text ?? event["diagnostic_reason"]?.text
            let summary = [stage, reason].compactMap { $0 }.joined(separator: " · ")
            let level = SessionLogSeverity(explicit: event["level"]?.text)
            workflowLog(taskID, summary, level: level, at: at, operation: method, stage: stage,
                        status: event["status"]?.text ?? "running")
        } else if let raw = event["stage"]?.text, let stage = LaunchStage(rawValue: raw),
           let status = event["status"]?.text, ["running", "waiting", "done", "passed", "failed"].contains(status) {
            Self.launchLogger.notice("task=\(taskID.uuidString, privacy: .public) stage=\(raw, privacy: .public) status=\(status, privacy: .public)")
            let now = ProcessInfo.processInfo.systemUptime
            let started = workflowStageStarted[raw]
            if status == "running", started == nil { workflowStageStarted[raw] = now }
            let terminal = ["done", "passed", "failed"].contains(status)
            let elapsedMS = terminal ? started.map { Int(max(0, now - $0) * 1_000) } : nil
            let elapsed = elapsedMS.map { " (\($0 / 1_000)s)" } ?? ""
            if terminal { workflowStageStarted.removeValue(forKey: raw) }
            workflowLog(taskID, "\(stage.title(languageCode)): \(logStatus(status))\(elapsed)", level: status == "failed" ? .error : status == "passed" ? .success : .info,
                        at: at, operation: method, stage: raw, status: status,
                        elapsedMS: elapsedMS)
        } else if event["kind"]?.text == "steam_runtime_stage", environmentWorkflow.phase == .deploying,
                  let phase = event["runtime_phase"]?.text,
                  ["checking", "login", "requesting", "downloading", "installing", "verifying", "ready"].contains(phase) {
            environmentWorkflow.archiveComponent = "steam-runtime"
            environmentWorkflow.archivePhase = phase
            workflowLog(taskID, steamRuntimePhaseTitle(phase), at: at)
        } else if event["kind"]?.text == "bundle_archive_stage", environmentWorkflow.phase == .deploying,
                  let component = event["component"]?.text, component == "Proton-JE",
                  let phase = event["archive_phase"]?.text, ["sftp", "install", "finished"].contains(phase) {
            environmentWorkflow.archiveComponent = phase == "finished" ? nil : component
            environmentWorkflow.archivePhase = phase == "finished" ? nil : phase
        } else if event["kind"]?.text == "deployment_component", let component = event["component"]?.text,
                  ["fex", "proton", "steam", "tool", "launch", "vulkan"].contains(component),
                  let status = event["status"]?.text, ["running", "done", "failed", "deferred"].contains(status) {
            let key = "component:" + component
            let now = ProcessInfo.processInfo.systemUptime
            let start = workflowStageStarted[key]
            if status == "running" { workflowStageStarted[key] = now }
            let elapsed = status != "running" && start != nil ? " (\(Int(max(0, now - start!)))s)" : ""
            if status != "running" { workflowStageStarted.removeValue(forKey: key) }
            workflowLog(taskID, "\(component): \(logStatus(status))\(elapsed)", level: status == "failed" ? .error : status == "deferred" ? .warning : status == "done" ? .success : .info,
                        at: at, operation: method, stage: component, status: status,
                        elapsedMS: status == "running" ? nil : start.map { Int(max(0, now - $0) * 1_000) })
        } else if let raw = event["deployment_state"]?.text, let stage = DeploymentState(rawValue: raw) {
            workflowLog(taskID, "FX runtime / Proton / Steam: \(stage.rawValue)", at: at)
        } else if event["kind"]?.text == "credential_status", event["status"]?.text == "authenticated" {
            workflowLog(taskID, "SSH / sudo: authenticated", level: .success, at: at, stage: event["credential_kind"]?.text ?? "SSH", status: "authenticated")
        } else if event["kind"]?.text == "launch_request", let success = event["command_succeeded"]?.boolean {
            workflowLog(taskID, t(success ? "ui.logs.commandSucceeded" : "ui.logs.alreadyRunning"), level: success ? .success : .info, at: at,
                        operation: method, stage: "GameLaunchCommand", status: success ? "passed" : nil)
        } else if [.warning, .error, .success].contains(SessionLogSeverity(explicit: event["level"]?.text)),
                  let message = event["message"]?.text, !message.isEmpty {
            workflowLog(taskID, message, level: SessionLogSeverity(explicit: event["level"]?.text), at: at, operation: method)
        }
    }
    private func bindGraphicsReboot(_ result: [String: JSONValue], input: [String: JSONValue]) throws {
        if let transition = result["reboot_transition"]?.object,
           let old = transition["from"]?.text, let new = transition["to"]?.text,
           let revision = input["credential_revision"]?.text,
           let original = input["credential_host_identity"]?.text,
           let identity = transition["host_identity"]?.text {
            let target = runtimeRoot + "|" + revision + "|"
            if credentials.scope == target + original {
                if credentials.guestBoot == nil { try credentials.bindGuest(old) }
                try credentials.acceptExpectedReboot(from: old, to: new, target: target + original, reboundTarget: target + identity)
            }
        }
    }

    private func recordGraphicsCredentialSuccess(_ reply: CoreReply, parameters: [String: JSONValue],
                                                 connection: CredentialInput) async {
        guard credentials.scope == connection.scope,
              reply.result["ssh_password_verified"]?.boolean == true,
              let password = parameters["password"]?.text else { return }
        await credentials.authenticated(.ssh, value: password, target: connection.scope)
        guard credentials.scope == connection.scope, credentials.reusable(.ssh) else { return }
        credentialConnectionStatus = "connected"
        if credentialIssue?.resolvedByVerifiedSSHPassword == true { credentialIssue = nil }
        if credentialConnectionError?.resolvedByVerifiedSSHPassword == true { credentialConnectionError = nil }
    }

    func startEnvironmentWorkflow(launchGame: Bool, modeChange: GraphicsMode? = nil, explicitCheck: Bool = false,
                                  approval: EnvironmentHealth.Proposal? = nil) {
        guard !tasks.busy, !gameMaintenancePaused, !launchGame || canStartDashboardGame else { return }
        guard approval == nil || (explicitCheck && !launchGame && modeChange == nil) else { return }
        review.clear()
        guard fxSelection.selected != nil else {
            scanFX(workflow: launchGame ? .game : .setup)
            return
        }
        guard !needsFXUpdate else { graphicsError = ErrorState("FX_UPDATE_REQUIRED"); return }
        credentialIssue = nil
        environmentWorkflow = EnvironmentWorkflow(phase: .startingFX, launchesGame: launchGame)
        let taskID = environmentWorkflow.taskID
        let intent = modeChange != nil ? "apply_graphics"
            : explicitCheck ? "check_environment" : launchGame ? "launch_game" : "configure_environment"
        beginDiagnostic(taskID, intent: intent, launchesGame: launchGame, requestedGraphics: modeChange)
        checkingFXEnvironment = explicitCheck
        if explicitCheck {
            checkedFXEnvironmentTask = taskID
            checkFXEnvironmentFeedback?.cancel()
            checkFXEnvironmentSuccessKey = nil
            checkFXEnvironmentChanged = false
        }
        workflowStarted = ProcessInfo.processInfo.systemUptime; workflowPhaseStarted = workflowStarted
        workflowEventIDs.removeAll(); workflowStageStarted.removeAll()
        workflowLog(taskID, "\(t(launchGame ? "ui.176" : "ui.workflow.result")): \(logStatus("started"))",
                    operation: intent, status: "started")
        workflowLog(taskID, "\(t(EnvironmentWorkflowPhase.startingFX.titleKey)): \(logStatus("started"))",
                    stage: EnvironmentWorkflowPhase.startingFX.rawValue, status: "running")
        if launchGame {
            launchSession = LaunchSession()
        }
        let root = runtimeRoot
        let captured = capturedFXAction(root: root)
        graphicsSwitching = modeChange != nil
        retryGraphicsMode = modeChange
        graphicsTarget = modeChange.map { $0 == .dx11 ? "DirectX 11" : "DirectX 12" }
        graphicsProgress.stage = "StartingFX"
        graphicsProgress.fraction = nil
        graphicsError = nil
        if !explicitCheck || approval?.action == .graphics { resetGraphicsObservation() }
        tasks.start { [weak self] in
            guard let self else { return }
            var diagnosticPlan: DeploymentPlan?
            var host: EnvironmentHealth.Host?
            defer {
                if self.environmentWorkflow.phase == .completed {
                    self.finishDiagnostic(taskID, plan: diagnosticPlan, evidence: self.environmentWorkflow.evidence)
                    if launchGame, self.launchSession.processDetected {
                        self.credentialIssue = nil
                        self.credentialConnectionError = nil
                    }
                }
                // Report the true terminal result of a user-started workflow.
                // A launch success is silent, even when an observation has not yet latched.
                if self.environmentWorkflow.taskID == taskID,
                   !launchGame || self.environmentWorkflow.phase == .failed {
                    switch self.environmentWorkflow.phase {
                    case .completed:
                        if !explicitCheck || self.review.report?.needsAttention != true {
                            InterfaceSound.shared.finish(taskID: taskID, succeeded: true)
                        }
                    case .failed: InterfaceSound.shared.finish(taskID: taskID, succeeded: false)
                    default: break
                    }
                }
                self.checkingFXEnvironment = false
                if explicitCheck { self.finishFXEnvironmentFeedback(taskID: taskID) }
                self.graphicsSwitching = false
                self.graphicsProgress.stage = nil
                self.graphicsProgress.fraction = nil
                if self.environmentWorkflow.phase == .completed && (!explicitCheck || self.review.report?.environmentVerified == true) {
                    self.graphicsRecoveryRequired = false
                }
                // A user-initiated launch/check may start observation. Mere
                // startup metadata discovery never authenticates to a Guest.
                self.observeFXConnection()
            }
            var mutationMayHaveStarted = false
            do {
                let bound = try await self.bindFXAction(captured)
                let launch = bound.parameters
                if explicitCheck {
                    host = await self.review.host(pressure: self.hostMemory.display.pressure.rawValue, launch: launch)
                    try Task.checkCancellation()
                    guard host?.compatible == true && host?.access == true else { throw ErrorState("HOST_REVIEW_FAILED") }
                }
                // A disk preference can be an alias. Use this preflight's proof,
                // never the UI's path-derived scope, to select or replay intent.
                guard let capturedScope = self.graphicsChoiceScope(fx: launch["expected_fx_file"]?.text,
                                                                    stamp: launch["expected_disk_stamp"]?.text) else {
                    throw ErrorState("FX_IDENTITY_UNVERIFIED", details: ["reason": .string("selected_image_unavailable")])
                }
                let profile = self.environmentProfile(at: root)
                let requestedMode = modeChange ?? self.preference(in: capturedScope)
                let remembered = profile.flatMap {
                    self.fxSelection.configuredEnvironment(for: root, imageIdentity: bound.imageIdentity, tool: requestedMode.tool,
                        mode: requestedMode.rawValue, profileID: $0.id,
                        currentGeneration: GuestMutationCoordinator.currentGeneration(forDiskFileIdentity:))
                }
                try Task.checkCancellation()
                var input = launch
                input["runtime_root"] = .string(root)
                input["confirmed"] = .bool(true)
                input["requested_launch_tools"] = .array([.string(requestedMode.tool)])
                if launchGame && requestedMode == .dx11 {
                    input["display_change"] = try await self.displaySettings.begin(capturedScope, core: self.core,
                        binding: launch, running: self.selectedFXRunning)
                }
                var bootInput = input
                bootInput.removeValue(forKey: "display_change")
                // A receipt can avoid the Vulkan bootstrap. It cannot replace
                // the live mapping, inventory or Prefix checks before dispatch.
                if requestedMode == .dx11, let remembered,
                   remembered.profileRevision == profile?.dx11ConfigurationRevision,
                   remembered.diskFileIdentity == input["expected_disk_file"]?.text,
                   remembered.fxVersion == self.fxVersion, remembered.mutationGeneration != nil {
                    bootInput["graphics_mode"] = .string(requestedMode.rawValue)
                    bootInput["configured_tool"] = .string(requestedMode.tool)
                    bootInput["configured_image"] = .string(bound.imageIdentity)
                }
                if approval == nil {
                    let fx = try await self.core.request("start_fx", timeout: 180, params: bootInput)
                    self.environmentWorkflow.evidence = fx.result
                } else {
                    guard self.selectedFXRunning != false else { throw ErrorState("FX_NOT_RUNNING") }
                }
                try Task.checkCancellation()
                self.environmentWorkflow.completedSteps = 1
                self.workflowPhase(.connecting)
                self.graphicsProgress.stage = "ConnectingSteamOS"
                var credentialQuery = launch
                // The listener-only warm-up intentionally omits guest_boot.
                // A confirmed repair must instead sample the existing authenticated session.
                if approval == nil { credentialQuery["await_launch_ssh"] = .bool(true) }
                var connection = try await self.credentialInput(credentialQuery)
                self.bindDiagnosticEnvironment(taskID, binding: connection.binding)
                guard self.graphicsChoiceScope(fx: launch["expected_fx_file"]?.text,
                    stamp: connection.binding["disk_stamp"]?.text) == capturedScope,
                    connection.binding["ssh_image_identity"]?.text == bound.imageIdentity else {
                    throw ErrorState("TARGET_CHANGED", details: ["reason": .string("selected_image_file_changed")])
                }
                input.merge(connection.parameters) { _, value in value }
                if explicitCheck {
                    guard let host else { throw ErrorState("ENVIRONMENT_DETECTION_FAILED") }
                    try await self.checkBoundEnvironment(taskID: taskID, root: root, mode: requestedMode, scope: capturedScope,
                        host: host, launch: launch, image: bound.imageIdentity, credentialQuery: credentialQuery, input: &input,
                        connection: &connection, diagnosticPlan: &diagnosticPlan, approval: approval, mutation: &mutationMayHaveStarted)
                    return
                }
                if requestedMode == .dx12 || (!launchGame && modeChange == nil) {
                    _ = try await self.prepareComponents(launchGame: launchGame, mode: requestedMode, explicitCheck: explicitCheck,
                        taskID: taskID, root: root, credentialQuery: credentialQuery, input: &input,
                        connection: &connection, diagnosticPlan: &diagnosticPlan)
                }
                mutationMayHaveStarted = true
                try await self.applyGraphics(requestedMode, launch: launchGame, input: input, taskID: taskID,
                    connectionRequest: credentialQuery, connection: connection)
                if requestedMode == .dx11 && (!launchGame || input["display_change"] != nil) {
                    self.displaySettings.finish(capturedScope, result: self.environmentWorkflow.evidence)
                }
                if modeChange != nil { self.saveGraphicsChoice(requestedMode, scope: capturedScope) }
                self.rememberEnvironment(connection.binding, root: root, tool: requestedMode.tool, mode: requestedMode)
                self.environmentWorkflow.completedSteps = 6
                self.workflowLog(taskID, "\(self.t(self.environmentWorkflow.phase.titleKey)): \(self.logStatus("completed")) (\(Int(max(0, ProcessInfo.processInfo.systemUptime - self.workflowPhaseStarted)))s)", level: .success)
                self.environmentWorkflow.phase = .completed
                self.workflowLog(taskID, "\(self.t(launchGame ? "ui.176" : "ui.workflow.result")): \(self.logStatus("completed")) (\(Int(max(0, ProcessInfo.processInfo.systemUptime - self.workflowStarted)))s)", level: .success)
                if launchGame { self.workflowLog(taskID, self.t("ui.logs.processOnly")) }
                self.appendLog(.success, "environment_workflow: COMPLETED")
            } catch {
                let failure = error as? ErrorState ?? ErrorState(error is CancellationError ? "CANCELLED" : "PROTOCOL_ERROR")
                await self.displaySettings.recover(core: self.core)
                let outcome = CompatibilityPlan.recovery(for: failure, switching: self.graphicsSwitching,
                    mutationPossible: mutationMayHaveStarted, alreadyLocked: self.graphicsRecoveryRequired)
                if outcome.requiresRecovery && !self.graphicsRecoveryRequired { self.graphicsRecoveryRequired = true }
                if explicitCheck {
                    if host == nil { host = await self.review.host(pressure: self.hostMemory.display.pressure.rawValue) }
                    if let host { self.review.unavailable(root: root, host: host, failure: failure) }
                    if let approval {
                        let receipt = (failure.details["receipt"]?.text ?? self.environmentWorkflow.evidence["repair_receipt"]?.text)
                            .flatMap(UUID.init(uuidString:))
                        self.review.record(approval, failure.details["recovery"]?.text == "restored" ? .restored :
                            mutationMayHaveStarted ? .incomplete : .failed, receipt: receipt)
                    }
                    if ["FX_UNAVAILABLE", "FX_ENTRY_MISMATCH"].contains(failure.code) { self.scanFX() }
                } else { self.graphicsError = outcome.error }
                if !explicitCheck || mutationMayHaveStarted { self.recentReadyPlan = nil }
                if self.environmentWorkflow.evidence["proton_repair"]?.text == "attempted" {
                    self.environmentWorkflow.evidence["proton_repair"] = .string("failed: " + failure.code)
                }
                self.environmentWorkflow.failure = ErrorState(failure.code, method: failure.method,
                                                              details: self.credentials.redactor.diagnostic(failure.details))
                self.finishDiagnostic(taskID, failure: failure, stage: self.environmentWorkflow.phase.rawValue,
                                      plan: diagnosticPlan, evidence: self.environmentWorkflow.evidence)
                let reason = self.environmentWorkflow.failure?.details["reason"]?.text.map { String($0.prefix(300)) }
                let exitCode = failure.details["steam_exit_code"]?.integer ?? failure.details["exit_code"]?.integer
                let exitNote = exitCode.map { " / exit_code=" + String($0) } ?? ""
                if launchGame {
                    Self.launchLogger.error("task=\(taskID.uuidString, privacy: .public) failure=\(failure.code, privacy: .public) exit_code=\(exitCode ?? -1, privacy: .public)")
                }
                self.workflowLog(taskID, "\(self.t(self.environmentWorkflow.phase.titleKey)): \(failure.code)\(reason.map { " / " + $0 } ?? "")\(exitNote) (\(Int(max(0, ProcessInfo.processInfo.systemUptime - self.workflowPhaseStarted)))s)", level: .error)
                self.environmentWorkflow.phase = failure.code == "CANCELLED" ? .cancelled : .failed
                self.workflowLog(taskID, "\(self.environmentWorkflow.phase.rawValue): \(failure.code) (\(Int(max(0, ProcessInfo.processInfo.systemUptime - self.workflowStarted)))s)", level: .error)
                self.appendLog(.error, "environment_workflow: " + failure.code)
                if launchGame { self.terminalDispatchFailed = true }
                if self.launchSession.running { self.launchSession.fail(failure); self.recordLaunch() }
                self.handleCredentialFailure(failure)
            }
        }
    }

    private func prepareComponents(launchGame: Bool, mode: GraphicsMode, explicitCheck: Bool,
                                   taskID: UUID, root: String, credentialQuery: [String: JSONValue],
                                   input: inout [String: JSONValue], connection: inout CredentialInput,
                                   diagnosticPlan: inout DeploymentPlan?) async throws -> DeploymentPlan {
        let hostScope = root + "|" + connection.revision + "|"
        workflowPhase(.detecting)
        graphicsProgress.stage = "CheckingComponents"
        var raw: JSONValue?
        var plan: DeploymentPlan
        if !launchGame, !explicitCheck, let recent = recentReadyPlan, recent.scope == connection.scope,
           recent.plan.snapshot.boot == connection.binding["guest_boot"]?.text,
           ProcessInfo.processInfo.systemUptime - recent.observed < 30 {
            plan = recent.plan
            recordCheckReuse("verified_environment_same_boot")
        } else {
            let detected: CoreReply
            if launchGame || explicitCheck {
                let (reply, used, rebound) = try await requestLaunchRebindingBeforeDispatch("first_run_detect",
                    timeout: 240, params: input, launch: credentialQuery, previous: connection,
                    onEvent: workflowMeasurements(taskID))
                detected = reply
                input = used
                if let rebound { connection = rebound }
            } else {
                detected = try await core.request("first_run_detect", timeout: 240, params: input,
                                                  onEvent: workflowMeasurements(taskID))
            }
            guard let report = detected.result["plan"] else { throw ErrorState("PROTOCOL_ERROR") }
            raw = report
            environmentWorkflow.evidence.merge(detected.result.filter { $0.key.hasPrefix("guest_mutation_") }) { _, value in value }
            plan = try DeploymentPlan.decode(report)
            if explicitCheck {
                environmentWorkflow.evidence["graphics_review"] = detected.result["graphics_review"]
                environmentWorkflow.evidence["setup_recovery"] = detected.result["setup_recovery"]
            }
            if detected.result["ssh_password_verified"]?.boolean == true, let password = input["password"]?.text {
                await credentials.authenticated(.ssh, value: password, target: connection.scope)
            }
        }
        if explicitCheck {
            try credentials.observeGuest(plan.snapshot.boot)
            environmentWorkflow.evidence["ssh_connected"] = .bool(true)
            environmentWorkflow.evidence["guest_ready"] = .bool(true)
            environmentWorkflow.evidence["steam_running"] = .bool(plan.snapshot.steamRunning)
            environmentWorkflow.completedSteps = 3
            diagnosticPlan = plan
            return plan
        }
        if launchGame, let blocker = plan.observedMissingGameBlocker {
            diagnosticPlan = plan
            throw ErrorState(blocker.blocked ?? "GAME_INSTALL_REQUIRED", details: ["component": .string("game")])
        }
        graphicsProgress.stage = "PreparingEnvironment"
        if let observedTool = plan.snapshot.values["tool"], !observedTool.isEmpty {
            guard [GuestService.protonFX, GuestService.protonJE, GuestService.protonJEThin, ProtonJERelease.version].contains(observedTool) else {
                throw ErrorState("COMPATIBILITY_CHECK_FAILED", details: ["reason": .string("unmanaged_tool")])
            }
        }
        let boot = plan.snapshot.boot
        try credentials.observeGuest(boot)
        input["credential_guest_boot"] = .string(boot)
        environmentWorkflow.evidence["ssh_connected"] = .bool(true)
        environmentWorkflow.evidence["guest_ready"] = .bool(true)
        environmentWorkflow.completedSteps = 2
        let repairableFXReasons: Set<String> = [
            "FEX_MISSING", "FEX_NOT_EXECUTABLE", "FEX_ARCHITECTURE",
            "FEX_INTEGRATION_MISSING", "FEX_CHANGED", "FEX_INTEGRITY_FAILED",
            "FEX_RUNTIME_FAILED", "FEX_DEPENDENCY_FAILED", "FEX_LOCAL_RUNTIME_MISSING",
            "FEX_KNOWN_LAUNCH_INCOMPATIBILITY", "FEX_PROTON_INTEGRATED_UNVERIFIED",
            "STEAM_RUNTIME_INCOMPATIBLE"
        ]
        if let repair = plan.operations.first(where: { $0.component == "fex" })?.blocked,
           repairableFXReasons.contains(repair) {
            diagnosticPlan = plan
            (raw, plan) = try await repairFXRuntime(taskID: taskID, input: input, target: connection.scope)
        }
        diagnosticPlan = plan
        for component in ["fex", "proton", "steam", "game"] {
            if let operation = plan.operations.first(where: { $0.component == component }) {
                workflowLog(taskID, "\(component == "fex" ? "FX runtime" : component): \(operation.detectionPassed ? "verified" : "unverified")")
            }
        }
        environmentWorkflow.completedSteps = 3
        if let blocked = plan.operations.first(where: { $0.component == "fex" && $0.blocked != nil }) {
            throw ErrorState(blocked.blocked ?? "FEX_RUNTIME_FAILED")
        }
        environmentWorkflow.evidence["steam_running"] = .bool(plan.snapshot.steamRunning)
        workflowPhase(.deploying)
        let fresh: DeploymentPlan
        let executable = plan.executable
        let protonRepair = executable.contains { $0.component == "proton" }
        if let proton = plan.operations.first(where: { $0.component == "proton" }),
           protonRepair || proton.blocked != nil {
            for key in ["reason", "path", "expected", "actual"] {
                environmentWorkflow.evidence["proton_" + key] = plan.snapshot.facts["proton_" + key].map(JSONValue.string)
            }
            environmentWorkflow.evidence["proton_repair"] = .string(protonRepair ? "attempted" : "not_eligible")
        }
        if let blocked = plan.operations.first(where: { $0.component == "proton" && $0.blocked != nil }) {
            throw ErrorState(blocked.blocked ?? "VERIFY_FAILED", details: ["component": .string(blocked.component)])
        }
        if !executable.isEmpty {
            fresh = try await deployComponents(taskID: taskID, input: &input, target: connection.scope,
                hostScope: hostScope, raw: raw ?? plan.encoded(), approved: executable)
        } else {
            fresh = plan
            if plan.firstUnverifiedSetupOperation == nil { recordCheckReuse("configuration_unchanged") }
        }
        environmentWorkflow.completedSteps = 4
        workflowPhase(.verifying)
        try Task.checkCancellation()
        diagnosticPlan = fresh
        if protonRepair {
            environmentWorkflow.evidence["proton_repair"] = .string(
                fresh.snapshot.facts["proton_manifest"] == "verified" ? "verified" : "verification_failed")
        }
        if let failure = fresh.verificationFailure(launchGame: launchGame, explicitCheck: explicitCheck,
                                                    mode: mode, enteringGraphics: graphicsSwitching || launchGame) { throw failure }
        let verifiedTarget = hostScope + (input["credential_host_identity"]?.text ?? connection.identity)
        retainReadyPlan(fresh, scope: verifiedTarget)
        environmentWorkflow.completedSteps = 5
        return fresh
    }

    private func repairFXRuntime(taskID: UUID, input: [String: JSONValue], target: String) async throws -> (JSONValue, DeploymentPlan) {
        workflowPhase(.deploying)
        workflowLog(taskID, "FX runtime: automatic repair started")
        environmentWorkflow.evidence["fx_runtime_repair_attempted"] = .bool(true)
        environmentWorkflow.evidence["fx_runtime_resource_source"] = .string("bundle-first")
        let repaired = try await core.request("first_run_fex_repair", timeout: 6500, params: input,
            onEvent: deploymentEvents(taskID, input: input, target: target, trackStage: false))
        environmentWorkflow.evidence["fx_runtime_repair_attempted"] = repaired.result["repair_attempted"] ?? .bool(true)
        environmentWorkflow.evidence["fx_runtime_resource_source"] = repaired.result["repair_source"] ?? .string("unknown")
        environmentWorkflow.evidence["fx_runtime_verification"] = repaired.result["verification"] ?? .null
        workflowLog(taskID, "FX runtime: automatic repair verified")
        if let next = repaired.result["next_plan"] {
            checkFXEnvironmentChanged = repaired.result["repair_attempted"]?.boolean == true
            mergeReviewEvidence(repaired.result)
            return (next, try DeploymentPlan.decode(next))
        }
        workflowPhase(.detecting)
        let detected = try await core.request("first_run_detect", timeout: 240, params: input, onEvent: workflowMeasurements(taskID))
        guard let refreshed = detected.result["plan"] else { throw ErrorState("PROTOCOL_ERROR") }
        checkFXEnvironmentChanged = checkFXEnvironmentChanged || repaired.result["repair_attempted"]?.boolean == true
        environmentWorkflow.evidence.merge(detected.result.filter { $0.key.hasPrefix("guest_mutation_") }) { _, value in value }
        return (refreshed, try DeploymentPlan.decode(refreshed))
    }

    private func deployComponents(taskID: UUID, input: inout [String: JSONValue], target: String,
                                  hostScope: String, raw: JSONValue, approved: [DeploymentOperation]) async throws -> DeploymentPlan {
        recentReadyPlan = nil
        input["deployment_plan"] = raw
        input["approved_steps"] = .array(approved.map { .string($0.id) })
        input["restart_vm_approved"] = .bool(true)
        let deployed = try await core.request("first_run_deploy", timeout: 1500, params: input,
            onEvent: deploymentEvents(taskID, input: input, target: target, trackStage: true))
        mergeReviewEvidence(deployed.result)
        guard let receipt = deployed.result["receipt"] else { throw ErrorState("PROTOCOL_ERROR") }
        let record = try JSONDecoder().decode(DeploymentReceipt.self, from: JSONEncoder().encode(receipt))
        if checkingFXEnvironment { environmentWorkflow.evidence["repair_receipt"] = .string(record.id.uuidString) }
        checkFXEnvironmentChanged = checkFXEnvironmentChanged || !record.applied.isEmpty
        guard [.Completed, .NeedsConfiguration].contains(record.state) else {
            let restored = record.restored == true && record.applied.isEmpty && record.pending == nil
            throw ErrorState(record.failure ?? "DEPLOYMENT_FAILED", details: [
                "receipt": .string(record.id.uuidString), "recovery": .string(restored ? "restored" : "unverified")])
        }
        if let transition = deployed.result["reboot_transition"]?.object,
           let old = transition["from"]?.text, let new = transition["to"]?.text,
           let identity = transition["host_identity"]?.text {
            let rebound = hostScope + identity
            try credentials.acceptExpectedReboot(from: old, to: new, target: target, reboundTarget: rebound)
            input["credential_host_identity"] = .string(identity)
            input["credential_guest_boot"] = .string(new)
        }
        if let next = deployed.result["next_plan"] {
            let plan = try DeploymentPlan.decode(next)
            recordCheckReuse("deployment_postcheck")
            return plan
        } else {
            let verified = try await core.request("first_run_detect", timeout: 240, params: input, onEvent: workflowMeasurements(taskID))
            guard let next = verified.result["plan"] else { throw ErrorState("PROTOCOL_ERROR") }
            environmentWorkflow.evidence.merge(verified.result.filter { $0.key.hasPrefix("guest_mutation_") }) { _, value in value }
            return try DeploymentPlan.decode(next)
        }
    }

    private func completeGraphicsLaunch(_ reply: CoreReply) throws {
        dxmtProcess = reply.result["renderer"]?.text == "dxmt_confirmed" ? reply.result["renderer_process"]?.text : nil
        if let process = dxmtProcess {
            frameRateAttempt?.attempt.observeDisplay(reply.result, process: process)
        }
        launchSession.complete(reply.result, at: reply.observedAt)
        try recordDetectedLaunch(reply)
    }

    private func recordDetectedLaunch(_ reply: CoreReply) throws {
        recordLaunch()
        guard reply.result["game_process_detected"]?.boolean == true else { throw ErrorState("GAME_LAUNCH_FAILED") }
    }

    private func requestLaunchRebindingBeforeDispatch(_ method: String, timeout: TimeInterval,
        params: [String: JSONValue], launch: [String: JSONValue], previous: CredentialInput,
        onEvent: (@Sendable ([String: JSONValue]) -> Void)? = nil) async throws -> (CoreReply, [String: JSONValue], CredentialInput?) {
        var recovery = CredentialPreDispatchRecovery()
        var used = params
        var binding = previous
        var changed = false
        while true {
            try Task.checkCancellation()
            do {
                let reply = try await core.request(method, timeout: timeout, params: used, onEvent: onEvent)
                return (reply, used, changed ? binding : nil)
            } catch let failure as ErrorState {
                guard params["approved_environment_generation"] == nil,
                      let action = recovery.next(method: method, failure: failure) else { throw failure }
                if environmentWorkflow.active { graphicsProgress.stage = "RecoveringConnection" }
                do {
                    switch action {
                    case .rebindEndpoint, .rebindBoot:
                        (binding, used) = try await rebindCredentialEndpoint(used, launch: launch, previous: binding,
                            bootChanged: action == .rebindBoot)
                    case .refreshRejectedPassword:
                        (binding, used) = try await refreshAutomaticCredential(.ssh, failure: failure, launch: launch,
                                                                              previous: binding, params: used)
                    }
                } catch let preparation as ErrorState {
                    throw CredentialPreDispatchRecovery.preparationFailure(preparation)
                }
                changed = true
            }
        }
    }

    @Published private(set) var credentialConnectionStatus = "idle" {
        didSet {
            if oldValue == "connected", credentialConnectionStatus != "connected",
               !checkingFXEnvironment, review.proposal != nil { review.clear() }
        }
    }
    @Published private(set) var credentialConnectionError: ErrorState?
    @Published private(set) var credentialDisk: String?
    private var observedActionDisk: (fx: String, disk: String, stamp: String)?
    private func rememberObservedActionDisk(_ binding: [String: JSONValue], root: String) {
        guard let disk = binding["disk"]?.text, let stamp = binding["disk_stamp"]?.text else {
            observedActionDisk = nil
            return
        }
        observedActionDisk = (root, disk, stamp)
    }
    @Published private(set) var selectedFXRunning: Bool? {
        didSet {
            if selectedFXRunning != true, oldValue == true, !checkingFXEnvironment { review.clear() }
            refreshGameplaySideEffects()
        }
    }
    var gameRunningForUpdate: Bool? { gameRuntime.gameRunning }

    var updateReminderBlocked: Bool {
        if tasks.busy || environmentWorkflow.active { return true }
        if fxSelection.selected == nil || selectedFXRunning == false { return false }
        return gameRunningForUpdate != false
    }
    @Published private(set) var fxCredentialState: String?
    @Published private(set) var credentialSudoStatus = "idle"
    var credentialConnectionStatusKey: String {
        switch credentialConnectionStatus {
        case "waiting": return "ui.credentials.status.waiting"
        case "connecting": return "ui.credentials.status.connecting"
        case "connected": return "ui.credentials.status.connected"
        case "failed": return "ui.credentials.status.failed"
        default: return "ui.credentials.status.idle"
        }
    }

    var credentialSudoStatusKey: String {
        switch credentialSudoStatus {
        case "connected": return "ui.credentials.sudo.authorized"
        case "connecting": return "ui.281"
        case "failed": return "ui.credentials.status.failed"
        default: return "ui.208"
        }
    }
    private var guestNetworkKey: String?
    private var guestConnectionKey: String?
    private var guestNetworkTask: Task<Void, Never>?
    private var guestNetworkParameters: [String: JSONValue]?
    private var guestProbeID: UUID?
    private var lastGuestProbe: ContinuousClock.Instant?
    private var guestRefreshPending = false

    private func refreshGuestNetwork(launch: [String: JSONValue], binding: [String: JSONValue]) {
        guard !gameMaintenancePaused, binding["game_running"]?.boolean != true else { return }
        let running = binding["fx_running"]?.boolean == true
        guard running, let identity = binding["identity"]?.text,
              let master = binding["ssh_master"]?.integer, let boot = credentials.guestBoot,
              lastConnectionKey == identity, connectedMaster == master else {
            if guestConnectionKey != nil { clearNetworkState() }
            hostNetwork.recordGuest(running ? .unverified : nil)
            return
        }
        let key = identity + "|" + String(master) + "|" + boot
        if guestConnectionKey != key {
            clearNetworkState()
            guestConnectionKey = key
            hostNetwork.recordGuest(.unverified)
        }
        var params = launch
        params["credential_host_identity"] = .string(identity)
        params["credential_revision"] = binding["revision"]
        params["credential_guest_boot"] = .string(boot)
        guestNetworkParameters = params
        probeGuestNetwork()
    }

    private func probeGuestNetwork() {
        guard !gameMaintenancePaused, let key = guestConnectionKey, var params = guestNetworkParameters,
              guestProbeID == nil, !networkApplyingIPv6, !tasks.busy else { return }
        let probeKey = key
        let now = ContinuousClock.now
        let age = lastGuestProbe.map { $0.duration(to: now) }
        let requested = guestRefreshPending
        guard (requested && age.map({ $0 >= .seconds(10) }) != false) ||
              guestNetworkKey != probeKey && networkIPv6.isEmpty else { return }
        let id = UUID()
        let previous = guestNetworkTask
        guestProbeID = id
        guestNetworkKey = probeKey
        lastGuestProbe = now
        guestRefreshPending = false
        let readIPv6 = networkIPv6.isEmpty || requested
        params["observe_ipv6"] = .bool(readIPv6)
        guestNetworkTask = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled, !self.gameMaintenancePaused, self.guestProbeID == id else { return }
            defer { if self.guestProbeID == id { self.guestProbeID = nil } }
            let result = try? await self.core.observeDashboardGuest(params).result
            guard !Task.isCancelled, self.guestConnectionKey == key else { return }
            self.guestNetworkConnected = result?["vm"]?.boolean == true
            if readIPv6 { self.networkIPv6 = result?["ipv6"]?.object ?? [:] }

        }
    }

    func refreshDashboardNetwork() {
        hostNetwork.refreshNow(inspectNAT: true)
    }

    var canChangeDashboardIPv6: Bool {
        !gameMaintenancePaused && guestNetworkConnected && credentialSudoStatus == "connected" &&
            networkIPv6["can_modify"]?.boolean == true && !networkApplyingIPv6 && !tasks.busy
    }

    func setDashboardIPv6(_ enabled: Bool) {
        guard canChangeDashboardIPv6, let key = guestConnectionKey, var params = guestNetworkParameters,
              let status = networkIPv6["status"]?.text else { return }
        InterfaceSound.shared.playToggle(enabled)
        let previous = guestNetworkTask
        previous?.cancel()
        guestProbeID = nil
        networkApplyingIPv6 = true
        networkError = nil
        params["ipv6_enabled"] = .bool(enabled)
        params["expected_ipv6_status"] = .string(status)
        params["confirmed"] = .bool(true)
        if credentials.reusable(.sudo) {
            params["sudo_password"] = .string(credentials.password)
        }
        tasks.start { [weak self] in
            await previous?.value
            guard let self, self.guestConnectionKey == key else { return }
            defer {
                self.networkApplyingIPv6 = false
                self.guestRefreshPending = true
            }
            do {
                let reply = try await self.core.request("set_steamos_ipv6", timeout: 70, params: params)
                guard self.guestConnectionKey == key else { return }
                self.networkIPv6 = reply.result
                self.appendLog(.success, "SteamOS IPv6 verified: " + (reply.result["status"]?.text ?? "unknown"))
            } catch {
                guard self.guestConnectionKey == key else { return }
                let failure = error as? ErrorState ?? ErrorState("IPV6_APPLY_FAILED")
                let safe = self.credentials.redactor.diagnostic(failure.details)
                self.networkError = ErrorState(failure.code, details: safe)
                let observed = GuestIPv6Snapshot(boot: params["credential_guest_boot"]?.text ?? "",
                                                values: safe["actual_values"]?.object.compactMapValues(\.text) ?? [:])
                self.networkIPv6 = ["status": .string(observed.status), "can_modify": .bool(observed.valid)]
                if failure.code == "SUDO_AUTH_FAILED" {
                    self.credentials.reject(.sudo)
                    self.credentialSudoStatus = "failed"
                }
                self.appendLog(.error, "SteamOS IPv6: " + failure.code)
            }
        }
    }

    private func cancelGuestProbe() {
        // Keep the task handle so a successor waits for any in-flight read.
        guestNetworkTask?.cancel()
        guestProbeID = nil
        guestRefreshPending = false
    }

    func clearNetworkState() {
        cancelGuestProbe()
        guestNetworkParameters = nil
        guestNetworkKey = nil
        guestConnectionKey = nil
        lastGuestProbe = nil
        guestNetworkConnected = false
        networkIPv6 = [:]
        networkError = nil
        networkApplyingIPv6 = false
        hostNetwork.recordGuest(nil)
    }

    private var connectionMonitor: Task<Void, Never>?
    private var lastConnectionKey: String?
    private var connectedMaster: Int?
    private var lastLoggedConnectionFailure: String?

    private struct CredentialInput {
        let parameters: [String: JSONValue]
        let binding: [String: JSONValue]
        let scope: String
        let revision: String
        let identity: String

        func replaceCredentials(in input: inout [String: JSONValue]) {
            for key in ["password", "passphrase", "sudo_password", "credential_guest_boot"] {
                input.removeValue(forKey: key)
            }
            input.merge(parameters) { _, value in value }
        }
    }

    private func credentialInput(_ launch: [String: JSONValue], knownBinding: [String: JSONValue]? = nil,
                                 background: Bool = false, resolvePassword: Bool = true,
                                 permitLaunchEndpointRebind: Bool = true, forceOfficialRefresh: Bool = false) async throws -> CredentialInput {
        var binding: [String: JSONValue]
        if let knownBinding { binding = knownBinding }
        else { binding = try await core.request("credential_target", timeout: 45, params: launch, background: background).result }
        try Task.checkCancellation()
        guard let root = launch["runtime_root"]?.text, root == runtimeRoot,
              let revision = binding["revision"]?.text, var identity = binding["identity"]?.text else {
            throw ErrorState("CREDENTIAL_SCOPE_CHANGED")
        }
        var scope = root + "|" + revision + "|" + identity
        if let existing = credentials.scope, existing != scope {
            // A process, disk or endpoint change invalidates the owned master and observations.
            if credentials.matchesImage(binding["persistence_identity"]?.text) {
                recentReadyPlan = nil
                SSHTransport.closeOwnedMasters()
            } else {
                clearSessionCredentials()
                fxCredentialState = nil
            }
        }
        credentialDisk = binding["disk"]?.text
        rememberObservedActionDisk(binding, root: root)
        if observedEnvironmentImage != binding["ssh_image_identity"]?.text {
            observedEnvironmentImage = binding["ssh_image_identity"]?.text
        }
        var selection = fxSelection
        if selection.observeEnvironmentImage(for: root, binding: binding) { fxSelection = selection }
        await credentials.prepare(for: scope, savedTarget: binding["persistence_identity"]?.text,
                                  legacyTarget: binding["legacy_persistence_identity"]?.text, restoreManual: false)
        if let boot = binding["guest_boot"]?.text { try credentials.observeGuest(boot) }
        if resolvePassword { credentials.loadManualIfNeeded() }
        if resolvePassword, binding["disk_guid"]?.text != nil,
           forceOfficialRefresh || credentials.shouldFetchOfficial(for: scope) {
            var query = launch
            query["credential_host_identity"] = .string(identity)
            let result: [String: JSONValue]
            do {
                result = try await core.request("fx_credential_secret", timeout: 20, params: query, background: background).result
            } catch let failure as ErrorState where failure.code == "CREDENTIAL_SCOPE_CHANGED" &&
                    permitLaunchEndpointRebind &&
                    (forceOfficialRefresh ? failure.details["reason"]?.text == "credential_provider_binding_changed_before_read"
                                          : launch["await_launch_ssh"]?.boolean == true) {
                let fresh = try await core.request("credential_target", timeout: 45, params: launch, background: background).result
                try Task.checkCancellation()
                guard runtimeRoot == root, credentials.scope == scope,
                      CredentialEndpointRebind.permits(binding, fresh, expectedBoot: binding["guest_boot"]?.text) else { throw failure }
                return try await credentialInput(launch, knownBinding: fresh, background: background,
                                                 permitLaunchEndpointRebind: false, forceOfficialRefresh: forceOfficialRefresh)
            } catch let failure as ErrorState where !["BUSY", "CANCELLED", "CREDENTIAL_SCOPE_CHANGED"].contains(failure.code) {
                result = [:]
            }
            try Task.checkCancellation()
            guard runtimeRoot == root, credentials.scope == scope else { throw ErrorState("CREDENTIAL_SCOPE_CHANGED") }
            fxCredentialState = result["state"]?.text ?? "unavailable"
            if let password = result["password"]?.text, let username = result["username"]?.text {
                if username != binding["ssh_user"]?.text {
                    guard !forceOfficialRefresh else { throw ErrorState("CREDENTIAL_SCOPE_CHANGED") }
                    let updated = try await core.request("credential_target", timeout: 45, params: launch, background: background).result
                    try Task.checkCancellation()
                    guard runtimeRoot == root, credentials.scope == scope, updated["revision"]?.text == revision,
                          updated["disk_file_identity"] == binding["disk_file_identity"],
                          updated["official_account_key"] == binding["official_account_key"], updated["ssh_user"]?.text == username,
                          let rebound = updated["identity"]?.text else { throw ErrorState("CREDENTIAL_SCOPE_CHANGED") }
                    identity = rebound
                    scope = root + "|" + revision + "|" + identity
                    binding = updated
                    await credentials.prepare(for: scope, savedTarget: binding["persistence_identity"]?.text,
                                              legacyTarget: nil, restoreManual: false)
                    if let boot = binding["guest_boot"]?.text { try credentials.observeGuest(boot) }
                    _ = credentials.shouldFetchOfficial(for: scope) // Register only this verified account scope.
                }
                if credentials.password.isEmpty { _ = credentials.useOfficial(password, for: scope) }
            }
        }
        if resolvePassword {
            if credentials.mode == .automatic && binding["disk_guid"] == nil { fxCredentialState = "unavailable" }
            credentials.loadManualIfNeeded()
        }
        var params = try credentials.parameters(for: scope)
        if binding["guest_boot"] == nil && credentials.hasPersistenceTarget { params.removeValue(forKey: "credential_guest_boot") }
        params["credential_revision"] = .string(revision)
        params["credential_host_identity"] = .string(identity)
        return CredentialInput(parameters: params, binding: binding, scope: scope, revision: revision, identity: identity)
    }

    // Only after an explicit authentication rejection, never a timeout, a
    // different image, or an operation that may already have dispatched.
    private func refreshAutomaticCredential(_ kind: CredentialKind, failure: ErrorState,
                                            launch: [String: JSONValue], previous: CredentialInput,
                                            params: [String: JSONValue]) async throws -> (CredentialInput, [String: JSONValue]) {
        guard credentials.beginOfficialRefresh(afterRejectionOf: kind, for: previous.scope) else { throw failure }
        let replacement = try await credentialInput(launch, knownBinding: previous.binding, forceOfficialRefresh: true)
        guard previous.binding["persistence_identity"] == replacement.binding["persistence_identity"],
              credentials.source == .official, replacement.parameters["password"]?.text?.isEmpty == false else { throw failure }
        var input = params.filter { !["password", "sudo_password", "passphrase"].contains($0.key) }
        input.merge(replacement.parameters) { _, value in value }
        input["fresh_ssh"] = .bool(true)
        return (replacement, input)
    }

    /// Reissue the same parameters only when the detached Core worker declined
    /// before dispatch. Host listener/VM ownership and authentication are still
    /// checked afresh by Core before transmitting any credential.
    private func rebindCredentialEndpoint(_ input: [String: JSONValue], launch: [String: JSONValue],
                                          previous: CredentialInput, background: Bool = false, bootChanged: Bool = false) async throws
        -> (CredentialInput, [String: JSONValue]) {
        var query = launch
        let boot = input["credential_guest_boot"]?.text
        if bootChanged { query["await_launch_ssh"] = .bool(true) }
        else if boot == nil { query["observe_only"] = .bool(true) }
        else { query.removeValue(forKey: "await_launch_ssh") } // A bound boot needs a fresh Guest proof.
        let fresh = try await core.request("credential_target", timeout: 45, params: query, background: background).result
        try Task.checkCancellation()
        guard launch["runtime_root"]?.text == runtimeRoot, launch["fx_path"]?.text == fxSelection.selectedPath,
              credentials.scope == previous.scope,
              CredentialEndpointRebind.permits(previous.binding, fresh, expectedBoot: boot, bootChanged: bootChanged) else {
            throw ErrorState("CREDENTIAL_SCOPE_CHANGED")
        }
        if bootChanged {
            credentials.invalidateLiveAuthorization()
            recentReadyPlan = nil
            SSHTransport.closeOwnedMasters()
        }
        let rebound = try await credentialInput(launch, knownBinding: fresh, background: background, resolvePassword: false)
        var parameters = input
        if bootChanged {
            parameters["credential_guest_boot"] = rebound.parameters["credential_guest_boot"]
            parameters["fresh_ssh"] = .bool(true)
        }
        parameters["credential_revision"] = .string(rebound.revision)
        parameters["credential_host_identity"] = .string(rebound.identity)
        return (rebound, parameters)
    }

    private func stopFXConnectionObservation() {
        frameRateRead?.cancel()
        frameRateRead = nil
        frameRateAttempt = nil
        startupGameObservationTask?.cancel()
        startupGameObservationTask = nil
        startupGameObservation = nil
        connectionMonitor?.cancel()
        connectionMonitor = nil
        credentialConnectionStatus = "idle"
        credentialConnectionError = nil
        credentialDisk = nil
        observedActionDisk = nil
        observedEnvironmentImage = nil
        selectedFXRunning = nil
        graphicsRecoveryRequired = false
        graphicsError = nil
        graphicsTarget = nil
        resetGraphicsObservation()
        clearNetworkState()
        gameRuntime = .unobserved
        liveGameBinding = nil
        // Resetting the connection during termination must not restart the updater.
        if !endingSession { updates.setGameplayActive(false) }
        fxCredentialState = nil
        credentialSudoStatus = "idle"
        connectedMaster = nil
        lastConnectionKey = nil
        lastLoggedConnectionFailure = nil
    }

    private func observeFXConnection(initialDelay: Duration = .zero) {
        guard !NativeLocalization.isolatedUXSmoke, !NativeLocalization.artworkPreviewRequested,
              !endingSession, connectionMonitor == nil, fxSelection.selected != nil else { return }
        let root = runtimeRoot
        connectionMonitor = Task { [weak self] in
            if initialDelay > .zero {
                do { try await Task.sleep(for: initialDelay) } catch { return }
            }
            while !Task.isCancelled, self?.runtimeRoot == root, self?.endingSession == false {
                if let tasks = self?.tasks, tasks.busy {
                    // The existing foreground owner signals completion. Don't
                    // wake every two seconds while deployment is in progress.
                    await tasks.waitUntilIdle()
                    continue
                }
                await self?.updateFXConnection()
                guard !Task.isCancelled, let delay = self?.connectionObservationDelay else { return }
                do { try await Task.sleep(for: delay) } catch { return }
            }
        }
    }

    private var connectionObservationDelay: Duration {
        tasks.busy ? .seconds(2) : gameRuntime.observationDelay(waitingForConnection: credentialConnectionStatus == "waiting")
    }

    /// Consume one completed observation. No credential lookup, authentication
    /// or environment repair is permitted by a passive refresh.
    private func applyConnectionObservation(_ binding: [String: JSONValue], root: String,
                                            launch: [String: JSONValue]) -> Bool {
        // Avoid republishing the same display path on each poll. Its physical
        // stamp can still change, so update the operation identity every time.
        let observedDisk = binding["disk"]?.text
        if credentialDisk != observedDisk { credentialDisk = observedDisk }
        rememberObservedActionDisk(binding, root: root)
        let running = binding["fx_running"]?.boolean == true
        if selectedFXRunning != running { selectedFXRunning = running }
        if !running {
            if observedEnvironmentImage != nil { observedEnvironmentImage = nil }
            var updated = fxSelection
            if updated.invalidateObservedEnvironmentImage(for: root) { fxSelection = updated }
        }
        liveGameBinding = running && binding["ssh_master"] != nil && binding["observed_endpoint"] != nil
            ? binding : nil
        let currentGame = running ? binding["game_running"]?.boolean : false
        let processes = binding["game_renderer_processes"]?.array
        if let process = dxmtProcess, currentGame == false || processes?.contains(.string(process)) == false {
            resetGraphicsObservation()
        }
        if let process = binding["compatible_dxmt_process"]?.text {
            if dxmtProcess != process { dxmtProcess = process }
        }
        let previousDX12 = dashboardDX12Process.flatMap { processes?.contains(.string($0)) == true ? $0 : nil }
        let observedDX12 = currentGame == true ? binding["dashboard_dx12_process"]?.text ?? previousDX12 : nil
        if dashboardDX12Process != observedDX12 { dashboardDX12Process = observedDX12 }
        let backend = binding["guest_graphics_backend"]?.text
        let mismatch = graphicsChoice == .dx11
            && currentGame == true && backend == "vulkan"
        if dxmtBackendMismatch != mismatch { dxmtBackendMismatch = mismatch }
        observeFrameRateScope(binding, game: currentGame, hostRunning: running)
        observeGame(running: currentGame, hostRunning: running)
        if !gameMaintenancePaused {
            if currentGame == false { refreshGuestNetwork(launch: launch, binding: binding) }
        }
        return running
    }

    private func updateFXConnection(explicit: Bool = false, candidate: String = "", keyPassphrase: String = "") async {
        let root = runtimeRoot
        let launch = fxSelection.launchParameters(runtimeRoot: root)
        let background = !explicit
        var key: String?
        var sshConnected = false
        var checkedManualPassword = false
        do {
            var query = launch
            query["observe_only"] = .bool(true)
            query["observe_game"] = .bool(true)
            query["observe_dxmt"] = .bool(graphicsChoice == .dx11)
            query["observe_game_boot"] = .bool(frameRateAttempt != nil)
            let inspectRenderer = selection == .dashboard || frameRateAttempt != nil
            query["observe_dashboard_renderer"] = .bool(inspectRenderer && dxmtProcess == nil && dashboardDX12Process == nil)
            query["track_dashboard_renderer"] = .bool(inspectRenderer && dashboardDX12Process != nil)
            query["observe_compatible_renderer"] = .bool(inspectRenderer && dxmtProcess == nil)
            let binding: [String: JSONValue]
            if !explicit, let liveGameBinding,
               let observation = try await core.observeLiveGame(query, binding: liveGameBinding) {
                binding = observation
            } else {
                try Task.checkCancellation()
                binding = try await core.request("credential_target", timeout: 30, params: query, background: background).result
            }
            try Task.checkCancellation()
            guard !endingSession, root == runtimeRoot else { return }
            let running = applyConnectionObservation(binding, root: root, launch: launch)
            guard explicit else { return } // Never resolve credentials or authenticate from a passive Host refresh.
            let master = binding["ssh_master"]?.integer
            key = binding["identity"]?.text
            if master == nil { connectedMaster = nil }
            if key != lastConnectionKey || master != connectedMaster {
                credentials.invalidateLiveAuthorization()
                credentialSudoStatus = "idle"
            }
            if !running {
                connectedMaster = nil; lastConnectionKey = nil
                credentialConnectionStatus = "waiting"
                credentialConnectionError = nil
                return
            }
            if binding["ssh_configured"]?.boolean == false {
                fxCredentialState = "disabled"
                credentialConnectionStatus = "failed"
                credentialConnectionError = ErrorState("FX_SSH_DISABLED")
                return
            }
            guard binding["disk"]?.text != nil else {
                credentialConnectionStatus = "waiting"
                return
            }
            credentialConnectionStatus = "connecting"
            credentialConnectionError = nil
            var connection = try await credentialInput(launch, knownBinding: binding, background: background,
                                                       resolvePassword: candidate.isEmpty)
            key = connection.identity
            var input = launch.merging(connection.parameters) { _, new in new }
            input["confirmed"] = .bool(true)
            if !candidate.isEmpty {
                input["password"] = .string(candidate)
                input["sudo_password"] = .string(candidate)
                input["fresh_ssh"] = .bool(true)
            }
            if !keyPassphrase.isEmpty {
                input["passphrase"] = .string(keyPassphrase)
                input["fresh_ssh"] = .bool(true)
            }
            checkedManualPassword = candidate.isEmpty && credentials.source == .manual
            let ssh: CoreReply
            do {
                ssh = try await core.request("test_ssh", timeout: 45, params: input, background: background)
            } catch let failure as ErrorState where failure.code == "CREDENTIAL_SCOPE_CHANGED" &&
                    failure.details["reason"]?.text == CredentialEndpointRebind.preDispatchReason {
                (connection, input) = try await rebindCredentialEndpoint(input, launch: launch, previous: connection, background: background)
                key = connection.identity
                ssh = try await core.request("test_ssh", timeout: 45, params: input, background: background)
            } catch let error as ErrorState where error.code == "SSH_AUTH_FAILED" && candidate.isEmpty &&
                    error.details["password_challenged"]?.boolean == true {
                (connection, input) = try await refreshAutomaticCredential(.ssh, failure: error, launch: launch,
                                                                          previous: connection, params: input)
                key = connection.identity
                checkedManualPassword = false
                ssh = try await core.request("test_ssh", timeout: 45, params: input, background: background)
            }
            try Task.checkCancellation()
            guard let boot = ssh.result["guest_boot"]?.text else { throw ErrorState("PROTOCOL_ERROR") }
            try credentials.observeGuest(boot)
            if !keyPassphrase.isEmpty { credentials.passphrase = keyPassphrase }
            sshConnected = true
            if ssh.result["ssh_password_verified"]?.boolean == true, let secret = input["password"]?.text {
                if candidate.isEmpty { await credentials.authenticated(.ssh, value: secret, target: connection.scope) }
                else { await credentials.acceptSharedPassword(secret, target: connection.scope) }
            }
            guard !Task.isCancelled, !endingSession, root == runtimeRoot else { return }
            credentialIssue = nil
            credentialConnectionStatus = "connected"
            lastLoggedConnectionFailure = nil
            let current = try await core.request("credential_target", timeout: 30, params: query, background: background).result
            try Task.checkCancellation()
            guard root == runtimeRoot, current["identity"]?.text == key else { return }
            liveGameBinding = current["ssh_master"] == nil ? nil : current
            if current["game_running"]?.boolean == true { observeGame(running: true, hostRunning: true) }
            if current["game_running"]?.boolean != false || gameMaintenancePaused {
                lastConnectionKey = key
                connectedMaster = current["ssh_master"]?.integer
                return
            }
            input["credential_guest_boot"] = .string(boot)
            credentialSudoStatus = "connecting"
            let sudo: CoreReply
            do {
                sudo = try await core.request("test_guest_sudo", timeout: 45, params: input, background: background)
            } catch let error as ErrorState where error.code == "SUDO_AUTH_FAILED" && candidate.isEmpty {
                (connection, input) = try await refreshAutomaticCredential(.sudo, failure: error, launch: launch,
                                                                          previous: connection, params: input)
                let reauth = try await core.request("test_ssh", timeout: 45, params: input, background: background)
                guard reauth.result["guest_boot"]?.text == boot,
                      reauth.result["ssh_password_verified"]?.boolean == true else { throw error }
                input.removeValue(forKey: "fresh_ssh")
                sudo = try await core.request("test_guest_sudo", timeout: 45, params: input, background: background)
                if sudo.result["sudo_password_verified"]?.boolean == true, let secret = input["password"]?.text {
                    await credentials.authenticated(.ssh, value: secret, target: connection.scope)
                }
            }
            try Task.checkCancellation()
            if sudo.result["sudo_password_verified"]?.boolean == true, let secret = input["sudo_password"]?.text {
                if !candidate.isEmpty && credentials.password != secret { await credentials.acceptSharedPassword(secret, target: connection.scope) }
                await credentials.authenticated(.sudo, value: secret, target: connection.scope)
            }
            guard !Task.isCancelled, !endingSession, root == runtimeRoot else { return }
            credentialSudoStatus = "connected"
            lastConnectionKey = key
            connectedMaster = current["ssh_master"]?.integer
            refreshGuestNetwork(launch: launch, binding: current)
        } catch {
            guard !Task.isCancelled, root == runtimeRoot else { return }
            let failure = error as? ErrorState ?? ErrorState("CORE_UNAVAILABLE")
            if ["BUSY", "CANCELLED"].contains(failure.code) { return }
            if !gameMaintenancePaused { resetGraphicsObservation() }
            let waitingForHost = !sshConnected && ["ssh_listener_not_ready", "network_not_ready", "selected_fx_not_running"]
                .contains(failure.details["reason"]?.text ?? "")
            if failure.code == "CREDENTIAL_SCOPE_CHANGED" || waitingForHost {
                if credentialConnectionStatus != "waiting" { credentialConnectionStatus = "waiting" }
                if explicit { credentialConnectionError = failure }
                return
            }
            if !sshConnected && failure.code == "SSH_AUTH_FAILED" && checkedManualPassword &&
                failure.details["password_challenged"]?.boolean == true {
                credentials.reject(.ssh)
            }
            if sshConnected {
                lastConnectionKey = key
                credentialSudoStatus = "failed"
                if failure.code == "SUDO_AUTH_FAILED" { credentials.reject(.sudo) }
            } else if credentialConnectionStatus != "failed" {
                credentialConnectionStatus = "failed"
            }
            if credentialConnectionError?.code != failure.code {
                credentialConnectionError = failure
                if lastLoggedConnectionFailure != failure.code {
                    lastLoggedConnectionFailure = failure.code
                    appendLog(["SSH_AUTH_FAILED", "SUDO_AUTH_FAILED"].contains(failure.code) ? .error : .warning, "FX connection: " + failure.code)
                }
            }
        }
    }

    func setCredentialMode(_ mode: CredentialMode) {
        guard credentials.mode != mode, !tasks.busy, !gameMaintenancePaused else { return }
        stopFXConnectionObservation()
        credentials.setMode(mode)
        if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(mode.rawValue, forKey: "SteamOSCredentialMode") }
        SSHTransport.closeOwnedMasters()
        observeFXConnection()
    }

    func reloadOfficialCredential() {
        guard canPrepareEnvironment, !tasks.busy, credentials.mode == .automatic else { return }
        stopFXConnectionObservation()
        clearSessionCredentials()
        connectCredential("", keyPassphrase: "")
    }

    func saveConnectionSettings(_ patch: [String: JSONValue], revision: String, password: String, passphrase: String) {
        guard canPrepareEnvironment, !tasks.busy, credentials.mode == .manual else { return }
        stopFXConnectionObservation()
        tasks.start { [weak self] in
            guard let self else { return }
            do {
                if !patch.isEmpty {
                    _ = try await self.core.request("save_configuration", params: [
                        "configuration": .object(["ssh": .object(patch), "ssh_configured": .bool(true)]),
                        "expected_revision": .string(revision), "confirmed": .bool(true)])
                    self.credentials.invalidateLiveAuthorization()
                    self.sshConfiguration = try await self.core.request("read_configuration").result
                }
                if self.fxSelection.selected != nil {
                    await self.updateFXConnection(explicit: true, candidate: password, keyPassphrase: passphrase)
                }
            } catch {
                self.credentialConnectionError = error as? ErrorState ?? ErrorState("CORE_UNAVAILABLE")
                self.credentialConnectionStatus = "failed"
            }
            self.observeFXConnection()
        }
    }

    func clearCurrentCredentials() {
        guard !gameMaintenancePaused, !tasks.busy else { return }
        stopFXConnectionObservation()
        tasks.start { [weak self] in
            guard let self else { return }
            do {
                let launch = self.fxSelection.launchParameters(runtimeRoot: self.runtimeRoot)
                _ = try await self.credentialInput(launch, resolvePassword: false)
                guard self.credentials.hasPersistenceTarget else { throw ErrorState("FX_IDENTITY_UNVERIFIED") }
                self.forgetSavedCredentials()
            } catch {
                self.credentialConnectionError = error as? ErrorState ?? ErrorState("CORE_UNAVAILABLE")
                self.credentialConnectionStatus = "failed"
            }
            self.observeFXConnection()
        }
    }

    func connectCredential(_ candidate: String, keyPassphrase: String) {
        guard !gameMaintenancePaused, !tasks.busy, fxSelection.selected != nil else { return }
        if candidate.isEmpty && keyPassphrase.isEmpty &&
            (credentialConnectionStatus == "connecting" || credentialSudoStatus == "connecting") { return }
        stopFXConnectionObservation()
        tasks.start { [weak self] in
            guard let self else { return }
            await self.updateFXConnection(explicit: true, candidate: candidate, keyPassphrase: keyPassphrase)
            self.observeFXConnection()
        }
    }

    private func recordLaunch() {
        if launchSession.processDetected {
            if environmentWorkflow.evidence["game_launch_command_succeeded"]?.boolean == true {
                frameRateAttempt?.lastSeen = Date()
            }
            observeGame(running: true, hostRunning: true)
        }
        let version = LauncherDistribution.version ?? "unknown"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
        var record = launchSession.diagnostic(appVersion: version + " (" + build + ")")
        if launchSession.taskID == environmentWorkflow.taskID {
            // A reused, identity-bound host is real evidence even when the
            // native launch variant did not emit a dedicated launch_context event.
            let host = environmentWorkflow.evidence
            if host["fx_host_running"]?.boolean == true,
               let path = host["fx_path"]?.text, path == fxSelection.selectedPath {
                if record["fx_path"]?.text == "unverified" { record["fx_path"] = .string(path) }
                if record["fx_version"]?.text == "unverified", let observed = host["fx_version"]?.text {
                    record["fx_version"] = .string(observed)
                }
            }
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        guard let bytes = try? encoder.encode(JSONValue.object(record)), let text = String(data: bytes, encoding: .utf8) else { return }
        var row: [String: JSONValue] = ["id": .string(UUID().uuidString),
            "at": .string(CoreClock.stamp(precise: true)), "source": .string("Native launch"),
            "level": .string(launchSession.failure == nil ? "INFO" : "ERROR"),
            "message": .string(credentials.redactor.text(text)),
            "operation": .string("launch_game")]
        if let id = launchSession.taskID { row["task_id"] = .string(id.uuidString) }
        logs.appendRuntime(row)
    }
    func firstRunDiagnosticReport() -> String {
        TaskDiagnosticRecord.report(diagnosticTask, launch: launchSession, language: languageCode,
                                    redactor: credentials.redactor)
    }
    func forgetSavedCredentials() { credentials.forgetSaved(); SSHTransport.closeOwnedMasters() }
    func clearSessionCredentials() {
        recentReadyPlan = nil
        credentials.clear()
        SSHTransport.closeOwnedMasters()
    }
    private var endingSession = false
    func endSession() {
        guard !endingSession else { return }
        endingSession = true
        InterfaceSound.shared.setGameMuted(true)
        // Stop passive polling. An explicit ON/OFF command owns its own
        // acknowledgement and the independent worker can outlive this window.
        operationGeneration = UUID()
        tasks.cancel()
        fxDiscoveryCompletion?.cancel()
        fxDiscovery?.cancel()
        fxDiscoveryCompletion = nil
        fxDiscovery = nil
        scanningFX = false
        hostMemory.stop()
        hostNetwork.stop()
        updates.stop()
        checkFXEnvironmentFeedback?.cancel()
        checkFXEnvironmentFeedback = nil
        stopFXConnectionObservation()
        SSHTransport.closeOwnedMasters(finishingApp: true)
        clearSessionCredentials()
    }
    func value(_ method: String, _ key: String) -> String { results[method]?[key]?.text ?? t("ui.366") }
    func rows(_ method: String, _ key: String) -> [[String: JSONValue]] { results[method]?[key]?.array.map(\.object) ?? [] }
    func refresh() {
        guard canPrepareEnvironment else { return }
        inspectedTarget = nil
        let initialLoad = !hasLoaded
        tasks.start { [weak self] in await self?.load(initial: initialLoad) }
    }
    private func load(initial: Bool) async {
        refreshing = true
        defer { refreshing = false }
        error = nil
        stale = !results.isEmpty
        var snapshot: [String: [String: JSONValue]] = [:]
        var snapshotTime: String?
        var failures: [String: String] = [:]
        var methods = ["get_launcher_version", "get_environment_status", "get_logs", "get_legacy_catalog"]
        if !initial { methods += ["handshake", "get_system_info"] }
        for method in methods {
            do {
                try Task.checkCancellation()
                let reply = try await core.request(method)
                try validate(method, result: reply.result)
                snapshot[method] = reply.result
                snapshotTime = reply.observedAt
                appendLog(.debug, "\(method): OK [\(reply.requestID)]")
            } catch is CancellationError {
                appendLog(.info, "load: CANCELLED")
                return
            } catch {
                let failure = error as? ErrorState ?? ErrorState("PROTOCOL_ERROR", method: method)
                failures[method] = failure.code
                appendLog(.error, "\(method): \(failure.code)")
            }
        }
        guard !endingSession else { return }
        if let scan = results["list_fx_versions"] { snapshot["list_fx_versions"] = scan }
        results = snapshot
        observedAt = snapshotTime
        fieldErrors = failures
        hasLoaded = true
        refreshMetalFXPreference()
        if fxSelection.selected == nil { updates.setGameplayActive(false) }
        if snapshot.isEmpty { self.error = ErrorState("CORE_UNAVAILABLE"); stale = true } else { stale = false }
    }
    private func validate(_ method: String, result: [String: JSONValue]) throws {
        let valid: Bool
        switch method {
        case "get_launcher_version": valid = result["version"]?.text != nil
        case "get_system_info": valid = ["os", "os_version", "arch", "native_runtime"].allSatisfy { result[$0]?.text != nil }
        case "get_environment_status": valid = result["status"]?.text == "unverified" && result["checks"] != nil
        case "get_dependencies": valid = result["items"] != nil
        case "list_fx_versions": valid = result["candidates"] != nil && result["scan_incomplete"]?.boolean != nil
        case "get_logs": valid = result["entries"] != nil && ["native_core_session", "bridge_process_session"].contains(result["source"]?.text ?? "")
        default: valid = true
        }
        if !valid { throw ErrorState("PROTOCOL_ERROR", method: method) }
    }
    private func appendLog(_ severity: SessionLogSeverity, _ line: String, source: String = "App") {
        logs.append(AppSessionLog(at: CoreClock.stamp(precise: true), source: source,
                                         message: credentials.redactor.text(line), severity: severity))
    }
}

private extension AppState {
    func mergeReviewEvidence(_ result: [String: JSONValue]) {
        environmentWorkflow.evidence.merge(result.filter {
            $0.key.hasPrefix("guest_mutation_") || $0.key == "graphics_review" || $0.key == "graphics_review_reused"
        }) { _, value in value }
    }

    /// Explicit checks end after observation. The only write paths here require
    /// the unconsumed proposal from this window's latest live, same-boot check.
    private func checkBoundEnvironment(taskID: UUID, root: String, mode: GraphicsMode, scope: String,
                               host: EnvironmentHealth.Host, launch: [String: JSONValue], image: String,
                               credentialQuery: [String: JSONValue], input: inout [String: JSONValue],
                               connection: inout CredentialInput, diagnosticPlan: inout DeploymentPlan?,
                               approval: EnvironmentHealth.Proposal?, mutation: inout Bool) async throws {
        guard let disk = launch["expected_disk_file"]?.text, let fx = launch["expected_fx_file"]?.text,
              !gameMaintenancePaused, runtimeRoot == root else { throw ErrorState("TARGET_CHANGED") }
        func generation() -> String? {
            GuestMutationCoordinator.currentGeneration(forDiskFileIdentity: disk)
        }
        var observed: EnvironmentHealth.Evidence
        if let approval {
            let current = EnvironmentHealth.Binding(launch: launch, image: image, generation: generation(),
                boot: connection.binding["guest_boot"]?.text, scope: connection.scope, mode: mode)
            try approval.validate(current: current)
            try Task.checkCancellation()
            observed = approval.evidence
            observed.host = host
            observed.requestedGeneration = metalFXRequested
            guard EnvironmentHealth.assess(observed).repair == approval.action else { throw ErrorState("CONFIG_CHANGED") }
            let prior = observed.plan
            diagnosticPlan = prior
            input["credential_guest_boot"] = .string(approval.binding.boot)
            input["approved_environment_generation"] = .string(approval.binding.generation)
            environmentWorkflow.completedSteps = 3
            environmentWorkflow.evidence["ssh_connected"] = .bool(true)
            environmentWorkflow.evidence["guest_ready"] = .bool(true)
            workflowPhase(.deploying)
            review.record(approval, .started, receipt: approval.action == .setup ? prior.id : observed.recovery?.id)
            workflowLog(taskID, t(approval.action.key), operation: "environment_repair", status: "started")
            switch approval.action {
            case .restore:
                guard let recovery = observed.recovery, let id = recovery.id else { throw ErrorState("RECOVERY_REQUIRED") }
                input["environment_review"] = .string(mode.rawValue)
                input["receipt_id"] = .string(id.uuidString)
                input["approved_steps"] = .array(recovery.steps.map(JSONValue.string))
                input["approved_recovery"] = .string(recovery.fingerprint)
                input["deployment_plan"] = try prior.encoded()
                mutation = true
                environmentWorkflow.evidence["repair_receipt"] = .string(id.uuidString)
                let reply = try await core.request("first_run_recover", timeout: 1200, params: input,
                                                   onEvent: workflowMeasurements(taskID))
                guard reply.result["receipt"]?.object["restored"]?.boolean == true,
                      let next = reply.result["next_plan"] else { throw ErrorState("RECOVERY_REQUIRED") }
                observed.plan = try DeploymentPlan.decode(next)
                observed.recovery = nil
                mergeReviewEvidence(reply.result)
                recentReadyPlan = nil
            case .dependencies:
                input["environment_review"] = .string(mode.rawValue)
                input["deployment_plan"] = try prior.encoded()
                mutation = true
                (_, observed.plan) = try await repairFXRuntime(taskID: taskID, input: input, target: connection.scope)
                guard let check = observed.plan.operations.first(where: { $0.component == "fex" }),
                      observed.plan.setupObservationVerified(check) else { throw ErrorState("VERIFY_FAILED") }
            case .setup:
                let selected = prior.forEnvironmentRepair(mode)
                input["environment_review"] = .string(mode.rawValue)
                if mode == .dx11, EnvironmentHealth.assess(observed).findings.contains(where: {
                    $0.area == .graphics && $0.grade == .normal
                }) { input["reuse_verified_dx11"] = .bool(true) }
                mutation = true
                observed.plan = try await deployComponents(taskID: taskID, input: &input, target: connection.scope,
                    hostScope: root + "|" + connection.revision + "|", raw: selected.encoded(), approved: selected.executable)
                for change in selected.executable {
                    guard let item = observed.plan.operations.first(where: { $0.component == change.component }),
                          observed.plan.setupObservationVerified(item) else { throw ErrorState("VERIFY_FAILED") }
                }
            case .graphics:
                guard let id = observed.graphics["review_id"]?.text else { throw ErrorState("CONFIG_CHANGED") }
                input["approved_graphics_review"] = .string(id)
                mutation = true
                try await applyGraphics(mode, launch: false, input: input, taskID: taskID,
                                        connectionRequest: credentialQuery, connection: connection)
                guard let post = environmentWorkflow.evidence["graphics_review"]?.object,
                      post["tool"]?.text == mode.tool, post["graphics"]?.text == mode.renderer,
                      let boot = post["boot"]?.text else { throw ErrorState("VERIFY_FAILED") }
                // The transaction read the mapping and active renderer again.
                // Do not cache this projection as a new deployment plan.
                var snapshot = prior.snapshot
                snapshot.boot = boot
                snapshot.values["tool"] = post["tool"]?.text
                snapshot.facts["graphics_backend"] = post["graphics"]?.text
                observed.plan = DeploymentPlan(id: prior.id, profileID: prior.profileID, profileVersion: prior.profileVersion,
                                               snapshot: snapshot, operations: prior.operations)
                recentReadyPlan = nil
            case .vanilla:
                mutation = true
                let result = try await review.restoreVanilla(launch, proposal: approval, state: self)
                observed.mods = result.inventory
                environmentWorkflow.evidence["guest_mutation_disk"] = .string(disk)
                environmentWorkflow.evidence["guest_mutation_generation"] = .string(result.generation)
            }
            if approval.action != .vanilla && environmentWorkflow.evidence["graphics_review_reused"]?.boolean != true {
                observed.graphics = environmentWorkflow.evidence["graphics_review"]?.object ?? [:]
            }
            checkFXEnvironmentChanged = true
        } else {
            input["environment_review"] = .string(mode.rawValue)
            let plan = try await prepareComponents(launchGame: false, mode: mode, explicitCheck: true,
                taskID: taskID, root: root, credentialQuery: credentialQuery, input: &input,
                connection: &connection, diagnosticPlan: &diagnosticPlan)
            guard !plan.snapshot.gameRunning, !gameMaintenancePaused else { throw ErrorState("GAME_RUNNING") }
            // An explicit check may have started FX. The authenticated plan
            // proves idle on the selected image even before the next observation.
            if selectedFXRunning != true { selectedFXRunning = true }
            observeGame(running: false, hostRunning: true)
            if credentialConnectionStatus != "connected" { credentialConnectionStatus = "connected" }
            guard let checkedGeneration = environmentWorkflow.evidence["guest_mutation_generation"]?.text else {
                throw ErrorState("CONFIG_CHANGED")
            }
            let mods = try await review.inventory(launch, plan: plan, state: self, generation: checkedGeneration)
            if let build = mods.build, build != plan.snapshot.facts["game_build"] { throw ErrorState("GAME_UPDATING") }
            let previous = review.last(fx: fx, image: image)
            let id = FXGamePerformance.Record.environment(fxPath: root, version: plan.snapshot.fxVersion, disk: disk)
            let history = lastFrameRateRecord.flatMap {
                $0.environment == id && $0.renderer.rawValue == mode.renderer ? $0 : nil
            }
            observed = .init(host: host, mode: mode, plan: plan,
                graphics: environmentWorkflow.evidence["graphics_review"]?.object ?? [:],
                mods: mods, previousBuild: previous?.build,
                requestedGeneration: metalFXRequested, history: history,
                recovery: DeploymentRecovery.decode(environmentWorkflow.evidence["setup_recovery"]))
        }
        workflowPhase(.verifying)
        try Task.checkCancellation()
        diagnosticPlan = observed.plan
        let state = environmentWorkflow.evidence
        guard !gameMaintenancePaused, runtimeRoot == root,
              environmentWorkflow.taskID == taskID, state["guest_mutation_disk"]?.text == disk,
              let current = generation(), state["guest_mutation_generation"]?.text == current,
              let binding = EnvironmentHealth.Binding(launch: launch, image: image, generation: current,
                  boot: observed.plan.snapshot.boot, scope: credentials.scope ?? connection.scope, mode: mode)
        else { throw ErrorState("CONFIG_CHANGED") }
        let checked = EnvironmentHealth.assess(observed)
        if let approval {
            guard checked.repair != approval.action,
                  approval.action != .graphics || checked.environmentVerified else { throw ErrorState("VERIFY_FAILED") }
            let receipt = state["repair_receipt"]?.text.flatMap(UUID.init(uuidString:))
            review.record(approval, approval.action == .restore ? .restored : .verified, receipt: receipt)
        }
        if mode == .dx11, observed.graphics["display"] != nil {
            displaySettings.finish(scope, result: observed.graphics)
        }
        review.publish(root: root, binding: binding, evidence: observed)
        if checked.environmentVerified {
            rememberEnvironment(connection.binding, root: root, tool: mode.tool, mode: mode)
            if approval == nil { retainReadyPlan(observed.plan, scope: binding.scope) }
        } else if checked.repair != nil && checked.repair != .vanilla {
            rememberEnvironment(connection.binding, root: root, tool: mode.tool, mode: mode, result: .incomplete)
        }
        for detail in EnvironmentReview.details(observed, image: launch["expected_disk_path"]?.text) {
            workflowLog(taskID, detail, operation: "check_environment")
        }
        for item in checked.findings {
            let message = [item.area.rawValue, t(item.grade.key), item.issue.map { t($0.key) }].compactMap { $0 }
            workflowLog(taskID, message.joined(separator: " · "), level: item.issue == nil ? .info : .warning,
                        operation: "check_environment", stage: item.area.rawValue, status: item.grade.rawValue)
        }
        environmentWorkflow.completedSteps = 5
        environmentWorkflow.phase = .completed
    }
}

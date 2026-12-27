import OSLog
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    let hostNetwork = HostNetworkMonitor()
    let hostMemory = HostMemoryMonitor()
    @Published private(set) var autoReclaimMemory = UserDefaults.standard.object(forKey: "AutoReclaimMemoryOnGameExit") as? Bool ?? true
    @Published private(set) var memoryReclaimRunning = false
    @Published private(set) var memoryReclaimResult: String?
    private enum GameRuntime: Equatable {
        case unobserved, idle, dispatching(ContinuousClock.Instant), running, exiting

        var locked: Bool {
            switch self {
            case .dispatching, .running, .exiting: return true
            case .unobserved, .idle: return false
            }
        }
    }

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
        return gameRuntime.locked || (selectedFXRunning == true && gameRuntime == .unobserved) ||
            launchSession.running || (environmentWorkflow.active && environmentWorkflow.launchesGame)
    }

    func setDynamicBorderEnabled(_ enabled: Bool) {
        guard dynamicBorderEnabled != enabled else { return }
        dynamicBorderEnabled = enabled
        if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(enabled, forKey: "NativeDynamicBorderEnabled") }
        if enabled { scheduleStartupGameObservation() }
    }

    func setBackgroundParticlesEnabled(_ enabled: Bool) {
        guard backgroundParticlesEnabled != enabled else { return }
        backgroundParticlesEnabled = enabled
        if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(enabled, forKey: "NativeBackgroundParticlesEnabled") }
        if enabled { scheduleStartupGameObservation() }
    }

    @Published private(set) var interfaceSounds = UserDefaults.standard.object(forKey: "NativeInterfaceSounds") as? Bool ?? true
    @Published private(set) var interfaceVolume = (UserDefaults.standard.object(forKey: "NativeInterfaceVolume") as? Double)
        .map { $0.isFinite ? min(1, max(0, $0)) : 0.25 } ?? 0.25

    func selectInterfaceTheme(_ requested: InterfaceTheme) {
        guard requested != interfaceTheme, requested.artworkAvailable else { return }
        interfaceTheme = requested
        if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(requested.rawValue, forKey: "NativeInterfaceTheme") }
        InterfaceSound.shared.play(.themeSwitch)
    }

    func setInterfaceSounds(_ enabled: Bool) {
        guard interfaceSounds != enabled else { return }
        interfaceSounds = enabled
        if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(enabled, forKey: "NativeInterfaceSounds") }
        InterfaceSound.shared.configure(enabled: enabled, volume: interfaceVolume)
    }

    func setInterfaceVolume(_ value: Double) {
        guard value.isFinite else { return }
        let adjusted = min(1, max(0, value))
        guard adjusted != interfaceVolume else { return }
        interfaceVolume = adjusted
        if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(adjusted, forKey: "NativeInterfaceVolume") }
        InterfaceSound.shared.configure(enabled: interfaceSounds, volume: adjusted)
    }

    func commitInterfaceVolume() { InterfaceSound.shared.play(.select) }

    func navigateToPage(_ destination: Page) {
        guard destination != (selection ?? .dashboard) else { return }
        selection = destination
        InterfaceSound.shared.play(.navigation)
    }

    func playInterfaceStartup() {
        refreshGameplaySideEffects()
        InterfaceSound.shared.play(.startup)
    }

    private func refreshGameplaySideEffects() {
        refreshMetalFXRuntime()
        let activeOrUnverified = gameRuntime.locked || (selectedFXRunning == true && gameRuntime == .unobserved)
        InterfaceSound.shared.setGameMuted(activeOrUnverified)
        // Shares the existing game observer, never starts another timer or SSH probe.
        hostMemory.setGameplayActive(activeOrUnverified)
    }

    init() {
        InterfaceSound.shared.configure(enabled: interfaceSounds, volume: interfaceVolume)
        updates.onSessionLog = { [weak self] severity, message in
            self?.appendLog(severity, message, source: "Updates")
        }
    }

    @Published private var gameRuntime: GameRuntime = .unobserved {
        didSet {
            if gameRuntime != .running { metalFXSession = .init() }
            refreshGameplaySideEffects()
        }
    }
    @Published private(set) var metalFXRequested = !NativeLocalization.isolatedUXSmoke
        && FXGamePerformance.FrameGeneration.requested(defaults: .standard, isBeta: LauncherDistribution.isBeta)

    @Published private(set) var metalFXQuality = FXGamePerformance.FrameGeneration.quality(
        defaults: .standard, isBeta: LauncherDistribution.isBeta && !NativeLocalization.isolatedUXSmoke)
    @Published private var metalFXTransition = false
    @Published private var metalFXStopUnconfirmed = false

    func selectMetalFXQuality(_ quality: Bool) {
        guard showsMetalFXPreference, quality != metalFXQuality else { return }
        metalFXQuality = quality
        guard !NativeLocalization.isolatedUXSmoke else { return }
        FXGamePerformance.FrameGeneration.setQuality(quality, defaults: .standard, isBeta: LauncherDistribution.isBeta)
        guard metalFXRequested, canRequestLiveMetalFX, metalFXPendingScope == nil else { return }
        refreshMetalFXRuntime(enabled: true, changeMode: true)
    }

    // A pending selection is a target, never evidence that an FX worker is generating.
    @Published private var metalFXConfiguring = false
    // Dispatch errors belong to the attempted launch. A later passive poll
    // cannot turn them into a promise that the next launch will succeed.
    @Published private var metalFXActivation: FXGamePerformance.FrameGeneration.State?
    private var metalFXTargetAdmitted = false
    private var metalFXWorker: String?
    private var metalFXSession = FXGamePerformance.FrameGeneration.ControlSession()
    private var canRequestLiveMetalFX: Bool {
        guard selectedFXRunning == true, metalFXWorker != nil,
              metalFXVerifiedVersion == FXGamePerformance.FrameGeneration.bundledVersion,
              metalFXRuntimeState != .fallback, metalFXRuntimeState != .unsupported,
              gameRuntime != .exiting, gameRuntime != .idle else { return false }
        return metalFXTargetAdmitted || metalFXSession.canRequest(metalFXWorker, playing: gameRuntime == .running)
    }
    @Published private var metalFXPendingScope: String? = LauncherDistribution.isBeta && !NativeLocalization.isolatedUXSmoke
        ? UserDefaults.standard.string(forKey: "NativeMetalFXPendingScope") : nil {
        didSet { UserDefaults.standard.set(metalFXPendingScope, forKey: "NativeMetalFXPendingScope") }
    }
    private var metalFXObservationScope: String?
    private var metalFXObservationPending = false
    private var metalFXControlTask: Task<Void, Never>?
    private var metalFXControlPending: (params: [String: JSONValue], enabled: Bool, changeMode: Bool, scope: String)?
    private var metalFXVerifiedVersion: String?
    @Published private var metalFXRuntimeState: FXGamePerformance.FrameGeneration.State?
    var metalFXPresentationState: FXGamePerformance.FrameGeneration.State {
        if metalFXTransition { return .configuring }
        if metalFXStopUnconfirmed { return .unconfirmed }
        if let activation = metalFXActivation, activation.failed || activation == .incompatibleOff { return activation }
        if metalFXRequested && !NativeLocalization.isolatedUXSmoke {
            if metalFXConfiguring { return .checking }
            if environmentWorkflow.active && environmentWorkflow.launchesGame {
                switch graphicsStage {
                case "PreparingEnvironment", "InstallingComponents", "DownloadingProtonFX": return .deploying
                case "SwitchingEnvironment", "PreparingDXMT", "UpdatingDX11Configuration", "RestartingFX": return .switching
                case "LaunchingGame" where metalFXActivation == .deploying: return .initializing
                default: return metalFXActivation ?? (graphicsStage == "LaunchingGame" ? .initializing : .checking)
                }
            }
            if metalFXRuntimeState == .running {
                return FXGamePerformance.FrameGeneration.state(requested: true, acceptedRuntime: .running,
                                                               verifiedVersion: metalFXVerifiedVersion)
            }
            if let state = metalFXRuntimeState, state.failed || state == .fallback || state == .unsupported { return state }
            if metalFXPendingScope != nil { return .nextLaunch }
            // The ticket may precede target admission. Do not report a required
            // restart while the current dispatch is still waiting for game frames.
            if let activation = metalFXActivation { return activation }
            if selectedFXRunning == false || metalFXRuntimeState == .off ||
                metalFXRuntimeState == .nextLaunch || compatibilityTool != .protonFX { return .nextLaunch }
        }
        return FXGamePerformance.FrameGeneration.state(requested: metalFXRequested, acceptedRuntime: metalFXRuntimeState, verifiedVersion: metalFXVerifiedVersion)
    }

    var metalFXCompletedDisplayRates: FXGamePerformance.FrameGeneration.CompletedDisplayRates? { nil }

    var showsMetalFXPreference: Bool { LauncherDistribution.isBeta || NativeLocalization.isolatedMetalFXReview }

    func requestMetalFX(_ requested: Bool) {
        guard showsMetalFXPreference, metalFXRequested != requested else { return }
        guard !requested || !tasks.busy || NativeLocalization.isolatedUXSmoke else { return }
        let requiresStop = (metalFXPendingScope == nil && metalFXRuntimeState != .nextLaunch) ||
            metalFXControlTask != nil || metalFXTargetAdmitted
        metalFXActivation = nil
        metalFXStopUnconfirmed = false
        guard !NativeLocalization.isolatedUXSmoke else { metalFXRequested = requested; return }
        if !requested {
            if let scope = metalFXPendingScope { setPendingTool(.protonFX, scope: scope) }
            metalFXPendingScope = nil
            setMetalFXPreference(false)
            if selectedFXRunning == true && requiresStop {
                refreshMetalFXRuntime(enabled: false)
            }
            return
        }
        // Never mutate an active game. A live control message is independently
        // checked against the selected disk, worker lifetime and component lease.
        let admitted = canRequestLiveMetalFX
        let installed = installedProtonFXVersion == FXGamePerformance.FrameGeneration.compatibleVersion
        let route = FXGamePerformance.FrameGeneration.route(
            protonFX: admitted || (steamUsesProtonFX && compatibilityTool == .protonFX),
            dxmt: admitted || (!stale && steamCompatibility["fx_applied"]?.boolean == true && !dxmtBackendMismatch),
            compatible: admitted || installed,
            admitted: admitted)
        if route == .live {
            metalFXPendingScope = nil
            setMetalFXPreference(true)
            refreshMetalFXRuntime(enabled: true)
            return
        }
        guard fxSelection.selected != nil else {
            setMetalFXPreference(true)
            previewProtonFX = true
            return
        }
        let captured = capturedFXAction(root: runtimeRoot)
        metalFXConfiguring = true
        metalFXRequested = true
        tasks.start { [weak self] in
            guard let self else { return }
            defer { self.metalFXConfiguring = false }
            do {
                let bound = try await self.bindFXAction(captured)
                let params = bound.parameters
                guard let scope = self.graphicsChoiceScope(fx: params["expected_fx_file"]?.text,
                                                          stamp: params["expected_disk_stamp"]?.text),
                      try await self.supportsBundledMetalFX(params) else { throw ErrorState("COMPATIBILITY_CHECK_FAILED") }
                guard self.metalFXRequested, self.runtimeRoot == params["fx_path"]?.text else { return }
                self.setMetalFXPreference(true)
                // Only the explicitly initiated launch can run fx_select, repair
                // a Prefix or reboot FX. The verified target can instead use fx_verify.
                self.metalFXPendingScope = route == .switchOnLaunch ? scope : nil
                self.metalFXRuntimeState = .nextLaunch
            } catch {
                guard self.metalFXRequested else { return }
                self.setMetalFXPreference(false)
                self.metalFXActivation = .componentFailed
            }
        }
    }

    private func supportsBundledMetalFX(_ captured: [String: JSONValue]) async throws -> Bool {
        var params = captured
        params["configured_tool"] = .string(GuestService.protonFX)
        params["graphics_mode"] = .string("dx11")
        return try await core.request("fxfg_host", timeout: 15, params: params).result["bundled_ready"]?.boolean == true
    }

    private func setMetalFXPreference(_ requested: Bool) {
        metalFXRequested = requested
        if !requested { metalFXRuntimeState = nil }
        FXGamePerformance.FrameGeneration.setRequested(requested, defaults: .standard, isBeta: LauncherDistribution.isBeta)
    }

    private func leaveMetalFXForManualSelection() {
        guard metalFXRequested else { return }
        metalFXPendingScope = nil
        setMetalFXPreference(false)
        metalFXActivation = .incompatibleOff
        if selectedFXRunning == true && metalFXVerifiedVersion != nil { refreshMetalFXRuntime(enabled: false) }
    }

    func refreshVisibleMetalFX() {
        guard hasLoaded, !tasks.busy, selectedFXRunning == true, metalFXRequested,
              metalFXControlTask == nil else { return }
        refreshMetalFXRuntime(force: true)
    }

    // Only explicit controls wait for an acknowledgement. Read immediately,
    // then back off until this worker acknowledges or the command is superseded.
    private func metalFXAcknowledgement(_ control: CoreReply, params: [String: JSONValue],
                                        enabled: Bool, scope: String) async throws -> CoreReply {
        guard let worker = control.result["fxfg_worker"]?.text else { throw ErrorState("COMPATIBILITY_CHECK_FAILED") }
        if let expected = params["fxfg_worker"]?.text, expected != worker {
            throw ErrorState("COMPATIBILITY_CHECK_FAILED")
        }
        // A queued intent cannot receive ON until the user returns to the game.
        // Do not wait on the foreground window while the launcher owns focus.
        if enabled && control.result["fxfg_deferred"]?.boolean == true {
            guard params["fxfg_worker"]?.text == worker,
                  control.result["component_version"]?.text == FXGamePerformance.FrameGeneration.bundledVersion,
                  control.result["state"]?.text == "waiting_for_target",
                  control.result["supported"]?.boolean == true,
                  control.result["fxfg_target_admitted"]?.boolean == false,
                  control.result["active"]?.boolean == false else { throw ErrorState("COMPATIBILITY_CHECK_FAILED") }
            return control
        }
        var query = params
        query.removeValue(forKey: "fxfg_enabled")
        query.removeValue(forKey: "fxfg_quality")
        query["fxfg_worker"] = .string(worker)
        let deadline = CoreClock.monotonic + 4
        var delay = 80
        while metalFXControlPending == nil && metalFXObservationScope == scope && !Task.isCancelled {
            let remaining = deadline - CoreClock.monotonic
            guard remaining > 0 else { throw ErrorState("COMPATIBILITY_CHECK_FAILED") }
            let response = try await core.request("fxfg_status", timeout: remaining, params: query)
            let result = response.result
            guard result["fxfg_worker"]?.text == worker,
                  result["component_version"]?.text == FXGamePerformance.FrameGeneration.bundledVersion else {
                throw ErrorState("COMPATIBILITY_CHECK_FAILED")
            }
            if result["requested"]?.boolean == enabled {
                // Focus can also move after the ON write. The Host samples the
                // requested mode only when it regains a valid target.
                if enabled, result["state"]?.text == "waiting_for_target",
                   result["supported"]?.boolean == true, result["active"]?.boolean == false,
                   result["fxfg_target_admitted"]?.boolean == false { return response }
                if enabled, let quality = params["fxfg_quality"]?.boolean, result["fxfg_quality"]?.boolean == quality {
                    return response
                }
                if !enabled && result["state"]?.text == "disabled" && result["active"]?.boolean == false { return response }
            }
            try await Task.sleep(for: .milliseconds(delay))
            delay = min(delay * 2, 320)
        }
        throw CancellationError()
    }

    private func refreshMetalFXRuntime(enabled: Bool? = nil, force: Bool = false, changeMode: Bool = false) {
        guard LauncherDistribution.isBeta,
              !NativeLocalization.isolatedUXSmoke else { return }
        // Let the initial host scan finish before competing for the Core lane.
        if enabled == nil && !hasLoaded && selectedFXRunning == nil { return }
        let captured = capturedFXAction(root: runtimeRoot)
        let capturedScope = [runtimeRoot, String(describing: gameRuntime), String(describing: selectedFXRunning),
                     captured["expected_fx_file"]?.text ?? "", captured["expected_disk_path"]?.text ?? "",
                     captured["expected_disk_stamp"]?.text ?? ""].joined(separator: "|")
        if !force, enabled == nil, metalFXObservationScope == capturedScope { return }
        if metalFXObservationScope != capturedScope {
            if selectedFXRunning == false { metalFXStopUnconfirmed = false }
            metalFXVerifiedVersion = nil
            metalFXTargetAdmitted = false
            metalFXWorker = nil
            metalFXSession = .init()
            metalFXRuntimeState = nil
            if metalFXControlTask != nil { metalFXObservationPending = true }
        }
        metalFXObservationScope = capturedScope
        if let enabled {
            metalFXTransition = true
            metalFXStopUnconfirmed = false
            var params = captured
            if let metalFXWorker { params["fxfg_worker"] = .string(metalFXWorker) }
            metalFXControlPending = (params, enabled, changeMode, capturedScope)
        }
        guard metalFXControlTask == nil else { return }
        metalFXControlTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.metalFXTransition = false
                self.metalFXControlTask = nil
                if self.metalFXObservationPending && !Task.isCancelled {
                    self.metalFXObservationPending = false
                    self.metalFXObservationScope = nil
                    self.refreshMetalFXRuntime()
                }
            }
            repeat {
                let command = self.metalFXControlPending; self.metalFXControlPending = nil
                var params = command?.params ?? captured
                let scope = command?.scope ?? capturedScope
                guard self.metalFXObservationScope == scope else { continue }
                do {
                    if let command {
                        if command.changeMode {
                            var stop = params
                            stop["fxfg_enabled"] = .bool(false)
                            let stopped = try await self.core.request("fxfg_control", timeout: 8, params: stop)
                            let ack = try await self.metalFXAcknowledgement(stopped, params: stop, enabled: false, scope: scope)
                            guard self.metalFXControlPending == nil, self.metalFXObservationScope == scope,
                                  self.metalFXRequested, !Task.isCancelled else { continue }
                            params["fxfg_worker"] = ack.result["fxfg_worker"]
                        }
                        params["fxfg_enabled"] = .bool(command.enabled)
                        if command.enabled { params["fxfg_quality"] = .bool(self.metalFXQuality) }
                    }
                    // Passive status must not report BUSY to an explicitly started workflow.
                    // Keep user-requested ON/OFF commands serialized as foreground operations.
                    var reply = try await self.core.request(command == nil ? "fxfg_status" : "fxfg_control",
                                                            timeout: 8, params: params, background: command == nil)
                    if let command, self.metalFXControlPending == nil {
                        reply = try await self.metalFXAcknowledgement(reply, params: params, enabled: command.enabled, scope: scope)
                    }
                    guard self.metalFXControlPending == nil, self.metalFXObservationScope == scope,
                          !Task.isCancelled else { continue }
                    self.metalFXWorker = reply.result["fxfg_worker"]?.text
                    self.metalFXVerifiedVersion = reply.result["component_version"]?.text
                    self.metalFXTargetAdmitted = self.metalFXWorker != nil && reply.result["fxfg_target_admitted"]?.boolean == true
                    let established = self.metalFXTargetAdmitted ||
                        (reply.result["requested"]?.boolean == true && reply.result["fxfg_ring_observed"]?.boolean == true)
                    self.metalFXSession.observe(self.metalFXWorker, established: self.gameRuntime == .running && established)
                    // Only a live, revalidated lease can restore Host controls.
                    // This says nothing about Guest authentication or game idleness.
                    if self.selectedFXRunning == nil,
                       self.metalFXVerifiedVersion == FXGamePerformance.FrameGeneration.bundledVersion {
                        self.selectedFXRunning = true
                        continue
                    }
                    if command?.enabled == false {
                        self.metalFXStopUnconfirmed = reply.result["requested"]?.boolean == true || reply.result["active"]?.boolean == true
                    }
                    switch reply.result["state"]?.text {
                    case "image_approximation_generation":
                        let state = FXGamePerformance.FrameGeneration.generation(
                            active: reply.result["active"]?.boolean == true,
                            requested: reply.result["requested"]?.boolean == true,
                            supported: reply.result["supported"]?.boolean == true,
                            admitted: self.metalFXTargetAdmitted,
                            presented: reply.result["fxfg_presented"]?.boolean == true,
                            qualityMatches: reply.result["fxfg_quality"]?.boolean == self.metalFXQuality,
                            version: self.metalFXVerifiedVersion)
                        self.metalFXRuntimeState = state
                        if state == .running && self.metalFXRequested { self.metalFXActivation = nil }
                    case "image_fallback": self.metalFXRuntimeState = .fallback
                    case "unsupported": self.metalFXRuntimeState = .unsupported
                    case "disabled": self.metalFXRuntimeState = .off
                    case "waiting_for_present", "waiting_for_target": self.metalFXRuntimeState = .waitingForGame
                    default: self.metalFXRuntimeState = .waitingForComponent
                    }
                } catch {
                    if self.metalFXObservationScope == scope && self.metalFXControlPending == nil {
                        if command?.enabled == false { self.metalFXStopUnconfirmed = true }
                        self.metalFXWorker = nil
                        self.metalFXSession = .init()
                        self.metalFXVerifiedVersion = nil
                        self.metalFXTargetAdmitted = false
                        if command?.enabled == true && self.metalFXRequested { self.metalFXActivation = .hostFailed }
                        self.metalFXRuntimeState = .waitingForComponent
                    }
                }
            } while self.metalFXControlPending != nil && !Task.isCancelled
        }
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

    private var frameRateAttempt: (attempt: FXGamePerformance.Attempt, lastSeen: Date?)?
    private var frameRateRead: Task<Void, Never>?

    private func beginFrameRateAttempt(_ event: [String: JSONValue]) {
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
            frameRateAttempt?.lastSeen = Date()
        }
    }

    private func readCompletedFrameRate() {
        defer { frameRateAttempt = nil }
        guard let evidence = frameRateAttempt, let lastSeen = evidence.lastSeen, evidence.attempt.fxPath == runtimeRoot,
              !NativeLocalization.isolatedUXSmoke else { return }
        let confirmedEnd = Date()
        guard lastSeen <= confirmedEnd else { return }
        let endWindow = lastSeen...confirmedEnd
        let home = CoreFS.home()
        frameRateRead?.cancel()
        frameRateRead = Task(priority: .utility) { [weak self] in
            for delay: Duration in [.zero, .seconds(3), .seconds(6)] {
                if delay > .zero {
                    do { try await Task.sleep(for: delay) } catch { return }
                }
                guard let self, !Task.isCancelled, !self.gameMaintenancePaused,
                      !self.environmentWorkflow.active, self.runtimeRoot == evidence.attempt.fxPath else { return }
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
    private var nextCompatibilityRead: ContinuousClock.Instant?
    private var gameMaintenancePaused: Bool { gameRuntime.locked }
    private var canPrepareEnvironment: Bool {
        !gameMaintenancePaused && (selectedFXRunning != true || gameRuntime == .idle)
    }
    var canRequestFXAction: Bool { canPrepareEnvironment }
    var canManageFXLifecycle: Bool { selectedFXRunning == true && !tasks.busy && canPrepareEnvironment }

    private func observeGame(running: Bool?, hostRunning: Bool) {
        guard let running else {
            updates.setInstallationScopeUnverified(hostRunning)
            if hostRunning, gameRuntime == .idle {
                gameRuntime = .unobserved
                updates.setGameplayActive(true)
            }
            return
        }
        updates.setInstallationScopeUnverified(false)
        let wasLocked = gameRuntime.locked
        if running {
            if !wasLocked { suspendGameMaintenance() }
            if gameRuntime != .running { gameRuntime = .running }
            else if metalFXRequested && metalFXControlTask == nil && !tasks.busy &&
                        FXGamePerformance.FrameGeneration.shouldRefreshStatus(
                            visible: NSApp.occlusionState.contains(.visible), active: NSApp.isActive,
                            dashboard: selection == nil || selection == .dashboard,
                            detail: UserDefaults.standard.string(forKey: "DashboardLeftDetail")) {
                // A foreground game owns the presentation target. Its verified
                // activation can arrive after the launcher loses key status.
                refreshMetalFXRuntime(force: true)
            }
            return
        }
        if hostRunning {
            if case .dispatching(let earliestExit) = gameRuntime, !terminalDispatchFailed, .now < earliestExit { return }
            if gameRuntime == .running {
                gameRuntime = .exiting
                return
            }
        }
        let didPlay = gameRuntime == .running || gameRuntime == .exiting
        if gameRuntime != .idle { gameRuntime = .idle }
        terminalDispatchFailed = false
        updates.setGameplayActive(false)
        if didPlay {
            if metalFXActivation?.failed == false { metalFXActivation = nil }
            readCompletedFrameRate()
            nextCompatibilityRead = .now + .seconds(30)
            if autoReclaimMemory { reclaimMemory(automatic: true) }
        }
    }

    private func suspendGameMaintenance() {
        frameRateRead?.cancel()
        frameRateRead = nil
        guestNetworkTask?.cancel()
        guestProbeID = nil
        guestRefreshPending = false
        protonFXCheck?.cancel()
        protonFXCheck = nil
        protonFXUpdateChecking = false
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
    @Published private var jeGraphicsPreference: JEGraphicsPreference = {
        if NativeLocalization.isolatedUXSmoke {
            // Keep the test fixture's deliberate alternate choice isolated.
            return .init(dxmtRequested: ProcessInfo.processInfo.arguments.contains("--dashboard-graphics"),
                         source: .userSelected)
        }
        return JEGraphicsPreference.read(.standard, domain: Bundle.main.bundleIdentifier)
    }()
    var graphicsChoice: GraphicsMode {
        pendingJEMode.flatMap(GraphicsMode.init(rawValue:))
            ?? (jeGraphicsPreference.dxmtRequested ? .dx11 : .dx12)
    }
    @Published private(set) var graphicsConfigured: GraphicsMode?
    @Published private var restoredJEModePending = false
    @Published private(set) var graphicsRuntimeVerified = false
    @Published private(set) var graphicsStage: String?
    @Published private(set) var graphicsSwitching = false
    @Published private(set) var graphicsTarget: String?
    @Published private(set) var graphicsFraction: Double?
    @Published private(set) var graphicsRecoveryRequired = false
    private var retryGraphicsSelection: CompatibilityTool?
    private var retryGraphicsMode: GraphicsMode?

    var canStartDashboardGame: Bool {
        !tasks.busy && !gameMaintenancePaused && !graphicsRecoveryRequired
    }

    var canRetryGraphicsSwitch: Bool { canSelectCompatibilityTool && (retryGraphicsSelection != nil || retryGraphicsMode != nil) }

    func retryGraphicsSwitch() {
        guard canRetryGraphicsSwitch else { return }
        startEnvironmentWorkflow(launchGame: false, compatibilitySelection: retryGraphicsSelection,
                                 modeChange: retryGraphicsMode)
    }
    @Published private(set) var graphicsError: ErrorState?
    @Published private(set) var graphicsHasTransaction = false
    @Published private(set) var graphicsPreservedTool = false
    enum CompatibilityTool: String, CaseIterable {
        case protonJE = "Proton-JE"
        case protonFX = "Proton-FX"
    }

    @Published private var steamCompatibility: [String: JSONValue] = [:]
    @Published private var previewProtonFX = false
    @Published private var launchToolAnchor: [String: CompatibilityTool] = [:]
    @Published private var selectedToolByEnvironment: [String: String] = {
        guard !NativeLocalization.isolatedUXSmoke else { return [:] }
        return UserDefaults.standard.dictionary(forKey: "NativeSelectedCompatibilityByEnvironment") as? [String: String] ?? [:]
    }()
    @Published private var pendingToolByEnvironment: [String: String] = {
        guard !NativeLocalization.isolatedUXSmoke else { return [:] }
        return UserDefaults.standard.dictionary(forKey: "NativePendingCompatibilityByEnvironment") as? [String: String] ?? [:]
    }()
    @Published private var pendingJEModeByEnvironment: [String: String] = {
        guard !NativeLocalization.isolatedUXSmoke else { return [:] }
        return UserDefaults.standard.dictionary(forKey: "NativePendingJEModeByEnvironment") as? [String: String] ?? [:]
    }()

    @Published private var rolledBackJEModeByEnvironment: [String: String] = {
        guard !NativeLocalization.isolatedUXSmoke else { return [:] }
        return UserDefaults.standard.dictionary(forKey: "NativeRolledBackJEModeByEnvironment") as? [String: String] ?? [:]
    }()

    private func graphicsChoiceScope(fx: String?, stamp: String?) -> String? {
        guard let fx, !fx.isEmpty, let stamp, !stamp.isEmpty else { return nil }
        return CoreHash.sha256(Data((fx + "|" + stamp).utf8))
    }

    private var visibleGraphicsChoiceScope: String? {
        let candidate = capturedFXAction(root: runtimeRoot)
        return graphicsChoiceScope(fx: candidate["expected_fx_file"]?.text, stamp: candidate["expected_disk_stamp"]?.text)
    }

    private var pendingJEMode: String? { visibleGraphicsChoiceScope.flatMap { pendingJEModeByEnvironment[$0] } }
    private var pendingCompatibilityTool: String? { visibleGraphicsChoiceScope.flatMap { pendingToolByEnvironment[$0] } }

    private func rememberExplicitTool(_ tool: CompatibilityTool, scope: String) {
        selectedToolByEnvironment[scope] = tool.rawValue
        if !NativeLocalization.isolatedUXSmoke, !NativeLocalization.artworkPreviewRequested {
            UserDefaults.standard.set(selectedToolByEnvironment, forKey: "NativeSelectedCompatibilityByEnvironment")
        }
    }

    private func setPendingTool(_ tool: CompatibilityTool?, scope: String) {
        pendingToolByEnvironment[scope] = tool?.rawValue
        if !NativeLocalization.isolatedUXSmoke, !NativeLocalization.artworkPreviewRequested {
            UserDefaults.standard.set(pendingToolByEnvironment, forKey: "NativePendingCompatibilityByEnvironment")
        }
    }

    private func setPendingJEMode(_ mode: GraphicsMode?, scope: String) {
        pendingJEModeByEnvironment[scope] = mode?.rawValue
        if !NativeLocalization.isolatedUXSmoke, !NativeLocalization.artworkPreviewRequested {
            UserDefaults.standard.set(pendingJEModeByEnvironment, forKey: "NativePendingJEModeByEnvironment")
        }
    }

    private func setRolledBackJEMode(_ mode: GraphicsMode?, scope: String) {
        rolledBackJEModeByEnvironment[scope] = mode?.rawValue
        if !NativeLocalization.isolatedUXSmoke, !NativeLocalization.artworkPreviewRequested {
            UserDefaults.standard.set(rolledBackJEModeByEnvironment, forKey: "NativeRolledBackJEModeByEnvironment")
        }
    }

    private var steamTool: String? { steamCompatibility["tool"]?.text }
    private var steamUsesProtonFX: Bool { steamTool == GuestService.protonFX }
    var externalSteamTool: String? {
        guard let tool = steamTool, !tool.isEmpty,
              ![GuestService.protonJE, GuestService.protonJEThin, ProtonJERelease.version, GuestService.protonFX].contains(tool) else { return nil }
        return tool
    }

    var compatibilityTool: CompatibilityTool? {
        compatibilityTool(for: visibleGraphicsChoiceScope)
    }

    private func compatibilityTool(for scope: String?, useObservedTool: Bool = true) -> CompatibilityTool? {
        if metalFXRequested, let scope, scope == metalFXPendingScope { return .protonFX }
        if let scope, let raw = pendingToolByEnvironment[scope] ?? selectedToolByEnvironment[scope],
           let selected = CompatibilityTool(rawValue: raw) { return selected }
        if let scope, let captured = launchToolAnchor[scope] { return captured }
        guard useObservedTool else { return .protonJE }
        if previewProtonFX || steamUsesProtonFX { return .protonFX }
        return externalSteamTool == nil ? .protonJE : nil
    }

    var canSelectCompatibilityTool: Bool {
        !tasks.busy && !gameMaintenancePaused
    }

    func selectCompatibilityTool(_ tool: CompatibilityTool) {
        guard canSelectCompatibilityTool else { return }
        if tool == .protonJE { leaveMetalFXForManualSelection() }
        if tool == .protonFX && metalFXRequested && compatibilityTool == .protonFX { return }
        if tool == .protonJE, compatibilityTool == tool, !stale, selectedFXRunning == true,
           graphicsConfigured != nil, graphicsError == nil, let steamTool,
           savedToolIDs(.protonJE).contains(steamTool) { return }
        if tool != compatibilityTool { InterfaceSound.shared.play(.select) }
        guard fxSelection.selected != nil else {
            previewProtonFX = tool == .protonFX
            return
        }
        if selectedFXRunning == false {
            savePendingGraphicsChoice { [weak self] scope in self?.setPendingTool(tool, scope: scope) }
            return
        }
        startEnvironmentWorkflow(launchGame: false, compatibilitySelection: tool)
    }

    var effectiveDXMT: Bool {
        compatibilityTool == .protonFX || graphicsChoice == .dx11
    }

    @Published private(set) var protonFXUpdateChecking = false
    @Published private var latestProtonFXVersion: String?
    private var protonFXCheck: Task<Void, Never>?
    private var lastProtonFXCheck: TimeInterval?

    private var installedProtonFXVersion: String? {
        guard steamCompatibility["fx_installed"]?.boolean == true,
              let version = steamCompatibility["fx_version"]?.text,
              (try? NativeVersion(version)) != nil else { return nil }
        return version
    }

    var protonFXVersionText: String {
        if metalFXRequested, let scope = metalFXPendingScope, scope == visibleGraphicsChoiceScope {
            return "v" + FXGamePerformance.FrameGeneration.compatibleVersion + " · " + t("ui.fxfg.state.nextLaunch")
        }
        if let installedProtonFXVersion { return "v" + installedProtonFXVersion }
        return t(steamCompatibility["fx_installed"]?.boolean == false ? "ui.graphics.toolMissing" : "ui.368")
    }

    var protonFXUpdateAvailable: Bool? {
        guard let version = installedProtonFXVersion, let latestProtonFXVersion,
              let installed = try? NativeVersion(version), let latest = try? NativeVersion(latestProtonFXVersion) else { return nil }
        return latest > installed
    }

    var protonFXRollbackAvailable: Bool {
        steamCompatibility["fx_rollback_available"]?.boolean == true
    }

    func manageProtonFX(rollback: Bool) {
        guard canSelectCompatibilityTool, steamUsesProtonFX,
              rollback ? protonFXRollbackAvailable : protonFXUpdateAvailable == true else { return }
        startEnvironmentWorkflow(launchGame: false, compatibleMaintenance: rollback ? "fx_rollback" : "fx_update")
    }

    var protonFXUpdateStatus: String? {
        if protonFXUpdateChecking { return UpdateString.checking.text(languageCode) }
        switch protonFXUpdateAvailable {
        case true?: return t("ui.graphics.updateAvailable")
        case false?: return UpdateString.upToDate.text(languageCode)
        case nil: return installedProtonFXVersion == nil ? nil : t("ui.368")
        }
    }

    var compatibilityVersionText: String {
        if compatibilityTool == .protonFX {
            return protonFXVersionText
        }
        let stockSelected = steamTool == ProtonJERelease.version
        let useStock = stockSelected || (steamTool?.isEmpty != false && steamCompatibility["je_installed"]?.boolean == false)
        let prefix = useStock ? "je_stock" : "je"
        if let version = steamCompatibility[prefix + "_version"]?.text { return version }
        return t(steamCompatibility[prefix + "_installed"]?.boolean == false ? "ui.graphics.toolMissing" : "ui.368")
    }

    func checkProtonFXUpdate(force: Bool = false) {
        guard !NativeLocalization.isolatedUXSmoke, !NativeLocalization.artworkPreviewRequested,
              protonFXCheck == nil, !gameMaintenancePaused else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // A failed fetch also uses the cooldown. The Settings action can explicitly retry.
        if !force, let lastProtonFXCheck, now - lastProtonFXCheck < 3600 { return }
        lastProtonFXCheck = now
        protonFXUpdateChecking = true
        protonFXCheck = Task { [weak self] in
            let latest: String?
            if let self, LauncherDistribution.isBeta, self.fxVersion == "1.12.1", FXFGRuntime.deviceSupported {
                let captured = self.capturedFXAction(root: self.runtimeRoot)
                let ready = try? await self.supportsBundledMetalFX(captured)
                latest = ready == true && captured["fx_path"]?.text == self.runtimeRoot
                    ? FXGamePerformance.FrameGeneration.compatibleVersion : nil
            } else {
                latest = try? await ProtonFXReleaseService().latestVersion()
            }
            guard let self, !Task.isCancelled else { return }
            self.latestProtonFXVersion = latest
            self.protonFXUpdateChecking = false
            self.protonFXCheck = nil
        }
    }

    #if DEBUG
    func setRuntimeVersionFixture(report: [String: JSONValue], latest: String) {
        guard NativeLocalization.isolatedUXSmoke else { return }
        observeCompatibility(["steam_compatibility": .object(report)])
        latestProtonFXVersion = latest
    }
    #endif

    var compatibilityStatusKey: String? {
        if steamCompatibility["unreadable"]?.boolean == true { return "ui.graphics.toolUnreadable" }
        if compatibilityTool == .protonFX {
            if graphicsError != nil { return "ui.graphics.toolUnreadable" }
            if environmentWorkflow.active { return "ui.graphics.updatingCompatibility" }
            if steamCompatibility["fx_installed"]?.boolean == false { return "ui.graphics.toolMissing" }
            if graphicsRuntimeVerified { return "ui.graphics.dxmtLastLaunch" }
            if steamCompatibility["fx_applied"]?.boolean == true { return "ui.graphics.configuredDX11" }
            return steamUsesProtonFX ? "ui.graphics.toolUnverified" : "ui.graphics.pending"
        }
        return externalSteamTool == nil ? nil : "ui.graphics.toolUnverified"
    }

    private func observeCompatibility(_ binding: [String: JSONValue]) {
        let report = binding["steam_compatibility"]?.object ?? [:]
        var observed = report
        if observed["tool"] == steamCompatibility["tool"], observed["fx_version"] == steamCompatibility["fx_version"] {
            observed["fx_applied"] = steamCompatibility["fx_applied"]
        } else {
            resetGraphicsObservation()
        }
        if observed != steamCompatibility { steamCompatibility = observed }
        if installedProtonFXVersion != nil { checkProtonFXUpdate() }
        if steamUsesProtonFX { previewProtonFX = false }
    }

    private var dxmtProcess: String?
    @Published private var dxmtBackendMismatch = false
    @Published private var dashboardDX12Process: String?

    var dashboardRenderer: DashboardStatus.Renderer? {
        DashboardStatus.Renderer.observed(dxmt: graphicsRuntimeVerified, vkd3d: dashboardDX12Process != nil, stale: stale)
    }

    var graphicsDashboardStatus: DashboardStatus {
        if graphicsRecoveryRequired && !graphicsSwitching {
            return .init(tone: .failed, textKey: "ui.dashboard.abnormal")
        }
        if graphicsStage == "WaitingForSteamOSLogin" || environmentWorkflow.active && !environmentWorkflow.launchesGame && !graphicsSwitching {
            return .init(tone: .working, textKey: "ui.graphics.session.preparing")
        }
        if graphicsSwitching { return .init(tone: .working, textKey: "ui.graphics.session.switching") }
        if environmentWorkflow.active && environmentWorkflow.launchesGame {
            if metalFXRequested {
                let state = metalFXPresentationState
                return .init(tone: state.failed ? .failed : .working, textKey: state.localizationKey)
            }
            return .init(tone: .working, textKey: "ui.workflow.launching")
        }
        if gameRuntime == .running || gameRuntime == .exiting {
            if dxmtBackendMismatch { return .init(tone: .failed, textKey: "ui.dashboard.abnormal") }
            if let renderer = dashboardRenderer { return .init(tone: .success, textKey: renderer.titleKey) }
            if let activation = metalFXActivation, activation.failed { return .init(tone: .failed, textKey: activation.localizationKey) }
            return .init(tone: .working, textKey: "ui.hostNet.status.checking")
        }
        if let activation = metalFXActivation, activation.failed { return .init(tone: .failed, textKey: activation.localizationKey) }
        if metalFXRequested && !gameRuntime.locked {
            if metalFXConfiguring { return .init(tone: .working, textKey: "ui.fxfg.state.checking") }
            if let scope = metalFXPendingScope, scope == visibleGraphicsChoiceScope {
                return .init(tone: .pending, textKey: "ui.fxfg.state.nextLaunch")
            }
        }
        if selectedFXRunning == true && gameRuntime == .unobserved {
            return .init(tone: .unknown, textKey: "ui.hostNet.status.unverified")
        }
        return .init(tone: .unknown, textKey: "ui.graphics.session.idle")
    }

    private func resetGraphicsObservation() {
        dxmtProcess = nil
        if graphicsRuntimeVerified { graphicsRuntimeVerified = false }
        if dxmtBackendMismatch { dxmtBackendMismatch = false }
        if dashboardDX12Process != nil { dashboardDX12Process = nil }
    }

    var environmentCheckProgressKey: String? {
        guard checkingFXEnvironment else { return nil }
        return graphicsProgressKey ?? environmentWorkflow.phase.titleKey
    }

    var graphicsProgressKey: String? {
        switch graphicsStage {
        case "StartingSteamOS": return "ui.graphics.session.booting"
        case "WaitingForSteamOSLogin": return "ui.graphics.session.waiting"
        case "PreparingEnvironment": return "ui.graphics.session.preparing"
        case "RecoveringConnection": return "ui.workflow.recoveringConnection"
        case "ConnectingSteamOS": return "ui.workflow.connecting"
        case "CheckingComponents": return "ui.workflow.detecting"
        case "DownloadingProtonFX": return "ui.graphics.session.downloadFX"
        case "DownloadingProtonJE": return "ui.graphics.session.downloadJE"
        case "InstallingComponents": return "ui.workflow.deploying"
        case "SwitchingEnvironment": return "ui.graphics.session.switching"
        case "RestoringEnvironment": return "ui.graphics.session.restoring"
        case "PreparingDXMT": return "ui.graphics.preparing"
        case "RestartingFX": return "ui.graphics.restarting"
        case "UpdatingDX12Configuration": return "ui.graphics.session.applying"
        case "UpdatingDX11Configuration": return "ui.graphics.updatingCompatibility"
        case "VerifyingDXMT": return "ui.workflow.verifying"
        case "RestoringDX12": return "ui.graphics.session.restoring"
        case "StartingSteam", "LaunchingGame": return "ui.workflow.launching"
        case "StartingFX": return "ui.workflow.startingFX"
        default: return nil
        }
    }

    private func consumeGraphicsProgress(_ event: [String: JSONValue]) {
        guard environmentWorkflow.active, let stage = event["graphics_stage"]?.text else { return }
        if graphicsStage != stage { graphicsStage = stage }
        let fraction = event["graphics_fraction"]?.double
        if graphicsFraction != fraction { graphicsFraction = fraction }
    }

    private func readGraphicsTransaction() async throws -> (present: Bool, armed: Bool) {
        let root = runtimeRoot
        let params = fxSelection.launchParameters(runtimeRoot: root)
        let reply = try await core.request("graphics_status", timeout: 45, params: params)
        guard root == runtimeRoot else { throw ErrorState("TARGET_CHANGED") }
        let present = reply.result["transaction"]?.boolean == true
        graphicsHasTransaction = present
        return (present, present && reply.result["phase"]?.text == GraphicsModeService.Stage.armed.rawValue)
    }
    private var dx11DashboardStatus: DashboardStatus {
        if compatibilityTool == .protonFX || compatibilityStatusKey != nil {
            return .dx11(enabled: true, checking: environmentWorkflow.active && graphicsStage != nil,
                         active: compatibilityTool == .protonFX && graphicsRuntimeVerified && !stale,
                         invalid: graphicsError != nil || steamCompatibility["unreadable"]?.boolean == true,
                         pending: compatibilityTool == .protonFX && (!steamUsesProtonFX || steamCompatibility["fx_installed"]?.boolean == false))
        }
        let confirmedError = ["GRAPHICS_RECOVERY_REQUIRED", "GRAPHICS_PROFILE_CONFLICT"].contains(graphicsError?.code ?? "")
            || ["graphics_mode_not_active", "dxmt_injection_unverified", "dxmt_configuration_changed_after_steam_start"]
                .contains(graphicsError?.details["reason"]?.text ?? "")
        return .dx11(enabled: graphicsChoice == .dx11,
                     checking: environmentWorkflow.active && graphicsStage != nil,
                     active: !stale && graphicsRuntimeVerified, invalid: dxmtBackendMismatch || confirmedError,
                     pending: graphicsChoice == .dx11 && graphicsConfigured != .dx11 && !stale && steamTool != nil)
    }

    var graphicsChoiceKey: String { graphicsChoice == .dx11 ? "ui.graphics.configuredDX11" : "ui.graphics.stable" }
    var selectedGraphicsMode: GraphicsMode? {
        switch compatibilityTool {
        case .protonJE: return graphicsChoice
        case .protonFX: return .dx11
        case nil: return nil
        }
    }

    var graphicsConfigurationStatus: DashboardStatus {
        let target = selectedGraphicsMode.map { $0 == .dx11 }
        let renderer = gameRuntime == .running || gameRuntime == .exiting ? dashboardRenderer : nil
        let configured: Bool?
        let awaitingTarget: Bool
        let mappedToOtherTool = compatibilityTool.map { picked in
            steamTool.map { !$0.isEmpty && !savedToolIDs(picked).contains($0) } ?? false
        } ?? false
        if !stale, selectedFXRunning == true, !graphicsRecoveryRequired, !graphicsPreservedTool,
           !mappedToOtherTool, pendingCompatibilityTool == nil, pendingJEMode == nil || compatibilityTool == .protonFX,
           steamCompatibility["unreadable"]?.boolean != true {
            configured = compatibilityTool == .protonFX
                ? (steamUsesProtonFX && steamCompatibility["fx_applied"]?.boolean == true ? true : nil)
                : graphicsConfigured.map { $0 == .dx11 }
        } else {
            configured = nil
        }
        awaitingTarget = !graphicsRecoveryRequired &&
            (fxSelection.selected == nil || selectedFXRunning == false
             || compatibilityTool == .protonFX && !steamUsesProtonFX
             || compatibilityTool == .protonJE && configured == nil &&
                (jeGraphicsPreference.source == .defaultDX11 || restoredJEModePending
                 || pendingJEMode != nil)
             || pendingCompatibilityTool != nil || mappedToOtherTool)
        return .graphicsConfiguration(targetDX11: target, configuredDX11: configured,
                                      renderer: renderer, awaitingTarget: awaitingTarget)
    }

    func canSelectGraphicsMode(_ mode: GraphicsMode) -> Bool {
        guard canSelectCompatibilityTool else { return false }
        switch compatibilityTool {
        case .protonJE: return true
        case .protonFX: return mode == .dx11 || metalFXRequested
        case nil: return false
        }
    }

    func selectGraphicsMode(_ requested: GraphicsMode) {
        if requested == .dx12, canSelectGraphicsMode(requested), metalFXRequested {
            let switchingTool = compatibilityTool == .protonFX
            leaveMetalFXForManualSelection()
            if switchingTool {
                guard fxSelection.selected != nil else { previewProtonFX = false; saveGraphicsChoice(.dx12); return }
                if selectedFXRunning == false {
                    savePendingGraphicsChoice { [weak self] scope in
                        self?.setPendingTool(.protonJE, scope: scope)
                        self?.setPendingJEMode(.dx12, scope: scope)
                        self?.setRolledBackJEMode(nil, scope: scope)
                    }
                } else {
                    startEnvironmentWorkflow(launchGame: false, compatibilitySelection: .protonJE, modeChange: .dx12)
                }
                return
            }
        }
        // Clicking Proton-FX's already selected DX11 is a no-op: it
        // cannot reapply the fixed mode or write the user's JE preference.
        guard canSelectGraphicsMode(requested), compatibilityTool == .protonJE else { return }
        // Clicking the selected target is a real apply action when the
        // default or restored mode is waiting on the existing transaction.
        let applyingPendingChoice = fxSelection.selected != nil && graphicsConfigurationStatus.tone == .pending
        let recordingExistingChoice = jeGraphicsPreference.source != .userSelected && graphicsConfigured == requested
        let retryingRolledBackChoice = visibleGraphicsChoiceScope.flatMap { rolledBackJEModeByEnvironment[$0] } == requested.rawValue
        guard requested != graphicsChoice || applyingPendingChoice || recordingExistingChoice || retryingRolledBackChoice else { return }
        if requested == graphicsChoice, recordingExistingChoice, !applyingPendingChoice, !retryingRolledBackChoice {
            saveGraphicsChoice(requested)
            return
        }
        InterfaceSound.shared.play(.select)
        guard fxSelection.selected != nil else {
            saveGraphicsChoice(requested)
            return
        }
        if selectedFXRunning == false {
            savePendingGraphicsChoice { [weak self] scope in
                self?.setPendingJEMode(requested, scope: scope)
                self?.setRolledBackJEMode(nil, scope: scope)
            }
            return
        }
        startEnvironmentWorkflow(launchGame: false, modeChange: requested)
    }

    func recoverDX12() {
        guard canSelectCompatibilityTool, compatibilityTool == .protonJE else { return }
        startEnvironmentWorkflow(launchGame: false, modeChange: .dx12)
    }

    private func saveGraphicsChoice(_ choice: GraphicsMode) {
        let requested = choice == .dx11
        if !NativeLocalization.isolatedUXSmoke, !NativeLocalization.artworkPreviewRequested {
            JEGraphicsPreference.saveExplicit(requested, in: .standard)
        }
        jeGraphicsPreference = .init(dxmtRequested: requested, source: .userSelected)
    }

    private func applyGraphics(_ mode: GraphicsMode, launch: Bool, input: [String: JSONValue], taskID: UUID, restoreTool: Bool,
                               connectionRequest: [String: JSONValue], connection: CredentialInput) async throws {
        var params = input
        params["graphics_mode"] = .string(mode.rawValue)
        params["graphics_launch"] = .bool(launch)
        params["graphics_restore_tool"] = .bool(restoreTool)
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
        let configured = mode == .dx11 ? "configured" : "restored"
        guard reply.result["state"]?.text == configured else { throw ErrorState("GRAPHICS_TRANSACTION_FAILED") }
        try bindGraphicsReboot(reply.result, input: used)
        graphicsConfigured = mode
        restoredJEModePending = false
        if diagnosticTask?.id == taskID {
            diagnosticTask?.metadata["graphics_applied"] = .string(mode.rawValue)
            diagnosticTask?.observations["Graphics apply"] = .passed
        }
        graphicsHasTransaction = mode == .dx11
        let configurationAction = reply.result["configuration_action"]?.text
        graphicsPreservedTool = configurationAction == "preserved_user_tool"
        if let configurationAction {
            let writes = reply.result["compat_tool_writes"]?.integer ?? 0
            let deployments = reply.result["proton_deployments"]?.integer ?? 0
            let repairs = reply.result["proton_file_repairs"]?.integer ?? 0
            workflowLog(taskID, "Proton: \(configurationAction), mapping writes \(writes), deployments \(deployments), file repairs \(repairs)")
        }
        graphicsStage = nil
        environmentWorkflow.evidence.merge(reply.result) { _, value in value }
        if let verifiedTool = reply.result["tool"]?.text, !verifiedTool.isEmpty {
            steamCompatibility["tool"] = .string(verifiedTool)
        }
        checkFXEnvironmentChanged = checkFXEnvironmentChanged || reply.result["legacy_graphics_restored"]?.boolean == true
            || ["compat_tool_writes", "proton_deployments", "proton_file_repairs"].contains {
            (reply.result[$0]?.integer ?? 0) > 0
        }
        if let revision = reply.result["configuration_revision"]?.integer {
            workflowLog(taskID, "DX11 configuration revision \(revision): \(reply.result["configuration_action"]?.text ?? "verified")")
        }
        if launch {
            dxmtProcess = reply.result["renderer"]?.text == "dxmt_confirmed" ? reply.result["renderer_process"]?.text : nil
            graphicsRuntimeVerified = dxmtProcess != nil
            launchSession.complete(reply.result, at: reply.observedAt)
            recordLaunch()
            guard reply.result["game_process_detected"]?.boolean == true else { throw ErrorState("GAME_LAUNCH_FAILED") }
        }
    }

    #if DEBUG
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
            graphicsTarget = CompatibilityTool.protonFX.rawValue
            graphicsSwitching = true
            graphicsStage = scenario == "switch-login" ? "WaitingForSteamOSLogin" : "DownloadingProtonFX"
            graphicsFraction = scenario == "switch-download" ? 0.56 : nil
            environmentWorkflow = EnvironmentWorkflow(phase: .connecting)
            selection = .dashboard
        } else if scenario == "network-ipv4" || scenario == "network-ipv6" {
            jeGraphicsPreference = .init(dxmtRequested: true, source: .userSelected)
            hostNetwork.configureProbeFixture(ipv6Only: scenario == "network-ipv6")
            selection = .dashboard
        } else if scenario == "dx11-migration" {
            graphicsStage = "UpdatingDX11Configuration"
            environmentWorkflow = EnvironmentWorkflow(phase: .deploying, completedSteps: 3, launchesGame: true)
            selection = .dashboard
        } else if scenario == "completion" || scenario == "failure" {
            let root = "/ui-preview-fixture/FX.app"
            let boot = "ui-preview-fixture-boot"
            fxSelection.reconcile([["path": .string(root), "identity_valid": .bool(true), "structure": .string("metadata_valid")]], incomplete: false)
            runtimeRoot = root
            try? credentials.bindGuest(boot)
            let snapshot = DeploymentSnapshot(target: "fixture", boot: boot, revision: "fixture", fxVersion: "fixture", osVersion: "fixture", architecture: "aarch64", steamRunning: false, gameRunning: false, freeBytes: 0,
                facts: scenario == "failure" ? ["fex_status": "repair", "fex_diagnostic_reason": "RF_BUNDLE_PAYLOAD_UNAVAILABLE"] : [:], values: [:])
            let operations = ["fex", "proton", "steam", "game"].map { component in
                DeploymentOperation(id: component, component: component, currentVersion: ["fex", "proton"].contains(component) ? "verified" : "present", targetVersion: "fixture", changes: [:], permission: "", estimatedBytes: 0, needsRestart: false, backupLocation: "", rollback: "", verification: "", requirement: .REQUIRED, blocked: scenario == "failure" && component == "fex" ? "ARTIFACT_UNAVAILABLE" : nil)
            }
            firstRunPlan = DeploymentPlan(id: UUID(), profileID: "fixture", profileVersion: 1, snapshot: snapshot, operations: operations)
            if scenario == "failure" {
                firstRunState = .Failed
                environmentWorkflow = EnvironmentWorkflow(phase: .failed, completedSteps: 3,
                    failure: ErrorState("ARTIFACT_UNAVAILABLE", details: ["component": .string("fex"), "diagnostic_reason": .string("RF_BUNDLE_PAYLOAD_UNAVAILABLE")]),
                    evidence: ["fx_runtime_repair_attempted": .bool(true), "fx_runtime_resource_source": .string("bundle-first")])
            } else {
                firstRunState = .Completed
                environmentWorkflow = EnvironmentWorkflow(phase: .completed, completedSteps: 5)
            }
            selection = .dashboard
        } else if scenario == "fx" || scenario.hasPrefix("fx-") {
            let fixtures: [[String: JSONValue]] = [
                ["path": .string("/ui-preview-fixture/One/FX Steam Launcher.app"), "name": .string("FX Steam Launcher"), "version": .string("1.9.9"), "identity_valid": .bool(true), "structure": .string("metadata_valid")],
                ["path": .string("/ui-preview-fixture/Two/FX Steam Launcher.app"), "name": .string("FX Steam Launcher"), "version": .string("1.9.9"), "identity_valid": .bool(true), "structure": .string("metadata_valid")],
                ["path": .string("/ui-preview-fixture/Three/FX Steam Launcher.app"), "name": .string("FX Steam Launcher"), "version": .string("1.9.8"), "identity_valid": .bool(true), "structure": .string("metadata_valid")]
            ]
            let count = ["fx", "fx-switch"].contains(scenario) ? 3 : min(5, max(0, Int(scenario.dropFirst(3)) ?? 1))
            let additional: [[String: JSONValue]] = (4...5).map { index in
                ["path": .string("/ui-preview-fixture/Archive/\(index)/FX Steam Launcher.app"),
                 "name": .string("FX Steam Launcher Archive \(index)"), "version": .string("1.9.8"),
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
    @Published var firstRunPlan: DeploymentPlan?
    @Published var firstRunState: DeploymentState = .NotChecked
    @Published var firstRunFEX: [String: JSONValue] = [:]
    @Published var firstRunFEXTicket: UUID?
    @Published var firstRunFEXRestore: UUID?
    @Published var firstRunReceipt: DeploymentReceipt?
    @Published var firstRunReceipts: [DeploymentReceipt] = []
    @Published var firstRunFailure: String?
    private var firstRunEventGeneration: UUID?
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

    private func retainReadyPlan(_ plan: DeploymentPlan, scope: String) {
        recentReadyPlan = plan.executable.isEmpty && plan.firstUnverifiedSetupOperation == nil
            ? (plan, scope, ProcessInfo.processInfo.systemUptime) : nil
    }

    func firstRunAction(_ method: String, receipt: UUID? = nil, selected: Set<String> = []) {
        guard !tasks.busy, canPrepareEnvironment else { return }
        recentReadyPlan = nil
        if method == "first_run_fex_install" { firstRunFEXRestore = receipt }
        let generation = UUID(); firstRunEventGeneration = generation
        let started = ProcessInfo.processInfo.systemUptime
        beginDiagnostic(generation, intent: method, launchesGame: false)
        workflowLog(generation, "\(method): started", operation: method, status: "started")
        let root = runtimeRoot, launch = fxSelection.launchParameters(runtimeRoot: runtimeRoot)
        let plan = firstRunPlan
        firstRunFailure = nil
        credentialIssue = nil
        firstRunState = method == "first_run_detect" || ["first_run_fex_audit", "first_run_fex_build"].contains(method) ? .Checking : method == "first_run_receipts" ? firstRunState : .AwaitingAuthorization
        tasks.start { [weak self] in
            guard let self else { return }
            do {
                var input = launch
                input["confirmed"] = .bool(true)
                if method != "first_run_receipts" {
                    let connection = try await self.credentialInput(launch)
                    self.bindDiagnosticEnvironment(generation, binding: connection.binding)
                    input.merge(connection.parameters) { _, value in value }
                }
                if method == "first_run_deploy", let plan {
                    input["deployment_plan"] = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(plan))
                    input["approved_steps"] = .array(plan.executable.map { .string($0.id) })
                    input["restart_vm_approved"] = .bool(plan.executable.contains { $0.needsRestart })
                    self.firstRunState = .Deploying
                }
                if let receipt { input["receipt_id"] = .string(receipt.uuidString); input["approved_steps"] = .array(selected.sorted().map { .string($0) }) }
                let revision = input["credential_revision"]?.text ?? ""
                let hostIdentity = input["credential_host_identity"]?.text ?? ""
                var credentialTarget = [root, revision, hostIdentity].joined(separator: "|")
                let authInput = input
                let requestCredentialTarget = credentialTarget
                let timeout: TimeInterval
                switch method {
                case "first_run_fex_build": timeout = 6500
                case "first_run_deploy": timeout = 1500
                default: timeout = method.hasPrefix("first_run_fex_") ? 400 : 180
                }
                let onEvent: @Sendable ([String: JSONValue]) -> Void = { [weak self] event in
                    Task { @MainActor in
                        guard let self else { return }
                        self.recordMeasurements(event, taskID: generation)
                        guard self.firstRunEventGeneration == generation else { return }
                        if event["kind"]?.text == "credential_status", event["status"]?.text == "authenticated",
                           let role = event["credential_kind"]?.text.flatMap(CredentialKind.init(rawValue:)), let value = authInput[role.bridgeField]?.text {
                            await self.credentials.authenticated(role, value: value, target: requestCredentialTarget)
                        }
                        if let raw = event["deployment_state"]?.text, let status = DeploymentState(rawValue: raw) { self.firstRunState = status }
                        if let raw = event["deployment_state"]?.text, DeploymentState(rawValue: raw) != nil {
                            self.workflowLog(generation, "\(method): \(raw)")
                        }
                        if event["kind"]?.text == "deployment_component", let component = event["component"]?.text,
                           ["fex", "proton", "steam", "tool", "launch", "vulkan"].contains(component),
                           let status = event["status"]?.text, ["running", "done", "failed", "deferred"].contains(status) {
                            self.workflowLog(generation, "\(component): \(status)", level: status == "failed" ? .error : status == "deferred" ? .warning : status == "done" ? .success : .info)
                        }
                    }
                }
                let reply = try await self.core.request(method, timeout: timeout, params: input, onEvent: onEvent)
                if let transition = reply.result["reboot_transition"]?.object {
                    guard method == "first_run_deploy", authInput["restart_vm_approved"]?.boolean == true,
                          let old = transition["from"]?.text, let new = transition["to"]?.text,
                          let identity = transition["host_identity"]?.text else { throw ErrorState("PROTOCOL_ERROR") }
                    let reboundTarget = [root, revision, identity].joined(separator: "|")
                    try self.credentials.acceptExpectedReboot(from: old, to: new, target: credentialTarget, reboundTarget: reboundTarget)
                    credentialTarget = reboundTarget
                }
                if reply.result["ssh_password_verified"]?.boolean == true, let value = authInput["password"]?.text {
                    await self.credentials.authenticated(.ssh, value: value, target: credentialTarget)
                }
                self.firstRunEventGeneration = nil
                if let review = reply.result["fex_audit"]?.object {
                    if let boot = reply.result["guest_boot"]?.text { try self.credentials.observeGuest(boot) }
                    self.firstRunFEX = review
                    self.firstRunFEXTicket = reply.result["fex_ticket"]?.text.flatMap(UUID.init(uuidString:))
                    self.firstRunFEXRestore = reply.result["fex_restore_ticket"]?.text.flatMap(UUID.init(uuidString:))
                    self.firstRunState = .NeedsConfiguration
                }
                if let value = reply.result["plan"] {
                    let plan = try JSONDecoder().decode(DeploymentPlan.self, from: JSONEncoder().encode(value))
                    try self.credentials.observeGuest(plan.snapshot.boot)
                    self.firstRunPlan = plan
                    self.retainReadyPlan(plan, scope: credentialTarget)
                    self.firstRunState = plan.detectionState
                }
                if let value = reply.result["receipt"] {
                    let receipt = try JSONDecoder().decode(DeploymentReceipt.self, from: JSONEncoder().encode(value))
                    self.firstRunReceipt = receipt; self.firstRunState = receipt.state; self.firstRunFailure = receipt.failure
                    self.firstRunPlan = nil // Every subsequent operation requires a fresh scan.
                }
                if let value = reply.result["next_plan"] {
                    let next = try JSONDecoder().decode(DeploymentPlan.self, from: JSONEncoder().encode(value))
                    try self.credentials.observeGuest(next.snapshot.boot)
                    self.firstRunPlan = next
                    self.retainReadyPlan(next, scope: credentialTarget)
                    if [.Completed, .NeedsConfiguration].contains(self.firstRunState) {
                        self.firstRunState = next.detectionState == .Ready ? .Completed : next.detectionState
                    }
                }
                if let value = reply.result["receipts"] { self.firstRunReceipts = try JSONDecoder().decode([DeploymentReceipt].self, from: JSONEncoder().encode(value)) }
                let reportPlan = reply.result["plan"] != nil || reply.result["next_plan"] != nil ? self.firstRunPlan : nil
                self.finishDiagnostic(generation, failure: self.firstRunFailure.map { ErrorState($0, method: method) },
                                      plan: reportPlan, evidence: reply.result)
                if self.firstRunFailure == nil {
                    self.workflowLog(generation, "\(method): completed (\(Int(max(0, ProcessInfo.processInfo.systemUptime - started)))s)",
                                     level: self.firstRunState == .Completed ? .success : .info)
                }
            } catch {
                self.firstRunEventGeneration = nil
                let code = (error as? ErrorState)?.code ?? (error as? CoreError)?.code ?? "DEPLOYMENT_FAILED"
                self.workflowLog(generation, "\(method): \(code) (\(Int(max(0, ProcessInfo.processInfo.systemUptime - started)))s)",
                                 level: code == "CANCELLED" ? .info : .error)
                self.finishDiagnostic(generation, failure: error as? ErrorState ?? ErrorState(code, method: method))
                self.firstRunFailure = code
                if method.hasPrefix("first_run_fex_"), let failure = error as? ErrorState {
                    self.firstRunFEX["error"] = .string(code)
                    self.firstRunFEX["summary"] = failure.details["summary"]
                }
                self.firstRunState = code == "RECOVERY_REQUIRED" ? .RecoveryRequired : .Failed
                if ["CREDENTIAL_SCOPE_CHANGED", "TARGET_CHANGED", "FX_IDENTITY_UNVERIFIED", "FX_ENTRY_MISMATCH"].contains(code) { self.clearSessionCredentials(); self.firstRunPlan = nil }
                self.handleCredentialFailure(ErrorState(code, method: method))
            }
        }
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
    var canCheckFXEnvironment: Bool { !tasks.busy && canPrepareEnvironment }

    func checkFXEnvironment() {
        guard canCheckFXEnvironment, !checkingFXEnvironment else { return }
        startEnvironmentWorkflow(launchGame: false, explicitCheck: true)
    }

    private func environmentProfile(at path: String) -> EnvironmentProfile? {
        let version = fxSelection.candidates.first { $0["path"]?.text == path }?["version"]?.text
        return try? EnvironmentProfile.bundled(forFXVersion: version)
    }

    private func savedToolIDs(_ selection: CompatibilityTool?) -> [String] {
        switch selection {
        case .protonFX: return [GuestService.protonFX]
        case .protonJE: return [GuestService.protonJEThin, GuestService.protonJE, ProtonJERelease.version]
        case nil: return []
        }
    }

    func environmentStatus(_ path: String) -> FXSelectionManager.EnvironmentStatus {
        guard let profile = environmentProfile(at: path) else { return .unverified }
        let current = path == runtimeRoot
        let tools: [String?] = current ? savedToolIDs(compatibilityTool).map(Optional.some) : [nil]
        let mode = current ? (effectiveDXMT ? GraphicsMode.dx11 : .dx12).rawValue : nil
        let states = tools.map { tool in
            fxSelection.environmentStatus(for: path, imageIdentity: current ? observedEnvironmentImage : nil,
                tool: tool, mode: mode, profileID: profile.id,
                currentGeneration: GuestMutationCoordinator.currentGeneration(forDiskFileIdentity:))
        }
        if states.contains(.configured) { return .configured }
        if states.contains(.incomplete) { return .incomplete }
        return states.isEmpty || states.contains(.unverified) ? .unverified : .notConfigured
    }

    private func configuredRecord(for root: String, image: String?, profile: EnvironmentProfile,
                                  tool: CompatibilityTool?, mode: GraphicsMode) -> FXSelectionManager.EnvironmentHistory? {
        savedToolIDs(tool).compactMap { id in
            fxSelection.configuredEnvironment(for: root, imageIdentity: image, tool: id,
                mode: mode.rawValue, profileID: profile.id,
                currentGeneration: GuestMutationCoordinator.currentGeneration(forDiskFileIdentity:))
        }.max { $0.checkedAt < $1.checkedAt }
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
        guard checkedFXEnvironmentTask == taskID, environmentWorkflow.phase == .completed else { return }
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
              dynamicBorderEnabled || backgroundParticlesEnabled || metalFXRequested else { return }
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
            // A racing startup snapshot can leave the initial host-only scan
            // without a result. Reuse its verified status after the lane drains.
            if let self, self.acceptsStartupGameObservation(root: root), self.selectedFXRunning == nil {
                await self.metalFXControlTask?.value
            }
            guard let self, self.acceptsStartupGameObservation(root: root),
                  self.selectedFXRunning == true,
                  FXDiscoveryService.isShallowApp(root, in: FXDiscoveryService.applicationsDirectories()),
                  self.dynamicBorderEnabled || self.backgroundParticlesEnabled || self.metalFXRequested,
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
                self.selectedFXRunning = true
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
        if !tasks.busy && !gameMaintenancePaused { restoreRememberedGraphicsUI() }
    }

    private func restoreRememberedGraphicsUI() {
        guard let profile = environmentProfile(at: runtimeRoot),
              let record = fxSelection.configuredEnvironment(for: runtimeRoot, profileID: profile.id,
                currentGeneration: GuestMutationCoordinator.currentGeneration(forDiskFileIdentity:)),
              steamTool == nil else { return }
        // A verified receipt may suggest the compatible tool. Its backend
        // is configuration history, not consent to change the JE preference.
        previewProtonFX = record.tool == GuestService.protonFX
    }
    func selectFX(_ path: String, userInitiated: Bool = false) {
        guard !tasks.busy, !gameMaintenancePaused else { return }
        if fxSelection.selectedPath != path {
            if userInitiated { InterfaceSound.shared.play(.select) }
            // Cancel the old instance's passive observer; it must not own the
            // new instance's state or stop the new observer from starting.
            stopFXConnectionObservation()
            clearSessionCredentials()
            credentialIssue = nil
            guiSnapshots = [:]
            performanceConfigurationState = PerformanceConfigurationState()
        }
        fxSelection.select(path)
        runtimeRoot = fxSelection.selectedPath ?? ""
        inspectedTarget = nil
        restoreRememberedGraphicsUI()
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
                metalFXActivation = nil
                observedEnvironmentImage = nil
                checkFXEnvironmentSuccessKey = nil
                stopFXConnectionObservation()
                clearSessionCredentials(); clearNetworkState(); guiSnapshots = [:]; performanceConfigurationState = PerformanceConfigurationState(); targetInspection = [:]; targetInspectionError = nil; inspectedTarget = nil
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
    var editedPerformance: [String: JSONValue] {
        get { performanceConfigurationState.edited }
        set { performanceConfigurationState.edited = newValue; performanceConfigurationState.preview = [:] }
    }
    @Published private(set) var performanceSnapshot: [String: JSONValue] = [:]
    @Published private(set) var guiRecords: [String: GUIOperationRecord] = [:]
    @Published private(set) var guiSnapshots: [String: [String: JSONValue]] = [:]
    @Published private(set) var sshConfiguration: [String: JSONValue] = [:]
    @Published private(set) var sshConnectionTarget: [String: JSONValue] = [:]
    @Published private(set) var operationResult: [String: JSONValue] = [:]
    @Published private(set) var operationError: ErrorState?
    @Published private(set) var operationEvents: [[String: JSONValue]] = []
    @Published private(set) var runtimeLogs: [[String: JSONValue]] = []
    @Published private(set) var launchSession = LaunchSession()
    private var operationGeneration = UUID()
    @Published var appearance = UserDefaults.standard.string(forKey: "NativeAppearance")
        .flatMap(Appearance.init(rawValue:)) ?? .dark {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "NativeAppearance") }
    }
    @Published private(set) var results: [String: [String: JSONValue]] = [:]
    @Published private(set) var observedAt: String?
    @Published private(set) var error: ErrorState?
    @Published private(set) var sessionLogs: [AppSessionLog] = []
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
    private func capturedFXAction(root: String) -> [String: JSONValue] {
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

    private func bindFXAction(_ captured: [String: JSONValue]) async throws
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
        if GUIAction(rawValue: method) != nil { guiSnapshots = [:] }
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
                        self.runtimeLogs.append(logEvent)
                        if self.runtimeLogs.count > 500 { self.runtimeLogs.removeFirst(self.runtimeLogs.count - 500) }
                        if self.operationEvents.count > 200 { self.operationEvents.removeFirst(self.operationEvents.count - 200) }
                    }
                }
                let reply = try await self.core.request(method, timeout: operationTimeout, params: input, onEvent: onEvent)
                if let action = GUIAction(rawValue: method), !action.accepts(reply.result) { throw ErrorState("PROTOCOL_ERROR", method: method) }
                if reply.result["fx_host_running"]?.boolean == false { self.guiSnapshots = [:] }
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
                    self.guiSnapshots = [:]; self.sshConnectionTarget = [:]
                    self.clearNetworkState()
                    self.firstRunPlan = nil; self.firstRunReceipt = nil; self.firstRunState = .NotChecked
                    self.sshConfiguration = try await self.core.request("read_configuration").result
                }
                self.operationResult = reply.result
                if method == "read_performance" { self.performanceSnapshot = reply.result }
                if ["performance_read", "performance_apply", "performance_restore"].contains(method), self.runtimeRoot == selectedRoot {
                    self.performanceConfigurationState.acceptSnapshot(reply.result)
                }
                if ["performance_preview", "performance_restore_preview"].contains(method), self.runtimeRoot == selectedRoot { self.performanceConfigurationState.acceptPreview(reply.result) }
                if GUIAction(rawValue: method) != nil, self.runtimeRoot == selectedRoot { self.guiSnapshots[method] = reply.result }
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
            InterfaceSound.shared.play(.gameLaunch)
            if fxSelection.selected != nil { startEnvironmentWorkflow(launchGame: true) }
            else { scanFX(); selection = .dashboard }
            return
        }
        // An explicit control click supplies consent; Core still verifies the target,
        // operation authorization, readiness and conflicting work independently.
        runOperation(action.rawValue, params: ["confirmed": .bool(true)], audibleResult: true)
    }
    var latestGUIEvidence: [String: JSONValue] {
        if environmentWorkflow.phase != .idle { return environmentWorkflow.evidence }
        return guiRecords.values.filter { $0.target == runtimeRoot && $0.status == .succeeded && guiSnapshots[$0.method] != nil }
            .max { $0.startedAt < $1.startedAt }.flatMap { guiSnapshots[$0.method] } ?? [:]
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
            runtimeLogs.append(["id": .string(UUID().uuidString), "at": .string(CoreClock.stamp(precise: true)),
                                "source": .string("Native action"), "level": .string(severity.rawValue),
                                "message": .string(credentials.redactor.text(text))])
            if runtimeLogs.count > 500 { runtimeLogs.removeFirst(runtimeLogs.count - 500) }
        }
    }
    private var pendingEnvironmentDestination: EnvironmentWorkflowDestination?
    @Published var environmentWorkflow = EnvironmentWorkflow()
    private var workflowPhaseStarted = ProcessInfo.processInfo.systemUptime
    private var workflowStarted = ProcessInfo.processInfo.systemUptime
    private var workflowEventIDs = Set<String>()
    private var workflowStageStarted: [String: TimeInterval] = [:]
    private var diagnosticTask: TaskDiagnosticRecord?
    private static let diagnosticClock: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private func beginDiagnostic(_ id: UUID, intent: String, launchesGame: Bool,
                                 requestedGraphics: GraphicsMode? = nil, requestedTool: CompatibilityTool? = nil) {
        let candidate = fxSelection.selected
        let bundle = fxSelection.selectedPath.flatMap { Bundle(url: URL(fileURLWithPath: $0)) }
        let build = bundle?.object(forInfoDictionaryKey: "SteamacGitCommit") as? String
            ?? bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        let tool = requestedTool ?? compatibilityTool
        let graphics = tool == .protonFX ? GraphicsMode.dx11 : requestedGraphics ?? graphicsChoice
        var metadata: [String: JSONValue] = [
            "fx_instance": candidate?["name"] ?? .null,
            "fx_version": candidate?["version"] ?? .null,
            "fx_build": build.map(JSONValue.string) ?? .null,
            "proton_requested": tool.map { JSONValue.string($0.rawValue) } ?? .null,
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
                               startAt: Self.diagnosticClock.string(from: Date()), metadata: metadata)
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
        if let plan {
            task.metadata["profile"] = .string(plan.profileID)
            task.metadata["steamos_version"] = .string(plan.snapshot.osVersion)
            task.metadata["environment"] = .string(plan.detectionState.rawValue)
            if let tool = plan.snapshot.values["tool"] { task.metadata["proton_observed"] = .string(tool) }
            task.componentChecks = plan.operations.map { op in
                let status: TaskDiagnosticRecord.Evidence
                if op.advisory { status = .notApplicable }
                else if plan.setupObservationVerified(op) { status = .passed }
                else { status = .unverified }
                return ["component": .string(op.component), "status": .string(status.rawValue),
                        "reason": op.blocked.map(JSONValue.string) ?? .null,
                        "observed_version": .string(op.currentVersion), "target_version": .string(op.targetVersion)]
            }
            let allowedFacts = ["os_build", "kernel", "guest_cpus", "guest_mem_kib", "fex_release",
                                "fex_executable_sha256", "fex_tree", "proton_manifest", "runtime_build",
                                "runtime_version", "steam_runtime_build", "steam_runtime_version", "vulkan", "kosmickrisp", "network"]
            task.technicalEvidence.merge(plan.snapshot.facts.filter { allowedFacts.contains($0.key) }.mapValues(JSONValue.string)) { _, value in value }
        }
        let allowedEvidence = ["renderer", "dxmt_modules_loaded", "actual_graphics_argument", "d3d_feature_level",
                               "wmtr_drawables", "wmtr_sha256", "dxmt_d3d11_sha256", "dxmt_winemetal_sha256",
                               "taa", "audio_profile", "audio_restore", "game_process_detected", "steam_running",
                               "ssh_connected", "guest_ready", "steamos_session_ready", "steam_login_ready",
                               "game_launch_command_succeeded", "proton_reason", "proton_repair", "proton_expected",
                               "proton_actual", "configuration_action", "compat_tool_writes", "proton_deployments",
                               "proton_file_repairs", "wmtr_connection_observed", "render_device_lost", "wine_exception"]
        task.technicalEvidence.merge(evidence.filter { allowedEvidence.contains($0.key) }) { _, value in value }
        if let actual = evidence["tool"] ?? evidence["compatibility_tool"] { task.metadata["proton_observed"] = actual }
        if let version = evidence["runtime_version"] ?? evidence["proton_version"] { task.metadata["proton_version"] = version }
        if let applied = evidence["graphics_mode"], evidence["state"]?.text == "configured" || evidence["state"]?.text == "restored" {
            task.metadata["graphics_applied"] = applied
        }
        if let renderer = evidence["renderer"] { task.metadata["renderer_observed"] = renderer }
        if evidence["ssh_connected"]?.boolean == true { task.observations["SSH"] = .passed }
        if evidence["steamos_session_ready"]?.boolean == true { task.observations["SteamOS user session"] = .passed }
        if evidence["steam_login_ready"]?.boolean == true { task.observations["Steam login"] = .passed }
        if evidence["steam_running"]?.boolean == true { task.observations["Steam process"] = .passed }
        if evidence["fx_host_running"]?.boolean == true { task.observations["FX host"] = .passed }
        if evidence["game_process_detected"]?.boolean == true { task.observations["Game process"] = .passed }
        let allow = ["reason", "diagnostic_reason", "summary", "stage", "component", "exit_code", "steam_exit_code",
                     "status", "recovery", "recovery_reason", "recovery_code", "original_code", "timeout_ms", "expected", "actual"]
        let safe = failure.map { error in
            ErrorState(error.code, method: error.method,
                       details: credentials.redactor.diagnostic(error.details.filter { allow.contains($0.key) }))
        }
        let at = Self.diagnosticClock.string(from: Date())
        task.finish(safe, fallbackStage: stage, at: at, uptime: ProcessInfo.processInfo.systemUptime)
        diagnosticTask = task
        let result = [task.result, safe?.code, safe?.details["reason"]?.text ?? safe?.details["diagnostic_reason"]?.text]
            .compactMap { $0 }.joined(separator: " · ")
        workflowLog(id, result, level: safe == nil ? .success : safe?.code == "CANCELLED" ? .info : .error, at: at,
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
            "at": .string(at ?? Self.diagnosticClock.string(from: Date())), "source": .string("Workflow"),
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
        runtimeLogs.append(row)
        if runtimeLogs.count > 500 { runtimeLogs.removeFirst(runtimeLogs.count - 500) }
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
        if let raw = event["fxfg_activation_phase"]?.text,
           let phase = FXFGRuntime.ActivationPhase(rawValue: raw) {
            // The workflow logger otherwise drops informational Core events.
            // Only surface a known phase; never copy arbitrary event text.
            workflowLog(taskID, "MetalFX activation: \(phase.rawValue)", at: at, operation: method)
            if metalFXRequested && environmentWorkflow.launchesGame && metalFXActivation?.failed != true && metalFXRuntimeState != .running {
                metalFXActivation = FXGamePerformance.FrameGeneration.activation(phase.rawValue)
            }
        } else if let stage = event["graphics_stage"]?.text {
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

    private func applyCompatible(_ action: String, launch: Bool, input: [String: JSONValue], taskID: UUID,
                                 connectionRequest: [String: JSONValue], connection: CredentialInput,
                                 finishWorkflow: Bool = true) async throws
        -> (applied: Bool, input: [String: JSONValue], connection: CredentialInput) {
        var params = input
        params["compatible_action"] = .string(action)
        params["graphics_launch"] = .bool(launch)
        if launch { launchSession.begin(root: runtimeRoot, taskID: taskID) }
        let onEvent: @Sendable ([String: JSONValue]) -> Void = { [weak self] event in
            Task { @MainActor in
                guard let self, self.environmentWorkflow.taskID == taskID else { return }
                self.consumeGraphicsProgress(event)
                self.recordMeasurements(event, taskID: taskID)
                self.workflowEvent(event, taskID: taskID, operation: "compatible_apply")
                if launch { self.consumeLaunchEvent(event) }
            }
        }
        let (reply, usedParams, rebound) = try await requestLaunchRebindingBeforeDispatch("compatible_apply", timeout: 1_050,
            params: params, launch: connectionRequest, previous: connection, onEvent: onEvent)
        await recordGraphicsCredentialSuccess(reply, parameters: usedParams, connection: rebound ?? connection)
        try bindGraphicsReboot(reply.result, input: usedParams)
        if reply.result["state"]?.text == "other_tool" {
            return (false, usedParams.filter { $0.key != "compatible_action" && $0.key != "graphics_launch" }, rebound ?? connection)
        }
        guard reply.result["state"]?.text == "configured", let tool = reply.result["tool"]?.text else {
            throw ErrorState("GRAPHICS_TRANSACTION_FAILED")
        }
        steamCompatibility["tool"] = .string(tool)
        let compatible = tool == GuestService.protonFX
        steamCompatibility["fx_applied"] = .bool(compatible)
        if compatible {
            steamCompatibility["fx_version"] = reply.result["runtime_version"]
            steamCompatibility["fx_installed"] = .bool(true)
            steamCompatibility["fx_rollback_available"] = reply.result["rollback_available"]
            checkProtonFXUpdate()
        }
        previewProtonFX = false
        graphicsStage = nil
        environmentWorkflow.evidence.merge(reply.result) { _, current in current }
        if launch {
            dxmtProcess = reply.result["renderer"]?.text == "dxmt_confirmed" ? reply.result["renderer_process"]?.text : nil
            graphicsRuntimeVerified = dxmtProcess != nil
            launchSession.complete(reply.result, at: reply.observedAt)
            recordLaunch()
            guard reply.result["game_process_detected"]?.boolean == true else { throw ErrorState("GAME_LAUNCH_FAILED") }
        }
        if finishWorkflow {
            environmentWorkflow.completedSteps = launch ? 6 : 5
            environmentWorkflow.phase = .completed
            firstRunState = .Completed
        }
        return (true, usedParams, rebound ?? connection)
    }

    func startEnvironmentWorkflow(launchGame: Bool, restoreTool: Bool = false,
                                  compatibilitySelection: CompatibilityTool? = nil, compatibleMaintenance: String? = nil,
                                  modeChange: GraphicsMode? = nil, explicitCheck: Bool = false) {
        guard !tasks.busy, !gameMaintenancePaused, !launchGame || canStartDashboardGame else { return }
        guard fxSelection.selected != nil else {
            scanFX(workflow: launchGame ? .game : .setup)
            return
        }
        credentialIssue = nil
        environmentWorkflow = EnvironmentWorkflow(phase: .startingFX, launchesGame: launchGame)
        let taskID = environmentWorkflow.taskID
        let intent = modeChange != nil ? "apply_graphics" : compatibilitySelection != nil || compatibleMaintenance != nil ? "select_proton"
            : explicitCheck ? "check_environment" : launchGame ? "launch_game" : "configure_environment"
        beginDiagnostic(taskID, intent: intent, launchesGame: launchGame, requestedGraphics: modeChange, requestedTool: compatibilitySelection)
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
        firstRunPlan = nil
        if launchGame {
            if metalFXRequested {
                metalFXActivation = nil
                metalFXRuntimeState = nil
                metalFXTargetAdmitted = false
            }
            launchSession = LaunchSession()
        }
        let root = runtimeRoot
        let captured = capturedFXAction(root: root)
        graphicsSwitching = compatibilitySelection != nil || modeChange != nil || compatibleMaintenance != nil
        retryGraphicsSelection = compatibilitySelection
        retryGraphicsMode = modeChange
        graphicsTarget = compatibilitySelection?.rawValue ?? modeChange.map { $0 == .dx11 ? "DirectX 11" : "DirectX 12" }
        if compatibleMaintenance != nil { graphicsTarget = CompatibilityTool.protonFX.rawValue }
        graphicsStage = "StartingFX"
        graphicsFraction = nil
        graphicsError = nil
        resetGraphicsObservation()
        tasks.start { [weak self] in
            guard let self else { return }
            defer {
                if self.environmentWorkflow.phase == .completed {
                    self.finishDiagnostic(taskID, plan: self.firstRunPlan, evidence: self.environmentWorkflow.evidence)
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
                    case .completed: InterfaceSound.shared.finish(taskID: taskID, succeeded: true)
                    case .failed: InterfaceSound.shared.finish(taskID: taskID, succeeded: false)
                    default: break
                    }
                }
                self.checkingFXEnvironment = false
                if explicitCheck { self.finishFXEnvironmentFeedback(taskID: taskID) }
                self.graphicsSwitching = false
                self.graphicsStage = nil
                self.graphicsFraction = nil
                if self.environmentWorkflow.phase == .completed { self.graphicsRecoveryRequired = false }
                // A user-initiated launch/check may start observation. Mere
                // startup metadata discovery never authenticates to a Guest.
                self.observeFXConnection()
            }
            var resumeGraphics = self.graphicsHasTransaction
            var mutationMayHaveStarted = false
            var verifiedChoiceScope: String?
            var automaticSelectionScope: String?
            var applyingPendingTool = false
            var applyingJEMode = false
            var requestedMode = modeChange ?? self.graphicsChoice
            var pendingMode: GraphicsMode?
            do {
                let bound = try await self.bindFXAction(captured)
                let launch = bound.parameters
                // A disk preference can be an alias. Use this preflight's proof,
                // never the UI's path-derived scope, to select or replay intent.
                guard let capturedScope = self.graphicsChoiceScope(fx: launch["expected_fx_file"]?.text,
                                                                    stamp: launch["expected_disk_stamp"]?.text) else {
                    throw ErrorState("FX_IDENTITY_UNVERIFIED", details: ["reason": .string("selected_image_unavailable")])
                }
                let profile = self.environmentProfile(at: root)
                let sameObservedImage = self.observedEnvironmentImage == bound.imageIdentity
                let verifiedFXPreview = self.previewProtonFX && profile.flatMap {
                    self.configuredRecord(for: root, image: bound.imageIdentity, profile: $0, tool: .protonFX, mode: .dx11)
                } != nil
                if launchGame && self.metalFXRequested && self.metalFXPendingScope == nil &&
                    self.compatibilityTool(for: capturedScope, useObservedTool: sameObservedImage || verifiedFXPreview) != .protonFX {
                    if (try? await self.supportsBundledMetalFX(launch)) == true {
                        self.metalFXPendingScope = capturedScope
                    } else {
                        self.setMetalFXPreference(false)
                        self.metalFXActivation = .componentFailed
                    }
                }
                if launchGame && self.metalFXRequested && self.metalFXPendingScope == capturedScope {
                    automaticSelectionScope = capturedScope
                }
                let requestedTool = compatibilitySelection ?? self.compatibilityTool(for: capturedScope,
                    useObservedTool: sameObservedImage || verifiedFXPreview)
                let scopedMode = self.pendingJEModeByEnvironment[capturedScope].flatMap(GraphicsMode.init(rawValue:))
                requestedMode = requestedTool == .protonFX ? .dx11
                    : (modeChange ?? scopedMode ?? (self.jeGraphicsPreference.dxmtRequested ? .dx11 : .dx12))
                let pendingTool: CompatibilityTool? = automaticSelectionScope != nil ? .protonFX : launchGame
                    ? self.pendingToolByEnvironment[capturedScope].flatMap(CompatibilityTool.init(rawValue:)) : nil
                pendingMode = launchGame && requestedTool == .protonJE ? scopedMode : nil
                let rememberedBeforeBoot = launchGame && !restoreTool && pendingTool == nil && pendingMode == nil
                    ? profile.flatMap { self.configuredRecord(for: root, image: bound.imageIdentity, profile: $0,
                                                        tool: requestedTool, mode: requestedMode) } : nil
                var startArmedFX = false
                if rememberedBeforeBoot == nil {
                    let transaction = try await self.readGraphicsTransaction()
                    if launchGame, transaction.present && !transaction.armed {
                        throw ErrorState("GRAPHICS_RECOVERY_REQUIRED")
                    }
                    resumeGraphics = launchGame
                        ? requestedTool == .protonJE && requestedMode == .dx11 && transaction.armed && pendingTool == nil
                        : transaction.present
                    startArmedFX = launchGame && resumeGraphics
                }
                try Task.checkCancellation()
                var input = launch
                input["runtime_root"] = .string(root)
                input["confirmed"] = .bool(true)
                if launchGame, let requestedTool {
                    input["requested_launch_tools"] = .array(self.savedToolIDs(requestedTool).map(JSONValue.string))
                    input["requested_launch_graphics"] = .string(requestedMode.rawValue)
                }
                if !resumeGraphics || startArmedFX {
                    // Cold start first. Resolve credentials against the actual worker,
                    // open disk and forward rather than the stopped instance.
                    if let remembered = rememberedBeforeBoot, [GuestService.protonJE, GuestService.protonJEThin, GuestService.protonFX].contains(remembered.tool),
                       remembered.mode == GraphicsMode.dx11.rawValue,
                       let generation = remembered.mutationGeneration {
                        input["graphics_mode"] = .string(remembered.mode)
                        input["configured_tool"] = .string(remembered.tool)
                        input["configured_image"] = .string(remembered.imageIdentity)
                        input["configured_mutation_generation"] = .string(generation)
                    }
                    var bootInput = input
                    if startArmedFX {
                        // The JE probe can otherwise boot FX and return other_tool
                        // without rebinding the stopped host's credential scope.
                        bootInput["resume_armed_graphics"] = .bool(true)
                    }
                    let fx = try await self.core.request("start_fx", timeout: 180, params: bootInput)
                    self.environmentWorkflow.evidence = fx.result
                }
                try Task.checkCancellation()
                self.environmentWorkflow.completedSteps = 1
                self.workflowPhase(.connecting)
                self.graphicsStage = "ConnectingSteamOS"
                var credentialQuery = launch
                if resumeGraphics && !startArmedFX { credentialQuery["observe_only"] = .bool(true) }
                else if launchGame || explicitCheck {
                    // An explicit check can cold-boot FX too. Wait for the
                    // captured disk and its owned forward before reading credentials.
                    credentialQuery["await_launch_ssh"] = .bool(true)
                }
                var connection = try await self.credentialInput(credentialQuery)
                self.bindDiagnosticEnvironment(taskID, binding: connection.binding)
                verifiedChoiceScope = self.graphicsChoiceScope(fx: captured["expected_fx_file"]?.text,
                                                                stamp: connection.binding["disk_stamp"]?.text)
                if launchGame {
                    guard verifiedChoiceScope == capturedScope,
                          connection.binding["ssh_image_identity"]?.text == bound.imageIdentity else {
                        throw ErrorState("TARGET_CHANGED", details: ["reason": .string("selected_image_file_changed")])
                    }
                    if automaticSelectionScope == nil, let scope = verifiedChoiceScope, let requestedTool { self.launchToolAnchor[scope] = requestedTool }
                }
                if launchGame, requestedTool == .protonJE, let scope = verifiedChoiceScope,
                   self.rolledBackJEModeByEnvironment[scope] == requestedMode.rawValue {
                    throw ErrorState("GRAPHICS_RECOVERY_REQUIRED", details: ["recovery": .string("restored")])
                }
                input.merge(connection.parameters) { _, value in value }
                var revision = connection.revision
                var identity = connection.identity, target = connection.scope
                // Never let launch-time metadata fall into the ordinary repair route.
                for key in ["configured_image", "configured_tool", "configured_mutation_generation", "graphics_mode"] {
                    input.removeValue(forKey: key)
                }
                let remembered = rememberedBeforeBoot ?? (launchGame && !restoreTool && !resumeGraphics && pendingTool == nil && pendingMode == nil
                    ? profile.flatMap { self.configuredRecord(for: root,
                        image: connection.binding["ssh_image_identity"]?.text, profile: $0,
                        tool: requestedTool, mode: requestedMode) } : nil)
                var triedConfiguredLaunch = false
                // A saved DX11 receipt can select the boot path, but cannot
                // attest the current Prefix. Route the bundled tool through
                // fx_verify before dispatch, including passthrough launches.
                if let remembered, !(remembered.tool == GuestService.protonFX &&
                                    (FXFGRuntime.requested || FXFGRuntime.usesUnifiedPackage(fx: URL(fileURLWithPath: root)))) {
                    guard let generation = remembered.mutationGeneration,
                          remembered.imageIdentity == connection.binding["ssh_image_identity"]?.text,
                          remembered.diskFileIdentity == connection.binding["disk_file_identity"]?.text else {
                        throw ErrorState("TARGET_CHANGED")
                    }
                    triedConfiguredLaunch = true
                    var fastInput = input
                    fastInput["configured_image"] = .string(remembered.imageIdentity)
                    fastInput["configured_tool"] = .string(remembered.tool)
                    fastInput["configured_mutation_generation"] = .string(generation)
                    fastInput["graphics_mode"] = .string(remembered.mode)
                    self.recordCheckReuse("configured_image_history_no_maintenance")
                    do {
                        try await self.dispatchAlreadyConfigured(fastInput, launch: credentialQuery, connection: connection,
                                                                 root: root, taskID: taskID)
                        return
                    } catch let failure as ErrorState where requestedTool == .protonJE && Self.canRevalidateManagedLaunch(failure) {
                        self.rememberEnvironment(connection.binding, root: root, tool: remembered.tool,
                                                 mode: requestedMode, result: .incomplete)
                        resumeGraphics = false
                        connection = try await self.prepareLaunchRevalidation(credentialQuery, previous: connection, taskID: taskID)
                        for key in ["password", "passphrase", "sudo_password", "credential_guest_boot"] { input.removeValue(forKey: key) }
                        input.merge(connection.parameters) { _, value in value }
                        (revision, identity, target) = (connection.revision, connection.identity, connection.scope)
                    }
                }
                if explicitCheck {
                    // Auto uses the live Steam mapping. A stale receipt never selects a tool.
                    let probe = try await self.applyCompatible("fx_auto", launch: false, input: input, taskID: taskID,
                                                              connectionRequest: credentialQuery, connection: connection)
                    if probe.applied {
                        self.rememberEnvironment(probe.connection.binding, root: root, tool: GuestService.protonFX, mode: .dx11)
                        return
                    }
                    (input, connection) = (probe.input, probe.connection)
                    (revision, identity, target) = (connection.revision, connection.identity, connection.scope)
                }
                if let compatibleMaintenance {
                    mutationMayHaveStarted = true
                    _ = try await self.applyCompatible(compatibleMaintenance, launch: false, input: input, taskID: taskID,
                                                       connectionRequest: credentialQuery, connection: connection)
                    return
                }
                if let selection = compatibilitySelection, modeChange == nil {
                    mutationMayHaveStarted = true
                    let result = try await self.applyCompatible(selection == .protonFX ? "fx_select" : "je_select",
                                                       launch: false, input: input, taskID: taskID,
                                                       connectionRequest: credentialQuery, connection: connection)
                    if result.applied, let scope = verifiedChoiceScope,
                       let tool = self.environmentWorkflow.evidence["tool"]?.text,
                       self.savedToolIDs(selection).contains(tool) {
                        self.rememberExplicitTool(selection, scope: scope)
                        self.setPendingTool(nil, scope: scope)
                    }
                    if result.applied && selection == .protonFX {
                        self.rememberEnvironment(result.connection.binding, root: root, tool: GuestService.protonFX, mode: .dx11)
                    } else if result.applied {
                        let tool = self.environmentWorkflow.evidence["tool"]?.text
                        let confirmedVulkan = self.environmentWorkflow.evidence["je_configured_mode"]?.text == GraphicsMode.dx12.rawValue
                        let mode: GraphicsMode?
                        if let tool, self.savedToolIDs(.protonJE).contains(tool), confirmedVulkan {
                            mode = .dx12
                            self.rememberEnvironment(result.connection.binding, root: root, tool: tool, mode: .dx12)
                        } else {
                            mode = nil
                        }
                        self.graphicsConfigured = mode
                        // A successful tool handoff is not a second mode
                        // mutation. Keep the saved JE target pending unless
                        // the existing workflow confirmed that exact mode.
                        self.restoredJEModePending = self.compatibilityTool == .protonJE && mode != requestedMode
                    }
                    return
                }
                if let pendingTool = pendingTool ?? (modeChange == .dx12 ? compatibilitySelection : nil),
                   let scope = verifiedChoiceScope {
                    applyingPendingTool = true
                    mutationMayHaveStarted = true
                    let result = try await self.applyCompatible(pendingTool == .protonFX ? "fx_select" : "je_select",
                        launch: false, input: input, taskID: taskID, connectionRequest: credentialQuery,
                        connection: connection, finishWorkflow: false)
                    guard result.applied, let tool = self.environmentWorkflow.evidence["tool"]?.text,
                          self.savedToolIDs(pendingTool).contains(tool) else {
                        throw ErrorState("COMPATIBILITY_CHECK_FAILED", details: ["reason": .string("requested_launch_tool_changed")])
                    }
                    self.rememberExplicitTool(pendingTool, scope: scope)
                    self.setPendingTool(nil, scope: scope)
                    if automaticSelectionScope == scope {
                        self.metalFXPendingScope = nil
                        automaticSelectionScope = nil
                    }
                    applyingPendingTool = false
                    // A completed handoff can reboot FX; fetch the new trusted endpoint
                    // rather than transporting the pre-switch credential binding.
                    connection = try await self.credentialInput(credentialQuery)
                    guard connection.binding["disk_file_identity"] == result.connection.binding["disk_file_identity"],
                          connection.binding["ssh_image_identity"] == result.connection.binding["ssh_image_identity"] else {
                        throw ErrorState("TARGET_CHANGED")
                    }
                    for key in ["password", "passphrase", "sudo_password", "credential_guest_boot"] { input.removeValue(forKey: key) }
                    input.merge(connection.parameters) { _, value in value }
                    (revision, identity, target) = (connection.revision, connection.identity, connection.scope)
                }
                if launchGame, requestedTool == .protonFX {
                    mutationMayHaveStarted = false
                    let probe = try await self.applyCompatible("fx_verify", launch: true, input: input, taskID: taskID,
                                                              connectionRequest: credentialQuery, connection: connection)
                    guard probe.applied else {
                        throw ErrorState("COMPATIBILITY_CHECK_FAILED", details: ["reason": .string("requested_launch_tool_changed")])
                    }
                    self.rememberEnvironment(probe.connection.binding, root: root, tool: GuestService.protonFX, mode: .dx11)
                    return
                }
                if resumeGraphics || modeChange == .dx12 || pendingMode != nil {
                    applyingJEMode = true
                    mutationMayHaveStarted = true
                    try await self.applyGraphics(requestedMode, launch: launchGame, input: input, taskID: taskID, restoreTool: restoreTool,
                                                 connectionRequest: credentialQuery, connection: connection)
                    if let savedMode = modeChange ?? pendingMode {
                        self.saveGraphicsChoice(savedMode)
                        if let scope = verifiedChoiceScope {
                            self.setPendingJEMode(nil, scope: scope)
                            self.setRolledBackJEMode(nil, scope: scope)
                        }
                    }
                    if requestedMode == .dx11, !self.graphicsPreservedTool,
                       let tool = self.environmentWorkflow.evidence["tool"]?.text,
                       [GuestService.protonJE, GuestService.protonJEThin].contains(tool) {
                        self.rememberEnvironment(connection.binding, root: root, tool: tool, mode: .dx11)
                    } else if requestedMode == .dx12, !self.graphicsPreservedTool,
                              let tool = self.environmentWorkflow.evidence["tool"]?.text {
                        self.rememberEnvironment(connection.binding, root: root, tool: tool, mode: .dx12)
                    }
                    self.environmentWorkflow.completedSteps = launchGame ? 6 : 5
                    self.environmentWorkflow.phase = .completed
                    self.firstRunState = .Completed
                    return
                }
                if launchGame, !triedConfiguredLaunch, requestedTool == .protonJE, pendingTool == nil,
                   let image = connection.binding["ssh_image_identity"]?.text,
                   let disk = connection.binding["disk_file_identity"]?.text,
                   let historical = self.fxSelection.lastEnvironment(for: root, imageIdentity: image, profileID: profile?.id),
                   historical.diskFileIdentity == disk {
                    // The old generation is not permission to redeploy. Try a
                    // live, read-only check of the requested tool/backend and
                    // dispatch only if those still match.
                    do {
                        try await self.dispatchAlreadyConfigured(input, launch: credentialQuery, connection: connection,
                                                                 root: root, taskID: taskID)
                        return
                    } catch let failure as ErrorState where Self.canRevalidateManagedLaunch(failure) {
                        connection = try await self.prepareLaunchRevalidation(credentialQuery, previous: connection, taskID: taskID)
                        for key in ["password", "passphrase", "sudo_password", "credential_guest_boot"] { input.removeValue(forKey: key) }
                        input.merge(connection.parameters) { _, value in value }
                        (revision, identity, target) = (connection.revision, connection.identity, connection.scope)
                    }
                }
                self.workflowPhase(.detecting)
                self.graphicsStage = "CheckingComponents"
                var raw: JSONValue
                var plan: DeploymentPlan
                if !launchGame, !explicitCheck, let recent = self.recentReadyPlan, recent.scope == target,
                   recent.plan.snapshot.boot == connection.binding["guest_boot"]?.text,
                   ProcessInfo.processInfo.systemUptime - recent.observed < 30 {
                    plan = recent.plan
                    raw = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(plan))
                    self.recordCheckReuse("verified_environment_same_boot")
                } else {
                    let detected: CoreReply
                    if (launchGame || explicitCheck) && !resumeGraphics {
                        let (reply, used, rebound) = try await self.requestLaunchRebindingBeforeDispatch("first_run_detect",
                            timeout: 240, params: input, launch: credentialQuery, previous: connection,
                            onEvent: self.workflowMeasurements(taskID))
                        detected = reply
                        input = used
                        if let rebound {
                            connection = rebound
                            target = connection.scope
                            identity = connection.identity
                        }
                    } else {
                        detected = try await self.core.request("first_run_detect", timeout: 240, params: input,
                                                              onEvent: self.workflowMeasurements(taskID))
                    }
                    guard let report = detected.result["plan"] else { throw ErrorState("PROTOCOL_ERROR") }
                    raw = report
                    self.environmentWorkflow.evidence.merge(detected.result.filter { $0.key.hasPrefix("guest_mutation_") }) { _, value in value }
                    plan = try JSONDecoder().decode(DeploymentPlan.self, from: JSONEncoder().encode(raw))
                    if detected.result["ssh_password_verified"]?.boolean == true, let password = input["password"]?.text {
                        await self.credentials.authenticated(.ssh, value: password, target: target)
                    }
                }
                if launchGame, let blocker = plan.observedMissingGameBlocker {
                    self.firstRunPlan = plan
                    throw ErrorState(blocker.blocked ?? "GAME_INSTALL_REQUIRED", details: ["component": .string("game")])
                }
                self.graphicsStage = "PreparingEnvironment"
                if let observedTool = plan.snapshot.values["tool"], !observedTool.isEmpty {
                    if launchGame, let requestedTool, !self.savedToolIDs(requestedTool).contains(observedTool) {
                        throw ErrorState("COMPATIBILITY_CHECK_FAILED", details: ["reason": .string("requested_launch_tool_changed")])
                    }
                    if observedTool == GuestService.protonFX {
                        steamCompatibility["tool"] = .string(GuestService.protonFX)
                        throw ErrorState("PROTON_FX_HANDOFF_REQUIRED")
                    }
                }
                let boot = plan.snapshot.boot
                try self.credentials.observeGuest(boot)
                input["credential_guest_boot"] = .string(boot)
                self.environmentWorkflow.evidence["ssh_connected"] = .bool(true)
                self.environmentWorkflow.evidence["guest_ready"] = .bool(true)
                self.environmentWorkflow.completedSteps = 2
                let repairableFXReasons: Set<String> = [
                    "FEX_MISSING", "FEX_NOT_EXECUTABLE", "FEX_ARCHITECTURE",
                    "FEX_INTEGRATION_MISSING", "FEX_CHANGED", "FEX_INTEGRITY_FAILED",
                    "FEX_RUNTIME_FAILED", "FEX_DEPENDENCY_FAILED", "FEX_LOCAL_RUNTIME_MISSING",
                    "FEX_KNOWN_LAUNCH_INCOMPATIBILITY", "FEX_PROTON_INTEGRATED_UNVERIFIED",
                    "STEAM_RUNTIME_INCOMPATIBLE"
                ]
                if let repair = plan.operations.first(where: { $0.component == "fex" })?.blocked,
                   repairableFXReasons.contains(repair) {
                    self.firstRunPlan = plan
                    self.workflowPhase(.deploying)
                    self.workflowLog(taskID, "FX runtime: automatic repair started")
                    self.environmentWorkflow.evidence["fx_runtime_repair_attempted"] = .bool(true)
                    self.environmentWorkflow.evidence["fx_runtime_resource_source"] = .string("bundle-first")
                    input["credential_guest_boot"] = .string(boot)
                    let repairCredentials = input
                    let repaired = try await self.core.request("first_run_fex_repair", timeout: 6500, params: input) { [weak self] event in
                        if event["kind"]?.text == "credential_status", event["status"]?.text == "authenticated",
                           let role = event["credential_kind"]?.text.flatMap(CredentialKind.init(rawValue:)),
                           let value = repairCredentials[role.bridgeField]?.text {
                            Task { @MainActor in await self?.credentials.authenticated(role, value: value, target: target) }
                        }
                        Task { @MainActor in
                            guard let self, self.environmentWorkflow.taskID == taskID else { return }
                            self.recordMeasurements(event, taskID: taskID)
                            self.workflowEvent(event, taskID: taskID)
                        }
                    }
                    self.environmentWorkflow.evidence["fx_runtime_repair_attempted"] = repaired.result["repair_attempted"] ?? .bool(true)
                    self.environmentWorkflow.evidence["fx_runtime_resource_source"] = repaired.result["repair_source"] ?? .string("unknown")
                    self.environmentWorkflow.evidence["fx_runtime_verification"] = repaired.result["verification"] ?? .null
                    self.workflowLog(taskID, "FX runtime: automatic repair verified")
                    self.workflowPhase(.detecting)
                    let detected = try await self.core.request("first_run_detect", timeout: 240, params: input, onEvent: self.workflowMeasurements(taskID))
                    guard let refreshed = detected.result["plan"] else { throw ErrorState("PROTOCOL_ERROR") }
                    self.checkFXEnvironmentChanged = self.checkFXEnvironmentChanged || repaired.result["repair_attempted"]?.boolean == true
                    self.environmentWorkflow.evidence.merge(detected.result.filter { $0.key.hasPrefix("guest_mutation_") }) { _, value in value }
                    raw = refreshed
                    plan = try JSONDecoder().decode(DeploymentPlan.self, from: JSONEncoder().encode(raw))
                }
                self.firstRunPlan = plan
                for component in ["fex", "proton", "steam", "game"] {
                    if let operation = plan.operations.first(where: { $0.component == component }) {
                    self.workflowLog(taskID, "\(component == "fex" ? "FX runtime" : component): \(operation.detectionPassed ? "verified" : "unverified")")
                    }
                }
                self.environmentWorkflow.completedSteps = 3
                if let blocked = plan.operations.first(where: { $0.component == "fex" && $0.blocked != nil }) {
                    throw ErrorState(blocked.blocked ?? "FEX_RUNTIME_FAILED")
                }
                self.environmentWorkflow.evidence["steam_running"] = .bool(plan.snapshot.steamRunning)
                self.workflowPhase(.deploying)
                var verifiedPlan = plan
                let protonRepair = plan.executable.contains { $0.component == "proton" }
                if let proton = plan.operations.first(where: { $0.component == "proton" }),
                   protonRepair || proton.blocked != nil {
                    for key in ["reason", "path", "expected", "actual"] {
                        self.environmentWorkflow.evidence["proton_" + key] = plan.snapshot.facts["proton_" + key].map(JSONValue.string)
                    }
                    self.environmentWorkflow.evidence["proton_repair"] = .string(protonRepair ? "attempted" : "not_eligible")
                }
                if let blocked = plan.operations.first(where: { $0.component == "proton" && $0.blocked != nil }) {
                    throw ErrorState(blocked.blocked ?? "VERIFY_FAILED", details: ["component": .string(blocked.component)])
                }
                if !plan.executable.isEmpty {
                    self.recentReadyPlan = nil
                    input["deployment_plan"] = raw
                    input["approved_steps"] = .array(plan.executable.map { .string($0.id) })
                    input["restart_vm_approved"] = .bool(true)
                    let deploymentCredentials = input
                    let deployed = try await self.core.request("first_run_deploy", timeout: 1500, params: input) { [weak self] event in
                        if event["kind"]?.text == "credential_status", event["status"]?.text == "authenticated",
                           let role = event["credential_kind"]?.text.flatMap(CredentialKind.init(rawValue:)),
                           let value = deploymentCredentials[role.bridgeField]?.text {
                            Task { @MainActor in await self?.credentials.authenticated(role, value: value, target: target) }
                        }
                        Task { @MainActor in
                            guard let self, self.environmentWorkflow.taskID == taskID else { return }
                            self.recordMeasurements(event, taskID: taskID)
                            self.workflowEvent(event, taskID: taskID)
                            if self.environmentWorkflow.phase == .deploying, let stage = event["deployment_state"]?.text, DeploymentState(rawValue: stage) != nil {
                                self.environmentWorkflow.deploymentStage = stage
                            }
                        }
                    }
                    self.environmentWorkflow.evidence.merge(deployed.result.filter { $0.key.hasPrefix("guest_mutation_") }) { _, value in value }
                    if let receipt = deployed.result["receipt"] {
                        let record = try JSONDecoder().decode(DeploymentReceipt.self, from: JSONEncoder().encode(receipt))
                        self.firstRunReceipt = record
                        self.checkFXEnvironmentChanged = self.checkFXEnvironmentChanged || !record.applied.isEmpty
                        guard [.Completed, .NeedsConfiguration].contains(record.state) else {
                            throw ErrorState(record.failure ?? "DEPLOYMENT_FAILED")
                        }
                    } else { throw ErrorState("PROTOCOL_ERROR") }
                    if let transition = deployed.result["reboot_transition"]?.object,
                       let old = transition["from"]?.text, let new = transition["to"]?.text,
                       let identity = transition["host_identity"]?.text {
                        let rebound = root + "|" + revision + "|" + identity
                        try self.credentials.acceptExpectedReboot(from: old, to: new, target: target, reboundTarget: rebound)
                        input["credential_host_identity"] = .string(identity)
                        input["credential_guest_boot"] = .string(new)
                    }
                    if let next = deployed.result["next_plan"] {
                        verifiedPlan = try JSONDecoder().decode(DeploymentPlan.self, from: JSONEncoder().encode(next))
                        self.recordCheckReuse("deployment_postcheck")
                    } else {
                        let verified = try await self.core.request("first_run_detect", timeout: 240, params: input, onEvent: self.workflowMeasurements(taskID))
                        guard let next = verified.result["plan"] else { throw ErrorState("PROTOCOL_ERROR") }
                        self.environmentWorkflow.evidence.merge(verified.result.filter { $0.key.hasPrefix("guest_mutation_") }) { _, value in value }
                        verifiedPlan = try JSONDecoder().decode(DeploymentPlan.self, from: JSONEncoder().encode(next))
                    }
                } else if plan.firstUnverifiedSetupOperation == nil {
                    self.recordCheckReuse("configuration_unchanged")
                }
                self.environmentWorkflow.completedSteps = 4
                self.workflowPhase(.verifying)
                try Task.checkCancellation()
                let fresh = verifiedPlan
                self.firstRunPlan = fresh
                if protonRepair {
                    self.environmentWorkflow.evidence["proton_repair"] = .string(
                        fresh.snapshot.facts["proton_manifest"] == "verified" ? "verified" : "verification_failed")
                }
                if let pending = fresh.executable.first {
                    throw ErrorState("VERIFY_FAILED", details: ["component": .string(pending.component)])
                }
                if launchGame, let blocked = fresh.operations.first(where: {
                    ["fex", "proton", "tool", "launch", "steam", "game"].contains($0.component) && $0.blocked != nil
                }) { throw ErrorState(blocked.blocked ?? "VERIFY_FAILED", details: ["component": .string(blocked.component)]) }
                let unverifiedSetup = explicitCheck ? fresh.firstUnverifiedCheckOperation(mode: requestedMode)
                    : fresh.firstUnverifiedSetupOperation
                if !launchGame, let unverified = unverifiedSetup {
                    throw ErrorState(unverified.blocked ?? "VERIFY_FAILED",
                                     details: ["component": .string(unverified.component),
                                               "reason": .string("unverified_" + unverified.component)])
                }
                let verifiedTarget = root + "|" + revision + "|" + (input["credential_host_identity"]?.text ?? identity)
                self.retainReadyPlan(fresh, scope: verifiedTarget)
                self.firstRunState = .Completed
                self.environmentWorkflow.completedSteps = 5
                if requestedMode == .dx11 {
                    applyingJEMode = true
                    mutationMayHaveStarted = true
                    try await self.applyGraphics(.dx11, launch: launchGame, input: input, taskID: taskID, restoreTool: restoreTool,
                                                 connectionRequest: credentialQuery, connection: connection)
                    if let modeChange {
                        self.saveGraphicsChoice(modeChange)
                        if let scope = verifiedChoiceScope {
                            self.setPendingJEMode(nil, scope: scope)
                            self.setRolledBackJEMode(nil, scope: scope)
                        }
                    }
                    if !self.graphicsPreservedTool, let tool = self.environmentWorkflow.evidence["tool"]?.text,
                       [GuestService.protonJE, GuestService.protonJEThin].contains(tool) {
                        self.rememberEnvironment(connection.binding, root: root, tool: tool, mode: .dx11)
                    }
                    if launchGame { self.environmentWorkflow.completedSteps = 6 }
                } else if launchGame {
                    self.workflowPhase(.launching)
                    self.launchSession.begin(root: root, taskID: taskID)
                    let reply = try await self.core.request("launch_game", timeout: 600, params: input) { [weak self] event in
                        Task { @MainActor in
                            guard let self, self.environmentWorkflow.taskID == taskID else { return }
                            self.consumeLaunchEvent(event)
                            self.recordMeasurements(event, taskID: taskID)
                            self.workflowEvent(event, taskID: taskID)
                        }
                    }
                    self.launchSession.complete(reply.result, at: reply.observedAt)
                    self.environmentWorkflow.evidence.merge(reply.result) { _, value in value }
                    self.recordLaunch()
                    guard reply.result["game_process_detected"]?.boolean == true else { throw ErrorState("GAME_LAUNCH_FAILED") }
                    self.environmentWorkflow.completedSteps = 6
                }
                if requestedMode == .dx12, let tool = fresh.snapshot.values["tool"] {
                    self.rememberEnvironment(connection.binding, root: root, tool: tool, mode: .dx12)
                }
                self.workflowLog(taskID, "\(self.t(self.environmentWorkflow.phase.titleKey)): \(self.logStatus("completed")) (\(Int(max(0, ProcessInfo.processInfo.systemUptime - self.workflowPhaseStarted)))s)", level: .success)
                self.environmentWorkflow.phase = .completed
                self.workflowLog(taskID, "\(self.t(launchGame ? "ui.176" : "ui.workflow.result")): \(self.logStatus("completed")) (\(Int(max(0, ProcessInfo.processInfo.systemUptime - self.workflowStarted)))s)", level: .success)
                if launchGame { self.workflowLog(taskID, self.t("ui.logs.processOnly")) }
                self.appendLog(.success, "environment_workflow: COMPLETED")
            } catch {
                let failure = error as? ErrorState ?? ErrorState(error is CancellationError ? "CANCELLED" : "PROTOCOL_ERROR")
                if launchGame && self.metalFXRequested && self.metalFXActivation?.failed != true {
                    switch failure.details["reason"]?.text {
                    case "prefix_dependency": self.metalFXActivation = .prefixFailed
                    case "fxfg_guest_unavailable": self.metalFXActivation = .componentFailed
                    case "proton_fx_wmtr_unavailable": self.metalFXActivation = .hostFailed
                    default: self.metalFXActivation = .sessionFailed
                    }
                }
                if automaticSelectionScope != nil {
                    // An unchanged mapping does not prove the old game path is
                    // healthy. Keep the error and never redispatch automatically.
                    self.metalFXPendingScope = nil
                    self.setMetalFXPreference(false)
                }
                if requestedMode == .dx11 || resumeGraphics || modeChange != nil || compatibilitySelection != nil || compatibleMaintenance != nil
                    || failure.details["reason"]?.text == "proton_fx_wmtr_unavailable" {
                    let recovery = failure.details["recovery"]?.text
                    let unchanged = !mutationMayHaveStarted || recovery == "unchanged"
                    if failure.code == "GRAPHICS_RECOVERY_REQUIRED" ||
                        self.graphicsSwitching && mutationMayHaveStarted && !unchanged && recovery != "restored" {
                        self.graphicsRecoveryRequired = true
                    }
                    var details = failure.details
                    if unchanged && !self.graphicsRecoveryRequired { details["recovery"] = .string("unchanged") }
                    self.graphicsError = ErrorState(failure.code, method: failure.method, details: details)
                    if self.graphicsRecoveryRequired { self.graphicsConfigured = nil }
                }
                self.recentReadyPlan = nil
                if self.environmentWorkflow.evidence["proton_repair"]?.text == "attempted" {
                    self.environmentWorkflow.evidence["proton_repair"] = .string("failed: " + failure.code)
                }
                self.environmentWorkflow.failure = ErrorState(failure.code, method: failure.method,
                                                              details: self.credentials.redactor.diagnostic(failure.details))
                self.finishDiagnostic(taskID, failure: failure, stage: self.environmentWorkflow.phase.rawValue,
                                      plan: self.firstRunPlan, evidence: self.environmentWorkflow.evidence)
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
                self.firstRunState = .Failed
                if launchGame { self.terminalDispatchFailed = true }
                if failure.details["recovery"]?.text == "restored", let scope = verifiedChoiceScope {
                    if applyingPendingTool && automaticSelectionScope == nil { self.setPendingTool(nil, scope: scope) }
                    if applyingJEMode {
                        if pendingMode != nil { self.setPendingJEMode(nil, scope: scope) }
                        self.setRolledBackJEMode(requestedMode, scope: scope)
                    }
                }
                if self.launchSession.running { self.launchSession.fail(failure); self.recordLaunch() }
                self.handleCredentialFailure(failure)
            }
        }
    }
    nonisolated static func canRevalidateManagedLaunch(_ failure: ErrorState) -> Bool {
        switch (failure.code, failure.details["reason"]?.text) {
        case ("CONFIGURED_ENVIRONMENT_CHANGED", "mutation_generation_changed"),
             ("CONFIGURED_ENVIRONMENT_CHANGED", "managed_thin_je_required"),
             ("COMPATIBILITY_CHECK_FAILED", "configured_graphics_changed"),
             ("COMPATIBILITY_CHECK_FAILED", "configured_tool_changed"),
             ("COMPATIBILITY_CHECK_FAILED", "ntdll_hash_mismatch"),
             ("COMPATIBILITY_CHECK_FAILED", "wine_core_mismatch"):
            return true
        default:
            return false
        }
    }

    private func prepareLaunchRevalidation(_ query: [String: JSONValue], previous: CredentialInput,
                                           taskID: UUID) async throws -> CredentialInput {
        workflowPhase(.detecting)
        graphicsStage = "CheckingComponents"
        workflowLog(taskID, "Managed environment changed; verifying the same image before resuming launch")
        let fresh = try await credentialInput(query)
        try Task.checkCancellation()
        guard environmentWorkflow.taskID == taskID, !gameMaintenancePaused,
              let disk = previous.binding["disk_file_identity"]?.text,
              fresh.binding["disk_file_identity"]?.text == disk,
              let image = previous.binding["ssh_image_identity"]?.text,
              fresh.binding["ssh_image_identity"]?.text == image else { throw ErrorState("TARGET_CHANGED") }
        return fresh
    }

    private func dispatchAlreadyConfigured(_ input: [String: JSONValue], launch: [String: JSONValue],
                                           connection: CredentialInput, root: String, taskID: UUID) async throws {
        workflowPhase(.launching)
        launchSession.begin(root: root, taskID: taskID)
        let onEvent: @Sendable ([String: JSONValue]) -> Void = { [weak self] event in
            Task { @MainActor in
                guard let self, self.environmentWorkflow.taskID == taskID else { return }
                self.consumeLaunchEvent(event)
                self.recordMeasurements(event, taskID: taskID)
                self.workflowEvent(event, taskID: taskID)
            }
        }
        let (reply, used, refreshed) = try await requestLaunchRebindingBeforeDispatch("launch_game", timeout: 600, params: input,
            launch: launch, previous: connection, onEvent: onEvent)
        if reply.result["ssh_password_verified"]?.boolean == true, let password = used["password"]?.text {
            await credentials.authenticated(.ssh, value: password, target: refreshed?.scope ?? connection.scope)
        }
        credentialIssue = nil
        credentialConnectionError = nil
        launchSession.complete(reply.result, at: reply.observedAt)
        environmentWorkflow.evidence.merge(reply.result) { _, value in value }
        recordLaunch()
        guard reply.result["game_process_detected"]?.boolean == true else { throw ErrorState("GAME_LAUNCH_FAILED") }
        if input["configured_image"] == nil, reply.result["game_launch_command_succeeded"]?.boolean == true,
           let tool = reply.result["tool"]?.text,
           let value = input["requested_launch_graphics"]?.text, let mode = GraphicsMode(rawValue: value) {
            rememberEnvironment((refreshed ?? connection).binding, root: root, tool: tool, mode: mode, evidence: reply.result)
        }
        environmentWorkflow.completedSteps = 6
        environmentWorkflow.phase = .completed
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
                guard let action = recovery.next(method: method, failure: failure) else { throw failure }
                if environmentWorkflow.active { graphicsStage = "RecoveringConnection" }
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

    @Published private(set) var credentialConnectionStatus = "idle"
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
        didSet { refreshGameplaySideEffects() }
    }
    var gameRunningForUpdate: Bool? {
        switch gameRuntime {
        case .idle: return false
        case .running, .exiting: return true
        case .dispatching, .unobserved: return nil
        }
    }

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

    func clearNetworkState() {
        guestNetworkTask?.cancel()
        guestProbeID = nil
        guestNetworkParameters = nil
        guestNetworkKey = nil
        guestConnectionKey = nil
        lastGuestProbe = nil
        guestRefreshPending = false
        guestNetworkConnected = false
        networkIPv6 = [:]
        networkError = nil
        networkApplyingIPv6 = false
        hostNetwork.recordGuest(nil)
    }

    private var connectionMonitor: Task<Void, Never>?
    private var lastConnectionKey: String?
    private var connectedMaster: Int?
    private var lastFailureKey: String?
    private var lastLoggedConnectionFailure: String?
    private var retryIdentity: String?
    private var nextConnectionRetry: ContinuousClock.Instant?
    private var connectionRetryDelay = 2

    private struct CredentialInput {
        let parameters: [String: JSONValue]
        let binding: [String: JSONValue]
        let scope: String
        let revision: String
        let identity: String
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
        graphicsHasTransaction = false
        steamCompatibility = [:]
        previewProtonFX = false
        graphicsPreservedTool = false
        graphicsRecoveryRequired = false
        graphicsError = nil
        graphicsTarget = nil
        graphicsConfigured = nil
        restoredJEModePending = false
        resetGraphicsObservation()
        clearNetworkState()
        gameRuntime = .unobserved
        liveGameBinding = nil
        nextCompatibilityRead = nil
        updates.setGameplayActive(false)
        fxCredentialState = nil
        credentialSudoStatus = "idle"
        connectedMaster = nil
        lastConnectionKey = nil
        lastFailureKey = nil
        lastLoggedConnectionFailure = nil
        retryIdentity = nil
        nextConnectionRetry = nil
        connectionRetryDelay = 2
    }

    private func observeFXConnection(initialDelay: Duration = .zero) {
        guard !NativeLocalization.isolatedUXSmoke, !NativeLocalization.artworkPreviewRequested,
              connectionMonitor == nil, fxSelection.selected != nil else { return }
        let root = runtimeRoot
        connectionMonitor = Task { [weak self] in
            if initialDelay > .zero {
                do { try await Task.sleep(for: initialDelay) } catch { return }
            }
            while let self, !Task.isCancelled, self.runtimeRoot == root {
                if !self.tasks.busy { await self.updateFXConnection() }
                let delay: Duration = self.tasks.busy ? .seconds(2)
                    : self.gameRuntime == .exiting ? .seconds(2)
                    : self.gameMaintenancePaused || self.credentialConnectionStatus == "waiting" ? .seconds(3) : .seconds(10)
                do { try await Task.sleep(for: delay) } catch { return }
            }
        }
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
            let inspectTool = selection == .dashboard
            let compatibilityDue = nextCompatibilityRead.map { $0 <= .now } ?? true
            query["observe_compatibility"] = .bool(!gameMaintenancePaused && (explicit || inspectTool && compatibilityDue))
            query["observe_game"] = .bool(true)
            query["observe_dxmt"] = .bool(effectiveDXMT)
            query["observe_game_boot"] = .bool(frameRateAttempt != nil)
            query["observe_dashboard_renderer"] = .bool(inspectTool && dxmtProcess == nil && dashboardDX12Process == nil)
            query["track_dashboard_renderer"] = .bool(inspectTool && dashboardDX12Process != nil)
            query["observe_compatible_renderer"] = .bool(inspectTool && dxmtProcess == nil && (steamUsesProtonFX || steamTool == nil))
            let binding: [String: JSONValue]
            if !explicit, let liveGameBinding,
               let observation = try await core.observeLiveGame(query, binding: liveGameBinding) {
                binding = observation
            } else {
                binding = try await core.request("credential_target", timeout: 30, params: query, background: background).result
            }
            try Task.checkCancellation()
            guard root == runtimeRoot else { return }
            // Avoid republishing the same display path on each poll. Its physical
            // stamp can still change, so update the operation identity every time.
            let observedDisk = binding["disk"]?.text
            if credentialDisk != observedDisk { credentialDisk = observedDisk }
            rememberObservedActionDisk(binding, root: root)
            let running = binding["fx_running"]?.boolean == true
            if selectedFXRunning != running { selectedFXRunning = running }
            if !running {
                observedEnvironmentImage = nil
                var updated = fxSelection
                if updated.invalidateObservedEnvironmentImage(for: root) { fxSelection = updated }
            }
            if binding["ssh_master"] != nil { liveGameBinding = binding }
            else if !running { liveGameBinding = nil }
            let currentGame = running ? binding["game_running"]?.boolean : false
            if let process = dxmtProcess,
               currentGame == false || binding["game_renderer_processes"]?.array.contains(.string(process)) == false {
                resetGraphicsObservation()
            }
            if let process = binding["compatible_dxmt_process"]?.text {
                if steamTool == nil { steamCompatibility["tool"] = .string(GuestService.protonFX) }
                dxmtProcess = process
                graphicsRuntimeVerified = true
            }
            let liveProcesses = binding["game_renderer_processes"]?.array ?? []
            let previousDX12 = dashboardDX12Process.flatMap { liveProcesses.contains(.string($0)) ? $0 : nil }
            let observedDX12 = currentGame == true ? binding["dashboard_dx12_process"]?.text ?? previousDX12 : nil
            if dashboardDX12Process != observedDX12 { dashboardDX12Process = observedDX12 }
            let backend = binding["guest_graphics_backend"]?.text
            let mismatch = compatibilityTool == .protonJE && graphicsChoice == .dx11
                && currentGame == true && backend == "vulkan"
            if dxmtBackendMismatch != mismatch { dxmtBackendMismatch = mismatch }
            observeFrameRateScope(binding, game: currentGame, hostRunning: running)
            observeGame(running: currentGame, hostRunning: running)
            if !gameMaintenancePaused {
                if running, binding["steam_compatibility"] != nil {
                    observeCompatibility(binding)
                    nextCompatibilityRead = .now + .seconds(30)
                } else if !running, !steamCompatibility.isEmpty {
                    steamCompatibility = [:]
                }
                if currentGame == false { refreshGuestNetwork(launch: launch, binding: binding) }
            }
            guard explicit else { return } // Never resolve credentials or authenticate from a passive Host refresh.
            let master = binding["ssh_master"]?.integer
            key = binding["identity"]?.text
            if !explicit && key == lastConnectionKey && master != nil && master == connectedMaster,
               gameMaintenancePaused || currentGame == nil || credentialSudoStatus == "connected" || credentialSudoStatus == "failed" { return }
            if !explicit, key != nil, key == lastFailureKey { return }
            if key != retryIdentity || explicit {
                retryIdentity = key
                nextConnectionRetry = nil
                connectionRetryDelay = 2
                if master == nil { connectedMaster = nil }
            }
            if !explicit, master == nil, nextConnectionRetry.map({ $0 > .now }) == true { return }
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
            if explicit { lastFailureKey = nil }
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
            credentialIssue = nil
            credentialConnectionStatus = "connected"
            lastLoggedConnectionFailure = nil
            nextConnectionRetry = nil
            connectionRetryDelay = 2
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
            credentialSudoStatus = "connected"
            lastConnectionKey = key
            connectedMaster = current["ssh_master"]?.integer
            refreshGuestNetwork(launch: launch, binding: current)
        } catch {
            guard !Task.isCancelled, root == runtimeRoot else { return }
            let failure = error as? ErrorState ?? ErrorState("CORE_UNAVAILABLE")
            if ["BUSY", "CANCELLED"].contains(failure.code) { return }
            if !gameMaintenancePaused { resetGraphicsObservation() }
            if failure.code == "CREDENTIAL_SCOPE_CHANGED" {
                credentialConnectionStatus = "waiting"
                if explicit { credentialConnectionError = failure }
                return
            }
            if !sshConnected && ["ssh_listener_not_ready", "network_not_ready", "selected_fx_not_running"].contains(failure.details["reason"]?.text ?? "") {
                credentialConnectionStatus = "waiting"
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
            } else {
                credentialConnectionStatus = "failed"
            }
            if credentialConnectionError?.code != failure.code {
                credentialConnectionError = failure
                if lastLoggedConnectionFailure != failure.code {
                    lastLoggedConnectionFailure = failure.code
                    appendLog(["SSH_AUTH_FAILED", "SUDO_AUTH_FAILED"].contains(failure.code) ? .error : .warning, "FX connection: " + failure.code)
                }
            }
            let transient = ["SSH_CONNECTION_REFUSED", "SSH_CONNECTION_TIMEOUT", "SSH_HANDSHAKE_INTERRUPTED", "SSH_GUEST_NOT_READY"]
            if !transient.contains(failure.code) || failure.details["before_credentials"]?.boolean == false {
                lastFailureKey = key
            } else {
                nextConnectionRetry = .now + .seconds(connectionRetryDelay)
                connectionRetryDelay = min(connectionRetryDelay * 2, 60)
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
            "at": .string(Self.diagnosticClock.string(from: Date())), "source": .string("Native launch"),
            "level": .string(launchSession.failure == nil ? "INFO" : "ERROR"),
            "message": .string(credentials.redactor.text(text)),
            "operation": .string("launch_game")]
        if let id = launchSession.taskID { row["task_id"] = .string(id.uuidString) }
        runtimeLogs.append(row)
        if runtimeLogs.count > 500 { runtimeLogs.removeFirst(runtimeLogs.count - 500) }
    }
    func firstRunDiagnosticReport() -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        let report = diagnosticTask
        let missing = "Unverified"
        let product = languageCode == "zh-CN" ? "绝地潜兵2 FX启动器" : languageCode == "zh-TW" ? "絕地潛兵 2 FX 啟動器" : "HELLDIVERS 2 FX Launcher"
        func elapsed(_ milliseconds: Int?) -> String { milliseconds.map { "\($0) ms" } ?? missing }
        func configuration(_ key: String) -> String { report?.metadata[key]?.text ?? missing }
        let failure = report?.failure
        let reason = failure?.details["reason"]?.text ?? failure?.details["diagnostic_reason"]?.text ?? failure?.details["summary"]?.text
        let boundLaunch = report?.id == launchSession.taskID
        let launchCommand = boundLaunch ? launchSession.launchCommandSucceeded
            : report?.technicalEvidence["game_launch_command_succeeded"]?.boolean
        let checks = report?.evidence(launchCommand: launchCommand) ?? [:]
        let checkOrder = ["FX host", "SSH", "sudo", "SteamOS boot", "SteamOS user session", "Steam service", "Steam process", "Steam login",
                          "Environment", "Proton", "Graphics apply", "Game launch command", "Game process", "Ship bridge", "Multiplayer"]
        let items = checkOrder.compactMap { key -> String? in
            guard let status = checks[key], status != .notExecuted, status != .notApplicable else { return nil }
            return "- \(key): \(status.rawValue)"
        }
        let grouped = [TaskDiagnosticRecord.Evidence.notExecuted, .notApplicable].compactMap { status -> String? in
            let names = checkOrder.filter { checks[$0] == status }
            return names.isEmpty ? nil : "- \(status.rawValue): " + names.joined(separator: ", ")
        }
        let measurements = report?.measurements ?? []
        func count(_ counter: String) -> String {
            let values = measurements.compactMap { $0[counter]?.integer }
            return values.isEmpty ? missing : String(values.reduce(0, +))
        }
        let exactDate = ISO8601DateFormatter()
        exactDate.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let wholeDate = ISO8601DateFormatter()
        typealias DatedDiagnosticRow = (time: Date, index: Int, row: [String: JSONValue])
        var datedRows = [DatedDiagnosticRow]()
        let recordedRows: [[String: JSONValue]] = report?.logs ?? []
        for (index, row) in recordedRows.enumerated() {
            let raw = row["at"]?.text ?? ""
            let date = exactDate.date(from: raw) ?? wholeDate.date(from: raw) ?? Date.distantPast
            datedRows.append((date, index, row))
        }
        datedRows.sort {
            if $0.time == $1.time { return $0.index < $1.index }
            return $0.time < $1.time
        }
        let logs = datedRows.map { $0.row }
        var timeline = [String]()
        for row in logs {
            let at = row["at"]?.text ?? "?"
            let level = row["level"]?.text ?? "INFO"
            let annotationParts: [String?] = [row["operation"]?.text, row["stage"]?.text, row["status"]?.text]
            let annotation = annotationParts.compactMap { $0 }.joined(separator: " / ")
            var line = at + " [" + level + "] "
            if !annotation.isEmpty { line += annotation + ": " }
            line += row["message"]?.text ?? ""
            if let elapsed = row["elapsed_ms"]?.integer { line += " (\(elapsed) ms)" }
            timeline.append(line)
        }
        let components = report?.componentChecks ?? []
        let componentText = components.map { row in
            "- \(row["component"]?.text ?? "?"): \(row["status"]?.text ?? missing)"
                + (row["reason"]?.text.map { " (\($0))" } ?? "")
        }
        let structured: [String: JSONValue] = [
            "task_id": report.map { .string($0.id.uuidString) } ?? .null,
            "intent": report.map { .string($0.intent) } ?? .null,
            "operation": report?.operation.map(JSONValue.string) ?? .null,
            "stage": report?.stage.map(JSONValue.string) ?? .null,
            "result": report.map { .string($0.result) } ?? .null,
            "error_code": failure.map { .string($0.code) } ?? .null,
            "error_details": .object(failure?.details ?? [:]),
            "operation_elapsed_ms": report?.operationElapsedMS.map { .number(Double($0)) } ?? .null,
            "task_elapsed_ms": report?.taskElapsedMS.map { .number(Double($0)) } ?? .null,
            "configuration": .object(report?.metadata ?? [:]),
            "status_evidence": .object(checks.mapValues { .string($0.rawValue) }),
            "technical_evidence": .object(report?.technicalEvidence ?? [:]),
            "component_checks": .array(components.map(JSONValue.object)),
            "work_measurements": .array(measurements.map(JSONValue.object)),
            "reused_checks": .array((report?.reusedChecks ?? []).map(JSONValue.string)),
            "task_log": .array(logs.map(JSONValue.object)),
            "omitted_noncritical_log_lines": .number(Double(report?.omittedLogLines ?? 0))
        ]
        let text = """
        \(product)
        Task: \(report?.id.uuidString ?? missing)
        Result: \(report?.result ?? "Not Executed")
        Requested action: \(report?.intent ?? missing)
        Operation: \(report?.operation ?? missing)
        Stage: \(report?.stage ?? missing)
        Error code: \(failure?.code ?? (report?.result == "Passed" ? "none" : missing))
        Exact reason: \(reason ?? missing)
        Operation elapsed: \(elapsed(report?.operationElapsedMS))
        Task elapsed: \(elapsed(report?.taskElapsedMS))
        Started: \(report?.startAt ?? missing)
        Finished: \(report?.endAt ?? missing)

        Device and distributions
        App: \(LauncherDistribution.version ?? missing) (\(info["CFBundleVersion"] as? String ?? missing), \(LauncherDistribution.isBeta ? "Beta" : "Stable"))
        Mac: \(SystemProbe.sysctlString("hw.model") ?? missing) · \(SystemProbe.chipName() ?? missing)
        Mac memory (bytes): \(SystemProbe.memoryBytes().map(String.init) ?? missing)
        macOS: \(SystemProbe.systemInfo()["os_version"]?.text ?? missing) (\(SystemProbe.sysctlString("kern.osversion") ?? missing))
        FX version / build: \(configuration("fx_version")) / \(configuration("fx_build"))
        SteamOS: \(configuration("steamos_version"))

        Current task configuration
        FX instance: \(configuration("fx_instance")) (\(configuration("fx_instance_id")))
        Image ID (redacted): \(configuration("image_id_redacted"))
        Profile: \(configuration("profile"))
        Proton requested / observed / version: \(configuration("proton_requested")) / \(configuration("proton_observed")) / \(configuration("proton_version"))
        Graphics requested / applied / observed: \(configuration("graphics_requested")) / \(configuration("graphics_applied")) / \(configuration("renderer_observed"))
        Environment / prior receipt: \(configuration("environment")) / \(configuration("environment_history"))

        Evidence
        \((items + grouped).isEmpty ? "- No task observations" : (items + grouped).joined(separator: "\n"))
        SSH master reuses: \(count("ssh_master_reused"))
        SteamOS session reuses: \(count("steamos_session_reused"))
        Reused checks: \((report?.reusedChecks ?? []).joined(separator: ", "))

        Component checks
        \(componentText.isEmpty ? "- No component observations" : componentText.joined(separator: "\n"))

        Task log (UTC; only this task; \(report?.omittedLogLines ?? 0) noncritical entries omitted)
        \(timeline.isEmpty ? "- No matching log entries" : timeline.joined(separator: "\n"))

        Technical details (JSON)
        \(CoreJSON.pretty(.object(structured)))
        """
        return CoreRedaction.scrub(credentials.redactor.text(text.replacingOccurrences(of: NSHomeDirectory(), with: "~")))
    }
    func forgetSavedCredentials() { credentials.forgetSaved(); SSHTransport.closeOwnedMasters() }
    func clearSessionCredentials() { recentReadyPlan = nil; credentials.clear(); SSHTransport.closeOwnedMasters(); firstRunFEX = [:]; firstRunFEXTicket = nil; firstRunFEXRestore = nil }
    func endSession() {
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
        protonFXCheck?.cancel()
        protonFXCheck = nil
        protonFXUpdateChecking = false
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
        if let scan = results["list_fx_versions"] { snapshot["list_fx_versions"] = scan }
        results = snapshot
        observedAt = snapshotTime
        fieldErrors = failures
        hasLoaded = true
        metalFXObservationScope = nil; refreshMetalFXRuntime()
        if fxSelection.selected == nil { updates.setGameplayActive(false) }
        else if !gameMaintenancePaused { restoreRememberedGraphicsUI() }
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
        sessionLogs.append(AppSessionLog(at: CoreClock.stamp(precise: true), source: source,
                                         message: credentials.redactor.text(line), severity: severity))
        if sessionLogs.count > 200 { sessionLogs.removeFirst(sessionLogs.count - 200) }
    }
    var logText: String {
        let bridgeLogs = rows("get_logs", "entries").map { ($0["at"]?.text ?? "") + "  " + ($0["message"]?.text ?? "") }
        let liveLogs = runtimeLogs.map { ($0["at"]?.text ?? "") + "  " + ($0["message"]?.text ?? "") }
        return credentials.redactor.text((sessionLogs.map { $0.at + "  " + $0.message } + bridgeLogs + liveLogs).sorted().joined(separator: "\n"))
    }
}

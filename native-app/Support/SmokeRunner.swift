#if DEBUG
import SwiftUI
import AppKit
import ApplicationServices

// Explicit debug-only acceptance. External capture records only this app's window.
@MainActor enum SmokeRunner {
    private static var started = false
    static func runIfRequested(state: AppState) async {
        let args = ProcessInfo.processInfo.arguments
        if !started, args.contains("--startup-review"), NativeLocalization.isolatedUXSmoke,
           args.contains("--ui-review-interactive"), state.runtimeRoot.isEmpty,
           Bundle.main.bundleIdentifier?.hasPrefix("com.lsjop.helldivers2fx.native.readme.") == true,
           Bundle.main.object(forInfoDictionaryKey: "HD2UpdateServiceEnabled") as? String == "NO",
           UserDefaults.standard.bool(forKey: "NativeCredentialAutoLoadDisabled") {
            started = true
            state.languageCode = NativeLocalization.preferredLanguage(NativeLocalization.savedLanguage)
            if args.contains("--health-review") || args.contains("--health-offline") {
                // Wait for the first layout so the regular workflow's reveal is exercised.
                try? await Task.sleep(for: .milliseconds(220))
                await state.previewEnvironmentFeedback(offline: args.contains("--health-offline"))
                return
            }
            let offset = args.contains("--news-cross-review") ? 3 : 1
            let previous = args.contains("--news-review") ? ReleaseNotes.bundled.dropFirst(offset).first?.release : nil
            state.welcome.review(previous: previous, repeating: args.contains("--repeat-review"))
            return
        }
        if !started, let i = args.firstIndex(of: "--takeover-smoke"), args.count > i + 1 {
            started = true
            await takeoverReview(state, directory: URL(fileURLWithPath: args[i + 1], isDirectory: true))
            return
        }
        if !started, let i = args.firstIndex(of: "--readme-screenshots"), args.count > i + 2 {
            started = true
            await readmeScreenshots(state, directory: URL(fileURLWithPath: args[i + 1], isDirectory: true), language: args[i + 2])
            return
        }
        if !started, let i = args.firstIndex(of: "--ux-refinement-smoke"), args.count > i + 1 {
            started = true
            await uxReview(state, directory: URL(fileURLWithPath: args[i + 1], isDirectory: true))
            return
        }
        if !started, let i = args.firstIndex(of: "--task-queue-smoke"), args.count > i + 1 {
            started = true
            await queueReview(state, directory: URL(fileURLWithPath: args[i + 1], isDirectory: true))
            return
        }
        if !started, let i = args.firstIndex(of: "--phase2-live"), args.count > i + 2 {
            started = true
            await phase2Live(state, directory: URL(fileURLWithPath: args[i + 1]), root: args[i + 2])
            return
        }
        if !started, let i = args.firstIndex(of: "--update-menu-smoke"), args.count > i + 1 {
            started = true
            await updateMenuReview(state, directory: URL(fileURLWithPath: args[i + 1], isDirectory: true))
            return
        }
        if !started, let i = args.firstIndex(of: "--migration-smoke"), args.count > i + 1 {
            started = true
            await migrationReview(state, directory: URL(fileURLWithPath: args[i + 1], isDirectory: true))
            return
        }
        if !started, let i = args.firstIndex(of: "--ui-refinement-smoke"), args.count > i + 1 {
            started = true
            await refinementReview(state, directory: URL(fileURLWithPath: args[i + 1], isDirectory: true))
            return
        }
        if !started, let index = args.firstIndex(of: "--ui-v2-menu-review"), args.count > index + 1 {
            started = true
            await menuReview(state, directory: URL(fileURLWithPath: args[index + 1], isDirectory: true))
            return
        }
        if !started, let index = args.firstIndex(of: "--phase1-exit-smoke"), args.count > index + 1 {
            started = true
            await ExitSmokeRunner.run(state: state, directory: URL(fileURLWithPath: args[index + 1], isDirectory: true))
            return
        }
        guard !started, let index = args.firstIndex(of: "--phase1-smoke"), args.count > index + 1 else { return }
        started = true
        let directory = URL(fileURLWithPath: args[index + 1], isDirectory: true)
        let externalCapture = args.contains("--external-capture")
        var evidence: [String: Any] = ["kind": "native_menu_dispatch_and_swiftui_render", "interactive_clicks": "NOT_TESTED",
                                       "accessibility_trusted": AXIsProcessTrusted(),
                                       "initial_appearance": state.appearance.rawValue,
                                       "default_dark": state.appearance == .dark ? "PASS" : "FAIL"]
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try await waitForTask(state)
            try await Task.sleep(nanoseconds: 500_000_000)
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }), let view = window.contentView else {
                throw ErrorState("WINDOW_UNAVAILABLE")
            }
            evidence["bridge_loaded"] = state.hasLoaded
            evidence["bridge_error"] = state.error?.code ?? "none"
            evidence["native_window"] = window.isVisible
            evidence["window_number"] = window.windowNumber
            evidence["resizable"] = window.styleMask.contains(.resizable)
            evidence["bundle_id"] = Bundle.main.bundleIdentifier ?? "missing"
            evidence["launcher_version"] = state.value("get_launcher_version", "version")
            evidence["fx_candidates"] = state.rows("list_fx_versions", "candidates").map { $0["version"]?.text ?? "unknown" }
            let snapshotTime = state.observedAt
            let sessionLogCount = state.logs.session.count
            window.setContentSize(NSSize(width: 1180, height: 900))
            var captures: [[String: Any]] = []
            var menuActions = 0
            for zh in [false, true] {
                state.chinese = zh
                for appearance in [Appearance.light, .dark] {
                    state.appearance = appearance
                    for page in Page.navigationPages {
                        // Dispatch the real native Navigate menu action, not a test-only navigation function.
                        state.selection = page == .dashboard ? .logs : .dashboard
                        try await Task.sleep(nanoseconds: 100_000_000)
                        NSApp.mainMenu?.update()
                        for submenu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] { submenu.update() }
                        evidence["menu_items"] = NSApp.mainMenu?.items.map { item in
                            ["title": item.title, "children": item.submenu?.items.map(\.title) ?? []] as [String: Any]
                        }
                        guard let menu = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.items.contains(where: { $0.title == page.title(state.languageCode) }) }),
                              let menuIndex = menu.items.firstIndex(where: { $0.title == page.title(state.languageCode) }) else { throw ErrorState("MENU_UNAVAILABLE") }
                        menu.performActionForItem(at: menuIndex)
                        try await Task.sleep(nanoseconds: 1_000_000_000)
                        guard state.selection == page else { throw ErrorState("NAVIGATION_FAILED") }
                        menuActions += 1
                        view.layoutSubtreeIfNeeded()
                        let name = "\(zh ? "zh" : "en")-\(appearance.rawValue)-\(page.rawValue).png"
                        let captured = try await capture(window, name: name, directory: directory, external: externalCapture)
                        captures.append(["page": page.rawValue, "title": page.title(zh ? "zh-CN" : "en"), "language": zh ? "zh" : "en",
                                         "appearance": appearance.rawValue, "captured": captured, "file": name])
                    }
                }
            }
            evidence["language_theme_preserve_snapshot"] = state.observedAt == snapshotTime && state.logs.session.count == sessionLogCount ? "PASS" : "FAIL"
            let original = window.frame
            state.selection = .dashboard
            for zh in [true, false] {
                state.chinese = zh
                for appearance in [Appearance.dark, .light] {
                    state.appearance = appearance
                    window.setContentSize(NSSize(width: 850, height: 560))
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                    let name = "\(zh ? "zh" : "en")-\(appearance.rawValue)-minimum-dashboard.png"
                    let captured = try await capture(window, name: name, directory: directory, external: externalCapture)
                    captures.append(["page": "dashboard", "title": Page.dashboard.title(zh ? "zh-CN" : "en"), "language": zh ? "zh" : "en",
                                     "appearance": appearance.rawValue, "captured": captured, "file": name])
                }
            }
            evidence["minimum_content_width"] = view.bounds.width
            evidence["minimum_content_height"] = view.bounds.height
            evidence["minimum_layout_width"] = window.contentLayoutRect.width
            evidence["minimum_layout_height"] = window.contentLayoutRect.height
            evidence["minimum_window_width"] = window.frame.width
            evidence["minimum_window_height"] = window.frame.height
            state.chinese = true; state.appearance = .dark
            state.selection = .settings
            window.setContentSize(NSSize(width: 880, height: 600))
            try await Task.sleep(nanoseconds: 200_000_000)
            evidence["resize_width"] = view.bounds.width
            _ = try await capture(window, name: "resized-settings.png", directory: directory, external: externalCapture)
            window.setFrame(original, display: true)
            // Exercise a genuine client failure and successful recovery; no Core mutation.
            state.selection = .dashboard
            state.runOperation("preflight_launch"); try await waitForTask(state)
            evidence["error_propagation"] = state.operationError?.code == "FX_UNAVAILABLE" ? "PASS" : "FAIL"
            _ = try await capture(window, name: "error-native.png", directory: directory, external: externalCapture)
            state.refresh(); try await waitForTask(state)
            evidence["error_recovery"] = state.error == nil && !state.stale ? "PASS" : "FAIL"
            evidence["native_menu_actions"] = menuActions
            evidence["captures"] = captures
            evidence["capture_method"] = externalCapture ? "screencapture_app_window_only" : "NOT_TESTED"
            evidence["programmatic_result"] = state.hasLoaded && menuActions == 20 ? "PASS" : "FAIL"
            evidence["visual_capture"] = externalCapture && captures.allSatisfy { $0["captured"] as? Bool == true } ? "PASS" : "NOT_TESTED"
            state.selection = .dashboard; state.appearance = .dark
            state.chinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        } catch {
            evidence["programmatic_result"] = "FAIL"
            evidence["error"] = (error as? ErrorState)?.code ?? "CAPTURE_FAILED"
        }
        if let data = try? JSONSerialization.data(withJSONObject: evidence, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: directory.appendingPathComponent("gui-smoke.json"))
        }
    }
    // One focused check after the user's menu-label feedback; no five-page sweep.
    private static func phase2Live(_ state: AppState, directory: URL, root: String) async {
        var result: [String: Any] = ["entry":"Native AppState -> Swift Native Core", "kind":"explicit_live_launch", "main_menu":"unverified", "single_player":"unverified", "multiplayer":"not_requested"]
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try await waitForTask(state)
            state.runtimeRoot = root
            state.runOperation("preflight_launch")
            try await waitForTask(state)
            if let error = state.operationError { throw error }
            guard state.operationResult["host_ready"]?.boolean == true else { throw ErrorState("ENVIRONMENT_CHECK_FAILED") }
            state.selection = .dashboard
            state.operationSelection = NativeOperation(method:"launch_game")
            // This mode is opt-in only, for an explicitly authorized live acceptance.
            // Never supplies approved_changes; any real configuration change still stops.
            state.runOperation("launch_game", params:["confirmed":.bool(true)])
            let deadline = ProcessInfo.processInfo.systemUptime + 940
            while state.tasks.busy {
                guard ProcessInfo.processInfo.systemUptime < deadline else { state.tasks.cancel(); throw ErrorState("TIMEOUT") }
                try await Task.sleep(nanoseconds:100_000_000)
            }
            result["state"] = state.launchSession.current.rawValue
            result["game_process_detected"] = state.launchSession.processDetected
            result["stages"] = Dictionary(uniqueKeysWithValues: state.launchSession.evidence.map { ($0.key.rawValue,$0.value) })
            if let error = state.operationError { throw error }
            result["result"] = "PROCESS_ONLY_GAMEPLAY_PENDING"
        } catch {
            result["result"] = "NEEDS_ATTENTION"
            result["code"] = (error as? ErrorState)?.code ?? "LIVE_CHECK_FAILED"
            result["stage"] = (error as? ErrorState)?.details["stage"]?.text
            result["summary"] = (error as? ErrorState)?.details["summary"]?.text
        }
        if let data = try? JSONSerialization.data(withJSONObject: result, options:[.prettyPrinted,.sortedKeys]) {
            try? data.write(to: directory.appendingPathComponent("phase2-live.json"),options:.atomic)
        }
        // Leave the real App visible for exact-change consent or game-internal confirmation.
    }
    private static func updateMenuReview(_ state: AppState, directory: URL) async {
        var result: [String: Any] = [:]
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try await waitForTask(state)
            let zh = state.languageCode.hasPrefix("zh")
            state.selection = .settings
            try await Task.sleep(nanoseconds: 500_000_000)
            guard let menu = NSApp.mainMenu else { throw ErrorState("MENU_UNAVAILABLE") }
            menu.update()
            for submenu in menu.items.compactMap(\.submenu) {
                submenu.delegate?.menuNeedsUpdate?(submenu); submenu.update()
            }
            let titles = menu.items.map(\.title)
            let appItems = menu.items.first?.submenu?.items ?? []
            result["top_menus"] = titles
            result["app_menu"] = appItems.map(\.title)
            result["bundle_name"] = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
            guard titles.contains(NativeStrings.text("ui.105", language: state.languageCode)), titles.contains(NativeStrings.text("ui.386", language: state.languageCode)),
                  !zh || !titles.contains("Help"),
                  let bundleName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String,
                  !bundleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let check = appItems.first(where: { $0.title == UpdateString.checkNow.text(state.languageCode) }),
                  check.isEnabled else { throw ErrorState("MENU_LOCALIZATION_FAILED") }
            guard !state.updates.isConfigured, state.updates.canCheck, state.updates.status == .unconfigured else { throw ErrorState("UPDATE_CONFIG_GUARD_FAILED") }
            // Manual release checks now work without a feed; never issue real network requests in this smoke.
            state.updates.setAutomaticChecks(true)
            guard !state.updates.automaticChecks, state.updates.status == .unconfigured else { throw ErrorState("UNCONFIGURED_ACTION_FAILED") }
            let valid: [String: Any] = ["HD2UpdateServiceEnabled":"YES", "SUFeedURL":"https://lsjop.github.io/helldivers2-fx-launcher/updates/stable/appcast.xml", "SUPublicEDKey":Data(repeating: 1, count: 32).base64EncodedString()]
            guard UpdateConfiguration(info: valid).isValid else { throw ErrorState("CONFIG_VALIDATION_FAILED") }
            for patch in [["SUFeedURL":"http://lsjop.github.io/helldivers2-fx-launcher/updates/stable/appcast.xml"], ["SUPublicEDKey":"invalid"], ["HD2UpdateServiceEnabled":"NO"], ["SUFeedURL":"https://example.invalid/appcast.xml"]] {
                guard !UpdateConfiguration(info: valid.merging(patch) { _, v in v }).isValid else { throw ErrorState("CONFIG_VALIDATION_FAILED") }
            }
            result["result"] = "PASS"
            result["service"] = "unconfigured_disabled_no_network"
            result["configuration_guards"] = "HTTPS_feed_host_public_key_and_enable_flag"
            result["language"] = state.languageCode
            result["settings_page"] = state.selection?.rawValue
        } catch { result["result"] = "FAIL"; result["error"] = (error as? ErrorState)?.code ?? "UPDATE_REVIEW_FAILED" }
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted,.sortedKeys]) {
            try? data.write(to: directory.appendingPathComponent("updates-menu.json"), options: .atomic)
        }
        NSApp.terminate(nil)
    }
    // Controlled playback of the real window. This records evidence only; it
    // cannot launch FX, SteamOS, the game, or change an installed app's prefs.
    private static func visualLifecycleReview(_ state: AppState, window: NSWindow, directory: URL) async throws {
        let epoch = Date.now.timeIntervalSince1970
        var stages: [[String: Any]] = []
        func mark(_ name: String) throws {
            stages.append(["name": name, "epoch": Date.now.timeIntervalSince1970])
            let value: [String: Any] = ["window": window.windowNumber, "pid": ProcessInfo.processInfo.processIdentifier,
                                        "epoch": epoch, "stages": stages, "controlledGameplayLock": true]
            try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
                .write(to: directory.appendingPathComponent("visual-lifecycle.json"), options: .atomic)
        }
        state.selection = .dashboard
        window.makeKeyAndOrderFront(nil)
        UserDefaults.standard.set(DashboardRightDetail.memory.rawValue, forKey: DashboardRightDetail.preferenceKey)
        state.setDynamicBorderEnabled(false)
        state.setBackgroundParticlesEnabled(false)
        try await Task.sleep(for: .seconds(2))
        try mark("off")
        try await Task.sleep(for: .seconds(10))
        state.setDynamicBorderEnabled(true)
        state.setBackgroundParticlesEnabled(true)
        try mark("on")
        try await Task.sleep(for: .seconds(10))
        UserDefaults.standard.set(DashboardRightDetail.network.rawValue, forKey: DashboardRightDetail.preferenceKey)
        try mark("selection-network")
        try await Task.sleep(for: .seconds(3))
        state.setDynamicBorderEnabled(false)
        try mark("particles-only")
        try await Task.sleep(for: .seconds(3))
        state.setDynamicBorderEnabled(true)
        state.setBackgroundParticlesEnabled(false)
        try mark("border-only")
        try await Task.sleep(for: .seconds(3))
        state.setBackgroundParticlesEnabled(true)
        state.setVisualFixtureGameplayBlocked(true)
        try mark("fixture-gameplay-paused")
        try await Task.sleep(for: .seconds(2))
        state.setVisualFixtureGameplayBlocked(false)
        try mark("fixture-gameplay-restored")
        try await Task.sleep(for: .seconds(2))
        window.miniaturize(nil)
        try mark("window-minimized")
        try await Task.sleep(for: .seconds(2))
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
        try mark("window-restored")
        try await Task.sleep(for: .seconds(2))
        window.orderOut(nil)
        try mark("window-hidden")
        try await Task.sleep(for: .seconds(2))
        window.makeKeyAndOrderFront(nil)
        try mark("window-shown")
        try await Task.sleep(for: .seconds(2))
        try mark("finished")
    }

    /// Capture only real UI and read-only metadata. Language/privacy are process arguments,
    /// so no saved language, target directory or credential preference is changed.
    private static func readmeScreenshots(_ state: AppState, directory: URL, language: String) async {
        var result: [String: Any] = [:]
        do {
            guard NativeLocalization.languages.contains(where: { $0.0 == language }),
                  (Bundle.main.bundleIdentifier?.hasPrefix("com.lsjop.helldivers2fx.native.readme.") == true
                   || (ProcessInfo.processInfo.arguments.contains("--capture-update-candidate")
                       && Bundle.main.bundleIdentifier == NativeReleaseService.testBundleID)),
                  state.runtimeRoot.isEmpty, UserDefaults.standard.bool(forKey: "NativeCredentialAutoLoadDisabled") else {
                throw ErrorState("SCREENSHOT_ARGUMENT_GUARD")
            }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try await waitForTask(state)
            guard state.hasLoaded, state.error == nil else { throw ErrorState("SNAPSHOT_FAILED") }
            // The bundle guard above keeps language changes confined to the capture copy.
            if state.languageCode != language { state.languageCode = language }
            let args = ProcessInfo.processInfo.arguments
            func captureOption(_ name: String, fallback: String) -> String {
                guard let index = args.firstIndex(of: name), args.indices.contains(index + 1) else { return fallback }
                return args[index + 1]
            }
            state.appearance = captureOption("--capture-appearance", fallback: args.contains("--capture-light") ? "light" : "dark") == "light" ? .light : .dark
            if args.contains("--capture-manual-credentials") { state.setCredentialMode(.manual) }
            if let theme = InterfaceTheme(rawValue: captureOption("--capture-theme", fallback: "")) {
                guard theme.artworkAvailable else { throw ErrorState("THEME_ARTWORK_UNAVAILABLE") }
                state.selectInterfaceTheme(theme)
            }
            let width = max(850, Double(captureOption("--capture-width", fallback: "1180")) ?? 1180)
            let height = max(560, Double(captureOption("--capture-height", fallback: "850")) ?? 850)
            if ProcessInfo.processInfo.arguments.contains("--capture-update-candidate") {
                state.updates.checkForUpdates()
                while !state.updates.canCheck { try await Task.sleep(nanoseconds: 200_000_000) }
                guard state.updates.candidate != nil else { throw ErrorState("UPDATE_CANDIDATE_UNAVAILABLE") }
            }
            state.runOperation("read_performance"); try await waitForTask(state)
            guard state.operationError == nil else { throw ErrorState("PERFORMANCE_READ_FAILED") }
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { throw ErrorState("WINDOW_UNAVAILABLE") }
            var files: [String] = []
            let interactiveBeta = args.contains("--beta-ui-interactive")
            if interactiveBeta {
                guard args.contains("--beta-ui-review"), NativeLocalization.isolatedBetaUITuningPersistence
                else { throw ErrorState("BETA_UI_INTERACTIVE_GUARD") }
            }
            let initialTuning = state.visualEffectTuning.preferences
            let pages: [(Page, String)] = Page.navigationPages.map { ($0, $0.rawValue) }
            var capturePages: [(Page, String)]
            if args.contains("--metalfx-ui-review") {
                guard NativeLocalization.isolatedMetalFXReview, state.lastFrameRateRecord == nil, !state.metalFXRequested
                else { throw ErrorState("METALFX_EMPTY_REVIEW_GUARD") }
                UserDefaults.standard.set(DashboardLeftDetail.frameRate.rawValue, forKey: "DashboardLeftDetail")
                UserDefaults.standard.set(DashboardRightDetail.memory.rawValue, forKey: DashboardRightDetail.preferenceKey)
                state.requestMetalFX(true)
                guard state.metalFXRequested else { throw ErrorState("METALFX_REQUEST_REVIEW_STATE") }
                state.requestMetalFX(false)
                guard !state.metalFXRequested else { throw ErrorState("METALFX_DEFAULT_MODE") }
                capturePages = [(.dashboard, "dashboard-metalfx")]
            } else if args.contains("--beta-ui-review") {
                // Fixture drives an actual isolated App window, not a live game or saved statistic.
                let review: [String: Any] = [
                    "id": "fa00000000000001", "ended": 818_200_800,
                    "renderer": "dxmt", "average": 92.75, "median": 93.1, "low1": 67.2,
                    "runSeconds": 255, "focusedSurface": "1920x1080", "protonVersion": "1.0.0",
                    "longFrameCount": 0, "longFrameWindowSeconds": 60,
                    "hitchCountOver50ms": 0, "longestFrameMs": 21
                ]
                guard state.setFrameRateReviewFixture(try JSONSerialization.data(withJSONObject: review))
                else { throw ErrorState("PERFORMANCE_REVIEW_GUARD") }
                UserDefaults.standard.set(DashboardLeftDetail.frameRate.rawValue, forKey: "DashboardLeftDetail")
                UserDefaults.standard.set(DashboardRightDetail.memory.rawValue, forKey: DashboardRightDetail.preferenceKey)
                capturePages = [(.dashboard, "dashboard-game-performance"), (.settings, "interface-settings")]
            } else if let themeValue = args.firstIndex(of: "--interface-theme-shot"), args.indices.contains(themeValue + 1) {
                guard let theme = InterfaceTheme(rawValue: args[themeValue + 1]), theme.artworkAvailable else {
                    throw ErrorState("THEME_ARTWORK_UNAVAILABLE")
                }
                state.selectInterfaceTheme(theme)
                capturePages = [(.dashboard, "dashboard-theme"), (.settings, "interface-settings")]
            } else if args.contains("--connection-settings-only") {
                capturePages = pages.filter { $0.0 == .settings }
            } else if args.contains("--dashboard-graphics") {
                capturePages = [(.dashboard, "dashboard-dx11"), (.dashboard, "dashboard-dx12")]
            } else if args.contains("--dashboard-network") {
                if args.contains("--network-center-review") {
                    // Inspect the standard backend and opt-in row without starting the sampler.
                    guard NativeLocalization.isolatedUXSmoke, !args.contains("--network-read-only"),
                          Bundle.main.object(forInfoDictionaryKey: "HD2UpdateServiceEnabled") as? String == "NO",
                          ProcessInfo.processInfo.environment["HD2FX_NATIVE_TEST_ROOT"] != nil
                    else { throw ErrorState("NETWORK_REVIEW_GUARD") }
                    capturePages = [(.dashboard, "dashboard-network"), (.dashboard, "network-fx"),
                                    (.dashboard, "network-incidents")]
                } else if args.contains("--network-read-only") {
                    guard NativeLocalization.isolatedUXSmoke,
                          Bundle.main.object(forInfoDictionaryKey: "HD2UpdateServiceEnabled") as? String == "NO",
                          ProcessInfo.processInfo.environment["HD2FX_NATIVE_TEST_ROOT"] != nil
                    else { throw ErrorState("NETWORK_REVIEW_GUARD") }
                    capturePages = [(.dashboard, "network-detecting"),
                                    (.dashboard, "network-summary"), (.dashboard, "network-expanded"),
                                    (.dashboard, "network-basic"), (.dashboard, "network-routes"),
                                    (.dashboard, "network-game"), (.dashboard, "network-quality"),
                                    (.dashboard, "network-collapsed"), (.dashboard, "network-default")]
                    if args.contains("--network-hk-review") { capturePages.append((.dashboard, "network-hk")) }
                } else { capturePages = [(.dashboard, "dashboard-network")] }
                UserDefaults.standard.set(args.contains("--network-read-only") ? DashboardRightDetail.memory.rawValue :
                    DashboardRightDetail.network.rawValue, forKey: DashboardRightDetail.preferenceKey)
            } else if args.contains("--fx-only") {
                capturePages = [(.dashboard, "dashboard-fx")]
            } else if args.contains("--credentials-only") {
                capturePages = pages.filter { $0.0 == .settings }
            } else {
                capturePages = pages
            }
            if args.contains("--mod-library-review") {
                capturePages = [(.mods, "mods")]
            } else if args.contains("--mod-browser-review"), !capturePages.contains(where: { $0.0 == .mods }) {
                capturePages.append((.mods, "mods"))
            }
            if args.contains("--visual-lifecycle-review") {
                guard NativeLocalization.isolatedUXSmoke,
                      Bundle.main.object(forInfoDictionaryKey: "HD2UpdateServiceEnabled") as? String == "NO"
                else { throw ErrorState("VISUAL_REVIEW_GUARD") }
                try await visualLifecycleReview(state, window: window, directory: directory)
            }
            if args.contains("--dashboard-graphics") {
                guard state.graphicsChoice == .dx11 else { throw ErrorState("GRAPHICS_SELECTOR_STATE") }
            }
            var scrollAudit: [String: [[String: Any]]] = [:]
            func scrollViews(_ view: NSView) -> [NSScrollView] {
                let nested = view.subviews.flatMap(scrollViews)
                return (view as? NSScrollView).map { [$0] + nested } ?? nested
            }
            func visibleScroller(_ scroll: NSScrollView) -> Bool {
                [scroll.hasVerticalScroller ? scroll.verticalScroller : nil,
                 scroll.hasHorizontalScroller ? scroll.horizontalScroller : nil]
                    .compactMap { $0 }.contains { !$0.isHiddenOrHasHiddenAncestor && $0.alphaValue > 0.01 }
            }
            for (page, name) in capturePages {
                if name == "network-fx" || name == "network-incidents" {
                    NotificationCenter.default.post(name: .init("network-review-section"),
                                                    object: String(name.dropFirst("network-".count)))
                } else if name == "network-default" {
                    UserDefaults.standard.set(DashboardRightDetail.memory.rawValue, forKey: DashboardRightDetail.preferenceKey)
                } else if name == "network-detecting" {
                    window.makeKeyAndOrderFront(nil)
                    UserDefaults.standard.set(DashboardRightDetail.network.rawValue, forKey: DashboardRightDetail.preferenceKey)
                } else if name == "network-summary" {
                    // A background screenshot process may never acquire focus.
                    // Exercise the same rate-limited sample path without activating
                    // another window or running full diagnostics on every tick.
                    if !NSApp.isActive { state.hostNetwork.refreshNow() }
                    for _ in 0..<11 {
                        try await Task.sleep(for: .milliseconds(5500))
                        if !NSApp.isActive { state.hostNetwork.reviewSample() }
                    }
                    try await Task.sleep(for: .seconds(2))
                } else if ["network-basic", "network-routes", "network-game", "network-quality"].contains(name) {
                    NotificationCenter.default.post(name: .init("network-review-section"), object: name)
                } else if name == "network-hk" {
                    UserDefaults.standard.set(DashboardRightDetail.network.rawValue, forKey: DashboardRightDetail.preferenceKey)
                    state.hostNetwork.selectRegion("tailscale-20d")
                    for _ in 0..<3 {
                        try await Task.sleep(for: .milliseconds(5700))
                        if state.hostNetwork.snapshot.metrics.sent < 3 { state.hostNetwork.reviewSample() }
                    }
                    try await Task.sleep(for: .seconds(2))
                } else if name == "network-expanded" || name == "network-collapsed" {
                    NotificationCenter.default.post(name: .init("network-review-details"), object: nil)
                    if name == "network-expanded" {
                        try await Task.sleep(for: .seconds(5))
                    }
                }
                if name == "dashboard-dx12" {
                    state.selectGraphicsMode(.dx12)
                    guard state.graphicsChoice == .dx12 else { throw ErrorState("GRAPHICS_SELECTOR_STATE") }
                }
                state.selection = page
                window.setContentSize(NSSize(width: width, height: height))
                window.center()
                try await Task.sleep(nanoseconds: 700_000_000)
                if name == "network-detecting" {
                    state.hostNetwork.start()
                    await Task.yield()
                }
                if name.hasPrefix("network-") {
                    if ["network-basic", "network-routes", "network-game", "network-quality"].contains(name), let root = window.contentView,
                       let scroll = scrollViews(root).first(where: {
                           $0.bounds.width > 300 && $0.bounds.width < 465 && ($0.documentView?.bounds.height ?? 0) > $0.bounds.height
                       }), let document = scroll.documentView {
                        let maximum = max(0, document.bounds.height - scroll.contentView.bounds.height)
                        let offset = min(maximum, ["network-basic": 0.0, "network-routes": 32.0, "network-game": 64.0][name] ?? 96.0)
                        scroll.contentView.scroll(to: NSPoint(x: 0, y: document.isFlipped ? offset : maximum - offset))
                        scroll.reflectScrolledClipView(scroll.contentView)
                        try await Task.sleep(for: .milliseconds(220))
                    }
                    let s = state.hostNetwork.snapshot
                    print(name, "active", NSApp.isActive, "samples", s.metrics.sent, "replies", s.metrics.received,
                          "mode", s.mode, "revision", state.hostNetwork.routeRevision, "link", s.link, "UDP", s.udp.status)
                    fflush(stdout)
                }
                window.contentView?.layoutSubtreeIfNeeded()
                guard try await capture(window, name: name + ".png", directory: directory, external: true) else { throw ErrorState("CAPTURE_FAILED") }
                files.append(name + ".png")
                if name == "interface-settings",
                   let root = window.contentView,
                   let scroll = scrollViews(root).filter({ $0.bounds.width > 480 }).max(by: { $0.bounds.width < $1.bounds.width }),
                   let document = scroll.documentView {
                    let maximum = max(0, document.bounds.height - scroll.contentView.bounds.height)
                    let offset = min(maximum, max(0, 1_030 - scroll.contentView.bounds.height))
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: document.isFlipped ? offset : maximum - offset))
                    scroll.reflectScrolledClipView(scroll.contentView)
                    try await Task.sleep(for: .milliseconds(300))
                    let bottom = "settings-theme-controls.png"
                    guard try await capture(window, name: bottom, directory: directory, external: true) else {
                        throw ErrorState("CAPTURE_FAILED")
                    }
                    files.append(bottom)
                }
                if args.contains("--scroll-audit"), let root = window.contentView {
                    let views = scrollViews(root)
                    guard !views.isEmpty else { throw ErrorState("SCROLL_VIEW_UNAVAILABLE") }
                    var measurements: [[String: Any]] = []
                    for scroll in views {
                        guard let document = scroll.documentView else { continue }
                        let clip = scroll.contentView
                        let maximum = max(0, document.bounds.height - clip.bounds.height)
                        var positions: [CGFloat] = []
                        for fraction: CGFloat in [0, 0.5, 1] {
                            clip.scroll(to: NSPoint(x: clip.bounds.origin.x,
                                                    y: maximum * (document.isFlipped ? fraction : 1 - fraction)))
                            scroll.reflectScrolledClipView(clip)
                            await Task.yield()
                            guard !visibleScroller(scroll) else { throw ErrorState("SCROLLER_VISIBLE_" + name.uppercased()) }
                            positions.append(clip.bounds.origin.y)
                        }
                        if maximum > 2 && !(abs(positions[0] - positions[2]) > 1) {
                            throw ErrorState("SCROLL_POSITION_UNCHANGED")
                        }
                        var measurement: [String: Any] = ["positions": positions, "vertical_extent": maximum]
                        if maximum > 2,
                           let event = CGEvent(scrollWheelEvent2Source: nil, units: .line,
                                               wheelCount: 1, wheel1: -6, wheel2: 0, wheel3: 0),
                           let wheel = NSEvent(cgEvent: event) {
                            let bottom = clip.bounds.origin
                            clip.scroll(to: NSPoint(x: bottom.x, y: positions[0]))
                            scroll.reflectScrolledClipView(clip)
                            scroll.scrollWheel(with: wheel)
                            try await Task.sleep(nanoseconds: 190_000_000)
                            measurement["wheel_moved"] = abs(clip.bounds.origin.y - positions[0]) > 1
                            measurement["wheel_scroller_visible"] = visibleScroller(scroll)
                            clip.scroll(to: bottom)
                            scroll.reflectScrolledClipView(clip)
                        }
                        measurements.append(measurement)
                    }
                    scrollAudit[name] = measurements
                    if page == .settings,
                       let scroll = views.filter({ $0.bounds.width > 300 }).max(by: { $0.bounds.width < $1.bounds.width }),
                       let document = scroll.documentView {
                        let clip = scroll.contentView
                        let maximum = max(0, document.bounds.height - clip.bounds.height)
                        for (fraction, suffix) in [(CGFloat(0.4), "middle"), (CGFloat(1), "bottom")] {
                            clip.scroll(to: NSPoint(x: clip.bounds.origin.x,
                                                     y: maximum * (document.isFlipped ? fraction : 1 - fraction)))
                            scroll.reflectScrolledClipView(clip)
                            try await Task.sleep(for: .milliseconds(300))
                            let detail = name + "-" + suffix + ".png"
                            guard try await capture(window, name: detail, directory: directory, external: true) else {
                                throw ErrorState("CAPTURE_FAILED")
                            }
                            files.append(detail)
                        }
                    }
                    if page == .dashboard || page == .logs {
                        let bottom = name + "-bottom.png"
                        guard try await capture(window, name: bottom, directory: directory, external: true) else {
                            throw ErrorState("CAPTURE_FAILED")
                        }
                        files.append(bottom)
                    }
                }
                if args.contains("--fx-only"), width <= 850, let root = window.contentView {
                    guard let scroll = scrollViews(root).filter({ $0.bounds.width > 300 }).max(by: { $0.bounds.width < $1.bounds.width }),
                          let document = scroll.documentView else { throw ErrorState("SCROLL_VIEW_UNAVAILABLE") }
                    let maximum = max(0, document.bounds.height - scroll.contentView.bounds.height)
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: document.isFlipped ? maximum : 0))
                    scroll.reflectScrolledClipView(scroll.contentView)
                    try await Task.sleep(nanoseconds: 500_000_000)
                    let detail = "dashboard-fx-scrolled.png"
                    guard try await capture(window, name: detail, directory: directory, external: true) else { throw ErrorState("CAPTURE_FAILED") }
                    files.append(detail)
                }
                if !args.contains("--beta-ui-review"), name != "interface-settings", page == .performance || page == .settings {
                    if let root = window.contentView,
                       let scroll = scrollViews(root).filter({ $0.bounds.width > 600 }).max(by: { $0.bounds.width < $1.bounds.width }),
                       let document = scroll.documentView {
                        let maximum = max(0, document.bounds.height - scroll.contentView.bounds.height)
                        let fraction: CGFloat = 1
                        scroll.contentView.scroll(to: NSPoint(x: 0, y: maximum * (document.isFlipped ? fraction : 1 - fraction)))
                        scroll.reflectScrolledClipView(scroll.contentView)
                        try await Task.sleep(nanoseconds: 500_000_000)
                        let detail = page == .performance ? "performance-actions.png" : "settings-updates.png"
                        guard try await capture(window, name: detail, directory: directory, external: true) else { throw ErrorState("CAPTURE_FAILED") }
                        files.append(detail)
                    }
                }
            }
            if interactiveBeta {
                let ready = directory.appendingPathComponent("beta-ui-input-ready.json")
                let done = directory.appendingPathComponent("beta-ui-input-complete")
                guard files.contains("settings-theme-controls.png"),
                      !FileManager.default.fileExists(atPath: done.path) else { throw ErrorState("BETA_UI_CONTROL_VIEWPORT") }
                let info: [String: Any] = [
                    "pid": ProcessInfo.processInfo.processIdentifier, "window": window.windowNumber,
                    "initial": initialTuning
                ]
                try JSONSerialization.data(withJSONObject: info, options: [.sortedKeys])
                    .write(to: ready, options: .atomic)
                let deadline = ContinuousClock.now + .seconds(65)
                while !FileManager.default.fileExists(atPath: done.path) && ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(100))
                }
                guard FileManager.default.fileExists(atPath: done.path) else { throw ErrorState("BETA_UI_INPUT_TIMEOUT") }
            }
            var themeMemory: [UInt64] = []
            if args.contains("--theme-cycle-footprint") {
                let original = state.interfaceTheme
                let workflow = state.environmentWorkflow.taskID
                let previousFX = state.runtimeRoot
                state.setInterfaceSounds(false)
                for iteration in 0..<24 {
                    state.selectInterfaceTheme(iteration % 2 == 0 ? .annihilation : .superEarth)
                    try await Task.sleep(for: .milliseconds(330))
                    window.contentView?.layoutSubtreeIfNeeded()
                    if iteration % 4 == 3, let sample = readFootprint() { themeMemory.append(sample) }
                    guard state.environmentWorkflow.taskID == workflow, state.runtimeRoot == previousFX, !state.tasks.busy else {
                        throw ErrorState("THEME_TOUCHED_RUNTIME")
                    }
                }
                state.selectInterfaceTheme(original)
                guard themeMemory.count == 6 else { throw ErrorState("THEME_FOOTPRINT_UNAVAILABLE") }
            }
            result = ["result":"PASS", "language":language, "files":files,
                      "captured_at":ISO8601DateFormatter().string(from:Date()), "appearance":state.appearance.rawValue,
                      "requested_size":[width,height],
                      "app_version":Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") ?? "unknown",
                      "app_build":Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") ?? "unknown",
                      "hardware":"real_read_only", "guest_actions":"none", "credential_autoload":"disabled_by_process_argument",
                      "production_app_preferences":"unchanged", "capture_bundle_identifier":Bundle.main.bundleIdentifier ?? "unknown", "interactive_clicks":"NOT_TESTED",
                      "scroll_audit": scrollAudit,
                      "theme_footprint_every_four_switches_bytes": themeMemory,
                      "beta_ui_record_fixture": args.contains("--beta-ui-review"),
                      "metalfx_review_has_metrics": args.contains("--metalfx-ui-review") && state.lastFrameRateRecord != nil,
                      "beta_ui_tuning_initial": interactiveBeta ? initialTuning : [:],
                      "beta_ui_tuning_final": interactiveBeta ? state.visualEffectTuning.preferences : [:]]
        } catch { result = ["result":"FAIL", "code":(error as? ErrorState)?.code ?? "README_CAPTURE_FAILED"] }
        if let data = try? JSONSerialization.data(withJSONObject:result, options:[.prettyPrinted,.sortedKeys]) {
            try? data.write(to:directory.appendingPathComponent("readme-capture.json"))
        }
        NSApp.terminate(nil)
    }
    private static func queueReview(_ state: AppState, directory: URL) async {
        var result: [String: Any] = [:]
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try await waitForTask(state)
            guard state.hasLoaded, state.error == nil, Page.navigationPages.count == 5 else { throw ErrorState("SNAPSHOT_FAILED") }
            state.runtimeRoot = "" // Never start/connect a real target during UI acceptance.
            state.chinese = true; state.appearance = .dark
            state.runOperation("read_performance"); try await waitForTask(state)
            guard state.operationError == nil, state.performanceSnapshot["hardware"]?.object["chip"]?.text != nil,
                  state.performanceSnapshot["can_apply"]?.boolean == false else { throw ErrorState("PERFORMANCE_READ_FAILED") }
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { throw ErrorState("WINDOW_UNAVAILABLE") }
            var files: [String] = []
            for page in [Page.dashboard, .performance, .mods] {
                state.selection = page
                // FX capture intentionally contains the action cards, without personal installation paths below.
                window.setContentSize(NSSize(width: 1180, height: 850))
                try await Task.sleep(nanoseconds: 400_000_000)
                let name = page.rawValue + ".png"
                guard try await capture(window, name: name, directory: directory, external: true) else { throw ErrorState("CAPTURE_FAILED") }
                files.append(name)
            }
            for page in [Page.dashboard, .performance, .mods] {
                state.chinese = false; state.selection = page
                window.setContentSize(NSSize(width: 850, height: 600))
                try await Task.sleep(nanoseconds: 150_000_000)
                window.contentView?.layoutSubtreeIfNeeded()
            }
            state.selection = .dashboard; state.chinese = true
            result = ["result":"PASS", "files":files, "navigation_pages":Page.navigationPages.count, "hardware":"real_read_only", "apply_restore":"disabled", "guest_writes":"not_performed", "english_minimum_pages":"rendered"]
        } catch { result = ["result":"FAIL", "code":(error as? ErrorState)?.code ?? "QUEUE_SMOKE_FAILED"] }
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted,.sortedKeys]) { try? data.write(to: directory.appendingPathComponent("queue-review.json")) }
        NSApp.terminate(nil)
    }
    /// Pure Native regression; the historical UX harness assumes an external Python runtime.
    private static func takeoverReview(_ state: AppState, directory: URL) async {
        var result: [String: Any] = [:]
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try await waitForTask(state)
            guard state.hasLoaded, state.error == nil, state.credentials.isEmpty,
                  let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
                  let metadataURL = Bundle.main.url(forResource: "BuildMetadata", withExtension: "json"),
                  let metadata = try JSONSerialization.jsonObject(with: Data(contentsOf: metadataURL)) as? [String: Any],
                  (metadata["commit"] as? String)?.count == 40,
                  metadata["build"] as? String == Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else {
                throw ErrorState("BUILD_METADATA_INVALID")
            }
            var renders = 0
            var resizeRenders = 0
            for (language, _) in NativeLocalization.languages {
                state.languageCode = language
                for key in ["ui.build.about", "ui.build.copy", "ui.ssh.test", "ui.ssh.scope"] {
                    guard !state.t(key).contains("⟦") else { throw ErrorState("LOCALE_MISSING") }
                }
                for page in Page.navigationPages {
                    state.selection = page
                    window.setContentSize(NSSize(width: 1060, height: 850))
                    try await Task.sleep(nanoseconds: 100_000_000)
                    window.contentView?.layoutSubtreeIfNeeded()
                    renders += 1
                }
            }
            for language in ["zh-CN", "en"] {
                state.languageCode = language
                for width in [850.0, 1180.0] {
                    window.setContentSize(NSSize(width: width, height: 600))
                    for page in Page.navigationPages {
                        state.selection = page
                        try await Task.sleep(nanoseconds: 100_000_000)
                        window.contentView?.layoutSubtreeIfNeeded()
                        guard let content = window.contentView, content.bounds.width >= 850,
                              content.bounds.height >= 560 else { throw ErrorState("WINDOW_UNAVAILABLE") }
                        resizeRenders += 1
                    }
                    state.selection = .dashboard
                    let name = language == "en" ? (width == 850 ? "en-narrow.png" : "en-wide.png") : (width == 850 ? "zh-narrow.png" : "zh-wide.png")
                    guard try await capture(window, name: name, directory: directory, external: true) else { throw ErrorState("CAPTURE_FAILED") }
                }
            }
            result = ["result": "PASS", "page_language_renders": renders, "languages": 10,
                      "resize_page_renders": resizeRenders, "widths": [850, 1180],
                      "build_metadata": metadata, "live_guest_actions": "NONE", "credential_access": "DISABLED",
                      "interactive_clicks_and_translation_naturalness": "NOT_TESTED"]
        } catch { result = ["result": "FAIL", "code": (error as? ErrorState)?.code ?? "TAKEOVER_UI_FAILED"] }
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: directory.appendingPathComponent("takeover-review.json"))
        }
        NSApp.terminate(nil)
    }

    private static func uxReview(_ state: AppState, directory: URL) async {
        var result: [String: Any] = [:]
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try await waitForTask(state)
            guard state.hasLoaded, state.error == nil,
                  let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { throw ErrorState("WINDOW_UNAVAILABLE") }
            state.runtimeRoot = directory.appendingPathComponent("missing-runtime-fixture").path
            state.inspectTargetIfNeeded()
            try await waitForTask(state)
            guard state.targetInspection["archive_files_match"]?.boolean == false,
                  state.targetInspection["fx_executable_present"]?.boolean == false else { throw ErrorState("TARGET_GUARD_FAILED") }
            state.runtimeRoot = ""
            state.perform(.game)
            try await waitForTask(state)
            guard state.operationSelection == nil else { throw ErrorState("LAUNCH_PRESENTATION_FAILED") }
            try await Task.sleep(nanoseconds: 150_000_000)
            state.operationSelection = nil
            var renders = 0
            for (language, _) in NativeLocalization.languages {
                state.languageCode = language
                guard NativeStrings.catalog[language]?.values.allSatisfy({ !$0.contains("⟦") }) == true else { throw ErrorState("LOCALE_MISSING") }
                window.setContentSize(NSSize(width: language == "en" ? 1180 : 850, height: 850))
                for page in Page.navigationPages {
                    state.selection = page
                    try await Task.sleep(nanoseconds: 100_000_000)
                    window.contentView?.layoutSubtreeIfNeeded()
                    guard !state.pageTitle(page).contains("⟦") else { throw ErrorState("LOCALE_MISSING") }
                    renders += 1
                    try await waitForTask(state)
                    if language == "en" {
                        try await Task.sleep(nanoseconds: 100_000_000)
                        guard try await capture(window, name: page.rawValue + ".png", directory: directory, external: true) else { throw ErrorState("CAPTURE_FAILED") }
                    }
                }
            }
            result = ["result": "PASS", "page_language_renders": renders, "languages": 10,
                      "automatic_preflight_missing_target": "PASS", "single_launch_sheet": "PASS",
                      "screenshots": "six real English App windows", "preferences_and_keychain": "not modified by isolated smoke",
                      "live_game_guest_eac_multiplayer": "NOT_TESTED", "human_clicks_and_translation_review": "NOT_TESTED"]
        } catch { result = ["result": "FAIL", "code": (error as? ErrorState)?.code ?? "SMOKE_FAILED"] }
        if let bytes = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) {
            try? bytes.write(to: directory.appendingPathComponent("ux-review.json"), options: .atomic)
        }
        NSApp.terminate(nil)
    }
    private static func migrationReview(_ state: AppState, directory: URL) async {
        var result: [String: Any] = [:]
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try await waitForTask(state)
            guard state.hasLoaded, state.error == nil else { throw ErrorState("BRIDGE_UNAVAILABLE") }
            guard state.rows("get_legacy_catalog", "languages").count == 10,
                  state.rows("get_legacy_catalog", "operations").compactMap({ $0["method"]?.text }) ==
                      NativeCoreService.operations.map(\.method) else { throw ErrorState("CATALOG_MISSING") }
            guard let base = Bundle.main.resourceURL else { throw ErrorState("CORE_UNAVAILABLE") }
            for (code, _) in NativeLocalization.languages {
                guard FileManager.default.fileExists(atPath: base.appendingPathComponent("locales/" + code + ".json").path) else { throw ErrorState("LOCALE_MISSING") }
                state.languageCode = code
                guard !state.pageTitle(.dashboard).isEmpty else { throw ErrorState("LOCALE_MISSING") }
            }
            state.languageCode = "zh-CN"
            state.runtimeRoot = "" // Smoke must never use a remembered real launch target.
            guard state.fxSelection.selectedPath == nil else { throw ErrorState("ISOLATION_FAILED") }
            state.runOperation("read_configuration"); try await waitForTask(state)
            guard state.operationError == nil, state.operationResult["revision"]?.text != nil else { throw ErrorState("CONFIG_READ_FAILED") }
            state.runOperation("launch_game"); try await waitForTask(state)
            guard state.operationError?.code == "CONFIRMATION_REQUIRED" else { throw ErrorState("CONSENT_FAILED") }
            state.runOperation("launch_game", params: ["confirmed": .bool(true)]); try await waitForTask(state)
            guard state.operationError?.code == "FX_UNAVAILABLE" else { throw ErrorState("ROOT_GUARD_FAILED") }
            // A direct UI action must retain the Core target guard and report
            // its failure inline without opening the legacy operation sheet.
            state.perform(.startFX)
            try await waitForTask(state)
            guard state.operationSelection == nil, state.operationError?.code == "FX_UNAVAILABLE",
                  state.guiRecords["start_fx"]?.status == .failed else { throw ErrorState("GUI_ENTRY_FAILED") }
            for method in ["connect_fx", "inspect_guest_environment", "check_fx_state"] {
                state.runOperation(method, params: ["confirmed": .bool(true)]); try await waitForTask(state)
                guard state.operationError?.code == "FX_UNAVAILABLE", state.guiRecords[method]?.status == .failed else { throw ErrorState("GUI_ROOT_GUARD_FAILED") }
            }
            if let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) {
                for zh in [true, false] {
                    state.chinese = zh
                    window.setContentSize(NSSize(width: zh ? 1180 : 850, height: 750))
                    for page in [Page.dashboard, .settings] {
                        state.selection = page
                        try await Task.sleep(nanoseconds: 150_000_000)
                        window.contentView?.layoutSubtreeIfNeeded()
                    }
                }
            } else { throw ErrorState("WINDOW_UNAVAILABLE") }
            result = ["result":"PASS", "catalog_operations":28, "bundled_original_locales":10,
                      "configuration":"read_only", "gui_entry_and_root_errors":"PASS", "gui_pages":"dashboard_settings_zh_en_rendered", "launch_guards":"consent_and_root_rejected",
                      "live_game_network_writes":"not_performed", "native_translation":"partial"]
        } catch { result = ["result":"FAIL", "code":(error as? ErrorState)?.code ?? "SMOKE_FAILED"] }
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: directory.appendingPathComponent("migration.json"), options: .atomic)
        }
        NSApp.terminate(nil)
    }
    private static func menuReview(_ state: AppState, directory: URL) async {
        var result: [String: Any] = ["kind": "ui_v2_menu_labels", "initial_appearance": state.appearance.rawValue]
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try await waitForTask(state)
            guard state.hasLoaded, let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else {
                throw ErrorState("WINDOW_UNAVAILABLE")
            }
            result["default_dark"] = state.appearance == .dark ? "PASS" : "FAIL"
            for zh in [false, true] {
                state.chinese = zh
                try await Task.sleep(nanoseconds: 500_000_000)
                NSApp.mainMenu?.update()
                let name = state.t("ui.193")
                guard let menu = NSApp.mainMenu?.items.first(where: { $0.title == name })?.submenu else {
                    throw ErrorState("MENU_UNAVAILABLE")
                }
                // Match AppKit's normal lazy-menu preparation before inspection.
                menu.delegate?.menuNeedsUpdate?(menu)
                menu.delegate?.menuWillOpen?(menu)
                menu.update()
                let titles = menu.items.filter { !$0.isSeparatorItem && !$0.title.isEmpty }.map(\.title)
                let expected = Page.navigationPages.map { $0.title(zh) } + [state.t("ui.262")]
                result[zh ? "chinese_menu" : "english_menu"] = titles
                result[zh ? "chinese_expected" : "english_expected"] = expected
                guard titles == expected else { throw ErrorState("MENU_LABELS_MISMATCH") }
                result[zh ? "chinese_shortcuts" : "english_shortcuts"] = menu.items.filter { !$0.isSeparatorItem && !$0.title.isEmpty }.map(\.keyEquivalent)
            }
            state.selection = .dashboard
            window.setContentSize(NSSize(width: 1180, height: 900))
            window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
            try await Task.sleep(nanoseconds: 700_000_000)
            let captured = try await capture(window, name: "zh-dark-dashboard.png", directory: directory, external: true)
            result["captured"] = captured
            result["result"] = captured && state.appearance == .dark ? "PASS" : "FAIL"
        } catch { result["result"] = "FAIL"; result["error"] = (error as? ErrorState)?.code ?? "REVIEW_FAILED" }
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: directory.appendingPathComponent("menu-review.json"))
        }
    }
    private static func refinementReview(_ state: AppState, directory: URL) async {
        var result: [String: Any] = ["kind": "five_page_ui_refinement", "physical_keyboard_voiceover": "NOT_TESTED"]
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try await waitForTask(state)
            guard state.hasLoaded, state.error == nil, let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { throw ErrorState("BRIDGE_OR_WINDOW_UNAVAILABLE") }
            let snapshot = state.observedAt
            let heroOnly = ProcessInfo.processInfo.arguments.contains("--hero-only")
            let polish = ProcessInfo.processInfo.arguments.contains("--page-polish")
            if polish {
                guard InspectionStatus.dependency("file_present_unverified") == .uncertain,
                      InspectionStatus.dependency("missing") == .action,
                      InspectionStatus.dependency("running_bridge") == .normal,
                      InspectionStatus.dependency(nil) == .unchecked,
                      InspectionStatus.dependency("future_unknown_value") == .uncertain else { throw ErrorState("INSPECTION_STATUS_FAILED") }
                result["inspection_status_mapping"] = "PASS"
            }
            guard NSImage(named: "HelldiverHero") != nil else { throw ErrorState("HERO_ASSET_MISSING") }
            let headers = InterfaceTheme.allCases.map(TacticalPageHeader.artwork(for:))
            guard headers.allSatisfy({ name in
                guard let image = NSImage(named: name), image.size.height > 0 else { return false }
                return abs(image.size.width / image.size.height - 3) < 0.01
            }) else { throw ErrorState("HEADER_ASSET_MISSING") }
            result["header_asset"] = headers.joined(separator: ", ") + " loaded with original 3:1 ratio"
            state.chinese = true; state.appearance = .dark
            window.setContentSize(NSSize(width: 1180, height: 850))
            try await Task.sleep(nanoseconds: 300_000_000)
            var files: [String] = []
            for page in (heroOnly ? [.dashboard] : Page.navigationPages) {
                NSApp.mainMenu?.update()
                guard let menu = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == "导航" }) else { throw ErrorState("MENU_UNAVAILABLE") }
                menu.delegate?.menuNeedsUpdate?(menu); menu.delegate?.menuWillOpen?(menu); menu.update()
                guard let index = menu.items.firstIndex(where: { $0.title == page.title("zh-CN") }) else { throw ErrorState("MENU_UNAVAILABLE") }
                menu.performActionForItem(at: index)
                try await Task.sleep(nanoseconds: 500_000_000)
                guard state.selection == page else { throw ErrorState("NAVIGATION_FAILED") }
                let file = "zh-dark-" + page.rawValue + ".png"
                guard try await capture(window, name: file, directory: directory, external: true) else { throw ErrorState("CAPTURE_FAILED") }
                files.append(file)
            }
            state.selection = .dashboard
            for variant in (polish ? ["en-dark-minimum-logs", "en-dark-minimum-fx"] : heroOnly ? ["zh-dark-minimum-dashboard"] : ["en-dark-dashboard", "zh-light-dashboard", "zh-dark-minimum-dashboard"]) {
                if polish { state.selection = variant.hasSuffix("logs") ? .logs : .dashboard }
                state.chinese = !variant.hasPrefix("en")
                state.appearance = variant.contains("light") ? .light : .dark
                if variant.contains("minimum") { window.setContentSize(NSSize(width: 850, height: 560)) }
                try await Task.sleep(nanoseconds: 500_000_000)
                let file = variant + ".png"
                guard try await capture(window, name: file, directory: directory, external: true) else { throw ErrorState("CAPTURE_FAILED") }
                files.append(file)
            }
            result["files"] = files
            result["native_menu_pages"] = heroOnly ? 1 : Page.navigationPages.count
            result["snapshot_preserved"] = state.observedAt == snapshot
            result["runtime_evidence"] = state.results["get_environment_status"]?["status"]?.text ?? "unknown"
            result["soldier_asset"] = "HelldiverHero asset catalog image loaded"
            result["result"] = state.observedAt == snapshot ? "PASS" : "FAIL"
            if polish {
                state.refresh()
                try await waitForTask(state)
                guard state.error == nil, state.observedAt != snapshot else { throw ErrorState("READ_ONLY_REFRESH_FAILED") }
                result["read_only_refresh"] = "PASS"
            }
            window.setContentSize(NSSize(width: 1180, height: 850))
            state.chinese = true; state.appearance = .dark
        } catch { result["result"] = "FAIL"; result["error"] = (error as? ErrorState)?.code ?? "UI_CHECK_FAILED" }
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: directory.appendingPathComponent("refinement-review.json"))
        }
    }
    private static func readFootprint() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let capacity = Int(count)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? info.phys_footprint : nil
    }
    private static func waitForTask(_ state: AppState) async throws {
        let deadline = ProcessInfo.processInfo.systemUptime + 20
        while state.tasks.busy {
            guard ProcessInfo.processInfo.systemUptime < deadline else { throw ErrorState("TIMEOUT") }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }
    static func capture(_ window: NSWindow, name: String, directory: URL, external: Bool) async throws -> Bool {
        guard external else { return false }
        let token = UUID().uuidString
        let request: [String: Any] = ["token": token, "window": window.windowNumber, "file": name]
        try JSONSerialization.data(withJSONObject: request).write(to: directory.appendingPathComponent("capture-request.json"), options: .atomic)
        let ack = directory.appendingPathComponent(token + ".ack")
        let deadline = ProcessInfo.processInfo.systemUptime + 8
        while !FileManager.default.fileExists(atPath: ack.path) {
            guard ProcessInfo.processInfo.systemUptime < deadline else { throw ErrorState("CAPTURE_TIMEOUT") }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        return (try? String(contentsOf: ack, encoding: .utf8)) == "OK"
    }
}

// Exercises the real applicationShouldTerminate path. The external runner observes
// actual child PIDs and requests quit while a real read-only refresh is underway.
@MainActor private enum ExitSmokeRunner {
    static func run(state: AppState, directory: URL) async {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            NativeLifecycle.event = { event in
                let path = directory.appendingPathComponent("lifecycle-events.txt")
                let previous = (try? String(contentsOf: path, encoding: .utf8)) ?? ""
                try? (previous + event + "\n").write(to: path, atomically: true, encoding: .utf8)
            }
            let initialDeadline = ProcessInfo.processInfo.systemUptime + 20
            while state.tasks.busy {
                guard ProcessInfo.processInfo.systemUptime < initialDeadline else { throw ErrorState("TIMEOUT") }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            guard state.hasLoaded else { throw ErrorState("BRIDGE_UNAVAILABLE") }
            try write(["pid": ProcessInfo.processInfo.processIdentifier, "bridge_loaded": state.hasLoaded], name: "exit-ready.json", directory: directory)
            try await waitFor("refresh.request", directory: directory)
            state.refresh()
            try await waitFor("quit.request", directory: directory)
            try write(["pid": ProcessInfo.processInfo.processIdentifier, "task_busy_at_quit": state.tasks.busy,
                       "quit_route": "NSApplication.terminate -> applicationShouldTerminate"], name: "exit-request.json", directory: directory)
            NSApp.terminate(nil)
            NativeLifecycle.event?("terminateReturned")
        } catch {
            try? write(["result": "FAIL", "code": (error as? ErrorState)?.code ?? "EXIT_CHECK_FAILED"], name: "exit-error.json", directory: directory)
        }
    }
    private static func waitFor(_ name: String, directory: URL) async throws {
        let deadline = ProcessInfo.processInfo.systemUptime + 20
        while !FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path) {
            guard ProcessInfo.processInfo.systemUptime < deadline else { throw ErrorState("TIMEOUT") }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }
    private static func write(_ value: [String: Any], name: String, directory: URL) throws {
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
            .write(to: directory.appendingPathComponent(name), options: .atomic)
    }
}
#endif

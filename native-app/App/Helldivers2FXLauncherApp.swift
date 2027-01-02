import SwiftUI
import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        #if DEBUG
        let capture = NativeLocalization.isolatedUXSmoke &&
            ProcessInfo.processInfo.arguments.contains("--mod-browser-review") &&
            Bundle.main.bundleIdentifier?.hasPrefix("com.lsjop.helldivers2fx.native.readme.") == true
        if !capture { NSApp.activate(ignoringOtherApps: true) }
        #else
        NSApp.activate(ignoringOtherApps: true)
        #endif
        // Scene restoration can launch a process without restoring its primary window.
        scheduleMainWindow()
    }
    private var presentingMainWindow = false
    private func scheduleMainWindow() {
        guard !presentingMainWindow else { return }
        presentingMainWindow = true
        Task { @MainActor in
            defer { presentingMainWindow = false }
            for _ in 0..<20 {
                guard !NSApp.windows.contains(where: { $0.canBecomeMain && $0.isVisible }) else { return }
                if let present = NativeLifecycle.presentMainWindow {
                    present()
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { scheduleMainWindow() }
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        #if DEBUG
        NativeLifecycle.event?("applicationShouldTerminate")
        #endif
        NativeLifecycle.cancel?()
        // AppKit runs a nested termination loop. A queued main-dispatch reply can
        // be blocked by the caller's MainActor task; use that loop's timer instead.
        let timer = Timer(timeInterval: 0.1, repeats: true) { timer in
            MainActor.assumeIsolated {
                guard !CoreWorkerStatus.isActive else { return }
                timer.invalidate()
                #if DEBUG
                NativeLifecycle.event?("replyToApplicationShouldTerminate")
                #endif
                sender.reply(toApplicationShouldTerminate: true)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .modalPanel)
        return .terminateLater
    }
}

@MainActor enum NativeLifecycle {
    private static var handlingStartup = false
    static func prepareStartup(_ welcome: StartupPresentation) async {
        guard welcome.deciding, !handlingStartup else { return }
        handlingStartup = true
        defer { handlingStartup = false }
        let handshake = ProcessInfo.processInfo.arguments.contains("--confirm-update-startup")
        // The installer also starts rollback and rename targets with the
        // handshake flag. Acknowledging readiness is not an upgrade receipt.
        if handshake {
            await confirmUpdateStartup(welcome: welcome)
        } else if !NativeLocalization.isolatedUXSmoke {
            await recoverInterruptedUpdate()
        }
        guard !Task.isCancelled else { return }
        await migrateLegacyName()
        guard !Task.isCancelled else { return }
        let bundle = Bundle.main
        let directory = bundle.bundleURL.resolvingSymlinksInPath().deletingLastPathComponent()
            .appendingPathComponent(NativeReleaseService.transactionName(bundle.bundleIdentifier ?? ""))
        let pending = FileManager.default.fileExists(atPath: directory.appendingPathComponent("state.json").path)
        welcome.start(successful: welcome.replaced != nil || (!handshake && !pending))
    }

    private static var didConfirmUpdate = false
    static func confirmUpdateStartup(welcome: StartupPresentation) async {
        let arguments = ProcessInfo.processInfo.arguments
        guard (!LauncherDistribution.isBeta || UpdateConfiguration(info: Bundle.main.infoDictionary ?? [:]).betaSigningReady),
              !didConfirmUpdate, let index = arguments.firstIndex(of: "--confirm-update-startup"),
              arguments.indices.contains(index + 1),
              let token = UUID(uuidString: arguments[index + 1]) else { return }
        // The main scene has mounted. Give immediate startup crashes time to surface.
        do { try await Task.sleep(for: .seconds(2)) } catch { return }
        guard !didConfirmUpdate, NSApp.windows.contains(where: { $0.isVisible }) else { return }
        didConfirmUpdate = true
        FileHandle.standardOutput.write(Data("HD2_UPDATE_READY \(token.uuidString)\n".utf8))
        // Rollback and legacy renames share the same handshake. Only a
        // confirmed exchange into this exact bundle warrants an update cue.
        guard let identifier = Bundle.main.bundleIdentifier,
              let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return }
        let app = Bundle.main.bundleURL.resolvingSymlinksInPath()
        let directory = app.deletingLastPathComponent().appendingPathComponent(NativeReleaseService.transactionName(identifier))
        let receipt = await Task.detached(priority: .utility) {
            await InterfaceSound.confirmedUpdateReceipt(in: directory, app: app, build: build)
        }.value
        if let receipt {
            InterfaceSound.shared.play(.update)
            welcome.replaced = receipt
        }
    }
    private static var checkedInterruptedUpdate = false
    static func recoverInterruptedUpdate() async {
        guard (!LauncherDistribution.isBeta || UpdateConfiguration(info: Bundle.main.infoDictionary ?? [:]).betaSigningReady),
              !checkedInterruptedUpdate, let identifier = Bundle.main.bundleIdentifier else { return }
        checkedInterruptedUpdate = true
        let bundle = Bundle.main.bundleURL.resolvingSymlinksInPath()
        let directory = bundle.deletingLastPathComponent().appendingPathComponent(NativeReleaseService.transactionName(identifier))
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent("state.json").path) else { return }
        let deadline = ContinuousClock.now + .seconds(40)
        while ContinuousClock.now < deadline && !Task.isCancelled {
            let token = UUID().uuidString
            let helper = Process()
            helper.executableURL = bundle.appendingPathComponent("Contents/MacOS/HD2UpdateInstaller")
            helper.arguments = ["--recover", String(getpid()), token]
            do { try helper.run() } catch { return }
            let ready = directory.appendingPathComponent("recover-" + token)
            while helper.isRunning {
                if FileManager.default.fileExists(atPath: ready.path) {
                    NSApp.terminate(nil)
                    return
                }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
            guard helper.terminationStatus == 75 else { return }
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        }
    }

    private static var checkedLegacyName = false
    static func migrateLegacyName() async {
        let bundle = Bundle.main
        let location = bundle.bundleURL.resolvingSymlinksInPath()
        guard !LauncherDistribution.isBeta, !checkedLegacyName, location.lastPathComponent == ComponentUpdate.legacyRoot,
              ComponentUpdate.matchesProduct(bundle),
              !ProcessInfo.processInfo.arguments.contains("--skip-legacy-rename") else { return }
        checkedLegacyName = true
        let token = UUID().uuidString
        let ready = location.deletingLastPathComponent()
            .appendingPathComponent(".hd2fx-name-migration-" + token)
            .appendingPathComponent("prepared")
        let helper = Process()
        helper.executableURL = location.appendingPathComponent("Contents/MacOS/HD2UpdateInstaller")
        helper.arguments = ["--rename-legacy", String(getpid()), token]
        do { try helper.run() } catch { return }
        while helper.isRunning {
            if FileManager.default.fileExists(atPath: ready.path) {
                NSApp.terminate(nil)
                return
            }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
    }

    static var presentMainWindow: (() -> Void)?
    static var cancel: (() -> Void)?
    #if DEBUG
    static var event: ((String) -> Void)?
    #endif
}

@main
struct Helldivers2FXLauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var state: AppState

    init() {
        LauncherDistribution.importStablePreferencesOnce()
        _state = StateObject(wrappedValue: AppState())
    }
    private var initialWindowSize: CGSize {
        let usable = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.size ?? CGSize(width: 1320, height: 840)
        return CGSize(width: max(850, min(1280, usable.width - 40)),
                      height: max(560, min(900, usable.height - 48)))
    }

    var body: some Scene {
        WindowGroup(LauncherDistribution.name(state.t("ui.brand.name")), id: "main") {
            Group {
                #if DEBUG
                if NativeLocalization.artworkPreviewRequested {
                    if NativeLocalization.artworkPreviewAllowed {
                        ArtworkFixturePreview(state: state)
                    } else {
                        Text(verbatim: "UI PREVIEW REFUSED: use an isolated review bundle with updates disabled.")
                    }
                } else {
                    regularContent
                }
                #else
                regularContent
                #endif
            }
            .environment(\.interfaceTheme, state.interfaceTheme)
            .tacticalHiddenScrollIndicators()
            .modifier(ImmersiveWindowChrome())
            .frame(minWidth: 850, minHeight: 560)
            .preferredColorScheme(state.appearance.scheme)
        }
        .defaultPosition(.center)
        .defaultSize(width: initialWindowSize.width, height: initialWindowSize.height)
        .commands {
            NavigationCommands(state: state)
            AppUpdateCommands(state: state, manager: state.updates)
        }
        Settings {
            ScrollView { SettingsView(state: state).padding(24) }
                .environment(\.interfaceTheme, state.interfaceTheme)
                .tacticalHiddenScrollIndicators()
                .disabled(NativeLocalization.artworkPreviewRequested)
                .frame(width: 650, height: 700)
                .preferredColorScheme(state.appearance.scheme)
        }
    }
    private var regularContent: some View {
        ContentView(state: state, tasks: state.tasks)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                state.refreshMetalFXPreference()
            }
            .onChange(of: state.selection) { _, page in state.hostMemory.showDashboard(page == nil || page == .dashboard) }
            .task {
                state.hostMemory.start(dashboard: state.selection == nil || state.selection == .dashboard)
                NativeLifecycle.cancel = { state.endSession() }
                if !NativeLocalization.isolatedUXSmoke {
                    state.hostNetwork.start(persist: true)
                }
                state.playInterfaceStartup()
                state.startInitialFXDiscovery()
                if !state.hasLoaded { state.refresh() }
                if !NativeLocalization.isolatedUXSmoke { state.updates.start() }
                await NativeLifecycle.prepareStartup(state.welcome)
                #if DEBUG
                await SmokeRunner.runIfRequested(state: state)
                #endif
            }
    }
}

/// Keep the system toolbar (including the sidebar toggle) and AppKit's
/// drag, resize, minimize and fullscreen behavior. Only remove its painting.
private struct ImmersiveWindowChrome: ViewModifier {
    func body(content: Content) -> some View {
        Group {
            if #available(macOS 15.0, *) {
                content
                    .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                    .toolbar(removing: .title)
            } else {
                content.toolbarBackground(.hidden, for: .windowToolbar)
            }
        }
        .background { ImmersiveWindowAttachment().allowsHitTesting(false).accessibilityHidden(true) }
    }
}

private struct ImmersiveWindowAttachment: NSViewRepresentable {
    func makeNSView(context: Context) -> Attachment { Attachment() }

    func updateNSView(_ nsView: Attachment, context: Context) {
        nsView.applyChrome()
    }

    final class Attachment: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyChrome()
        }

        func applyChrome() {
            guard let window else { return }
            // Inserting the single layout flag preserves all native styles and
            // leaves the toolbar's drag area and standard buttons installed.
            if !window.styleMask.contains(.fullSizeContentView) {
                window.styleMask.insert(.fullSizeContentView)
            }
            if !window.titlebarAppearsTransparent { window.titlebarAppearsTransparent = true }
            if window.titlebarSeparatorStyle != .none { window.titlebarSeparatorStyle = .none }
            if #unavailable(macOS 15.0), window.titleVisibility != .hidden { window.titleVisibility = .hidden }
        }
    }
}

struct AppUpdateCommands: Commands {
    @ObservedObject var state: AppState
    @ObservedObject var manager: AppUpdateManager
    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(UpdateString.checkNow.text(state.languageCode)) { manager.checkForUpdates() }
                .disabled(!manager.canCheck || NativeLocalization.artworkPreviewRequested)
                .id(state.languageCode)
        }
    }
}

struct NavigationCommands: Commands {
    @ObservedObject var state: AppState
    @Environment(\.openWindow) private var openWindow
    private func registerMainWindowAction() {
        NativeLifecycle.presentMainWindow = { openWindow(id: "main") }
    }
    var body: some Commands {
        let _ = registerMainWindowAction()
        CommandGroup(replacing: .newItem) {
            Button(state.t("ui.brand.name")) { openWindow(id: "main") }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(state.welcome.presented != nil)
        }
        CommandMenu(state.t("ui.193")) {
            ForEach(Array(Page.navigationPages.enumerated()), id: \.element.id) { index, page in
                Button(state.pageTitle(page)) { state.navigateToPage(page) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                    .disabled(NativeLocalization.artworkPreviewRequested || state.welcome.presented != nil)
            }
            .id(state.languageCode)
            Divider()
            Button(state.t("ui.262")) { state.refresh() }.keyboardShortcut("r", modifiers: .command)
                .disabled(NativeLocalization.artworkPreviewRequested || state.welcome.presented != nil)
                .id(state.languageCode)
        }
    }
}

#if DEBUG
/// An isolated, non-interactive view of synthetic state. It never starts ContentView,
/// its refresh task, or any Core, FX or SSH operation.
@MainActor private struct ArtworkFixturePreview: View {
    @ObservedObject var state: AppState
    @State private var configured = false
    private let args = ProcessInfo.processInfo.arguments
    private func option(_ name: String, fallback: String) -> String {
        guard let index = args.firstIndex(of: name), args.indices.contains(index + 1) else { return fallback }
        return args[index + 1]
    }
    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: "UI PREVIEW / FIXTURE DATA — NOT REAL  ·  界面预览 / 模拟数据，非真实结果")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(8)
                .background(.yellow)
            if ["switch-login", "switch-download", "switch-auth-failure"].contains(option("--artwork-fixture-preview", fallback: "")) {
                // The full shell supplies live layout and sidebar appearance. A
                // dashboard-only preview cannot establish routing or narrow-window evidence.
                ContentView(state: state, tasks: state.tasks).disabled(true)
            } else {
                HStack(spacing: 0) {
                    SidebarView(selection: state.selection ?? .dashboard, language: state.languageCode, compact: false) { _ in }
                        .frame(width: 240)
                    ScrollView {
                        Group {
                            if ["failure", "dx11-migration"].contains(option("--artwork-fixture-preview", fallback: "")) {
                                LaunchProgressView(state: state)
                            } else {
                                DashboardView(state: state, tasks: state.tasks) { state.navigateToPage(.mods) }
                            }
                        }
                        .padding(TacticalSpacing.page)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .background(TacticalColors(scheme: state.appearance.scheme ?? .dark).background)
                }
                .disabled(true)
            }
        }
        .task {
            guard !configured else { return }
            state.configureArtworkFixture(
                scenario: option("--artwork-fixture-preview", fallback: ""),
                language: option("--preview-language", fallback: "en"),
                appearance: option("--preview-appearance", fallback: "dark") == "light" ? .light : .dark)
            configured = true
            let request = option("--preview-capture-request", fallback: "")
            guard !request.isEmpty else { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard let window = NSApp.windows.first(where: { $0.isVisible }) else { return }
            let width = Double(option("--preview-width", fallback: "1280")) ?? 1280
            let height = Double(option("--preview-height", fallback: "900")) ?? 900
            window.setContentSize(NSSize(width: max(850, width), height: max(560, height)))
            window.makeKeyAndOrderFront(nil)
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            try? String(window.windowNumber).write(toFile: request, atomically: true, encoding: .utf8)
            // Only this isolated fixture process exits; no other app is touched.
            for _ in 0..<100 {
                if FileManager.default.fileExists(atPath: request + ".ack") { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            NSApp.terminate(nil)
        }
    }
}
#endif

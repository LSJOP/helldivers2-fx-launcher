import SwiftUI

/// A single launch decision, shared across the window group. The guide's page and
/// selected detail are view overrides only. They never write AppStorage or start work.
@MainActor @Observable final class StartupPresentation {
    private(set) var presented: StartupHistory.Presentation?
    private(set) var deciding = true
    @ObservationIgnored private var history: StartupHistory
    @ObservationIgnored private var defaults: UserDefaults?
    @ObservationIgnored var replaced: InterfaceSound.ConfirmedUpdate?
    private(set) var windows: [UUID] = []

    func register(_ id: UUID) {
        if !windows.contains(id) { windows.append(id) }
    }

    func unregister(_ id: UUID) { windows.removeAll { $0 == id } }

    init() {
        let isolated = NativeLocalization.isolatedUXSmoke
        defaults = isolated ? nil : .standard
        history = isolated ? StartupHistory(existing: false) :
            .load(from: .standard, domain: Bundle.main.bundleIdentifier ?? LauncherDistribution.stableID)
    }

    var step: TourStep? {
        if case .guide(let step) = presented { return step }
        return nil
    }

    func start(successful: Bool) {
        guard deciding else { return }
        deciding = false
        guard successful, let defaults else { return }
        defaults.set(true, forKey: "NativeHasOpenedMainWindow")
        let bundle = Bundle.main
        guard let version = LauncherDistribution.version,
              let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              let number = Int(build),
              let channel = bundle.object(forInfoDictionaryKey: "HD2UpdateChannel") as? String,
              bundle.bundleIdentifier == (channel == "beta" ? LauncherDistribution.betaID : LauncherDistribution.stableID),
              let run = LauncherRun(version: version, build: number, channel: channel) else { return }
        let prior = replaced.flatMap {
            LauncherRun(version: $0.version ?? "", build: Int($0.build ?? "") ?? 0, channel: channel)
        }
        presented = history.start(run, replaced: prior, notes: ReleaseNotes.bundled)
        history.save(to: defaults)
    }

    func move(back: Bool = false) {
        guard step != nil else { return }
        presented = history.move(back: back)
        if let defaults { history.save(to: defaults) }
    }

    func dismiss() {
        guard let presented else { return }
        history.dismiss(presented)
        self.presented = nil
        if let defaults { history.save(to: defaults) }
    }

    #if DEBUG
    func review(previous: LauncherRun? = nil, repeating: Bool = false) {
        guard NativeLocalization.isolatedUXSmoke, defaults == nil,
              let version = LauncherDistribution.version,
              let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              let run = ReleaseNotes.bundled.first(where: {
                  $0.release.version == version && String($0.release.build) == build
              })?.release else { return }
        history = StartupHistory(existing: previous != nil || repeating)
        if repeating { _ = history.start(run, notes: []) }
        presented = history.start(run, replaced: previous, notes: ReleaseNotes.bundled, preview: true)
    }
    #endif
}

extension TourStep {
    var page: Page { self == .mods ? .mods : .dashboard }
    var showsGraphics: Bool { self == .graphics || self == .performance || self == .metalFX }
    var symbol: String {
        switch self {
        case .fx: "cube"
        case .environment: "checkmark.circle"
        case .graphics: "display"
        case .performance: "slider.horizontal.3"
        case .metalFX: "square.stack.3d.up"
        case .mods: "shippingbox"
        case .launch: "play.fill"
        }
    }
}

extension EnvironmentValues {
    @Entry var tourStep: TourStep?
}

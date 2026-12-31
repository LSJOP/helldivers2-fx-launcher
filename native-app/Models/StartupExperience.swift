import Foundation

/// Marketing versions order releases. The build identifies one exact shipped binary,
/// but rebuilding a version never creates a second announcement.
struct LauncherRun: Codable, Equatable {
    let version: String
    let build: Int
    let channel: String

    private enum CodingKeys: CodingKey { case version, build, channel }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard let valid = try Self(version: values.decode(String.self, forKey: .version),
                                   build: values.decode(Int.self, forKey: .build),
                                   channel: values.decode(String.self, forKey: .channel)) else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: values,
                                                   debugDescription: "Invalid launcher identity")
        }
        self = valid
    }

    init?(version: String, build: Int, channel: String) {
        guard build > 0, let parsed = try? NativeVersion(version),
              channel == "stable" && parsed.prerelease.isEmpty ||
              channel == "beta" && NativeReleaseService.isBetaVersion(version) else { return nil }
        self.version = version
        self.build = build
        self.channel = channel
    }

    var releaseID: String { channel + "/" + version }

    func follows(_ previous: Self) -> Bool {
        guard channel == previous.channel, build > previous.build,
              let before = try? NativeVersion(previous.version),
              let after = try? NativeVersion(version) else { return false }
        return after > before
    }
}

/// Text lives in the same ten language catalogs as Settings and the signed
/// update summary. The index only adds release identity, grouping and priority.
struct ReleaseNotes: Decodable, Equatable, Identifiable {
    enum Kind: String, Decodable, CaseIterable {
        case new, improved, fixed, compatibility, important
        var title: String {
            switch self {
            case .new: "ui.news.new"
            case .improved: "ui.news.improved"
            case .fixed: "ui.news.fixed"
            case .compatibility: "ui.news.compatibility"
            case .important: "ui.news.important"
            }
        }
    }

    struct Change: Decodable, Equatable, Identifiable {
        let key: String
        let kind: Kind
        let highlight: Bool
        var id: String { key }
    }

    let release: LauncherRun
    let date: String?
    let url: URL
    let changes: [Change]
    var id: String { release.releaseID }

    struct Group: Identifiable {
        let kind: Kind
        let changes: [Change]
        var id: Kind { kind }
    }

    var groups: [Group] {
        Kind.allCases.compactMap { kind in
            let rows = changes.filter { $0.kind == kind }
            return rows.isEmpty ? nil : Group(kind: kind, changes: rows)
        }
    }

    static let bundled: [Self] = {
        guard let file = Bundle.main.url(forResource: "release-notes-v1", withExtension: "json"),
              let data = try? Data(contentsOf: file), data.count < 2_097_152,
              let notes = try? JSONDecoder().decode([Self].self, from: data) else { return [] }
        return notes.filter { note in
            note.url.absoluteString == "https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v" + note.release.version &&
            !note.changes.isEmpty && note.changes.allSatisfy { item in
                NativeStrings.catalog["en"]?[item.key]?.isEmpty == false &&
                NativeStrings.catalog["zh-CN"]?[item.key]?.isEmpty == false
            }
        }
    }()

    static func summary(for run: LauncherRun, since previous: LauncherRun?, in book: [Self],
                        preview: Bool = false) -> [Self] {
        guard let current = book.first(where: { $0.release == run && ($0.date != nil || preview) }) else { return [] }
        guard let previous, run.follows(previous) else { return [current] }
        let earlier = book.filter {
            $0.date != nil && run.follows($0.release) && $0.release.follows(previous)
        }.sorted { $0.release.follows($1.release) }.compactMap { entry -> Self? in
            let highlights = entry.changes.filter { $0.highlight || $0.kind == .important }
            guard !highlights.isEmpty else { return nil }
            return Self(release: entry.release, date: entry.date, url: entry.url, changes: highlights)
        }
        return [current] + earlier
    }
}

enum TourStep: Int, CaseIterable, Codable {
    case fx, environment, graphics, performance, metalFX, mods, launch

    var copy: (title: String, body: String) {
        switch self {
        case .fx: ("ui.dashboard.fxControl", "ui.guide.fx")
        case .environment: ("ui.fx.environment.check", "ui.guide.environment")
        case .graphics: ("ui.graphics.title", "ui.guide.graphics")
        case .performance: ("ui.display.plan", "ui.guide.performance")
        case .metalFX: ("ui.guide.metalTitle", "ui.guide.metal")
        case .mods: ("ui.mod.title", "ui.guide.mods")
        case .launch: ("ui.176", "ui.guide.launch")
        }
    }
}

/// Independent of FX installation, game build, component receipts and update reminders.
/// Only the selected channel's own defaults are consulted. No installer state is written.
struct StartupHistory: Codable, Equatable {
    enum Guide: String, Codable { case inProgress, skipped, completed, existing }
    enum Presentation: Equatable {
        case guide(TourStep)
        case news(previous: LauncherRun?, entries: [ReleaseNotes])
    }

    static let key = "NativeStartupHistoryV1"
    private(set) var guide: Guide
    private(set) var step: TourStep = .fx
    private(set) var last: LauncherRun?
    private(set) var highest: LauncherRun?
    private(set) var shown: Set<String> = []
    private(set) var read: Set<String> = []
    private var importedOnly: Bool?

    init(existing: Bool) { guide = existing ? .existing : .inProgress }

    static func load(from defaults: UserDefaults, domain: String) -> Self {
        // AppStorage registration and command-line language overrides are not
        // installations. Read before graphics preference migration writes defaults.
        let saved = defaults.persistentDomain(forName: domain) ?? [:]
        if let data = saved[key] as? Data, data.count <= 512 * 1024,
           let value = try? JSONDecoder().decode(Self.self, from: data) { return value }
        let installed = saved["NativeHasOpenedMainWindow"] as? Bool == true ||
            ["NativeRememberedFXCandidatesV1", "NativeFXEnvironmentHistoryV1",
             "NativeRememberedRuntimeRoot", "NativeDefaultFXPath", "NativeLanguage", "DashboardLeftDetail", "NativeUpdateReminder",
             "NativeInterfaceTheme", "NativeAppearance", "HD2GraphicsByEnvironment",
             "NativeUpdateLastCheck", "NativeBetaUpdateLastCheck",
             "HD2BetaImportedStablePreferencesV1", key].contains { saved[$0] != nil }
        var value = Self(existing: installed)
        // The first Beta launch may copy presentation preferences from
        // Stable, even though this channel has never run on the machine.
        value.importedOnly = saved["HD2BetaImportedStablePreferencesV1"] as? Bool == true &&
            saved["NativeHasOpenedMainWindow"] == nil && saved["NativeBetaUpdateLastCheck"] == nil
        return value
    }

    func save(to defaults: UserDefaults) {
        if let bytes = try? JSONEncoder().encode(self) { defaults.set(bytes, forKey: Self.key) }
    }

    mutating func start(_ current: LauncherRun, replaced: LauncherRun? = nil,
                        notes: [ReleaseNotes], preview: Bool = false) -> Presentation? {
        let receipt = replaced.flatMap { $0.channel == current.channel ? $0 : nil }
        let prior = receipt ?? last
        let firstInChannel = prior == nil && importedOnly == true
        importedOnly = nil
        if last == nil, receipt != nil, guide == .inProgress { guide = .existing }
        let previousHigh = highest
        last = current
        if previousHigh.map(current.follows) ?? true { highest = current }
        if guide == .inProgress { return .guide(step) }
        // A legacy manual overwrite has an existing profile but no version receipt.
        // Never infer a specific old version from the release list.
        guard !firstInChannel, !shown.contains(current.releaseID), !read.contains(current.releaseID),
              previousHigh.map(current.follows) ?? true, prior.map(current.follows) ?? true else { return nil }
        let entries = ReleaseNotes.summary(for: current, since: prior, in: notes, preview: preview)
        guard !entries.isEmpty else { return nil }
        shown.insert(current.releaseID)
        return .news(previous: prior, entries: entries)
    }

    mutating func move(back: Bool) -> Presentation? {
        guard guide == .inProgress else { return nil }
        guard let next = TourStep(rawValue: max(0, step.rawValue + (back ? -1 : 1))) else {
            guide = .completed
            return nil
        }
        step = next
        return .guide(next)
    }

    mutating func dismiss(_ presented: Presentation) {
        switch presented {
        case .guide: guide = .skipped
        case let .news(_, entries):
            if let entry = entries.first { read.insert(entry.id) }
        }
    }
}

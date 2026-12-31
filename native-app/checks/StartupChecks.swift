#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Foundation

@main
struct StartupChecks {
    static func main() throws {
        let suite = "LauncherFixture.startup.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        func load() -> StartupHistory { .load(from: defaults, domain: suite) }
        func release(_ version: String, _ build: Int, _ channel: String = "stable") -> LauncherRun {
            LauncherRun(version: version, build: build, channel: channel)!
        }
        let old = release("1.6.5", 5), previous = release("1.7.0", 7), next = release("1.8.0", 8)
        let beta = release("1.8.0-beta.10", 80, "beta")
        let betaBefore = release("1.8.0-beta.9", 79, "beta")
        let changes: [ReleaseNotes.Change] = [
            .init(key: "a", kind: .improved, highlight: false),
            .init(key: "b", kind: .new, highlight: true),
            .init(key: "c", kind: .important, highlight: false)
        ]
        func note(_ run: LauncherRun, draft: Bool = false) -> ReleaseNotes {
            ReleaseNotes(release: run, date: draft ? nil : "2027-01-01",
                         url: URL(string: "https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v" + run.version)!,
                         changes: changes)
        }
        let book = [note(previous), note(beta), note(next), note(old), note(betaBefore)]
        let groups = note(next).groups
        precondition(groups.map(\.kind) == [.new, .improved, .important])
        precondition(groups.flatMap(\.changes).map(\.key) == ["b", "a", "c"])
        let invalidRun = Data(#"{"version":"1.8.0-beta.1","build":42,"channel":"stable"}"#.utf8)
        precondition((try? JSONDecoder().decode(LauncherRun.self, from: invalidRun)) == nil)
        let packaged = try JSONDecoder().decode([ReleaseNotes].self,
            from: Data(contentsOf: URL(fileURLWithPath: "Resources/release-notes-v1.json")))
        precondition(Set(packaged.map(\.id)).count == packaged.count && !packaged.isEmpty)
        for entry in packaged {
            precondition(entry.url == note(entry.release).url)
            precondition(ReleaseNotes.summary(for: entry.release, since: nil, in: packaged).isEmpty == (entry.date == nil))
        }

        defaults.register(defaults: ["NativeLanguage": "en", "NativeInterfaceTheme": "superEarth"])
        var fresh = load()
        precondition(fresh.start(previous, notes: book) == .guide(.fx))
        precondition(fresh.move(back: true) == .guide(.fx))
        precondition(TourStep.allCases.count == 7)
        for step in TourStep.allCases {
            precondition(fresh.step == step)
            fresh.save(to: defaults)
            var resumed = load()
            precondition(resumed.start(previous, notes: book) == .guide(step))
            resumed.dismiss(.guide(step))
            resumed.save(to: defaults)
            defaults.set("changed", forKey: "NativeDefaultFXPath")
            var skipped = load()
            precondition(skipped.guide == .skipped && skipped.start(previous, notes: book) == nil)
            precondition(skipped.start(next, notes: book) == .news(previous: previous, entries: [note(next)]))
            if step != .fx {
                precondition(fresh.move(back: true) == .guide(TourStep(rawValue: step.rawValue - 1)!))
                precondition(fresh.move(back: false) == .guide(step))
            }
            _ = fresh.move(back: false)
        }
        fresh.save(to: defaults)
        var completed = load()
        precondition(completed.guide == .completed && completed.start(previous, notes: book) == nil)
        guard let manual = completed.start(next, notes: book) else { fatalError("manual upgrade missed") }
        precondition(manual == .news(previous: previous, entries: [note(next)]))
        completed.save(to: defaults)
        var interrupted = load()
        precondition(interrupted.start(next, notes: book) == nil && interrupted.read.isEmpty)
        completed.dismiss(manual)
        completed.save(to: defaults)
        completed = load()
        precondition(completed.read == [next.releaseID] && completed.shown == completed.read)
        precondition(completed.start(next, notes: book) == nil)
        precondition(completed.start(release("1.8.0", 9), notes: book) == nil)
        precondition(completed.start(old, notes: book) == nil && completed.last == old)
        precondition(completed.start(previous, notes: book) == nil && completed.start(next, notes: book) == nil)
        precondition(completed.highest == next)

        for key in ["NativeHasOpenedMainWindow", "NativeDefaultFXPath", "NativeFXEnvironmentHistoryV1",
                    "HD2GraphicsByEnvironment", "NativeLanguage", "NativeRememberedRuntimeRoot"] {
            defaults.removePersistentDomain(forName: suite)
            defaults.set(true, forKey: key)
            var existing = load()
            precondition(existing.start(next, notes: book) == .news(previous: nil, entries: [note(next)]))
        }
        var automatic = StartupHistory(existing: false)
        let cross = automatic.start(next, replaced: old, notes: book)
        guard case let .news(prior, records) = cross else { fatalError("confirmed update missed") }
        precondition(prior == old && records.map(\.release) == [next, previous])
        precondition(records[0].changes == changes && records[1].changes.map(\.key) == ["b", "c"])
        precondition(automatic.start(next, replaced: old, notes: book) == nil)

        var pending = StartupHistory(existing: false)
        _ = pending.start(previous, notes: book)
        _ = pending.move(back: false)
        precondition(pending.start(next, replaced: previous, notes: book) == .guide(.environment))
        pending.dismiss(.guide(.environment))
        precondition(pending.start(next, notes: book) == nil)
        var betaHistory = StartupHistory(existing: true)
        precondition(betaHistory.start(beta, replaced: betaBefore, notes: book) ==
                       .news(previous: betaBefore, entries: [note(beta)]))
        precondition(betaHistory.start(betaBefore, notes: book) == nil)
        defaults.removePersistentDomain(forName: suite)
        defaults.set(true, forKey: "HD2BetaImportedStablePreferencesV1")
        defaults.set("en", forKey: "NativeLanguage")
        var imported = load()
        precondition(imported.start(betaBefore, notes: book) == nil)
        precondition(imported.start(beta, notes: book) == .news(previous: betaBefore, entries: [note(beta)]))
        precondition(!beta.follows(previous) && !next.follows(beta))
        precondition(LauncherRun(version: beta.version, build: 5, channel: "stable") == nil)
        precondition(LauncherRun(version: next.version, build: 5, channel: "beta") == nil)
        precondition(LauncherRun(version: "1.8.0-beta.0", build: 1, channel: "beta") == nil)
        precondition(LauncherRun(version: "1.8.0-dev", build: 1, channel: "stable") == nil)
        var dev = StartupHistory(existing: true)
        precondition(dev.start(next, replaced: previous, notes: [note(next, draft: true)]) == nil)
        precondition(ReleaseNotes.summary(for: release("1.8.0", 10), since: previous, in: book).isEmpty)
        precondition(ReleaseNotes.summary(for: next, since: previous, in: []).isEmpty)
        print("PASS first run, all 7 skips and resumes, back, completion, saved choices, legacy installs, manual/confirmed and skipped-version upgrades, read/seen receipts, relaunch, rollback, channels and draft suppression")
    }
}

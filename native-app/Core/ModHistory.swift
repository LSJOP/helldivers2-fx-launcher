import Foundation

/// Reserved read-only boundary for a future anonymous aggregate. No provider
/// is registered and the local ledger is never passed to a network adapter.
protocol ModAggregateCounts: Sendable {
    func counts() async throws -> [String: Int]
}

actor ModHistory {
    enum Download: String, Codable, Sendable { case verified, cancelled, failed, local, cached }
    enum Install: String, Codable, Sendable { case notRequested, succeeded, cancelled, failed }

    struct Event: Identifiable, Codable, Sendable {
        let id: UUID
        let modID, name, version: String
        let source: ModPlatform
        let bytes: Int
        let date: Date
        let download: Download
        let packages: [String]
        var installation: Install = .notRequested
        var installedOn: Date?
    }

    struct Snapshot: Codable, Sendable {
        var events: [Event] = []
        var totals: [String: Int] = [:]
        var writeFailed = false

        func source(for key: String) -> ModPlatform? {
            events.first { $0.installation == .succeeded && $0.packages.contains(key) }?.source
        }
    }

    private let file: URL
    private var state = Snapshot()
    private var loaded = false
    private var canPersist = true

    init(file: URL = ModLocalStore.file("history-v1.json")) { self.file = file }

    func current() -> Snapshot {
        if !loaded {
            loaded = true
            if FileManager.default.fileExists(atPath: file.path) {
                do {
                    state = try ModLocalStore.read(file, limit: 8 << 20, as: Snapshot.self)
                } catch {
                    // Keep a damaged ledger for recovery, never replace it with zero counts.
                    canPersist = false
                    state.writeFailed = true
                }
            }
        }
        return state
    }

    private func save() {
        guard canPersist else { return }
        if state.events.count > 500 { state.events.removeLast(state.events.count - 500) }
        do {
            state.writeFailed = false
            try ModLocalStore.save(state, to: file)
        } catch { state.writeFailed = true }
    }

    /// One UUID for the logical transfer, not one per callback, redirect,
    /// resumed range or component in a shared archive.
    func record(_ event: Event) {
        _ = current()
        guard !state.events.contains(where: { $0.id == event.id }) else { return }
        state.events.insert(event, at: 0)
        if event.download == .verified {
            let previous = state.totals[event.modID] ?? 0
            if (0..<Int.max).contains(previous) { state.totals[event.modID] = previous + 1 }
        }
        save()
    }

    func finish(_ batch: ModImport, result: Install, catalog: ModCatalog, now: Date = Date()) {
        _ = current()
        var handled = Set<String>()
        for index in state.events.indices where batch.downloadIDs.contains(state.events[index].id) {
            state.events[index].installation = result
            state.events[index].installedOn = now
            handled.formUnion(state.events[index].packages)
        }
        for package in batch.packages where !handled.contains(package.id) {
            let source = catalog[package.id]?.bundled == true ? ModPlatform.launcher : .local
            let event = Event(id: UUID(), modID: package.id, name: package.name, version: package.version,
                              source: source, bytes: package.size, date: now, download: .local,
                              packages: [package.id], installation: result, installedOn: now)
            state.events.insert(event, at: 0)
        }
        save()
    }
}

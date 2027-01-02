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
        var download: Download
        let packages: [String]
        var installation: Install = .notRequested
        var installedOn: Date?
        // Older receipts describe one atomic installation for the archive.
        // With independent rows, one archive can have mixed outcomes.
        var packageResults: [String: Install]?
        // Locally observed transfer identity, never an executable trust pin.
        var archiveSHA256: String?
        var providerFileID: Int?
        var providerChecksum: String?
        var contentSHA256: String?
        // Keep the constraints of the actual payload. A later catalog
        // version may require different components or a different game build.
        var sourceIdentity: String?
        var requirements: [String: String]?
        var gameBuild: String?

        mutating func finish(_ keys: Set<String>, result: Install, now: Date) {
            if packages.count > 1 {
                var results = packageResults ?? [:]
                for key in keys { results[key] = result }
                packageResults = results
                installation = results.values.contains(.failed) ? .failed :
                    results.values.contains(.cancelled) ? .cancelled : result
            } else { installation = result }
            installedOn = now
        }
    }

    struct Snapshot: Codable, Sendable {
        var events: [Event] = []
        var totals: [String: Int] = [:]
        var writeFailed = false

        func source(for key: String) -> ModPlatform? {
            events.first {
                if let results = $0.packageResults { return results[key] == .succeeded }
                return $0.installation == .succeeded && $0.packages.contains(key)
            }?.source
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

    func finishHUD(_ transfer: UUID, result: Install) {
        _ = current()
        guard let index = state.events.firstIndex(where: { $0.id == transfer && $0.modID == FXModRelease.host }) else { return }
        state.events[index].finish([FXModRelease.host], result: result, now: Date())
        save()
    }

    func finish(_ batch: ModImport, result: Install, catalog: ModCatalog, now: Date = Date()) {
        _ = current()
        var handled = Set<String>()
        let applied = Set(batch.packages.map(\.id))
        for index in state.events.indices where batch.downloadIDs.contains(state.events[index].id) {
            let keys = applied.intersection(state.events[index].packages)
            guard !keys.isEmpty else { continue }
            state.events[index].finish(keys, result: result, now: now)
            handled.formUnion(keys)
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

import Foundation
#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif

private actor Responses: ModFeedTransport {
    var queue: [ModResponse]
    var headers: [(String?, String?)] = []
    private var hold = false
    private var suspended: CheckedContinuation<Void, Never>?

    init(_ values: [ModResponse]) { queue = values }

    func request(_ url: URL, etag: String?, modified: String?) async throws -> ModResponse {
        headers.append((etag, modified))
        if hold { await withCheckedContinuation { suspended = $0 } }
        guard !queue.isEmpty else { throw URLError(.notConnectedToInternet) }
        return queue.removeFirst()
    }
    func freeze() { hold = true }
    func waitUntilStarted() async { while suspended == nil { await Task.yield() } }
    func release() { hold = false; suspended?.resume(); suspended = nil }
}

private enum Check: Error { case failed(String) }
private func expect(_ ok: Bool, _ name: String) throws {
    if !ok { throw Check.failed(name) }
}

@main struct ModDirectoryChecks {
    static func main() async throws {
        let catalog = try ModCatalog.load(from: URL(fileURLWithPath: "Resources/mod-catalog.json"))
        if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "--transfer" {
            try await transfer(catalog)
            return
        }
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--live" {
            let folder = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
            try await live(catalog, folder: folder)
            return
        }
        let temp = try ModScratch()
        defer { withExtendedLifetime(temp) {} }
        let data = try Data(contentsOf: URL(fileURLWithPath: "../catalog/mods-v1.json"))
        try await scheduling(catalog, data, temp.directory)
        try await archive(catalog, data, temp.directory)
        try platforms(catalog, data)
        print("PASS directory, trust boundaries, priorities, rankings, 12h/60s, rate limit, offline, deduplication, local receipts")
    }

    private static func scheduling(_ catalog: ModCatalog, _ data: Data, _ root: URL) async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let file = root.appending(path: "feeds.json")
        let valid = ModResponse(status: 200, body: data, etag: "first", modified: "mtime")
        let same = ModResponse(status: 304, body: Data())
        let bad = ModResponse(status: 200, body: Data("{}".utf8))
        let later = now.addingTimeInterval(45_000)
        let limited = ModResponse(status: 429, body: Data(), retryAt: later)
        let client = Responses([valid, same, same, bad, limited])
        let manager = ModRefresh(feeds: [.directory], file: file, client: client)
        let first = await manager.refresh(catalog: catalog, manual: false, now: now)
        try expect(first.lastSuccess == now && first.nextAutomatic == now.addingTimeInterval(43_200), "initial 12h window")
        let second = ModRefresh(feeds: [.directory], file: file, client: client)
        let cached = await second.refresh(catalog: catalog, manual: false, now: now.addingTimeInterval(43_199))
        try expect(cached.batches.count == 1 && cached.failed.isEmpty, "restart offline")
        try expect(await client.headers.count == 1, "cached entry")
        let due = now.addingTimeInterval(43_200)
        let refreshed = await second.refresh(catalog: catalog, manual: false, now: due)
        let headers = await client.headers
        try expect(headers.count == 2 && headers.last?.0 == "first" && headers.last?.1 == "mtime", "conditional GET")
        try expect(refreshed.lastSuccess == due && refreshed.batches.count == 1, "304")
        let click = due.addingTimeInterval(1)
        let manual = await second.refresh(catalog: catalog, manual: true, now: click)
        try expect(manual.manualAvailable == click.addingTimeInterval(60), "cooldown")
        let third = ModRefresh(feeds: [.directory], file: file, client: client)
        _ = await third.refresh(catalog: catalog, manual: true, now: click.addingTimeInterval(59))
        try expect(await client.headers.count == 3, "relaunch at 59s")
        let rejected = await third.refresh(catalog: catalog, manual: true, now: click.addingTimeInterval(60))
        try expect(rejected.batches.count == 1 && rejected.lastSuccess == click && rejected.failed.count == 1, "bad JSON retained")
        _ = await third.refresh(catalog: catalog, manual: true, now: click.addingTimeInterval(120))
        let after = await third.refresh(catalog: catalog, manual: true, now: click.addingTimeInterval(180))
        try expect(await client.headers.count == 5, "rate limit")
        try expect(after.lastSuccess == click && after.batches.count == 1, "429 retains data")
        let failed = await third.refresh(catalog: catalog, manual: true, now: later)
        try expect(failed.lastSuccess == click && failed.batches.count == 1 && failed.failed.count == 1, "offline")
        let rate = HTTPURLResponse(url: file, statusCode: 403, httpVersion: nil, headerFields: [
            "Retry-After": "120", "X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1800000200"
        ])!
        try expect(ModHTTP.limit(rate, now: now) == now.addingTimeInterval(200), "respect longer rate window")

        let pending = Responses([valid, bad])
        await pending.freeze()
        let one = ModRefresh(feeds: [.directory, GitHubMods.releases], file: root.appending(path: "dedup.json"), client: pending)
        let request = Task { await one.refresh(catalog: catalog, manual: false, now: now) }
        await pending.waitUntilStarted()
        _ = await one.refresh(catalog: catalog, manual: true, now: now)
        try expect(await pending.headers.count == 1, "simultaneous requests")
        await pending.release()
        let partial = await request.value
        try expect(partial.failed == [GitHubMods.releases.key] && partial.batches.count == 1, "adapter isolation")
        let game = Responses([valid])
        await game.freeze()
        let interrupted = ModRefresh(feeds: [.directory], file: root.appending(path: "game.json"), client: game)
        let task = Task { await interrupted.refresh(catalog: catalog, manual: false, now: now) }
        await game.waitUntilStarted()
        task.cancel()
        await game.release()
        let paused = await task.value
        try expect(paused.lastSuccess == nil && paused.batches.isEmpty && paused.nextAutomatic <= now, "dispatch in flight")
    }

    private static func archive(_ catalog: ModCatalog, _ data: Data, _ root: URL) async throws {
        let dir = try ModDirectory.parse(data, catalog: catalog)
        guard let row = dir.items.first(where: { $0.id == "reminder" }),
              let url = row.downloadURL, let bytes = row.fileSize, let digest = row.sha256 else { throw Check.failed("online pin") }
        try expect(row.canDownload(catalog: catalog, build: dir.gameBuild) &&
            !row.canDownload(catalog: catalog, build: "29999999"), "different builds")
        let file = URL(fileURLWithPath: "../catalog/reminder-1.0.0.zip")
        let transfer = ModTransfer(id: row.id, name: row.name, version: row.version, source: row.platform,
                                   url: url, bytes: bytes, digest: digest)
        try transfer.verify(file)
        var batch = try ModImporter.online(file, listing: row, catalog: catalog)
        try expect(batch.packages.map(\.id) == ["reminder"] &&
            catalog.missing(for: batch.packages, installed: []) == ["hudkit", "mdl3"], "pinned package and transitive dependencies")
        let altered = root.appending(path: "altered.zip")
        var raw = try Data(contentsOf: file)
        raw[0] ^= 1
        try raw.write(to: altered)
        try expect((try? transfer.verify(altered)) == nil, "wrong digest")
        let unsafe = Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: url.absoluteString,
            with: "https://github.com.evil.invalid/test.zip").utf8)
        try expect((try? ModDirectory.parse(unsafe, catalog: catalog)) == nil, "foreign URL")
        let ledger = root.appending(path: "download.json")
        let history = ModHistory(file: ledger)
        let token = UUID()
        batch.downloadIDs.insert(token)
        for result in [ModHistory.Download.cancelled, .failed, .local, .verified, .verified] {
            let event = ModHistory.Event(id: result == .verified ? token : UUID(), modID: row.id, name: row.name,
                version: row.version, source: row.platform, bytes: bytes, date: Date(), download: result, packages: [row.id])
            await history.record(event)
        }
        await history.finish(batch, result: .failed, catalog: catalog)
        await history.finish(batch, result: .succeeded, catalog: catalog)
        let cached = try ModImporter.online(file, listing: row, catalog: catalog)
        await history.finish(cached, result: .succeeded, catalog: catalog)
        let snapshot = await ModHistory(file: ledger).current()
        try expect(snapshot.events.count == 5 && snapshot.totals[row.id] == 1 && snapshot.events[0].download == .local &&
                   snapshot.events[1].installation == .succeeded && snapshot.events[1].date <= Date(), "verified exactly once")
        let hidden = ModOffer.collect(catalog: catalog, snapshot: .init())
        try expect(!hidden.contains(where: { $0.id == row.id }) && catalog[row.id] != nil &&
            hidden.contains(where: { $0.entry.bundled }), "de-listing cannot remove installed receipts or signed bundles")
    }

    private static func platforms(_ catalog: ModCatalog, _ data: Data) throws {
        let index = Data(#"""
        {"_aRecords":[
          {"_idRow":12,"_sModelName":"Mod","_sName":"Example","_aGame":{"_idRow":20276},"_sVersion":"1",
           "_sProfileUrl":"https://gamebanana.com/mods/12","_aSubmitter":{"_sName":"Tester"},"_bHasFiles":true,
           "_bHasContentRatings":false,"_sInitialVisibility":"show","_bIsObsolete":false,"_nLikeCount":7},
          {"_idRow":13,"_sModelName":"Mod","_aGame":{"_idRow":20276},"_bIsObsolete":true}]}
        """#.utf8)
        let stats = Data(#"[{"_idRow":12,"_sVersion":"1","_aGame":{"_idRow":20276},"_nDownloadCount":123}]"#.utf8)
        let curated = try ModFeedBatch.curated(data, catalog)
        let ranked = try GameBananaMods.parseIndex(index, ranked: true)
        let recent = try GameBananaMods.parseIndex(index, ranked: false)
        let counts = try GameBananaMods.parseDetails(stats)
        try expect(GameBananaMods.details.batchQuery?([ranked, recent]) == "12", "one batch")
        let all = ModOffer.collect(catalog: catalog, snapshot: .init(batches: [curated, ranked, recent, counts]))
        let gb = all.filter { $0.platform == .gamebanana }
        try expect(gb.count == 1 && gb[0].downloads == 123 && gb[0].rank == 1 &&
                   gb[0].compatibility(nil) == .unknown && !gb[0].canDownload(catalog, build: nil), "popularity is not compatibility")
        try expect(ModSort.downloads.sort(all).first?.id == "gb-12" && ModSort.popularity.sort(all).first?.id == "gb-12",
                   "rank/downloads, unknown last")
        try expect(ModSort.size.sort(all).first?.id == "mdl3" && ModSort.name.sort(all).first?.entry.name == all.map(\.entry.name)
            .min(by: { $0.localizedStandardCompare($1) == .orderedAscending }), "size/name")
        try expect(ModSort.published.sort(all).first?.publishedAt == all.compactMap(\.publishedAt).max() &&
            ModSort.updated.sort(all).first?.updatedAt == all.compactMap(\.updatedAt).max(), "date sorting")
        try expect(all.filter { $0.id == "reminder" }.count == 1 && all.first?.id == "session", "curated order")
        guard let mdl = catalog["mdl3"], let url = mdl.download, let digest = mdl.packageSHA,
              let size = mdl.downloadBytes else { throw Check.failed("missing GitHub pin") }
        let releases = Data("""
        [{"draft":false,"assets":[{"browser_download_url":"\(url.absoluteString)","size":\(size),"download_count":12,
        "digest":"sha256:\(digest)"},{"browser_download_url":"https://github.com/other","size":\(size),
        "download_count":5000,"digest":"sha256:\(digest)"}]}]
        """.utf8)
        let gh = try GitHubMods.parse(releases, catalog: catalog)
        try expect(gh.metrics["mdl3"]?.downloads == 12 && gh.metrics["hub"] == nil, "one matching asset only")
        func item(_ name: String, _ installed: Double?, _ updated: Double?, _ order: Int) -> ModInventory.Item {
            .init(id: name, name: name, version: "1", author: "", category: "visual", origin: "managed", content: nil,
                  enabled: order == 1, changed: false, stale: false, dependencyIssue: false, rollback: false,
                  adopted: false, localized: false, order: order, size: order + 1, installedAt: installed,
                  updatedAt: updated, banks: nil, files: [], requiredBy: [], requires: nil, repairable: nil)
        }
        let rows = [item("B", 1, 10, 1), item("A", 2, 5, 0), item("C", nil, nil, 2)]
        for (sort, key) in zip(ModSort.library, ["B", "A", "A", "B", "C", "B", "A"]) {
            try expect(sort.sort(rows).first?.id == key, "installed \(sort)")
        }
        try expect(rows.map(\.order) == [1, 0, 2], "display sort preserves load order")
    }

    private static func transfer(_ catalog: ModCatalog) async throws {
        let temp = try ModScratch()
        defer { withExtendedLifetime(temp) {} }
        let service = ModGuestService(history: ModHistory(file: temp.directory.appending(path: "history.json")))
        for cancel in [true, false] {
            let (events, report) = AsyncStream<ModProgress>.makeStream()
            let task = Task {
                defer { report.finish() }
                return try await service.addingDependency(to: nil, catalog: catalog, wanted: ["mdl3"]) {
                    report.yield($0)
                }
            }
            var updates = 0, last: Int64 = -1
            for await value in events {
                try expect(value.received >= last, "monotonic progress")
                last = value.received
                if value.received > 0 && value.received < value.expected {
                    updates += 1
                    if cancel { task.cancel(); break }
                }
            }
            do {
                _ = try await task.value
                try expect(!cancel, "cancelled transfer must not complete")
            } catch is CancellationError { try expect(cancel, "unexpected cancellation") }
            let state = await service.history.current()
            try expect(updates > 0 && (state.totals["mdl3"] ?? 0) == (cancel ? 0 : 1), "progress and transfer count")
            try expect(state.events.first?.download == (cancel ? .cancelled : .verified), "transfer receipt")
            print(cancel ? "Cancelled" : "Retry verified", "bytes", last, "intermediate progress samples", updates)
        }
    }

    /// Explicit opt-in. Only normally distributed public URLs and a disposable
    /// output folder. The separate Guest test receives normalized bytes.
    private static func live(_ catalog: ModCatalog, folder: URL) async throws {
        let cache = folder.appending(path: "feeds-v1.json")
        let service = ModGuestService(history: ModHistory(file: folder.appending(path: "history-v1.json")))
        let refresh = ModRefresh(feeds: ModFeed.standard, file: cache)
        let snapshot = await refresh.refresh(catalog: catalog, manual: false)
        let offers = ModOffer.collect(catalog: catalog, snapshot: snapshot)
        print("feeds", snapshot.batches.count, "failed", snapshot.failed.sorted(), "offers", offers.count)
        for offer in offers {
            print(offer.id, offer.platform.rawValue, "bytes", offer.size ?? -1,
                  "downloads", offer.downloads ?? -1, "rank", offer.rank ?? -1)
        }
        guard let listing = offers.first(where: { $0.id == "reminder" })?.listing else {
            throw Check.failed("missing public listing")
        }
        let log: ModProgress.Report = { value in
            if value.received == 0 || value.received >= value.expected ||
               (value.received * 100 / value.expected).isMultiple(of: 20) {
                print(value.name, value.received, "/", value.expected)
            }
        }
        let addOn = try await service.online(listing, catalog: catalog, build: listing.gameBuild, progress: log)
        let kit = try ModImporter.bundled("hudkit", catalog: catalog, resources: folder)
        let both = try ModImport.join([addOn, kit])
        let required = catalog.missing(for: both.packages, installed: [])
        let staged = try await service.addingDependency(to: both, catalog: catalog, wanted: required, progress: log)
        try expect(Set(staged.packages.map(\.id)) == ["reminder", "hudkit", "mdl3"], "live dependency resolution")
        try JSONEncoder().encode(staged.packages).write(to: folder.appending(path: "packages.json"), options: .atomic)
        try withExtendedLifetime(staged) { try FileManager.default.copyItem(at: staged.payload, to: folder.appending(path: "payload.bin")) }
        let state = await service.history.current()
        try expect(state.totals["mdl3"] == 1 && state.totals["reminder"] == 1, "live history")
        print("PASS verified downloads, dependency resolution and staged bytes", staged.size)
    }
}

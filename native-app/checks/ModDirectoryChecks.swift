import Foundation
import CryptoKit
#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif

private actor Responses: ModFeedTransport, ModImageTransport {
    var queue: [ModResponse]
    var headers: [(String?, String?)] = []
    var requested: [URL] = []
    private var hold = false
    private var suspended: CheckedContinuation<Void, Never>?

    init(_ values: [ModResponse]) { queue = values }

    func fetch(_ url: URL, etag: String?, modified: String?) async throws -> ModResponse {
        try await request(url, etag: etag, modified: modified)
    }

    func request(_ url: URL, etag: String?, modified: String?) async throws -> ModResponse {
        requested.append(url)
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
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--offline" {
            let folder = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
            let input = FileHandle.standardInput.readDataToEndOfFile()
            let installed = try JSONDecoder().decode(ModInventory.self, from: input)
            let scope = ModSnapshot.key(root: "isolated-review", stamp: "disposable")!
            let stage = folder.appending(path: "Library")
            try expect(!FileManager.default.fileExists(atPath: stage.path), "unique output required")
            let cache = ModRefresh(feeds: ModFeed.standard, file: folder.appending(path: "feeds-v1.json"))
            let offers = ModOffer.collect(catalog: catalog, snapshot: await cache.current(catalog: catalog))
            var listings = [String: ModListing]()
            for offer in offers { listings[offer.entry.installID] = offer.listing }
            let saved = try await ModLibrary(root: stage).commit(installed, scope: scope, listings: listings)
            let restored = try await ModLibrary(root: stage).snapshot(scope)
            try expect(restored?.inventory.token == "" && restored?.inventory.items == installed.items &&
                       saved.date == restored?.date && installed.items.allSatisfy { $0.filesOK == true },
                       "reopen real isolated installation with no live token")
            print("PASS persisted isolated installation", installed.items.map(\.id))
            return
        }
        let temp = try ModScratch()
        defer { withExtendedLifetime(temp) {} }
        let data = try Data(contentsOf: URL(fileURLWithPath: "../catalog/mods-v1.json"))
        try await scheduling(catalog, data, temp.directory)
        try await archive(catalog, data, temp.directory)
        try platforms(catalog, data)
        try browsing(catalog)
        try presentation(catalog, data)
        try await lifecycle(catalog, data, temp.directory)
        try await images(catalog, data, temp.directory)
        try await directoryImages(catalog, data, temp.directory)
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
        let file = root.appending(path: "fixture.zip")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        zip.arguments = ["-IB", "-c", """
        import sys, runpy
        m = runpy.run_path("checks/mod_checks.py")
        m["write_zip"](sys.argv[1], [(m["BANK"] + ".patch_0", m["patch"](12))])
        """, file.path]
        try zip.run()
        zip.waitUntilExit()
        try expect(zip.terminationStatus == 0, "create local sample")
        let payload = try Data(contentsOf: file)
        let bytes = payload.count
        let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        let url = URL(string: "https://github.com/example/mod/releases/download/v1/fixture.zip")!
        let row = ModListing(id: "fixture", platform: .github, name: "Fixture",
            summary: .init(en: "", zhCN: ""), author: "Example", authorURL: nil, cover: "clock",
            category: "hud", recommended: false, version: "1.0.0", fileSize: bytes,
            originalURL: URL(string: "https://github.com/example/mod/releases/tag/v1")!, downloadURL: url,
            dependencies: ["hudkit":"1.0.0"], gameBuild: dir.gameBuild, compatibility: .targeted,
            sha256: digest, publishedAt: nil, updatedAt: Date())
        try expect(row.canDownload(catalog: catalog, build: dir.gameBuild) &&
            !row.canDownload(catalog: catalog, build: "29999999"), "different builds")
        let transfer = ModTransfer(id: row.id, name: row.name, version: row.version, source: row.platform,
                                   url: url, bytes: bytes, digest: digest)
        try transfer.verify(file)
        var batch = try ModImporter.online(file, listing: row, catalog: catalog)
        try expect(batch.packages.map(\.id) == [row.key] &&
            catalog.missing(for: batch.packages, installed: []) == ["hudkit", "mdl3"], "pinned package and transitive dependencies")
        let altered = root.appending(path: "altered.zip")
        var raw = try Data(contentsOf: file)
        raw[0] ^= 1
        try raw.write(to: altered)
        try expect((try? transfer.verify(altered)) == nil, "wrong digest")
        try expect(!ModDirectory.acceptsDownload(URL(string: "https://github.com.evil.invalid/test.zip")!,
                    source: row.originalURL, platform: .github), "foreign URL")
        let ledger = root.appending(path: "download.json")
        let history = ModHistory(file: ledger)
        let token = UUID()
        batch.downloadIDs.insert(token)
        for result in [ModHistory.Download.cancelled, .failed, .local, .verified, .verified] {
            let event = ModHistory.Event(id: result == .verified ? token : UUID(), modID: row.id, name: row.name,
                version: row.version, source: row.platform, bytes: bytes, date: Date(), download: result, packages: [row.key])
            await history.record(event)
        }
        await history.finish(batch, result: .failed, catalog: catalog)
        await history.finish(batch, result: .succeeded, catalog: catalog)
        let cached = try ModImporter.online(file, listing: row, catalog: catalog)
        await history.finish(cached, result: .succeeded, catalog: catalog)
        let snapshot = await ModHistory(file: ledger).current()
        try expect(snapshot.events.count == 5 && snapshot.totals[row.id] == 1 && snapshot.events[0].download == .local &&
                   snapshot.events[1].installation == .succeeded && snapshot.events[1].date <= Date(), "verified exactly once")
        let downloads = ModArchiveCache(root: root.appending(path: "cached"))
        try downloads.store(file, for: transfer)
        try expect(try downloads.measure() == bytes, "cached archive bytes")
        let cacheService = ModGuestService(history: history, downloads: downloads)
        let reused = try await cacheService.online(row, catalog: catalog, build: row.gameBuild, progress: { _ in })
        await history.finish(reused, result: .succeeded, catalog: catalog)
        let cachedState = await history.current()
        try expect(cachedState.totals[row.id] == 1 && cachedState.events.first?.download == .cached &&
                   cachedState.events.first?.installation == .succeeded, "cached install never increments network total")
        let official = ModOffer.shelf(catalog: catalog, snapshot: .init()).filter { $0.entry.official }
        try expect(official.count == 1 && official[0].entry.hostHUD && official[0].recommended &&
                   official[0].release == nil && official[0].entry.download == nil &&
                   !official[0].canDownload(catalog, build: row.gameBuild), "discovery does not authorize a native install")

        func fixtureOffer(_ listing: ModListing) throws -> ModOffer {
            let feed = ModFeedBatch(items: [listing], catalogBuild: dir.gameBuild)
            guard let result = ModOffer.collect(catalog: catalog, snapshot: .init(batches: [feed]))
                .first(where: { $0.id == listing.id }) else { throw Check.failed("fixture offer") }
            return result
        }
        let offer = try fixtureOffer(row)
        let files = try await cacheService.cachedArchives()
        guard let archive = files.first(where: { $0.matches(offer) }) else { throw Check.failed("cache receipt") }
        let pickedFile = try await cacheService.cachedFile(archive)
        try expect(archive.id == digest && pickedFile == downloads.hit(transfer), "Finder selects the verified file")
        var other = row
        other.version = "1.0.1"
        try expect(!archive.matches(try fixtureOffer(other)), "same bytes, different version")
        let pending = root.appending(path: "pending-installs-v1.json")
        let job = ModInstallTicket(offer: offer, digest: archive.id, root: "first", scope: "scope",
                                   inventory: nil, reinstall: false, review: false)
        try ModLocalStore.save([job], to: pending)
        let loaded = try ModInstallTicket.load(from: pending)
        try expect(loaded == [job] && job.sameTarget(root: "first", scope: "scope", inventory: nil) &&
                   !job.sameTarget(root: "second", scope: "scope", inventory: nil) &&
                   !job.sameTarget(root: "first", scope: "other", inventory: nil), "restart and isolate pending installs")
        try await cacheService.clearUnusedCache(keeping: Set(loaded.map(\.digest)))
        let again = try await cacheService.onlineCached(archive, listing: row, catalog: catalog, build: row.gameBuild)
        let afterReuse = await history.current()
        try expect(again.contents == cached.contents && afterReuse.totals == cachedState.totals &&
                   afterReuse.events.first?.installation == .notRequested, "retained download is not a deployment")

        let another = UUID()
        await history.record(.init(id: another, modID: "mdl3", name: "MDL3", version: "3.6.0-dev.1", source: .github,
                                   bytes: 1, date: Date(), download: .cached, packages: ["mdl3", "hub"]))
        var picked = batch
        picked.downloadIDs.insert(another)
        picked.packages[0].id = "hub"
        await history.finish(picked, result: .failed, catalog: catalog)
        picked.packages[0].id = "mdl3"
        await history.finish(picked, result: .succeeded, catalog: catalog)
        let split = await ModHistory(file: ledger).current()
        try expect(split.source(for: "hub") == nil && split.source(for: "mdl3") == .github &&
                   split.events.first?.installation == .failed && split.totals == cachedState.totals &&
                   split.events.first(where: { $0.id == token })?.installation == .succeeded,
                   "split receipts preserve sibling failure, unrelated success and verified count")
        let unknown = downloads.root.appending(path: "unmanaged.zip")
        try raw.write(to: unknown)
        let unrelated = downloads.root.appending(path: String(repeating: "1", count: 64) + ".zip")
        try raw.write(to: unrelated)
        try expect(try downloads.measure() == bytes, "unowned digest-shaped filename is not reclaimable")
        try raw.write(to: downloads.hit(transfer)!)
        try expect(downloads.hit(transfer) == nil, "reject corrupted archive before reuse")
        try expect(try downloads.measure(clear: true) == 0 && FileManager.default.fileExists(atPath: unknown.path) &&
                   Data(contentsOf: unrelated) == raw,
                   "clear only managed archive cache")
        let hidden = ModOffer.collect(catalog: catalog, snapshot: .init())
        let retained = hidden.filter { $0.entry.needsAttribution }
        try expect(Set(retained.map(\.id)) == ["session", "supplies", "hudkit", "reminder"] &&
            retained.allSatisfy { !$0.entry.official && !$0.entry.bundled && $0.listing == nil },
            "third-party pins retained without distribution")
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
        try expect(ranked.items.map(\.id) == ["gb-12"] && recent.items.map(\.id) == ["gb-12"],
                   "both provider feeds exclude obsolete posts")
        try expect(GameBananaMods.details.batchQuery?([ranked, recent]) == "12", "one batch")
        let all = ModOffer.collect(catalog: catalog, snapshot: .init(batches: [curated, ranked, recent, counts]))
        // The maintained directory may include other posts from this provider.
        let source = ranked.items[0].originalURL
        let gb = all.filter { $0.entry.source == source }
        try expect(gb.count == 1 && gb[0].platform == .gamebanana && gb[0].downloads == 123 && gb[0].rank == 1 &&
                   gb[0].compatibility(nil) == .unknown && !gb[0].canDownload(catalog, build: nil), "popularity is not compatibility")
        let posts = all.filter { $0.platform == .gamebanana }
        let expected = Set(curated.items.filter { $0.platform == .gamebanana }.map(\.originalURL)).union([source])
        try expect(posts.count == expected.count && Set(posts.map(\.entry.source)) == expected &&
                   posts.filter { $0.entry.source != source }.allSatisfy { $0.rank == nil && $0.downloads == nil },
                   "distinct curated posts survive without inheriting another post's statistics")
        try expect(ModSort.downloads.sort(all).first?.id == "gb-12" && ModSort.popularity.sort(all).first?.id == "gb-12",
                   "rank/downloads, unknown last")
        try expect(ModSort.size.sort(all).first?.size == all.compactMap(\.size).max() &&
                   ModSort.name.sort(all).first?.entry.name == all.map(\.entry.name)
            .min(by: { $0.localizedStandardCompare($1) == .orderedAscending }), "size/name")
        try expect(ModSort.published.sort(all).first?.publishedAt == all.compactMap(\.publishedAt).max() &&
            ModSort.updated.sort(all).first?.updatedAt == all.compactMap(\.updatedAt).max(), "date sorting")
        try expect(all.filter { $0.id == "reminder" }.count == 1 && all.first?.id == curated.items.first?.id, "curated order")
        guard let mdl = catalog["mdl3"], let url = mdl.download, let digest = mdl.packageSHA,
              let size = mdl.downloadBytes else { throw Check.failed("missing GitHub pin") }
        try expect(all.first { $0.id == mdl.id }?.size == size, "preserve pinned MDL3 download size")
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

    private static func browsing(_ catalog: ModCatalog) throws {
        for size in ModPage.sizes {
            let source = Array(1...607).filter { $0 % 3 != 0 }.sorted(by: >)
            let last = ModPage(count: source.count, size: size, requested: .max)
            let union = (1...last.total).flatMap { step -> [Int] in
                let page = ModPage(count: source.count, size: size, requested: step)
                return page.slice(source)
            }
            try expect(union == source && last.number == last.total && last.numbers.contains(last.total),
                       "paginate filtered and sorted rows, no duplicates")
        }
        try expect(ModPage(count: 12, size: -1, requested: 2).total == 1 &&
                   ModPage(count: 0, size: 48, requested: 2).number == 1 &&
                   ModPage(count: 200, size: 12, requested: 7).numbers == [1, 5, 6, 7, 8, 9, 17], "pager bounds")
        let from = URL(string: "https://files.gamebanana.com/mods/cape.zip")!
        let to = URL(string: "https://filecache47.gamebanana.com/mods/cape.zip")!
        let first = URL(string: "https://gamebanana.com/dl/1")!
        try expect(ModTransfer.acceptsRedirect(.gamebanana, from: first, to: from) &&
                   ModTransfer.acceptsRedirect(.gamebanana, from: from, to: to) &&
                   !ModTransfer.acceptsRedirect(.gamebanana, from: first, to: to) &&
                   !ModTransfer.acceptsRedirect(.gamebanana, from: from, to: URL(string: "https://filecache47.gamebanana.com/mods/other.zip")!) &&
                   !ModTransfer.acceptsRedirect(.gamebanana, from: from, to: URL(string: "https://filecache47.gamebanana.com.invalid/mods/cape.zip")!),
                   "public download redirects stay on the same CDN path")
        let source = URL(string: "https://github.com/author/mods/releases/tag/final")!
        let asset = GitHubMods.assetURL(source: source, filename: "final.7z")!
        var listing = ModListing(id: "sample", platform: .github, name: "Cape", summary: .init(en: "E", zhCN: "中"),
            author: "Tester", authorURL: nil, cover: "shield", category: "armor", recommended: true, version: "1",
            fileSize: nil, originalURL: source, downloadURL: nil, dependencies: [:], gameBuild: nil,
            compatibility: .unknown, sha256: nil, publishedAt: nil, updatedAt: nil, allowProviderDownload: true,
            releaseAsset: "final.7z")
        let bytes = String(repeating: "a", count: 64)
        let response = Data("""
        [{"draft":false,"assets":[{"browser_download_url":"\(asset.absoluteString)","size":901,"download_count":48,
        "digest":"sha256:\(bytes)"}]}]
        """.utf8)
        let parsed = try GitHubMods.parse(response, catalog: catalog)
        let releases = GitHubMods.enrich(listing, batches: [parsed])
        try expect(releases.0.canDownload(catalog: catalog, build: nil) && releases.0.sha256 == bytes &&
                   releases.1?.downloads == 48 && releases.0.downloadURL == asset &&
                   GitHubMods.assetURL(source: source, filename: "bad.dmg") == nil, "one explicitly named GitHub file")
        listing.sha256 = String(repeating: "b", count: 64)
        try expect(GitHubMods.enrich(listing, batches: [parsed]).0.downloadURL == nil, "digest mismatch does not authorize")
        let key = "cd4238c6a0c69e32/0000000000000001"
        let other = "cd4238c6a0c69e32/0000000000000002"
        listing.replacementTargets = [.init(kind: .helmet, name: "Visor", zhCN: "面罩", model: "A-01", resourceKeys: [key])]
        let item = ModScope(id: "1", name: "One", actual: [key], listing: listing)
        let collision = ModScope(id: "2", name: "Other", actual: [key], listing: nil)
        let disjoint = ModScope(id: "3", name: "Other", actual: [other], listing: listing)
        let maybe = ModScope(id: "4", name: "Other", actual: nil, listing: listing)
        let unreadable = ModScope(id: "5", name: "Other", actual: nil, listing: nil)
        try expect(item.overlaps(collision, installed: true)?.level == .exact &&
                   item.overlaps(collision, installed: true, enabled: false)?.level == .inactive &&
                   item.overlaps(disjoint, installed: true) == nil &&
                   item.overlaps(maybe, installed: false)?.level == .possible &&
                   item.overlaps(unreadable, installed: true)?.level == .unknown, "measured vs advisory resources")
        try expect(ModReplacement.stated(in: "Replace armor PH-9-56 or RS-6 to Portrait").compactMap(\.model) == ["PH-9-56", "RS-6"] &&
                   ModReplacement.stated(in: "New look for PH-9-56").isEmpty &&
                   ModReplacement.stated(in: "Cape - Blazing Samaritan").first?.kind == .cape,
                   "bounded author statements, no target from an arbitrary title")
        try expect(!ModTranslation.preserves("替换头盔", input: "Replace helmet A-44", terms: []) &&
                   ModTranslation.preserves("替换 A-44 头盔", input: "Replace helmet A-44", terms: []),
                   "reject translation that changes the model")
        let staging = try ModScratch()
        let local = ModPackage(id: "asset-" + bytes, name: "Cape", version: "", author: "", category: "visual",
                               files: [.init(key: "0123456789abcdef.patch_0", sha: bytes, bytes: 30)])
        var draft = ModImport(scratch: staging, payload: try staging.makeFile(), packages: [local])
        draft.resources[local.id] = [key]
        let offer = ModOffer.collect(catalog: catalog, snapshot: .init(batches: [.init(items: [listing], catalogBuild: "12345")]))
            .first { $0.id == listing.id }!
        var multi = listing
        multi.replacementTargets = [.init(kind: .armor, model: "B-02", resourceKeys: [key, other])]
        let alternate = ModOffer.collect(catalog: catalog, snapshot: .init(batches: [.init(items: [multi], catalogBuild: "12345")]))
            .first { $0.id == multi.id }!
        try expect(ModTargetIndex([alternate]).matches([key]).isEmpty &&
                   ModTargetIndex([offer, alternate]).matches([key]).isEmpty &&
                   ModTargetIndex([alternate]).matches([key, other]).first?.model == "B-02",
                   "partial or ambiguous resources do not identify equipment")
        let matcher = ModMatcher([offer], history: .init())
        var batch = ModBatch(rows: [.init(source: "Cape", choices: [.init(name: "Choice", payload: draft)])])
        matcher.enrich(&batch, from: 0)
        try expect(batch.rows[0].choice?.candidates == [listing.id] && batch.rows[0].choice?.package.id == local.id,
                   "name is a suggestion only")
        try batch.confirmMatch(batch.rows[0].id, offer: offer)
        try expect(batch.rows[0].choice?.package.version == "" && batch.rows[0].choice?.package.id == listing.key,
                   "confirmation cannot invent an unknown local version")
        var exact = ModBatch(rows: [.init(source: "x", choices: [.init(name: "x", payload: draft, archiveSHA256: listing.sha256)])])
        matcher.enrich(&exact, from: 0)
        try expect(exact.rows[0].choice?.match?.reason == .archive && exact.rows[0].choice?.payload.resources[listing.key] == [key],
                   "archive match preserves measured resource IDs")
        let receipt = ModHistory.Event(id: UUID(), modID: listing.id, name: listing.name, version: "0.9",
            source: listing.platform, bytes: 30, date: Date(), download: .verified, packages: [listing.key],
            contentSHA256: draft.contents[0], sourceIdentity: listing.sourceIdentity,
            requirements: ["mdl3": "3.6.0-dev.1"], gameBuild: "12345")
        var restored = ModBatch(rows: [.init(source: "old", choices: [.init(name: "old", payload: draft)])])
        var unbound = restored
        ModMatcher([offer], history: .init(events: [receipt])).enrich(&restored, from: 0)
        let prior = restored.rows[0].choice
        try expect(prior?.package.version == "0.9" && prior?.package.requires == receipt.requirements &&
                   prior?.payload.targets[listing.key] == "12345", "a previous release keeps its own requirements and build")
        var foreign = receipt
        foreign.sourceIdentity = bytes
        ModMatcher([offer], history: .init(events: [foreign])).enrich(&unbound, from: 0)
        try expect(unbound.rows[0].choice?.match == nil, "catalog id reuse must not rebind a different repository")
        print("PASS paging, release file pins, CDN redirects, local match, typed replacements, conflicts, translation guard")
    }

    private static func presentation(_ catalog: ModCatalog, _ data: Data) throws {
        let original = try ModFeedBatch.curated(data, catalog)
        let cards = ModOffer.collect(catalog: catalog, snapshot: .init(batches: [original]))
        for (id, category) in ["ping": ModFunction.network, "session": .time, "supplies": .hud,
                               "reminder": .utility, "hub": .data, "mdl3": .framework, "camo": .weapon] {
            try expect(cards.first { $0.id == id }?.function == category, "schema 1 classification \(id)")
        }
        try expect(ModFunction.allCases.count == 12 && ModFunction.variant("ping") == 375255177 &&
                   ModFunction.variant("session") == 3277802743, "deterministic artwork across processes")
        try expect(ModFunction.resolve(id: "ping", category: "hud", explicit: "data") == .data &&
                   ModFunction.resolve(id: "test", category: "hud", explicit: "future") == .other,
                   "editor override, unknown display type falls back")
        let index = #"""
        {"_aRecords":[{"_idRow":22,"_sModelName":"Mod","_sName":"Example","_aGame":{"_idRow":20276},
          "_sProfileUrl":"https://gamebanana.com/mods/22","_sVersion":"v1.3.0","_nLikeCount":7,
          "_aSubmitter":{"_sName":"Author","_sProfileUrl":"https://gamebanana.com/members/33"},
          "_bHasFiles":true,"_bHasContentRatings":false,"_sInitialVisibility":"show","_bIsObsolete":false,
          "_aPreviewMedia":{"_aImages":[
            {"_sType":"video","_sBaseUrl":"https://images.gamebanana.com/img/ss/mods","_sFile":"bad.png"},
            {"_sType":"screenshot","_sBaseUrl":"https://images.gamebanana.com/img/ss/mods","_sFile":"full.jpg",
             "_sFile530":"../other.jpg","_sFile220":"thumb.jpg"}]}}]}
        """#
        let stats = #"""
        [{"_idRow":22,"_aGame":{"_idRow":20276},"_sVersion":"1.3.0","_nDownloadCount":256,
          "_aFiles":[{"_sVersion":"1.3.0","_bIsArchived":false},{"_sVersion":"1.2.0","_bIsArchived":true}],
          "_sLicense":"<a rel=\"license\" href=\"http://creativecommons.org/licenses/by-nc-nd/4.0/\">",
          "_sText":"Replace armor AB-12 or CD-34 to Example.<br>Credits"}]
        """#
        let feed = try GameBananaMods.parseIndex(Data(index.utf8), ranked: true)
        let detail = try GameBananaMods.parseDetails(Data(stats.utf8))
        func offer(_ detail: ModFeedBatch, _ directory: ModFeedBatch? = nil) throws -> ModOffer {
            let batches = [directory, feed, detail].compactMap { $0 }
            let results = ModOffer.collect(catalog: catalog, snapshot: .init(batches: batches))
                .filter { $0.platform == .gamebanana }
            guard results.count == 1, let first = results.first else { throw Check.failed("post deduplication") }
            return first
        }
        let dynamic = try offer(detail)
        try expect(dynamic.rank == 1 && dynamic.downloads == 256 && dynamic.displayVersion == "v1.3.0" &&
                   dynamic.function == .armor && dynamic.listing?.summary.zhCN.contains("AB-12、CD-34") == true &&
                   dynamic.listing?.thumbnail?.lastPathComponent == "thumb.jpg" &&
                   dynamic.listing?.images.map(\.lastPathComponent) == ["full.jpg"] &&
                   dynamic.listing?.platformPreview?.license == .byNCND, "public media, credit, version and description")
        let conflict = stats.replacingOccurrences(of: #""_sVersion":"1.3.0","_bIsArchived""#,
                                                    with: #""_sVersion":"4","_bIsArchived""#)
        let conflicted = try offer(GameBananaMods.parseDetails(Data(conflict.utf8)))
        try expect(conflicted.displayVersion == nil && conflicted.newerVersion == nil &&
                   ModVersion.label("n/a") == nil && ModVersion.label("") == nil, "unknown or ambiguous version")
        let restricted = try GameBananaMods.parseDetails(Data(stats.replacingOccurrences(
            of: "creativecommons.org", with: "unrecognized.invalid").utf8))
        try expect(try offer(restricted).listing?.thumbnail == nil, "source with unknown rights")
        let malformed = index.replacingOccurrences(of: #""_aImages":["#, with: #""_aImages":false,"ignored":["#)
        let noImage = try GameBananaMods.parseIndex(Data(malformed.utf8), ranked: true)
        try expect(noImage.items.count == 1 && noImage.metrics["gb-22"]?.preview == nil,
                   "bad image metadata does not suppress a safe result")
        let mature = index.replacingOccurrences(of: #""_bHasContentRatings":false"#, with: #""_bHasContentRatings":true"#)
        try expect(try GameBananaMods.parseIndex(Data(mature.utf8), ranked: false).items.isEmpty, "visibility gate")
        var edited = ModListing(id: "curated", platform: .gamebanana, name: "Example", summary: .init(en: "A", zhCN: "说明"),
            author: "Author", authorURL: dynamic.listing?.authorURL, cover: "scope", category: "visual", recommended: true,
            version: "1.3.0", fileSize: nil, originalURL: dynamic.entry.source, downloadURL: nil, dependencies: [:],
            gameBuild: nil, compatibility: .unknown, sha256: nil, publishedAt: nil, updatedAt: nil,
            coverURL: "catalog/images/curated.webp", functionalCategory: "character")
        func curated() throws -> ModOffer {
            try offer(detail, .init(items: [edited], catalogBuild: "27243501"))
        }
        let merged = try curated()
        try expect(merged.id == "curated" && merged.function == .character && merged.downloads == 256 &&
                   merged.listing?.cardImages.map(\.url.lastPathComponent) == ["curated.webp", "thumb.jpg"] &&
                   merged.listing?.summary.zhCN == "说明" && merged.entry.category == "visual" &&
                   !merged.canDownload(catalog, build: nil), "curated identity and art before API, unchanged policy")
        let fileFields = #""_idRow":44,"_nFilesize":8192,"_sFile":"item.zip","_sDownloadUrl":"https://gamebanana.com/dl/44","_sMd5Checksum":"0123456789abcdef0123456789abcdef","_bHasContents":true,"_sAnalysisState":"done","_sAnalysisResult":"ok","_sAvState":"done","_sAvResult":"clean","_bIsArchived":false"#
        let verified = stats.replacingOccurrences(of: #""_bIsArchived":false"#, with: fileFields)
        func withFile(_ text: String, _ row: ModListing) throws -> ModOffer {
            try offer(GameBananaMods.parseDetails(Data(text.utf8)), .init(items: [row], catalogBuild: "27243501"))
        }
        var pinned = edited
        pinned.sha256 = String(repeating: "a", count: 64)
        let direct = try withFile(verified, pinned)
        try expect(direct.canDownload(catalog, build: nil) && direct.listing?.providerFile?.file == 44 &&
                   direct.listing?.sha256 == pinned.sha256, "a catalog hash survives public endpoint resolution")
        let incomplete = verified.replacingOccurrences(of: #""_sAvState":"done""#, with: #""_sAvState":"pending""#)
        try expect(try !withFile(incomplete, pinned).canDownload(catalog, build: nil), "no public link before file checks finish")
        pinned.allowProviderDownload = false
        try expect(try !withFile(verified, pinned).canDownload(catalog, build: nil), "provider download opt-out")
        edited.usePlatformImages = false
        try expect(try curated().listing?.images.map(\.lastPathComponent) == ["curated.webp"], "explicit opt-out")
        edited.usePlatformImages = true
        let unconfirmed = try offer(restricted, .init(items: [edited], catalogBuild: "27243501"))
        try expect(unconfirmed.listing?.platformPreview != nil, "catalog permission with matching author and post")
        let other = index.replacingOccurrences(of: "members/33", with: "members/44")
        let foreign = try GameBananaMods.parseIndex(Data(other.utf8), ranked: true)
        try expect(GameBananaMods.enrich(edited, rows: foreign.items, metrics: Array(foreign.metrics.values),
                                        providerOnly: false).platformPreview == nil, "author mismatch prevents media use")
        print("PASS display taxonomy, IDs, source deduplication, GameBanana consent, descriptions, version conflicts")
    }

    private static func transfer(_ catalog: ModCatalog) async throws {
        let temp = try ModScratch()
        defer { withExtendedLifetime(temp) {} }
        let service = ModGuestService(history: ModHistory(file: temp.directory.appending(path: "history.json")),
                                      downloads: .init(root: temp.directory.appending(path: "downloads")))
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
        let refresh = ModRefresh(feeds: ModFeed.standard, file: cache)
        let snapshot = await refresh.refresh(catalog: catalog, manual: false)
        let offers = ModOffer.collect(catalog: catalog, snapshot: snapshot)
        print("feeds", snapshot.batches.count, "failed", snapshot.failed.sorted(), "offers", offers.count)
        for offer in offers {
            print(offer.id, offer.platform.rawValue, "bytes", offer.size ?? -1,
                  "downloads", offer.downloads ?? -1, "rank", offer.rank ?? -1)
        }
        try expect(!snapshot.batches.isEmpty && offers.filter { $0.entry.needsAttribution }.allSatisfy {
            !$0.entry.official && $0.listing == nil
        }, "current directory and third-party identity")
    }
}

private extension ModDirectoryChecks {
    static func lifecycle(_ catalog: ModCatalog, _ data: Data, _ root: URL) async throws {
        let history = root.appending(path: "verified")
        let records = URL(fileURLWithPath: "Resources/mod-verifications-v1.json")
        let evidence = ModVerificationStore(root: history, seed: records)
        let stored = await evidence.synchronize()
        try expect(!stored.unavailable && stored.entries.count == 16, "migration of archived DEV and author receipts")
        let directory = try ModDirectory.parse(data, catalog: catalog)
        let catalogItems = Dictionary(uniqueKeysWithValues: directory.items.map { ($0.id, $0) })
        let host = ModSnapshot.key(root: "instance", stamp: "volume:1:birth")!
        let other = ModSnapshot.key(root: "instance", stamp: "volume:2:birth")!
        let target = String(repeating: "b", count: 64)
        let fresh = String(repeating: "c", count: 64)
        let token = String(repeating: "d", count: 64)
        let libraryRoot = root.appending(path: "library")
        let library = ModLibrary(root: libraryRoot)
        func item(_ key: String, version: String? = nil, active: Bool = true, changed: Bool = false,
                  altered: Bool = false) -> ModInventory.Item {
            let source = catalog[key]!
            var files = source.files.map(\.sha).sorted()
            if altered { files[0] = fresh }
            return .init(id: key, name: source.name, version: version ?? source.version,
                         author: source.author, category: source.category, origin: "managed",
                         content: ModVerification.fingerprint(files), enabled: active, changed: changed,
                         stale: false, dependencyIssue: false, rollback: false, adopted: false, localized: false,
                         order: key == "mdl3" ? 1 : 0, size: source.displaySize ?? 0,
                         installedAt: 4800, updatedAt: 4900, banks: nil,
                         files: source.files.map(\.key), requiredBy: [], requires: source.requires, repairable: nil,
                         fileSHA256: files, filesOK: !changed)
        }
        func inventory(_ rows: [ModInventory.Item], build: String = "27243501", fx: String = "1.14.0",
                       game: String? = nil) -> ModInventory {
            .init(token: token, build: build, target: game ?? target, fxVersion: fx, free: 50_000_000,
                  items: rows, pending: false, external: false, canUndoOrder: false, canClean: false, canResetOrder: false)
        }
        let ping = item("ping"), loader = item("mdl3")
        let setup = inventory([ping, loader])
        func status(_ test: ModInventory, using evidence: ModEvidence = stored) -> ModCompatibility {
            evidence.status(id: "ping", inventory: test, item: test["ping"])
        }
        try expect(status(setup) == .tested && stored.status(id: "mdl3", inventory: setup, item: loader) == .tested,
                   "archive matches exact build, FX, members and dependencies")
        for clone in [inventory([ping, loader], build: "99999999"), inventory([ping, loader], fx: "1.15.0"),
                      inventory([ping, item("mdl3", version: "9.0")]), inventory([ping, item("mdl3", altered: true)]),
                      inventory([item("ping", changed: true), loader]), inventory([item("ping", altered: true), loader]),
                      inventory([item("ping", version: "1.2"), loader]), inventory([])] {
            try expect(status(clone) == .historical, "never inherit a different observation")
        }
        let current = inventory([item("session"), item("hudkit"), loader])
        try expect(stored.status(id: "session", inventory: current, item: current["session"]) == .historical &&
                   stored.status(id: "hudkit", inventory: current, item: current["hudkit"]) == .unknown,
                   "installation only does not certify gameplay")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let synced = try await library.commit(setup, scope: host, listings: catalogItems, date: now)
        let restart = ModLibrary(root: libraryRoot)
        let copy = try await restart.snapshot(host)
        try expect(copy?.inventory == synced.inventory && copy?.inventory.token == "" &&
                   copy?.inventory["ping"]?.enabled == true && copy?.listings["ping"]?.author == ping.author &&
                   copy?.date == now && status(copy!.inventory) == .tested, "offline restart, no reusable mutation token")
        try expect(try await restart.snapshot(other) == nil, "unrelated image must never inherit the last scope")
        var rejected = inventory([])
        rejected.token = ""
        let failure = try? await restart.commit(rejected, scope: host, listings: [:])
        try expect(failure == nil, "untrusted empty scan refused")
        try expect(try await restart.snapshot(host)?.inventory == copy?.inventory, "failure keeps last sync")
        let disabled = inventory([item("ping", active: false), loader])
        let saved = try await restart.commit(disabled, scope: host, listings: [:])
        try expect(saved.listings["ping"] != nil && status(saved.inventory) == .tested &&
                   saved.inventory["ping"]?.enabled == false, "reconnect and directory deletion preserve receipts")
        _ = try await restart.commit(inventory([], game: fresh), scope: other, listings: [:])
        _ = try await restart.commit(inventory([], game: fresh), scope: host, listings: [:])
        try expect(try await restart.snapshot(host)?.inventory.items.count == 0, "successful empty scan replaces active list")
        try expect(try await restart.snapshot(host, target: target)?.inventory == saved.inventory, "separate Steam libraries")
        let restored = try await restart.commit(setup, scope: host, listings: [:])
        try expect(status(restored.inventory) == .tested, "reinstall and rollback recover historical result")
        try expect(try await restart.snapshot(other)?.inventory.items.isEmpty == true, "separate images after switch")
        let issue = try await evidence.record(.incompatible, item: ping, inventory: setup)
        try expect(status(setup, using: issue) == .incompatible, "local issue appended")
        let incoming = catalog["ping"]!.package
        try expect(issue.blocked(incoming, sourceID: "ping", in: [incoming], catalog: catalog,
                                 inventory: inventory([])), "incidents survive uninstall including absent prerequisites")
        try expect(!issue.blocked(incoming, sourceID: "ping", in: [incoming], catalog: catalog,
                                  inventory: inventory([item("mdl3", altered: true)])), "changed loader re-evaluated")
        let project = stored.entries.first(where: { $0.record.modID == "ping" })!.record
        let withRemote = ModVerification(modID: project.modID, version: "2.0", fileSHA256: project.fileSHA256,
            archiveSHA256: nil, gameBuild: project.gameBuild, fxVersion: project.fxVersion,
            dependencies: project.dependencies, dependencyContent: project.dependencyContent,
            result: .compatible, verifiedAt: project.verifiedAt, source: "project")
        _ = await evidence.synchronize([withRemote, withRemote])
        let afterRestart = await ModVerificationStore(root: history, seed: nil).synchronize()
        try expect(afterRestart.entries.count == 18 && status(setup, using: afterRestart) == .incompatible &&
                   status(inventory([ping, loader], game: fresh), using: afterRestart) == .tested,
                   "local and remote append-only records survive missing catalog, no cross-target issue")
        let preset = ModProfile(name: "One", inventory: setup)
        _ = try await restart.update(.profile(preset), target: target)
        var duplicate = preset
        duplicate.id = UUID()
        duplicate.name = "Two"
        _ = try await restart.update(.profile(duplicate), target: target)
        duplicate.name = "Renamed"
        _ = try await restart.update(.profile(duplicate), target: target)
        _ = try await restart.update(.remove(preset.id), target: target)
        _ = try await restart.update(.favorite("ping", "0.1.3"), target: target)
        _ = try await restart.update(.ignore("session", "1.1.0"), target: target)
        let prefs = try await ModLibrary(root: libraryRoot).preferences(target: target)
        try expect(prefs.profiles == [duplicate] && prefs.favorites["ping"] == "0.1.3" &&
                   duplicate.missing(in: inventory([loader])) == ["ping"], "profiles, favorites and missing dependency")
        let otherPrefs = try await restart.preferences(target: fresh)
        try expect(otherPrefs.profiles.isEmpty && otherPrefs.ignored.isEmpty && !otherPrefs.favorites.isEmpty, "preference scope")
        for id in ["ping", "mdl3", "ping"] { _ = try await restart.update(.view(id), target: nil) }
        let reads = try await ModLibrary(root: libraryRoot).preferences(target: target)
        try expect(reads.viewed == ["ping", "mdl3"], "recent views survive restart and deduplicate")
        let cleared = try await restart.update(.clearViewed, target: target)
        try expect(cleared.viewed.isEmpty && cleared.favorites == prefs.favorites &&
                   cleared.profiles == prefs.profiles && status(setup) == .tested, "clear only views")
        let sharing = try ModShare.make(inventory: setup, catalog: catalog, listings: catalogItems, profile: duplicate)
        let encoded = try JSONEncoder().encode(sharing)
        let json = String(decoding: encoded, as: UTF8.self)
        try expect(![token, target, "Renamed", "downloadURL", "files", "account", "/Users/"].contains(where: json.contains),
                   "portable profile omits private and executable fields")
        let read = try ModShare.decode(encoded)
        let installedPlan = ModSharePlan(share: read, inventory: setup, catalog: catalog, offers: [], blocked: [])
        let missingPlan = ModSharePlan(share: read, inventory: inventory([loader]), catalog: catalog, offers: [], blocked: [])
        try expect(installedPlan.allowed && installedPlan.missing.isEmpty && read.enabled == ["ping", "mdl3"] &&
                   missingPlan.missing == ["ping"] && !missingPlan.allowed, "profile order and unresolved source")
        let invalid = Data((#"{"downloadURL":"https://example.invalid/untrusted","command":"run","# + json.dropFirst()).utf8)
        try expect((try? ModShare.decode(invalid)) == nil &&
                   !ModSharePlan(share: read, inventory: setup, catalog: catalog, offers: [], blocked: ["mdl3"]).allowed,
                   "reject executable metadata and incompatible components")
        let old = inventory([item("session", version: "1.0.0"), item("supplies", version: "1.0.0"), loader])
        let offers = ModOffer.collect(catalog: catalog, snapshot: .init())
        let updates = ModUpdate.available(in: old, offers: offers, catalog: catalog, ignored: prefs.ignored, incompatible: [])
        try expect(updates.isEmpty && prefs.ignored["session"] == "1.1.0", "retired offers cannot update installed copies")
        let blocked = ModUpdate.available(in: old, offers: offers, catalog: catalog, ignored: [:], incompatible: ["mdl3"])
        try expect(!blocked.contains(where: \.canStage), "preflight prevents incompatible dependency update")
        try expect(ModVersion.newer("v1.10", than: "1.2") && ModVersion.newer("1.2.3", than: "1.2.3-dev.1") &&
                   !ModVersion.newer("v1.0-dev", than: "1.0") && !ModVersion.newer("?", than: "1.0"), "version semantics")
        print("PASS archived evidence, local reports, offline reboot, reconnect, image/library isolation, rollback, profiles, updates")
    }

    static func images(_ catalog: ModCatalog, _ data: Data, _ root: URL) async throws {
        var listing = try ModDirectory.parse(data, catalog: catalog).items[0]
        let path = "https://raw.githubusercontent.com/owner/repo/main/"
        listing.coverURL = path + "full.png"
        listing.thumbnailURL = path + "small.png"
        listing.previewImages = [path + "full.png", path + "another.jpg", "file:///private/photo.png"]
        guard let url = listing.thumbnail else { throw Check.failed("safe thumbnail") }
        try expect(listing.images.count == 2 && url.lastPathComponent == "small.png" &&
                   ModImages.approved("https://user@raw.githubusercontent.com/owner/repo/main/a.png") == nil &&
                   ModImages.approved("https://localhost/untrusted.png") == nil, "gallery safety, duplicates and order")
        // Use two existing project icon sizes to exercise ImageIO locally, never a catalog illustration.
        let icon = URL(fileURLWithPath: "Assets.xcassets/AppIcon.appiconset")
        let png = try Data(contentsOf: icon.appending(path: "icon-32.png"))
        let updated = try Data(contentsOf: icon.appending(path: "icon-64.png"))
        let client = Responses([.init(status: 200, body: png, etag: "v1", modified: "initial"),
                                .init(status: 304, body: Data()),
                                .init(status: 200, body: updated, etag: "v2"),
                                .init(status: 200, body: Data("broken".utf8))])
        let folder = root.appending(path: "Media")
        let cache = ModImageCache(root: folder, client: client)
        let start = Date().addingTimeInterval(-60)
        await client.freeze()
        async let first = cache.image(url, revision: "1", sync: start, pixels: 32, online: true, fallbackKey: "A")
        await client.waitUntilStarted()
        async let second = cache.image(url, revision: "1", sync: start, pixels: 32, online: true, fallbackKey: "A")
        await client.release()
        let pair = await (first, second)
        try expect(pair.0?.width == 32 && pair.1?.width == 32, "both readers see same image")
        try expect(await client.headers.count == 1, "coalesced requests")
        let restart = ModImageCache(root: folder, client: client)
        _ = await restart.image(url, revision: "1", sync: start, pixels: 32, online: true)
        try expect(await client.headers.count == 1, "reuse disk cache offline")
        _ = await restart.image(url, revision: "1", sync: Date().addingTimeInterval(1), pixels: 32, online: true)
        let served = await client.headers
        try expect(served.count == 2 && served[1].0 == "v1" && served[1].1 == "initial", "conditional same-URL refresh")
        _ = await restart.image(url, revision: "2", sync: start, pixels: 64, online: true)
        let retained = await restart.image(url, revision: "3", sync: start, pixels: 64, online: true)
        try expect(retained?.width == 64, "bad refresh retains last good version")
        await restart.pause(true)
        let fallback = await restart.image(listing.images[1], revision: "x", sync: start,
                                           pixels: 64, online: true, fallbackKey: "A")
        try expect(fallback?.width == 64, "new URL offline can reuse last approved cover")
        try expect(await client.headers.count == 4, "no fetch during game")
        await restart.pause(false)
        let privateFile = folder.appending(path: "private")
        try png.write(to: privateFile)
        let link = folder.appending(path: String(repeating: "a", count: 64))
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: privateFile)
        let unrelated = folder.appending(path: String(repeating: "c", count: 64))
        try png.write(to: unrelated)
        let before = try await restart.usage()
        let after = try await restart.usage(clear: true)
        try expect(before.bytes > 0 && before.files[unrelated.lastPathComponent] == nil &&
                   after.bytes == 0 && FileManager.default.fileExists(atPath: link.path),
                   "remove only owned artwork and lookup records")
        try expect(try Data(contentsOf: privateFile) == png && Data(contentsOf: unrelated) == png, "unmanaged file intact")
        print("PASS images, conditional refresh, memory/disk cache, coalescing, failed replacement, game suspension")
    }

    static func directoryImages(_ catalog: ModCatalog, _ data: Data, _ root: URL) async throws {
        let base = "https://raw.githubusercontent.com/LSJOP/helldivers2-fx-launcher/refs/heads/dev/dot/catalog/images/"
        let thumb = "catalog/images/ping/thumb.webp"
        let absolute = base + "ping/thumb.webp"
        try expect([thumb, "./" + thumb, "/" + thumb, "images/ping/thumb.webp", absolute].allSatisfy {
            ModImages.approved($0)?.absoluteString == absolute
        }, "canonical Raw URL for repository and catalog relative images")
        for invalid in ["catalog/images/../test.webp", "images/%2e%2e/p.webp", "images/a.png?key=x",
                        "catalog/images//bad.jpg", "//host/images/test.jpg", "assets/test.png",
                        "catalog/images/x.svg", "file:///tmp/item.png"] {
            try expect(ModImages.approved(invalid) == nil, "unsafe image path \(invalid)")
        }
        guard var json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var rows = json["items"] as? [[String: Any]], let n = rows.firstIndex(where: { $0["id"] as? String == "ping" }),
              let previous = try ModDirectory.parse(data, catalog: catalog).items.first(where: { $0.id == "ping" })
        else { throw Check.failed("catalog picture fixture") }
        rows[n]["thumbnailURL"] = thumb
        rows[n]["coverURL"] = base + "ping/cover.webp"
        rows[n]["previewImages"] = ["images/ping/cover.webp", "images/ping/view.webp"]
        rows[n]["thumbnailVersion"] = "thumb-1"
        rows[n]["coverVersion"] = "cover-1"
        rows[n]["previewVersions"] = ["cover-1", "view-1"]
        rows[n]["functionalCategory"] = "network"
        json["items"] = rows
        let modified = try JSONSerialization.data(withJSONObject: json)
        let parsed = try ModFeedBatch.curated(modified, catalog)
        guard var listing = parsed.items.first(where: { $0.id == "ping" }) else { throw Check.failed("missing listing") }
        try expect(listing.key == previous.key && listing.sha256 == previous.sha256 &&
                   listing.version == previous.version && listing.dependencies == previous.dependencies &&
                   listing.compatibility == previous.compatibility && listing.category == previous.category,
                   "display metadata independent of package, identity and verification")
        let binary = try JSONEncoder().encode(listing)
        let restored = try JSONDecoder().decode(ModListing.self, from: binary)
        try expect(restored.cardImages.map(\.revision) == ["thumb-1"] &&
                   restored.galleryImages.map(\.revision) == ["cover-1","view-1"], "independent asset revisions and dedup")
        // One transparent WebP pixel exercises the platform codec without shipping an author's artwork.
        guard let webp = Data(base64Encoded: "UklGRh4AAABXRUJQVlA4TBEAAAAvAAAAAAfQ//73v/+BiOh/AAA="),
              ModImages.decode(webp, pixels: 32)?.width == 1 else { throw Check.failed("ImageIO WebP") }
        let icon = try Data(contentsOf: URL(fileURLWithPath: "Assets.xcassets/AppIcon.appiconset/icon-32.png"))
        let client = Responses([.init(status: 200, body: webp), .init(status: 200, body: icon),
                                .init(status: 200, body: webp), .init(status: 200, body: icon),
                                .init(status: 404, body: Data()), .init(status: 200, body: webp)])
        let folder = root.appending(path: "Raw")
        let cache = ModImageCache(root: folder, client: client)
        let now = Date()
        let keys = listing.fallbackKeys(fullIndex: nil)
        let small = await cache.image(listing.cardImages, sync: now, pixels: 128, online: true, fallbackKeys: keys)
        try expect(small?.width == 1, "WebP thumbnail loaded")
        let restarted = ModImageCache(root: folder, client: client)
        _ = await restarted.image(listing.cardImages, sync: now, pixels: 128, online: true, fallbackKeys: keys)
        try expect(await client.requested.map(\.absoluteString) == [absolute], "no original or duplicate on launch")
        let full = await restarted.image(listing.detailImages, sync: now, pixels: 128, online: true,
                                         fallbackKeys: listing.fallbackKeys(fullIndex: 0))
        try expect(full?.width == 32, "details load full cover")
        _ = await restarted.image(listing.viewerImages(at: 0), sync: now, pixels: 128, online: true, fallbackKeys: [])
        try expect(await client.requested.count == 2, "one shared cover and no gallery prefetch")
        _ = await restarted.image(listing.viewerImages(at: 1), sync: now, pixels: 128, online: true, fallbackKeys: [])
        listing.thumbnailVersion = "thumb-2"
        let fresh = await restarted.image(listing.cardImages, sync: now, pixels: 128, online: true, fallbackKeys: keys)
        try expect(fresh?.width == 32 && listing.galleryImages == restored.galleryImages, "same URL thumbnail update")
        _ = await restarted.image(listing.detailImages, sync: now, pixels: 128, online: true, fallbackKeys: [])
        try expect(await client.requested.map(\.lastPathComponent) == ["thumb.webp","cover.webp","view.webp","thumb.webp"],
                   "unchanged full and gallery assets not reloaded")
        let missing = await restarted.image([], sync: now, pixels: 128, online: false, fallbackKeys: keys)
        try expect(missing?.width == 32, "cache when directory temporarily lacks a URL")
        listing.thumbnailURL = "images/changed/missing.webp"
        listing.platformPreview = .init(thumbnail: "https://images.gamebanana.com/img/ss/mods/t.jpg",
                                       originals: ["https://images.gamebanana.com/img/ss/mods/x.jpg"])
        let response = await restarted.load(listing.cardImages, sync: now, pixels: 128, online: true,
                                            fallbackKeys: listing.fallbackKeys(fullIndex: nil))
        try expect(response?.image.width == 1 && response?.origin?.platform == true &&
                   listing.galleryIndex(for: response?.origin) == 2, "provider before stale cache, correct gallery position")
        listing.usePlatformImages = false
        let fallback = await restarted.image(listing.cardImages, sync: now, pixels: 128, online: false,
                                              fallbackKeys: listing.fallbackKeys(fullIndex: nil))
        try expect(fallback?.width == 32, "permission veto cannot reuse the platform fallback")
        print("PASS Raw relative URLs, WebP, 3 lazy image sizes, selective refresh, fallback priority, receipt isolation")
    }
}

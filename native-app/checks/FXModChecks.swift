import Foundation
import Darwin
#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif

/// Takes two independently built DEV HUD binaries. No keys, Guest or App launch.
@main enum FXModChecks {
    private struct Releases: NativeUpdateTransport {
        let tags: [String]
        func data(from url: URL, limit: Int) async throws -> Data {
            guard url == NativeReleaseService.api else { throw ModFailure(.unsafe) }
            return try JSONSerialization.data(withJSONObject:tags.map { tag -> [String:Any] in
                ["tag_name":tag,"draft":false,"prerelease":false,"assets":[],
                 "html_url":FXModRelease.repository + "/releases/tag/" + tag]
            })
        }
        func download(from url: URL, limit: Int64) async throws -> URL { throw ModFailure(.unsafe) }
    }

    static func mustFail(_ label: String, _ f: () throws -> Void) {
        do { try f(); fatalError("accepted " + label) } catch {}
    }
    static func check(_ value: Bool, _ label: String) {
        precondition(value, label)
    }
    static func main() async throws {
        guard CommandLine.arguments.count == 3 else { throw ModFailure(.missing) }
        let scratch = try ModScratch()
        defer { withExtendedLifetime(scratch) {} }
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let binary = folder.appending(path: "fx.performance.hud-1.3.0-dev.1.bin")
        let next = URL(fileURLWithPath: CommandLine.arguments[2])
        let data = try Data(contentsOf: folder.appending(path: "mod-release.json"))
        let initial = try FXModRelease.decode(data)
        let native = NativeReleaseService(transport:Releases(tags:[initial.tag,"mod-session-clock-v423.0.0"]))
        for lane in ["stable","preview"] {
            guard case .noReleases = try await native.check(version:"1.8.1",build:1,channel:lane,osVersion:"15.0",architecture:"arm64")
                else { throw ModFailure(.version) }
        }
        print("PASS launcher ignores stable and dev MOD releases")
        let unsigned = FXModRelease.Envelope(payload: data, signature: Data(repeating: 0, count: 64))
        mustFail("forged release") { _ = try unsigned.open() }
        let directory = try Data(contentsOf: URL(fileURLWithPath: "../catalog/mods-v1.json"))
        var json = try JSONSerialization.jsonObject(with: directory) as! [String:Any]
        json["fxReleases"] = [try JSONSerialization.jsonObject(with: JSONEncoder().encode(unsigned)), ["id":"ping","official":true]]
        let augmented = try JSONSerialization.data(withJSONObject: json)
        let bundled = try ModCatalog.load(from: URL(fileURLWithPath: "Resources/mod-catalog.json"))
        let existing = try ModDirectory.parse(directory, catalog: bundled)
        let feed = try ModFeedBatch.curated(augmented, bundled)
        check(try ModDirectory.parse(augmented, catalog: bundled).items.count == existing.items.count, "legacy")
        check(feed.releases?.published.isEmpty == true, "forged records ignored")
        check(!bundled.items.contains(where: \.official) && initial.entry(nil,build:"27243501").official, "identity")
        check(initial.compatible(build:"27243501",fx:"1.15.1",launcher:"1.8.2",lane:"dev"), "dev")
        for (build,fx,version,lane) in [("0","1.15.1","1.8.2","dev"),("27243501","1.16.0","1.8.2","dev"),
                  ("27243501","1.15.1","1.8.1","dev"),("27243501","1.15.1","1.8.2","stable")] {
            check(!initial.compatible(build:build,fx:fx,launcher:version,lane:lane), "incompatible")
        }
        for (key,value) in [("id","ping"),("tag","v1.8.2"),("kind","lua"),("channel","stable"),
                            ("releaseURL","https://github.com/other/fork"),("downloadURL","file:///tmp/foreign")] {
            var obj = try JSONSerialization.jsonObject(with:data) as! [String:Any]
            obj[key] = value
            mustFail(key) { _ = try FXModRelease.decode(JSONSerialization.data(withJSONObject:obj)) }
        }
        print("PASS schema-1 parser, identity, unsigned records, channel, version, target, tag and URL isolation")
        let inventory = ModInventory(token:"fixture-inventory", build:"27243501", target:"dev", fxVersion:"1.15.1", free:1<<30,
                                     items:[], pending:false, external:false, canUndoOrder:false, canClean:false, canResetOrder:nil)
        let (_, choices) = FXReleaseIndex.resolve(base:bundled, published:[initial], inventory:inventory,
                                                     fx:"1.15.1", launcher:"1.8.2", channel:"dev")
        check(Set(choices.keys) == [FXModRelease.host], "only the native host is eligible")
        for id in ["session","supplies","hudkit","reminder"] {
            check(bundled[id]?.needsAttribution == true && FXModRelease.slugs[id] == nil, "third-party identity")
        }
        func sample(_ v: String) throws -> FXModRelease {
            let bytes = try Data(contentsOf: next)
            let template = String(decoding:data,as:UTF8.self).replacingOccurrences(of:initial.version,with:v)
            var obj = try JSONSerialization.jsonObject(with: Data(template.utf8)) as! [String:Any]
            obj["sha256"] = CoreHash.sha256(bytes)
            obj["bytes"] = bytes.count
            return try FXModRelease.decode(JSONSerialization.data(withJSONObject:obj))
        }
        let update = try sample("1.3.0-dev.2")
        let broken = try sample("1.3.0-dev.3")
        let temp = URL(fileURLWithPath: "/private/tmp").appending(path: UUID().uuidString)
        guard mkdir(temp.path, 0o700) == 0 else { throw ModFailure(.unsafe) }
        defer { try? FileManager.default.removeItem(at: temp) }
        let store = FXHUDStore(root:temp.appending(path:"HUD"),embedded:[
            .init(manifest:initial,local:binary),.init(manifest:update,local:next),.init(manifest:broken,local:next)])
        let cache = ModArchiveCache(root:scratch.directory.appending(path:"cache"))
        try cache.store(next,for:update.transfer)
        guard let hit = cache.hit(update.transfer) else { throw ModFailure(.damaged) }
        check(hit.pathExtension == "bin", "native cache must not be an archive")
        let history = ModHistory(file:temp.appending(path:"history.json"))
        let service = ModGuestService(history:history,downloads:cache)
        let cached = try await service.downloadHUD(.init(manifest:update,local:nil),progress:{_ in})
        await history.finishHUD(cached.event,result:.succeeded)
        let ledger = await history.current()
        check(ledger.events.first?.download == .cached && ledger.events.first?.installation == .succeeded &&
              ledger.totals[initial.id] == nil, "cache receipt")
        let link = temp.appending(path:"link")
        try FileManager.default.createSymbolicLink(at:link,withDestinationURL:temp)
        mustFail("parent link") { _ = try FXHUDStore(root:link,embedded:[]).state() }
        var prior = try store.state()
        func change(_ mutation: FXHUDStore.Mutation) throws {
            prior = try store.apply(mutation,expected:prior,build:"27243501",fx:"1.15.1",launcher:"1.8.2",lane:"dev")
        }
        try change(.install(initial.version,binary))
        check(prior.current == initial.version && !prior.enabled, "not forced")
        var config = FXHUDCard()
        config.options.mode = "detailed"
        config.options.opacity = 0.38
        try store.set(config)
        let cardReader = Process(), response = Pipe()
        cardReader.executableURL = try store.verify(store.embedded[0])
        cardReader.arguments = ["card"]
        cardReader.standardOutput = response
        try cardReader.run()
        cardReader.waitUntilExit()
        let echoed = try JSONDecoder().decode(FXHUDCard.self, from: response.fileHandleForReading.readDataToEndOfFile())
        check(cardReader.terminationStatus == 0 && echoed == config, "native reads Launcher card")
        try change(.enabled(true))
        let fd = open(store.root.appending(path:"Settings/running").path,O_RDONLY)
        precondition(fd >= 0 && flock(fd,LOCK_EX|LOCK_NB) == 0)
        mustFail("active host") { try change(.install(update.version,hit)) }
        close(fd)
        mustFail("digest") { try change(.install(update.version,binary)) }
        mustFail("self check") { try change(.install(broken.version,hit)) }
        check(try store.state() == prior && prior.current == initial.version, "restore state")
        check(try store.options() == config, "preserve config on failure")
        try change(.install(update.version,hit))
        check(prior.current == update.version && prior.enabled, "enable retained")
        check(try store.options() == config, "config")
        mustFail("silent downgrade") { try change(.install(initial.version,binary)) }
        try change(.rollback(initial.version))
        check(try store.options() == config && prior.current == initial.version, "rollback")
        try change(.enabled(false))
        let unknown = store.root.appending(path:"note")
        try Data([0]).write(to:unknown)
        try change(.remove)
        check(try store.state() == .init() && FileManager.default.fileExists(atPath:unknown.path), "scoped uninstall")
        check(try store.options() == config, "uninstall config")
        check(try cache.measure() == update.bytes && cache.measure(clear:true) == 0 && cache.hit(update.transfer) == nil, "owned cache")
        print("PASS native cache accounting, receipt, link protection")
        print("PASS two real Mach-O packages, offline cache, install-disabled, enable, busy lock, bad bytes, failed self-test, update, configuration, downgrade refusal, rollback, disable, scoped removal")
    }
}

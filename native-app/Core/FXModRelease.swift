import CryptoKit
import Foundation

/// Only these products have a local installation contract. The discovery feed
/// cannot add a kind, path, key, privilege or command.
struct FXModRelease: Decodable, Sendable {
    static let host = "fx.performance.hud"
    static let repository = "https://github.com/LSJOP/helldivers2-fx-launcher"
    // Installation authority and authorship require an explicit local registration.
    static let slugs = [host: "performance-hud"]
    struct Envelope: Codable, Sendable, Equatable {
        let payload, signature: Data
        func open() throws -> FXModRelease {
            guard let encoded = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
                  let bytes = Data(base64Encoded: encoded), signature.count == 64,
                  let key = try? Curve25519.Signing.PublicKey(rawRepresentation: bytes),
                  key.isValidSignature(signature, for: payload) else { throw ModFailure(.unsafe) }
            return try FXModRelease.decode(payload)
        }
    }
    let schema, api, bytes: Int
    let id, name, author, version, channel, tag, kind, sha256, minLauncher, fxMin, fxMax, sourceCommit: String
    let releaseURL, downloadURL: URL
    let publishedAt: Date
    let builds: [String]
    let requires: [String: String]
    let files: [ModFile]
    let compatibility: ModCompatibility
    let changelog: ModListing.Summary
    var native: Bool { id == Self.host }
    var transfer: ModTransfer {
        .init(id: id, name: name, version: version, source: .github, url: downloadURL, bytes: bytes, digest: sha256)
    }

    static func decode(_ data: Data) throws -> Self {
        let parser = JSONDecoder()
        parser.dateDecodingStrategy = .iso8601
        guard data.count <= 16384, let m = try? parser.decode(Self.self, from: data), m.schema == 1, m.api == 1,
              let slug = slugs[m.id], m.author == "FX Launcher", m.tag == "mod-\(slug)-v\(m.version)",
              m.kind == (m.native ? "nativeHUD" : m.id == "hudkit" ? "luaSupport" : "lua"),
              m.sourceCommit.wholeMatch(of: #/[0-9a-f]{40}/#) != nil,
              (1...4).contains(m.builds.count), m.builds.allSatisfy({ $0.wholeMatch(of: #/[1-9][0-9]{4,11}/#) != nil }),
              m.version.wholeMatch(of: #/[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}(-(dev|beta)\.[1-9][0-9]{0,5})?/#) != nil,
              m.channel == (m.version.contains("-dev.") ? "dev" : m.version.contains("-beta.") ? "beta" : "stable"),
              [m.minLauncher, m.fxMin, m.fxMax].allSatisfy({ $0.wholeMatch(of: #/[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}/#) != nil }),
              !ModVersion.newer(m.fxMin, than: m.fxMax), (1...32_000_000).contains(m.bytes),
              ModDirectory.validSHA(m.sha256), m.releaseURL.absoluteString == repository + "/releases/tag/" + m.tag,
              m.downloadURL.absoluteString == repository + "/releases/download/\(m.tag)/\(m.id)-\(m.version)." + (m.native ? "bin" : "zip"),
              !m.name.isEmpty, m.name.utf8.count <= 120, !m.name.contains(where: \.isNewline),
              m.native ? (m.requires.isEmpty && m.files.isEmpty) : (1...3).contains(m.files.count)
        else { throw ModFailure(.catalog) }
        return m
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
    static var channel: String {
        #if DEBUG
        return "dev"
        #else
        let beta = Bundle.main.object(forInfoDictionaryKey: "HD2UpdateChannel") as? String == "beta"
        return beta || appVersion.contains("-beta.") ? "beta" : "stable"
        #endif
    }
    func compatible(build: String?, fx: String?, launcher: String = Self.appVersion, lane: String = Self.channel) -> Bool {
        guard let build, let fx, builds.contains(build), fx.wholeMatch(of: #/[0-9]+\.[0-9]+\.[0-9]+/#) != nil,
              channel == lane || channel == "stable", compatibility == .targeted || compatibility == .tested,
              channel != "stable" || compatibility == .tested,
              !ModVersion.newer(minLauncher, than: launcher), !ModVersion.newer(fxMin, than: fx),
              !ModVersion.newer(fx, than: fxMax) else { return false }
        return true
    }

    // Project Lua releases can replace the bytes of an existing approved plugin
    // only. Do not infer new companion files or a new dependency type from JSON.
    func matches(_ pin: ModCatalog.Entry) -> Bool {
        guard !native, pin.id == id, pin.official, pin.files.count == files.count,
              Set(pin.requires.keys) == Set(requires.keys) else { return false }
        return zip(pin.files, files).allSatisfy { original, f in
            original.key == f.key && original.source == f.source && ModDirectory.validSHA(f.sha) &&
                (0...5_000_000).contains(f.bytes)
        }
    }

    func listing(for pin: ModCatalog.Entry?, build: String) -> ModListing {
        ModListing(id: id, platform: .github, name: pin?.name ?? name,
            summary: .init(en: "", zhCN: ""), author: author, authorURL: nil, cover: "gauge.with.dots.needle.67percent",
            category: pin?.category ?? "hud", recommended: true, version: version, fileSize: bytes,
            originalURL: releaseURL, downloadURL: downloadURL, dependencies: requires, gameBuild: build,
            compatibility: .targeted, sha256: sha256, publishedAt: publishedAt, updatedAt: publishedAt,
            changelog: changelog, functionalCategory: "hud")
    }

    func entry(_ pin: ModCatalog.Entry?, build: String) -> ModCatalog.Entry {
        .init(id: id, name: pin?.name ?? name, version: version, author: pin?.author ?? author,
              category: pin?.category ?? "hud", role: native ? "nativeHUD" : id == "hudkit" ? "signedSupport" : "online",
              summary: pin?.summary ?? "ui.mod.hostSummary", usage: pin?.usage ?? "", license: "project",
              source: releaseURL, build: nil, targetBuild: build, packageSHA: sha256, localizedSHA: nil,
              download: downloadURL, downloadBytes: bytes, archiveBytes: bytes, listedBytes: nil, excluded: nil,
              files: files, requires: requires, recommends: pin?.recommends, conflicts: pin?.conflicts ?? [])
    }
}

extension ModCatalog.Entry {
    var official: Bool {
        // Both roles and the project license originate exclusively in the shipped
        // catalog or an authenticated registration. External references never qualify.
        FXModRelease.slugs[id] != nil && license == "project" && role == "nativeHUD" &&
          (source.absoluteString == FXModRelease.repository || source.absoluteString.hasPrefix(FXModRelease.repository + "/"))
    }
    var hostHUD: Bool { role == "nativeHUD" && id == FXModRelease.host && official }
}

struct FXReleaseIndex: Sendable {
    var verified = [FXModRelease.Envelope]()
    var published = [FXModRelease]()
    init(_ data: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              let records = object["fxReleases"] as? [Any], records.count <= 128 else { return }
        for raw in records {
            guard JSONSerialization.isValidJSONObject(raw),
                  let d = try? JSONSerialization.data(withJSONObject: raw),
                  let e = try? JSONDecoder().decode(FXModRelease.Envelope.self, from: d),
                  let m = try? e.open() else { continue }
            verified.append(e)
            published.append(m)
        }
    }

    /// Persist authenticated past pins separately from the disposable network cache.
    /// They can recognize an installed version, never initiate a new download.
    static var journal: URL { ModLocalStore.file("official-receipts-v1.json") }
    static func receipts() throws -> [FXModRelease.Envelope] {
        if !FileManager.default.fileExists(atPath: journal.path) { return [] }
        return try ModLocalStore.read(journal, limit: 8 << 20, as: [FXModRelease.Envelope].self)
    }
    static func retain(_ additions: [FXModRelease.Envelope]) throws {
        guard !additions.isEmpty else { return }
        let old = try receipts()
        var rows = old
        for e in additions where !rows.contains(e) {
            _ = try e.open()
            rows.append(e)
        }
        guard rows.count <= 320 else { throw ModFailure(.large) }
        if rows.count != old.count { try ModLocalStore.save(rows, to: journal) }
    }

    /// Apply a verified pin only at the Guest transaction boundary. Old pins
    /// can restore a matching receipt, never authorize an upload on their own.
    static func guestCatalog(_ data: Data, packages: [ModPackage], build: String?, fx: String?) throws -> Data {
        let history = try receipts().compactMap { try? $0.open() }.filter { !$0.native }
        guard !history.isEmpty else { return data }
        let local = try JSONDecoder().decode(ModCatalog.self, from: data)
        guard var document = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var entries = document["items"] as? [[String:Any]] else { throw ModFailure(.catalog) }
        for i in entries.indices {
            let pin = local.items[i]
            guard pin.official else { continue }
            var earlier = entries[i]["previousPins"] as? [[String:Any]] ?? []
            var current = [String:Any]()
            for m in history where m.matches(pin) && m.version != pin.version {
                for target in m.builds {
                    let fileData = try JSONEncoder().encode(m.files)
                    let spec: [String:Any] = ["version":m.version, "files":try JSONSerialization.jsonObject(with: fileData),
                                             "targetBuild":target, "requires":m.requires]
                    earlier.append(spec)
                    if target == build, m.compatible(build: build, fx: fx),
                       packages.contains(where: { $0.id == pin.id && $0.version == m.version && $0.files == m.files }) {
                        current = spec
                    }
                }
            }
            if !current.isEmpty {
                earlier.append(entries[i].filter { ["version","files","targetBuild","requires"].contains($0.key) })
                entries[i].merge(current) { _, next in next }
            }
            entries[i]["previousPins"] = earlier
        }
        document["items"] = entries
        return try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys])
    }
}

extension FXReleaseIndex {
    /// Only replace explicitly approved pins. Require an exact version for every
    /// edge, including disabled dependents of a proposed component update.
    static func resolve(base: ModCatalog, published: [FXModRelease], inventory: ModInventory?,
                        fx: String?, launcher: String = FXModRelease.appVersion, channel: String = FXModRelease.channel)
        -> (ModCatalog, [String: FXModRelease]) {
        let allowed = published.filter { $0.compatible(build: inventory?.build, fx: fx, launcher: launcher, lane: channel) }
        let build = inventory?.build ?? ""
        var pins = base.items, selected = [String: FXModRelease]()
        for id in FXModRelease.slugs.keys.sorted() {
            let options = allowed.filter { $0.id == id }.sorted { ModVersion.newer($0.version, than: $1.version) }
            for value in options {
                guard !options.contains(where: { $0.version == value.version && $0.sha256 != value.sha256 }) else { continue }
                if value.native {
                    selected[id] = value
                    break
                }
                guard let idx = pins.firstIndex(where: { $0.id == id }), value.matches(pins[idx]),
                      ModVersion.newer(value.version, than: pins[idx].version),
                      value.requires.allSatisfy({ dep,version in
                          pins.contains { $0.id == dep && $0.version == version && $0.component } &&
                              (inventory?[dep].map { $0.version == version } ?? true)
                      }) else { continue }
                if pins[idx].component {
                    // An update of a shared component is never implicit.
                    guard inventory?[id]?.requiredBy.isEmpty != false,
                          inventory?.items.contains(where: { item in
                              (item.requires ?? base[item.id]?.requires ?? [:])[id].map { $0 != value.version } == true
                          }) != true else { continue }
                }
                selected[id] = value
                pins[idx] = value.entry(pins[idx], build: build)
                break
            }
        }
        return (ModCatalog(schema: base.schema, items: pins, assetTypes: base.assetTypes), selected)
    }
}

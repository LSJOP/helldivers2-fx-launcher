import Foundation

enum ModVersion {
    static func newer(_ proposed: String, than installed: String) -> Bool {
        func split(_ string: String) -> ([Int], String)? {
            var value = string.lowercased()
            if value.hasPrefix("v") { value.removeFirst() }
            guard let head = value.split(separator: "+").first else { return nil }
            let halves = head.split(separator: "-", maxSplits: 1)
            guard let main = halves.first else { return nil }
            let numbers = main.split(separator: ".", omittingEmptySubsequences: false)
            let components = numbers.compactMap { Int($0) }
            guard components.count == numbers.count, !components.isEmpty else { return nil }
            return (components, halves.count == 2 ? String(halves[1]) : "")
        }
        guard let (a, left) = split(proposed), let (b, right) = split(installed) else { return false }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        if left.isEmpty || right.isEmpty { return left.isEmpty && !right.isEmpty }
        return left.compare(right, options: .numeric) == .orderedDescending
    }
}

enum ModSort: String, CaseIterable, Sendable {
    case standard, downloads, popularity, published, updated, name, size, installed, enabled, priority
    static let online: [Self] = [.standard, .downloads, .popularity, .published, .updated, .name, .size]
    static let library: [Self] = [.standard, .name, .installed, .updated, .size, .enabled, .priority]

    func sort(_ items: [ModInventory.Item]) -> [ModInventory.Item] {
        items.sorted { a, b in
            switch self {
            case .name: return a.name.localizedStandardCompare(b.name) == .orderedAscending
            case .installed: return (a.installedAt ?? 0) > (b.installedAt ?? 0)
            case .updated: return (a.updatedAt ?? 0) > (b.updatedAt ?? 0)
            case .size: return a.size > b.size
            case .enabled: return a.enabled && !b.enabled
            case .priority: return (a.managed ? a.order : Int.max) < (b.managed ? b.order : Int.max)
            default: return false
            }
        }
    }

    func sort(_ offers: [ModOffer]) -> [ModOffer] {
        offers.sorted { a, b in
            switch self {
            case .downloads: return (a.downloads ?? -1) > (b.downloads ?? -1)
            // Interleave equal positions on official charts. Never add the
            // underlying likes, views or download counts across platforms.
            case .popularity: return (a.rank ?? .max) < (b.rank ?? .max)
            case .published: return (a.publishedAt ?? .distantPast) > (b.publishedAt ?? .distantPast)
            case .updated: return (a.updatedAt ?? .distantPast) > (b.updatedAt ?? .distantPast)
            case .name: return a.entry.name.localizedStandardCompare(b.entry.name) == .orderedAscending
            case .size: return (a.size ?? -1) > (b.size ?? -1)
            default: return false
            }
        }
    }
}

extension ModCatalog.Entry {
    var platform: ModPlatform {
        if needsAttribution { return .local }
        if bundled { return .launcher }
        switch source.host {
        case "www.nexusmods.com": return .nexus
        case "github.com": return .github
        case "gamebanana.com": return .gamebanana
        default: return .local
        }
    }
    var installID: String {
        files.isEmpty && !hostHUD ? "asset-" + CoreHash.sha256(Data(("reference|" + id).utf8)) : id
    }
}

struct ModOffer: Identifiable, Sendable {
    let entry: ModCatalog.Entry
    var listing: ModListing?
    var downloads, rank: Int?
    var size: Int?
    var publishedAt, updatedAt: Date?
    var newerVersion: String?
    var release: FXModRelease?
    var advisory: ModListing?
    var latest: String { newerVersion ?? entry.version }
    var releaseNotes: ModListing.Summary? { release?.changelog ?? advisory?.changelog ?? listing?.changelog }
    var id: String { entry.id }
    var platform: ModPlatform { listing?.platform ?? entry.platform }
    var recommended: Bool { listing?.recommended ?? (entry.hostHUD || entry.bundled || entry.role == "plugin") }

    func compatibility(_ build: String?) -> ModCompatibility {
        if let listing { return listing.compatibility.forBuild(build, intended: listing.gameBuild) }
        let level: ModCompatibility = entry.build != nil ? .tested : entry.targetBuild != nil ? .targeted : .unknown
        return level.forBuild(build, intended: entry.gameBuild)
    }

    func canDownload(_ catalog: ModCatalog, build: String?) -> Bool {
        newerVersion == nil && listing?.canDownload(catalog: catalog, build: build) == true
    }

    private mutating func attach(_ metric: ModMetric, providerOnly: Bool) {
        guard metric.platform == platform else { return }
        if let rank = metric.hotRank { self.rank = rank }
        if let count = metric.downloads { downloads = count }
        if providerOnly {
            if metric.version == nil || metric.version == entry.version { size = metric.fileSize ?? size }
            return
        }
        if let v = metric.version, !v.isEmpty, !entry.version.isEmpty, v != entry.version {
            if ModVersion.newer(v, than: latest) { newerVersion = v }
            return
        }
        if let asset = metric.assetURL, let url = listing?.downloadURL, asset != url {
            // A file was replaced without changing the displayed version.
            newerVersion = metric.version ?? entry.version
            return
        }
        publishedAt = metric.publishedAt ?? publishedAt
        updatedAt = metric.updatedAt ?? updatedAt
        size = size ?? metric.fileSize
    }

    // A compiled identity is enough for discovery, never for installation.
    // Only the signed release resolver can supply a transfer or an executable.
    static let pendingHUD = Self(entry: .init(id: FXModRelease.host, name: "FX Performance HUD",
        version: "", author: "FX Launcher", category: "hud", role: "nativeHUD",
        summary: "ui.mod.hostSummary", usage: "", license: "project",
        source: URL(string: FXModRelease.repository + "/tree/main/native-app/Mods/performance-hud")!,
        build: nil, targetBuild: nil, packageSHA: nil, localizedSHA: nil, download: nil,
        downloadBytes: nil, archiveBytes: nil, listedBytes: nil, excluded: nil,
        files: [], requires: [:], recommends: nil, conflicts: []))

    static func shelf(catalog: ModCatalog, snapshot: ModFeedSnapshot) -> [Self] {
        [pendingHUD] + collect(catalog: catalog, snapshot: snapshot).filter { $0.id != FXModRelease.host }
    }

    static func collect(catalog: ModCatalog, snapshot: ModFeedSnapshot) -> [Self] {
        var offers: [Self] = [], ids = Set<String>(), sources = Set<URL>(), hashes = Set<String>()
        let providerRows = snapshot.batches.filter { $0.catalogBuild == nil }.flatMap(\.items)
        let banana = Dictionary(grouping: providerRows.filter { $0.platform == .gamebanana }, by: \.originalURL)
        func append(_ entry: ModCatalog.Entry, _ listing: ModListing?, fromAPI: Bool = false) {
            let digest = listing?.sha256 ?? entry.packageSHA
            let uniqueSource = !entry.needsAttribution && !entry.bundled && !entry.component &&
                (entry.source.pathComponents.count > 3 || entry.platform == .gamebanana)
            guard !ids.contains(entry.id), !uniqueSource || !sources.contains(entry.source),
                  entry.component || digest.map({ !hashes.contains($0) }) != false else { return }
            ids.insert(entry.id)
            if uniqueSource { sources.insert(entry.source) }
            if let digest { hashes.insert(digest) }
            let key = listing?.platform == .gamebanana ? "gb-" + entry.source.lastPathComponent : entry.id
            var metrics = snapshot.batches.compactMap { $0.metrics[key] }
            var details = listing
            if let listing, listing.platform == .gamebanana, let rows = banana[entry.source] {
                details = GameBananaMods.enrich(listing, rows: rows, metrics: metrics, providerOnly: fromAPI)
            }
            if let listing, listing.platform == .github, entry.files.isEmpty {
                let (resolved, metric) = GitHubMods.enrich(listing, batches: snapshot.batches)
                details = resolved
                if let metric { metrics.append(metric) }
            }
            let reference = fromAPI ? (details?.reference ?? entry) : entry
            var offer = Self(entry: reference, listing: details, size: details?.fileSize ?? entry.downloadBytes ?? entry.displaySize,
                             publishedAt: listing?.publishedAt, updatedAt: listing?.updatedAt)
            for metric in metrics { offer.attach(metric, providerOnly: fromAPI) }
            for batch in snapshot.batches {
                if !entry.official, let update = batch.advisories[entry.id], ModVersion.newer(update.version, than: offer.latest) {
                    offer.advisory = update
                    offer.newerVersion = update.version
                }
            }
            offers.append(offer)
        }
        // Signed entries define all component pins. Directory order controls
        // recommendations. Neither feed membership nor sorting edits inventory.
        for batch in snapshot.batches where batch.catalogBuild != nil {
            for item in batch.items {
                if item.id == FXModRelease.host || catalog[item.id]?.needsAttribution == true { continue }
                if let pin = catalog[item.id], pin.role != "reference" { append(pin, item) }
                else { append(item.reference, item) }
            }
        }
        for entry in catalog.items where entry.role != "online" { append(entry, nil) }
        for item in providerRows where FXModRelease.slugs[item.id] == nil { append(item.reference, item, fromAPI: true) }
        return offers
    }
}

private extension ModListing {
    var reference: ModCatalog.Entry {
        .init(id: id, name: name, version: version, author: author, category: category, role: "reference",
              summary: "", usage: "", license: "external", source: originalURL,
              build: compatibility == .tested ? gameBuild : nil, targetBuild: compatibility == .targeted ? gameBuild : nil,
              packageSHA: nil, localizedSHA: nil, download: nil, downloadBytes: nil, archiveBytes: nil,
              listedBytes: fileSize, excluded: nil, files: [], requires: dependencies, recommends: nil, conflicts: [])
    }
}

struct ModUpdate: Identifiable, Sendable {
    let offer: ModOffer
    let installed: ModInventory.Item
    let canStage: Bool
    let ignored: Bool
    var id: String { installed.id }

    static func available(in inventory: ModInventory, offers: [ModOffer], catalog: ModCatalog,
                          ignored: [String: String], incompatible: Set<String>) -> [Self] {
        offers.compactMap { offer in
            let entry = offer.entry
            guard !entry.needsAttribution, let local = inventory[entry.installID], local.managed,
                  ModVersion.newer(offer.latest, than: local.version) else { return nil }
            let dependencies = catalog.dependencies(of: [entry.id], declared: Array(entry.requires.keys))
            let healthy = dependencies.allSatisfy { id in
                guard let spec = catalog[id], spec.component else { return false }
                if let installed = inventory[id] {
                    return installed.version == spec.version && !installed.changed &&
                        !installed.stale && installed.filesOK != false
                }
                return true
            }
            let permitted = offer.newerVersion == nil && !local.changed &&
                (!entry.component || (local.requiredBy.isEmpty && !inventory.items.contains {
                    ($0.requires ?? catalog[$0.id]?.requires ?? [:])[entry.id].map { $0 != entry.version } == true
                })) &&
                (entry.gameBuild == inventory.build || (entry.gameBuild == nil && entry.files.isEmpty)) &&
                offer.listing?.discontinued != true &&
                offer.listing?.unavailable != true && !incompatible.contains(local.id) &&
                incompatible.isDisjoint(with: dependencies) && healthy &&
                offer.compatibility(inventory.build) != .incompatible &&
                (entry.bundled || entry.component || offer.canDownload(catalog, build: inventory.build))
            return Self(offer: offer, installed: local, canStage: permitted, ignored: ignored[local.id] == offer.latest)
        }
    }
}

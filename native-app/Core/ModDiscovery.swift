import Foundation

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
        if bundled { return .launcher }
        switch source.host {
        case "www.nexusmods.com": return .nexus
        case "github.com": return .github
        case "gamebanana.com": return .gamebanana
        default: return .local
        }
    }
    var installID: String {
        files.isEmpty ? "asset-" + CoreHash.sha256(Data(("reference|" + id).utf8)) : id
    }
}

struct ModOffer: Identifiable, Sendable {
    let entry: ModCatalog.Entry
    let listing: ModListing?
    var downloads, rank: Int?
    var size: Int?
    var publishedAt, updatedAt: Date?
    var platformSummary: String?
    var newerVersion: String?
    var id: String { entry.id }
    var platform: ModPlatform { listing?.platform ?? entry.platform }
    var recommended: Bool { listing?.recommended ?? (entry.bundled || entry.role == "plugin") }

    func compatibility(_ build: String?) -> ModCompatibility {
        if let listing { return listing.compatibility.forBuild(build, intended: listing.gameBuild) }
        let level: ModCompatibility = entry.build != nil ? .tested : entry.targetBuild != nil ? .targeted : .unknown
        return level.forBuild(build, intended: entry.gameBuild)
    }

    func canDownload(_ catalog: ModCatalog, build: String?) -> Bool {
        newerVersion == nil && listing?.canDownload(catalog: catalog, build: build) == true
    }

    private mutating func attach(_ metric: ModMetric) {
        guard metric.platform == platform else { return }
        if let rank = metric.hotRank { self.rank = rank }
        if let count = metric.downloads { downloads = count }
        if let v = metric.version, !v.isEmpty, !entry.version.isEmpty, v != entry.version {
            if v.compare(entry.version, options: .numeric) == .orderedDescending { newerVersion = v }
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
        platformSummary = metric.summary ?? platformSummary
    }

    static func collect(catalog: ModCatalog, snapshot: ModFeedSnapshot) -> [Self] {
        var offers: [Self] = [], ids = Set<String>(), sources = Set<URL>(), hashes = Set<String>()
        func append(_ entry: ModCatalog.Entry, _ listing: ModListing?) {
            let digest = listing?.sha256 ?? entry.packageSHA
            let uniqueSource = !entry.bundled && !entry.component && entry.source.pathComponents.count > 3
            guard !ids.contains(entry.id), !uniqueSource || !sources.contains(entry.source),
                  entry.component || digest.map({ !hashes.contains($0) }) != false else { return }
            ids.insert(entry.id)
            if uniqueSource { sources.insert(entry.source) }
            if let digest { hashes.insert(digest) }
            var offer = Self(entry: entry, listing: listing, size: listing?.fileSize ?? entry.downloadBytes ?? entry.displaySize,
                             publishedAt: listing?.publishedAt, updatedAt: listing?.updatedAt)
            let key = offer.platform == .gamebanana ? "gb-" + entry.source.lastPathComponent : entry.id
            for batch in snapshot.batches {
                if let metric = batch.metrics[key] { offer.attach(metric) }
            }
            offers.append(offer)
        }
        // Signed entries define all component pins. Directory order controls
        // recommendations. Neither feed membership nor sorting edits inventory.
        for batch in snapshot.batches where batch.catalogBuild != nil {
            for item in batch.items {
                if let pin = catalog[item.id], pin.role != "reference" { append(pin, item) }
                else { append(item.reference, item) }
            }
        }
        for entry in catalog.items where entry.role != "online" { append(entry, nil) }
        for batch in snapshot.batches where batch.catalogBuild == nil {
            for item in batch.items { append(item.reference, item) }
        }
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

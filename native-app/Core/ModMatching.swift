import Foundation

extension ModListing {
    // A GitHub release tag can change between versions. A repository or a
    // platform submission cannot change under an existing download receipt.
    var sourceIdentity: String {
        let path = platform == .github ? originalURL.pathComponents.prefix(3).joined(separator: "/") : originalURL.path
        return CoreHash.sha256(Data((platform.rawValue + "|" + path).utf8))
    }
}

/// No files, names or hashes leave the Mac. A match can annotate data
/// patches, never grant a component pin, approval token or test result.
struct ModLocalIdentity: Sendable {
    var guid: UUID?
    var platform: ModPlatform?
    var submission: String?
    var declaredVersion: String?
    var hasManifestName = false

    init(_ manifest: ModImporter.Manifest) {
        guid = manifest.Guid.flatMap(UUID.init(uuidString:))
        hasManifestName = manifest.Name?.isEmpty == false
        if let version = manifest.ModVersion, !version.isEmpty { declaredVersion = version }
        if case .string(let label) = manifest.Platform {
            platform = ModPlatform(rawValue: label.lowercased())
        }
        switch manifest.ModID {
        case .string(let id) where id.wholeMatch(of: #/[1-9][0-9]{0,11}/#) != nil: submission = id
        case .number(let value) where (1...999_999_999_999).contains(value) && value.rounded() == value:
            submission = String(Int(value))
        default: break
        }
    }
}

struct ModMatch: Sendable {
    enum Reason: Int, Sendable { case archive, platform, contents, manifest, candidate, confirmed }
    let id: String
    let reason: Reason
    let version: String?
    var requirements: [String: String]?
    var gameBuild: String?
}

struct ModMatcher {
    let offers: [ModOffer]
    let receipts: [ModHistory.Event]

    init(_ offers: [ModOffer], history: ModHistory.Snapshot) {
        self.offers = offers.filter { $0.entry.files.isEmpty && !$0.entry.component && $0.listing != nil &&
            !["data", "framework"].contains($0.entry.category) }
        receipts = history.events.filter { $0.download == .verified || $0.download == .cached }
    }

    private func match(_ choice: ModBatch.Choice, offer: ModOffer) -> ModMatch? {
        guard let listing = offer.listing else { return nil }
        let package = choice.package
        let identity = choice.payload.localIdentity
        let localVersion = identity?.declaredVersion
        func found(_ reason: ModMatch.Reason, version: String? = nil) -> ModMatch {
            .init(id: listing.id, reason: reason, version: version ?? localVersion)
        }
        let archive = choice.archiveSHA256
        let matchesArchive = archive != nil && archive == listing.sha256
        let prior = receipts.first { event in
            event.modID == listing.id && event.source == listing.platform && event.packages == [listing.key] &&
                (event.sourceIdentity == nil || event.sourceIdentity == listing.sourceIdentity) &&
                event.contentSHA256 == choice.digest
        }
        let matchesFiles = listing.contentSHA256 == choice.digest ||
            listing.fileSHA256?.sorted() == package.files.map(\.sha).sorted()
        let inconsistent = listing.contentSHA256.map { $0 != choice.digest } == true ||
            listing.fileSHA256.map { $0.sorted() != package.files.map(\.sha).sorted() } == true
        if matchesArchive || matchesFiles {
            guard !inconsistent, localVersion == nil || listing.version.isEmpty || localVersion == listing.version
            else { return found(.candidate) }
            return found(matchesArchive ? .archive : .contents, version: listing.version.isEmpty ? nil : listing.version)
        }
        if let prior {
            guard localVersion == nil || prior.version.isEmpty || localVersion == prior.version else { return found(.candidate) }
            let exact = archive != nil && archive == prior.archiveSHA256
            var result = found(exact ? .archive : .contents, version: prior.version.isEmpty ? nil : prior.version)
            result.requirements = prior.requirements
            result.gameBuild = prior.gameBuild
            return result
        }
        let author = !package.author.isEmpty && package.author.caseInsensitiveCompare(listing.author) == .orderedSame
        let sameName = package.name.localizedCaseInsensitiveCompare(listing.name) == .orderedSame
        let platform = (listing.platform == .nexus || listing.platform == .gamebanana) &&
            identity?.platform == listing.platform && identity?.submission == listing.originalURL.lastPathComponent
        let guid = identity?.guid != nil && identity?.guid == listing.manifestGUID.flatMap(UUID.init(uuidString:))
        // A manifest is user input. Require corroboration, and never
        // substitute today's version for an older or unknown local file.
        if author && identity?.hasManifestName == true && sameName && !inconsistent {
            if platform { return found(.platform) }
            if guid { return found(.manifest) }
            if let keys = choice.payload.resources[package.id], !keys.isEmpty,
               keys == listing.declaredKeys, localVersion == listing.version { return found(.manifest) }
        }
        guard platform || guid || sameName ||
                (package.name.count >= 5 && listing.name.count >= 5 &&
                 (package.name.localizedCaseInsensitiveContains(listing.name) ||
                  listing.name.localizedCaseInsensitiveContains(package.name))) else { return nil }
        return found(.candidate)
    }

    func enrich(_ value: inout ModBatch, from start: Int) {
        for index in value.rows.indices where index >= start {
            for option in value.rows[index].choices.indices {
                var choice = value.rows[index].choices[option]
                guard choice.package.id.hasPrefix("asset-") else { continue }
                let matches = offers.compactMap { match(choice, offer: $0) }
                    .sorted { $0.reason.rawValue < $1.reason.rawValue }
                guard let top = matches.first else { continue }
                let strong = matches.filter { $0.reason != .candidate }
                if strong.count == 1, let offer = offers.first(where: { $0.id == top.id }),
                   let linked = try? choice.linked(to: offer, match: top) {
                    choice = linked
                } else {
                    choice.candidates = matches.prefix(8).map(\.id)
                }
                value.rows[index].choices[option] = choice
            }
        }
    }
}

extension ModBatch.Choice {
    func linked(to offer: ModOffer, match: ModMatch) throws -> Self {
        guard match.id == offer.id, let listing = offer.listing, offer.entry.files.isEmpty,
              listing.key == offer.entry.installID, !offer.entry.component, package.id.hasPrefix("asset-"),
              payload.packages.count == 1 else { throw ModFailure(.version) }
        var copy = self
        var local = package
        // The author may require additional pinned components. An explicit
        // version disagreement cannot be resolved by overwriting a dictionary.
        let required = package.requires ?? [:]
        let version = match.version ?? payload.localIdentity?.declaredVersion ?? ""
        let current = version == listing.version && (!version.isEmpty || match.reason == .archive || match.reason == .contents)
        let requirements = match.requirements ?? (current ? listing.dependencies : [:])
        guard required.allSatisfy({ requirements[$0.key] == nil || requirements[$0.key] == $0.value })
        else { throw ModFailure(.version, listing.name) }
        local.requires = required.merging(requirements) { existing, _ in existing }
        local.id = listing.key
        local.name = listing.name
        local.author = listing.author
        local.version = version
        if listing.category != "unknown" { local.category = listing.category }
        let keys = copy.payload.resources.removeValue(forKey: package.id)
        copy.payload.resources[local.id] = keys
        copy.payload.packages[0] = local
        copy.payload.targets[local.id] = match.gameBuild ?? (current ? listing.gameBuild : nil)
        copy.match = match
        copy.candidates = []
        return copy
    }
}

extension ModBatch {
    mutating func confirmMatch(_ id: UUID, offer: ModOffer) throws {
        guard let row = rows.firstIndex(where: { $0.id == id }), rows[row].canSelect,
              let index = rows[row].index, let choice = rows[row].choice, choice.candidates.contains(offer.id)
        else { throw ModFailure(.stale) }
        let match = ModMatch(id: offer.id, reason: .confirmed, version: nil)
        rows[row].choices[index] = try choice.linked(to: offer, match: match)
        rows[row].failure = nil
        rows[row].approvalToken = nil
    }
}

import Foundation

/// A portable wish list. It contains no paths, credentials, file contents,
/// profile title, FX target, command, download URL or installation authority.
/// The array order is the deployment order, never a browser sort.
struct ModShare: Codable, Sendable {
    struct Item: Codable, Sendable, Identifiable {
        let id: String
        let platform: ModPlatform
        let sourceID: String?
        let originalURL: URL?
        let version: String
        let enabled: Bool
        let dependencies: [String: String]
        let contentSHA256: String
    }
    let schema, game: Int
    let items: [Item]
    var order: [String] { items.map(\.id) }
    var enabled: [String] { items.filter(\.enabled).map(\.id) }

    static func make(inventory: ModInventory, catalog: ModCatalog, listings: [String: ModListing],
                     profile: ModProfile? = nil) throws -> Self {
        let selection = profile ?? ModProfile(name: "", inventory: inventory)
        let active = Set(selection.enabled)
        let result = try selection.order.map { id -> Item in
            guard let item = inventory[id], item.managed, !item.changed, item.filesOK == true,
                  let content = item.content else { throw ModFailure(.changed, id) }
            let pin = catalog[id]
            let source = listings[id].flatMap { $0.key == id || $0.id == pin?.id ? $0 : nil }
            let origin = pin?.source ?? source?.originalURL
            let platform = pin?.platform ?? source?.platform ?? .local
            return Item(id: id, platform: platform, sourceID: pin?.id ?? source?.id,
                        originalURL: origin.flatMap { approved($0, platform) ? $0 : nil },
                        version: item.version, enabled: active.contains(id),
                        dependencies: item.requires ?? pin?.requires ?? [:], contentSHA256: content)
        }
        let share = Self(schema: 1, game: 553850, items: result)
        try share.validate()
        return share
    }

    static func approved(_ url: URL, _ platform: ModPlatform) -> Bool {
        guard ModDirectory.safe(url), url.query == nil, url.fragment == nil else { return false }
        switch platform {
        case .gamebanana:
            return url.host == "gamebanana.com" && url.path.wholeMatch(of: #/\/mods\/[1-9][0-9]*/#) != nil
        case .nexus:
            return url.host == "www.nexusmods.com" &&
                url.path.wholeMatch(of: #/\/helldivers2\/mods\/[1-9][0-9]*/#) != nil
        case .github, .launcher:
            return url.host == "github.com" && url.path(percentEncoded: true).wholeMatch(
                of: #/\/[\w-]+\/[\w.-]+(?:\/releases(?:\/tag\/[\w.-]+)?|\/blob\/[a-f0-9]{40}\/catalog\/[\w.-]+)?\/?/#) != nil
        case .local: return false
        }
    }

    func validate() throws {
        func name(_ text: String) -> Bool { text.wholeMatch(of: #/[a-z][a-z0-9-]{0,62}/#) != nil }
        func version(_ text: String) -> Bool {
            text.isEmpty || text.wholeMatch(of: #/[vV]?[0-9][A-Za-z0-9._+-]{0,62}/#) != nil
        }
        guard schema == 1, game == 553850, (1...256).contains(items.count), Set(order).count == items.count else {
            throw ModFailure(.invalid)
        }
        for item in items {
            let asset = item.id.wholeMatch(of: #/asset-[a-f0-9]{64}/#) != nil
            guard asset || (name(item.id) && !item.id.hasPrefix("asset-")),
                  item.sourceID.map(name) != false, version(item.version),
                  item.dependencies.count <= 12, item.dependencies.allSatisfy({ name($0.key) && version($0.value) }),
                  item.originalURL.map({ Self.approved($0, item.platform) }) != false,
                  ModDirectory.validSHA(item.contentSHA256) else { throw ModFailure(.invalid) }
            if let source = item.sourceID {
                let derived = "asset-" + CoreHash.sha256(Data(("reference|" + source).utf8))
                guard (asset ? derived : source) == item.id else { throw ModFailure(.invalid) }
            }
        }
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= 512 << 10,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys) == ["schema", "game", "items"],
              let rows = object["items"] as? [[String: Any]],
              rows.allSatisfy({ Set($0.keys).isSubset(of: ["id", "platform", "sourceID", "originalURL",
                                                           "version", "enabled", "dependencies", "contentSHA256"]) }),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { throw ModFailure(.invalid) }
        try value.validate()
        return value
    }
}

struct ModSharePlan: Sendable {
    let share: ModShare
    private(set) var missing = [String]()
    private(set) var problems = [String: ModFailure]()
    private(set) var conflicts = [String: Set<String>]()
    private(set) var disabling = [String]()
    var allowed: Bool { problems.isEmpty && conflicts.isEmpty }

    init(share: ModShare, inventory: ModInventory?, catalog: ModCatalog, offers: [ModOffer],
         blocked: Set<String>, staged: ModImport? = nil) {
        self.share = share
        let available = Dictionary(offers.map { ($0.entry.installID, $0) }, uniquingKeysWith: { a, _ in a })
        let active = Set(share.enabled)
        disabling = inventory?.items.filter { $0.managed && $0.enabled && !active.contains($0.id) }.map(\.name) ?? []
        var owners = [String: String]()
        for (index, row) in share.items.enumerated() {
            let id = row.id, offer = available[id]
            let pin = catalog[id]
            let current = inventory?[id]
            let proposal = staged?.packages.first { $0.id == id }
            let name = current?.name ?? offer?.entry.name ?? pin?.name ?? id
            if row.enabled && blocked.contains(id) { problems[id] = .init(.version, name) }
            if row.enabled {
                let keys = current?.resourceKeys.map(Set.init) ?? staged?.resources[id] ?? []
                for key in keys {
                    if let other = owners[key] {
                        conflicts[id, default: []].insert(other)
                        conflicts[other, default: []].insert(id)
                    } else { owners[key] = id }
                }
                for other in pin?.conflicts ?? [] where active.contains(other) {
                    conflicts[id, default: []].insert(other)
                }
            }
            for (dep, required) in row.dependencies {
                guard let slot = share.items.firstIndex(where: { $0.id == dep }),
                      catalog[dep]?.component == true else { problems[id] = .init(.missing, dep); continue }
                if share.items[slot].version != required { problems[id] = .init(.version, dep) }
                if row.enabled && !share.items[slot].enabled { problems[id] = .init(.shared, dep) }
                if slot == index || (dep != "mdl3" && slot > index) { problems[id] = .init(.order, dep) }
            }
            if id == "mdl3" && index != share.items.count - 1 { problems[id] = .init(.order, name) }
            if let current {
                guard current.managed, current.filesOK == true, !current.changed, !current.stale,
                      current.version == row.version, current.content == row.contentSHA256,
                      (current.requires ?? pin?.requires ?? [:]) == row.dependencies
                else { problems[id] = .init(.conflict, name); continue }
                continue
            }
            missing.append(id)
            // Never use a URL provided by the file, even if it has an approved host.
            guard let offer, let source = row.sourceID, offer.id == source, row.platform == offer.platform,
                  row.originalURL == nil || row.originalURL == offer.entry.source,
                  row.version == offer.entry.version, row.dependencies == offer.entry.requires,
                  offer.listing?.unavailable != true, offer.listing?.discontinued != true,
                  offer.compatibility(inventory?.build) != .incompatible, !blocked.contains(id),
                  offer.entry.gameBuild == nil || inventory == nil || offer.entry.gameBuild == inventory?.build,
                  offer.entry.bundled || offer.entry.component || offer.canDownload(catalog, build: inventory?.build)
            else { problems[id] = .init(.missing, name); continue }
            if let pin, !pin.files.isEmpty {
                let digest = CoreHash.sha256(Data(pin.files.map(\.sha).sorted().joined().utf8))
                if digest != row.contentSHA256 { problems[id] = .init(.version, name) }
            }
            if let payload = staged {
                guard let proposal, let slot = payload.packages.firstIndex(where: { $0.id == id }),
                      payload.contents[slot] == row.contentSHA256, proposal.version == row.version,
                      (proposal.requires ?? pin?.requires ?? [:]) == row.dependencies
                else { problems[id] = .init(.version, name); continue }
            }
        }
        if missing.count > 32 { problems[missing[32]] = .init(.large) }
        if let staged, Set(staged.packages.map(\.id)) != Set(missing), let first = share.items.first {
            problems[first.id] = .init(.stale)
        }
    }
}

extension ModGuestService {
    func readShare(_ url: URL) throws -> ModShare {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard url.isFileURL else { throw ModFailure(.unsafe) }
        var data = Data()
        try ModArchive.read(url, limit: 512 << 10) { data.append($0) }
        return try ModShare.decode(data)
    }

    func resolve(_ plan: ModSharePlan, catalog: ModCatalog, inventory: ModInventory, offers: [ModOffer],
                 progress: @escaping ModProgress.Report) async throws -> ModImport {
        guard plan.allowed, !plan.missing.isEmpty, plan.missing.count <= 32 else { throw ModFailure(.conflict) }
        var parts = [ModImport]()
        let shared = Set(plan.missing.filter { catalog[$0]?.component == true })
        if !shared.isEmpty {
            parts.append(try await addingDependency(to: nil, catalog: catalog, wanted: shared, progress: progress))
        }
        for id in plan.missing where !shared.contains(id) {
            try Task.checkCancellation()
            guard let offer = offers.first(where: { $0.entry.installID == id }) else { throw ModFailure(.missing, id) }
            if offer.entry.bundled { parts.append(try bundled(id, catalog: catalog)) }
            else if let listing = offer.listing {
                do { parts.append(try await online(listing, catalog: catalog, build: inventory.build, progress: progress)) }
                catch is ModVariantReview { throw ModFailure(.options, offer.entry.name) }
            } else { throw ModFailure(.unsupported) }
            guard parts.reduce(0, { $0 + $1.size }) <= 1 << 30 else { throw ModFailure(.large) }
        }
        return try ModImport.join(parts)
    }
}

import Foundation

/// Read-only, last-known host projection. A scope uses the physical disk stamp,
/// while a target also binds the Steam account, library and game directory.
/// Neither the projection nor a profile contains a live mutation capability.
struct ModSnapshot: Codable, Sendable {
    let scope: String
    let date: Date
    let inventory: ModInventory
    let listings: [String: ModListing]

    static func key(root: String, stamp: String?) -> String? {
        guard !root.isEmpty, let stamp, !stamp.isEmpty else { return nil }
        return CoreHash.sha256(Data(["553850", root, stamp].joined(separator: "|").utf8))
    }
}

struct ModProfile: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var order, enabled: [String]
    private var names: [String: String]?

    init(name: String, inventory: ModInventory) {
        self.id = UUID()
        self.name = name
        let managed = inventory.items.filter(\.managed).sorted { $0.order < $1.order }
        order = managed.map(\.id)
        enabled = managed.filter(\.enabled).map(\.id)
        names = Dictionary(uniqueKeysWithValues: managed.map { ($0.id, $0.name) })
    }

    func missing(in inventory: ModInventory) -> [String] {
        order.filter { inventory[$0]?.managed != true }
    }

    func missingNames(in inventory: ModInventory, catalog: ModCatalog?) -> [String] {
        missing(in: inventory).map { names?[$0] ?? catalog?[$0]?.name ?? $0 }
    }
}

struct ModPreferences: Codable, Sendable {
    var favorites: [String: String] = [:]
    var viewed: [String] = []
    var ignored: [String: String] = [:]
    var profiles: [ModProfile] = []
}

actor ModLibrary {
    private let root: URL
    init(root: URL = ModLocalStore.file("Library")) { self.root = root }

    private func read<T: Decodable>(_ name: String, as type: T.Type) throws -> T? {
        let file = root.appending(path: name)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try ModLocalStore.read(file, limit: 12 << 20, as: type)
    }

    func snapshot(_ scope: String, target: String? = nil) throws -> ModSnapshot? {
        guard ModDirectory.validSHA(scope) else { throw ModFailure(.target) }
        let last = try target ?? read(scope + ".last", as: String.self)
        guard let last, ModDirectory.validSHA(last) else { return nil }
        guard let snapshot = try read(scope + "-" + last + ".json", as: ModSnapshot.self) else { return nil }
        let inventory = snapshot.inventory
        guard snapshot.scope == scope, inventory.target == last, inventory.token.isEmpty,
              inventory.items.count <= 2048, Set(inventory.items.map(\.id)).count == inventory.items.count else {
            throw ModFailure(.damaged)
        }
        return snapshot
    }

    /// Called only for a successful Guest return. An empty result is valid,
    /// a failed scan never enters this path. Retain metadata for removed listings.
    func commit(_ result: ModInventory, scope: String, listings: [String: ModListing],
                date: Date = Date()) throws -> ModSnapshot {
        guard ModDirectory.validSHA(scope), ModDirectory.validSHA(result.target),
              ModDirectory.validSHA(result.token), !result.build.isEmpty,
              Set(result.items.map(\.id)).count == result.items.count else { throw ModFailure(.target) }
        let previous = try? snapshot(scope, target: result.target)
        var metadata = [String: ModListing]()
        for item in result.items {
            let old = previous?.listings[item.id]
            if let entry = listings[item.id], item.version == entry.version || old == nil { metadata[item.id] = entry }
            else { metadata[item.id] = old }
        }
        var copy = result
        copy.token = ""
        let snapshot = ModSnapshot(scope: scope, date: date, inventory: copy, listings: metadata)
        try ModLocalStore.save(snapshot, to: root.appending(path: scope + "-" + result.target + ".json"))
        try ModLocalStore.save(result.target, to: root.appending(path: scope + ".last"))
        return snapshot
    }

    func preferences(target: String?) throws -> ModPreferences {
        var prefs = ModPreferences()
        prefs.favorites = try read("favorites.json", as: [String: String].self) ?? [:]
        // A damaged optional history must not hide profiles or favorites.
        prefs.viewed = Array(((try? read("viewed.json", as: [String].self)) ?? []).prefix(100))
        if let target, ModDirectory.validSHA(target) {
            prefs.profiles = try read(target + ".profiles", as: [ModProfile].self) ?? []
            prefs.ignored = try read(target + ".ignored", as: [String: String].self) ?? [:]
        }
        return prefs
    }

    enum Change: Sendable {
        case favorite(String, String?), ignore(String, String?), profile(ModProfile), remove(UUID)
        case view(String), clearViewed
    }
    func update(_ change: Change, target: String?) throws -> ModPreferences {
        var preferences = try preferences(target: target)
        switch change {
        case .view, .clearViewed:
            if case let .view(id) = change {
                guard !id.isEmpty, id.utf8.count <= 128 else { throw ModFailure(.invalid) }
                preferences.viewed = [id] + preferences.viewed.filter { $0 != id }.prefix(99)
            } else { preferences.viewed = [] }
            try ModLocalStore.save(preferences.viewed, to: root.appending(path: "viewed.json"))
            return preferences
        default: break
        }
        if case let .favorite(id, version) = change {
            preferences.favorites[id] = version
            try ModLocalStore.save(preferences.favorites, to: root.appending(path: "favorites.json"))
            return preferences
        }
        guard let target, ModDirectory.validSHA(target) else { throw ModFailure(.target) }
        switch change {
        case let .ignore(id, version):
            preferences.ignored[id] = version
            try ModLocalStore.save(preferences.ignored, to: root.appending(path: target + ".ignored"))
            return preferences
        case let .profile(profile):
            guard !profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, profile.name.count <= 64,
                  !preferences.profiles.contains(where: { $0.name == profile.name && $0.id != profile.id })
            else { throw ModFailure(.duplicate) }
            if let i = preferences.profiles.firstIndex(where: { $0.id == profile.id }) {
                preferences.profiles[i] = profile
            } else { preferences.profiles.append(profile) }
        case let .remove(id): preferences.profiles.removeAll { $0.id == id }
        case .favorite, .view, .clearViewed: break
        }
        try ModLocalStore.save(preferences.profiles, to: root.appending(path: target + ".profiles"))
        return preferences
    }
}

/// A user request, not a grant to install a path or a URL. Resolve the current
/// catalog, the verified local receipt and the live target again on every run.
struct ModInstallTicket: Codable, Identifiable, Equatable, Sendable {
    let id, name, version, digest, pin, root: String
    let scope, target, build: String?
    let reinstall: Bool
    var review: Bool
    var error: String?

    init(offer: ModOffer, digest: String, root: String, scope: String?, inventory: ModInventory?,
         reinstall: Bool, review: Bool) {
        id = offer.id
        name = offer.entry.name
        version = offer.entry.version
        self.digest = digest
        pin = Self.fingerprint(offer)
        self.root = CoreHash.sha256(Data(root.utf8))
        self.scope = scope
        target = inventory?.target
        build = inventory?.build
        self.reinstall = reinstall
        self.review = review
    }

    static func fingerprint(_ offer: ModOffer) -> String {
        let item = offer.listing
        let provider = item?.providerFile
        let source = item?.sourceIdentity ?? offer.entry.source.absoluteString
        let identity = [offer.id, offer.entry.installID, offer.entry.version, offer.platform.rawValue, source]
        let file = [item?.sha256 ?? offer.entry.packageSHA ?? "", provider?.checksum ?? "",
                    String(provider?.file ?? 0), String(item?.fileSize ?? provider?.bytes ?? 0)]
        let dependencies = offer.entry.requires.sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value }
        let target = [item?.gameBuild ?? "", item?.compatibility.rawValue ?? "", item?.contentSHA256 ?? ""]
        let values = identity + file + dependencies + target + (item?.fileSHA256 ?? []).sorted()
        return CoreHash.sha256(Data(values.map { String($0.utf8.count) + ":" + $0 }.joined().utf8))
    }

    func sameTarget(root: String, scope: String?, inventory: ModInventory?) -> Bool {
        self.root == CoreHash.sha256(Data(root.utf8)) &&
            (self.scope == nil || self.scope == scope) &&
            (target == nil || target == inventory?.target) && (build == nil || build == inventory?.build)
    }

    static var file: URL { ModLocalStore.file("pending-installs-v1.json") }
    static func load(from url: URL = file) throws -> [Self] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let values = try ModLocalStore.read(url, limit: 512 << 10, as: [Self].self)
        guard values.count <= 128, Set(values.map(\.id)).count == values.count,
              values.allSatisfy({ ModDirectory.validSHA($0.digest) && ModDirectory.validSHA($0.pin) &&
                  ModDirectory.validSHA($0.root) && !$0.id.isEmpty && $0.name.utf8.count <= 512 }) else {
            throw ModFailure(.damaged)
        }
        return values
    }
}

import Foundation

enum ModPlatform: String, CaseIterable, Codable, Sendable {
    case launcher, github, gamebanana, nexus, local

    var brand: String {
        switch self {
        case .launcher: "HD2FX"
        case .github: "GitHub"
        case .gamebanana: "GameBanana"
        case .nexus: "Nexus Mods"
        case .local: ""
        }
    }
}

enum ModCompatibility: String, Codable, Sendable {
    case tested, historical, targeted, unknown, incompatible

    func forBuild(_ build: String?, intended: String?) -> Self {
        if self == .incompatible { return self }
        guard let intended, build == nil || build == intended else { return .unknown }
        return self
    }
}

/// A directory can describe add-ons. It cannot authorize executable patch types,
/// provide installation paths, change bundled dependencies or claim API counters.
struct ModListing: Codable, Sendable, Identifiable {
    struct Summary: Codable, Sendable {
        let en, zhCN: String
        func value(_ language: String) -> String { language.hasPrefix("zh") && !zhCN.isEmpty ? zhCN : en }
    }

    let id: String
    let platform: ModPlatform
    let name: String
    var summary: Summary
    let author: String
    let authorURL: URL?
    let cover: String
    let category: String
    let recommended: Bool
    var version: String
    var fileSize: Int?
    let originalURL: URL
    var downloadURL: URL?
    let dependencies: [String: String]
    let gameBuild: String?
    let compatibility: ModCompatibility
    var sha256: String?
    let publishedAt: Date?
    let updatedAt: Date?
    var coverURL: String?
    var thumbnailURL: String?
    var previewImages: [String]?
    var imageVersion: String?
    var imageUpdatedAt: String?
    var changelog: Summary?
    var discontinued: Bool?
    var unavailable: Bool?
    var usePlatformImages: Bool?
    // Schema 1 keeps category for installation policy. These fields describe presentation only.
    var functionalCategory: String?
    var thumbnailVersion, coverVersion: String?
    var previewVersions: [String]?
    // Obtained from the platform adapter. May persist with a local inventory,
    // but the remote directory cannot assert platform attribution or a license.
    var platformPreview: ModPlatformPreview?
    // Bound to the public game index + file response. Never accepted from a
    // catalog or a shared profile. This is not permission to run any code.
    var providerFile: ModProviderFile?
    var originalDescription: String?
    var allowProviderDownload: Bool?
    var replacementTargets: [ModReplacement]?
    var resourceKeys: [String]?
    var contentSHA256: String?
    var fileSHA256: [String]?
    var manifestGUID: String?
    var releaseAsset: String?

    var key: String { "asset-" + CoreHash.sha256(Data(("reference|" + id).utf8)) }

    func canDownload(catalog: ModCatalog, build: String?) -> Bool {
        guard let url = downloadURL ?? providerFile?.url, let size = fileSize ?? providerFile?.bytes,
              ModDirectory.acceptsDownload(url, source: originalURL, platform: platform),
              (1...(256 << 20)).contains(size),
              unavailable != true, discontinued != true, compatibility != .incompatible,
              gameBuild == nil || build == nil || gameBuild == build,
              dependencies.allSatisfy({ catalog[$0.key]?.component == true && catalog[$0.key]?.version == $0.value })
        else { return false }
        if let providerFile {
            guard providerFile.matches(self), catalog[id] == nil else { return false }
        }
        guard let digest = sha256, ModDirectory.validSHA(digest) else {
            return providerFile != nil && sha256 == nil && platform == .gamebanana &&
                !["framework", "data"].contains(category)
        }
        if let pinned = catalog[id] {
            return (pinned.role == "online" || pinned.role == "signedSupport") && pinned.packageSHA == digest &&
                pinned.archiveBytes == size && pinned.version == version && pinned.requires == dependencies
        }
        return !["framework", "data", "unknown"].contains(category)
    }
}

struct ModDirectory: Decodable, Sendable {
    static let endpoint = "https://raw.githubusercontent.com/LSJOP/helldivers2-fx-launcher/refs/heads/dev/dot/catalog/mods-v1.json"
    static let categories = ["hud", "visual", "armor", "weapon", "audio", "text", "framework", "data", "unknown"]
    let schema, game: Int
    let gameBuild: String
    let updatedAt: Date
    let items: [ModListing]
    let verifications: [ModVerification]?

    static func parse(_ data: Data, catalog: ModCatalog) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard data.count <= 1 << 20, let directory = try? decoder.decode(Self.self, from: data),
              directory.game == 553850, directory.schema == 1, directory.items.count <= 240,
              (directory.verifications?.count ?? 0) <= 256,
              directory.gameBuild.wholeMatch(of: #/[1-9][0-9]{4,11}/#) != nil,
              Set(directory.items.map(\.id)).count == directory.items.count,
              directory.items.allSatisfy({ $0.valid(in: catalog) })
        else { throw ModFailure(.catalog) }
        return directory
    }

    static func validSHA(_ digest: String) -> Bool {
        digest.wholeMatch(of: #/[0-9a-f]{64}/#) != nil
    }

    static func safe(_ url: URL) -> Bool {
        url.scheme == "https" && url.port == nil && url.user == nil && url.password == nil &&
            url.host != nil && url.absoluteString.utf8.count <= 1024 &&
            !url.absoluteString.contains("\\") && !url.pathComponents.contains("..") &&
            !url.absoluteString.contains(where: { $0.isNewline || $0.isWhitespace })
    }

    static func acceptsDownload(_ url: URL, source: URL, platform: ModPlatform) -> Bool {
        guard safe(url), safe(source), url.query == nil, url.fragment == nil else { return false }
        let path = url.path(percentEncoded: true)
        switch (platform, url.host) {
        case (.github, "raw.githubusercontent.com"):
            return source.host == "github.com" && source.path.hasPrefix("/LSJOP/helldivers2-fx-launcher/") &&
                path.wholeMatch(of: #/\/LSJOP\/helldivers2-fx-launcher\/[0-9a-f]{40}\/catalog\/[a-zA-Z0-9_-][a-zA-Z0-9._-]{0,119}\.zip/#) != nil
        case (.github, "github.com"):
            guard ModArchive.containerSuffix(path) != nil,
                  let match = path.wholeMatch(of: #/\/([A-Za-z0-9_-]+\/[A-Za-z0-9._-]+)\/releases\/download\/([A-Za-z0-9._-]+)\/[A-Za-z0-9_-][A-Za-z0-9._-]{0,149}/#)
            else { return false }
            return source.host == "github.com" && source.path == "/\(match.1)/releases/tag/\(match.2)"
        case (.gamebanana, "gamebanana.com"):
            return source.host == "gamebanana.com" && path.wholeMatch(of: #/\/dl\/[1-9][0-9]{0,11}/#) != nil
        default: return false
        }
    }
}

private extension ModListing {
    func valid(in catalog: ModCatalog) -> Bool {
        func text(_ s: String, _ limit: Int = 160) -> Bool {
            !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && s.utf8.count <= limit &&
                !s.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl }
        }
        guard platformPreview == nil, providerFile == nil, originalDescription == nil, identityValid,
              id.wholeMatch(of: #/[a-z][a-z0-9-]{0,62}/#) != nil, !id.hasPrefix("asset-"),
              text(name), text(version), text(author), text(summary.en, 1024), text(summary.zhCN, 1024),
              ModDirectory.categories.contains(category), let authorURL, ModDirectory.safe(authorURL),
              ModDirectory.safe(originalURL), updatedAt != nil,
              ModImages.approved(cover) != nil || cover.wholeMatch(of: #/[a-z0-9.]{1,70}/#) != nil,
              dependencies.count <= 12, dependencies.allSatisfy({ $0.key != id && text($0.key, 64) && text($0.value, 64) }),
              (previewImages?.count ?? 0) <= 16, (imageVersion?.utf8.count ?? 0) <= 80,
              (imageUpdatedAt?.utf8.count ?? 0) <= 80,
              changelog.map({ text($0.en, 4096) && text($0.zhCN, 4096) }) != false,
              gameBuild == nil || gameBuild?.wholeMatch(of: #/[1-9][0-9]{4,11}/#) != nil,
              gameBuild != nil || [.unknown, .incompatible].contains(compatibility),
              fileSize.map({ (1...1 << 30).contains($0) }) != false,
              sha256.map(ModDirectory.validSHA) != false else { return false }
        switch platform {
        case .github, .launcher:
            guard originalURL.host == "github.com", authorURL.host == "github.com" else { return false }
        case .gamebanana:
            guard originalURL.host == "gamebanana.com", authorURL.host == "gamebanana.com",
                  originalURL.path.wholeMatch(of: #/\/mods\/[1-9][0-9]*/#) != nil else { return false }
        case .nexus:
            guard originalURL.host == "www.nexusmods.com", authorURL.host == "www.nexusmods.com",
                  originalURL.path.wholeMatch(of: #/\/helldivers2\/mods\/[1-9][0-9]*/#) != nil else { return false }
        case .local: return false
        }
        if let releaseAsset {
            guard platform == .github, GitHubMods.assetURL(source: originalURL, filename: releaseAsset) != nil
            else { return false }
        }
        if let url = downloadURL {
            guard fileSize != nil, sha256 != nil, ModDirectory.acceptsDownload(url, source: originalURL, platform: platform)
            else { return false }
        }
        if let local = catalog[id] {
            // A newer directory must not replace a signed entry. Clients with
            // another pin fall back to their own version of that entry.
            // Older caches use retired labels. Validate the rest of the feed,
            // then drop such offers before discovery or update selection.
            if !local.needsAttribution && (local.name != name || local.author != author) { return false }
        } else if platform == .launcher { return false }
        return true
    }
}

/// Counters only come from an official response for this record, never from
/// catalog JSON, the local download ledger or other platforms.
struct ModMetric: Sendable {
    let platform: ModPlatform
    var downloads: Int?
    var hotRank: Int?
    var publishedAt: Date?
    var updatedAt: Date?
    var version: String?
    var fileSize: Int?
    var summary: ModListing.Summary?
    var digest: String?
    var assetURL: URL?
    var inferredFunction: ModFunction?
    var versionConflict = false
    var preview: ModPlatformPreview?
    var previewLicense: ModPlatformPreview.License?
    var isDetail = false
    var providerFile: ModProviderFile?
    var originalDescription: String?
}

struct ModFeedBatch: Sendable {
    var items: [ModListing] = []
    var releases: FXReleaseIndex?
    var metrics: [String: ModMetric] = [:]
    var catalogBuild: String?
    var revision: Date?
    var verifications: [ModVerification] = []
    var advisories: [String: ModListing] = [:]
    var followingPage: String?
    var releaseFiles: [URL: ModMetric] = [:]

    static func curated(_ data: Data, _ catalog: ModCatalog) throws -> Self {
        let directory = try ModDirectory.parse(data, catalog: catalog)
        var updates = [String: ModListing]()
        let items = directory.items.filter {
            if let build = $0.gameBuild, let number = Int(build), number < (Int(directory.gameBuild) ?? 0) {
                return false
            }
            if let pinned = catalog[$0.id], pinned.role != "reference" {
                if pinned.needsAttribution { return false }
                if ModVersion.newer($0.version, than: pinned.version) {
                    updates[$0.id] = $0
                    return false
                }
                return pinned.version == $0.version && pinned.packageSHA == $0.sha256 &&
                    pinned.requires == $0.dependencies && pinned.source == $0.originalURL &&
                    ($0.compatibility != .tested || pinned.build == $0.gameBuild)
            }
            return true
        }
        return Self(items: items, releases: FXReleaseIndex(data), catalogBuild: directory.gameBuild, revision: directory.updatedAt,
                    verifications: (directory.verifications ?? []).filter(\.valid), advisories: updates)
    }
}

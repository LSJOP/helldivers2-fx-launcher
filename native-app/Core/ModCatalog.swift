import Foundation

struct ModCatalog: Decodable, Sendable {
    struct Entry: Decodable, Identifiable, Sendable {
        let id, name, version, author, category, role, summary, usage, license: String
        let source: URL
        let build, targetBuild, packageSHA, localizedSHA: String?
        let download: URL?
        let downloadBytes, archiveBytes, listedBytes: Int?
        let excluded: [String: String]?
        let files: [ModFile]
        let requires: [String: String]
        let recommends: [String]?
        let conflicts: [String]
        var component: Bool { role == "loader" || role == "support" || role == "builtinSupport" || role == "signedSupport" || role == "legacySupport" }
        var needsAttribution: Bool { role == "legacyPlugin" || role == "legacySupport" }
        var bundled: Bool { role == "builtin" || role == "builtinSupport" }
        var package: ModPackage {
            ModPackage(id: id, name: name, version: version, author: author, category: category, files: files)
        }
        var gameBuild: String? { build ?? targetBuild }
        var displaySize: Int? {
            if let archiveBytes { return archiveBytes }
            if let listedBytes { return listedBytes }
            return files.isEmpty ? nil : files.reduce(0) { $0 + $1.bytes }
        }
    }

    let schema: Int
    let items: [Entry]
    let assetTypes: [String: [String]]
    subscript(id: String) -> Entry? { items.first { $0.id == id } }

    /// Traverse through disabled components too. Installation reuses and
    /// enables them. Recommendations never count as a required download.
    func dependencies(of ids: [String], declared: [String] = []) -> Set<String> {
        var required = Set(declared), stack = ids + declared
        while let key = stack.popLast() {
            guard let item = self[key] else { continue }
            for dep in item.requires.keys where required.insert(dep).inserted { stack.append(dep) }
        }
        return required
    }

    func missing(for packages: [ModPackage], installed: Set<String>) -> Set<String> {
        let ids = packages.map(\.id)
        let declared = packages.flatMap { $0.requires?.keys.map { $0 } ?? [] }
        return dependencies(of: ids, declared: declared).subtracting(installed).subtracting(ids)
    }

    static func load(from url: URL? = Bundle.main.url(forResource: "mod-catalog", withExtension: "json")) throws -> Self {
        guard let url else { throw ModFailure(.catalog) }
        let catalog = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        guard catalog.schema == 1, Set(catalog.items.map(\.id)).count == catalog.items.count,
              catalog.items.allSatisfy({ item in
                  item.source.scheme == "https" && ["www.nexusmods.com", "github.com"].contains(item.source.host)
                  && item.requires.allSatisfy { catalog[$0.key]?.component == true && catalog[$0.key]?.version == $0.value }
                  && !catalog.dependencies(of: [item.id]).contains(item.id)
                  && (!item.needsAttribution || (item.license == "unverified" && item.download == nil &&
                      !item.files.isEmpty && item.packageSHA?.count == 64))
                  && (!item.bundled || (item.id.wholeMatch(of: #/^[a-z][a-z0-9-]{0,47}$/#) != nil
                      && item.license == "project" && item.download == nil && item.packageSHA?.count == 64
                      && (1..<5_000_000).contains(item.archiveBytes ?? 0) && !item.files.isEmpty))
                  && (item.download == nil || (item.download?.scheme == "https" && item.download?.host == "github.com"
                      && item.download?.path.hasPrefix("/Zer0TheObserver/MDL3-preview/releases/download/") == true))
              }) else { throw ModFailure(.catalog) }
        return catalog
    }
}

struct ModFile: Codable, Equatable, Sendable {
    var source: String?
    let key, sha: String
    let bytes: Int
}

struct ModPackage: Codable, Identifiable, Sendable {
    var id, name, version, author, category: String
    var files: [ModFile]
    var requires: [String: String]?
    var size: Int { files.reduce(0) { $0 + $1.bytes } }
}

struct ModFailure: Error, Sendable {
    enum Code: String, Sendable {
        case catalog, unsafe, invalid, large, unsupported, options, incomplete, script, download
        case duplicate, space, target, busy, changed, running, conflict, overlap, missing, cycle, version
        case order, shared, update, recovery, restored, disconnected, stale, damaged, config, unindexed
    }

    let code: Code
    let detail: String

    init(_ code: Code, _ detail: String = "") {
        self.code = code
        self.detail = detail
    }
}

struct ModInventory: Codable, Equatable, Sendable {
    struct Storage: Codable, Equatable, Sendable {
        let installed, backups, reclaimable: Int
        let prunable: [String]
    }
    struct Backup: Codable, Equatable, Identifiable, Sendable {
        let id, version, build: String
        let size: Int
        let updatedAt: Double?
        let restorable: Bool
    }
    struct Item: Codable, Identifiable, Equatable, Sendable {
        let id, name, version, author, category, origin: String
        let content: String?
        let enabled, changed, stale, dependencyIssue, rollback, adopted, localized: Bool
        let order, size: Int
        let installedAt, updatedAt: Double?
        let banks: [String]?
        let files, requiredBy: [String]
        let requires: [String: String]?
        let repairable: Bool?
        var fileSHA256: [String]?
        var resourceKeys: [String]?
        var filesOK: Bool?
        var backups: [Backup]?
        var sourceID: String?
        var archiveSHA256: String?
        var managed: Bool { origin == "managed" }
    }

    var token: String
    let build, target: String
    var fxVersion: String?
    let free: Int64
    var items: [Item]
    let pending, external, canUndoOrder, canClean: Bool
    let canResetOrder: Bool?
    var storage: Storage?
    var canReturnToVanilla: Bool { !external && !items.contains { $0.managed && $0.changed } }
    subscript(id: String) -> Item? { items.first { $0.id == id } }
}

struct ModRequest: Encodable, Sendable {
    enum Operation: String, Encodable, Sendable {
        case scan, install, enable, disable, disableAll, remove, reapply, adopt, release
        case rollback, clearBackups, pruneHistory, up, down, move, undoOrder, resetOrder, profile, recover, restore, repair
    }
    var operation: Operation
    var ids: [String] = []
    var token = ""
    var includeUnused = false
    var cleanConfig = false
    var acceptOverlap = false
    var packages: [ModPackage] = []
    var transfer = ""
    var size = 0
    var sha = ""
    var expectedBuild: String?
    var reinstallID: String?
    var backupID: String?
    var enabledIDs: [String]?
}

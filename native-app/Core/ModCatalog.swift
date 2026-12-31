import Foundation

struct ModCatalog: Decodable, Sendable {
    struct Entry: Decodable, Identifiable, Sendable {
        let id, name, version, author, category, role, summary, usage, license: String
        let source: URL
        let build, packageSHA, localizedSHA: String?
        let download: URL?
        let downloadBytes: Int?
        let excluded: [String: String]?
        let files: [ModFile]
        let requires: [String: String]
        let recommends: [String]?
        let conflicts: [String]
        var component: Bool { role == "loader" || role == "support" }
    }

    let schema: Int
    let items: [Entry]
    let assetTypes: [String: [String]]
    subscript(id: String) -> Entry? { items.first { $0.id == id } }

    static func load(from url: URL? = Bundle.main.url(forResource: "mod-catalog", withExtension: "json")) throws -> Self {
        guard let url else { throw ModFailure(.catalog) }
        let catalog = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        guard catalog.schema == 1, Set(catalog.items.map(\.id)).count == catalog.items.count,
              catalog.items.allSatisfy({ item in
                  item.source.scheme == "https" && ["www.nexusmods.com", "github.com"].contains(item.source.host)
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
    var size: Int { files.reduce(0) { $0 + $1.bytes } }
}

struct ModFailure: Error, Sendable {
    enum Code: String, Sendable {
        case catalog, unsafe, invalid, large, unsupported, options, incomplete, script, download
        case duplicate, space, target, busy, changed, running, conflict, overlap, missing, cycle, version
        case order, shared, update, recovery, restored, disconnected, stale, damaged, config
    }

    let code: Code
    let detail: String

    init(_ code: Code, _ detail: String = "") {
        self.code = code
        self.detail = detail
    }
}

struct ModInventory: Decodable, Equatable, Sendable {
    struct Item: Decodable, Identifiable, Equatable, Sendable {
        let id, name, version, author, category, origin: String
        let enabled, changed, stale, dependencyIssue, rollback, adopted, localized: Bool
        let order, size: Int
        let files, requiredBy: [String]
        var managed: Bool { origin == "managed" }
    }

    let token, build, target: String
    let free: Int64
    let items: [Item]
    let pending, external, canUndoOrder, canClean: Bool
    subscript(id: String) -> Item? { items.first { $0.id == id } }
}

struct ModRequest: Encodable, Sendable {
    enum Operation: String, Encodable, Sendable {
        case scan, install, enable, disable, disableAll, remove, reapply, adopt, release
        case rollback, up, down, undoOrder, recover, restore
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
}

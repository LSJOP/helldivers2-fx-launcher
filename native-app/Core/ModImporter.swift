import Foundation
import CryptoKit

/// Staging survives the inline preview, never an installation record. Only
/// normalized patch bytes go into the flat upload, never the original ZIP.
struct ModImport: Sendable {
    let scratch: ModScratch
    let payload: URL
    var packages: [ModPackage]
    var downloadIDs = Set<UUID>()
    var targets: [String: String] = [:]
    // Preview only. No additional fields are sent in a package manifest.
    var resources: [String: Set<String>] = [:]
    var localIdentity: ModLocalIdentity?
    let contents: [String]
    var size: Int { packages.reduce(0) { $0 + $1.size } }

    init(scratch: ModScratch, payload: URL, packages: [ModPackage]) {
        self.scratch = scratch
        self.payload = payload
        self.packages = packages
        // Independent of filenames and archive order. The Guest repeats this
        // check against current, verified bytes before changing any slot.
        contents = packages.map { CoreHash.sha256(Data($0.files.map(\.sha).sorted().joined().utf8)) }
    }

    func replacesFiles(in inventory: ModInventory?) -> Bool {
        zip(packages, contents).contains { package, digest in
            guard let old = inventory?[package.id], old.managed else { return false }
            return old.content != digest
        }
    }

    func reactivating(in inventory: ModInventory, catalog: ModCatalog) -> [ModInventory.Item] {
        let active = zip(packages, contents).compactMap { package, digest -> ModPackage? in
            guard let old = inventory[package.id], !old.enabled else { return package }
            return old.content == digest && packages.count > 1 ? package : nil
        }
        let roots = active.map(\.id)
        let deps = catalog.dependencies(of: roots, declared: active.flatMap { $0.requires?.keys.map { $0 } ?? [] })
        return inventory.items.filter { !$0.enabled && (deps.contains($0.id) || roots.contains($0.id)) }
    }

    func previewIssue(in inventory: ModInventory, catalog: ModCatalog, reinstallID: String? = nil) -> ModFailure? {
        if let id = reinstallID {
            guard packages.count == 1, let package = packages.first, package.id == id,
                  let old = inventory[id], old.managed, !old.changed, !old.stale,
                  old.version == package.version, old.content == contents.first,
                  old.fileSHA256?.sorted() == package.files.map(\.sha).sorted() else { return .init(.stale) }
        }
        var seen = Set<String>(), newContent = false
        let required = catalog.dependencies(of: packages.map(\.id),
            declared: packages.flatMap { $0.requires?.keys.map { $0 } ?? [] })
        for id in required.sorted() where !packages.contains(where: { $0.id == id }) {
            if let item = inventory[id] {
                if item.changed { return .init(.changed, item.name) }
                if item.stale { return .init(.update, item.name) }
                if item.version != catalog[id]?.version { return .init(.version, item.name) }
            }
        }
        for (package, digest) in zip(packages, contents) {
            if let build = targets[package.id], inventory.build != build { return .init(.update, package.name) }
            guard seen.insert(digest).inserted else { return .init(.duplicate, package.name) }
            if let same = inventory.items.first(where: { $0.content == digest }) {
                if same.id == reinstallID && same.id == package.id { newContent = true; continue }
                if same.id != package.id || catalog[same.id] == nil { return .init(.duplicate, same.name) }
                if same.changed { return .init(.changed, same.name) }
                if same.stale { return .init(.update, same.name) }
                if !same.enabled && packages.count > 1 { newContent = true }
                continue
            }
            newContent = true
            if let installed = inventory[package.id] {
                if !installed.managed { return .init(.conflict, installed.name) }
                if catalog[package.id]?.official == true && !ModVersion.newer(package.version, than: installed.version) {
                    return .init(.version, installed.name)
                }
                if installed.changed { return .init(.changed, installed.name) }
            }
            let banks = Set(package.files.map { String($0.key.prefix(16)) })
            if let unknown = inventory.items.first(where: {
                $0.origin == "unknown" && banks.contains(String($0.name.prefix(16)).lowercased())
            }) { return .init(.unindexed, unknown.name) }
        }
        return newContent ? nil : .init(.duplicate, packages.first?.name ?? "")
    }

    static func join(_ imports: [Self]) throws -> Self {
        guard let first = imports.first else { throw ModFailure(.incomplete) }
        if imports.count == 1 { return first }
        let packages = imports.flatMap(\.packages)
        guard Set(packages.map(\.id)).count == packages.count else { throw ModFailure(.duplicate) }
        guard packages.count <= 32, imports.reduce(0, { $0 + $1.size }) <= 1 << 30 else { throw ModFailure(.large) }
        let scratch = try ModScratch()
        try scratch.checkSpace(Int64(packages.reduce(0) { $0 + $1.size }))
        let url = try scratch.makeFile()
        let handle = try FileHandle(forWritingTo: url)
        for item in imports {
            try withExtendedLifetime(item.scratch) {
                try ModArchive.read(item.payload, limit: item.size) { try handle.write(contentsOf: $0) }
            }
        }
        try handle.close()
        var batch = Self(scratch: scratch, payload: url, packages: packages)
        batch.downloadIDs = Set(imports.flatMap(\.downloadIDs))
        for item in imports {
            batch.targets.merge(item.targets) { current, _ in current }
            batch.resources.merge(item.resources) { current, _ in current }
        }
        return batch
    }
}

enum ModImporter {
    static func bundled(_ id: String, catalog: ModCatalog, resources: URL? = Bundle.main.resourceURL) throws -> ModImport {
        guard let base = resources?.resolvingSymlinksInPath(), let entry = catalog[id], entry.bundled,
              let size = entry.archiveBytes, let digest = entry.packageSHA else { throw ModFailure(.catalog) }
        let file = base.appendingPathComponent("Featured").appendingPathComponent(id + ".zip")
        guard file.resolvingSymlinksInPath().path == file.path,
              try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == size,
              try CoreHash.sha256File(file, limit: size) == digest else { throw ModFailure(.catalog) }
        let batch = try analyze([file], catalog: catalog)
        guard batch.packages.map(\.id) == [id] else { throw ModFailure(.catalog) }
        return batch
    }

    private struct Part {
        let input: ModArchive.File
        let key, stem, suffix: String
        var sha = ""
    }

    struct Manifest: Decodable {
        let Name, Author, ModVersion, Guid: String?
        let Options: [JSONValue]?
        let Dependencies: JSONValue?
        let Platform, ModID: JSONValue?

        /// Descriptive metadata cannot supply URLs, hooks, target paths or
        /// executable content. Resolve solely to pinned catalog components.
        func requirements(_ catalog: ModCatalog) throws -> [String: String]? {
            var result: [String: String] = [:]
            func accept(_ name: String, _ version: String?) throws {
                let name = try label(name).lowercased()
                guard let entry = catalog.items.first(where: {
                    $0.component && (name == $0.id || name == $0.name.lowercased())
                }) else { throw ModFailure(.missing, name) }
                guard version == nil || version == entry.version else { throw ModFailure(.version, entry.name) }
                result[entry.id] = entry.version
            }
            switch Dependencies {
            case nil, .null: break
            case .object(let versions):
                for (key, value) in versions {
                    guard let version = value.text else { throw ModFailure(.missing) }
                    try accept(key, version)
                }
            case .array(let members):
                for member in members {
                    if let name = member.text {
                        try accept(name, nil)
                    } else {
                        let fields = member.object
                        guard let name = fields["Name"]?.text ?? fields["Id"]?.text,
                              fields.count == (fields["Version"] == nil ? 1 : 2),
                              fields["Version"] == nil || fields["Version"]?.text != nil
                        else { throw ModFailure(.missing) }
                        try accept(name, fields["Version"]?.text)
                    }
                }
            default: throw ModFailure(.missing)
            }
            return result.isEmpty ? nil : result
        }
    }

    static func analyze(_ urls: [URL], catalog: ModCatalog, excluding: Set<String> = []) throws -> ModImport {
        guard (1...384).contains(urls.count) else { throw ModFailure(.large) }
        if urls.contains(where: ModArchive.isLoosePatch) {
            let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
            defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
            guard let main = urls.first(where: { ModArchive.isLoosePatch($0) &&
                $0.pathExtension.lowercased().hasPrefix("patch") }) else { throw ModFailure(.incomplete) }
            return try analyze(main, catalog: catalog, limit: 1 << 30, excluding: excluding, loose: urls)
        }
        guard urls.count <= 16 else { throw ModFailure(.large) }
        var total = 0
        return try .join(urls.map { url in
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let result = try analyze(url, catalog: catalog, limit: (1 << 30) - total, excluding: excluding)
            total += result.size
            return result
        })
    }

    private static func analyze(_ url: URL, catalog: ModCatalog, limit: Int, excluding: Set<String>,
                                loose: [URL] = []) throws -> ModImport {
        let scratch = try ModScratch()
        let archive = try loose.isEmpty ? ModArchive(url: url, scratch: scratch) : ModArchive(loose: loose)
        return try withExtendedLifetime(scratch) {
            try analyze(archive.files, named: url, catalog: catalog, limit: limit, excluding: excluding)
        }
    }

    static func manifest(_ file: ModArchive.File) throws -> Manifest {
        guard file.size <= 256 << 10 else { throw ModFailure(.large) }
        var raw = Data()
        try file.stream { raw.append($0) }
        guard let info = try? JSONDecoder().decode(Manifest.self, from: raw) else { throw ModFailure(.invalid) }
        return info
    }

    static func analyze(_ files: [ModArchive.File], named url: URL, catalog: ModCatalog, limit: Int,
                        excluding: Set<String> = [], resolvedOption: Bool = false) throws -> ModImport {
        let scratch = try ModScratch()
        var parts: [Part] = [], manifests: [ModArchive.File] = []
        let pinned = catalog.items.filter { !$0.files.isEmpty }
        let excluded = pinned.flatMap { Array(($0.excluded ?? [:])) }
        for file in files {
            try Task.checkCancellation()
            let name = (file.path as NSString).lastPathComponent.lowercased()
            if name == "manifest.json" {
                manifests.append(file)
            } else if let match = name.wholeMatch(of: #/^([a-f0-9]{16})\.patch(?:_?([0-9]{1,4}))?(\.stream|\.gpu_resources)?$/#) {
                let stem = String(match.1) + ".patch_" + String(match.2.flatMap { Int($0) } ?? 0)
                let suffix = String(match.3 ?? "")
                parts.append(Part(input: file, key: stem + suffix, stem: stem, suffix: suffix))
            } else if name.contains(".patch") || name.hasSuffix(".stream") || name.hasSuffix(".gpu_resources") {
                throw ModFailure(.invalid, name)
            } else if !["md", "txt", "png", "jpg", "jpeg", "webp", "json", "pdf"].contains((name as NSString).pathExtension)
                        && name != ".ds_store" {
                // Author packages may contain setup programs. Ignore only
                // known original files, never transfer or run any of them.
                guard file.size <= 16 << 20,
                      let expected = excluded.first(where: { file.path == $0.key || file.path.hasSuffix("/" + $0.key) }),
                      try digest(file) == expected.value else {
                    throw ModFailure(.script, name)
                }
            }
        }
        guard !parts.isEmpty else { throw ModFailure(.unsupported) }
        let size = parts.reduce(0) { $0 + $1.input.size }
        guard parts.count <= 384, size <= limit else { throw ModFailure(.large) }
        try scratch.checkSpace(Int64(size))
        var manifest: Manifest?
        if manifests.count > 1 { throw ModFailure(.options) }
        if let file = manifests.first { manifest = try Self.manifest(file) }
        // Match each exact package member by digest, including the zero-byte
        // sidecars. A manifest or a filename cannot confer trusted status.
        let payload = try scratch.makeFile()
        let handle = try FileHandle(forWritingTo: payload)
        var packages: [ModPackage] = []
        var resources = Set<String>()
        var remaining = Set(parts.indices)
        for entry in pinned {
            let candidates = entry.files.map { expected in
                parts.indices.filter { index in
                    let src = parts[index].input
                    return src.size == expected.bytes && (src.path == expected.source ||
                        src.path.hasSuffix("/" + (expected.source ?? "")) || src.path.lowercased() == expected.key)
                }
            }
            guard candidates.allSatisfy({ $0.count == 1 }) else { continue }
            let indices = candidates.map { $0[0] }
            var valid = true
            for (idx, expected) in zip(indices, entry.files) {
                if parts[idx].sha.isEmpty { parts[idx].sha = try digest(parts[idx].input) }
                valid = valid && parts[idx].sha == expected.sha
            }
            guard valid else { continue }
            for (idx, expected) in zip(indices, entry.files) {
                guard remaining.remove(idx) != nil else { throw ModFailure(.duplicate) }
                if !excluding.contains(entry.id) {
                    guard try digest(parts[idx].input, to: handle) == expected.sha else { throw ModFailure(.changed) }
                }
            }
            if excluding.contains(entry.id) { continue }
            packages.append(ModPackage(id: entry.id, name: entry.name, version: entry.version,
                                       author: entry.author, category: entry.category, files: entry.files))
        }
        if !packages.isEmpty {
            guard remaining.isEmpty else { throw ModFailure(.invalid) }
        } else {
            guard resolvedOption || (manifest?.Options?.count ?? 0) <= 1 else { throw ModFailure(.options) }
            let declared = try manifest?.requirements(catalog)
            var item = try assetPackage(parts: parts, manifest: manifest, url: url, catalog: catalog,
                                        handle: handle, resources: &resources)
            item.requires = declared
            packages.append(item)
        }
        try handle.close()
        var result = ModImport(scratch: scratch, payload: payload, packages: packages)
        if let only = packages.first, !resources.isEmpty { result.resources[only.id] = resources }
        if let manifest, packages.count == 1 { result.localIdentity = ModLocalIdentity(manifest) }
        return result
    }

    private static func digest(_ file: ModArchive.File, to handle: FileHandle? = nil) throws -> String {
        var hash = SHA256()
        try file.stream { data in
            hash.update(data: data)
            try handle?.write(contentsOf: data)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func assetPackage(parts: [Part], manifest: Manifest?, url: URL, catalog: ModCatalog,
                                     handle: FileHandle, resources: inout Set<String>) throws -> ModPackage {
        var kinds = Set<String>(), files: [ModFile] = []
        let groups = Dictionary(grouping: parts, by: \.stem)
        for stem in groups.keys.sorted(by: { $0.compare($1, options: .numeric) == .orderedAscending }) {
            let group = groups[stem] ?? []
            guard let main = group.first(where: { $0.suffix.isEmpty }) else { throw ModFailure(.incomplete, stem) }
            guard Set(group.map(\.key)).count == group.count,
                  Set(group.map { ($0.input.path as NSString).deletingLastPathComponent }).count == 1
            else { throw ModFailure(.options, stem) }
            // Only retain the bounded TOC, never a texture or sound bank.
            var header = Data(), hash = SHA256()
            try main.input.stream { block in
                hash.update(data: block)
                try handle.write(contentsOf: block)
                header.append(block.prefix(max(0, (2 << 20) - header.count)))
            }
            try inspect(header, sizes: Dictionary(uniqueKeysWithValues: group.map { ($0.suffix, $0.input.size) }),
                        catalog: catalog, resources: &resources, kinds: &kinds)
            files.append(ModFile(key: main.key, sha: hash.finalize().map { String(format: "%02x", $0) }.joined(),
                                 bytes: main.input.size))
            for part in group.filter({ !$0.suffix.isEmpty }).sorted(by: { $0.key < $1.key }) {
                files.append(ModFile(key: part.key, sha: try digest(part.input, to: handle), bytes: part.input.size))
            }
        }
        let original = ModArchive.baseName(url)
        let parsed = original.firstMatch(of: #/(?i)[ _-]+v?(\d+\.\d+(?:\.\d+)?(?:-[a-z0-9.]+)?)$/#)
        let derived = parsed.map { String(original[..<$0.range.lowerBound]) } ?? original
        let name = try label(manifest?.Name ?? derived)
        let author = try label(manifest?.Author ?? "")
        let version = try label(manifest?.ModVersion ?? parsed.map { String($0.1) } ?? "")
        guard !name.isEmpty else { throw ModFailure(.invalid) }
        let stable = manifest?.Guid.flatMap { UUID(uuidString: $0)?.uuidString }
            ?? (author + "|" + name).precomposedStringWithCanonicalMapping.lowercased()
        let id = "asset-" + CoreHash.sha256(Data(stable.utf8))
        return ModPackage(id: id, name: name, version: version, author: author,
                          category: kinds.count == 1 ? (kinds.first ?? "visual") : "visual", files: files)
    }

    private static func label(_ value: String) throws -> String {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= 160, !text.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl
        }) else { throw ModFailure(.invalid) }
        return text
    }

    /// Stingray TOC 0xf0000011. Type + resource ID is the conflict key.
    /// Reject unrecognized code/data, even inside a plausible .patch file.
    private static func inspect(_ data: Data, sizes: [String: Int], catalog: ModCatalog,
                                resources: inout Set<String>, kinds: inout Set<String>) throws {
        func word(_ pos: Int, _ size: Int = 4) -> UInt64 {
            (0..<size).reduce(0) { $0 | UInt64(data[pos + $1]) << (8 * $1) }
        }
        guard data.count >= 80, word(0) == 0xf0000011 else { throw ModFailure(.invalid) }
        let types = Int(word(4)), count = Int(word(8)), offset = 72 + 32 * types
        guard (1...256).contains(types), (1...20000).contains(count), offset + 80 * count <= data.count
        else { throw ModFailure(.invalid) }
        var table: [UInt64: Int] = [:]
        for index in 0..<types {
            let pos = 80 + index * 32, kind = word(pos, 8)
            guard table[kind] == nil else { throw ModFailure(.invalid) }
            table[kind] = Int(word(pos + 8))
        }
        for index in 0..<count {
            let pos = offset + index * 80, kind = word(pos + 8, 8)
            let type = String(format: "%016llx", kind)
            guard let category = catalog.assetTypes.first(where: { $0.value.contains(type) })?.key
            else { throw ModFailure(type == "a14e8dfa2cd117e2" ? .script : .unsupported, type) }
            guard let left = table[kind], left > 0 else { throw ModFailure(.invalid) }
            table[kind] = left - 1
            kinds.insert(category)
            let id = type + "/" + String(format: "%016llx", word(pos, 8))
            guard resources.insert(id).inserted else { throw ModFailure(.conflict, id) }
            for (i, suffix) in ["", ".stream", ".gpu_resources"].enumerated() {
                let start = word(pos + 16 + i * 8, 8), length = word(pos + 56 + i * 4)
                if length == 0 { continue }
                guard let limit = sizes[suffix], start <= limit, length <= UInt64(limit) - start,
                      i != 0 || start >= offset + 80 * count else { throw ModFailure(.incomplete, suffix) }
            }
        }
        guard table.values.allSatisfy({ $0 == 0 }) else { throw ModFailure(.incomplete) }
    }
}

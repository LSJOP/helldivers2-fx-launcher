import Foundation

/// A batch is a collection of separately validated imports. Only the selected
/// variant of a row can reach an installation. Its bytes live in private staging.
struct ModBatch: Sendable {
    struct Choice: Sendable {
        let name: String
        var payload: ModImport
        var archiveSHA256: String?
        var candidates: [String] = []
        var match: ModMatch?
        var package: ModPackage { payload.packages[0] }
        var digest: String { payload.contents[0] }
    }

    struct Row: Identifiable, Sendable {
        let id = UUID()
        var source: String
        var choices: [Choice] = []
        var invalid: ModFailure?
        var index: Int?
        var selected = false
        var needsReview = false
        var installed = false
        var failure: ModFailure?
        var approvalToken: String?
        var choice: Choice? { index.flatMap { choices.indices.contains($0) ? choices[$0] : nil } }
        var canSelect: Bool { !installed && invalid == nil && choice != nil }
        var size: Int { choices.reduce(0) { $0 + $1.payload.size } }

        init(source: String, choices: [Choice], review: Bool = false) {
            self.source = source
            self.choices = choices
            index = choices.count == 1 ? 0 : nil
            needsReview = review
            selected = index != nil && !review
        }

        init(source: String, invalid: ModFailure) {
            self.source = source
            self.invalid = invalid
        }
    }

    struct Assessment: Sendable {
        var conflicts: [UUID: ModFailure] = [:]
        var duplicates: [UUID: String] = [:]
        var overlaps: [UUID: Set<String>] = [:]
        var unindexed: Set<UUID> = []
        var replacing: Set<UUID> = []
        var resuming: [String] = []
        var dependencies: [ModCatalog.Entry] = []
        var queue: [UUID] = []
        var requiredBytes = 0
    }

    struct Summary: Sendable {
        var successful = 0
        var failed = 0
        var skipped = 0
        var cancelled = false
    }

    var rows: [Row] = []
    var size: Int { rows.reduce(0) { $0 + $1.size } }
    var selected: [Row] { rows.filter { $0.canSelect && $0.selected } }
    var pending: Bool { rows.contains { !$0.installed && $0.invalid == nil } }
    var full: Bool { rows.count >= 32 || size >= 1 << 30 }

    mutating func pick(_ id: UUID, index: Int?) {
        guard let i = rows.firstIndex(where: { $0.id == id }), !rows[i].installed,
              index.map(rows[i].choices.indices.contains) != false else { return }
        rows[i].index = index
        rows[i].selected = index != nil
        rows[i].needsReview = false
        clearApproval(i)
    }

    mutating func select(_ id: UUID? = nil, enabled: Bool) {
        for i in rows.indices where rows[i].canSelect && (id == nil || rows[i].id == id) {
            // A bulk click must not guess which folders belong together.
            if id == nil && enabled && rows[i].needsReview { continue }
            if id != nil && enabled { rows[i].needsReview = false }
            rows[i].selected = enabled
            if !enabled { clearApproval(i) }
        }
    }

    /// Association is always explicit. It may label an ordinary patch, but
    /// cannot convert ordinary files into an approved component.
    mutating func associate(_ entry: ModCatalog.Entry?, replacing: String?) throws {
        if let entry, !entry.files.isEmpty {
            guard rows.contains(where: { $0.choice?.package.id == entry.id }) else {
                throw ModFailure(.version, entry.name)
            }
            return
        }
        guard let id = entry?.installID ?? replacing, id.hasPrefix("asset-"), rows.count == 1,
              !rows[0].choices.isEmpty else { throw ModFailure(.options) }
        for index in rows[0].choices.indices {
            let variant = rows[0].choices[index]
            var value = variant.payload
            guard variant.package.id.hasPrefix("asset-") else { throw ModFailure(.version) }
            let resources = value.resources.removeValue(forKey: variant.package.id)
            value.resources[id] = resources
            value.packages[0].id = id
            if let entry {
                if entry.category != "unknown" { value.packages[0].category = entry.category }
                if !entry.requires.isEmpty {
                    guard (variant.package.requires ?? [:]).allSatisfy({
                        entry.requires[$0.key] == nil || entry.requires[$0.key] == $0.value
                    }) else { throw ModFailure(.version, entry.name) }
                    value.packages[0].requires = entry.requires.merging(variant.package.requires ?? [:]) { _, declared in declared }
                }
            }
            rows[0].choices[index] = Choice(name: variant.name, payload: value)
        }
    }

    private mutating func clearApproval(_ index: Int) {
        rows[index].failure = nil
        rows[index].approvalToken = nil
    }

    /// Detect overlaps by Stingray type/resource, not by the shared patch
    /// filename. An overlap still requires explicit, token-bound Guest consent.
    func assess(_ inventory: ModInventory?, catalog: ModCatalog) -> Assessment {
        var result = Assessment()
        var digestOwner: [String: String] = [:]
        var owners: [String: Row] = [:]
        var active: [(Row, Choice)] = []
        var dependencies = Set<String>()
        for row in rows where row.canSelect {
            guard let choice = row.choice else { continue }
            let package = choice.package
            if let same = inventory?.items.first(where: { $0.content == choice.digest && !$0.changed && $0.filesOK == true }) {
                result.duplicates[row.id] = same.name
                continue
            }
            if let inventory, let issue = choice.payload.previewIssue(in: inventory, catalog: catalog) {
                result.conflicts[row.id] = issue
            }
            if let old = inventory?[package.id] {
                result.replacing.insert(row.id)
                if catalog[package.id]?.component == true && old.version != package.version {
                    result.conflicts[row.id] = .init(.version, old.name)
                }
            }
            if let resources = choice.payload.resources[package.id], !resources.isEmpty {
                for installed in inventory?.items ?? [] where installed.enabled && installed.id != package.id &&
                    installed.managed && catalog[installed.id] == nil {
                    if let keys = installed.resourceKeys {
                        if !resources.isDisjoint(with: keys) { result.overlaps[row.id, default: []].insert(installed.name) }
                    } else { result.unindexed.insert(row.id) }
                }
            }
            guard row.selected else { continue }
            if let prior = digestOwner[choice.digest] {
                result.duplicates[row.id] = prior
                continue
            }
            digestOwner[choice.digest] = package.name
            if let other = owners[package.id] {
                let issue = ModFailure(.version, package.name)
                result.conflicts[row.id] = issue
                result.conflicts[other.id] = issue
            }
            owners[package.id] = row
            for (previous, variant) in active {
                if let keys = choice.payload.resources[package.id],
                   let other = variant.payload.resources[variant.package.id], !keys.isDisjoint(with: other) {
                    result.overlaps[row.id, default: []].insert(variant.package.name)
                    result.overlaps[previous.id, default: []].insert(package.name)
                }
            }
            active.append((row, choice))
            dependencies.formUnion(catalog.dependencies(of: [package.id], declared: Array((package.requires ?? [:]).keys)))
            result.requiredBytes += package.size
        }
        let provided = Set(owners.keys).union(inventory?.items.map(\.id) ?? [])
        if let inventory, inventory.items.contains(where: { !$0.enabled }) {
            let resuming = Set(active.flatMap { $0.1.payload.reactivating(in: inventory, catalog: catalog).map(\.id) })
            result.resuming = inventory.items.filter { resuming.contains($0.id) }.map(\.name)
        }
        result.dependencies = catalog.items.filter { dependencies.contains($0.id) && !provided.contains($0.id) }
        result.requiredBytes += result.dependencies.reduce(0) { $0 + $1.files.reduce(0) { $0 + $1.bytes } }
        var visiting = Set<UUID>(), visited = Set<UUID>()
        func visit(_ row: Row) {
            guard !visited.contains(row.id), let package = row.choice?.package else { return }
            guard visiting.insert(row.id).inserted else {
                for id in visiting { result.conflicts[id] = .init(.cycle) }
                return
            }
            let requirements = package.requires ?? catalog[package.id]?.requires ?? [:]
            for key in requirements.keys.sorted() {
                guard let spec = catalog[key], spec.component, spec.version == requirements[key] else {
                    result.conflicts[row.id] = .init(.version, key)
                    continue
                }
                if let dep = owners[key] { visit(dep) }
            }
            visiting.remove(row.id)
            visited.insert(row.id)
            result.queue.append(row.id)
        }
        active.forEach { visit($0.0) }
        return result
    }
}

extension ModImport {
    /// Separate already-normalized packages, never untrusted archive paths.
    /// Most imports are a single item and are reused without copying any bytes.
    func separate() throws -> [ModImport] {
        guard packages.count > 1 else { return [self] }
        let file = try FileHandle(forReadingFrom: payload)
        defer { try? file.close() }
        return try packages.map { package in
            let folder = try ModScratch()
            try folder.checkSpace(Int64(package.size))
            let url = try folder.makeFile()
            let output = try FileHandle(forWritingTo: url)
            var remaining = package.size
            while remaining > 0 {
                try Task.checkCancellation()
                guard let data = try file.read(upToCount: min(remaining, 128 * 1024)), !data.isEmpty else {
                    throw ModFailure(.damaged)
                }
                try output.write(contentsOf: data)
                remaining -= data.count
            }
            try output.close()
            var part = Self(scratch: folder, payload: url, packages: [package])
            part.resources[package.id] = resources[package.id]
            part.targets[package.id] = targets[package.id]
            part.downloadIDs = downloadIDs
            return part
        }
    }
}

extension ModGuestService {
    func stagedChoices(_ staged: ModImport, catalog: ModCatalog) throws -> ModBatch {
        var reader = ModBatchReader(catalog: catalog)
        try reader.append(staged, source: "")
        return reader.batch
    }

    /// Keep enumeration, TOC inspection, validation and copying off the UI actor.
    func analyzeBatch(_ urls: [URL], catalog: ModCatalog, adding: ModBatch?, staged: ModImport?,
                      offers: [ModOffer] = []) async throws -> ModBatch {
        var reader = ModBatchReader(catalog: catalog, batch: adding ?? ModBatch())
        if let staged { try reader.append(staged, source: "") }
        let start = reader.batch.rows.count
        var batch = try reader.read(urls)
        if !offers.isEmpty {
            let matcher = ModMatcher(offers, history: await history.current())
            matcher.enrich(&batch, from: start)
        }
        return batch
    }
}

struct ModBatchReader {
    typealias File = ModArchive.File
    let catalog: ModCatalog
    var batch = ModBatch()
    private var sources = 0
    private var examined = 0
    private let maximum = 1 << 30

    init(catalog: ModCatalog, batch: ModBatch = .init()) {
        self.catalog = catalog
        self.batch = batch
    }

    private func name(_ path: String) -> String {
        String(String(path.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !$0.properties.isBidiControl
        }).prefix(160))
    }

    private func parent(_ file: File) -> String { (file.path as NSString).deletingLastPathComponent }
    private func leaf(_ file: File) -> String { (file.path as NSString).lastPathComponent.lowercased() }
    private func patch(_ file: File) -> Bool {
        let key = leaf(file)
        return key.contains(".patch") || key.hasSuffix(".stream") || key.hasSuffix(".gpu_resources")
    }

    private func stem(_ file: File) -> String {
        let value = leaf(file)
        guard let match = value.wholeMatch(of: #/^([a-f0-9]{16})\.patch(?:_?([0-9]{1,4}))?(?:\.stream|\.gpu_resources)?$/#)
        else { return value }
        return String(match.1) + ".patch_" + String(match.2.flatMap { Int($0) } ?? 0)
    }

    mutating func read(_ urls: [URL]) throws -> ModBatch {
        guard (1...384).contains(urls.count), urls.allSatisfy(\.isFileURL) else { throw ModFailure(.large) }
        let access = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { access.forEach { $0.stopAccessingSecurityScopedResource() } }
        var loose: [URL: [URL]] = [:]
        for url in urls {
            try Task.checkCancellation()
            if ModArchive.isLoosePatch(url) || url.lastPathComponent.lowercased() == "manifest.json" {
                loose[url.deletingLastPathComponent(), default: []].append(url)
            } else {
                try container(url)
            }
        }
        for folder in loose.keys.sorted(by: { $0.path < $1.path }) {
            guard let selected = loose[folder] else { continue }
            do {
                let files = try ModArchive(loose: selected).files
                let first = selected.first { $0.pathExtension.lowercased().hasPrefix("patch") }
                try groups(files, root: first ?? folder, folder: false, loose: true)
            } catch let failure as ModFailure { try reject(selected.first?.lastPathComponent ?? "", failure) }
        }
        guard !batch.rows.isEmpty else { throw ModFailure(.unsupported) }
        return batch
    }

    private mutating func reject(_ source: String, _ failure: ModFailure) throws {
        guard batch.rows.count < 32 else { throw ModFailure(.large) }
        batch.rows.append(.init(source: name(source), invalid: failure))
    }

    private mutating func container(_ url: URL, member: File? = nil) throws {
        try Task.checkCancellation()
        sources += 1
        guard sources <= 32, !batch.full else { throw ModFailure(.large) }
        do {
            let scratch = try ModScratch()
            defer { withExtendedLifetime(scratch) {} }
            let archive = try ModArchive(url: url, scratch: scratch, member: member, fingerprint: true)
            var files = archive.files
            if archive.isFolder {
                // Permit archives inside a user-selected directory, never
                // recursively unpack archives/files found in other archives.
                let nested = files.filter { ModArchive.containerSuffix($0.path) != nil }
                for file in nested.sorted(by: { $0.path < $1.path }) {
                    try container(url.appendingPathComponent(file.path), member: file)
                }
                files.removeAll { ModArchive.containerSuffix($0.path) != nil }
                if !nested.isEmpty && !files.contains(where: patch) {
                    if let unknown = files.first(where: { !isSupplement($0) }) {
                        try reject(unknown.path, .init(.unsupported))
                    }
                    return
                }
            }
            let start = batch.rows.count
            try groups(files, root: url, folder: archive.isFolder, loose: false)
            if batch.rows.count == start + 1, batch.rows[start].choices.count == 1 {
                batch.rows[start].choices[0].archiveSHA256 = archive.archiveSHA256
            }
        } catch let issue as ModFailure {
            try reject(url.lastPathComponent, issue)
        } catch is CancellationError { throw CancellationError() }
        catch { try reject(url.lastPathComponent, .init(.invalid)) }
    }

    private func isSupplement(_ file: File) -> Bool {
        let file = leaf(file)
        return file == ".ds_store" || ["md", "txt", "png", "jpg", "jpeg", "webp", "json", "pdf"]
            .contains((file as NSString).pathExtension)
    }

    private mutating func groups(_ files: [File], root: URL, folder: Bool, loose: Bool) throws {
        let patches = files.filter(patch)
        guard !patches.isEmpty else { throw ModFailure(.unsupported) }
        guard patches.count <= 384 else { throw ModFailure(.large) }
        // Author bundles must be recognized as a unit, including the verified
        // loader + Data Hub release and its excluded setup files.
        if patches.allSatisfy({ leaf($0).hasPrefix("9ba626afa44a3aa3.patch") }),
           let exact = try? ModImporter.analyze(files, named: root, catalog: catalog, limit: maximum - batch.size),
           exact.packages.allSatisfy({ catalog[$0.id] != nil }) {
            try append(exact, source: root.lastPathComponent)
            return
        }
        try Task.checkCancellation()
        let roots = files.filter { leaf($0) == "manifest.json" }.map(parent).sorted { $0.count > $1.count }
        let paths = Set(patches.map(parent))
        guard roots.count <= 32, paths.count <= 32 else { throw ModFailure(.large) }
        func owner(_ file: File) -> String {
            let path = parent(file)
            if let owner = roots.first(where: { $0.isEmpty || $0 == path || path.hasPrefix($0 + "/") }) {
                return owner
            }
            return folder && paths.count > 1 ? path : ""
        }
        let parts = Dictionary(grouping: files, by: owner)
        let units = parts.keys.sorted().filter { parts[$0]?.contains(where: patch) == true }
        if let unsafe = parts.first(where: { !units.contains($0.key) && !$0.value.allSatisfy(isSupplement) }) {
            try reject(unsafe.value.first(where: { !isSupplement($0) })?.path ?? root.lastPathComponent, .init(.script))
        }
        let baseIndex = batch.rows.count
        for key in units {
            try Task.checkCancellation()
            guard let group = parts[key], !batch.full else { throw ModFailure(.large) }
            var path = key.isEmpty || units.count == 1 ? root : root.appendingPathComponent(key)
            if units.count > 1 && ["data", "addon"].contains(path.lastPathComponent.lowercased()) &&
                key.contains("/") { path.deleteLastPathComponent() }
            let label = units.count == 1 ? root.lastPathComponent : key.isEmpty ? root.lastPathComponent : key
            do {
                try unit(group, named: path, source: name(label), loose: loose || folder,
                         review: units.count > 1 && !roots.contains(key))
            } catch let issue as ModFailure { try reject(label, issue) }
            catch is CancellationError { throw CancellationError() }
            catch { try reject(label, .init(.invalid)) }
        }
        // Separate manifests with the same declared identity in one container
        // are alternatives, even if their resource filenames differ.
        var first: [String: Int] = [:]
        for index in (baseIndex..<batch.rows.count).reversed() {
            guard let choice = batch.rows[index].choice, choice.package.id.hasPrefix("asset-") else { continue }
            let id = choice.package.id
            if let previous = first[id], choice.digest != batch.rows[previous].choices[0].digest {
                let alternatives = batch.rows.remove(at: previous).choices
                batch.rows[index].choices += alternatives
                batch.rows[index].index = nil
                batch.rows[index].selected = false
                batch.rows[index].source = name(root.lastPathComponent)
                first = first.mapValues { $0 > previous ? $0 - 1 : $0 }
            }
            first[id] = index
        }
    }

    private mutating func unit(_ group: [File], named url: URL, source: String, loose: Bool, review: Bool) throws {
        let patches = group.filter(patch)
        let support = group.filter { !patch($0) }
        let manifest = try support.first { leaf($0) == "manifest.json" }.map(ModImporter.manifest)
        let options = manifest?.Options ?? []
        let byStem = Dictionary(grouping: patches, by: stem)
        let alternative = byStem.values.contains { Set($0.map(parent)).count > 1 }
        if options.count > 1 || alternative {
            try alternatives(patches, support: support, named: url, source: source, declared: options)
        } else if loose && manifest == nil && byStem.count > 1 {
            // Several unrelated loose files have no reliable common identity.
            // Preserve companion pairs and require a user choice per set.
            guard support.allSatisfy(isSupplement) else { throw ModFailure(.script) }
            for key in byStem.keys.sorted() {
                do {
                    let payload = try analyze(byStem[key] ?? [], named: url.deletingLastPathComponent().appendingPathComponent(key))
                    try append(payload, source: key, review: true)
                } catch let issue as ModFailure { try reject(key, issue) }
            }
        } else {
            let payload = try analyze(group, named: url)
            try append(payload, source: source, review: review && payload.packages.contains { catalog[$0.id] == nil })
        }
    }

    private mutating func alternatives(_ files: [File], support: [File], named url: URL, source: String,
                                       declared: [JSONValue]) throws {
        guard declared.count <= 16, support.allSatisfy(isSupplement) else { throw ModFailure(.options) }
        // A manifest may list variants in one directory. Only match members
        // already admitted by the archive reader. Never open a declared path.
        if declared.count > 1 && declared.contains(where: { $0.object["Files"] != nil }) {
            let variants = try declaredVariants(declared, files: files, support: support)
            try choices(variants, support: support, named: url, source: source)
            return
        }
        let paths = Dictionary(grouping: files, by: parent)
        guard (2...16).contains(paths.count) else { throw ModFailure(.options) }
        let owners = Dictionary(grouping: files, by: stem)
        let repeated = Set(owners.filter { Set($0.value.map(parent)).count > 1 }.keys)
        let base = paths.keys.filter { path in
            paths.keys.allSatisfy { path.isEmpty || $0 == path || $0.hasPrefix(path + "/") }
        }.first
        let keys = paths.keys.sorted().filter { key in
            key != base || (paths[key] ?? []).contains(where: { repeated.contains(stem($0)) })
        }
        guard keys.count > 1, declared.count <= 1 || declared.count == keys.count else { throw ModFailure(.options) }
        let common = base.flatMap { paths[$0] }?.filter { !repeated.contains(stem($0)) } ?? []
        let variants = keys.map { key in
            let label = key.isEmpty ? source : name(key)
            let unique = (paths[key] ?? []).filter { key != base || repeated.contains(stem($0)) }
            return (label, common + unique)
        }
        try choices(variants, support: support, named: url, source: source)
    }

    private func declaredVariants(_ declared: [JSONValue], files: [File], support: [File]) throws -> [(String, [File])] {
        guard let manifest = support.first(where: { leaf($0) == "manifest.json" }) else { throw ModFailure(.options) }
        let base = parent(manifest)
        let prefix = base.isEmpty ? "" : base + "/"
        var used = Set<String>(), labels = Set<String>()
        let paths = Dictionary(grouping: files, by: \.path)
        let members = Dictionary(grouping: files) { parent($0) + "/" + stem($0) }
        let variants = try declared.map { option -> (String, [File]) in
            guard let label = option.object["Name"]?.text, !label.trimmingCharacters(in: .whitespaces).isEmpty,
                  label == name(label), labels.insert(label).inserted,
                  let listed = option.object["Files"]?.array, (1...384).contains(listed.count)
            else { throw ModFailure(.options) }
            var keys = Set<String>()
            for ref in listed {
                guard let path = ref.text, let matches = paths[prefix + path], matches.count == 1,
                      let member = matches.first else { throw ModFailure(.options) }
                keys.insert(parent(member) + "/" + stem(member))
            }
            used.formUnion(keys)
            return (label, keys.sorted().flatMap { members[$0] ?? [] })
        }
        // Do not silently include or discard an unassigned patch.
        guard used.count == members.count else { throw ModFailure(.options) }
        return variants
    }

    private mutating func choices(_ variants: [(String, [File])], support: [File], named url: URL, source: String) throws {
        var choices: [ModBatch.Choice] = []
        for (label, files) in variants {
            do {
                let payload = try analyze(support + files, named: url, resolved: true)
                guard payload.packages.count == 1 else { throw ModFailure(.options) }
                choices.append(.init(name: label, payload: payload))
            } catch let issue as ModFailure { try reject(label, issue) }
        }
        if !choices.isEmpty {
            guard batch.rows.count < 32 else { throw ModFailure(.large) }
            batch.rows.append(.init(source: source, choices: choices, review: choices.count == 1))
        }
    }

    private mutating func analyze(_ files: [File], named name: URL, resolved: Bool = false) throws -> ModImport {
        let amount = files.filter(patch).reduce(0) { $0 + $1.size }
        guard amount > 0, amount <= maximum - examined, amount <= maximum - batch.size else { throw ModFailure(.large) }
        examined += amount
        return try ModImporter.analyze(files, named: name, catalog: catalog, limit: amount, resolvedOption: resolved)
    }

    mutating func append(_ payload: ModImport, source: String, review: Bool = false) throws {
        guard batch.rows.count + payload.packages.count <= 32, payload.size <= maximum - batch.size else {
            throw ModFailure(.large)
        }
        for part in try payload.separate() {
            guard let package = part.packages.first else { throw ModFailure(.incomplete) }
            let label = source.isEmpty ? package.name : name(source)
            let variant = ModBatch.Choice(name: label, payload: part)
            batch.rows.append(.init(source: label, choices: [variant], review: review))
        }
    }
}

extension ModBatch {
    /// One transaction per selected root, including its otherwise missing
    /// prerequisites. Rebind each transaction to the previous successful
    /// receipt. A failed or cancelled connection invalidates the whole lease.
    @MainActor
    func install(in initial: ModInventory, catalog: ModCatalog, approving: UUID? = nil,
                 cancelled: () -> Bool,
                 progress: (ModBatch, Summary, Int, Int, String) -> Void,
                 apply: (Choice, ModInventory, Bool) async throws -> ModInventory) async throws -> (ModBatch, Summary) {
        guard !initial.token.isEmpty, !initial.pending else { throw ModFailure(.stale) }
        var copy = self, inventory = initial, summary = Summary()
        let plan = assess(initial, catalog: catalog)
        let work = plan.queue.filter { approving == nil || $0 == approving }
        if let approving {
            guard let row = selected.first(where: { $0.id == approving }),
                  row.failure?.code == .overlap, row.approvalToken == initial.token, work == [approving]
            else { throw ModFailure(.stale) }
        } else {
            summary.skipped = selected.filter { plan.duplicates[$0.id] != nil }.count
            summary.failed = rows.filter { $0.invalid != nil }.count
        }
        var unavailable = Set<String>()
        for (number, id) in work.enumerated() {
            guard let i = copy.rows.firstIndex(where: { $0.id == id }), let choice = copy.rows[i].choice else {
                throw ModFailure(.invalid)
            }
            let package = choice.package
            if cancelled() || Task.isCancelled {
                summary.cancelled = true
                summary.skipped += work.count - number
                break
            }
            copy.clearApproval(i)
            progress(copy, summary, number + 1, work.count, package.name)
            do {
                if let conflict = plan.conflicts[id] { throw conflict }
                let needs = catalog.dependencies(of: [package.id], declared: Array((package.requires ?? [:]).keys))
                if let failed = needs.intersection(unavailable).sorted().first {
                    throw ModFailure(.missing, catalog[failed]?.name ?? failed)
                }
                if inventory.items.contains(where: { $0.content == choice.digest && !$0.changed && $0.filesOK == true }) {
                    summary.skipped += 1
                    continue
                }
                try Task.checkCancellation()
                let next = try await apply(choice, inventory, approving == id)
                guard next.target == initial.target, next.build == initial.build, next.fxVersion == initial.fxVersion,
                      !next.token.isEmpty, !next.pending, let installed = next[package.id], installed.managed,
                      installed.content == choice.digest, installed.filesOK == true, !installed.changed
                else { throw ModFailure(.stale) }
                inventory = next
                copy.rows[i].installed = true
                copy.rows[i].selected = false
                summary.successful += 1
            } catch is CancellationError {
                summary.cancelled = true
                summary.skipped += work.count - number
                break
            } catch let failure as ModFailure {
                copy.rows[i].failure = failure
                unavailable.insert(package.id)
                if failure.code == .overlap { copy.rows[i].approvalToken = inventory.token }
                summary.failed += 1
                // Never guess what happened to a write after a loss of ownership
                // or an incomplete recovery. Require a fresh successful scan.
                if [.target, .disconnected, .stale, .running, .busy, .recovery].contains(failure.code) ||
                    (failure.code == .changed && plan.conflicts[id] == nil) {
                    progress(copy, summary, number + 1, work.count, package.name)
                    throw failure
                }
            } catch {
                summary.failed += 1
                progress(copy, summary, number + 1, work.count, package.name)
                throw error
            }
        }
        return (copy, summary)
    }
}

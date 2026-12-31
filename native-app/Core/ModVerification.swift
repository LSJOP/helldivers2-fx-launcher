import Foundation

/// An observation of a particular set of bytes and runtime. Launcher versions,
/// catalog timestamps, artwork, load flags and install times are not inputs.
struct ModVerification: Codable, Hashable, Sendable {
    enum Result: String, Codable, Sendable { case compatible, incompatible, deployed }
    let modID, version: String
    let fileSHA256: [String]
    let archiveSHA256: String?
    let gameBuild, fxVersion: String
    let dependencies, dependencyContent: [String: String]
    let result: Result
    let verifiedAt: Date
    let source: String

    var valid: Bool {
        func label(_ s: String) -> Bool {
            !s.isEmpty && s.utf8.count <= 160 && !s.unicodeScalars.contains {
                CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl
            }
        }
        func key(_ s: String) -> Bool { s.wholeMatch(of: #/[a-z][a-z0-9-]{0,80}/#) != nil }
        return key(modID) && label(version) && label(source) && label(fxVersion) &&
            gameBuild.wholeMatch(of: #/[1-9][0-9]{4,11}/#) != nil &&
            (1...2048).contains(fileSHA256.count) && fileSHA256.allSatisfy(ModDirectory.validSHA) &&
            archiveSHA256.map(ModDirectory.validSHA) != false &&
            verifiedAt.timeIntervalSince1970 > 0 && dependencies.count <= 32 &&
            dependencies[modID] == nil && dependencies.keys.allSatisfy(key) &&
            dependencies.values.allSatisfy(label) && Set(dependencies.keys) == Set(dependencyContent.keys) &&
            dependencyContent.values.allSatisfy(ModDirectory.validSHA)
    }

    static func fingerprint(_ hashes: [String]) -> String {
        CoreHash.sha256(Data(hashes.sorted().joined().utf8))
    }

    // Reconstruct the complete graph, including the versions of transitive loaders.
    static func observation(item: ModInventory.Item, inventory: ModInventory, result: Result,
                            date: Date = Date()) -> Self? {
        guard let fx = inventory.fxVersion, let files = item.fileSHA256, !files.isEmpty,
              item.filesOK == true, !item.changed, item.content == fingerprint(files) else { return nil }
        var versions = [String: String](), content = [String: String]()
        var visiting = Set<String>()
        func walk(_ node: ModInventory.Item) -> Bool {
            guard visiting.count <= 32, visiting.insert(node.id).inserted else { return false }
            defer { visiting.remove(node.id) }
            for (id, version) in node.requires ?? [:] {
                guard let dep = inventory[id], dep.version == version, dep.filesOK == true, !dep.changed,
                      let members = dep.fileSHA256, !members.isEmpty,
                      let hash = dep.content, hash == fingerprint(members) else { return false }
                if versions[id] == nil {
                    guard walk(dep) else { return false }
                    versions[id] = version
                    content[id] = hash
                }
            }
            return true
        }
        guard walk(item) else { return nil }
        let record = Self(modID: item.sourceID ?? item.id, version: item.version, fileSHA256: files.sorted(),
                          archiveSHA256: item.archiveSHA256, gameBuild: inventory.build, fxVersion: fx,
                          dependencies: versions, dependencyContent: content, result: result,
                          verifiedAt: date, source: "local")
        return record.valid ? record : nil
    }

    func matches(_ current: Self) -> Bool {
        modID == current.modID && version == current.version && fileSHA256.sorted() == current.fileSHA256.sorted()
            && gameBuild == current.gameBuild && fxVersion == current.fxVersion &&
            dependencies == current.dependencies && dependencyContent == current.dependencyContent
    }
}

struct ModEvidence: Sendable {
    enum Origin: String, Codable, Sendable { case bundled, project, local }
    struct Entry: Codable, Hashable, Identifiable, Sendable {
        let origin: Origin
        let target: String?
        let record: ModVerification
        var id: Self { self }
    }
    var entries: [Entry] = []
    var unavailable = false

    func history(_ id: String, target: String?) -> [Entry] {
        entries.filter { $0.record.modID == id && ($0.origin != .local || $0.target == target) }
            .sorted {
                if $0.record.verifiedAt == $1.record.verifiedAt {
                    return $0.record.result == .incompatible && $1.record.result != .incompatible
                }
                return $0.record.verifiedAt > $1.record.verifiedAt
            }
    }

    private func exactStatus(_ matches: [Entry]) -> ModCompatibility? {
        // A remote success cannot clear a locally observed problem.
        if matches.first(where: { $0.origin == .local })?.record.result == .incompatible {
            return .incompatible
        }
        guard let latest = matches.first else { return nil }
        return latest.record.result == .incompatible ? .incompatible : .tested
    }

    /// A removal leaves no installed item for status(). Match an incoming
    /// payload and all loaders against past incidents before deploying it.
    /// A plan cannot register a verification or prove a successful install.
    func blocked(_ package: ModPackage, sourceID: String, in batch: [ModPackage], catalog: ModCatalog,
                 inventory: ModInventory) -> Bool {
        guard let fx = inventory.fxVersion else { return false }
        let candidates = history(sourceID, target: inventory.target).filter {
            let r = $0.record
            return r.result != .deployed && r.version == package.version &&
                r.gameBuild == inventory.build && r.fxVersion == fx
        }
        guard candidates.contains(where: { $0.record.result == .incompatible }) else { return false }
        let dependencies = catalog.dependencies(of: [package.id], declared: Array((package.requires ?? [:]).keys))
        var versions = [String: String](), content = [String: String]()
        for id in dependencies {
            if let incoming = batch.first(where: { $0.id == id }) {
                versions[id] = incoming.version
                content[id] = ModVerification.fingerprint(incoming.files.map(\.sha))
            } else if let current = inventory[id] {
                guard current.filesOK == true, !current.changed else { return true }
                versions[id] = current.version
                content[id] = current.content
            } else if let needed = catalog[id] {
                versions[id] = needed.version
                content[id] = ModVerification.fingerprint(needed.files.map(\.sha))
            }
        }
        let files = package.files.map(\.sha).sorted()
        return exactStatus(candidates.filter { $0.record.fileSHA256.sorted() == files &&
            $0.record.dependencies == versions && $0.record.dependencyContent == content }) == .incompatible
    }

    func status(id: String, inventory: ModInventory?, item: ModInventory.Item?,
                advertised: ModCompatibility = .unknown, build: String? = nil) -> ModCompatibility {
        let history = history(id, target: inventory?.target).filter { $0.record.result != .deployed }
        if advertised == .incompatible, build == nil || inventory?.build == nil || build == inventory?.build {
            return .incompatible
        }
        if let item, let inventory,
           let current = ModVerification.observation(item: item, inventory: inventory, result: .compatible) {
            if let status = exactStatus(history.filter { $0.record.matches(current) }) { return status }
        }
        if history.contains(where: { $0.record.result == .compatible }) { return .historical }
        if advertised == .targeted, let build, build == inventory?.build { return .targeted }
        return .unknown
    }
}

/// Independent of the installation manifest, refresh cache and package backups.
/// Each immutable receipt is keyed by its own digest. Never rewrite older observations.
actor ModVerificationStore {
    private let root: URL
    private let seed: URL?
    private var entries = Set<ModEvidence.Entry>()
    private var loaded = false
    private var failed = false

    init(root: URL = ModLocalStore.file("Verifications"),
         seed: URL? = Bundle.main.url(forResource: "mod-verifications-v1", withExtension: "json")) {
        self.root = root
        self.seed = seed
    }

    private func filename(_ entry: ModEvidence.Entry) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return CoreHash.sha256(try encoder.encode(entry)) + ".json"
    }

    private func add(_ entry: ModEvidence.Entry) {
        guard entry.record.valid, !entries.contains(entry) else { return }
        do {
            let file = root.appending(path: try filename(entry))
            if FileManager.default.fileExists(atPath: file.path) {
                guard try ModLocalStore.read(file, limit: 256 << 10, as: ModEvidence.Entry.self) == entry else {
                    throw ModFailure(.damaged)
                }
            } else {
                try ModLocalStore.save(entry, to: file)
            }
            entries.insert(entry)
        } catch {
            // A read-only or full Application Support directory must not
            // suppress verified evidence already present in the signed App.
            if entry.origin == .bundled { entries.insert(entry) }
            failed = true
        }
    }

    private func prepare() {
        guard !loaded else { return }
        loaded = true
        if FileManager.default.fileExists(atPath: root.path) {
            do {
                guard try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                    throw ModFailure(.unsafe)
                }
                let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                for file in files where file.pathExtension == "json" {
                    guard let entry = try? ModLocalStore.read(file, limit: 256 << 10, as: ModEvidence.Entry.self),
                          entry.record.valid, (try? filename(entry)) == file.lastPathComponent,
                          entry.origin == .local ? entry.target.map(ModDirectory.validSHA) == true : entry.target == nil
                    else { failed = true; continue }
                    entries.insert(entry)
                }
            } catch { failed = true }
        }
        if let seed {
            do {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                let receipts = try decoder.decode([ModVerification].self, from: Data(contentsOf: seed))
                guard receipts.allSatisfy(\.valid) else { throw ModFailure(.damaged) }
                for receipt in receipts { add(.init(origin: .bundled, target: nil, record: receipt)) }
            } catch { failed = true }
        }
    }

    func synchronize(_ receipts: [ModVerification] = []) -> ModEvidence {
        prepare()
        for receipt in receipts where receipt.valid && receipt.verifiedAt <= Date().addingTimeInterval(300) {
            if !entries.contains(where: { $0.origin == .bundled && $0.record == receipt }) {
                add(.init(origin: .project, target: nil, record: receipt))
            }
        }
        return ModEvidence(entries: Array(entries), unavailable: failed)
    }

    func record(_ result: ModVerification.Result, item: ModInventory.Item, inventory: ModInventory) throws -> ModEvidence {
        prepare()
        guard result != .deployed, ModDirectory.validSHA(inventory.target), ModDirectory.validSHA(inventory.token),
              item.enabled, inventory[item.id] == item, !item.stale,
              !item.dependencyIssue, let record = ModVerification.observation(item: item, inventory: inventory, result: result)
        else { throw ModFailure(.changed) }
        let entry = ModEvidence.Entry(origin: .local, target: inventory.target, record: record)
        add(entry)
        guard entries.contains(entry) else { throw ModFailure(.damaged) }
        return synchronize()
    }
}

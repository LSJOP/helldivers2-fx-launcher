import Foundation
import CryptoKit

struct ModProgress: Sendable {
    let name: String
    let received, expected: Int64
    typealias Report = @Sendable (Self) -> Void
}

/// Keep add-on transfers independent of the App updater. Each source has its
/// own redirect boundary. Neither authentication nor cookies are forwarded.
private final class ModDownload: NSObject, URLSessionDownloadDelegate {
    let name: String
    let size: Int64
    let source: ModPlatform
    let report: ModProgress.Report
    let file: URL
    let completion: AsyncThrowingStream<Void, Error>.Continuation

    init(name: String, size: Int, source: ModPlatform, file: URL, report: @escaping ModProgress.Report,
         completion: AsyncThrowingStream<Void, Error>.Continuation) {
        self.name = name
        self.size = Int64(size)
        self.source = source
        self.report = report
        self.file = file
        self.completion = completion
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, let previous = response.url,
              ModTransfer.acceptsRedirect(source, from: previous, to: url)
        else { completionHandler(nil); return }
        completionHandler(URLRequest(url: url))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else {
            completion.finish(throwing: ModFailure(.download))
            return
        }
        // URLSession deletes this temporary file when the callback returns.
        do { try FileManager.default.moveItem(at: location, to: file) }
        catch { completion.finish(throwing: error) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        completion.finish(throwing: error)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesWritten <= size, totalBytesExpectedToWrite <= size else { downloadTask.cancel(); return }
        if totalBytesWritten < size, totalBytesWritten * 100 / size != (totalBytesWritten - bytesWritten) * 100 / size {
            report(ModProgress(name: name, received: totalBytesWritten, expected: size))
        }
    }
}

struct ModTransfer: Sendable {
    let id, name, version: String
    let source: ModPlatform
    let url: URL
    let bytes: Int
    var digest: String
    var provider: ModProviderFile?
    var sourceIdentity: String?
    var nativeBinary: Bool { id == FXModRelease.host && source == .github && url.pathExtension == "bin" && provider == nil }
    var suffix: String { nativeBinary ? "bin" : provider?.suffix ?? ModArchive.containerSuffix(url.path) ?? "zip" }

    static func acceptsRedirect(_ source: ModPlatform, from: URL, to: URL) -> Bool {
        guard to.scheme == "https", to.port == nil, to.user == nil, to.password == nil, to.fragment == nil,
              let host = to.host else { return false }
        if source == .github { return host == "release-assets.githubusercontent.com" }
        guard source == .gamebanana, to.path.hasPrefix("/mods/"),
              to.pathComponents.count == 3, ModArchive.containerSuffix(to.path) != nil else { return false }
        if from.host == "gamebanana.com" { return host == "files.gamebanana.com" }
        return from.host == "files.gamebanana.com" && from.path == to.path &&
            host.wholeMatch(of: #/filecache[0-9]{1,3}\.gamebanana\.com/#) != nil
    }

    @discardableResult func verify(_ file: URL) throws -> String {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, values.fileSize == bytes else {
            throw ModFailure(.download)
        }
        if let provider {
            // GameBanana publishes MD5, not SHA-256. Use it only as a transport
            // check against the public file response. Pin SHA-256 on first use.
            guard source == .gamebanana, provider.url == url, provider.bytes == bytes else { throw ModFailure(.unsafe) }
            var checksum = Insecure.MD5()
            var hash = SHA256()
            try ModArchive.read(file, limit: bytes) {
                hash.update(data: $0)
                checksum.update(data: $0)
            }
            let actual = hash.finalize().map { String(format: "%02x", $0) }.joined()
            guard checksum.finalize().map({ String(format: "%02x", $0) }).joined() == provider.checksum,
                  digest.isEmpty || digest == actual else { throw ModFailure(.download) }
            return actual
        }
        guard ModDirectory.validSHA(digest), try CoreHash.sha256File(file, limit: bytes) == digest
        else { throw ModFailure(.download) }
        return digest
    }

    @discardableResult func read(_ destination: URL, progress: @escaping ModProgress.Report) async throws -> String {
        let (stream, completion) = AsyncThrowingStream<Void, Error>.makeStream()
        let delegate = ModDownload(name: name, size: bytes, source: source, file: destination,
                                   report: progress, completion: completion)
        let config = ModHTTP.configuration()
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 180
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        try Task.checkCancellation()
        progress(.init(name: name, received: 0, expected: Int64(bytes)))
        let task = session.downloadTask(with: url)
        try await withTaskCancellationHandler {
            task.resume()
            for try await _ in stream {}
        } onCancel: { task.cancel() }
        try Task.checkCancellation()
        let sha = try verify(destination)
        progress(.init(name: name, received: Int64(bytes), expected: Int64(bytes)))
        return sha
    }
}

/// Isolated from inventory, user downloads, compatibility receipts and Guest backups.
struct ModArchiveCache: Sendable {
    private static let owner = "com.lsjop.hd2fx.mod-cache-sha256"
    let root: URL
    init(root: URL = ModLocalStore.file("Downloads", cache: true)) { self.root = root }

    private func location(_ transfer: ModTransfer) throws -> URL {
        guard ModDirectory.validSHA(transfer.digest), transfer.nativeBinary || ModArchive.containerSuffix("file." + transfer.suffix) == transfer.suffix
        else { throw ModFailure(.unsafe) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        guard try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
              root.resolvingSymlinksInPath().standardizedFileURL.path == root.standardizedFileURL.path
        else { throw ModFailure(.unsafe) }
        return root.appending(path: transfer.digest + "." + transfer.suffix)
    }

    func hit(_ transfer: ModTransfer) -> URL? {
        guard let file = try? location(transfer), (try? transfer.verify(file)) != nil else { return nil }
        return file
    }

    func store(_ file: URL, for transfer: ModTransfer) throws {
        let final = try location(transfer)
        let temporary = root.appending(path: UUID().uuidString)
        try FileManager.default.copyItem(at: file, to: temporary)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try transfer.verify(temporary)
        // A corrupt cache entry still belongs to us. On volumes without
        // extended attributes cleanup requires the actual digest instead.
        _ = transfer.digest.withCString { setxattr(temporary.path, Self.owner, $0, 64, 0, XATTR_NOFOLLOW) }
        if FileManager.default.fileExists(atPath: final.path) {
            let values = try final.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else { throw ModFailure(.unsafe) }
        }
        guard rename(temporary.path, final.path) == 0 else { throw ModFailure(.space) }
    }

    @discardableResult func measure(clear: Bool = false) throws -> Int {
        try usage(clear: clear).bytes
    }

    func usage(clear: Bool) throws -> ModCacheUsage {
        try ModCacheUsage.inspect(root, clear: clear) { name in
            guard let suffix = name.hasSuffix(".bin") ? "bin" : ModArchive.containerSuffix(name) else { return false }
            return ModDirectory.validSHA(String(name.dropLast(suffix.count + 1)))
        } owned: { url, bytes in
            let digest = url.pathExtension == "bin" ? url.deletingPathExtension().lastPathComponent : ModArchive.baseName(url)
            var marker = [UInt8](repeating: 0, count: 64)
            let count = getxattr(url.path, Self.owner, &marker, 64, 0, XATTR_NOFOLLOW)
            return (count == 64 && String(decoding: marker, as: UTF8.self) == digest) ||
                (try? CoreHash.sha256File(url, limit: bytes)) == digest
        }
    }
}

extension ModGuestService {
    func cacheBytes(clear: Bool = false) throws -> Int { try downloads.measure(clear: clear) }

    func addingDependency(to input: ModImport?, catalog: ModCatalog, wanted: Set<String>,
                          progress: @escaping ModProgress.Report = { _ in }) async throws -> ModImport {
        guard !wanted.isEmpty, wanted.allSatisfy({ catalog[$0]?.component == true }) else { throw ModFailure(.catalog) }
        let local = wanted.filter { catalog[$0]?.bundled == true }
        var parts = try local.sorted().map { try bundled($0, catalog: catalog) }
        let signed = wanted.filter { catalog[$0]?.role == "signedSupport" }
        for id in signed.sorted() {
            guard let entry = catalog[id], entry.official, let url = entry.download,
                  let size = entry.archiveBytes, let sha = entry.packageSHA else { throw ModFailure(.catalog) }
            let transfer = ModTransfer(id: id, name: entry.name, version: entry.version,
                                       source: .github, url: url, bytes: size, digest: sha)
            parts.append(try await download(transfer, progress: progress) { file in
                let batch = try ModImporter.analyze([file], catalog: catalog)
                guard batch.packages.count == 1, batch.packages.first?.files == entry.files,
                      batch.packages.first?.id == id else { throw ModFailure(.version) }
                return batch
            })
        }
        let remote = wanted.subtracting(local).subtracting(signed)
        if !remote.isEmpty {
            let included: Set<String> = ["mdl3", "hub"]
            guard remote.isSubset(of: included), let spec = catalog["mdl3"], let url = spec.download,
                  let bytes = spec.downloadBytes, (1...(64 << 20)).contains(bytes),
                  let digest = spec.packageSHA, ModDirectory.validSHA(digest),
                  ModDirectory.acceptsDownload(url, source: spec.source, platform: .github)
            else { throw ModFailure(.catalog) }
            // One logical download per shared archive. A Data Hub-only request
            // should not be logged as a new download of the installed loader.
            let requested = remote == ["hub"] ? (catalog["hub"] ?? spec) : spec
            let transfer = ModTransfer(id: requested.id, name: requested.name, version: requested.version, source: .github,
                                       url: url, bytes: bytes, digest: digest)
            let dependency = try await download(transfer, progress: progress) { file in
                let batch = try ModImporter.analyze([file], catalog: catalog, excluding: included.subtracting(remote))
                guard Set(batch.packages.map(\.id)) == remote,
                      batch.packages.allSatisfy({ $0.version == catalog[$0.id]?.version }) else {
                    throw ModFailure(.version)
                }
                return batch
            }
            parts.append(dependency)
        }
        if let input { parts.append(input) }
        return try ModImport.join(parts)
    }

    func online(_ listing: ModListing, catalog: ModCatalog, build: String?,
                progress: @escaping ModProgress.Report) async throws -> ModImport {
        guard listing.canDownload(catalog: catalog, build: build), let url = listing.downloadURL ?? listing.providerFile?.url,
              let bytes = listing.fileSize ?? listing.providerFile?.bytes else { throw ModFailure(.version) }
        var digest = listing.sha256 ?? ""
        if digest.isEmpty, let provider = listing.providerFile {
            let events = await history.current().events
            digest = events.first {
                $0.source == .gamebanana && $0.modID == listing.id && $0.providerFileID == provider.file &&
                    $0.providerChecksum == provider.checksum && $0.bytes == bytes && $0.archiveSHA256 != nil
            }?.archiveSHA256 ?? ""
        }
        let transfer = ModTransfer(id: listing.id, name: listing.name, version: listing.version, source: listing.platform,
                                   url: url, bytes: bytes, digest: digest, provider: listing.providerFile,
                                   sourceIdentity: listing.sourceIdentity)
        return try await download(transfer, progress: progress) { file in
            try ModImporter.online(file, listing: listing, catalog: catalog)
        }
    }

    private func download(_ original: ModTransfer, progress: @escaping ModProgress.Report,
                          analyze: (URL) throws -> ModImport) async throws -> ModImport {
        var transfer = original
        let token = UUID()
        func receipt(_ outcome: ModHistory.Download, batch: ModImport? = nil) -> ModHistory.Event {
            let item = batch?.packages.count == 1 ? batch?.packages.first : nil
            return .init(id: token, modID: transfer.id, name: transfer.name, version: transfer.version,
                  source: transfer.source, bytes: transfer.bytes, date: Date(), download: outcome,
                  packages: batch?.packages.map(\.id) ?? [], archiveSHA256: batch == nil ? nil : transfer.digest,
                  providerFileID: transfer.provider?.file, providerChecksum: transfer.provider?.checksum,
                  contentSHA256: batch?.contents.count == 1 ? batch?.contents.first : nil,
                  sourceIdentity: transfer.sourceIdentity, requirements: item?.requires,
                  gameBuild: item.flatMap { batch?.targets[$0.id] })
        }
        do {
            let scratch: ModScratch?
            let file: URL
            if let hit = downloads.hit(transfer) {
                scratch = nil
                file = hit
            } else {
                let folder = try ModScratch()
                scratch = folder
                try folder.checkSpace(Int64(transfer.bytes))
                file = folder.directory.appendingPathComponent("author." + transfer.suffix)
                transfer.digest = try await transfer.read(file, progress: progress)
            }
            defer { withExtendedLifetime(scratch) {} }
            try Task.checkCancellation()
            let outcome: ModHistory.Download = scratch == nil ? .cached : .verified
            var result: ModImport
            do { result = try analyze(file) }
            catch var review as ModVariantReview {
                try Task.checkCancellation()
                if scratch != nil { try downloads.store(file, for: transfer) }
                try Task.checkCancellation()
                for index in review.batch.rows[0].choices.indices {
                    review.batch.rows[0].choices[index].payload.downloadIDs.insert(token)
                }
                var event = receipt(outcome, batch: review.batch.rows[0].choices[0].payload)
                // The archive covers all options, not a particular variant.
                event.contentSHA256 = nil
                await history.record(event)
                throw review
            }
            try Task.checkCancellation()
            if scratch != nil { try downloads.store(file, for: transfer) }
            try Task.checkCancellation()
            result.downloadIDs.insert(token)
            await history.record(receipt(outcome, batch: result))
            return result
        } catch let review as ModVariantReview { throw review }
        catch {
            let cancelled = Task.isCancelled || error is CancellationError
            await history.record(receipt(cancelled ? .cancelled : .failed))
            if cancelled { throw CancellationError() }
            if let failure = error as? ModFailure { throw failure }
            throw ModFailure(.download)
        }
    }
}

struct ModVariantReview: Error {
    var batch: ModBatch
}

extension ModImporter {
    static func online(_ file: URL, listing: ModListing, catalog: ModCatalog) throws -> ModImport {
        var batch: ModImport
        do { batch = try analyze([file], catalog: catalog) }
        catch let failure as ModFailure where failure.code == .options && catalog[listing.id] == nil {
            // Only a single unambiguous family of mutually exclusive options
            // can inherit the online ID. Never choose a variant silently.
            var reader = ModBatchReader(catalog: catalog)
            var variants = try reader.read([file])
            guard variants.rows.count == 1, variants.rows[0].choices.count > 1,
                  variants.rows[0].invalid == nil else { throw failure }
            for index in variants.rows[0].choices.indices {
                var choice = variants.rows[0].choices[index]
                choice.payload = try associate(choice.payload, listing: listing, catalog: catalog)
                variants.rows[0].choices[index] = choice
            }
            variants.rows[0].source = listing.name
            throw ModVariantReview(batch: variants)
        }
        return try associate(batch, listing: listing, catalog: catalog)
    }

    private static func associate(_ input: ModImport, listing: ModListing, catalog: ModCatalog) throws -> ModImport {
        var batch = input
        guard batch.packages.count == 1, var package = batch.packages.first else { throw ModFailure(.unsupported) }
        guard listing.contentSHA256.map({ $0 == batch.contents.first }) != false,
              listing.fileSHA256.map({ $0.sorted() == package.files.map(\.sha).sorted() }) != false else {
            throw ModFailure(.version, listing.name)
        }
        if let entry = catalog[listing.id] {
            guard entry.role == "online", package.id == entry.id, package.version == listing.version else {
                throw ModFailure(.version)
            }
        } else {
            // A mutable directory may associate only data patches already
            // accepted by the local type allowlist. Never relabel a plugin.
            if let declared = batch.localIdentity?.declaredVersion, !listing.version.isEmpty,
               declared != listing.version && ModVersion.label(declared) != ModVersion.label(listing.version) {
                throw ModFailure(.version, listing.name)
            }
            guard package.id.hasPrefix("asset-") else { throw ModFailure(.version) }
            let declared = package.requires ?? [:]
            guard declared.allSatisfy({ catalog[$0.key]?.component == true && catalog[$0.key]?.version == $0.value &&
                (listing.dependencies[$0.key] == nil || listing.dependencies[$0.key] == $0.value)
            }) else { throw ModFailure(.version) }
            let resources = batch.resources.removeValue(forKey: package.id)
            package.id = listing.key
            batch.resources[package.id] = resources
            package.name = listing.name
            package.author = listing.author
            if !listing.version.isEmpty { package.version = listing.version }
            if listing.category != "unknown" { package.category = listing.category }
            package.requires = listing.dependencies.merging(declared) { existing, _ in existing }
            batch.packages[0] = package
        }
        batch.targets[package.id] = listing.gameBuild
        return batch
    }
}

extension ModGuestService {
    /// Stage every selected replacement into the existing preview. Nothing
    /// touches the game until the user confirms the entire validated batch.
    func updates(_ changes: [ModUpdate], catalog: ModCatalog, build: String,
                 progress: @escaping ModProgress.Report) async throws -> ModImport {
        guard !changes.isEmpty, changes.count <= 32, changes.allSatisfy(\.canStage) else { throw ModFailure(.version) }
        var imports = [ModImport]()
        let shared = Set(changes.filter { $0.offer.entry.component }.map(\.id))
        if !shared.isEmpty {
            imports.append(try await addingDependency(to: nil, catalog: catalog, wanted: shared, progress: progress))
        }
        for change in changes where !change.offer.entry.component {
            try Task.checkCancellation()
            if change.offer.entry.bundled { imports.append(try bundled(change.id, catalog: catalog)) }
            else if let listing = change.offer.listing {
                imports.append(try await online(listing, catalog: catalog, build: build, progress: progress))
            } else { throw ModFailure(.unsupported) }
        }
        return try ModImport.join(imports)
    }
}

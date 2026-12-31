import Foundation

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
        guard let url = request.url, url.scheme == "https", url.port == nil, url.user == nil, url.password == nil,
              (source == .github && url.host == "release-assets.githubusercontent.com") ||
              (source == .gamebanana && url.host == "files.gamebanana.com")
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
    let digest: String

    func verify(_ file: URL) throws {
        guard (try file.resourceValues(forKeys: [.fileSizeKey])).fileSize == bytes,
              try CoreHash.sha256File(file, limit: bytes) == digest else { throw ModFailure(.download) }
    }

    func read(_ destination: URL, progress: @escaping ModProgress.Report) async throws {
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
        try verify(destination)
        progress(.init(name: name, received: Int64(bytes), expected: Int64(bytes)))
    }
}

extension ModGuestService {
    func addingDependency(to input: ModImport?, catalog: ModCatalog, wanted: Set<String>,
                          progress: @escaping ModProgress.Report = { _ in }) async throws -> ModImport {
        guard !wanted.isEmpty, wanted.allSatisfy({ catalog[$0]?.component == true }) else { throw ModFailure(.catalog) }
        let local = wanted.filter { catalog[$0]?.bundled == true }
        var parts = try local.sorted().map { try bundled($0, catalog: catalog) }
        let remote = wanted.subtracting(local)
        if !remote.isEmpty {
            let included: Set<String> = ["mdl3", "hub"]
            guard remote.isSubset(of: included), let spec = catalog["mdl3"], let url = spec.download,
                  let bytes = spec.downloadBytes, (1...(64 << 20)).contains(bytes),
                  let digest = spec.packageSHA, ModDirectory.validSHA(digest),
                  ModDirectory.acceptsDownload(url, source: spec.source, platform: .github)
            else { throw ModFailure(.catalog) }
            let transfer = ModTransfer(id: spec.id, name: spec.name, version: spec.version, source: .github,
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
        guard listing.canDownload(catalog: catalog, build: build), let url = listing.downloadURL,
              let bytes = listing.fileSize, let digest = listing.sha256 else { throw ModFailure(.version) }
        let transfer = ModTransfer(id: listing.id, name: listing.name, version: listing.version, source: listing.platform,
                                   url: url, bytes: bytes, digest: digest)
        return try await download(transfer, progress: progress) { file in
            try ModImporter.online(file, listing: listing, catalog: catalog)
        }
    }

    private func download(_ transfer: ModTransfer, progress: @escaping ModProgress.Report,
                          analyze: (URL) throws -> ModImport) async throws -> ModImport {
        let token = UUID()
        func receipt(_ outcome: ModHistory.Download, packages: [String] = []) -> ModHistory.Event {
            .init(id: token, modID: transfer.id, name: transfer.name, version: transfer.version,
                  source: transfer.source, bytes: transfer.bytes, date: Date(), download: outcome, packages: packages)
        }
        do {
            let scratch = try ModScratch()
            try scratch.checkSpace(Int64(transfer.bytes))
            let file = scratch.directory.appendingPathComponent("author.zip")
            try await transfer.read(file, progress: progress)
            try Task.checkCancellation()
            var batch = try withExtendedLifetime(scratch) { try analyze(file) }
            try Task.checkCancellation()
            batch.downloadIDs.insert(token)
            await history.record(receipt(.verified, packages: batch.packages.map(\.id)))
            return batch
        } catch {
            let cancelled = Task.isCancelled || error is CancellationError
            await history.record(receipt(cancelled ? .cancelled : .failed))
            if cancelled { throw CancellationError() }
            if let failure = error as? ModFailure { throw failure }
            throw ModFailure(.download)
        }
    }
}

extension ModImporter {
    static func online(_ file: URL, listing: ModListing, catalog: ModCatalog) throws -> ModImport {
        var batch = try analyze([file], catalog: catalog)
        guard batch.packages.count == 1, var package = batch.packages.first else { throw ModFailure(.unsupported) }
        if let entry = catalog[listing.id] {
            guard entry.role == "online", package.id == entry.id, package.version == listing.version else {
                throw ModFailure(.version)
            }
        } else {
            // A mutable directory may associate only data patches already
            // accepted by the local type allowlist. Never relabel a plugin.
            guard package.id.hasPrefix("asset-"), (package.requires ?? [:]).allSatisfy({
                listing.dependencies[$0.key] == $0.value
            }) else { throw ModFailure(.version) }
            package.id = listing.key
            package.name = listing.name
            package.author = listing.author
            package.version = listing.version
            package.category = listing.category
            package.requires = listing.dependencies
            batch.packages[0] = package
        }
        batch.targets[package.id] = listing.gameBuild
        return batch
    }
}

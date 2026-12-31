import Foundation

/// Pinned public author asset, deliberately separate from the Stable and Beta
/// updater allowlists. No account, API key, web session or automatic refresh.
private final class ModDownload: NSObject, URLSessionDownloadDelegate {
    let size: Int64
    init(size: Int) { self.size = Int64(size) }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, url.scheme == "https", url.port == nil, url.user == nil, url.password == nil,
              url.host == "release-assets.githubusercontent.com" else { completionHandler(nil); return }
        completionHandler(URLRequest(url: url))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > size || totalBytesExpectedToWrite > size { downloadTask.cancel() }
    }
}

extension ModGuestService {
    func addingDependency(to input: ModImport?, catalog: ModCatalog, wanted: Set<String>) async throws -> ModImport {
        guard !wanted.isEmpty, wanted.allSatisfy({ catalog[$0]?.component == true }) else { throw ModFailure(.catalog) }
        let local = wanted.filter { catalog[$0]?.bundled == true }
        var parts = try local.sorted().map { try bundled($0, catalog: catalog) }
        let remote = wanted.subtracting(local)
        if !remote.isEmpty { parts.append(try await download(catalog: catalog, wanted: remote)) }
        if let input { parts.append(input) }
        return try ModImport.join(parts)
    }

    private func download(catalog: ModCatalog, wanted: Set<String>) async throws -> ModImport {
        let id = "mdl3"
        let included: Set<String> = ["mdl3", "hub"]
        guard !wanted.isEmpty, wanted.isSubset(of: included),
              let spec = catalog[id], let url = spec.download, let bytes = spec.downloadBytes,
              (1...64 << 20).contains(bytes), let digest = spec.packageSHA else { throw ModFailure(.catalog) }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 180
        let session = URLSession(configuration: config, delegate: ModDownload(size: bytes), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (file, response) = try await session.download(from: url)
            defer { try? FileManager.default.removeItem(at: file) }
            try Task.checkCancellation()
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  (try file.resourceValues(forKeys: [.fileSizeKey])).fileSize == bytes,
                  try CoreHash.sha256File(file, limit: bytes) == digest else { throw ModFailure(.download) }
            let scratch = try ModScratch()
            let zip = scratch.directory.appendingPathComponent("author.zip")
            try FileManager.default.moveItem(at: file, to: zip)
            let dependency = try withExtendedLifetime(scratch) {
                try ModImporter.analyze([zip], catalog: catalog, excluding: included.subtracting(wanted))
            }
            guard Set(dependency.packages.map(\.id)) == wanted,
                  dependency.packages.allSatisfy({ $0.version == catalog[$0.id]?.version }) else {
                throw ModFailure(.version)
            }
            return dependency
        } catch is CancellationError { throw CancellationError() }
        catch {
            try Task.checkCancellation()
            if let failure = error as? ModFailure, failure.code == .space { throw failure }
            throw ModFailure(.download)
        }
    }
}

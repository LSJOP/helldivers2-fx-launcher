import Foundation

struct ModResponse: Sendable {
    let status: Int
    let body: Data
    var etag: String?
    var modified: String?
    var retryAt: Date?
}

protocol ModFeedTransport: Sendable {
    func request(_ url: URL, etag: String?, modified: String?) async throws -> ModResponse
}

private final class NoFeedRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct ModHTTP: ModFeedTransport {
    static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 22
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.8.1"
        config.httpAdditionalHeaders = ["User-Agent": "HELLDIVERS2-FX-Launcher/\(version) (+https://github.com/LSJOP/helldivers2-fx-launcher)"]
        return config
    }

    static func limit(_ response: HTTPURLResponse, now: Date) -> Date? {
        var until: Date?
        if let retry = response.value(forHTTPHeaderField: "Retry-After") {
            if let seconds = Int(retry), seconds >= 0 {
                until = now.addingTimeInterval(TimeInterval(seconds))
            } else {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss z"
                until = formatter.date(from: retry)
            }
        }
        if response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0",
           let raw = response.value(forHTTPHeaderField: "X-RateLimit-Reset"), let epoch = Int(raw) {
            until = max(until ?? now, Date(timeIntervalSince1970: TimeInterval(epoch)))
        }
        if [403, 429].contains(response.statusCode) {
            until = max(until ?? now, now.addingTimeInterval(60))
        }
        return until
    }

    func request(_ url: URL, etag: String?, modified: String?) async throws -> ModResponse {
        guard ModDirectory.safe(url) else { throw ModFailure(.unsafe) }
        var request = URLRequest(url: url)
        request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        request.setValue(modified, forHTTPHeaderField: "If-Modified-Since")
        if url.host == "api.github.com" { request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept") }
        let session = URLSession(configuration: Self.configuration(), delegate: NoFeedRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (stream, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw ModFailure(.download) }
        var body = Data()
        if http.statusCode == 200 {
            let maxBytes = 1 << 20
            guard http.expectedContentLength <= maxBytes else { throw ModFailure(.large) }
            body.reserveCapacity(Int(max(0, http.expectedContentLength)))
            for try await byte in stream {
                if body.count.isMultiple(of: 8192) { try Task.checkCancellation() }
                guard body.count < maxBytes else { throw ModFailure(.large) }
                body.append(byte)
            }
        }
        return ModResponse(status: http.statusCode, body: body, etag: http.value(forHTTPHeaderField: "ETag"),
            modified: http.value(forHTTPHeaderField: "Last-Modified"), retryAt: Self.limit(http, now: Date()))
    }
}

enum ModLocalStore {
    static func file(_ name: String, cache: Bool = false) -> URL {
        let root = cache ? URL.cachesDirectory : URL.applicationSupportDirectory
        return root.appending(path: Bundle.main.bundleIdentifier ?? "HD2FX", directoryHint: .isDirectory)
            .appending(path: "Mods", directoryHint: .isDirectory).appending(path: name)
    }

    static func read<T: Decodable>(_ file: URL, limit: Int, as: T.Type) throws -> T {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
        guard values.isSymbolicLink != true, values.isRegularFile == true,
              let size = values.fileSize, (1...limit).contains(size) else { throw ModFailure(.damaged) }
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: file))
    }

    static func save<T: Encodable>(_ value: T, to file: URL) throws {
        let parent = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        guard try parent.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw ModFailure(.unsafe)
        }
        try JSONEncoder().encode(value).write(to: file, options: .atomic)
    }
}

struct ModFeed: Sendable {
    let key: String
    let address: String
    var batchQuery: (@Sendable ([ModFeedBatch]) -> String?)? = nil
    let parse: @Sendable (Data, ModCatalog) throws -> ModFeedBatch
    static let directory = Self(key: "directory-v1", address: ModDirectory.endpoint) { try .curated($0, $1) }
}

struct ModFeedSnapshot: Sendable {
    var batches: [ModFeedBatch] = []
    var failed: Set<String> = []
    var lastSuccess: Date?
    var manualAvailable: Date = .distantPast
    var nextAutomatic: Date = .distantPast
    var writeFailed = false
}

/// There is one in-flight refresh for the launcher. Adapters are independent
/// and execute sequentially. A rejected response cannot evict a good record.
actor ModRefresh {
    static let interval: TimeInterval = 12 * 3600
    static let cooldown: TimeInterval = 60
    private struct Entry: Codable {
        var data: Data?
        var etag, modified, address: String?
        var success, attempt: Date?
        var failed = false
    }
    private struct Cache: Codable {
        var records: [String: Entry] = [:]
        var nextManual = Date.distantPast
        var limits: [String: Date] = [:]
    }
    private let feeds: [ModFeed]
    private let client: any ModFeedTransport
    private let file: URL
    private var cache = Cache()
    private var valid: [String: ModFeedBatch] = [:]
    private var loaded = false
    private var writingFailed = false
    private(set) var running = false

    init(feeds: [ModFeed], file: URL = ModLocalStore.file("feeds-v1.json", cache: true),
         client: any ModFeedTransport = ModHTTP()) {
        self.feeds = feeds
        self.file = file
        self.client = client
    }

    func current(catalog: ModCatalog, now: Date = Date()) -> ModFeedSnapshot {
        if !loaded {
            loaded = true
            cache = (try? ModLocalStore.read(file, limit: 12 << 20, as: Cache.self)) ?? Cache()
            for feed in feeds {
                guard let record = cache.records[feed.key] else { continue }
                if let data = record.data, let parsed = try? feed.parse(data, catalog) {
                    valid[feed.key] = parsed
                } else if record.data != nil || record.success != nil {
                    cache.records.removeValue(forKey: feed.key)
                }
            }
        }
        // Changing the system clock must not leave a refresh disabled forever.
        if cache.nextManual.timeIntervalSince(now) > Self.cooldown + 1 { cache.nextManual = now }
        var snapshot = ModFeedSnapshot(manualAvailable: cache.nextManual, nextAutomatic: .distantFuture,
                                       writeFailed: writingFailed)
        for feed in feeds {
            if let batch = valid[feed.key] { snapshot.batches.append(batch) }
            let entry = cache.records[feed.key]
            if entry?.failed == true { snapshot.failed.insert(feed.key) }
            if let date = entry?.success, date > (snapshot.lastSuccess ?? .distantPast) { snapshot.lastSuccess = date }
            snapshot.nextAutomatic = min(snapshot.nextAutomatic, due(feed, now: now))
        }
        return snapshot
    }

    private func due(_ feed: ModFeed, now: Date) -> Date {
        let attempted = cache.records[feed.key]?.attempt ?? .distantPast
        let next = attempted > now.addingTimeInterval(5) ? now : attempted.addingTimeInterval(Self.interval)
        let host = URL(string: feed.address)?.host ?? ""
        return max(next, cache.limits[host] ?? .distantPast)
    }

    private func save() {
        do { try ModLocalStore.save(cache, to: file); writingFailed = false }
        catch { writingFailed = true }
    }

    func refresh(catalog: ModCatalog, manual: Bool, now: Date = Date()) async -> ModFeedSnapshot {
        let before = current(catalog: catalog, now: now)
        guard !running, !Task.isCancelled, manual ? before.manualAvailable <= now : before.nextAutomatic <= now
        else { return before }
        running = true
        defer { running = false }
        if manual {
            cache.nextManual = now.addingTimeInterval(Self.cooldown)
            save()
        }
        for feed in feeds {
            if Task.isCancelled { break }
            guard let host = URL(string: feed.address)?.host,
                  (cache.limits[host] ?? .distantPast) <= now, manual || due(feed, now: now) <= now else { continue }
            var record = cache.records[feed.key] ?? Entry()
            do {
                var address = feed.address
                if let query = feed.batchQuery {
                    guard let suffix = query(feeds.compactMap { valid[$0.key] }) else {
                        // An empty index needs no detail request.
                        cache.records[feed.key] = Entry(attempt: now)
                        valid.removeValue(forKey: feed.key)
                        continue
                    }
                    address += suffix
                }
                guard let url = URL(string: address), url.host == host else { throw ModFailure(.unsafe) }
                let same = record.address == address
                let result = try await client.request(url, etag: same ? record.etag : nil,
                                                       modified: same ? record.modified : nil)
                try Task.checkCancellation()
                if let retryAt = result.retryAt, retryAt > now {
                    cache.limits[host] = retryAt
                }
                switch result.status {
                case 304 where same && record.data != nil && valid[feed.key] != nil:
                    record.etag = result.etag ?? record.etag
                    record.modified = result.modified ?? record.modified
                case 200:
                    guard result.body.count <= 1 << 20 else { throw ModFailure(.large) }
                    let parsed = try feed.parse(result.body, catalog)
                    if let old = valid[feed.key]?.revision, let new = parsed.revision, new < old {
                        throw ModFailure(.stale)
                    }
                    valid[feed.key] = parsed
                    record.data = result.body
                    record.address = address
                    record.etag = result.etag
                    record.modified = result.modified
                default: throw ModFailure(.download)
                }
                record.success = now
                record.failed = false
            } catch {
                if Task.isCancelled { break }
                record.failed = true
            }
            record.attempt = now
            cache.records[feed.key] = record
        }
        save()
        return current(catalog: catalog, now: now)
    }
}

import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Untrusted media metadata is optional. A bad URL never invalidates the MOD,
/// the install inventory or any of the compatibility observations.
enum ModImages {
    static func approved(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value, encodingInvalidCharacters: false),
              ModDirectory.safe(url), url.fragment == nil, url.query == nil,
              ["jpg", "jpeg", "webp", "png"].contains(url.pathExtension.lowercased()),
              !url.path(percentEncoded: true).lowercased().contains("%2f"),
              !url.path(percentEncoded: true).lowercased().contains("%2e") else { return nil }
        switch url.host {
        case "raw.githubusercontent.com":
            guard url.pathComponents.count >= 5 else { return nil }
        case "images.gamebanana.com":
            guard url.path.wholeMatch(of: #/\/img\/ss\/mods\/[A-Za-z0-9_-]{1,96}\.(jpg|jpeg|png|webp)/#) != nil else { return nil }
        case "staticdelivery.nexusmods.com":
            guard url.path.hasPrefix("/mods/") else { return nil }
        case "user-images.githubusercontent.com", "media.githubusercontent.com": break
        default: return nil
        }
        return url
    }

    static func decode(_ bytes: Data, pixels: Int) -> CGImage? {
        guard !bytes.isEmpty, bytes.count <= ModImageCache.limit,
              let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetStatus(source) == .statusComplete, CGImageSourceGetCount(source) == 1,
              let type = CGImageSourceGetType(source) as String?,
              [UTType.png, UTType.jpeg, UTType.webP].map(\.identifier).contains(type),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              (1...8192).contains(w), (1...8192).contains(h), w * h <= 32_000_000 else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(pixels, 2560, max(w, h))
        ] as CFDictionary)
    }
}

extension ModListing {
    var thumbnail: URL? {
        ModImages.approved(thumbnailURL) ?? ModImages.approved(coverURL) ?? ModImages.approved(cover)
            ?? (previewImages ?? []).lazy.compactMap(ModImages.approved).first
    }
    var images: [URL] {
        var seen = Set<URL>()
        let gallery = ([coverURL] + (previewImages ?? []).prefix(10).map(Optional.some))
            .compactMap(ModImages.approved).filter { seen.insert($0).inserted }
        return gallery.isEmpty ? [thumbnail].compactMap { $0 } : gallery
    }
    var imageRevision: String {
        [imageVersion, imageUpdatedAt].compactMap { $0 }.joined(separator: "|")
    }
}

protocol ModImageTransport: Sendable {
    func fetch(_ url: URL, etag: String?, modified: String?) async throws -> ModResponse
}

private final class ModImageHTTP: NSObject, URLSessionTaskDelegate, ModImageTransport {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func fetch(_ url: URL, etag: String?, modified: String?) async throws -> ModResponse {
        guard ModImages.approved(url.absoluteString) == url else { throw ModFailure(.unsafe) }
        let session = URLSession(configuration: ModHTTP.configuration(), delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("image/png, image/jpeg, image/webp", forHTTPHeaderField: "Accept")
        request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        request.setValue(modified, forHTTPHeaderField: "If-Modified-Since")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw ModFailure(.download) }
        guard http.statusCode == 200 else {
            return ModResponse(status: http.statusCode, body: Data(), retryAt: ModHTTP.limit(http, now: Date()))
        }
        guard ["image/jpeg", "image/png", "image/webp"].contains(http.mimeType),
              http.expectedContentLength <= ModImageCache.limit else { throw ModFailure(.invalid) }
        var body = Data()
        for try await byte in bytes {
            guard body.count < ModImageCache.limit else { throw ModFailure(.large) }
            body.append(byte)
        }
        return ModResponse(status: 200, body: body, etag: http.value(forHTTPHeaderField: "ETag"),
                           modified: http.value(forHTTPHeaderField: "Last-Modified"), retryAt: ModHTTP.limit(http, now: Date()))
    }
}

/// One flight per URL and one atomic record per validated image. A directory
/// revision revalidates visible images only. Full-size images are requested by the viewer.
actor ModImageCache {
    static let shared = ModImageCache()
    static let limit = 8 << 20
    private struct Cached: Codable {
        let data: Data
        var etag, modified: String?
        var revision: String
        var checked: Date
    }
    private final class Box {
        let value: Cached
        init(_ value: Cached) { self.value = value }
    }
    private let root: URL
    private let client: any ModImageTransport
    private let memory = NSCache<NSString, Box>()
    private var requests: [URL: Task<Cached?, Never>] = [:]
    private var blocked = false
    private var hold: [String: Date] = [:]
    private var attempted: [URL: Date] = [:]

    init(root: URL = ModLocalStore.file("Artwork", cache: true), client: (any ModImageTransport)? = nil) {
        self.root = root
        self.client = client ?? ModImageHTTP()
        memory.totalCostLimit = 24 << 20
        memory.countLimit = 48
    }

    func pause(_ value: Bool) {
        blocked = value
        if value { for task in requests.values { task.cancel() } }
    }

    private func read(_ key: String) -> Cached? {
        if let copy = memory.object(forKey: key as NSString) { return copy.value }
        guard let value = try? ModLocalStore.read(root.appending(path: key), limit: 12 << 20, as: Cached.self),
              ModImages.decode(value.data, pixels: 32) != nil else { return nil }
        memory.setObject(Box(value), forKey: key as NSString, cost: value.data.count)
        return value
    }

    private func save(_ value: Cached, key: String) {
        memory.setObject(Box(value), forKey: key as NSString, cost: value.data.count)
        try? ModLocalStore.save(value, to: root.appending(path: key))
    }

    func image(_ url: URL, revision: String, sync: Date?, pixels: Int, online: Bool,
               fallbackKey: String? = nil) async -> CGImage? {
        guard ModImages.approved(url.absoluteString) == url else { return nil }
        let key = CoreHash.sha256(Data(url.absoluteString.utf8))
        let fallback = fallbackKey.map { "last-" + CoreHash.sha256(Data($0.utf8)) }
        let previous = read(key)
        let changed = previous?.revision != revision
        // A versioned, immutable CDN object without HTTP validators can
        // reuse its bytes until its URL, imageVersion or imageUpdatedAt changes.
        let canRevalidate = previous?.etag != nil || previous?.modified != nil || revision.isEmpty
        let stale = canRevalidate && (previous?.checked ?? .distantPast) < (sync ?? .distantPast)
        let now = Date()
        var best = previous
        if online, !blocked, !Task.isCancelled, changed || stale || previous == nil,
           (hold[url.host ?? ""] ?? .distantPast) < now,
           (attempted[url] ?? .distantPast) < now || requests[url] != nil {
            if let task = requests[url] { best = await task.value ?? previous }
            else {
                let task = Task { await self.fetch(url, previous: previous, revision: revision, now: now, key: key) }
                requests[url] = task
                best = await task.value ?? previous
                requests[url] = nil
            }
        }
        if let fallback {
            if best != nil {
                let link = root.appending(path: fallback)
                if (try? ModLocalStore.read(link, limit: 256, as: String.self)) != key {
                    try? ModLocalStore.save(key, to: link)
                }
            } else if let oldKey = try? ModLocalStore.read(root.appending(path: fallback), limit: 256, as: String.self),
                      ModDirectory.validSHA(oldKey) { best = read(oldKey) }
        }
        guard let best, !Task.isCancelled else { return nil }
        return ModImages.decode(best.data, pixels: pixels)
    }

    private func fetch(_ url: URL, previous: Cached?, revision: String, now: Date, key: String) async -> Cached? {
        do {
            try Task.checkCancellation()
            let response = try await client.fetch(url, etag: previous?.etag, modified: previous?.modified)
            try Task.checkCancellation()
            if let retry = response.retryAt { hold[url.host ?? ""] = retry }
            if response.status == 304, var copy = previous {
                copy.checked = now
                copy.revision = revision
                save(copy, key: key)
                return copy
            }
            guard response.status == 200, ModImages.decode(response.body, pixels: 64) != nil else {
                throw ModFailure(.invalid)
            }
            let value = Cached(data: response.body, etag: response.etag, modified: response.modified,
                               revision: revision, checked: now)
            save(value, key: key)
            attempted.removeValue(forKey: url)
            return value
        } catch {
            if !Task.isCancelled { attempted[url] = now.addingTimeInterval(60) }
            return nil
        }
    }
}

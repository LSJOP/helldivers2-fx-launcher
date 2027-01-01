import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Untrusted media metadata is optional. A bad URL never invalidates the MOD,
/// the install inventory or any of the compatibility observations.
enum ModImages {
    /// Repository-relative media always follows the catalog's existing ref,
    /// including branch names containing slashes. Absolute URLs keep their ref.
    private static let catalogURL = URL(string: ModDirectory.endpoint)?.deletingLastPathComponent()

    private static func resolve(_ value: String) -> URL? {
        if value.hasPrefix("https://") { return URL(string: value, encodingInvalidCharacters: false) }
        var relative = value[...]
        if relative.hasPrefix("./") { relative = relative.dropFirst(2) }
        else if relative.hasPrefix("/") { relative = relative.dropFirst() }
        if relative.hasPrefix("catalog/") { relative = relative.dropFirst("catalog/".count) }
        guard let catalogURL, relative.hasPrefix("images/"),
              !relative.contains(where: { "\\%?#:".contains($0) || $0.isNewline }),
              !relative.split(separator: "/", omittingEmptySubsequences: false)
                .contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return nil }
        return catalogURL.appending(path: String(relative), directoryHint: .notDirectory)
    }

    static func approved(_ value: String?) -> URL? {
        guard let value, value.utf8.count <= 1024, let url = resolve(value),
              ModDirectory.safe(url), url.fragment == nil, url.query == nil,
              ["jpg", "jpeg", "webp", "png"].contains(url.pathExtension.lowercased()),
              !url.path(percentEncoded: true).lowercased().contains("%2f"),
              !url.path(percentEncoded: true).lowercased().contains("%5c"),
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

/// Platform images are references to original screenshots. A license link
/// authorizes no installation or redistribution of the MOD package.
struct ModPlatformPreview: Codable, Sendable {
    enum License: String, Codable, Sendable {
        case by, byND = "by-nd", byNC = "by-nc", byNCND = "by-nc-nd", bySA = "by-sa", byNCSA = "by-nc-sa"
        init?(declaration: String?) {
            guard let declaration, let anchor = declaration.prefix(256).prefixMatch(
                of: #/<a rel="license" href="https?:\/\/creativecommons\.org\/licenses\/([a-z-]+)\/4\.0\/">/#
            ) else { return nil }
            self.init(rawValue: String(anchor.1))
        }
        var title: String { "CC " + rawValue.uppercased() + " 4.0" }
        var link: URL? { URL(string: "https://creativecommons.org/licenses/\(rawValue)/4.0/") }
    }
    let thumbnail: String?
    let originals: [String]
    var license: License?
}

struct ModImageSource: Hashable, Sendable {
    let url: URL
    let revision: String
    var platform = false
}

extension ModListing {
    var thumbnail: URL? { cardImages.first?.url }
    var images: [URL] { galleryImages.map(\.url) }

    private func sources(card: Bool) -> [ModImageSource] {
        let shared = [imageVersion, imageUpdatedAt].compactMap { $0 }.joined(separator: "|")
        var result: [ModImageSource] = []
        var seen = Set<URL>()
        func add(_ value: String?, _ revision: String?, platform: Bool = false) {
            guard let url = ModImages.approved(value), seen.insert(url).inserted else { return }
            let tag = revision.flatMap { $0.utf8.count <= 80 && !$0.isEmpty ? $0 : nil }
            result.append(.init(url: url, revision: tag ?? shared, platform: platform))
        }
        // Once a thumbnail is known, do not issue original-size requests
        // on behalf of the card, even when its CDN is temporarily down.
        if card { add(thumbnailURL, thumbnailVersion) }
        if result.isEmpty {
            add(coverURL, coverVersion)
            if result.isEmpty { add(cover, coverVersion) }
        }
        if !card || result.isEmpty {
            for (i, value) in (previewImages ?? []).prefix(16).enumerated() {
                let tag = previewVersions.flatMap { $0.indices.contains(i) ? $0[i] : nil }
                add(value, tag)
                if card && !result.isEmpty { break }
            }
        }
        if result.isEmpty { add(thumbnailURL, thumbnailVersion) }

        if let preview = platformPreview, usePlatformImages != false {
            // GameBanana uses content-specific filenames. Do not re-fetch a
            // platform thumbnail just because the catalog image changed.
            func addPlatform(_ value: String?) {
                guard let value, ModImages.approved(value)?.host == "images.gamebanana.com" else { return }
                add(value, "gb", platform: true)
            }
            let before = result.count
            if card { addPlatform(preview.thumbnail) }
            if result.count == before {
                for value in preview.originals.prefix(card ? 1 : 16) { addPlatform(value) }
            }
        }
        return result
    }

    var cardImages: [ModImageSource] { sources(card: true) }
    var galleryImages: [ModImageSource] { sources(card: false) }

    var detailImages: [ModImageSource] {
        let gallery = galleryImages
        var result = viewerImages(at: 0)
        if gallery.first?.platform == false, let second = gallery.firstIndex(where: \.platform) {
            result.append(contentsOf: viewerImages(at: second))
        }
        return result
    }

    func galleryIndex(for origin: ModImageSource?) -> Int {
        guard let origin else { return 0 }
        let gallery = galleryImages
        return gallery.firstIndex { $0.url == origin.url } ??
            gallery.firstIndex { $0.platform == origin.platform } ?? 0
    }

    func viewerImages(at index: Int) -> [ModImageSource] {
        let gallery = galleryImages
        guard gallery.indices.contains(index) else { return [] }
        let selected = gallery[index]
        // Only the first image in a set has a corresponding thumbnail.
        // It can still open offline when the original has never been viewed.
        if gallery.firstIndex(where: { $0.platform == selected.platform }) == index,
           let thumb = cardImages.first(where: { $0.platform == selected.platform }), thumb.url != selected.url {
            return [selected, thumb]
        }
        return [selected]
    }

    // Legacy keys continue to work for catalog images. Keep third-party
    // fallbacks separate so an opt-out or a changed author takes effect at once.
    func fallbackKeys(fullIndex: Int?) -> [String] {
        let key = id + (fullIndex.map { "-full-\($0)" } ?? "-thumb")
        guard platformPreview != nil, usePlatformImages != false else { return [key] }
        return [key, key + "|" + originalURL.absoluteString + "|" + (authorURL?.absoluteString ?? author)]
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
        // Raw may serve a binary MIME type for WebP. Still require an allowed
        // extension and a complete, bounded, single-frame ImageIO decode.
        let binaryWebP = url.host == "raw.githubusercontent.com" &&
            url.pathExtension.lowercased() == "webp" && http.mimeType == "application/octet-stream"
        guard binaryWebP || ["image/jpeg", "image/png", "image/webp"].contains(http.mimeType),
              http.expectedContentLength <= ModImageCache.limit else { throw ModFailure(.invalid) }
        var body = Data()
        for try await byte in bytes {
            if body.count.isMultiple(of: 8192) { try Task.checkCancellation() }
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
    struct Photo: Sendable {
        let image: CGImage
        let origin: ModImageSource?
    }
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

    func usage(clear: Bool = false) throws -> ModCacheUsage {
        guard !clear || (!blocked && requests.isEmpty) else { throw ModFailure(.busy) }
        if clear { memory.removeAllObjects() }
        return try ModCacheUsage.inspect(root, clear: clear) { name in
            ModDirectory.validSHA(name.hasPrefix("last-") ? String(name.dropFirst(5)) : name)
        } owned: { url, _ in
            if url.lastPathComponent.hasPrefix("last-") {
                guard let key = try? ModLocalStore.read(url, limit: 256, as: String.self) else { return false }
                return ModDirectory.validSHA(key)
            }
            return (try? ModLocalStore.read(url, limit: 12 << 20, as: Cached.self)) != nil
        }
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
        await image([ModImageSource(url: url, revision: revision)], sync: sync, pixels: pixels, online: online,
                    fallbackKeys: fallbackKey.map { [$0] } ?? [])
    }

    func image(_ candidates: [ModImageSource], sync: Date?, pixels: Int, online: Bool,
               fallbackKeys: [String]) async -> CGImage? {
        await load(candidates, sync: sync, pixels: pixels, online: online, fallbackKeys: fallbackKeys)?.image
    }

    /// Try current catalog images, then an approved provider. Only after
    /// exhausting them use bytes from a failed refresh or an earlier URL.
    func load(_ candidates: [ModImageSource], sync: Date?, pixels: Int, online: Bool,
              fallbackKeys: [String]) async -> Photo? {
        let links = fallbackKeys.map { root.appending(path: "last-" + CoreHash.sha256(Data($0.utf8))) }
        var staleCopy: (Cached, ModImageSource)?
        for candidate in candidates {
            guard !Task.isCancelled else { return nil }
            let url = candidate.url
            guard ModImages.approved(url.absoluteString) == url else { continue }
            let key = CoreHash.sha256(Data(url.absoluteString.utf8))
            let previous = read(key)
            let canRevalidate = previous?.etag != nil || previous?.modified != nil || candidate.revision.isEmpty
            let stale = canRevalidate && (previous?.checked ?? .distantPast) < (sync ?? .distantPast)
            let changed = previous?.revision != candidate.revision
            var best = previous
            if online, !blocked, changed || stale || previous == nil {
                best = await current(candidate, previous: previous, key: key)
                if best == nil, staleCopy == nil, let previous { staleCopy = (previous, candidate) }
            }
            guard let best, !Task.isCancelled, let decoded = ModImages.decode(best.data, pixels: pixels) else { continue }
            let slot = candidate.platform ? 1 : 0
            if links.indices.contains(slot),
               (try? ModLocalStore.read(links[slot], limit: 256, as: String.self)) != key {
                try? ModLocalStore.save(key, to: links[slot])
            }
            return Photo(image: decoded, origin: candidate)
        }
        guard !Task.isCancelled else { return nil }
        if let (copy, origin) = staleCopy, let image = ModImages.decode(copy.data, pixels: pixels) {
            return Photo(image: image, origin: origin)
        }
        for link in links {
            if let oldKey = try? ModLocalStore.read(link, limit: 256, as: String.self),
               ModDirectory.validSHA(oldKey), let cached = read(oldKey),
               let image = ModImages.decode(cached.data, pixels: pixels) { return Photo(image: image, origin: nil) }
        }
        return nil
    }

    private func current(_ source: ModImageSource, previous: Cached?, key: String) async -> Cached? {
        let url = source.url
        if let request = requests[url] { return await request.value }
        let now = Date()
        guard (hold[url.host ?? ""] ?? .distantPast) < now,
              (attempted[url] ?? .distantPast) < now else { return nil }
        let task = Task { await self.fetch(url, previous: previous, revision: source.revision, now: now, key: key) }
        requests[url] = task
        defer { requests[url] = nil }
        return await task.value
    }

    private func fetch(_ url: URL, previous: Cached?, revision: String, now: Date, key: String) async -> Cached? {
        do {
            try Task.checkCancellation()
            let response = try await client.fetch(url, etag: previous?.etag, modified: previous?.modified)
            try Task.checkCancellation()
            if let retry = response.retryAt { hold[url.host ?? ""] = retry }
            let expected = ModDirectory.validSHA(revision) ? revision : nil
            if response.status == 304, var copy = previous,
               expected.map({ CoreHash.sha256(copy.data) == $0 }) != false {
                copy.checked = now
                copy.revision = revision
                save(copy, key: key)
                return copy
            }
            guard response.status == 200, expected.map({ CoreHash.sha256(response.body) == $0 }) != false,
                  ModImages.decode(response.body, pixels: 64) != nil else {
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

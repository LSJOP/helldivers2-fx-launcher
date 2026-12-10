import Foundation
import CryptoKit
import Darwin
import OSLog
import Security

struct NativeRelease: Decodable {
    struct Asset: Decodable { let name: String; let browser_download_url: URL; let size: Int64 }
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let html_url: URL
    let body: String?
    let assets: [Asset]
}

struct NativeUpdateManifest: Codable {
    let schema: Int
    let bundleID: String
    let version: String
    let build: Int
    let channel: String
    let platform: String
    let architecture: String
    let minimumSystemVersion: String
    let archive: String
    let length: Int64
    let sha256: String
    let archiveEdSignature: String?
    let sourceCommit: String?
    let components: ComponentUpdate?
}

enum NativeUpdateFailure: String, Error {
    case network, malformed, missingAsset, incompatible, signature, unconfigured, integrity, diskSpace, download, cancelled
}

struct NativeVersion: Comparable {
    let parts: [Int]
    let prerelease: [String]
    init(_ value: String) throws {
        guard value.range(of: #"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z]+([.-][0-9A-Za-z]+)*)?$"#, options: .regularExpression) != nil else { throw NativeUpdateFailure.malformed }
        let split = value.split(separator: "-", maxSplits: 1)
        parts = try split[0].split(separator: ".").map { guard let n = Int($0) else { throw NativeUpdateFailure.malformed }; return n }
        prerelease = split.count == 2 ? split[1].split(separator: ".").map(String.init) : []
        for item in prerelease where item.allSatisfy(\.isNumber) && item.count > 1 && item.first == "0" { throw NativeUpdateFailure.malformed }
    }
    static func < (a: Self, b: Self) -> Bool {
        if a.parts != b.parts { return a.parts.lexicographicallyPrecedes(b.parts) }
        if a.prerelease.isEmpty || b.prerelease.isEmpty { return !a.prerelease.isEmpty && b.prerelease.isEmpty }
        for (left,right) in zip(a.prerelease,b.prerelease) where left != right {
            let ln = left.allSatisfy(\.isNumber), rn = right.allSatisfy(\.isNumber)
            if ln && rn { return left.count == right.count ? left < right : left.count < right.count }
            if ln != rn { return ln }
            return left < right
        }
        return a.prerelease.count < b.prerelease.count
    }
}

struct NativeUpdateCandidate {
    let release: NativeRelease
    let manifest: NativeUpdateManifest
    let archive: NativeRelease.Asset
    let signatureVerified: Bool
    let manifestBytes: Data
    let manifestSignature: Data
    var estimatedDownloadBytes: Int64? = nil

    var fullDownloadBytes: Int64? {
        guard manifest.length > 0, archive.size == manifest.length else { return nil }
        return manifest.length
    }

    func summary(language: String) -> [String] {
        struct DisplayMetadata: Decodable { let releaseHighlights: [String: [String]] }
        // Read display metadata separately: a missing or malformed optional field
        // must not change update eligibility or validation of the signed protocol.
        let signed = signatureVerified
            ? (try? JSONDecoder().decode(DisplayMetadata.self, from: manifestBytes))?.releaseHighlights : nil
        return LauncherReleaseSummary.items(release.body, language: language, signed: signed ?? [:])
    }

    static func localizedNotes(_ body: String?, language: String) -> String {
        LauncherReleaseSummary.items(body, language: language).joined(separator: "\n")
    }
}

/// Release summaries are bounded plain text, never rendered HTML, clickable
/// Markdown, or installation metadata. Older Releases without a signed summary
/// still honor the existing language headings and highlight annotations.
enum LauncherReleaseSummary {
    private static let languageTitles: [String: [String]] = [
        "en": ["English"], "zh-CN": ["简体中文", "zh-Hans"], "zh-TW": ["繁體中文", "zh-Hant"],
        "ja": ["日本語"], "ko": ["한국어"], "ru": ["Русский"], "es": ["Español"],
        "de": ["Deutsch"], "fr": ["Français"], "pt-BR": ["Português (Brasil)", "Português"]
    ]

    static func items(_ body: String?, language: String, signed: [String: [String]] = [:]) -> [String] {
        let raw = String((body ?? "").prefix(24_000))
        let visible = cleanDocument(raw)
        let sections = localizedSections(visible)
        var seen: Set<String> = []
        for locale in [language, "en", "zh-CN"] where seen.insert(locale).inserted && languageTitles[locale] != nil {
            if let published = signed[locale], (1...5).contains(published.count) {
                let normalized = published.map { cleanLine(cleanDocument(String($0.prefix(241)))) }
                if normalized.allSatisfy({ !$0.isEmpty && $0.count <= 240 }) { return normalized }
            }
            let opener = "<!-- highlights-\(locale):start -->"
            let closer = "<!-- highlights-\(locale):end -->"
            if let start = raw.range(of: opener),
               let end = raw.range(of: closer, range: start.upperBound..<raw.endIndex) {
                let annotated = summaries(cleanDocument(String(raw[start.upperBound..<end.lowerBound])))
                if !annotated.isEmpty { return annotated }
            }
            if let section = sections[locale] {
                let items = summaries(section.joined(separator: "\n"))
                if !items.isEmpty { return items }
            }
        }
        // A localized publication must never fall back to technical prose or
        // mix languages from outside the selected section.
        return sections.isEmpty ? summaries(visible) : []
    }

    private static func localizedSections(_ text: String) -> [String: [String]] {
        var sections: [String: [String]] = [:]
        var active: String?
        for line in text.components(separatedBy: .newlines) {
            let heading = line.trimmingCharacters(in: .whitespaces)
            if heading.hasPrefix("## ") || heading.hasPrefix("# ") {
                active = locale(for: cleanLine(heading))
                if let active, sections[active] == nil { sections[active] = [] }
            } else if let active {
                sections[active, default: []].append(line)
            }
        }
        return sections
    }

    private static func locale(for label: String) -> String? {
        let label = label.trimmingCharacters(in: CharacterSet(charactersIn: "[]()：: "))
        return languageTitles.first { key, aliases in
            ([key] + aliases).contains { $0.caseInsensitiveCompare(label) == .orderedSame }
        }?.key
    }

    private static func cleanDocument(_ value: String) -> String {
        value
            .replacingOccurrences(of: #"(?s)<!--.*?(?:-->|$)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?is)<(script|style|details)\b[^>]*>.*?(?:</\1\s*>|$)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?ms)^[ \t]*(?:`{3,}|~{3,})[^\r\n]*(?:\r?\n|$).*?(?:^[ \t]*(?:`{3,}|~{3,})[ \t]*(?:\r?\n|$)|\z)"#,
                                  with: "", options: .regularExpression)
    }

    private static func summaries(_ text: String) -> [String] {
        var bullets: [String] = []
        var plain: [String] = []
        let listPrefix = #"^(?:[-*+•][ \t]+|[0-9]+[.)][ \t]+)"#
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix("|"), !line.hasPrefix("[^"),
                  !line.hasPrefix("<!--"), !line.hasPrefix("-->") else { continue }
            let item = cleanLine(line)
            guard !item.isEmpty, item.count <= 240, locale(for: item) == nil else { continue }
            if line.range(of: listPrefix, options: .regularExpression) != nil { bullets.append(item) }
            else { plain.append(item) }
        }
        var seen: Set<String> = []
        return Array((bullets.isEmpty ? plain : bullets).filter { seen.insert($0).inserted }.prefix(5))
    }

    private static func cleanLine(_ value: String) -> String {
        value
            .replacingOccurrences(of: #"^(?:#{1,6}|[-*+•]|[0-9]+[.)]|>)[ \t]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^\[[ xX]\][ \t]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"!?(?:\[([^\]\r\n]+)\])(?:\([^\r\n]*?\)|\[[^\]\r\n]*\])"#,
                                  with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>\r\n]*>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\\([\x60*_~\[\]#\-])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(\*{1,3}|_{1,3}|~~)(?=\S)(.+?)(?<=\S)\1"#, with: "$2", options: .regularExpression)
            .replacingOccurrences(of: #"[\x60]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum NativeReleaseResult {
    case noReleases, upToDate, available(NativeUpdateCandidate)
}

protocol NativeUpdateTransport {
    func data(from url: URL, limit: Int) async throws -> Data
    func download(from url: URL, limit: Int64) async throws -> URL
    func download(from url: URL, limit: Int64, progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL
}

extension NativeUpdateTransport {
    func download(from url: URL, limit: Int64, progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL {
        try await download(from: url, limit: limit)
    }
}

enum BetaUpdateEndpoint: String, Sendable {
    case releaseIndex = "api.github.com/release-index"
    case releaseAsset = "github.com/release-asset"
    case assetCDN = "release-assets.githubusercontent.com/asset"
    case unknown

    init(_ url: URL?) {
        switch url?.host {
        case "api.github.com": self = .releaseIndex
        case "github.com": self = .releaseAsset
        case "release-assets.githubusercontent.com": self = .assetCDN
        default: self = .unknown
        }
    }
}

struct BetaUpdateHTTPFailure: Error, Sendable {
    let endpoint: BetaUpdateEndpoint
    let status: Int
    let reason: String
    let notBefore: Date?
    let estimatedRetryAt: Date?
    let isRateLimited: Bool
    let diagnostics: String

    init(response: HTTPURLResponse, errorBody: Data = Data(), now: Date = Date()) {
        endpoint = BetaUpdateEndpoint(response.url)
        status = response.statusCode
        func numeric(_ key: String) -> Int? {
            guard let value = response.value(forHTTPHeaderField: key), value.count <= 12,
                  !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return Int(value)
        }
        let remaining = numeric("X-RateLimit-Remaining")
        let quota = numeric("X-RateLimit-Limit")
        let reset = numeric("X-RateLimit-Reset")
        let retryHeader = response.value(forHTTPHeaderField: "Retry-After")
        let retrySeconds = numeric("Retry-After")
        let retryDate: Date? = {
            if let retrySeconds { return now.addingTimeInterval(Double(retrySeconds)) }
            guard let retryHeader, retryHeader.utf8.count <= 40 else { return nil }
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.timeZone = TimeZone(secondsFromGMT: 0)
            format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
            return format.date(from: retryHeader)
        }()
        let throttledHTTP = status == 403 || status == 429
        let object = errorBody.count <= 4096 ? ((try? JSONSerialization.jsonObject(with: errorBody)) as? [String: Any]) : nil
        let message = (object?["message"] as? String ?? "").lowercased()
        let primary = throttledHTTP && endpoint == .releaseIndex && remaining == 0
        let secondary = throttledHTTP && endpoint == .releaseIndex && !primary && message.contains("secondary rate limit")
        if primary { reason = "primary_rate_limit" }
        else if secondary { reason = "secondary_rate_limit" }
        else if status == 429 { reason = "http_throttled" }
        else if status == 403 && retryDate != nil { reason = "http_refused_retry_after" }
        else if status == 403 { reason = "http_refused_unclassified" }
        else { reason = "http_error" }
        isRateLimited = primary || secondary || status == 429
        let primaryReset = primary ? reset.map { Date(timeIntervalSince1970: Double($0)) } : nil
        let futureHints = [primaryReset, retryDate].compactMap { $0 }.filter { $0 > now }
        let retryAt = futureHints.max()
        // A fallback delay protects the index without presenting it as a server reset.
        // A bare 403 is still a refusal, not proof of throttling.
        estimatedRetryAt = isRateLimited ? retryAt : nil
        notBefore = throttledHTTP || retryDate != nil ? (retryAt ?? now.addingTimeInterval(60)) : nil
        var fields = ["endpoint=\(endpoint.rawValue)", "status=\(status)", "reason=\(reason)"]
        if let quota { fields.append("limit=\(quota)") }
        if let remaining { fields.append("remaining=\(remaining)") }
        if let reset { fields.append("reset_utc_epoch=\(reset)") }
        if let retryDate { fields.append("retry_after_utc_epoch=\(Int(retryDate.timeIntervalSince1970))") }
        diagnostics = fields.joined(separator: " ")
    }
}

// Process-local, narrowly keyed public metadata cache. Asset bytes, credentials,
// unsigned install decisions and failures are never cached as successful results.
actor BetaReleaseIndexCache {
    static let shared = BetaReleaseIndexCache()
    private let ttl: TimeInterval
    private var cached: [URL: (Data, Date)] = [:]
    private var fetching: [URL: Task<Data, Error>] = [:]
    private var cooldown: BetaUpdateHTTPFailure?

    init(ttl: TimeInterval = 90) { self.ttl = ttl }

    func data(from url: URL, limit: Int,
              fetch: @escaping @Sendable () async throws -> Data) async throws -> Data {
        try Task.checkCancellation()
        if let cooldown, let notBefore = cooldown.notBefore, notBefore > Date() { throw cooldown }
        if let cached = cached[url], cached.1 > Date() {
            guard cached.0.count <= limit else { throw NativeUpdateFailure.malformed }
            return cached.0
        }
        if let task = fetching[url] {
            let result = try await task.value
            try Task.checkCancellation()
            guard result.count <= limit else { throw NativeUpdateFailure.malformed }
            return result
        }
        let task = Task { try await fetch() }
        fetching[url] = task
        defer { fetching[url] = nil }
        do {
            let bytes = try await task.value
            guard bytes.count <= limit else { throw NativeUpdateFailure.malformed }
            cached[url] = (bytes, Date().addingTimeInterval(ttl))
            try Task.checkCancellation()
            return bytes
        } catch let failure as BetaUpdateHTTPFailure {
            if let backoff = failure.notBefore, backoff > (cooldown?.notBefore ?? .distantPast) {
                cooldown = failure
            }
            throw failure
        }
    }
}

/// Only public GitHub API/release endpoints; credentials and cookies are never used.
final class NativeUpdateHTTP: NSObject, NativeUpdateTransport, URLSessionTaskDelegate, URLSessionDownloadDelegate {
    static let repository = "LSJOP/helldivers2-fx-launcher"
    static let protonFXRepository = "LSJOP/Proton-FX"
    private let limit: Int64
    private let protonFX: Bool
    private let beta: Bool
    private let progress: @Sendable (Int64, Int64) -> Void
    init(limit: Int64 = NativeReleaseService.maximumArchiveBytes, protonFX: Bool = false, beta: Bool = false,
         progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }) {
        self.limit = limit; self.protonFX = protonFX; self.beta = beta; self.progress = progress
    }
    static func trusted(_ url: URL, redirect: Bool = false, protonFX: Bool = false) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil, url.fragment == nil else { return false }
        if redirect && url.host == "release-assets.githubusercontent.com" { return true }
        if protonFX {
            guard url.query == nil else { return false }
            switch url.host {
            case "api.github.com": return url.path == "/repos/\(protonFXRepository)/releases/latest"
            case "github.com":
                let releases = "/\(protonFXRepository)/releases"
                return url.path == releases + "/latest" || url.path.hasPrefix(releases + "/download/v")
                    || redirect && url.path.range(of: "^" + releases + #"/tag/v[0-9]+\.[0-9]+\.[0-9]+$"#,
                                                  options: .regularExpression) != nil
            default: return false
            }
        }
        if url.host == "api.github.com" {
            guard url.path == "/repos/\(repository)/releases" else { return false }
            if url.query == nil { return true }
            return (1...5).contains { url.query == "per_page=100&page=\($0)" }
        }
        guard url.query == nil else { return false }
        return url.host == "github.com" && (url.path.hasPrefix("/\(repository)/releases/download/v") || url.path.hasPrefix("/\(repository)/releases/download/native-v"))
    }
    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil; config.urlCredentialStorage = nil; config.urlCache = nil
        config.timeoutIntervalForRequest = 30; config.timeoutIntervalForResource = 600
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }
    private func request(_ url: URL) throws -> URLRequest {
        guard Self.trusted(url, protonFX: protonFX) else { throw NativeUpdateFailure.malformed }
        var request = URLRequest(url: url)
        request.setValue("HD2FXNative-UpdateCheck/1", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        return request
    }
    private func validate(_ response: URLResponse, limit: Int64) throws {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, let url = response.url, Self.trusted(url, redirect: true, protonFX: protonFX) else { throw NativeUpdateFailure.network }
        guard response.expectedContentLength <= limit else { throw NativeUpdateFailure.malformed }
    }
    func protonFXLatestTagURL() async throws -> URL {
        let url = URL(string: "https://github.com/\(Self.protonFXRepository)/releases/latest")!
        let session = session(); defer { session.invalidateAndCancel() }
        let (_, response) = try await session.bytes(for: request(url))
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let final = http.url, Self.trusted(final, redirect: true, protonFX: true),
              final.path.hasPrefix("/\(Self.protonFXRepository)/releases/tag/") else { throw NativeUpdateFailure.network }
        return final
    }
    func data(from url: URL, limit: Int) async throws -> Data {
        if beta, url.host == "api.github.com", Self.trusted(url), !protonFX {
            // All valid index calls use the existing fixed service cap.
            let maximum = 2_097_152
            return try await BetaReleaseIndexCache.shared.data(from: url, limit: limit) { [self] in
                try await fetchData(from: url, limit: maximum)
            }
        }
        return try await fetchData(from: url, limit: limit)
    }

    private func fetchData(from url: URL, limit: Int) async throws -> Data {
        let session = session(); defer { session.invalidateAndCancel() }
        let (bytes,response) = try await session.bytes(for: request(url))
        if beta, let http = response as? HTTPURLResponse, http.statusCode != 200 {
            var body = Data()
            if [403, 429].contains(http.statusCode), response.expectedContentLength <= 4096 {
                do {
                    for try await byte in bytes {
                        if body.count == 4096 { break }
                        body.append(byte)
                    }
                } catch {
                    try Task.checkCancellation()
                    // The response headers can still prove a limit if the body fails.
                    body.removeAll()
                }
            }
            throw betaFailure(http, errorBody: body)
        }
        try validate(response, limit: Int64(limit))
        var result = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard result.count < limit else { throw NativeUpdateFailure.malformed }
            result.append(byte)
        }
        return result
    }
    func download(from url: URL, limit: Int64) async throws -> URL {
        try await download(from: url, limit: limit, progress: { _, _ in })
    }
    func download(from url: URL, limit: Int64, progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL {
        // Per-download delegate enforces the signed size during transfer, not just afterwards.
        let delegate = NativeUpdateHTTP(limit: min(limit,self.limit), protonFX: protonFX, beta: beta, progress: progress)
        let session = delegate.session(); defer { session.invalidateAndCancel() }
        let (temporary,response) = try await session.download(for: request(url))
        if beta, let http = response as? HTTPURLResponse, http.statusCode != 200 {
            try? FileManager.default.removeItem(at: temporary)
            throw betaFailure(http)
        }
        try validate(response, limit: min(limit,self.limit))
        let size = try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0 && Int64(size) <= min(limit,self.limit) else { try? FileManager.default.removeItem(at: temporary); throw NativeUpdateFailure.integrity }
        return temporary
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, Self.trusted(url, redirect: true, protonFX: protonFX) else { completionHandler(nil); return }
        var safe = request; safe.setValue(nil, forHTTPHeaderField: "Authorization"); safe.setValue(nil, forHTTPHeaderField: "Cookie")
        completionHandler(safe)
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesWritten >= 0, totalBytesWritten <= limit, totalBytesExpectedToWrite <= limit else { downloadTask.cancel(); return }
        progress(totalBytesWritten, limit)
    }
    private func betaFailure(_ response: HTTPURLResponse, errorBody: Data = Data()) -> BetaUpdateHTTPFailure {
        let failure = BetaUpdateHTTPFailure(response: response, errorBody: errorBody)
        Logger(subsystem: NativeReleaseService.betaBundleID, category: "updates")
            .notice("Beta transport \(failure.diagnostics, privacy: .public)")
        return failure
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        if beta {
            let log = Logger(subsystem: NativeReleaseService.betaBundleID, category: "updates")
            for transaction in metrics.transactionMetrics {
                let endpoint = BetaUpdateEndpoint(transaction.request.url).rawValue
                let status = (transaction.response as? HTTPURLResponse)?.statusCode ?? 0
                let proxy = transaction.isProxyConnection
                let fetch = transaction.resourceFetchType.rawValue
                let protocolName = transaction.networkProtocolName ?? ""
                let protocolLabel = ["h2", "h3", "http/1.1"].contains(protocolName) ? protocolName : "other"
                log.notice("Beta transaction endpoint=\(endpoint, privacy: .public) status=\(status) proxy=\(proxy) protocol=\(protocolLabel, privacy: .public) fetch=\(fetch)")
            }
            log.debug("Beta redirect_count=\(metrics.redirectCount)")
            return
        }
        guard task is URLSessionDownloadTask, Bundle.main.bundleIdentifier == NativeReleaseService.testBundleID else { return }
        let log = Logger(subsystem: NativeReleaseService.testBundleID, category: "updates")
        for transaction in metrics.transactionMetrics {
            let host = transaction.request.url?.host ?? "unknown"
            let status = (transaction.response as? HTTPURLResponse)?.statusCode ?? 0
            log.notice("ZIP request host=\(host, privacy: .public) status=\(status) bytes=\(transaction.countOfResponseBodyBytesReceived)")
        }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}

struct ProtonFXReleaseService {
    private struct Manifest: Decodable {
        struct Tool: Decodable { let id: String }
        let git_tag: String
        let version: String
        let route: String
        let tools: [String: Tool]
    }

    var transport: NativeUpdateTransport = NativeUpdateHTTP(protonFX: true)
    var signers = Bundle.main.url(forResource: "proton-fx-release-signers", withExtension: nil)

    func latestVersion() async throws -> String {
        let repository = NativeUpdateHTTP.protonFXRepository
        let api = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
        let release: NativeRelease?
        let tag: String
        do {
            let listing = try await transport.data(from: api, limit: 512 * 1024)
            let decoded = try JSONDecoder().decode(NativeRelease.self, from: listing)
            guard !decoded.draft, !decoded.prerelease else { throw NativeUpdateFailure.malformed }
            release = decoded
            tag = decoded.tag_name
        } catch NativeUpdateFailure.network {
            guard let http = transport as? NativeUpdateHTTP else { throw NativeUpdateFailure.network }
            release = nil
            tag = try await http.protonFXLatestTagURL().lastPathComponent
        }
        let version = String(tag.dropFirst())
        guard tag.hasPrefix("v"), try NativeVersion(version).prerelease.isEmpty else {
            throw NativeUpdateFailure.malformed
        }
        let base = "https://github.com/\(repository)/releases/download/\(tag)/"
        func asset(_ name: String, limit: Int64 = .max) throws -> URL {
            guard let release else { return URL(string: base + name)! }
            let matches = release.assets.filter { $0.name == name }
            guard matches.count == 1, matches[0].browser_download_url.absoluteString == base + name,
                  (1...limit).contains(matches[0].size) else { throw NativeUpdateFailure.missingAsset }
            return matches[0].browser_download_url
        }
        let package = "proton-fx-\(version)-compatible-installer.tar.gz"
        let source = "wine-source-\(tag).tar.gz"
        _ = try asset(package, limit: 8 * 1024 * 1024)
        _ = try asset(source)
        let sumsURL = try asset("SHA256SUMS", limit: 8192)
        let sigURL = try asset("SHA256SUMS.sig", limit: 8192)
        let manifestURL = try asset("build-manifest.json", limit: 128 * 1024)
        async let sums = transport.data(from: sumsURL, limit: 8192)
        async let signature = transport.data(from: sigURL, limit: 8192)
        async let manifest = transport.data(from: manifestURL, limit: 128 * 1024)
        let (signedSums, sshSignature, bytes) = try await (sums, signature, manifest)
        guard let signers else {
            throw NativeUpdateFailure.unconfigured
        }
        try Self.verifySignature(sums: signedSums, signature: sshSignature, signers: signers)
        let checksums = try Self.checksums(signedSums)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard checksums["build-manifest.json"] == digest, checksums[package] != nil, checksums[source] != nil else {
            throw NativeUpdateFailure.integrity
        }
        let record = try JSONDecoder().decode(Manifest.self, from: bytes)
        guard record.git_tag == tag, record.version == version, record.route == "compatible",
              record.tools["compatible"]?.id == "proton-fx-compatible-reclaim" else {
            throw NativeUpdateFailure.incompatible
        }
        return version
    }

    static func checksums(_ data: Data) throws -> [String: String] {
        guard let contents = String(data: data, encoding: .ascii) else { throw NativeUpdateFailure.malformed }
        var checksums: [String: String] = [:]
        for line in contents.split(separator: "\n") {
            guard line.range(of: #"^[0-9a-f]{64}  [A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else {
                throw NativeUpdateFailure.malformed
            }
            let name = String(line.dropFirst(66))
            guard checksums.updateValue(String(line.prefix(64)), forKey: name) == nil else { throw NativeUpdateFailure.malformed }
        }
        return checksums
    }

    private static func verifySignature(sums: Data, signature: Data, signers: URL) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let signatureFile = folder.appendingPathComponent("signature")
        let contents = folder.appendingPathComponent("checksums")
        try signature.write(to: signatureFile, options: .withoutOverwriting)
        try sums.write(to: contents, options: .withoutOverwriting)
        let input = try FileHandle(forReadingFrom: contents)
        defer { try? input.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        process.arguments = ["-Y", "verify", "-f", signers.path, "-I", "proton-fx", "-n", "proton-fx-release", "-s", signatureFile.path]
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw NativeUpdateFailure.signature }
    }
}

struct NativeReleaseService {
    static let maximumArchiveBytes = UpdateZIPPreflight.maximumArchiveBytes
    static let legacyArchiveBytes: Int64 = 536_870_912
    static let bundleID = "com.lsjop.helldivers2fx.native.phase1"
    static let betaBundleID = bundleID + ".beta"
    static let betaRoot = "HELLDIVERS 2 FX Launcher Beta.app"
    static let betaTagPattern = #"^v[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*$"#
    static func isBetaVersion(_ version: String) -> Bool {
        ("v" + version).range(of: betaTagPattern, options: .regularExpression) != nil
            && (try? NativeVersion(version)) != nil
    }
    static func validBetaPublicKey(_ encoded: String) -> Bool {
        // Defense in depth against accidentally pinning the existing Stable trust root in Beta.
        let stableReleaseKey = Data(base64Encoded: "JS/1dpmKP98EkSUxJU5BTnBpiMiQWgRVGdpx9anV9GI=")
        guard let beta = Data(base64Encoded: encoded), beta.count == 32 else { return false }
        return beta != stableReleaseKey
    }
    static func cachePath(_ identifier: String) -> String {
        switch identifier {
        case betaBundleID: return "Helldivers2FXLauncherBeta/VerifiedUpdates"
        case testBundleID: return "HD2FXNativeUpdateTest/VerifiedUpdates"
        default: return "Helldivers2FXLauncher/VerifiedUpdates"
        }
    }
    static func transactionName(_ identifier: String) -> String {
        identifier == betaBundleID ? ".HD2FXNative-beta-update" : ".HD2FXNative-update"
    }
    static let testBundleID = bundleID + ".update-test"
    static let testChannel = "update-test"
    static let api = URL(string: "https://api.github.com/repos/\(NativeUpdateHTTP.repository)/releases?per_page=100&page=1")!
    let transport: NativeUpdateTransport
    let publicKey: Data?
    init(transport: NativeUpdateTransport = NativeUpdateHTTP(), publicKey: Data? = nil) { self.transport = transport; self.publicKey = publicKey }

    func check(version: String, build: Int, channel: String, osVersion: String, architecture: String) async throws -> NativeReleaseResult {
        guard ["stable","preview","beta",Self.testChannel].contains(channel), build > 0 else { throw NativeUpdateFailure.malformed }
        let local = try NativeVersion(version)
        let isBeta = channel == "beta"
        guard !isBeta || (Self.isBetaVersion(version) && publicKey?.count == 32) else { throw NativeUpdateFailure.unconfigured }
        var releases: [NativeRelease] = []
        for page in 1...5 {
            let url = URL(string: "https://api.github.com/repos/\(NativeUpdateHTTP.repository)/releases?per_page=100&page=\(page)")!
            let bytes = try await transport.data(from: url, limit: 2_097_152)
            let values: [NativeRelease]
            do { values = try JSONDecoder().decode([NativeRelease].self, from: bytes) } catch { throw NativeUpdateFailure.malformed }
            releases += values
            if values.count < 100 { break }
            if page == 5 { throw NativeUpdateFailure.malformed } // Incomplete listing must never mean up to date.
        }
        let isTest = channel == Self.testChannel
        let testTag = #"^v[0-9]+\.[0-9]+\.[0-9]+-update-test\.[1-9][0-9]*$"#
        let betaTag = Self.betaTagPattern
        let eligible = try releases.filter { release in
            guard !release.draft else { return false }
            let test = release.tag_name.range(of: testTag, options: .regularExpression) != nil
            if isTest { return test && release.prerelease }
            let beta = release.tag_name.range(of: betaTag, options: .regularExpression) != nil
            if isBeta {
                return beta && release.prerelease && release.assets.contains {
                    $0.name == "beta-update-manifest.json" || $0.name == "beta-update-manifest.sig"
                }
            }
            return !test && !beta && (release.tag_name.hasPrefix("native-v") || release.tag_name.hasPrefix("v"))
                && (channel == "preview" || !release.prerelease)
        }.map { release -> (NativeRelease, NativeVersion) in
            let value = try NativeVersion(String(release.tag_name.dropFirst(release.tag_name.hasPrefix("native-v") ? 8 : 1)))
            guard release.prerelease || value.prerelease.isEmpty else { throw NativeUpdateFailure.malformed }
            return (release,value)
        }.sorted { $0.1 > $1.1 }
        guard let (release,remote) = eligible.first else { return .noReleases }
        guard release.html_url.scheme == "https", release.html_url.host == "github.com", release.html_url.path == "/\(NativeUpdateHTTP.repository)/releases/tag/\(release.tag_name)", release.html_url.query == nil, release.html_url.user == nil else { throw NativeUpdateFailure.malformed }
        let legacy = release.tag_name.hasPrefix("native-v")
        let modern = !isBeta && !legacy && release.assets.contains {
            $0.name == "update-manifest-v3.json" || $0.name == "update-manifest-v3.sig"
        }
        let manifestName = isBeta ? "beta-update-manifest.json" : legacy ? "native-update.json" : modern ? "update-manifest-v3.json" : "update-manifest.json"
        let signatureName = isBeta ? "beta-update-manifest.sig" : legacy ? "native-update.json.sig" : modern ? "update-manifest-v3.sig" : "update-manifest.sig"
        guard release.assets.filter({ $0.name == manifestName }).count == 1, release.assets.filter({ $0.name == signatureName }).count == 1,
              let manifestAsset = release.assets.first(where: { $0.name == manifestName }), let signatureAsset = release.assets.first(where: { $0.name == signatureName }) else { throw NativeUpdateFailure.missingAsset }
        func assetURL(_ asset: NativeRelease.Asset) throws -> URL {
            guard NativeUpdateHTTP.trusted(asset.browser_download_url), asset.browser_download_url.path == "/\(NativeUpdateHTTP.repository)/releases/download/\(release.tag_name)/\(asset.name)", asset.size > 0 else { throw NativeUpdateFailure.malformed }
            return asset.browser_download_url
        }
        let manifestBytes = try await transport.data(from: assetURL(manifestAsset), limit: 65536)
        let signatureBytes = try await transport.data(from: assetURL(signatureAsset), limit: 1024)
        let signature = Data(base64Encoded: String(decoding: signatureBytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        guard let signature, signature.count == 64 else { throw NativeUpdateFailure.signature }
        if !legacy && publicKey == nil { throw NativeUpdateFailure.unconfigured }
        var verified = false
        if let publicKey {
            guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey), key.isValidSignature(signature, for: manifestBytes) else { throw NativeUpdateFailure.signature }
            verified = true
        }
        let manifest: NativeUpdateManifest
        do { manifest = try JSONDecoder().decode(NativeUpdateManifest.self, from: manifestBytes) } catch { throw NativeUpdateFailure.malformed }
        guard [1, 2, 3].contains(manifest.schema), !modern || manifest.schema == 3,
              manifest.bundleID == (isBeta ? Self.betaBundleID : isTest ? Self.testBundleID : Self.bundleID), manifest.version == String(release.tag_name.dropFirst(legacy ? 8 : 1)), manifest.build > 0,
              manifest.channel == (isBeta ? "beta" : release.prerelease ? "preview" : "stable"), manifest.sha256.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil,
              manifest.length > 0, manifest.length <= Self.archiveLimit(manifest.schema), manifest.archive == (isBeta ? "HELLDIVERS2-FX-Launcher-v\(manifest.version)-arm64-update.zip" :
                  legacy ? "HD2FXLauncher-\(manifest.version).zip" : "HD2FXNative-v\(manifest.version)-arm64.zip"),
              legacy || manifest.sourceCommit?.range(of: "^[a-f0-9]{40}$", options: .regularExpression) != nil else { throw NativeUpdateFailure.malformed }
        if isBeta {
            guard [2, 3].contains(manifest.schema), verified,
                  manifest.architecture == "arm64", Self.isBetaVersion(manifest.version) else {
                throw NativeUpdateFailure.malformed
            }
            if manifest.schema == 2 {
                guard manifest.components == nil, let signature = manifest.archiveEdSignature,
                      Data(base64Encoded: signature)?.count == 64 else { throw NativeUpdateFailure.malformed }
            }
        }
        if manifest.schema == 3 {
            guard !legacy, verified, manifest.architecture == "arm64", let components = manifest.components else {
                throw NativeUpdateFailure.malformed
            }
            try components.validate(version: manifest.version, build: manifest.build, channel: manifest.channel)
        }
        guard manifest.platform == "macOS", [architecture,"universal"].contains(manifest.architecture),
              manifest.minimumSystemVersion.range(of: #"^[0-9]+\.[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil,
              osVersion.compare(manifest.minimumSystemVersion, options: .numeric) != .orderedAscending else { throw NativeUpdateFailure.incompatible }
        guard release.assets.filter({ $0.name == manifest.archive }).count == 1, let archive = release.assets.first(where: { $0.name == manifest.archive }) else { throw NativeUpdateFailure.missingAsset }
        _ = try assetURL(archive)
        guard archive.size == manifest.length else { throw NativeUpdateFailure.integrity }
        // Both marketing version and monotonically increasing build must permit an upgrade.
        if isBeta && remote <= local { return .upToDate }
        if remote < local || manifest.build < build { return .upToDate }
        if remote == local && manifest.build == build { return .upToDate }
        guard manifest.build > build else { throw NativeUpdateFailure.malformed }
        return .available(NativeUpdateCandidate(release: release, manifest: manifest, archive: archive, signatureVerified: verified, manifestBytes: manifestBytes, manifestSignature: signature))
    }

    /// Revalidate the cache at the install boundary; a prior download is not current proof.
    func verifyForInstallation(_ candidate: NativeUpdateCandidate, archive: URL) throws {
        guard candidate.signatureVerified, let publicKey else { throw NativeUpdateFailure.unconfigured }
        try Self.verifyArchive(candidate.manifest, publicKey: publicKey, archive: archive)
    }

    static func archiveLimit(_ schema: Int) -> Int64 {
        schema == 3 ? maximumArchiveBytes : legacyArchiveBytes
    }

    @discardableResult
    static func verifyArchive(_ manifest: NativeUpdateManifest, publicKey: Data, archive: URL) throws -> Int {
        guard [2, 3].contains(manifest.schema),
              manifest.length > 0, manifest.length <= archiveLimit(manifest.schema),
              try ComponentUpdate.fileDigest(archive, length: manifest.length) == manifest.sha256 else {
            throw NativeUpdateFailure.integrity
        }
        // Schema 3 signs the bounded full ZIP SHA-256 and target tree in the manifest.
        // Keep the original independent ZIP signature for legacy clients and artifacts.
        if manifest.schema == 2 {
            guard let encoded = manifest.archiveEdSignature, let signature = Data(base64Encoded: encoded),
                  let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey),
                  key.isValidSignature(signature, for: try Data(contentsOf: archive, options: .mappedIfSafe)) else {
                throw NativeUpdateFailure.signature
            }
        }
        let beta = manifest.channel == "beta"
        guard beta == (manifest.bundleID == betaBundleID) else { throw NativeUpdateFailure.incompatible }
        return try UpdateZIPPreflight.validate(archive, expectedRoot: beta ? betaRoot : ComponentUpdate.rootName)
    }

    func download(_ candidate: NativeUpdateCandidate, to directory: URL, progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in },
                  verifying: @escaping @Sendable () async -> Void = {}) async throws -> URL {
        guard candidate.signatureVerified, publicKey?.count == 32 else { throw NativeUpdateFailure.unconfigured }
        guard candidate.manifest.length > 0, candidate.manifest.length <= Self.archiveLimit(candidate.manifest.schema) else {
            throw NativeUpdateFailure.integrity
        }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let attributes = try fm.attributesOfItem(atPath: directory.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory, (attributes[.posixPermissions] as? NSNumber)?.intValue == 0o700,
              (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(), try directory.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true,
              directory.standardizedFileURL == directory.resolvingSymlinksInPath().standardizedFileURL else { throw NativeUpdateFailure.download }
        let free = try fm.attributesOfFileSystem(forPath: directory.path)[.systemFreeSize] as? NSNumber
        guard let free, free.int64Value > candidate.manifest.length + 104_857_600 else { throw NativeUpdateFailure.diskSpace }
        let file = try await transport.download(from: candidate.archive.browser_download_url, limit: candidate.manifest.length, progress: progress)
        defer { try? fm.removeItem(at: file) }
        try Task.checkCancellation()
        await verifying()

        // Pin source and destination with file descriptors. Never follow a transport-supplied
        // symlink or rename an unchecked path after hashing. The installer must reverify its
        // own private copy: returning a path cannot protect it against later replacement.
        let sourceFD = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard sourceFD >= 0 else { throw NativeUpdateFailure.integrity }
        let source = FileHandle(fileDescriptor: sourceFD, closeOnDealloc: true)
        defer { try? source.close() }
        var sourceStat = stat()
        guard fstat(sourceFD, &sourceStat) == 0, (sourceStat.st_mode & S_IFMT) == S_IFREG,
              sourceStat.st_size == candidate.manifest.length else { throw NativeUpdateFailure.integrity }
        let directoryFD = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directoryFD >= 0 else { throw NativeUpdateFailure.download }
        defer { close(directoryFD) }
        var directoryStat = stat()
        guard fstat(directoryFD, &directoryStat) == 0, (directoryStat.st_mode & S_IFMT) == S_IFDIR,
              directoryStat.st_uid == getuid(), (directoryStat.st_mode & 0o7777) == 0o700 else { throw NativeUpdateFailure.download }
        let name = UUID().uuidString + ".zip"
        let target = directory.appendingPathComponent(name)
        let targetFD = openat(directoryFD, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard targetFD >= 0 else { throw NativeUpdateFailure.download }
        let destination = FileHandle(fileDescriptor: targetFD, closeOnDealloc: true)
        var completed = false
        defer {
            try? destination.close()
            if !completed { _ = unlinkat(directoryFD, name, 0) }
        }
        var sha = SHA256(); var length: Int64 = 0
        while let chunk = try source.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation(); length += Int64(chunk.count)
            guard length <= candidate.manifest.length else { throw NativeUpdateFailure.integrity }
            try destination.write(contentsOf: chunk)
            sha.update(data: chunk)
        }
        guard length == candidate.manifest.length, sha.finalize().map({ String(format: "%02x", $0) }).joined() == candidate.manifest.sha256 else { throw NativeUpdateFailure.integrity }
        try destination.synchronize()
        var outputStat = stat(), pathStat = stat()
        guard fstat(targetFD, &outputStat) == 0, fstatat(directoryFD, name, &pathStat, AT_SYMLINK_NOFOLLOW) == 0,
              (pathStat.st_mode & S_IFMT) == S_IFREG, outputStat.st_dev == pathStat.st_dev,
              outputStat.st_ino == pathStat.st_ino, outputStat.st_size == length else { throw NativeUpdateFailure.integrity }
        if candidate.manifest.schema == 2 {
            guard let publicKey else { throw NativeUpdateFailure.unconfigured }
            try Self.verifyArchive(candidate.manifest, publicKey: publicKey, archive: target)
        } else if candidate.manifest.schema == 3 {
            try UpdateZIPPreflight.validate(target, expectedRoot: ComponentUpdate.archiveRoot(channel: candidate.manifest.channel))
        }
        completed = true
        return target
    }
}

/// Schema 3 is an extension of the signed release manifest. Fixed destinations
/// keep component metadata from turning into a general file installation API.
struct ComponentUpdate: Codable {
    struct Artifact: Codable {
        let url: URL
        let length: Int64
        let sha256: String
        let expandedBytes: Int64
    }
    struct Module: Codable {
        let id: String
        let version: String
        let path: String
        let treeSHA256: String
        let artifact: Artifact
    }
    struct Plan {
        let reused: [Module]
        let downloads: [Module]
        let bytes: Int64
    }

    static let destinations = [
        "rf-fex": "Contents/Resources/Deployment/RF-FEX",
        "proton-je": "Contents/Resources/Deployment/Proton-JE",
        "runtime4": "Contents/Resources/Deployment/SteamLinuxRuntime_4"
    ]
    static let rootName = "HD2FXNative.app"
    static func archiveRoot(channel: String) -> String { channel == "beta" ? NativeReleaseService.betaRoot : rootName }
    let protocolVersion: Int
    let minimumBaseBuild: Int
    let targetTreeSHA256: String
    let targetBytes: Int64
    let core: Artifact
    let modules: [Module]

    private static func validHash(_ value: String) -> Bool {
        value.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil
    }

    func validate(version: String, build: Int, channel: String = "stable") throws {
        let beta = channel == "beta"
        let ids = Set(modules.map(\.id))
        let current: Set<String> = ["rf-fex", "proton-je"]
        guard protocolVersion == 1, minimumBaseBuild > 0, minimumBaseBuild < build,
              (1...NativeReleaseService.maximumArchiveBytes).contains(targetBytes),
              Self.validHash(targetTreeSHA256),
              ids.count == modules.count,
              ids.isEmpty || ids == current || (!beta && ids == Set(Self.destinations.keys)) else {
            throw NativeUpdateFailure.malformed
        }
        func validateArtifact(_ item: Artifact, name: String, currentTagOnly: Bool) throws {
            let parts = item.url.path.split(separator: "/")
            guard NativeUpdateHTTP.trusted(item.url), parts.count == 6,
                  parts[0] == "LSJOP", parts[1] == "helldivers2-fx-launcher",
                  parts[2] == "releases", parts[3] == "download", parts[5] == name,
                  (1...NativeReleaseService.maximumArchiveBytes).contains(item.length),
                  (1...targetBytes).contains(item.expandedBytes), Self.validHash(item.sha256) else {
                throw NativeUpdateFailure.malformed
            }
            let tag = String(parts[4])
            guard tag.hasPrefix("v"), (!currentTagOnly || tag == "v" + version),
                  !beta || NativeReleaseService.isBetaVersion(String(tag.dropFirst())) else { throw NativeUpdateFailure.malformed }
            _ = try NativeVersion(String(tag.dropFirst()))
        }
        let coreName = beta ? "HELLDIVERS2-FX-Launcher-v\(version)-core-arm64.zip" : "HD2FXNative-v\(version)-core-arm64.zip"
        try validateArtifact(core, name: coreName, currentTagOnly: true)
        var bytes = core.expandedBytes
        for item in modules {
            guard Self.destinations[item.id] == item.path, Self.validHash(item.treeSHA256),
                  item.version.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]{0,95}$"#, options: .regularExpression) != nil else {
                throw NativeUpdateFailure.malformed
            }
            let prefix = beta ? "beta-" : ""
            try validateArtifact(item.artifact, name: "\(prefix)\(item.id)-\(item.treeSHA256).zip", currentTagOnly: false)
            bytes += item.artifact.expandedBytes
        }
        guard bytes == targetBytes else { throw NativeUpdateFailure.malformed }
    }

    func plan(currentBuild: Int, fullBytes: Int64, fingerprint: (Module) throws -> String?) throws -> Plan? {
        guard !modules.isEmpty, currentBuild >= minimumBaseBuild else { return nil }
        var reused: [Module] = [], downloads: [Module] = []
        var bytes = core.length
        for item in modules {
            if try fingerprint(item) == item.treeSHA256 { reused.append(item) }
            else { downloads.append(item); bytes += item.artifact.length }
        }
        guard bytes < fullBytes else { return nil }
        return Plan(reused: reused, downloads: downloads, bytes: bytes)
    }

    static func fileDigest(_ url: URL, length: Int64) throws -> String {
        guard (0...NativeReleaseService.maximumArchiveBytes).contains(length) else { throw NativeUpdateFailure.integrity }
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw NativeUpdateFailure.integrity }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size == length else {
            throw NativeUpdateFailure.integrity
        }
        var sha = SHA256(), count: Int64 = 0
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation()
            count += Int64(chunk.count)
            guard count <= length else { throw NativeUpdateFailure.integrity }
            sha.update(data: chunk)
        }
        guard count == length else { throw NativeUpdateFailure.integrity }
        return hex(sha.finalize())
    }

    private static func hex(_ digest: SHA256.Digest) -> String { digest.map { String(format: "%02x", $0) }.joined() }

    /// Complete inventory of relative paths, type, permissions, lengths and content.
    /// The app's actual code signature is verified separately.
    static func tree(_ directory: URL, limit: Int64) throws -> (hash: String, bytes: Int64) {
        let fm = FileManager.default
        guard directory.path == directory.resolvingSymlinksInPath().path,
              let entries = fm.enumerator(atPath: directory.path),
              try directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw NativeUpdateFailure.integrity
        }
        var inventory: [UpdateArchiveEntry] = [.init(path: rootName, kind: .directory)]
        var records: [(String, String)] = []
        var bytes: Int64 = 0
        for case let name as String in entries {
            try Task.checkCancellation()
            let item = directory.appendingPathComponent(name)
            var metadata = stat()
            guard records.count < 19_998, lstat(item.path, &metadata) == 0,
                  metadata.st_mode & 0o7000 == 0 else { throw NativeUpdateFailure.integrity }
            let kind: UpdateArchiveEntry.Kind
            let payload: String
            switch metadata.st_mode & S_IFMT {
            case S_IFDIR:
                kind = .directory
                payload = "d"
            case S_IFLNK:
                let target = try fm.destinationOfSymbolicLink(atPath: item.path)
                kind = .symbolicLink(target)
                payload = "l\0" + target
                bytes += Int64(target.utf8.count)
            case S_IFREG:
                guard metadata.st_size >= 0, metadata.st_size <= limit - bytes else { throw NativeUpdateFailure.integrity }
                kind = .file
                bytes += metadata.st_size
                payload = "f\0\(metadata.st_size)\0" + (try fileDigest(item, length: metadata.st_size))
            default:
                throw NativeUpdateFailure.integrity
            }
            guard bytes <= limit else { throw NativeUpdateFailure.integrity }
            inventory.append(.init(path: rootName + "/" + name, kind: kind))
            records.append((name, "\(name)\0\(metadata.st_mode & 0o777)\0\(payload)\0"))
        }
        try UpdateArchivePathPolicy.validate(inventory, expectedRoot: rootName)
        var sha = SHA256()
        for record in records.sorted(by: { $0.0.utf8.lexicographicallyPrecedes($1.0.utf8) }) {
            sha.update(data: Data(record.1.utf8))
        }
        return (hex(sha.finalize()), bytes)
    }

    static func requireAbsent(_ item: URL) throws {
        var metadata = stat()
        guard lstat(item.path, &metadata) != 0, errno == ENOENT else { throw NativeUpdateFailure.integrity }
    }

    func verifyTarget(_ app: URL, manifest: NativeUpdateManifest, publicKey: Data) throws {
        if !modules.contains(where: { $0.id == "runtime4" }),
           let relative = Self.destinations["runtime4"] {
            try Self.requireAbsent(app.appendingPathComponent(relative))
        }
        let beta = manifest.channel == "beta"
        guard beta == (manifest.bundleID == NativeReleaseService.betaBundleID) else { throw NativeUpdateFailure.integrity }
        let expectedExecutable = beta ? "HELLDIVERS 2 FX Launcher Beta" : "HD2FXNative"
        let versionKey = beta ? "HD2BetaReleaseVersion" : "CFBundleShortVersionString"
        let inventory = try Self.tree(app, limit: targetBytes)
        guard inventory.hash == targetTreeSHA256, inventory.bytes == targetBytes,
              let bundle = Bundle(url: app), bundle.bundleIdentifier == manifest.bundleID,
              bundle.infoDictionary?["CFBundleExecutable"] as? String == expectedExecutable,
              bundle.infoDictionary?[versionKey] as? String == manifest.version,
              !beta || Self.betaBundleMatches(bundle, version: manifest.version),
              bundle.infoDictionary?["CFBundleVersion"] as? String == String(manifest.build),
              bundle.infoDictionary?["SUPublicEDKey"] as? String == publicKey.base64EncodedString(),
              let executable = bundle.executableURL,
              Bundle(url: app)?.executableArchitectures?.contains(NSNumber(value: CPU_TYPE_ARM64)) == true,
              executable.path == app.appendingPathComponent("Contents/MacOS/" + expectedExecutable).path else {
            throw NativeUpdateFailure.integrity
        }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckNestedCode | kSecCSCheckAllArchitectures), nil) == errSecSuccess else {
            throw NativeUpdateFailure.integrity
        }
    }

    static func betaBundleMatches(_ bundle: Bundle, version: String) -> Bool {
        let info = bundle.infoDictionary ?? [:]
        guard let numeric = info["CFBundleShortVersionString"] as? String,
              NativeReleaseService.isBetaVersion(version), version.hasPrefix(numeric + "-beta.") else { return false }
        return info["HD2UpdateChannel"] as? String == "beta" &&
            info["HD2UpdateServiceEnabled"] as? String == "YES" &&
            info["HD2UpdateDistributionReady"] as? String == "YES" &&
            info["HD2PreviewServiceReady"] as? String == "NO" &&
            (info["SUFeedURL"] as? String ?? "").isEmpty
    }

    static func extract(_ archive: URL, at directory: URL, expectedBytes: Int64, root: String = rootName) throws {
        guard try Int64(UpdateZIPPreflight.validate(archive, expectedRoot: root)) == expectedBytes else { throw NativeUpdateFailure.integrity }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        task.arguments = ["-x", "-k", archive.path, directory.path]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
        let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 180, execute: timeout)
        defer { timeout.cancel() }
        task.waitUntilExit()
        try Task.checkCancellation()
        guard task.terminationStatus == 0 else { throw NativeUpdateFailure.integrity }
    }
}

extension NativeReleaseService {
    func estimatedDownloadBytes(_ candidate: NativeUpdateCandidate, installed: URL) async -> Int64? {
        guard candidate.signatureVerified, let full = candidate.fullDownloadBytes else { return nil }
        do { return try componentPlan(candidate, installed: installed)?.bytes ?? full }
        catch { return nil }
    }

    private func componentPlan(_ candidate: NativeUpdateCandidate, installed: URL) throws -> ComponentUpdate.Plan? {
        let manifest = candidate.manifest
        guard manifest.schema == 3, let components = manifest.components else { return nil }
        guard candidate.signatureVerified, let publicKey,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey),
              key.isValidSignature(candidate.manifestSignature, for: candidate.manifestBytes) else {
            throw NativeUpdateFailure.signature
        }
        try components.validate(version: manifest.version, build: manifest.build, channel: manifest.channel)
        let build = Int(Bundle(url: installed)?.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
        return try components.plan(currentBuild: build, fullBytes: manifest.length) { item in
            do { return try ComponentUpdate.tree(installed.appendingPathComponent(item.path), limit: item.artifact.expandedBytes).hash }
            catch is CancellationError { throw CancellationError() }
            catch { return nil }
        }
    }

    /// Prepare outside the live bundle; the Helper authenticates the resulting
    /// tree again after staging it next to the installed App.
    func prepareUpdate(_ candidate: NativeUpdateCandidate, installed: URL, to cache: URL,
                       progress: @escaping @Sendable (Int64, Int64) -> Void,
                       verifying: @escaping @Sendable () async -> Void) async throws -> URL {
        let manifest = candidate.manifest
        let root = ComponentUpdate.archiveRoot(channel: manifest.channel)
        let fm = FileManager.default
        if let plan = try componentPlan(candidate, installed: installed), let components = manifest.components, let publicKey {
            progress(0, plan.bytes)
            let workspace = cache.appendingPathComponent(UUID().uuidString, isDirectory: true)
            do {
                try fm.createDirectory(at: cache, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                let attributes = try fm.attributesOfItem(atPath: cache.path)
                guard cache.path == cache.resolvingSymlinksInPath().path,
                      (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
                      (attributes[.posixPermissions] as? NSNumber)?.intValue == 0o700 else { throw NativeUpdateFailure.download }
                let free = try fm.attributesOfFileSystem(forPath: cache.path)[.systemFreeSize] as? NSNumber
                guard let free, free.int64Value > components.targetBytes + plan.bytes * 2 + 104_857_600 else {
                    throw NativeUpdateFailure.diskSpace
                }
                try fm.createDirectory(at: workspace, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                var received: Int64 = 0
                func fetch(_ artifact: ComponentUpdate.Artifact, into folder: URL) async throws {
                    let offset = received, total = plan.bytes
                    let temp = try await transport.download(from: artifact.url, limit: artifact.length) { bytes, _ in
                        progress(min(offset + max(0, bytes), total), total)
                    }
                    defer { try? fm.removeItem(at: temp) }
                    let archive = folder.appendingPathComponent("part.zip")
                    try fm.copyItem(at: temp, to: archive)
                    defer { try? fm.removeItem(at: archive) }
                    guard try ComponentUpdate.fileDigest(archive, length: artifact.length) == artifact.sha256 else {
                        throw NativeUpdateFailure.integrity
                    }
                    try ComponentUpdate.extract(archive, at: folder, expectedBytes: artifact.expandedBytes, root: root)
                    received += artifact.length
                    progress(received, total)
                }
                try await fetch(components.core, into: workspace)
                let app = workspace.appendingPathComponent(root, isDirectory: true)
                for relative in ComponentUpdate.destinations.values {
                    let destination = app.appendingPathComponent(relative)
                    try ComponentUpdate.requireAbsent(destination)
                    guard destination.standardizedFileURL.path == destination.resolvingSymlinksInPath().path else {
                        throw NativeUpdateFailure.integrity
                    }
                }
                for item in plan.reused {
                    try fm.copyItem(at: installed.appendingPathComponent(item.path), to: app.appendingPathComponent(item.path))
                }
                for item in plan.downloads {
                    let stage = workspace.appendingPathComponent(item.id, isDirectory: true)
                    try fm.createDirectory(at: stage, withIntermediateDirectories: false)
                    try await fetch(item.artifact, into: stage)
                    let component = stage.appendingPathComponent(root).appendingPathComponent(item.path)
                    guard try ComponentUpdate.tree(component, limit: item.artifact.expandedBytes).hash == item.treeSHA256 else {
                        throw NativeUpdateFailure.integrity
                    }
                    try fm.moveItem(at: component, to: app.appendingPathComponent(item.path))
                    try fm.removeItem(at: stage)
                }
                await verifying()
                try components.verifyTarget(app, manifest: manifest, publicKey: publicKey)
                try Task.checkCancellation()
                return app
            } catch {
                try? fm.removeItem(at: workspace)
                if Task.isCancelled || error is CancellationError { throw CancellationError() }
                Logger(subsystem: Self.bundleID, category: "updates").notice("Component update preparation failed; attempting verified full ZIP")
            }
        }
        progress(0, manifest.length)
        return try await download(candidate, to: cache, progress: progress, verifying: verifying)
    }
}

#if DEBUG
/// Real HTTP and helper acceptance on a separate signed test bundle. Remote
/// release identities remain canonical; only the test transport maps them to loopback.
struct LoopbackUpdateFixture: NativeUpdateTransport {
    let port: Int
    private func request(_ url: URL) throws -> URL {
        guard NativeUpdateHTTP.trusted(url), var local = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw NativeUpdateFailure.malformed
        }
        local.scheme = "http"; local.host = "127.0.0.1"; local.port = port
        guard let result = local.url else { throw NativeUpdateFailure.malformed }
        return result
    }

    private final class Delegate: NSObject, URLSessionTaskDelegate, URLSessionDownloadDelegate {
        let limit: Int64
        let progress: @Sendable (Int64, Int64) -> Void
        init(limit: Int64, progress: @escaping @Sendable (Int64, Int64) -> Void) {
            self.limit = limit; self.progress = progress
        }
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
            guard totalBytesWritten <= limit, totalBytesExpectedToWrite <= limit else { downloadTask.cancel(); return }
            progress(totalBytesWritten, limit)
        }
        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
    }

    func data(from url: URL, limit: Int) async throws -> Data {
        let file = try await download(from: url, limit: Int64(limit))
        defer { try? FileManager.default.removeItem(at: file) }
        return try Data(contentsOf: file)
    }
    func download(from url: URL, limit: Int64) async throws -> URL {
        try await download(from: url, limit: limit, progress: { _, _ in })
    }
    func download(from url: URL, limit: Int64, progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.httpCookieStorage = nil; config.urlCredentialStorage = nil; config.urlCache = nil
        config.timeoutIntervalForResource = 120
        let session = URLSession(configuration: config, delegate: Delegate(limit: limit, progress: progress), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (file, response) = try await session.download(from: request(url))
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.url?.host == "127.0.0.1", response.url?.port == port,
              let bytes = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              bytes > 0, Int64(bytes) <= limit else {
            try? FileManager.default.removeItem(at: file)
            throw NativeUpdateFailure.download
        }
        return file
    }
}
#endif

/// The GitHub metadata is only used for browser links, never for an update or install.
struct LauncherManualRelease {
    private static let releases = "/" + NativeUpdateHTTP.repository + "/releases"
    static let stableNotes = URL(string: "https://github.com" + releases + "/latest")!
    let tag: String
    let notes: URL
    let download: URL
    var body: String? = nil

    func summary(language: String) -> [String] {
        LauncherReleaseSummary.items(body, language: language)
    }

    static func latest(beta: Bool, transport: NativeUpdateTransport = NativeUpdateHTTP()) async throws -> Self? {
        let bytes = try await transport.data(from: NativeReleaseService.api, limit: 2_097_152)
        let releases = try JSONDecoder().decode([NativeRelease].self, from: bytes)
        let pattern = beta ? #"^v[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*$"# : #"^v[0-9]+\.[0-9]+\.[0-9]+$"#
        // Stable/archive metadata is independent from the signed in-app updater.
        let matches = releases.compactMap { release -> (NativeVersion, Self)? in
            guard !release.draft, release.prerelease == beta,
                  release.tag_name.range(of: pattern, options: .regularExpression) != nil,
                  let version = try? NativeVersion(String(release.tag_name.dropFirst())),
                  github(release.html_url, path: Self.releases + "/tag/" + release.tag_name) else { return nil }
            let name = "HELLDIVERS2-FX-Launcher-" + release.tag_name + "-arm64.dmg"
            let assets = release.assets.filter { $0.name == name }
            guard assets.count == 1, let asset = assets.first, asset.size > 0,
                  github(asset.browser_download_url, path: Self.releases + "/download/" + release.tag_name + "/" + name) else { return nil }
            return (version, Self(tag: release.tag_name, notes: release.html_url, download: asset.browser_download_url, body: release.body))
        }
        return matches.max { $0.0 < $1.0 }?.1
    }

    func isNewer(than installed: String) throws -> Bool {
        try NativeVersion(String(tag.dropFirst())) > NativeVersion(installed)
    }

    private static func github(_ url: URL, path: String) -> Bool {
        url.scheme == "https" && url.host == "github.com" && url.path == path
            && url.user == nil && url.password == nil && url.port == nil && url.query == nil && url.fragment == nil
    }
}

import Foundation

/// Only public, game-specific queries are scheduled. Nexus uses the original
/// page until there is an approved public application and an OAuth client.
extension ModFeed {
    static let standard: [ModFeed] = [
        .directory, GitHubMods.releases, GameBananaMods.popular, GameBananaMods.recent,
        GameBananaMods.next(ranked: true), GameBananaMods.next(ranked: false),
        GameBananaMods.details, GameBananaMods.moreDetails
    ] + (0..<3).map { GitHubMods.repository($0) }
}

enum GitHubMods {
    private static func coordinates(_ url: URL) -> (repo: String, tag: String)? {
        guard ModDirectory.safe(url), url.host == "github.com", url.query == nil, url.fragment == nil,
              let parts = url.path(percentEncoded: true).wholeMatch(
                of: #/\/([A-Za-z0-9_-]+\/[A-Za-z0-9._-]+)\/releases\/tag\/([A-Za-z0-9._-]+)/#),
              parts.2 != ".", parts.2 != ".." else { return nil }
        return (String(parts.1), String(parts.2))
    }

    static func assetURL(source: URL, filename: String) -> URL? {
        guard let pair = coordinates(source),
              let url = URL(string: "https://github.com/\(pair.repo)/releases/download/\(pair.tag)/\(filename)"),
              ModDirectory.acceptsDownload(url, source: source, platform: .github) else { return nil }
        return url
    }

    /// At most one query per distinct, catalogued repository in this
    /// refresh. Neither scrolling nor opening details contacts the API.
    static func repository(_ index: Int) -> ModFeed {
        ModFeed(key: "github-assets-\(index)", address: "https://api.github.com/repos/", batchQuery: { batches in
            var repos = Set(batches.filter { $0.catalogBuild != nil }.flatMap(\.items).compactMap { item -> String? in
                guard item.platform == .github, item.downloadURL != nil || item.releaseAsset != nil,
                      let pair = coordinates(item.originalURL),
                      pair.repo.lowercased() != "zer0theobserver/mdl3-preview" else { return nil }
                return pair.repo
            }).sorted()
            if batches.contains(where: { $0.releases?.published.isEmpty == false }) {
                let owner = "LSJOP/helldivers2-fx-launcher"
                repos.removeAll { $0.lowercased() == owner.lowercased() }
                repos.insert(owner, at: 0)
            }
            return repos.indices.contains(index) ? repos[index] + (repos[index] == "LSJOP/helldivers2-fx-launcher" ? "/releases?per_page=50" : "/releases?per_page=10") : nil
        }) { try parse($0, catalog: $1) }
    }

    static func enrich(_ item: ModListing, batches: [ModFeedBatch]) -> (ModListing, ModMetric?) {
        let url = item.downloadURL ?? item.releaseAsset.flatMap { assetURL(source: item.originalURL, filename: $0) }
        guard let url, let metric = batches.compactMap({ $0.releaseFiles[url] }).first,
              let digest = metric.digest, let size = metric.fileSize, size > 0, size <= 256 << 20,
              item.sha256 == nil || digest == item.sha256, item.fileSize == nil || size == item.fileSize,
              ModDirectory.acceptsDownload(url, source: item.originalURL, platform: .github)
        else { return (item, nil) }
        var updated = item
        if item.downloadURL == nil, item.allowProviderDownload == true, item.releaseAsset != nil,
           !["framework", "data", "unknown"].contains(item.category) {
            updated.downloadURL = url
            updated.sha256 = digest
            updated.fileSize = size
        }
        return (updated, metric)
    }

    static let releases = ModFeed(key: "github-mdl3",
        address: "https://api.github.com/repos/Zer0TheObserver/MDL3-preview/releases?per_page=10") {
        try parse($0, catalog: $1)
    }

    private struct Release: Decodable {
        struct Asset: Decodable {
            let browser_download_url: URL
            let size: Int
            let digest: String?
            let download_count: Int
            let updated_at: Date?
        }
        let draft: Bool
        let published_at: Date?
        let assets: [Asset]
    }

    static func parse(_ data: Data, catalog: ModCatalog) throws -> ModFeedBatch {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let releases = try decoder.decode([Release].self, from: data)
        var batch = ModFeedBatch()
        for release in releases where !release.draft {
            for asset in release.assets where asset.download_count >= 0 {
                guard let value = asset.digest, value.hasPrefix("sha256:") else { continue }
                let digest = String(value.dropFirst(7))
                guard ModDirectory.validSHA(digest) else { continue }
                batch.releaseFiles[asset.browser_download_url] = ModMetric(platform: .github, downloads: asset.download_count,
                    publishedAt: release.published_at, updatedAt: asset.updated_at, fileSize: asset.size,
                    digest: digest, assetURL: asset.browser_download_url)
            }
        }
        // Use the exact release asset. A repository, a newer preview and a
        // second component from this same ZIP are not additional downloads.
        for entry in catalog.items {
            guard let url = entry.download, let digest = entry.packageSHA else { continue }
            for release in releases where !release.draft {
                guard let asset = release.assets.first(where: { $0.browser_download_url == url }),
                      asset.size == entry.downloadBytes, asset.digest == "sha256:" + digest,
                      asset.download_count >= 0 else { continue }
                batch.metrics[entry.id] = ModMetric(platform: .github, downloads: asset.download_count,
                    publishedAt: release.published_at, updatedAt: asset.updated_at, version: entry.version,
                    fileSize: asset.size, digest: digest, assetURL: url)
                break
            }
        }
        return batch
    }
}

struct ModProviderFile: Codable, Equatable, Sendable {
    let submission: Int
    let file: Int
    let bytes: Int
    let checksum: String
    let suffix: String
    let url: URL

    func matches(_ listing: ModListing) -> Bool {
        listing.platform == .gamebanana && listing.originalURL.absoluteString == "https://gamebanana.com/mods/\(submission)" &&
            (1...999_999_999).contains(submission) && (1...999_999_999).contains(file) &&
            url.absoluteString == "https://gamebanana.com/dl/\(file)" &&
            (listing.downloadURL == nil || listing.downloadURL == url) &&
            (listing.fileSize == nil || listing.fileSize == bytes) && (1...(256 << 20)).contains(bytes) &&
            checksum.wholeMatch(of: #/[0-9a-f]{32}/#) != nil && ModArchive.containerSuffix("file." + suffix) == suffix
    }
}

enum GameBananaMods {
    private static let base = "https://gamebanana.com/apiv11/Mod/"
    private static let index = base + "Index?_aFilters%5BGeneric_Game%5D=20276&_nPerpage=30&_sSort="
    static let popular = ModFeed(key: "gb-likes", address: index + "Generic_MostLiked") { data, _ in
        try parseIndex(data, ranked: true)
    }
    static let recent = ModFeed(key: "gb-recent", address: index + "Generic_NewAndUpdated") { data, _ in
        try parseIndex(data, ranked: false)
    }
    // Only request a continuation if the official index actually has one.
    // Local page changes never call the adapters. Bound the two ranked feeds
    // to 60 entries each and fetch metadata in batches of at most 60 IDs.
    static func next(ranked: Bool) -> ModFeed {
        let key = ranked ? popular.key : recent.key
        return ModFeed(key: key + "-2", address: (ranked ? popular : recent).address + "&_nPage=",
                       batchQuery: { batches in batches.contains { $0.followingPage == key } ? "2" : nil }) {
            data, _ in try parseIndex(data, ranked: ranked, offset: 30)
        }
    }
    static let details = detailPage(offset: 0)
    static let moreDetails = detailPage(offset: 60)
    private static func detailPage(offset: Int) -> ModFeed {
        ModFeed(key: offset == 0 ? "gb-details" : "gb-details-2", address: base +
        "Multi?_csvProperties=_idRow,_sVersion,_nDownloadCount,_sDescription,_aFiles,_aGame," +
        "_aCategory,_sText,_aPreviewMedia,_sLicense&_csvRowIds=",
        batchQuery: { records in
            let ids = Set(records.flatMap(\.items).compactMap { item -> Int? in
                guard item.platform == .gamebanana, let id = Int(item.originalURL.lastPathComponent),
                      (1...999_999_999).contains(id) else { return nil }
                return id
            })
            let page = ids.sorted().dropFirst(offset).prefix(60)
            return page.isEmpty ? nil : page.map(String.init).joined(separator: ",")
        }) { data, _ in try parseDetails(data) }
    }

    private struct Game: Decodable { let _idRow: Int }
    private struct Category: Decodable { let _sName: String? }
    private struct Page: Decodable {
        struct Metadata: Decodable { let _nRecordCount: Int? }
        let _aMetadata: Metadata?
        struct User: Decodable { let _sName, _sProfileUrl: String? }
        struct Media: Decodable {
            private struct Group: Decodable { let _aImages: [Preview]? }
            init(from decoder: Decoder) {
                // Missing or malformed optional artwork must not discard
                // the rest of an otherwise valid public index.
                _aImages = (try? Group(from: decoder))?._aImages
            }
            struct Preview: Decodable {
                let _sBaseUrl, _sFile220, _sFile530, _sFile800, _sFile, _sType: String?
                func link(_ file: String?) -> String? {
                    guard _sType == "screenshot", _sBaseUrl == "https://images.gamebanana.com/img/ss/mods",
                          let file, !file.contains("/"), !file.contains("%") else { return nil }
                    return ModImages.approved("https://images.gamebanana.com/img/ss/mods/" + file)?.absoluteString
                }
            }
            let _aImages: [Preview]?
            var preview: ModPlatformPreview? {
                let images = (_aImages ?? []).prefix(16).compactMap { picture -> (String, String?)? in
                    let small = picture.link(picture._sFile530) ?? picture.link(picture._sFile220)
                    guard let original = picture.link(picture._sFile) ?? picture.link(picture._sFile800) ?? small
                    else { return nil }
                    return (original, small)
                }
                guard let first = images.first else { return nil }
                return ModPlatformPreview(thumbnail: first.1, originals: images.map(\.0))
            }
        }
        struct Row: Decodable {
            let _idRow: Int
            let _aGame: Game?
            let _sName, _sProfileUrl, _sVersion, _sModelName, _sInitialVisibility: String?
            let _bHasFiles, _bHasContentRatings, _bIsObsolete: Bool?
            let _aSubmitter: User?
            let _tsDateAdded, _tsDateModified, _tsDateUpdated, _nLikeCount: Int?
            let _aPreviewMedia: Media?
            let _aRootCategory: Category?
        }
        let _aRecords: [Row]
    }
    private struct Details: Decodable {
        struct File: Decodable {
            let _idRow: Int?
            let _sFile, _sMd5Checksum, _sAnalysisState, _sAnalysisResult, _sAvState, _sAvResult: String?
            let _bHasContents: Bool?
            let _nFilesize: Int?
            let _bIsArchived: Bool?
            let _sVersion, _sDownloadUrl: String?
        }
        let _idRow: Int
        let _aGame: Game?
        let _nDownloadCount: Int?
        let _sVersion, _sDescription, _sText, _sLicense: String?
        let _aCategory: Category?
        let _aPreviewMedia: Page.Media?
        let _aFiles: [File]?
    }

    private static func clean(_ value: String?, length: Int = 120) -> String {
        guard let value else { return "" }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.unicodeScalars.contains(where: { $0.properties.isBidiControl ||
            CharacterSet.controlCharacters.contains($0) }), !text.contains("<") else { return "" }
        return String(text.prefix(length))
    }

    // Never render or follow the HTML returned by Multi. Retain at most the
    // first plain paragraph, without embedded links, scripts or credit blocks.
    private static func firstLine(_ value: String?) -> String {
        guard let value else { return "" }
        let line = String(value.prefix(1024))
            .replacing(#/(?i)<br\s*\/?>|<\/p>/#, with: "\n")
            .replacing(#/(?i)<\/?(?:p|strong|b|i|em)>/#, with: "")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .split(whereSeparator: \.isNewline).first
        guard let line, !line.contains("://"), !line.contains(">") else { return "" }
        return clean(String(line), length: 360)
    }

    static func parseIndex(_ data: Data, ranked: Bool, offset start: Int = 0) throws -> ModFeedBatch {
        func date(_ time: Int?) -> Date? {
            guard let time, (1_700_000_000...4_102_444_800).contains(time) else { return nil }
            return Date(timeIntervalSince1970: TimeInterval(time))
        }
        let page = try JSONDecoder().decode(Page.self, from: data)
        guard page._aRecords.count <= 30, page._aRecords.allSatisfy({ $0._aGame?._idRow == 20276 })
        else { throw ModFailure(.catalog) }
        var batch = ModFeedBatch()
        if start == 0, page._aRecords.count == 30, (page._aMetadata?._nRecordCount ?? 0) > 30 {
            batch.followingPage = ranked ? popular.key : recent.key
        }
        for (offset, row) in page._aRecords.enumerated() {
            let name = clean(row._sName)
            let author = clean(row._aSubmitter?._sName)
            guard (1...999_999_999).contains(row._idRow), row._sModelName == "Mod", row._bHasFiles == true,
                  row._bHasContentRatings == false, row._sInitialVisibility == "show", row._bIsObsolete == false,
                  !name.isEmpty, !author.isEmpty, let url = URL(string: "https://gamebanana.com/mods/\(row._idRow)"),
                  row._sProfileUrl == url.absoluteString else { continue }
            let id = "gb-\(row._idRow)"
            var user: URL?
            if let address = row._aSubmitter?._sProfileUrl,
               address.wholeMatch(of: #/https:\/\/gamebanana\.com\/members\/[1-9][0-9]*/#) != nil {
                user = URL(string: address)
            }
            let published = date(row._tsDateAdded)
            let updated = date(max(row._tsDateModified ?? 0, row._tsDateUpdated ?? 0)) ?? published
            let version = ModVersion.label(row._sVersion) ?? ""
            let function = GameBananaDescription.function(row._aRootCategory?._sName, text: "")
            batch.items.append(ModListing(id: id, platform: .gamebanana, name: name,
                summary: .init(en: "", zhCN: ""), author: author, authorURL: user,
                cover: "shippingbox", category: "unknown", recommended: false,
                version: version, fileSize: nil, originalURL: url, downloadURL: nil, dependencies: [:],
                gameBuild: nil, compatibility: .unknown, sha256: nil, publishedAt: published, updatedAt: updated,
                functionalCategory: function?.rawValue))
            let rank = ranked && (row._nLikeCount ?? 0) > 0 ? start + offset + 1 : nil
            batch.metrics[id] = ModMetric(platform: .gamebanana, hotRank: rank,
                                          version: version.isEmpty ? nil : version, preview: row._aPreviewMedia?.preview)
        }
        return batch
    }

    static func parseDetails(_ data: Data) throws -> ModFeedBatch {
        let rows = try JSONDecoder().decode([Details].self, from: data)
        guard rows.count <= 60, rows.allSatisfy({ $0._aGame?._idRow == 20276 }) else { throw ModFailure(.catalog) }
        var batch = ModFeedBatch()
        for row in rows {
            let files = (row._aFiles ?? []).filter { $0._bIsArchived == false }
            let versions = Set(([row._sVersion] + files.map(\._sVersion)).compactMap(ModVersion.label))
            let version = versions.count == 1 ? versions.first : nil
            var size: Int?, url: URL?
            var verified: ModProviderFile?
            if versions.count <= 1, files.count == 1, let file = files.first,
               let count = file._nFilesize, count > 0, let address = file._sDownloadUrl,
               address.wholeMatch(of: #/https:\/\/gamebanana\.com\/dl\/[1-9][0-9]*/#) != nil {
                size = count
                url = URL(string: address)
                if let url, let identifier = file._idRow, address == "https://gamebanana.com/dl/\(identifier)",
                   let filename = file._sFile, !filename.contains("/"), !filename.contains("\\"),
                   let suffix = ModArchive.containerSuffix(filename), let checksum = file._sMd5Checksum?.lowercased(),
                   checksum.wholeMatch(of: #/[0-9a-f]{32}/#) != nil, (1...(256 << 20)).contains(count),
                   file._bHasContents == true, file._sAnalysisState == "done", file._sAnalysisResult == "ok",
                   file._sAvState == "done", file._sAvResult == "clean" {
                    verified = ModProviderFile(submission: row._idRow, file: identifier, bytes: count,
                                               checksum: checksum, suffix: suffix, url: url)
                }
            }
            let count = row._nDownloadCount.flatMap { $0 >= 0 ? $0 : nil }
            let short = firstLine(row._sDescription)
            let line = firstLine(row._sText)
            let function = GameBananaDescription.function(row._aCategory?._sName, text: short + " " + line)
            let summary = GameBananaDescription.describe(short: short, firstLine: line, category: function)
            batch.metrics["gb-\(row._idRow)"] = ModMetric(platform: .gamebanana, downloads: count,
                version: version, fileSize: size, summary: summary, assetURL: url, inferredFunction: function,
                versionConflict: versions.count > 1, preview: row._aPreviewMedia?.preview,
                previewLicense: ModPlatformPreview.License(declaration: row._sLicense), isDetail: true,
                providerFile: verified, originalDescription: line.isEmpty ? (short.isEmpty ? nil : short) : line)
        }
        return batch
    }
}

extension GameBananaMods {
    /// The two public indexes may straddle a release. Show a version only
    /// when the post, active files and both indexes agree where populated.
    static func enrich(_ item: ModListing, rows: [ModListing], metrics: [ModMetric], providerOnly: Bool) -> ModListing {
        let detail = metrics.first { $0.platform == .gamebanana && $0.isDetail }
        var result = item
        if providerOnly {
            let versions = Set((rows.map(\.version) + [detail?.version ?? ""]).compactMap(ModVersion.label))
            result.version = versions.count == 1 && detail?.versionConflict != true ? (versions.first ?? "") : ""
            if let summary = detail?.summary { result.summary = summary }
            if result.functionalCategory == nil { result.functionalCategory = detail?.inferredFunction?.rawValue }
        }
        guard let profile = item.authorURL, !rows.isEmpty, rows.allSatisfy({
            $0.author == item.author && $0.authorURL == profile && $0.originalURL == item.originalURL
        }) else { return result }
        if result.functionalCategory == nil, result.category == "unknown" {
            result.functionalCategory = detail?.inferredFunction?.rawValue ?? rows.first?.functionalCategory
        }
        result.originalDescription = detail?.originalDescription
        let labels = Set((rows.map(\.version) + [item.version, detail?.version ?? ""]).compactMap(ModVersion.label))
        // A maintainer may supply the digest without hard-coding a transient
        // file URL. The transfer must also satisfy that stronger pin.
        if labels.count <= 1, detail?.versionConflict != true, item.allowProviderDownload != false,
           let file = detail?.providerFile, file.matches(result), item.downloadURL == nil {
            result.providerFile = file
        }
        // Directory veto always wins. For API-only rows the author, source,
        // attribution and an understood public license are all required.
        guard item.usePlatformImages != false,
              item.usePlatformImages == true || detail?.previewLicense != nil,
              var preview = detail?.preview ?? metrics.first(where: { $0.preview != nil })?.preview else {
            return result
        }
        preview.license = detail?.previewLicense
        result.platformPreview = preview
        return result
    }
}

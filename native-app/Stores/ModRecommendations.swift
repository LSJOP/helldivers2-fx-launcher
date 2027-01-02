import Foundation
import Observation

/// The root view owns the task lifetime. Changing pages does not poll the
/// network. Game dispatch cancels even an in-flight request or a long sleep.
@MainActor @Observable
final class ModRecommendations {
    @ObservationIgnored weak var manager: ModManager?
    private let refresh = ModRefresh(feeds: ModFeed.standard)
    private(set) var revision: UUID?
    private(set) var snapshot = ModFeedSnapshot()
    private(set) var offers: [ModOffer] = [] {
        didSet {
            offersByInstallID = Dictionary(offers.map { ($0.entry.installID, $0) }, uniquingKeysWith: { first, _ in first })
            targetIndex = ModTargetIndex(offers)
        }
    }
    private(set) var offersByInstallID: [String: ModOffer] = [:]
    private(set) var targetIndex = ModTargetIndex()
    private let verification = ModVerificationStore()
    private(set) var evidence = ModEvidence()
    private(set) var refreshing = false
    @ObservationIgnored private var manual = false
    @ObservationIgnored private var prepared = false

    func previewBundled(_ catalog: ModCatalog) {
        guard !prepared else { return }
        offers = ModOffer.collect(catalog: catalog, snapshot: snapshot)
    }

    /// A diagnostic scan may consult saved evidence, but only opening the
    /// regular MOD view starts the existing optional refresh schedule.
    func loadForInspection(_ catalog: ModCatalog) async {
        guard !prepared, !NativeLocalization.isolatedUXSmoke else { return }
        let cached = await refresh.current(catalog: catalog)
        guard !prepared else { return }
        await receive(cached, catalog: catalog)
    }

    func prepare(_ catalog: ModCatalog) async {
        guard !prepared else { return }
        prepared = true
        offers = ModOffer.collect(catalog: catalog, snapshot: snapshot)
        guard !NativeLocalization.isolatedUXSmoke else {
            #if DEBUG
            if Bundle.main.bundleIdentifier?.hasPrefix("com.lsjop.helldivers2fx.native.readme.") == true,
               Bundle.main.object(forInfoDictionaryKey: "HD2UpdateServiceEnabled") as? String == "NO",
               ProcessInfo.processInfo.arguments.contains("--mod-browser-review") {
                await receive(await refresh.current(catalog: catalog), catalog: catalog)
            }
            #endif
            return
        }
        await receive(await refresh.current(catalog: catalog), catalog: catalog)
        revision = UUID()
    }

    var userRequested: Bool { manual }

    func request() -> Bool {
        guard revision != nil, !refreshing, !manual, snapshot.manualAvailable <= Date() else { return false }
        manual = true
        revision = UUID()
        return true
    }

    private func receive(_ value: ModFeedSnapshot, catalog: ModCatalog) async {
        evidence = await verification.synchronize(value.batches.flatMap(\.verifications))
        snapshot = value
        if let manager {
            await manager.receiveReleases(value)
        } else { offers = ModOffer.collect(catalog: catalog, snapshot: value) }
    }

    func rebuild(_ base: ModCatalog, selected: [String:FXModRelease], build: String?) {
        let published = selected.values.sorted { $0.id < $1.id }.map { release in
            let target = build.flatMap { release.builds.contains($0) ? $0 : nil } ?? release.builds[0]
            let pin = base[release.id]
            var offer = ModOffer(entry: release.entry(pin, build: target),
                                 listing: release.listing(for: pin, build: target),
                                 size: release.bytes, publishedAt: release.publishedAt,
                                 updatedAt: release.publishedAt, release: release)
            for batch in snapshot.batches {
                if let metric = batch.releaseFiles[release.downloadURL], metric.digest == release.sha256,
                   metric.fileSize == release.bytes { offer.downloads = metric.downloads; break }
            }
            return offer
        }
        let others = ModOffer.collect(catalog: base, snapshot: snapshot).filter { selected[$0.id] == nil }
        offers = published + others
    }

    func record(_ result: ModVerification.Result, item: ModInventory.Item, inventory: ModInventory) async throws {
        evidence = try await verification.record(result, item: item, inventory: inventory)
    }

    func schedule(_ catalog: ModCatalog?, state: AppState) async {
        guard let catalog, let revision, !NativeLocalization.isolatedUXSmoke else { return }
        guard state.canRequestFXAction || (manual && state.gameRunningForUpdate == true) else {
            manual = false
            refreshing = false
            return
        }
        defer { if revision == self.revision { refreshing = false } }
        while !Task.isCancelled && (state.canRequestFXAction || manual) && revision == self.revision {
            let wait = snapshot.nextAutomatic.timeIntervalSinceNow
            if !manual, wait > 0 {
                do { try await Task.sleep(for: .seconds(min(wait, ModRefresh.interval)), tolerance: .seconds(1)) }
                catch { return }
                continue
            }
            let requested = manual
            refreshing = true
            let value = await refresh.refresh(catalog: catalog, manual: requested)
            guard !Task.isCancelled, state.canRequestFXAction || requested, revision == self.revision else { return }
            await receive(value, catalog: catalog)
            manual = false
            refreshing = false
            guard state.canRequestFXAction else { return }
            manager?.considerAutomaticUpdates()
            // Rapid suspend/resume may race a cancelled request winding down.
            if value.nextAutomatic <= Date() {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }
}

extension ModManager {
    var filtered: Bool { officialOnly || favoritesOnly || !query.isEmpty || !category.isEmpty || filter != .all || platform != nil }

    var results: [ModOffer] {
        let pending = filter == .updates ? Set(updates.filter { !$0.ignored }.map(\.id)) : []
        let visited = feed == .viewed ? Dictionary(preferences.viewed.enumerated().map { ($1, $0) },
                                                   uniquingKeysWith: min) : [:]
        let entries = recommendations.offers.filter { offer in
            let entry = offer.entry
            if officialOnly && !entry.official { return false }
            if filter == .updates && !pending.contains(entry.installID) { return false }
            if favoritesOnly && preferences.favorites[entry.id] == nil { return false }
            guard (platform == nil || platform == offer.platform), category.isEmpty || category == offer.categoryKey,
                  matchesStatus(entry.hostHUD ? hostItem : inventory?[entry.installID]) else { return false }
            if !query.isEmpty {
                let text = [entry.name, entry.author, offer.platform.brand, offer.listing?.summary.en ?? "",
                            offer.listing?.summary.zhCN ?? ""] + (offer.listing?.replacements.flatMap(\.terms) ?? [])
                if !text.contains(where: { $0.localizedCaseInsensitiveContains(query) }) { return false }
            }
            switch feed {
            case .hot: return offer.rank != nil && compatibility(of: offer) != .incompatible
            case .recent: return offer.publishedAt != nil || offer.updatedAt != nil
            case .viewed: return visited[offer.id] != nil
            case .featured, .favorites: return true
            }
        }
        if onlineSort == .standard {
            switch feed {
            case .hot: return ModSort.popularity.sort(entries)
            case .recent: return ModSort.updated.sort(entries)
            case .viewed: return entries.sorted { (visited[$0.id] ?? .max) < (visited[$1.id] ?? .max) }
            case .featured where !filtered: return entries.filter(\.recommended) + entries.filter { !$0.recommended }
            default: return entries
            }
        }
        return onlineSort.sort(entries)
    }

    func matchesStatus(_ item: ModInventory.Item?) -> Bool {
        switch filter {
        case .all, .updates: true
        case .enabled: item?.enabled == true
        case .disabled: item?.enabled == false
        case .absent: inventory != nil && item == nil
        case .attention: item.map { $0.changed || $0.stale || $0.dependencyIssue || !$0.managed } ?? false
        }
    }

    func source(of item: ModInventory.Item) -> ModPlatform {
        savedListings[item.id]?.platform ?? catalog?[item.id]?.platform ?? offer(for: item.id)?.platform
            ?? history.source(for: item.id) ?? .local
    }

    func categoryKey(for item: ModInventory.Item) -> String {
        if let current = offer(for: item.id) { return current.categoryKey }
        let saved = savedListings[item.id]
        if item.category == "text", saved?.functionalCategory == nil { return "text" }
        return saved?.function.rawValue ??
            ModFunction.resolve(id: item.sourceID ?? item.id, category: item.category).rawValue
    }

    func canMove(_ from: ModInventory.Item, to other: ModInventory.Item) -> Bool {
        guard live, from.id != other.id, from.managed, other.managed, !working,
              inventory?.pending == false, !hasAttention,
              catalog?[from.id]?.component != true, catalog?[other.id]?.component != true,
              let banks = from.banks, let target = other.banks else { return false }
        return !Set(banks).isDisjoint(with: target)
    }

    func neighbor(_ item: ModInventory.Item, above: Bool) -> ModInventory.Item? {
        let items = managed
        if above {
            return items.last { $0.order < item.order && canMove(item, to: $0) }
        }
        return items.first { $0.order > item.order && canMove(item, to: $0) }
    }

    func allowDrag(_ item: ModInventory.Item) -> Bool {
        !filtered && (installedSort == .priority || installedSort == .standard) &&
            managed.contains { canMove(item, to: $0) }
    }

    @discardableResult
    func move(_ key: String, to target: ModInventory.Item) -> Bool {
        guard let item = inventory?[key], canMove(item, to: target) else { return false }
        run(.move, ids: [key, target.id])
        return true
    }
}

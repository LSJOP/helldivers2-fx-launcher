import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class ModManager {
    enum Tab { case featured, hot, recent, installed, local }
    enum Filter: CaseIterable { case all, enabled, disabled, attention, absent }
    enum Phase { case reading, checking, downloading, transferring, applying }

    private let service = ModGuestService()
    let recommendations = ModRecommendations()
    private(set) var history = ModHistory.Snapshot()
    private(set) var progress: ModProgress?
    private(set) var retry: (@MainActor () -> Void)?
    @ObservationIgnored private var applying: ModImport?
    @ObservationIgnored private var operationID: UUID?
    private(set) var overlapRequest: ModRequest?
    private(set) var dragSession = UUID()
    @ObservationIgnored private weak var app: AppState?
    private let library = ModLibrary()
    private var scope: String?
    private var targetRoot = ""
    private var connection = UUID()
    private(set) var lastSync: Date?
    private(set) var savedListings: [String: ModListing] = [:]
    private(set) var storageError = false
    private(set) var preferences = ModPreferences()
    var updates: [ModUpdate] {
        guard let catalog, let inventory, !inventory.items.isEmpty else { return [] }
        let blocked = Set(recommendations.offers.filter { compatibility(of: $0) == .incompatible }
            .map { $0.entry.installID })
        return ModUpdate.available(in: inventory, offers: recommendations.offers, catalog: catalog,
                                   ignored: preferences.ignored, incompatible: blocked)
    }

    var favoriteUpdates: [ModOffer] {
        recommendations.offers.filter { offer in
            guard let version = preferences.favorites[offer.id] else { return false }
            return ModVersion.newer(offer.latest, than: version) &&
                preferences.ignored[offer.entry.installID] != offer.latest &&
                inventory?[offer.entry.installID]?.version != offer.latest
        }
    }
    var live: Bool { inventory?.token.isEmpty == false }
    var canInspect: Bool {
        guard let app else { return false }
        return app.selectedFXRunning == true && app.credentialConnectionStatus == "connected" &&
            app.canRequestFXAction && !app.tasks.busy && !NativeLocalization.isolatedUXSmoke
    }
    var canLoadMedia: Bool { app?.canRequestFXAction == true && !NativeLocalization.isolatedUXSmoke }
    @ObservationIgnored private var scanRequested = false
    private(set) var catalog: ModCatalog?
    private(set) var inventory: ModInventory? { didSet { dragSession = UUID(); filterItems() } }
    private(set) var visible: [ModInventory.Item] = []
    private(set) var components: [ModInventory.Item] = []
    private(set) var staged: ModImport?
    private(set) var phase: Phase?
    private(set) var failure: ModFailure?
    private(set) var nativeError: ErrorState?
    private(set) var success = false
    private(set) var firstSetup = false
    private(set) var confirmation: ModRequest?
    var includeUnused = false
    var cleanConfig = false
    var tab: Tab = .featured {
        didSet { if tab == .installed && filter == .absent { filter = .all } }
    }
    var filter: Filter = .all { didSet { filterItems() } }
    var query = "" { didSet { filterItems() } }
    var category = "" { didSet { filterItems() } }
    var platform: ModPlatform? { didSet { filterItems() } }
    var showHistory = false
    var favoritesOnly = false { didSet { filterItems() } }
    var showProfiles = false
    var gallery: ModListing?
    var galleryIndex = 0
    private(set) var cacheBytes = 0
    private(set) var cachedName: String?
    var onlineSort = restoredSort("NativeModOnlineSort", allowed: ModSort.online) {
        didSet { saveSort(onlineSort, key: "NativeModOnlineSort") }
    }
    var installedSort = restoredSort("NativeModLibrarySort", allowed: ModSort.library) {
        didSet { saveSort(installedSort, key: "NativeModLibrarySort"); filterItems() }
    }
    var sort: ModSort {
        get { tab == .installed ? installedSort : onlineSort }
        set { if tab == .installed { installedSort = newValue } else { onlineSort = newValue } }
    }
    private static func restoredSort(_ key: String, allowed: [ModSort]) -> ModSort {
        guard !NativeLocalization.isolatedUXSmoke, let value = UserDefaults.standard.string(forKey: key),
              let sort = ModSort(rawValue: value), allowed.contains(sort) else { return .standard }
        return sort
    }
    private func saveSort(_ sort: ModSort, key: String) {
        if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(sort.rawValue, forKey: key) }
    }
    var expanded: Set<String> = []
    var selected: Set<String> = []
    var showComponents = false
    var showPrerequisites = false
    var showReferences = false
    var working: Bool { phase != nil }
    var hasAttention: Bool { inventory?.items.contains { $0.changed || $0.stale || $0.dependencyIssue } == true }
    var managed: [ModInventory.Item] { inventory?.items.filter(\.managed) ?? [] }
    var external: [ModInventory.Item] { inventory?.items.filter { $0.origin == "external" } ?? [] }
    var present: Set<String> { Set(inventory?.items.map(\.id) ?? []) }
    var needed: [ModCatalog.Entry] {
        guard let catalog, let staged else { return [] }
        let ids = catalog.missing(for: staged.packages, installed: present)
        return catalog.items.filter { ids.contains($0.id) }
    }
    var previewIssue: ModFailure? {
        guard let inventory, let catalog, let staged else { return nil }
        return blockedInstall(staged) ?? staged.previewIssue(in: inventory, catalog: catalog)
    }

    private func blockedInstall(_ batch: ModImport) -> ModFailure? {
        guard let catalog, let inventory else { return .init(.catalog) }
        let required = catalog.dependencies(of: batch.packages.map(\.id),
            declared: batch.packages.flatMap { $0.requires?.keys.map { $0 } ?? [] })
        if !required.isDisjoint(with: incompatibleIDs.subtracting(batch.packages.map(\.id))) { return .init(.version) }
        let missing = catalog.missing(for: batch.packages, installed: present)
        let plan = batch.packages + missing.sorted().compactMap { catalog[$0]?.package }
        for package in plan {
            let offer = offer(for: package.id)
            let listing = offer?.listing ?? savedListings[package.id]
            if listing?.version == package.version && listing?.compatibility == .incompatible &&
                (listing?.gameBuild == nil || listing?.gameBuild == inventory.build) {
                return .init(.version, package.name)
            }
            if recommendations.evidence.blocked(package, sourceID: offer?.id ?? listing?.id ?? package.id,
                                                 in: plan, catalog: catalog, inventory: inventory) {
                return .init(.version, package.name)
            }
        }
        return nil
    }

    var canReturnToVanilla: Bool {
        inventory?.external == false && !managed.contains(where: \.changed)
    }

    func needsDownload(_ entry: ModCatalog.Entry) -> Bool {
        guard let catalog else { return false }
        return catalog.dependencies(of: [entry.id], declared: Array(entry.requires.keys)).subtracting(present)
            .contains { catalog[$0]?.bundled == false }
    }

    func entry(for id: String) -> ModCatalog.Entry? {
        if let exact = catalog?[id] { return exact }
        guard id.hasPrefix("asset-") else { return nil }
        return offer(for: id)?.entry
    }

    func offer(for id: String) -> ModOffer? {
        recommendations.offers.first { $0.entry.installID == id }
    }

    func canInstallDirectly(_ entry: ModCatalog.Entry, online: ModListing? = nil) -> Bool {
        guard live, let inventory, let catalog, !incompatibleIDs.contains(entry.installID),
              offer(for: entry.installID).map({ compatibility(of: $0) != .incompatible }) != false else { return false }
        // A disabled prerequisite is a user choice. Show the complete
        // activation plan before changing it, even for a bundled add-on.
        guard !catalog.dependencies(of: [entry.id], declared: Array(entry.requires.keys))
                .contains(where: { inventory[$0]?.enabled == false })
        else { return false }
        let permitted = entry.bundled || online?.canDownload(catalog: catalog, build: inventory.build) == true
        return permitted && inventory.build == entry.gameBuild && inventory[entry.installID] == nil &&
            !inventory.pending && !inventory.external && !hasAttention && staged == nil
    }

    func unusedComponents(removing ids: [String]) -> [ModInventory.Item] {
        guard let inventory, !inventory.external, let catalog else { return [] }
        var targets = Set(ids)
        var unused: [ModInventory.Item] = []
        func dependencies(_ id: String) -> Set<String> {
            let required = inventory[id]?.requires ?? catalog[id]?.requires ?? [:]
            return Set(required.keys).union(catalog[id]?.recommends ?? [])
        }
        var previous: Int
        repeat {
            previous = targets.count
            for item in inventory.items where catalog[item.id]?.component == true {
                guard item.managed, !item.adopted, !targets.contains(item.id),
                      targets.contains(where: { dependencies($0).contains(item.id) }),
                      !inventory.items.contains(where: { !targets.contains($0.id) && dependencies($0.id).contains(item.id) })
                else { continue }
                unused.append(item)
                targets.insert(item.id)
            }
        } while previous != targets.count
        return unused
    }

    func appear(_ state: AppState) async {
        app = state
        changedTarget(state)
        if catalog == nil {
            do { catalog = try await service.catalog() }
            catch { failure = ModFailure(.catalog) }
        }
        if let catalog {
            await recommendations.prepare(catalog)
            if !NativeLocalization.isolatedUXSmoke { history = await service.history.current() }
            filterItems()
        }
        if NativeLocalization.isolatedUXSmoke {
            #if DEBUG
            // The optional screenshot fixture is a token-free snapshot produced by
            // ModLibrary from a real disposable transaction. Never contact a Guest.
            if Bundle.main.bundleIdentifier?.hasPrefix("com.lsjop.helldivers2fx.native.readme.") == true,
               Bundle.main.object(forInfoDictionaryKey: "HD2UpdateServiceEnabled") as? String == "NO",
               ProcessInfo.processInfo.arguments.contains("--mod-library-review") {
                scope = ModSnapshot.key(root: "isolated-review", stamp: "disposable")
                await loadLocal()
                showComponents = true
                tab = .installed
            }
            #endif
            return
        }
        await loadLocal()
        guard !Task.isCancelled, !live else { return }
        if working { scanRequested = true }
        else { scanIfConnected() }
    }

    static func displayScope(_ state: AppState) -> String? {
        let root = state.runtimeRoot
        let params = state.capturedFXAction(root: root)
        let stamp = params["expected_disk_stamp"]?.text ??
            state.fxSelection.modDisplayStamp(for: root, disk: params["expected_disk_path"]?.text)
        return ModSnapshot.key(root: root, stamp: stamp)
    }

    func changedTarget(_ state: AppState) {
        guard app != nil else { return }
        let next = Self.displayScope(state)
        if targetRoot != state.runtimeRoot || scope != next {
            let resolvingFirstImage = targetRoot == state.runtimeRoot && scope == nil && inventory == nil
            invalidateSnapshot()
            scope = next
            targetRoot = state.runtimeRoot
            inventory = nil
            lastSync = nil
            savedListings = [:]
            preferences.profiles = []
            preferences.ignored = [:]
            expanded = []
            if !resolvingFirstImage { clearImport() }
        }
    }

    func invalidateSnapshot() {
        connection = UUID()
        scanRequested = false
        if live { inventory?.token = "" }
        selected = []
        clearDecision()
    }

    private func loadLocal() async {
        let expected = scope
        do {
            if let expected, inventory == nil, let copy = try await library.snapshot(expected),
               scope == expected, inventory == nil {
                savedListings = copy.listings
                lastSync = copy.date
                inventory = copy.inventory
            }
            let target = inventory?.target
            let prefs = try await library.preferences(target: target)
            if scope == expected, inventory?.target == target { preferences = prefs; filterItems() }
        } catch { storageError = true }
    }

    func change(_ action: ModLibrary.Change) {
        let target = inventory?.target
        Task {
            do {
                let next = try await library.update(action, target: target)
                if inventory?.target == target { preferences = next; filterItems() }
            } catch let issue as ModFailure { failure = issue }
            catch { storageError = true }
        }
    }

    func record(_ result: ModVerification.Result, item: ModInventory.Item) {
        guard let inventory, live, app?.canRequestFXAction == true else { return }
        Task {
            do { try await recommendations.record(result, item: item, inventory: inventory) }
            catch { failure = .init(.changed) }
        }
    }

    private func synchronize(_ result: ModInventory, scope boundScope: String) async {
        var metadata = [String: ModListing]()
        for offer in recommendations.offers { metadata[offer.entry.installID] = offer.listing }
        do {
            let copy = try await library.commit(result, scope: boundScope, listings: metadata)
            guard scope == boundScope, inventory?.target == result.target else { return }
            lastSync = copy.date
            savedListings = copy.listings
            storageError = false
            await loadLocal()
            filterItems()
        } catch { storageError = true }
    }

    func compatibility(of item: ModInventory.Item) -> ModCompatibility {
        let listing = offer(for: item.id)?.listing ?? savedListings[item.id]
        let current = listing?.version == item.version ? listing : nil
        let pin = catalog?[item.id]
        let target = pin?.version == item.version ? pin?.targetBuild : nil
        let level = recommendations.evidence.status(id: item.sourceID ?? item.id, inventory: inventory, item: item,
            advertised: current?.compatibility ?? (target == nil ? .unknown : .targeted), build: current?.gameBuild ?? target)
        if let fx = app?.fxVersion, !fx.isEmpty, fx.first?.isNumber == true, inventory?.fxVersion != fx {
            if level == .tested { return .historical }
            if level == .incompatible && current?.compatibility != .incompatible { return .unknown }
        }
        return level
    }

    func compatibility(of offer: ModOffer) -> ModCompatibility {
        if let item = inventory?[offer.entry.installID], item.version == offer.entry.version {
            return compatibility(of: item)
        }
        if let inventory, let catalog, !offer.entry.files.isEmpty,
           recommendations.evidence.blocked(offer.entry.package, sourceID: offer.id,
                                             in: [], catalog: catalog, inventory: inventory) {
            return .incompatible
        }
        return recommendations.evidence.status(id: offer.id, inventory: inventory, item: nil,
            advertised: offer.listing?.compatibility ?? (offer.entry.targetBuild == nil ? .unknown : .targeted),
            build: offer.listing?.gameBuild ?? offer.entry.targetBuild)
    }

    func compatibility(of package: ModPackage) -> ModCompatibility {
        guard let offer = offer(for: package.id), offer.entry.version == package.version else { return .unknown }
        let level = compatibility(of: offer)
        if level == .tested, inventory?[package.id]?.fileSHA256 != package.files.map(\.sha).sorted() {
            return .historical
        }
        return level
    }

    var incompatibleIDs: Set<String> {
        var keys = Set(managed.filter { compatibility(of: $0) == .incompatible }.map(\.id))
        var count: Int
        repeat {
            count = keys.count
            for item in managed where item.requires?.keys.contains(where: keys.contains) == true { keys.insert(item.id) }
        } while keys.count != count
        return keys
    }

    func canOffer(_ entry: ModCatalog.Entry) -> Bool {
        entry.requires.allSatisfy { catalog?[$0.key]?.component == true && catalog?[$0.key]?.version == $0.value }
    }

    func toggleFavorite(_ entry: ModCatalog.Entry) {
        change(.favorite(entry.id, preferences.favorites[entry.id] == nil ? entry.version : nil))
    }

    func measureCache(clear: Bool = false) async {
        guard !working, canLoadMedia else { return }
        do { cacheBytes = try await service.cacheBytes(clear: clear) }
        catch { storageError = true }
    }

    func cacheOnly(_ offer: ModOffer) {
        guard let catalog, !offer.entry.bundled, compatibility(of: offer) != .incompatible else { return }
        start(.downloading, retrying: { [weak self] in self?.cacheOnly(offer) }) { [self] in
            if let entry = offer.listing, offer.canDownload(catalog, build: inventory?.build) {
                _ = try await service.online(entry, catalog: catalog, build: inventory?.build, progress: reporter)
            } else if offer.entry.component {
                _ = try await service.addingDependency(to: nil, catalog: catalog, wanted: [offer.id], progress: reporter)
            } else { throw ModFailure(.unsupported) }
            cachedName = offer.entry.name
            cacheBytes = try await service.cacheBytes()
        }
    }

    func stageUpdates(_ ids: [String]) {
        let choices = updates.filter { ids.contains($0.id) }
        guard live, let inventory, let catalog, staged == nil, choices.count == ids.count,
              choices.allSatisfy(\.canStage), !inventory.pending else { failure = .init(.version); return }
        tab = .local
        start(.downloading, retrying: { [weak self] in self?.stageUpdates(ids) }) { [self] in
            let draft = try await service.updates(choices, catalog: catalog, build: inventory.build, progress: reporter)
            try Task.checkCancellation()
            guard live && self.inventory?.token == inventory.token else { throw ModFailure(.stale) }
            staged = draft
        }
    }

    func activate(_ profile: ModProfile) {
        guard let inventory, live else { failure = .init(.disconnected); return }
        let missing = profile.missingNames(in: inventory, catalog: catalog)
        guard missing.isEmpty else {
            failure = .init(.missing, missing.joined(separator: ", "))
            return
        }
        run(.profile, ids: profile.order, enabledIDs: profile.enabled)
    }

    func refresh() {
        guard app?.canRequestFXAction == true, recommendations.request() else { return }
        scanIfConnected()
    }

    func fetch(_ offer: ModOffer, direct: Bool) {
        guard let catalog, let listing = offer.listing, staged == nil,
              offer.canDownload(catalog, build: inventory?.build) else { failure = .init(.version); return }
        if direct && canInstallDirectly(offer.entry, online: listing) {
            run(.install, online: listing)
            return
        }
        tab = .local
        start(.downloading, retrying: { [weak self] in self?.retryOnline(listing.id) }) { [self] in
            let downloaded = try await service.online(listing, catalog: catalog, build: inventory?.build, progress: reporter)
            try Task.checkCancellation()
            staged = downloaded
            scanRequested = !live
        }
    }

    private func retryOnline(_ id: String) {
        guard let offer = recommendations.offers.first(where: { $0.id == id }) else { failure = .init(.stale); return }
        fetch(offer, direct: true)
    }

    func fetch(_ entry: ModCatalog.Entry, direct: Bool) {
        guard entry.component || entry.bundled, let catalog, staged == nil else { return }
        if direct && canInstallDirectly(entry) {
            run(.install, builtin: entry.id)
            return
        }
        tab = .local
        start(entry.bundled ? .reading : .downloading,
              retrying: { [weak self] in self?.fetch(entry, direct: direct) }) { [self] in
            let downloaded: ModImport
            if entry.bundled {
                downloaded = try await service.bundled(entry.id, catalog: catalog)
            } else {
                let wanted = catalog.dependencies(of: [entry.id]).subtracting(present).union([entry.id])
                downloaded = try await service.addingDependency(to: nil, catalog: catalog, wanted: wanted, progress: reporter)
            }
            try Task.checkCancellation()
            guard downloaded.packages.contains(where: { $0.id == entry.id }) else { throw ModFailure(.version) }
            staged = downloaded
            scanRequested = !live
        }
    }

    func scanIfConnected() {
        guard let app, app.selectedFXRunning == true, app.gameRunningForUpdate != true,
              app.credentialConnectionStatus == "connected", !NativeLocalization.isolatedUXSmoke else { return }
        guard app.canRequestFXAction, !app.tasks.busy else { scanRequested = true; return }
        run(.scan)
    }

    func resumePendingScan() {
        if scanRequested, !working, failure == nil, nativeError == nil { scanIfConnected() }
    }

    func matches(_ name: String, author: String, section: String) -> Bool {
        (category.isEmpty || category == section) &&
            (query.isEmpty || name.localizedCaseInsensitiveContains(query) || author.localizedCaseInsensitiveContains(query))
    }

    private func filterItems() {
        var rows: [ModInventory.Item] = [], deps: [ModInventory.Item] = []
        for item in inventory?.items ?? [] {
            if favoritesOnly && preferences.favorites[item.sourceID ?? item.id] == nil { continue }
            guard matches(item.name, author: item.author, section: item.category), matchesStatus(item),
                  platform == nil || platform == source(of: item) else { continue }
            if catalog?[item.id]?.component == true { deps.append(item) } else { rows.append(item) }
        }
        visible = installedSort.sort(rows)
        components = installedSort.sort(deps)
        selected.formIntersection((rows + deps).map(\.id))
    }

    func pick(entry: String? = nil, replacing: String? = nil) {
        guard !working, staged == nil || (entry == nil && replacing == nil) else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        // Numbered patch extensions have no registered UTType. Validate all
        // selections in the same importer used for drag and drop.
        panel.allowedContentTypes = [.data, .folder]
        panel.resolvesAliases = false
        panel.begin { [weak self] response in
            if response == .OK { self?.analyze(panel.urls, entry: entry, replacing: replacing) }
        }
    }

    func analyze(_ urls: [URL], entry: String? = nil, replacing: String? = nil) {
        guard !urls.isEmpty, !working, let catalog else { return }
        tab = .local
        start(.reading) { [self] in
            var imported = try await service.analyze(urls, adding: entry == nil && replacing == nil ? staged : nil,
                                                     catalog: catalog)
            if let entry {
                guard let spec = catalog[entry] ?? recommendations.offers.first(where: { $0.id == entry })?.entry
                else { throw ModFailure(.stale) }
                guard canOffer(spec) else { throw ModFailure(.version, spec.name) }
                if !spec.files.isEmpty {
                    guard imported.packages.contains(where: { $0.id == entry }) else { throw ModFailure(.version, spec.name) }
                } else {
                    guard imported.packages.count == 1, imported.packages[0].id.hasPrefix("asset-") else {
                        throw ModFailure(.unsupported)
                    }
                    // A user-selected association is not a verified author hash.
                    imported.packages[0].id = spec.installID
                    if spec.category != "unknown" { imported.packages[0].category = spec.category }
                    if !spec.requires.isEmpty {
                        imported.packages[0].requires = spec.requires.merging(imported.packages[0].requires ?? [:]) { _, declared in declared }
                    }
                }
            }
            if let replacing {
                guard replacing.hasPrefix("asset-"), imported.packages.count == 1,
                      imported.packages[0].id.hasPrefix("asset-") else { throw ModFailure(.version) }
                imported.packages[0].id = replacing
            }
            try Task.checkCancellation()
            staged = imported
            scanRequested = !live
            success = false
        }
    }

    private var reporter: ModProgress.Report {
        let token = operationID
        return { [weak self] value in
            Task { @MainActor in
                guard let self, self.operationID == token, self.phase == .downloading else { return }
                self.progress = value
            }
        }
    }

    func cancel() { if working { app?.tasks.cancel() } }

    func clearDecision() {
        cachedName = nil
        confirmation = nil
        overlapRequest = nil
        retry = nil
        includeUnused = false
        cleanConfig = false
        failure = nil
        nativeError = nil
        success = false
        firstSetup = false
    }

    func clearImport() {
        scanRequested = false
        staged = nil
        clearDecision()
    }

    func review(_ op: ModRequest.Operation, ids: [String]) {
        clearDecision()
        confirmation = ModRequest(operation: op, ids: ids, token: inventory?.token ?? "")
    }

    func confirm() {
        guard let action = confirmation, action.token == inventory?.token else { failure = .init(.stale); return }
        run(action.operation, ids: action.ids, acceptOverlap: action.acceptOverlap,
            backupID: action.backupID, enabledIDs: action.enabledIDs)
    }

    func run(_ op: ModRequest.Operation, ids: [String] = [], acceptOverlap: Bool = false,
             builtin: String? = nil, online: ModListing? = nil, backupID: String? = nil, enabledIDs: [String]? = nil) {
        guard let app, app.selectedFXRunning == true, app.canRequestFXAction,
              app.credentialConnectionStatus == "connected", op == .scan || live,
              !NativeLocalization.isolatedUXSmoke else { failure = .init(.disconnected); return }
        if op != .scan && op != .recover && inventory?.pending == true { failure = .init(.recovery); return }
        if (op == .enable && !incompatibleIDs.isDisjoint(with: ids)) ||
            (op == .profile && !incompatibleIDs.isDisjoint(with: enabledIDs ?? [])) ||
            (op == .reapply && managed.contains(where: { $0.enabled && incompatibleIDs.contains($0.id) })) {
            failure = .init(.version)
            return
        }
        let root = app.runtimeRoot
        let generation = connection
        let captured = app.capturedFXAction(root: root)
        if acceptOverlap {
            guard let approval = overlapRequest, approval.token == inventory?.token, approval.operation == op,
                  approval.ids == ids, approval.backupID == backupID, approval.enabledIDs == enabledIDs
            else { failure = .init(.stale); return }
        }
        let request = ModRequest(operation: op, ids: ids, token: inventory?.token ?? "",
                                 includeUnused: op == .remove && includeUnused, cleanConfig: op == .remove && cleanConfig,
                                 acceptOverlap: acceptOverlap, backupID: backupID, enabledIDs: enabledIDs)
        guard op == .scan || !request.token.isEmpty else { failure = .init(.stale); return }
        scanRequested = false
        start(.checking, audible: op != .scan, request: request, retrying: { [weak self] in
            guard let self else { return }
            if let online, self.staged == nil { self.retryOnline(online.id) }
            else if let builtin, self.staged == nil { self.run(.install, builtin: builtin) }
            else if self.staged != nil { self.run(.install) }
        }) { [self] in
            let bound = try await app.bindFXAction(captured).parameters
            guard let boundScope = ModSnapshot.key(root: root, stamp: bound["expected_disk_stamp"]?.text),
                  op == .scan || (generation == connection && scope == boundScope) else { throw ModFailure(.target) }
            // Binding may resolve the previously unknown disk. Only responses
            // from this connection can become live, even after a rapid reconnect.
            if op == .scan { changedTarget(app) }
            let boundGeneration = connection
            var prepared = op == .install ? staged : nil
            if let online {
                guard let catalog, let offer = recommendations.offers.first(where: { $0.id == online.id }),
                      offer.listing?.sha256 == online.sha256, canInstallDirectly(offer.entry, online: online)
                else { throw ModFailure(.stale) }
                phase = .downloading
                prepared = try await service.online(online, catalog: catalog, build: inventory?.build, progress: reporter)
            }
            if let builtin {
                guard let catalog, let entry = catalog[builtin], canInstallDirectly(entry) else { throw ModFailure(.stale) }
                prepared = try await service.bundled(builtin, catalog: catalog)
            }
            if let payload = prepared, let catalog, let inventory {
                applying = payload
                if let issue = blockedInstall(payload) ?? payload.previewIssue(in: inventory, catalog: catalog) { throw issue }
                let missing = catalog.missing(for: payload.packages, installed: present)
                if !missing.isEmpty {
                    phase = missing.contains(where: { catalog[$0]?.bundled == false }) ? .downloading : .reading
                    progress = nil
                    prepared = try await service.addingDependency(to: payload, catalog: catalog, wanted: missing,
                                                                  progress: reporter)
                    applying = prepared
                }
            }
            try Task.checkCancellation()
            guard root == app.runtimeRoot, app.canRequestFXAction, app.credentialConnectionStatus == "connected",
                  app.selectedFXRunning == true, boundGeneration == connection, Self.displayScope(app) == boundScope,
                  op == .scan || request.token == inventory?.token
            else { throw ModFailure(.target) }
            phase = .checking
            var result = try await service.execute(request, target: bound, payload: prepared) { [weak self] stage in
                Task { @MainActor in
                    guard let self, self.working else { return }
                    switch stage {
                    case .checking: self.phase = .checking
                    case .downloading: self.phase = .downloading
                    case .transferring: self.phase = .transferring
                    case .applying: self.phase = .applying
                    }
                }
            }
            guard root == app.runtimeRoot, app.credentialConnectionStatus == "connected",
                  app.selectedFXRunning == true, app.canRequestFXAction,
                  Self.displayScope(app) == boundScope, boundGeneration == connection
            else { throw ModFailure(.target) }
            scope = boundScope
            scanRequested = false
            let loaderAdded = op == .install && inventory?["mdl3"] == nil && result["mdl3"]?.enabled == true
            for index in result.items.indices {
                let item = result.items[index]
                let listing = offer(for: item.id)?.listing ?? savedListings[item.id]
                if let listing, listing.key == item.id { result.items[index].sourceID = listing.id }
                if let entry = catalog?[item.id], entry.version == item.version,
                   entry.files.map(\.sha).sorted() == item.fileSHA256 {
                    result.items[index].archiveSHA256 = entry.packageSHA
                }
            }
            inventory = result
            await synchronize(result, scope: boundScope)
            selected = []
            if op == .install {
                showComponents = prepared?.packages.allSatisfy { catalog?[$0.id]?.component == true } == true
                clearImport()
                query = ""
                category = ""
                filter = .all
                platform = nil
                tab = .installed
                firstSetup = loaderAdded
            }
            if op != .scan { success = true }
        }
    }

    private func start(_ initial: Phase, audible: Bool = false, request: ModRequest? = nil,
                       retrying: (@MainActor () -> Void)? = nil,
                       operation: @escaping @MainActor () async throws -> Void) {
        guard let app, !working, !app.tasks.busy else { return }
        guard app.canRequestFXAction else {
            failure = .init(.running)
            return
        }
        let id = UUID()
        operationID = id
        clearDecision()
        phase = initial
        app.tasks.start { [self] in
            defer { phase = nil; progress = nil; applying = nil; operationID = nil }
            var result = ModHistory.Install.succeeded
            do {
                try await operation()
                if audible { InterfaceSound.shared.finish(taskID: id, succeeded: true) }
            } catch {
                result = Task.isCancelled || error is CancellationError ? .cancelled : .failed
                if let applying {
                    staged = applying
                    tab = .local
                }
                if request?.operation == .scan || (request != nil && (error is CancellationError || error is ErrorState)) {
                    invalidateSnapshot()
                }
                if let issue = error as? ModFailure {
                    if [.target, .disconnected, .stale, .recovery, .changed].contains(issue.code) { invalidateSnapshot() }
                    failure = issue
                    if phase == .downloading && issue.code == .download { retry = retrying }
                    if issue.code == .overlap, var approval = request, request?.token == inventory?.token {
                        approval.acceptOverlap = true
                        overlapRequest = approval
                        if approval.operation != .install { confirmation = approval }
                    }
                } else if let native = error as? ErrorState {
                    nativeError = native
                } else if !Task.isCancelled {
                    failure = ModFailure(.invalid)
                }
                if audible && !Task.isCancelled { InterfaceSound.shared.finish(taskID: id, succeeded: false) }
            }
            if let applying, let catalog { await service.history.finish(applying, result: result, catalog: catalog) }
            if request?.operation == .install || initial == .downloading {
                history = await service.history.current()
                filterItems()
            }
        }
    }
}

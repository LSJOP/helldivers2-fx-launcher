import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class ModManager {
    enum Tab { case featured, installed, local }
    enum Feed: CaseIterable { case featured, hot, recent, favorites, viewed }
    enum Filter: CaseIterable { case all, enabled, disabled, attention, absent, updates }
    enum Phase { case reading, checking, downloading, transferring, applying }

    private let service = ModGuestService()
    private(set) var factoryCatalog: ModCatalog?
    private var signedReleases: [FXModRelease] = []
    private var authenticatedHistory: [FXModRelease] = []
    private var hostPacks: [FXHUDStore.Pack] = []
    private(set) var hostState = FXHUDStore.State()
    private(set) var card = FXHUDCard()
    private(set) var hostOffer: FXHUDStore.Pack?
    @ObservationIgnored private var pendingAuto = false
    @ObservationIgnored private var configSave: Task<Void, Never>?
    var automaticUpdates = !NativeLocalization.isolatedUXSmoke && UserDefaults.standard.bool(forKey: "FXModAutoUpdate") {
        didSet {
            if !NativeLocalization.isolatedUXSmoke { UserDefaults.standard.set(automaticUpdates, forKey: "FXModAutoUpdate") }
        }
    }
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
    private(set) var scanFailed = false
    private(set) var savedListings: [String: ModListing] = [:]
    private(set) var storageError = false
    private(set) var preferences = ModPreferences()
    var updates: [ModUpdate] {
        guard let catalog, let inventory else { return [] }
        let blocked = Set(recommendations.offers.filter { compatibility(of: $0) == .incompatible }
            .map { $0.entry.installID })
        var changes = ModUpdate.available(in: inventory, offers: recommendations.offers, catalog: catalog,
                                   ignored: preferences.ignored, incompatible: blocked)
        if let hostItem, let offer = offer(for: FXModRelease.host), let release = offer.release,
           ModVersion.newer(release.version, than: hostItem.version) {
            changes.append(.init(offer: offer, installed: hostItem, canStage: hostCompatible,
                                 ignored: preferences.ignored[hostItem.id] == release.version))
        }
        return changes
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
    var canLoadMedia: Bool { app?.welcome.step == nil && app?.canRequestFXAction == true && !NativeLocalization.isolatedUXSmoke }
    @ObservationIgnored private var scanRequested = false
    private(set) var catalog: ModCatalog?
    private(set) var inventory: ModInventory? { didSet { dragSession = UUID(); rebuildReleases(); filterItems() } }
    private(set) var visible: [ModInventory.Item] = []
    private(set) var components: [ModInventory.Item] = []
    private(set) var staged: ModImport?
    private(set) var localImport: ModBatch?
    private(set) var batchSummary: ModBatch.Summary?
    private(set) var batchProgress: (current: Int, total: Int, name: String)?
    private(set) var stopBatch = false
    private(set) var sharedProfile: ModShare?
    var hasImport: Bool { staged != nil || localImport != nil || sharedProfile != nil }
    private(set) var phase: Phase?
    private(set) var failure: ModFailure?
    private(set) var nativeError: ErrorState?
    private(set) var success = false
    private(set) var firstSetup = false
    private(set) var confirmation: ModRequest?
    var includeUnused = false
    var cleanConfig = false
    var browsing: [Section: Browsing] = [:]
    @ObservationIgnored var offsets: [Section: CGFloat] = [:]
    @ObservationIgnored var readPosition: (() -> CGFloat?)?
    var scrollTicket = 0
    var restoreOffset: CGFloat?
    var pageSize = NativeLocalization.isolatedUXSmoke ? 12 :
        ModPage.validSize(UserDefaults.standard.integer(forKey: "NativeModPageSize"))
    var tab: Tab = .featured {
        willSet { if newValue != tab { rememberPosition() } }
        didSet { if oldValue != tab { resumeSection() } }
    }
    var feed: Feed = .featured {
        willSet { if newValue != feed && tab == .featured { rememberPosition() } }
        didSet { if oldValue != feed && tab == .featured { resumeSection() } }
    }
    var showHistory = false
    var showStorage = false
    var showProfiles = false
    var gallery: ModListing?
    var galleryIndex = 0
    private(set) var downloads = ModCacheUsage()
    private(set) var artwork = ModCacheUsage()
    private(set) var measuring = false
    private(set) var cachedName: String?
    var onlineSort = restoredSort("NativeModOnlineSort", allowed: ModSort.online) {
        didSet {
            guard oldValue != onlineSort else { return }
            saveSort(onlineSort, key: "NativeModOnlineSort")
            resetPages(in: Feed.allCases.map(Section.online))
        }
    }
    var installedSort = restoredSort("NativeModLibrarySort", allowed: ModSort.library) {
        didSet {
            guard oldValue != installedSort else { return }
            saveSort(installedSort, key: "NativeModLibrarySort")
            resetPages(in: [.library])
            filterItems()
        }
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
        inventory?.canReturnToVanilla == true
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
        recommendations.offersByInstallID[id]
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
        let dataOnly = entry.files.isEmpty && entry.gameBuild == nil && online != nil
        return permitted && (inventory.build == entry.gameBuild || dataOnly) && inventory[entry.installID] == nil &&
            !inventory.pending && !inventory.external && !hasAttention && !hasImport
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
        let preview = state.welcome.step != nil
        app = state
        changedTarget(state)
        if catalog == nil {
            do { catalog = try await service.catalog() }
            catch { failure = ModFailure(.catalog) }
        }
        guard !Task.isCancelled else { return }
        if preview {
            if let catalog { recommendations.previewBundled(catalog) }
            return
        }
        if let catalog {
            recommendations.manager = self
            if factoryCatalog == nil { factoryCatalog = catalog }
            await recommendations.prepare(factoryCatalog ?? catalog)
            await reloadHost()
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
                if ProcessInfo.processInfo.arguments.contains("--mod-batch-review"), let catalog {
                    // Reuse the production reader on explicitly staged local
                    // packages. This path is confined to the private Debug copy.
                    let folder = ModLocalStore.file("Review", cache: true)
                    do {
                        localImport = try await service.analyzeBatch([folder], catalog: catalog, adding: nil, staged: nil,
                                                                     offers: recommendations.offers)
                        tab = .local
                    } catch { failure = .init(.invalid) }
                }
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
            scanFailed = false
            savedListings = [:]
            preferences.profiles = []
            preferences.ignored = [:]
            expanded = []
            if !resolvingFirstImage {
                // Locally parsed bytes carry no authority to deploy. Preserve
                // them when the first FX connection resolves a different root.
                staged = nil
                clearDecision()
            }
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
        scanFailed = false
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

    /// Consume the existing per-image MOD transaction and cached compatibility evidence.
    func inspect(_ request: ModRequest, state: AppState, launch: [String: JSONValue], boot: String,
                 generation: String) async throws -> (inventory: EnvironmentHealth.Mods, generation: String) {
        guard request.operation == .scan || request.operation == .disableAll,
              !working, !NativeLocalization.isolatedUXSmoke,
              let key = ModSnapshot.key(root: launch["fx_path"]?.text ?? "", stamp: launch["expected_disk_stamp"]?.text),
              state.runtimeRoot == launch["fx_path"]?.text, Self.displayScope(state) == key else {
            throw ErrorState("TARGET_CHANGED")
        }
        app = state
        changedTarget(state)
        if catalog == nil { catalog = try await service.catalog() }
        guard let catalog else { throw ModFailure(.catalog) }
        await recommendations.loadForInspection(catalog)
        await loadLocal()
        try Task.checkCancellation()
        guard scope == key, state.canRequestFXAction, state.selectedFXRunning == true else { throw ModFailure(.disconnected) }
        do {
            let result = try await transact(request, app: state, root: state.runtimeRoot, generation: connection,
                                            captured: launch, input: nil, review: (boot, generation))
            guard scope == key, let inventory, live, let token = result.reviewedGeneration,
                  let disk = launch["expected_disk_file"]?.text,
                  GuestMutationCoordinator.currentGeneration(forDiskFileIdentity: disk) == token else {
                throw ErrorState("CONFIG_CHANGED")
            }
            clearDecision()
            return (.assess(inventory, catalog: catalog, incompatible: incompatibleIDs), token)
        } catch {
            if scope == key { invalidateSnapshot() }
            throw error
        }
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

    enum Clear { case downloads, artwork }

    var temporaryBytes: Int {
        (staged?.size ?? 0) + (localImport?.size ?? 0)
    }

    func measureCache(clear: Clear? = nil) async {
        guard !working, !measuring, canLoadMedia else { return }
        measuring = true
        defer { measuring = false }
        do {
            downloads = try await service.downloadUsage(clear: clear == .downloads)
            guard canLoadMedia, !Task.isCancelled else { return }
            artwork = try await ModImageCache.shared.usage(clear: clear == .artwork)
        } catch is CancellationError { return }
        catch { failure = error as? ModFailure ?? .init(.damaged) }
    }

    func cacheOnly(_ offer: ModOffer) {
        guard let catalog, !offer.entry.bundled, compatibility(of: offer) != .incompatible else { return }
        start(.downloading, cacheOnly: true, retrying: { [weak self] in self?.cacheOnly(offer) }) { [self] in
            if let entry = offer.listing, offer.canDownload(catalog, build: inventory?.build) {
                do { _ = try await service.online(entry, catalog: catalog, build: inventory?.build, progress: reporter) }
                catch is ModVariantReview { /* Fully verified, choose only when installing. */ }
            } else if offer.entry.component {
                _ = try await service.addingDependency(to: nil, catalog: catalog, wanted: [offer.id], progress: reporter)
            } else { throw ModFailure(.unsupported) }
            cachedName = offer.entry.name
            downloads = try await service.downloadUsage(clear: false)
        }
    }

    func stageUpdates(_ ids: [String], automatic: Bool = false) {
        let choices = updates.filter { ids.contains($0.id) }
        guard live, let inventory, let catalog, !hasImport, choices.count == ids.count,
              choices.allSatisfy(\.canStage), !inventory.pending else { failure = .init(.version); return }
        let guest = choices.filter { !$0.offer.entry.hostHUD }
        start(.downloading, retrying: { [weak self] in self?.stageUpdates(ids) }) { [self] in
            let draft = guest.isEmpty ? nil : try await service.updates(guest, catalog: catalog, build: inventory.build, progress: reporter)
            try Task.checkCancellation()
            guard live && self.inventory?.token == inventory.token, let app, app.canRequestFXAction,
                  !automatic || automaticUpdates else { throw ModFailure(.stale) }
            // A catalog refresh during a large download may have withdrawn a candidate.
            let current = updates
            for selected in choices {
                guard current.contains(where: { value in
                    value.id == selected.id && value.canStage && (!automatic || !value.ignored) &&
                    value.offer.latest == selected.offer.latest &&
                    value.offer.entry.packageSHA == selected.offer.entry.packageSHA &&
                    value.offer.listing?.providerFile == selected.offer.listing?.providerFile
                }) else { throw ModFailure(.stale) }
            }
            if let draft {
                if let issue = blockedInstall(draft) ?? draft.previewIssue(in: inventory, catalog: catalog) { throw issue }
                let review = !draft.reactivating(in: inventory, catalog: catalog).isEmpty ||
                    !catalog.missing(for: draft.packages, installed: present).isEmpty ||
                    draft.packages.contains { package in
                        package.id.hasPrefix("asset-") && relationships(scopeForPackage(package, in: draft),
                            preview: false).contains(where: { $0.level != .inactive })
                    }
                if review {
                    guard !automatic else { return }
                    if ids.contains(FXModRelease.host) { try await performHostInstall() }
                    staged = draft
                    tab = .local
                    return
                }
            }
            if ids.contains(FXModRelease.host) { try await performHostInstall(automatic: automatic) }
            if let draft {
                guard !automatic || automaticUpdates else { throw ModFailure(.stale) }
                let request = ModRequest(operation: .install, token: inventory.token)
                _ = try await transact(request, app: app, root: app.runtimeRoot, generation: connection,
                                       captured: app.capturedFXAction(root: app.runtimeRoot), input: draft)
            }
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

    func exportShare(_ profile: ModProfile? = nil) {
        guard let catalog, let inventory, !working else { return }
        var listings = savedListings
        for offer in recommendations.offers where offer.listing != nil { listings[offer.entry.installID] = offer.listing }
        do {
            let value = try ModShare.make(inventory: inventory, catalog: catalog, listings: listings, profile: profile)
            let data = try JSONEncoder().encode(value)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "HD2-MOD.json"
            panel.begin { [weak self] result in
                guard result == .OK, let file = panel.url, file.isFileURL else { return }
                do { try data.write(to: file, options: .atomic) }
                catch { self?.failure = .init(.space) }
            }
        } catch { failure = error as? ModFailure ?? .init(.invalid) }
    }

    func importShare() {
        guard !working, !hasImport else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.resolvesAliases = false
        panel.begin { [weak self] result in
            guard let self, result == .OK, let file = panel.url, !self.hasImport else { return }
            self.readShare(file)
        }
    }

    func readShare(_ file: URL) {
        guard !working, !hasImport else { return }
        tab = .local
        showProfiles = false
        start(.reading) { [self] in
            let value = try await service.readShare(file)
            try Task.checkCancellation()
            sharedProfile = value
        }
    }

    var sharePlan: ModSharePlan? {
        guard let sharedProfile, let catalog else { return nil }
        let blocked = recommendations.offers.filter { compatibility(of: $0) == .incompatible }.map(\.entry.installID)
        return ModSharePlan(share: sharedProfile, inventory: inventory, catalog: catalog,
                            offers: recommendations.offers, blocked: incompatibleIDs.union(blocked), staged: staged)
    }

    func continueShare() {
        guard live, let inventory, !inventory.pending, let catalog, let plan = sharePlan,
              plan.allowed, previewIssue == nil, !working else { return }
        if plan.missing.isEmpty {
            run(.profile, ids: plan.share.order, enabledIDs: plan.share.enabled)
        } else if staged != nil {
            run(.install, ids: plan.share.order, enabledIDs: plan.share.enabled)
        } else {
            start(.downloading, retrying: { [weak self] in self?.continueShare() }) { [self] in
                let payload = try await service.resolve(plan, catalog: catalog, inventory: inventory,
                                                        offers: recommendations.offers, progress: reporter)
                try Task.checkCancellation()
                guard self.inventory?.token == inventory.token else { throw ModFailure(.stale) }
                staged = payload
            }
        }
    }

    var canCheckManually: Bool {
        guard let app, !NativeLocalization.isolatedUXSmoke else { return false }
        return app.canRequestFXAction || app.gameRunningForUpdate == true
    }

    func refresh() {
        guard let app, canCheckManually, recommendations.request() else { return }
        if app.canRequestFXAction { scanIfConnected() }
    }

    func fetch(_ offer: ModOffer, direct: Bool) {
        guard let catalog, let listing = offer.listing, !hasImport,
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
        guard entry.component || entry.bundled, let catalog, !hasImport else { return }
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

    func refilterCategories() {
        filterItems()
    }

    func filterItems() {
        var rows: [ModInventory.Item] = [], deps: [ModInventory.Item] = []
        let pending = filter == .updates ? Set(updates.filter { !$0.ignored }.map(\.id)) : []
        for item in (inventory?.items ?? []) + [hostItem].compactMap({ $0 }) {
            if officialOnly && !official(item) { continue }
            if filter == .updates && !pending.contains(item.id) { continue }
            if favoritesOnly && preferences.favorites[item.sourceID ?? item.id] == nil { continue }
            guard category.isEmpty || category == categoryKey(for: item),
                  query.isEmpty || item.name.localizedCaseInsensitiveContains(query) ||
                      item.author.localizedCaseInsensitiveContains(query) ||
                      scopeForItem(item).targets.contains(where: { target in
                          target.terms.contains { $0.localizedCaseInsensitiveContains(query) }
                      }), matchesStatus(item),
                  platform == nil || platform == source(of: item) else { continue }
            if catalog?[item.id]?.component == true { deps.append(item) } else { rows.append(item) }
        }
        visible = installedSort.sort(rows)
        components = installedSort.sort(deps)
        selected.formIntersection((rows + deps).map(\.id))
    }

    func pick(entry: String? = nil, replacing: String? = nil) {
        guard !working, !hasImport || (entry == nil && replacing == nil) else { return }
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
        guard sharedProfile == nil else { return }
        if urls.count == 1, let file = urls.first, file.pathExtension.lowercased() == "json",
           file.lastPathComponent.lowercased() != "manifest.json", entry == nil, replacing == nil, !hasImport {
            readShare(file)
            return
        }
        guard !urls.isEmpty, !working, let catalog, !hasImport || (entry == nil && replacing == nil) else { return }
        tab = .local
        start(.reading) { [self] in
            let offers = entry == nil && replacing == nil ? recommendations.offers : []
            var result = try await service.analyzeBatch(urls, catalog: catalog, adding: localImport, staged: staged,
                                                        offers: offers)
            try Task.checkCancellation()
            if let entry {
                guard let spec = catalog[entry] ?? recommendations.offers.first(where: { $0.id == entry })?.entry
                else { throw ModFailure(.stale) }
                guard canOffer(spec) else { throw ModFailure(.version, spec.name) }
                try result.associate(spec, replacing: nil)
            } else if let replacing {
                try result.associate(nil, replacing: replacing)
            }
            staged = nil
            localImport = result
            scanRequested = !live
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

    func cancel() {
        guard working else { return }
        if batchProgress != nil {
            stopBatch = true
            // Once a protected transfer starts, let its transaction finish.
            // Never interrupt the Guest between file exchange and rollback.
            if phase != .downloading && phase != .reading { return }
        }
        app?.tasks.cancel()
    }

    func clearDecision() {
        batchSummary = nil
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
        sharedProfile = nil
        localImport = nil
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
        if op == .install && sharedProfile != nil {
            guard let plan = sharePlan, plan.allowed, plan.share.order == ids, plan.share.enabled == enabledIDs,
                  staged != nil, previewIssue == nil else { failure = .init(.stale); return }
        }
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
            if self.sharedProfile != nil { self.continueShare() }
            else if let online, self.staged == nil { self.retryOnline(online.id) }
            else if let builtin, self.staged == nil { self.run(.install, builtin: builtin) }
            else if self.staged != nil { self.run(.install) }
        }) { [self] in
            let (loaderAdded, _) = try await transact(request, app: app, root: root, generation: generation,
                                                   captured: captured, input: staged, online: online, builtin: builtin)
            if online != nil, staged != nil, applying == nil { return }
            if op == .profile && sharedProfile?.order == ids && sharedProfile?.enabled == enabledIDs {
                clearImport()
                tab = .installed
            }
            if op == .install {
                showComponents = applying?.packages.allSatisfy { catalog?[$0.id]?.component == true } == true
                clearImport()
                tab = .installed
                firstSetup = loaderAdded
            }
            if op != .scan { success = true }
        }
    }

    func selectBatchRow(_ id: UUID? = nil, enabled: Bool) {
        guard !working else { return }
        localImport?.select(id, enabled: enabled)
        batchSummary = nil
    }

    func skipImport(_ row: UUID?, package: String) {
        guard !working else { return }
        if let row { selectBatchRow(row, enabled: false); return }
        guard let staged, staged.packages.contains(where: { $0.id == package }), let catalog else { return }
        if staged.packages.count == 1 { clearImport(); return }
        start(.reading) { [self] in
            var batch = try await service.stagedChoices(staged, catalog: catalog)
            for other in batch.rows where other.choice?.package.id == package {
                batch.select(other.id, enabled: false)
            }
            localImport = batch
            self.staged = nil
        }
    }

    func chooseVariant(_ id: UUID, index: Int?) {
        guard !working else { return }
        localImport?.pick(id, index: index)
        batchSummary = nil
    }

    func confirmMatch(_ id: UUID, offer: ModOffer) {
        guard !working else { return }
        do {
            try localImport?.confirmMatch(id, offer: offer)
            batchSummary = nil
        } catch { failure = error as? ModFailure ?? .init(.stale) }
    }

    private func finishStep(_ outcome: ModHistory.Install, catalog: ModCatalog) async {
        if let applying {
            await service.history.finish(applying, result: outcome, catalog: catalog)
            self.applying = nil
        }
        history = await service.history.current()
        filterItems()
    }

    func installBatch(approving: UUID? = nil) {
        guard let localImport, let app, let initial = inventory, live, canInspect,
              let catalog, !initial.pending, !localImport.selected.isEmpty else { return }
        let root = app.runtimeRoot
        let generation = connection
        let captured = app.capturedFXAction(root: root)
        scanRequested = false
        start(.checking, request: .init(operation: .install, token: initial.token)) { [self] in
            let (completed, totals) = try await localImport.install(in: initial, catalog: catalog, approving: approving,
                cancelled: { self.stopBatch },
                progress: { batch, counts, number, total, name in
                    self.localImport = batch
                    self.batchSummary = counts
                    self.batchProgress = (number, total, name)
                    self.progress = nil
                    self.phase = .checking
                },
                apply: { choice, previous, approval in
                    guard generation == self.connection, let current = self.inventory,
                          current.target == previous.target, current.token == previous.token,
                          current.build == initial.build, current.fxVersion == initial.fxVersion else {
                        throw ModFailure(.target)
                    }
                    let request = ModRequest(operation: .install, token: current.token, acceptOverlap: approval)
                    do {
                        let (added, _) = try await self.transact(request, app: app, root: root, generation: generation,
                                                           captured: captured, input: choice.payload)
                        guard let receipt = self.inventory, self.live else { throw ModFailure(.stale) }
                        self.firstSetup = self.firstSetup || added
                        await self.finishStep(.succeeded, catalog: catalog)
                        return receipt
                    } catch {
                        let cancelled = Task.isCancelled || error is CancellationError
                        await self.finishStep(cancelled ? .cancelled : .failed, catalog: catalog)
                        if cancelled { throw CancellationError() }
                        throw error
                    }
                })
            batchSummary = totals
            let remaining = completed.rows.contains { $0.invalid != nil || ($0.canSelect && !$0.selected) ||
                $0.failure != nil || (!$0.installed && $0.choice == nil) }
            self.localImport = remaining || totals.cancelled ? completed : nil
            if let id = operationID, !totals.cancelled {
                InterfaceSound.shared.finish(taskID: id, succeeded: totals.failed == 0)
            }
        }
    }

    private func transact(_ request: ModRequest, app: AppState, root: String, generation: UUID,
                          captured: [String: JSONValue], input: ModImport?, online: ModListing? = nil,
                          builtin: String? = nil, review: (boot: String, generation: String)? = nil)
        async throws -> (loaderAdded: Bool, reviewedGeneration: String?) {
        var request = request
        if request.operation == .install { request.expectedBuild = inventory?.build }
        let op = request.operation
        let bound = review == nil ? try await app.bindFXAction(captured).parameters : captured
        guard let boundScope = ModSnapshot.key(root: root, stamp: bound["expected_disk_stamp"]?.text),
              op == .scan || (generation == connection && scope == boundScope) else { throw ModFailure(.target) }
        // Binding may resolve the previously unknown disk. Only responses
        // from this connection can become live, even after a rapid reconnect.
        if op == .scan { changedTarget(app) }
        let boundGeneration = connection
        var prepared = op == .install ? input : nil
        if let online {
            guard let catalog, let offer = recommendations.offers.first(where: { $0.id == online.id }),
                  offer.listing?.sha256 == online.sha256, offer.listing?.providerFile == online.providerFile,
                  offer.listing?.version == online.version, offer.listing?.downloadURL == online.downloadURL,
                  offer.canDownload(catalog, build: inventory?.build), canInstallDirectly(offer.entry, online: online)
            else { throw ModFailure(.stale) }
            phase = .downloading
            prepared = try await service.online(online, catalog: catalog, build: inventory?.build, progress: reporter)
            // Never silently activate a component that was only discovered
            // inside the archive. Let the user inspect the complete plan.
            if let payload = prepared, let package = payload.packages.first, package.id.hasPrefix("asset-"),
               (package.requires ?? [:]) != online.dependencies ||
                relationships(scopeForPackage(package, in: payload), preview: false).contains(where: { $0.level != .inactive }) {
                staged = payload
                tab = .local
                return (false, nil)
            }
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
        if stopBatch { throw CancellationError() }
        guard root == app.runtimeRoot, app.canRequestFXAction, app.credentialConnectionStatus == "connected",
              app.selectedFXRunning == true, boundGeneration == connection, Self.displayScope(app) == boundScope,
              op == .scan || request.token == inventory?.token
        else { throw ModFailure(.target) }
        if review == nil { phase = .checking }
        let step = batchProgress?.current
        let receipt = try await service.execute(request, target: bound, payload: prepared, expectedBoot: review?.boot,
                                               expectedGeneration: review?.generation) { [weak self] stage in
            Task { @MainActor in
                guard let self, self.working, self.batchProgress?.current == step else { return }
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
        var result = receipt.inventory
        if op != .scan, let current = inventory {
            guard result.target == current.target, result.build == current.build else { throw ModFailure(.stale) }
        }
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
        return (loaderAdded, receipt.reviewedGeneration)
    }

    private func start(_ initial: Phase, cacheOnly: Bool = false, audible: Bool = false, request: ModRequest? = nil,
                       retrying: (@MainActor () -> Void)? = nil,
                       operation: @escaping @MainActor () async throws -> Void) {
        guard let app, !working, !app.tasks.busy else { return }
        guard app.canRequestFXAction || (cacheOnly && initial == .downloading && canCheckManually) else {
            failure = .init(.running)
            return
        }
        let id = UUID()
        operationID = id
        clearDecision()
        phase = initial
        app.tasks.start { [self] in
            defer {
                phase = nil
                progress = nil
                applying = nil
                operationID = nil
                batchProgress = nil
                stopBatch = false
                if pendingAuto && live {
                    Task { @MainActor [weak self] in
                        await Task.yield()
                        self?.considerAutomaticUpdates()
                    }
                }
            }
            var result = ModHistory.Install.succeeded
            do {
                try await operation()
                if audible { InterfaceSound.shared.finish(taskID: id, succeeded: true) }
            } catch let review as ModVariantReview {
                if !hasImport {
                    localImport = review.batch
                    tab = .local
                } else { failure = .init(.options) }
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
            if request?.operation == .scan, result != .cancelled { scanFailed = result == .failed }
            if request?.operation == .install || initial == .downloading {
                history = await service.history.current()
                filterItems()
            }
        }
    }
}

extension ModManager {
    private var hostFX: String? {
        if let v = app?.fxVersion, v.first?.isNumber == true { return v }
        return inventory?.fxVersion
    }
    var hostCompatible: Bool {
        hostOffer?.manifest.compatible(build: inventory?.build, fx: hostFX) == true
    }
    private var installedHost: FXHUDStore.Pack? { hostPacks.first { $0.version == hostState.current } }
    var hostItem: ModInventory.Item? {
        guard let pack = installedHost else { return nil }
        let m = pack.manifest
        return .init(id: m.id, name: m.name, version: m.version, author: m.author, category: "hud",
            origin: "managed", content: m.sha256, enabled: hostState.enabled, changed: false,
            stale: !m.compatible(build: inventory?.build, fx: hostFX), dependencyIssue: false,
            rollback: hostState.versions.count > 1, adopted: false, localized: false, order: 0, size: m.bytes,
            installedAt: nil, updatedAt: nil, banks: nil, files: [], requiredBy: [], requires: [:],
            repairable: false, fileSHA256: [m.sha256], archiveSHA256: m.sha256)
    }

    func official(_ item: ModInventory.Item) -> Bool {
        guard item.managed, !item.changed, let hashes = item.fileSHA256 else { return false }
        if item.id == FXModRelease.host { return item.archiveSHA256 == installedHost?.manifest.sha256 && installedHost != nil }
        guard let pin = factoryCatalog?[item.id], pin.official else { return false }
        if item.version == pin.version && hashes == pin.files.map(\.sha).sorted() { return true }
        return authenticatedHistory.contains { $0.matches(pin) && $0.version == item.version && $0.files.map(\.sha).sorted() == hashes }
    }

    func receiveReleases(_ snapshot: ModFeedSnapshot) async {
        let rows = snapshot.batches.compactMap(\.releases)
        do {
            let additions = rows.flatMap(\.verified)
            if !additions.isEmpty {
                try await Task.detached { try FXReleaseIndex.retain(additions) }.value
            }
            signedReleases = rows.flatMap(\.published)
            try await loadHostState()
        } catch { storageError = true }
        rebuildReleases()
        filterItems()
    }

    private func loadHostState() async throws {
        let snapshot = try await service.hudSnapshot()
        hostState = snapshot.0
        if configSave == nil { card = snapshot.1 }
        hostPacks = snapshot.2
        authenticatedHistory = snapshot.3
    }
    private func reloadHost() async {
        do { try await loadHostState() } catch { storageError = true }
        rebuildReleases()
        filterItems()
    }

    private func rebuildReleases() {
        guard let factoryCatalog else { return }
        let (active, mapped) = FXReleaseIndex.resolve(base: factoryCatalog, published: signedReleases,
                                                    inventory: inventory, fx: hostFX)
        catalog = active
        var picked = mapped
        let remote = mapped[FXModRelease.host]
        let discoveryOnly = inventory == nil || hostFX == nil
        let choices = hostPacks.filter { pack in
            let m = pack.manifest
            if pack.local != nil { return true }
            if discoveryOnly {
                return (m.channel != "stable" || m.compatibility == .tested) &&
                    !ModVersion.newer(m.minLauncher, than: FXModRelease.appVersion) &&
                    signedReleases.contains { $0.native && $0.version == m.version && $0.sha256 == m.sha256 }
            }
            return pack.version == remote?.version && m.sha256 == remote?.sha256
        }.sorted { ModVersion.newer($0.version, than: $1.version) }
        hostOffer = choices.first { $0.manifest.compatible(build: inventory?.build, fx: hostFX) } ?? installedHost ?? choices.first
        if let offer = hostOffer { picked[FXModRelease.host] = offer.manifest }
        recommendations.rebuild(factoryCatalog, selected: picked, build: inventory?.build)
    }

    func setCard(_ next: FXHUDCard) {
        guard next.valid else { return }
        let resume = !card.options.visible && next.options.visible
        card = next
        configSave?.cancel()
        configSave = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(140))
                try Task.checkCancellation()
                try FXHUDStore(embedded: []).set(next, resume: resume)
            } catch is CancellationError { return }
            catch { self?.failure = .init(.config) }
            self?.configSave = nil
        }
    }

    func changeHost(_ change: FXHUDStore.Mutation) {
        guard !NativeLocalization.isolatedUXSmoke, app?.canRequestFXAction == true else { return }
        start(.applying) { [self] in
            hostState = try await service.changeHUD(change, state: hostState, build: inventory?.build, fx: hostFX)
            await reloadHost()
        }
    }

    func installHost() {
        guard !NativeLocalization.isolatedUXSmoke else { return }
        start(.downloading, retrying: { [weak self] in self?.installHost() }) { [self] in
            try await performHostInstall()
        }
    }

    private func performHostInstall(automatic: Bool = false) async throws {
        guard hostCompatible, let pack = hostOffer, let inventory, live, !inventory.pending else { throw ModFailure(.version) }
        let transfer = try await service.downloadHUD(pack, progress: reporter)
        do {
            try Task.checkCancellation()
            guard !automatic || automaticUpdates, app?.canRequestFXAction == true,
                  self.inventory?.token == inventory.token, hostCompatible,
                  hostOffer?.manifest.sha256 == pack.manifest.sha256, live else { throw ModFailure(.stale) }
            phase = .applying
            hostState = try await service.changeHUD(.install(pack.version, transfer.file), state: hostState,
                                                    build: inventory.build, fx: hostFX)
            await service.history.finishHUD(transfer.event, result: .succeeded)
            await reloadHost()
        } catch {
            await service.history.finishHUD(transfer.event, result: Task.isCancelled ? .cancelled : .failed)
            throw error
        }
    }

    func considerAutomaticUpdates() {
        guard automaticUpdates, !NativeLocalization.isolatedUXSmoke, let app, app.canRequestFXAction,
              !recommendations.snapshot.failed.contains("directory-v1"),
              let time = recommendations.snapshot.lastSuccess, Date().timeIntervalSince(time) < ModRefresh.interval else {
            pendingAuto = false
            return
        }
        guard live, !working, !app.tasks.busy else { pendingAuto = true; return }
        pendingAuto = false
        guard !hasImport, confirmation == nil, !hasAttention, inventory?.external == false else { return }
        let ids = updates.filter { update in
            let offer = update.offer
            return !update.ignored && update.canStage && !update.installed.adopted &&
                !offer.entry.component && (offer.entry.official || offer.listing?.sha256 != nil) &&
                (offer.entry.gameBuild == inventory?.build || offer.entry.hostHUD) &&
                offer.listing?.unavailable != true
        }.map(\.id)
        if !ids.isEmpty { stageUpdates(ids, automatic: true) }
    }
}

extension ModManager {
    func cacheHost() {
        guard let pack = hostOffer, pack.local == nil else { return }
        start(.downloading, cacheOnly: true, retrying: { [weak self] in self?.cacheHost() }) { [self] in
            _ = try await service.downloadHUD(pack, progress: reporter)
            cachedName = pack.manifest.name
        }
    }
}
extension ModManager { func hostLaunchFailed() { failure = .init(.config) } }

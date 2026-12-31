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
    private var scope = ""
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
        guard let inventory, let catalog else { return nil }
        return staged?.previewIssue(in: inventory, catalog: catalog)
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
        guard let inventory, let catalog else { return false }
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
        if inventory == nil { scanIfConnected() }
    }

    func changedTarget(_ state: AppState) {
        let key = state.targetInspectionIdentity + "|" + (state.credentialDisk ?? "")
        guard key != scope else { return }
        scope = key
        invalidateSnapshot()
    }

    func invalidateSnapshot() {
        scanRequested = false
        inventory = nil
        selected = []
        clearDecision()
    }

    func connectionChanged(_ connected: Bool) {
        if connected { scanIfConnected() }
        else { invalidateSnapshot() }
    }

    func canOffer(_ entry: ModCatalog.Entry) -> Bool {
        entry.requires.allSatisfy { catalog?[$0.key]?.component == true && catalog?[$0.key]?.version == $0.value }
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
            scanRequested = inventory == nil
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
            scanRequested = inventory == nil
        }
    }

    func scanIfConnected() {
        guard let app, app.selectedFXRunning == true, app.gameRunningForUpdate != true,
              app.credentialConnectionStatus == "connected", !NativeLocalization.isolatedUXSmoke else { return }
        guard app.canRequestFXAction, !app.tasks.busy else { scanRequested = true; return }
        run(.scan)
    }

    func resumePendingScan() {
        if scanRequested, inventory == nil, failure == nil, nativeError == nil { scanIfConnected() }
    }

    func matches(_ name: String, author: String, section: String) -> Bool {
        (category.isEmpty || category == section) &&
            (query.isEmpty || name.localizedCaseInsensitiveContains(query) || author.localizedCaseInsensitiveContains(query))
    }

    private func filterItems() {
        var rows: [ModInventory.Item] = [], deps: [ModInventory.Item] = []
        for item in inventory?.items ?? [] {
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
            scanRequested = inventory == nil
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
        run(action.operation, ids: action.ids, acceptOverlap: action.acceptOverlap)
    }

    func run(_ op: ModRequest.Operation, ids: [String] = [], acceptOverlap: Bool = false,
             builtin: String? = nil, online: ModListing? = nil) {
        guard let app, app.selectedFXRunning == true, app.canRequestFXAction,
              !NativeLocalization.isolatedUXSmoke else { failure = .init(.disconnected); return }
        if op != .scan && op != .recover && inventory?.pending == true { failure = .init(.recovery); return }
        let root = app.runtimeRoot
        let captured = app.capturedFXAction(root: root)
        if acceptOverlap {
            guard let approval = overlapRequest, approval.token == inventory?.token, approval.operation == op,
                  approval.ids == ids else { failure = .init(.stale); return }
        }
        let request = ModRequest(operation: op, ids: ids, token: inventory?.token ?? "",
                                 includeUnused: op == .remove && includeUnused, cleanConfig: op == .remove && cleanConfig,
                                 acceptOverlap: acceptOverlap)
        guard op == .scan || !request.token.isEmpty else { failure = .init(.stale); return }
        scanRequested = false
        start(.checking, audible: op != .scan, request: request, retrying: { [weak self] in
            guard let self else { return }
            if let online, self.staged == nil { self.retryOnline(online.id) }
            else if let builtin, self.staged == nil { self.run(.install, builtin: builtin) }
            else if self.staged != nil { self.run(.install) }
        }) { [self] in
            let bound = try await app.bindFXAction(captured).parameters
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
                if let issue = payload.previewIssue(in: inventory, catalog: catalog) { throw issue }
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
            guard root == app.runtimeRoot, app.canRequestFXAction, op == .scan || request.token == inventory?.token
            else { throw ModFailure(.target) }
            phase = .checking
            let result = try await service.execute(request, target: bound, payload: prepared) { [weak self] stage in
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
            guard root == app.runtimeRoot else { throw ModFailure(.target) }
            let loaderAdded = op == .install && inventory?["mdl3"] == nil && result["mdl3"]?.enabled == true
            inventory = result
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
        guard app.canRequestFXAction || (initial != .checking && app.gameRunningForUpdate != true) else {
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
                if phase != .downloading && initial != .reading && (error is CancellationError || error is ErrorState) {
                    inventory = nil
                }
                if let issue = error as? ModFailure {
                    failure = issue
                    if phase == .downloading && issue.code == .download { retry = retrying }
                    if issue.code == .overlap, var approval = request, request?.token == inventory?.token {
                        approval.acceptOverlap = true
                        overlapRequest = approval
                        if approval.operation != .install { confirmation = approval }
                    }
                    if [.target, .disconnected, .stale, .recovery].contains(issue.code) { inventory = nil }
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

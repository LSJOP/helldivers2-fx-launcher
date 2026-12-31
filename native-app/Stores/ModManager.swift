import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class ModManager {
    enum Tab { case featured, installed }
    enum Filter: CaseIterable { case all, enabled, disabled, attention }
    enum Phase { case reading, checking, downloading, transferring, applying }

    private let service = ModGuestService()
    @ObservationIgnored private weak var app: AppState?
    private var scope = ""
    @ObservationIgnored private var scanRequested = false
    private(set) var catalog: ModCatalog?
    private(set) var inventory: ModInventory? { didSet { filterItems() } }
    private(set) var visible: [ModInventory.Item] = []
    private(set) var components: [ModInventory.Item] = []
    private(set) var staged: ModImport?
    private(set) var phase: Phase?
    private(set) var failure: ModFailure?
    private(set) var nativeError: ErrorState?
    private(set) var success = false
    private(set) var confirmation: ModRequest?
    var includeUnused = false
    var cleanConfig = false
    var tab: Tab = .featured
    var filter: Filter = .all { didSet { filterItems() } }
    var query = "" { didSet { filterItems() } }
    var category = "" { didSet { filterItems() } }
    var expanded: Set<String> = []
    var selected: Set<String> = []
    var showComponents = false
    var working: Bool { phase != nil }
    var hasAttention: Bool { inventory?.items.contains { $0.changed || $0.stale || $0.dependencyIssue } == true }
    var managed: [ModInventory.Item] { inventory?.items.filter(\.managed) ?? [] }
    var external: [ModInventory.Item] { inventory?.items.filter { $0.origin == "external" } ?? [] }
    var needsLoader: Bool {
        guard let staged else { return false }
        return staged.packages.contains { catalog?[$0.id]?.requires["mdl3"] != nil } &&
            !staged.packages.contains { $0.id == "mdl3" } && inventory?["mdl3"] == nil
    }

    func appear(_ state: AppState) async {
        app = state
        changedTarget(state)
        if catalog == nil {
            do { catalog = try await service.catalog() }
            catch { failure = ModFailure(.catalog) }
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
        entry.requires.allSatisfy { catalog?[$0.key]?.version == $0.value }
    }

    func fetch(_ entry: ModCatalog.Entry) {
        guard entry.component, let catalog, staged == nil else { return }
        start(.downloading) { [self] in
            let downloaded = try await service.addingDependency(to: nil, catalog: catalog)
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
            guard matches(item.name, author: item.author, section: item.category) else { continue }
            switch filter {
            case .enabled where !item.enabled, .disabled where item.enabled: continue
            case .attention where !item.changed && !item.stale && !item.dependencyIssue && item.managed: continue
            default: break
            }
            if catalog?[item.id]?.component == true { deps.append(item) } else { rows.append(item) }
        }
        visible = rows
        components = deps
        selected.formIntersection((rows + deps).map(\.id))
    }

    func pick(entry: String? = nil, replacing: String? = nil) {
        guard !working, staged == nil || (entry == nil && replacing == nil) else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = replacing == nil
        panel.allowedContentTypes = [.zip, .folder]
        panel.resolvesAliases = false
        panel.begin { [weak self] response in
            if response == .OK { self?.analyze(panel.urls, entry: entry, replacing: replacing) }
        }
    }

    func analyze(_ urls: [URL], entry: String? = nil, replacing: String? = nil) {
        guard !urls.isEmpty, let catalog else { return }
        start(.reading) { [self] in
            var imported = try await service.analyze(urls, adding: entry == nil && replacing == nil ? staged : nil,
                                                     catalog: catalog)
            if let entry, let spec = catalog[entry] {
                guard canOffer(spec) else { throw ModFailure(.version, spec.name) }
                if !spec.files.isEmpty {
                    guard imported.packages.contains(where: { $0.id == entry }) else { throw ModFailure(.version, spec.name) }
                } else {
                    guard imported.packages.count == 1, imported.packages[0].id.hasPrefix("asset-") else {
                        throw ModFailure(.unsupported)
                    }
                    // A user-selected association is not a verified author hash.
                    imported.packages[0].id = Self.referenceID(entry)
                    imported.packages[0].category = spec.category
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

    static func referenceID(_ key: String) -> String {
        "asset-" + CoreHash.sha256(Data(("reference|" + key).utf8))
    }

    func cancel() { if working { app?.tasks.cancel() } }

    func clearDecision() {
        confirmation = nil
        includeUnused = false
        cleanConfig = false
        failure = nil
        nativeError = nil
        success = false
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
        run(action.operation, ids: action.ids)
    }

    func run(_ op: ModRequest.Operation, ids: [String] = [], acceptOverlap: Bool = false) {
        guard let app, app.selectedFXRunning == true, app.canRequestFXAction,
              !NativeLocalization.isolatedUXSmoke else { failure = .init(.disconnected); return }
        if op != .scan && op != .recover && inventory?.pending == true { failure = .init(.recovery); return }
        let root = app.runtimeRoot
        let captured = app.capturedFXAction(root: root)
        let request = ModRequest(operation: op, ids: ids, token: inventory?.token ?? "",
                                 includeUnused: includeUnused, cleanConfig: cleanConfig, acceptOverlap: acceptOverlap)
        guard op == .scan || !request.token.isEmpty else { failure = .init(.stale); return }
        scanRequested = false
        start(.checking, audible: op != .scan) { [self] in
            let bound = try await app.bindFXAction(captured).parameters
            let payload = op == .install ? staged : nil
            var prepared = payload
            if op == .install, needsLoader, let catalog {
                phase = .downloading
                prepared = try await service.addingDependency(to: payload, catalog: catalog,
                                                               installed: Set(inventory?.items.map(\.id) ?? []))
            }
            try Task.checkCancellation()
            guard root == app.runtimeRoot, app.canRequestFXAction else { throw ModFailure(.target) }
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
            inventory = result
            selected = []
            if op == .install {
                clearImport()
                query = ""
                category = ""
                filter = .all
                tab = .installed
            }
            if op != .scan { success = true }
        }
    }

    private func start(_ initial: Phase, audible: Bool = false, operation: @escaping @MainActor () async throws -> Void) {
        guard let app, !working, !app.tasks.busy else { return }
        guard app.canRequestFXAction || (initial != .checking && app.gameRunningForUpdate != true) else {
            failure = .init(.running)
            return
        }
        let id = UUID()
        clearDecision()
        phase = initial
        app.tasks.start { [self] in
            defer { phase = nil }
            do {
                try await operation()
                if audible { InterfaceSound.shared.finish(taskID: id, succeeded: true) }
            } catch {
                if initial != .reading && (error is CancellationError || error is ErrorState) { inventory = nil }
                if let issue = error as? ModFailure {
                    failure = issue
                    if [.target, .disconnected, .stale, .recovery].contains(issue.code) { inventory = nil }
                } else if let native = error as? ErrorState {
                    nativeError = native
                } else if !Task.isCancelled {
                    failure = ModFailure(.invalid)
                }
                if audible && !Task.isCancelled { InterfaceSound.shared.finish(taskID: id, succeeded: false) }
            }
        }
    }
}

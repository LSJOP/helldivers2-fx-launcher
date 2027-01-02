import SwiftUI

// The existing full-width gallery reveals the top of the page. Remember
// the list's position for this visit only, without observing every scroll.
private struct ModGalleryPosition: NSViewRepresentable {
    let open: Bool

    final class Marker: NSView {
        var offset: CGFloat?
    }

    func makeNSView(context: Context) -> Marker { Marker() }

    func updateNSView(_ marker: Marker, context: Context) {
        guard open != (marker.offset != nil), let scroll = marker.enclosingScrollView,
              let document = scroll.documentView else { return }
        let clip = scroll.contentView
        if let offset = marker.offset {
            marker.offset = nil
            // Wait for the inline preview to leave the document before clamping.
            Task { @MainActor [weak marker] in
                guard let marker, marker.offset == nil, marker.enclosingScrollView === scroll else { return }
                let maximum = max(0, document.bounds.height - clip.bounds.height)
                let y = min(maximum, max(0, offset))
                clip.scroll(to: CGPoint(x: clip.bounds.minX, y: document.isFlipped ? y : maximum - y))
                scroll.reflectScrolledClipView(clip)
            }
        } else {
            marker.offset = document.isFlipped ? clip.bounds.minY : document.bounds.height - clip.bounds.maxY
        }
    }
}

struct ModManagerView: View {
    @Bindable var manager: ModManager
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.tourStep) private var tourStep
    @State private var targeted = false
    @State private var viewport: CGFloat = 0
    @FocusState private var searchFocused: Bool

    private var copy: ModCopy { .init(language: state.languageCode) }
    private var connected: Bool {
        tourStep == nil && state.selectedFXRunning == true && state.credentialConnectionStatus == "connected" && !NativeLocalization.isolatedUXSmoke
    }
    private var available: Bool { connected && manager.live && state.canRequestFXAction && !tasks.busy }
    private var synchronizationKey: String {
        [state.targetInspectionIdentity, ModManager.displayScope(state) ?? "",
         connected ? "connected" : "offline", state.canRequestFXAction ? "idle" : "busy"].joined(separator: "|")
    }
    private var blocked: Bool { tasks.busy || !state.canRequestFXAction }

    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: theme)
        VStack(alignment: .leading, spacing: TacticalSpacing.medium) {
            TacticalPageHeader(title: copy("ui.mod.title"))
            VStack(alignment: .leading, spacing: TacticalSpacing.medium) {
                toolbar
                if let listing = manager.gallery {
                    let latest = manager.recommendations.offers.first { $0.id == listing.id }?.listing
                    ModGallery(listing: latest ?? listing, manager: manager, copy: copy)
                }
                ModFeedback(manager: manager, copy: copy, available: available)
                switch manager.tab {
                case .featured:
                    ModShelf(manager: manager, copy: copy, blocked: blocked, available: available)
                case .installed:
                    InstalledMods(manager: manager, copy: copy, available: available)
                case .local:
                    if let plan = manager.sharePlan {
                        ModSharePreview(manager: manager, copy: copy, plan: plan, available: available)
                    } else if let batch = manager.localImport {
                        ModBatchPreview(manager: manager, copy: copy, batch: batch, available: available)
                    } else if let staged = manager.staged {
                        ModPreview(manager: manager, copy: copy, batch: staged, available: available)
                    } else {
                        dropArea(c)
                        ModDownloadShelf(manager: manager, copy: copy)
                    }
                }
            }
            .frame(minHeight: manager.currentPage > 1 ? max(0, viewport - 36) : nil, alignment: .top)
            .background(alignment: .topLeading) {
                ModListPosition(manager: manager, ticket: manager.scrollTicket, viewport: $viewport)
                    .frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .background {
            ModGalleryPosition(open: manager.gallery != nil)
                .id(manager.tab).id(manager.feed)
                .frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true)
        }
        .overlay {
            if targeted && (manager.tab != .local || manager.hasImport) {
                RoundedRectangle(cornerRadius: TacticalSpacing.corner).strokeBorder(c.accent, style: .init(lineWidth: 2, dash: [8, 5]))
                    .background(c.accent.opacity(0.06)).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard tourStep == nil, !blocked, manager.sharedProfile == nil,
                  !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
            manager.analyze(urls)
            return true
        } isTargeted: { targeted = $0 }
        .task(id: synchronizationKey) {
            if tourStep == nil { await ModImageCache.shared.pause(!state.canRequestFXAction) }
            await manager.appear(state)
        }
        .onChange(of: tasks.busy) { if !tasks.busy && connected { manager.resumePendingScan() } }
        .onChange(of: manager.tab) {
            manager.gallery = nil
            InterfaceSound.shared.play(.card)
            manager.selected = []
            if manager.confirmation != nil { manager.clearDecision() }
            if manager.tab != .installed && manager.platform == .local { manager.platform = nil }
            if manager.tab == .installed, !manager.live && !manager.working { manager.scanIfConnected() }
        }
        .onChange(of: manager.feed) { manager.gallery = nil }
        .onChange(of: manager.gallery?.id) {
            if let id = manager.gallery?.id, let offer = manager.recommendations.offers.first(where: { $0.id == id }) {
                manager.viewed(offer)
            }
        }
        .onChange(of: manager.recommendations.snapshot.lastSuccess) { manager.refilterCategories() }
    }

    private func dropArea(_ colors: TacticalColors) -> some View {
        VStack(spacing: TacticalSpacing.medium) {
            Image(systemName: "tray.and.arrow.down").font(.largeTitle)
                .foregroundStyle(colors.accent).accessibilityHidden(true)
            Text(copy("ui.mod.drop")).font(TacticalTypography.module)
            Text(copy("ui.mod.dropDetail")).font(TacticalTypography.body).foregroundStyle(colors.muted)
                .fixedSize(horizontal: false, vertical: true)
            importButton
        }
        .multilineTextAlignment(.center)
        .padding(TacticalSpacing.panel)
        .frame(maxWidth: .infinity, minHeight: 198)
        .background { TacticalPanelMaterial(cornerRadius: TacticalSpacing.corner) }
        .overlay {
            RoundedRectangle(cornerRadius: TacticalSpacing.corner)
                .strokeBorder(colors.accent.opacity(targeted ? 1 : 0.45),
                              style: .init(lineWidth: targeted ? 2 : 1, dash: [7, 6]))
                .background {
                    RoundedRectangle(cornerRadius: TacticalSpacing.corner)
                        .fill(colors.accent.opacity(targeted ? 0.09 : 0))
                }
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: targeted)
        .help(copy("ui.mod.formats"))
        .accessibilityIdentifier("mods.dropArea")
    }

    private var importButton: some View {
        TacticalButton(title: copy("ui.mod.import"), symbol: "square.and.arrow.down", primary: true) { manager.pick() }
            .keyboardShortcut(tourStep == nil ? KeyboardShortcut("o", modifiers: .command) : nil)
            .accessibilityIdentifier("mods.import").disabled(blocked || manager.catalog == nil)
    }

    @ViewBuilder private var toolbar: some View {
        HStack(spacing: TacticalSpacing.medium) {
            ViewThatFits(in: .horizontal) {
                tabs.pickerStyle(.segmented).fixedSize()
                tabs.tacticalMenuPicker().frame(width: 178)
            }
            .tourTarget(.mods).id(TourStep.mods)
            Spacer(minLength: 0)
            HStack(spacing: TacticalSpacing.small) {
                ViewThatFits(in: .horizontal) {
                    websites(compact: false)
                    websites(compact: true)
                }
                ModRefreshButton(manager: manager, copy: copy, enabled: manager.canCheckManually && !tasks.busy)
                more
            }
            .controlSize(.regular)
            .fixedSize()
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .contain).accessibilityIdentifier("mods.toolbar")
        environment
        if manager.tab != .local { filters }
        if !manager.recommendations.snapshot.failed.isEmpty {
            Label(copy("ui.mod.feedFailure"), systemImage: "wifi.exclamationmark")
                .font(TacticalTypography.caption).foregroundStyle(.secondary)
        }
        if manager.storageError || manager.recommendations.evidence.unavailable ||
            manager.recommendations.snapshot.writeFailed || manager.history.writeFailed {
            TacticalWarningBanner(text: copy("ui.mod.storageError"))
        }
        if manager.tab != .local && !manager.favoriteUpdates.isEmpty {
            TacticalActionRow {
                Button { manager.favoritesOnly.toggle() } label: {
                    Label(copy("ui.mod.favorites"), systemImage: manager.favoritesOnly ? "star.fill" : "star")
                }.buttonStyle(TacticalButtonStyle())
                if !manager.favoriteUpdates.isEmpty {
                    Text(copy("ui.mod.newVersion") + " · " + manager.favoriteUpdates.map(\.entry.name).joined(separator: ", "))
                        .font(TacticalTypography.caption).lineLimit(2)
                }
            }
        }
        if manager.showHistory { ModHistoryView(manager: manager, copy: copy) }
        if manager.showStorage { ModStorageView(manager: manager, copy: copy, available: available) }
        if manager.showProfiles { ModProfiles(manager: manager, copy: copy, available: available) }
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.shield").accessibilityHidden(true)
            Text(copy("ui.mod.risk")).fixedSize(horizontal: false, vertical: true)
        }.font(TacticalTypography.caption).foregroundStyle(.secondary)
    }

    private var environment: some View {
        TacticalActionRow {
            Group {
                if state.gameRunningForUpdate == true || !state.canRequestFXAction {
                    Label(copy(manager.inventory == nil ? "ui.mod.running" : "ui.mod.snapshot"), systemImage: "lock")
                } else if state.selectedFXRunning != true {
                    Label(copy(manager.lastSync == nil ? "ui.mod.fxStopped" : "ui.mod.offlineSnapshot"), systemImage: "power")
                } else if !connected {
                    TacticalButton(title: copy("ui.mod.connect"), symbol: "link") {
                        state.connectCredential("", keyPassphrase: "")
                    }.disabled(tasks.busy)
                } else if manager.live {
                    Label(copy("ui.mod.connected"), systemImage: "checkmark.circle")
                } else if manager.working {
                    Label(copy("ui.mod.checking"), systemImage: "arrow.triangle.2.circlepath")
                } else {
                    TacticalButton(title: copy("ui.mod.inspect"), symbol: "arrow.clockwise") { manager.run(.scan) }
                        .disabled(!manager.canInspect)
                }
                if let date = manager.lastSync, !manager.live {
                    Text((state.selectedFXRunning == true ? copy("ui.mod.lastSync") + " · " : "") +
                         date.formatted(date: .abbreviated, time: .shortened)).monospacedDigit()
                        .accessibilityLabel(copy("ui.mod.lastSync") + " · " + date.formatted())
                        .accessibilityIdentifier("mods.lastSync")
                }
                if state.selectedFXRunning != true {
                    Text(copy("ui.mod.offline"))
                }
                if manager.scanFailed {
                    Label(copy("ui.mod.syncFailed"), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).accessibilityIdentifier("mods.syncFailed")
                }
                if let date = manager.recommendations.snapshot.lastSuccess {
                    Text(copy("ui.mod.lastRefresh") + " · " + date.formatted(date: .abbreviated, time: .shortened))
                        .monospacedDigit().accessibilityIdentifier("mods.lastRefresh")
                }
            }
            .font(TacticalTypography.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("mods.environment")
    }

    private var tabs: some View {
        Picker(copy("ui.mod.title"), selection: $manager.tab) {
            Text(copy("ui.mod.featuredTab")).tag(ModManager.Tab.featured)
            let updates = manager.updates.filter { !$0.ignored }.count
            Text(copy("ui.mod.installed") + (updates == 0 ? "" : " · \(updates)"))
                .tag(ModManager.Tab.installed)
            Text(copy("ui.mod.local")).tag(ModManager.Tab.local)
        }.labelsHidden().accessibilityIdentifier("mods.tab")
    }

    private var filters: some View {
        TacticalActionRow {
            if manager.tab == .featured {
                Picker(copy("ui.mod.featuredTab"), selection: $manager.feed) {
                    Text(copy("ui.mod.featured")).tag(ModManager.Feed.featured)
                    Text(copy("ui.mod.hot")).tag(ModManager.Feed.hot)
                    Text(copy("ui.mod.recent")).tag(ModManager.Feed.recent)
                    Text(copy("ui.mod.favorites")).tag(ModManager.Feed.favorites)
                    Text(copy("ui.mod.viewed")).tag(ModManager.Feed.viewed)
                }.labelsHidden().tacticalMenuPicker().fixedSize().accessibilityIdentifier("mods.feed")
            } else if let inventory = manager.inventory {
                let count = inventory.items.filter { $0.origin != "unknown" && manager.catalog?[$0.id]?.component != true }.count + (manager.hostItem == nil ? 0 : 1)
                Text(copy("ui.mod.installed") + " · " + String(count)).font(TacticalTypography.module)
                    .monospacedDigit().fixedSize().accessibilityIdentifier("mods.count")
            }
            search
            Picker(copy("ui.mod.category"), selection: $manager.category) {
                Text(copy("ui.mod.categories")).tag("")
                ForEach(copy.categories, id: \.self) { key in Text(copy.category(key)).tag(key) }
            }
            .labelsHidden().tacticalMenuPicker().fixedSize().accessibilityIdentifier("mods.category")
            Picker(copy("ui.mod.platforms"), selection: Binding(get: {
                manager.officialOnly ? "official" : manager.platform?.rawValue ?? ""
            }, set: { value in
                manager.platform = ModPlatform(rawValue: value)
                manager.officialOnly = value == "official"
            })) {
                Text(copy("ui.mod.platforms")).tag("")
                Text(copy("ui.mod.official")).tag("official")
                ForEach(ModPlatform.allCases.filter { $0 != .local || manager.tab == .installed }, id: \.self) { value in
                    Text(copy.source(value)).tag(value.rawValue)
                }
            }.labelsHidden().tacticalMenuPicker().fixedSize().accessibilityIdentifier("mods.platform")
            HStack(spacing: TacticalSpacing.small) {
                Picker(copy("ui.mod.status"), selection: $manager.filter) {
                    ForEach(ModManager.Filter.allCases.filter { $0 != .absent || manager.tab != .installed }, id: \.self) { filter in
                        Text(copy.filter(filter)).tag(filter)
                    }
                }.labelsHidden().tacticalMenuPicker().fixedSize().accessibilityIdentifier("mods.filter")
                Picker(copy("ui.mod.sort"), selection: $manager.sort) {
                    ForEach(manager.tab == .installed ? ModSort.library : ModSort.online, id: \.self) { sort in
                        Text(copy.sort(sort, tab: manager.tab)).tag(sort)
                    }
                }.labelsHidden().tacticalMenuPicker().fixedSize().accessibilityIdentifier("mods.sort")
                    .help(copy("ui.mod.sort") + " · " + copy("ui.mod.orderHint"))
            }
        }
    }

    /// Only user-initiated, fixed HTTPS destinations. No embedded browser,
    /// download protocol registration, website previews or login state.
    private func websites(compact: Bool) -> some View {
        Menu {
            ForEach(ModSite.allCases, id: \.rawValue) { site in
                if let url = URL(string: site.address) {
                    Link(destination: url) {
                        Label(site.rawValue, systemImage: "arrow.up.right.square")
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "globe")
                if !compact { Text(copy("ui.mod.sites")) }
            }
        }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(TacticalButtonStyle()).fixedSize()
        .accessibilityLabel(copy("ui.mod.sites")).help(copy("ui.mod.sites"))
        .accessibilityIdentifier("mods.sites")
    }

    private var search: some View {
        HStack(spacing: 6) {
            Button { searchFocused = true } label: { Image(systemName: "magnifyingglass").foregroundStyle(.secondary) }
                .keyboardShortcut(tourStep == nil ? KeyboardShortcut("f", modifiers: .command) : nil).buttonStyle(.plain)
                .accessibilityLabel(copy("ui.mod.search")).help(copy("ui.mod.search") + " (⌘F)")
            TextField(copy("ui.mod.search"), text: $manager.query)
                .textFieldStyle(.plain).focused($searchFocused).accessibilityIdentifier("mods.search")
            if !manager.query.isEmpty {
                Button { manager.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).accessibilityLabel(copy("ui.069"))
            }
        }
        .frame(width: 175).padding(.horizontal, 10).frame(height: 30)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: TacticalSpacing.corner))
    }

    private var more: some View {
        Menu {
            Toggle(copy("ui.mod.autoUpdates"), isOn: $manager.automaticUpdates)
                .disabled(NativeLocalization.isolatedUXSmoke)
            if manager.tab == .installed { Toggle(copy("ui.mod.favorites"), isOn: $manager.favoritesOnly) }
            ModPageSize(manager: manager, copy: copy)
            if !manager.preferences.viewed.isEmpty {
                Button(copy("ui.mod.clearViewed")) { manager.change(.clearViewed) }
            }
            if manager.inventory != nil {
                Toggle(copy("ui.mod.profiles"), isOn: $manager.showProfiles)
            }
            Button(copy("ui.mod.importProfile")) { manager.importShare() }
                .disabled(blocked || manager.hasImport)
            Button(copy("ui.mod.exportProfile")) { manager.exportShare() }
                .disabled(blocked || manager.managed.isEmpty)
            Toggle(copy("ui.mod.history"), isOn: $manager.showHistory)
            Toggle(copy("ui.mod.storage"), isOn: $manager.showStorage)
            Divider()
            if let inventory = manager.inventory {
                Text(copy("ui.mod.steamGame") + " · 553850")
                Text(copy("ui.mod.gameBuild") + " · " + inventory.build)
                Text(copy("ui.mod.free") + " · " + copy.size(inventory.free))
                Divider()
            }
            Button(copy("ui.mod.inspect")) { manager.run(.scan) }.disabled(!manager.canInspect)
            Button(copy("ui.mod.disableAll")) { manager.run(.disableAll) }
                .disabled(!available || !manager.managed.contains(where: \.enabled))
            Button(copy("ui.mod.removeAll"), role: .destructive) {
                manager.review(.remove, ids: manager.managed.map(\.id))
            }.disabled(!available || manager.managed.isEmpty)
            Button(copy("ui.mod.restore")) { manager.review(.restore, ids: []) }
                .disabled(!available || manager.managed.isEmpty)
            Button(copy("ui.mod.reapply")) { manager.run(.reapply) }
                .disabled(!available || manager.managed.isEmpty)
            Button(copy("ui.mod.undoOrder")) { manager.run(.undoOrder) }
                .disabled(!available || manager.inventory?.canUndoOrder != true)
            Button(copy("ui.mod.resetOrder")) { manager.run(.resetOrder) }
                .disabled(!available || manager.inventory?.canResetOrder != true)
            if !manager.external.isEmpty {
                Button(copy("ui.mod.adopt")) { manager.review(.adopt, ids: manager.external.map(\.id)) }.disabled(!available)
            }
        } label: { Image(systemName: "ellipsis.circle").frame(width: 16, height: 16) }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(TacticalButtonStyle()).fixedSize()
        .accessibilityLabel(copy("ui.mod.more")).help(copy("ui.mod.more")).accessibilityIdentifier("mods.more")
    }
}

private enum ModSite: String, CaseIterable {
    case nexus = "Nexus Mods"
    case banana = "GameBanana"
    case github = "GitHub"
    case wiki = "Helldivers 2 Modding Wiki"

    var address: String {
        switch self {
        case .nexus: "https://www.nexusmods.com/helldivers2/mods/top?offset=-1"
        case .banana: "https://gamebanana.com/mods/games/20276"
        case .github: "https://github.com/search?q=%22Helldivers+2%22+HUD+archived%3Afalse&type=repositories"
        case .wiki: "https://boxofbiscuits97.github.io/HD2-Modding-Wiki/user/overview.html"
        }
    }
}

struct ModCopy {
    let language: String
    var categories: [String] { ModFunction.allCases.map(\.rawValue) + ["text"] }
    func callAsFunction(_ key: String) -> String { NativeStrings.text(key, language: language) }
    func size<T: BinaryInteger>(_ count: T) -> String {
        count < 0 ? self("ui.366") : ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }
    func requirements(_ entry: ModCatalog.Entry, catalog: ModCatalog?) -> String {
        requirements(entry.requires, catalog: catalog)
    }
    func requiredIDs(_ required: [String: String], catalog: ModCatalog?) -> [String] {
        let direct = Array(required.keys)
        return Set(direct).union(catalog?.dependencies(of: direct) ?? []).sorted { lhs, rhs in
            lhs != rhs && (lhs == "mdl3" || (rhs != "mdl3" && lhs < rhs))
        }
    }
    func requirements(_ required: [String: String], catalog: ModCatalog?) -> String {
        let labels = requiredIDs(required, catalog: catalog).map { catalog?[$0]?.name ?? $0 }
        return labels.isEmpty ? "" : self("ui.mod.required") + " · " + labels.joined(separator: " + ")
    }
    func category(_ value: String) -> String {
        self(switchCategory(value))
    }
    private func switchCategory(_ value: String) -> String {
        switch value {
        case "network": "ui.mod.network"
        case "time": "ui.mod.time"
        case "character": "ui.mod.character"
        case "utility": "ui.mod.utility"
        case "other": "ui.mod.other"
        case "hud": "ui.mod.hud"
        case "visual": "ui.mod.visual"
        case "armor": "ui.mod.armor"
        case "weapon": "ui.mod.weapon"
        case "audio": "ui.mod.audio"
        case "text": "ui.mod.text"
        case "framework": "ui.mod.framework"
        case "data": "ui.mod.data"
        default: "ui.366"
        }
    }
    func filter(_ value: ModManager.Filter) -> String {
        switch value {
        case .all: self("ui.mod.allStatus")
        case .enabled: self("ui.mod.enabled")
        case .disabled: self("ui.mod.disabled")
        case .attention: self("ui.mod.attention")
        case .updates: self("ui.mod.hasUpdate")
        case .absent: self("ui.mod.absent")
        }
    }
    func source(_ platform: ModPlatform) -> String {
        platform == .local ? self("ui.mod.local") : platform.brand
    }
    func sort(_ sort: ModSort, tab: ModManager.Tab) -> String {
        let key: String = switch sort {
        case .standard: tab == .featured ? "ui.mod.recommended" : "ui.mod.defaultSort"
        case .downloads: "ui.mod.count"
        case .popularity: "ui.mod.popular"
        case .published: "ui.mod.published"
        case .updated: tab == .installed ? "ui.mod.modifiedOn" : "ui.mod.updated"
        case .name: "ui.mod.name"
        case .size: "ui.mod.size"
        case .installed: "ui.mod.installedOn"
        case .enabled: "ui.mod.byEnabled"
        case .priority: "ui.mod.priority"
        }
        return self(key)
    }
    func status(_ item: ModInventory.Item?) -> String {
        guard let item else { return self("ui.mod.absent") }
        if !item.managed { return self("ui.mod.installed") + " · " + self(item.origin == "external" ? "ui.mod.external" : "ui.mod.unknown") }
        return filter(item.enabled ? .enabled : .disabled)
    }
    func message(_ issue: ModFailure) -> String {
        let key = switch issue.code {
        case .unsafe: "ui.mod.errUnsafe"
        case .invalid: "ui.mod.errInvalid"
        case .large: "ui.mod.errLarge"
        case .unsupported: "ui.mod.errUnsupported"
        case .options: "ui.mod.errOptions"
        case .incomplete: "ui.mod.errIncomplete"
        case .script: "ui.mod.errScript"
        case .catalog, .download: "ui.mod.errDownload"
        case .duplicate: "ui.mod.errDuplicate"
        case .space: "ui.mod.errSpace"
        case .target: "ui.mod.errTarget"
        case .busy: "ui.224"
        case .changed: "ui.mod.errChanged"
        case .running: "ui.mod.running"
        case .conflict, .overlap: "ui.mod.errConflict"
        case .unindexed: "ui.mod.unindexedBank"
        case .missing: "ui.mod.errMissing"
        case .cycle: "ui.mod.errCycle"
        case .version: "ui.mod.errVersion"
        case .order: "ui.mod.errOrder"
        case .shared: "ui.mod.errShared"
        case .update: "ui.mod.errUpdate"
        case .recovery: "ui.mod.errRecovery"
        case .restored: "ui.mod.errRestored"
        case .disconnected: "ui.mod.errConnect"
        case .stale: "ui.mod.errStale"
        case .damaged: "ui.mod.errDamaged"
        case .config: "ui.mod.errConfig"
        }
        return self(key) + (issue.detail.isEmpty ? "" : " · " + issue.detail)
    }
}

struct ModPendingActions: View {
    let manager: ModManager
    let task: ModInstallTicket
    let copy: ModCopy

    var body: some View {
        if task.review || task.error != nil {
            TacticalButton(title: copy(task.error == nil ? "ui.mod.continueInstall" : "ui.graphics.session.retry"),
                           symbol: "arrow.clockwise") {
                manager.retryInstall(task.id, approve: task.error == nil)
            }.disabled(!manager.canQueue).accessibilityIdentifier("mods.resume." + task.id)
        }
        Button(copy("ui.037")) { manager.cancelTicket(task.id) }
            .disabled(manager.transferringID == task.id)
            .accessibilityIdentifier("mods.cancelPending." + task.id)
    }
}

private struct ModDownloadShelf: View {
    let manager: ModManager
    let copy: ModCopy

    var body: some View {
        if !manager.archives.isEmpty || !manager.tickets.isEmpty {
            TacticalPanel(number: "", title: copy("ui.mod.cached"), symbol: "internaldrive") {
                TacticalActionRow {
                    Text(copy.size(manager.downloads.bytes)).monospacedDigit()
                    Button(copy("ui.mod.cleanUnused")) { manager.cleanArchives() }
                        .disabled(manager.working || manager.measuring)
                }
                ForEach(manager.tickets) { task in
                    TacticalDivider()
                    Text(task.name + " · " + copy("ui.mod.pendingInstall")).font(TacticalTypography.module)
                    if let reason = task.error.flatMap(ModFailure.Code.init(rawValue:)) {
                        Text(copy("ui.mod.installFailed") + " · " + copy.message(.init(reason)))
                    } else { Text(copy(manager.waitKey(task))).foregroundStyle(.secondary) }
                    TacticalActionRow { ModPendingActions(manager: manager, task: task, copy: copy) }
                }
                ForEach(manager.archives) { row in
                    TacticalDivider()
                    archive(row)
                }
            }.font(TacticalTypography.body)
        }
    }

    @ViewBuilder private func archive(_ row: ModCachedArchive) -> some View {
        let offer = manager.listing(for: row)
        let item = manager.installed(row)
        let pending = manager.tickets.contains { $0.digest == row.id }
        let version = ModVersion.label(row.event.version).map { " · " + $0 } ?? ""
        Text(row.event.name + version).font(TacticalTypography.module)
        TacticalActionRow {
            Text(copy.size(row.bytes)).monospacedDigit()
            Text(copy("ui.mod.downloaded"))
            if pending { Text(copy("ui.mod.pendingInstall")) }
            else if item != nil || manager.inventory != nil { Text(copy.status(item)) }
            else { Text(copy("ui.mod.checkFirst")) }
            if row.event.installation == .failed && item == nil { Text(copy("ui.mod.installFailed")) }
        }.font(TacticalTypography.caption).foregroundStyle(.secondary)
        TacticalActionRow {
            if !pending {
                if let offer {
                    if item == nil || !offer.entry.hostHUD {
                        let label = item != nil ? "ui.mod.reinstall" :
                            row.event.installation == .failed ? "ui.graphics.session.retry" : "ui.mod.install"
                        TacticalButton(title: copy(label), symbol: "square.and.arrow.down", primary: true) {
                            manager.requestInstall(offer, cached: row, reinstall: item != nil)
                        }.disabled(!manager.canQueue || (offer.entry.hostHUD && manager.hostNotice != nil))
                            .accessibilityIdentifier("mods.cachedInstall." + offer.id)
                    }
                } else if row.event.modID != FXModRelease.host {
                    Button(copy("ui.mod.preview")) { manager.importArchive(row) }
                        .disabled(!manager.canQueue)
                }
            }
            Button(copy("ui.mod.reveal")) { manager.locate(row) }
                .accessibilityIdentifier("mods.finder." + row.event.modID)
            Button(copy("ui.mod.deleteCache"), role: .destructive) { manager.cleanArchives(row) }
                .disabled(pending || manager.working || manager.measuring)
        }
    }
}

import SwiftUI

struct ModManagerView: View {
    @Bindable var manager: ModManager
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.interfaceTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @State private var targeted = false
    @FocusState private var searchFocused: Bool

    private var copy: ModCopy { .init(language: state.languageCode) }
    private var connected: Bool {
        state.selectedFXRunning == true && state.credentialConnectionStatus == "connected" && !NativeLocalization.isolatedUXSmoke
    }
    private var available: Bool { connected && state.canRequestFXAction && !tasks.busy }
    private var blocked: Bool { tasks.busy || state.gameRunningForUpdate == true }

    var body: some View {
        let c = TacticalColors(scheme: scheme, theme: theme)
        VStack(alignment: .leading, spacing: TacticalSpacing.medium) {
            TacticalPageHeader(title: copy("ui.mod.title"))
            toolbar
            ModFeedback(manager: manager, copy: copy, available: available)
            if let staged = manager.staged {
                ModPreview(manager: manager, copy: copy, batch: staged, available: available)
            }
            if manager.tab == .featured {
                ModShelf(manager: manager, copy: copy, blocked: blocked)
            } else {
                InstalledMods(manager: manager, copy: copy, available: available)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: TacticalSpacing.corner).strokeBorder(c.accent, style: .init(lineWidth: 2, dash: [8, 5]))
                    .background(c.accent.opacity(0.06)).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !blocked, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
            manager.analyze(urls)
            return true
        } isTargeted: { targeted = $0 }
        .task { await manager.appear(state) }
        .onChange(of: connected) { manager.connectionChanged(connected) }
        .onChange(of: available) { if available { manager.resumePendingScan() } }
        .onChange(of: manager.tab) {
            InterfaceSound.shared.play(.card)
            manager.selected = []
            if manager.tab == .installed, manager.inventory == nil { manager.scanIfConnected() }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: manager.tab)
    }

    @ViewBuilder private var toolbar: some View {
        HStack(spacing: TacticalSpacing.small) {
            Picker(copy("ui.mod.title"), selection: $manager.tab) {
                Text(copy("ui.mod.featured")).tag(ModManager.Tab.featured)
                Text(copy("ui.mod.installed")).tag(ModManager.Tab.installed)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize().accessibilityIdentifier("mods.tab")
            Spacer(minLength: 0)
            ViewThatFits {
                Text(copy("ui.mod.drop")).font(TacticalTypography.caption).foregroundStyle(.secondary).fixedSize()
                Color.clear.frame(width: 0, height: 0)
            }
            TacticalButton(title: copy("ui.mod.import"), symbol: "square.and.arrow.down", primary: true) {
                manager.pick()
            }
            .keyboardShortcut("o", modifiers: .command)
            .accessibilityIdentifier("mods.import").disabled(blocked || manager.catalog == nil)
            Button {
                InterfaceSound.shared.play(.click)
                manager.run(.scan)
            } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(TacticalButtonStyle()).disabled(!available)
                .accessibilityLabel(copy("ui.262")).help(copy("ui.262"))
                .accessibilityIdentifier("mods.scan")
            more
        }
        TacticalActionRow {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(copy("ui.mod.search"), text: $manager.query)
                    .textFieldStyle(.plain).focused($searchFocused).accessibilityIdentifier("mods.search")
                if !manager.query.isEmpty {
                    Button { manager.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(copy("ui.069"))
                }
            }
            .frame(width: 192).padding(.horizontal, 10).frame(height: 30)
            .background(.primary.opacity(0.06), in: .rect(cornerRadius: TacticalSpacing.corner))
            Picker(copy("ui.mod.category"), selection: $manager.category) {
                Text(copy("ui.mod.categories")).tag("")
                ForEach(copy.categories, id: \.self) { key in
                    Text(copy.category(key)).tag(key)
                }
            }
            .labelsHidden().tacticalMenuPicker().fixedSize()
            .accessibilityIdentifier("mods.category")
            if manager.tab == .installed {
                Picker(copy("ui.mod.status"), selection: $manager.filter) {
                    ForEach(ModManager.Filter.allCases, id: \.self) { filter in
                        Text(copy.filter(filter)).tag(filter)
                    }
                }.labelsHidden().tacticalMenuPicker().fixedSize().accessibilityIdentifier("mods.filter")
            }
            if !connected {
                if state.gameRunningForUpdate == true {
                    Label(copy("ui.mod.running"), systemImage: "lock").font(TacticalTypography.caption)
                } else if state.selectedFXRunning == true {
                    TacticalButton(title: copy("ui.mod.connect"), symbol: "link") {
                        state.connectCredential("", keyPassphrase: "")
                    }.disabled(tasks.busy)
                } else {
                    Label(copy("ui.mod.offline"), systemImage: "power").font(TacticalTypography.caption)
                }
            } else if !state.canRequestFXAction {
                Label(copy("ui.mod.running"), systemImage: "lock").font(TacticalTypography.caption)
            } else if let inventory = manager.inventory {
                Text(verbatim: "553850 · \(inventory.build) · \(copy.size(inventory.free))")
                    .font(TacticalTypography.caption).monospacedDigit().foregroundStyle(.secondary)
                    .help(copy("ui.mod.free"))
            } else if !manager.working && manager.staged == nil {
                TacticalButton(title: copy("ui.mod.inspect"), symbol: "shippingbox") { manager.run(.scan) }
                    .disabled(!available)
            }
        }
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.shield").accessibilityHidden(true)
            Text(copy("ui.mod.risk")).fixedSize(horizontal: false, vertical: true)
        }.font(TacticalTypography.caption).foregroundStyle(.secondary)
    }

    private var more: some View {
        Menu {
            Button(copy("ui.mod.search")) { searchFocused = true }.keyboardShortcut("f", modifiers: .command)
            Divider()
            Button(copy("ui.mod.disableAll")) { manager.run(.disableAll) }
                .disabled(!available || !manager.managed.contains(where: \.enabled))
            Button(copy("ui.mod.restore")) { manager.review(.restore, ids: []) }
                .disabled(!available || manager.managed.isEmpty)
            Button(copy("ui.mod.reapply")) { manager.run(.reapply) }
                .disabled(!available || manager.managed.isEmpty)
            Button(copy("ui.mod.undoOrder")) { manager.run(.undoOrder) }
                .disabled(!available || manager.inventory?.canUndoOrder != true)
            if !manager.external.isEmpty {
                Button(copy("ui.mod.adopt")) { manager.review(.adopt, ids: manager.external.map(\.id)) }.disabled(!available)
            }
        } label: { Image(systemName: "ellipsis.circle") }
        .menuStyle(.borderlessButton).fixedSize()
        .accessibilityLabel(copy("ui.mod.more")).help(copy("ui.mod.more")).accessibilityIdentifier("mods.more")
    }
}

struct ModCopy {
    let language: String
    let categories = ["hud", "visual", "armor", "weapon", "audio", "text", "framework", "data", "unknown"]
    func callAsFunction(_ key: String) -> String { NativeStrings.text(key, language: language) }
    func size<T: BinaryInteger>(_ count: T) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }
    func category(_ value: String) -> String {
        self(switchCategory(value))
    }
    private func switchCategory(_ value: String) -> String {
        switch value {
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
        }
    }
    func status(_ item: ModInventory.Item?) -> String {
        guard let item else { return self("ui.mod.absent") }
        if item.changed { return self("ui.mod.modified") }
        if item.stale { return self("ui.mod.recheck") }
        if item.dependencyIssue { return self("ui.mod.depsBroken") }
        if !item.managed { return self(item.origin == "external" ? "ui.mod.external" : "ui.mod.unknown") }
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

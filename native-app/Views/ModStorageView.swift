import SwiftUI

struct ModStorageView: View {
    let manager: ModManager
    let copy: ModCopy
    let available: Bool

    private var busy: Bool { !manager.canLoadMedia || manager.working || manager.measuring }

    var body: some View {
        let usage = manager.inventory?.storage
        let total = manager.downloads.bytes + manager.artwork.bytes + (usage?.reclaimable ?? 0)
        TacticalPanel(number: "", title: copy("ui.mod.storage"), symbol: "internaldrive") {
            HStack {
                Text(copy("ui.mod.reclaimable") + " · " + copy.size(total))
                    .font(TacticalTypography.module).monospacedDigit()
                if manager.measuring { ProgressView().controlSize(.small) }
                Spacer()
                Button(copy("ui.mod.less")) { manager.showStorage = false }.buttonStyle(TacticalButtonStyle())
            }
            TacticalDivider()
            DisclosureGroup(copy("ui.mod.installed") + " · " + copy.size(usage?.installed ?? -1)) {
                ForEach(manager.managed) { item in
                    detail(item.name, bytes: item.size)
                }
            }
            cache(copy("ui.mod.cached"), usage: manager.downloads, category: .downloads, action: "ui.mod.clearCache")
            cache(copy("ui.mod.imageCache"), usage: manager.artwork, category: .artwork, action: "ui.mod.clearImages")
            HStack {
                DisclosureGroup(copy("ui.mod.backups") + " · " + copy.size(usage?.backups ?? -1)) {
                    Text(copy("ui.mod.retainRollback")).foregroundStyle(.secondary)
                    ForEach(manager.managed) { item in
                        ForEach(item.backups ?? []) { backup in
                            detail(item.name + " · " + backup.version, bytes: backup.size)
                        }
                    }
                }
                Spacer()
                Button(copy("ui.mod.pruneHistory")) {
                    if let usage { manager.review(.pruneHistory, ids: usage.prunable) }
                }.disabled(!available || (usage?.reclaimable ?? 0) == 0)
            }
            HStack {
                Text(copy("ui.mod.temporary") + " · " + copy.size(manager.temporaryBytes))
                Spacer()
                Button(copy("ui.mod.discardPreview")) { manager.clearImport() }
                    .disabled(busy || manager.temporaryBytes == 0)
            }
            Text(copy("ui.mod.uniqueStorage")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .font(TacticalTypography.caption).buttonStyle(TacticalButtonStyle())
        .task(id: manager.working || !manager.canLoadMedia) { await manager.measureCache() }
        .accessibilityIdentifier("mods.storage")
    }

    private func cache(_ label: String, usage: ModCacheUsage, category: ModManager.Clear, action: String) -> some View {
        HStack(alignment: .top) {
            DisclosureGroup(label + " · " + copy.size(usage.bytes)) {
                let groups = Dictionary(grouping: usage.files.keys) { key in
                    if category == .artwork { return key.hasPrefix("last-") ? copy("ui.mod.resources") : copy("ui.mod.imageCache") }
                    let hash = String(key.prefix(64))
                    return manager.history.events.first { $0.archiveSHA256 == hash }?.name ??
                        manager.catalog?.items.first { $0.packageSHA == hash }?.name ?? (String(hash.prefix(16)) + "…")
                }
                ForEach(groups.keys.sorted(), id: \.self) { name in
                    let files = groups[name] ?? []
                    detail(name + " · \(files.count)", bytes: files.reduce(0) { $0 + (usage.files[$1] ?? 0) })
                }
            }
            Spacer()
            Button(copy(action)) { Task { await manager.measureCache(clear: category) } }
                .disabled(busy || usage.bytes == 0)
        }
    }

    private func detail(_ text: String, bytes: Int) -> some View {
        HStack {
            Text(verbatim: text).lineLimit(2).textSelection(.enabled)
            Spacer()
            Text(copy.size(bytes)).monospacedDigit().fixedSize()
        }.foregroundStyle(.secondary)
    }
}

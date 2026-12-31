import SwiftUI

struct ModFavoriteButton: View {
    let entry: ModCatalog.Entry
    let manager: ModManager
    let copy: ModCopy

    var body: some View {
        let favorite = manager.preferences.favorites[entry.id] != nil
        Button {
            manager.toggleFavorite(entry)
        } label: {
            Image(systemName: favorite ? "star.fill" : "star").foregroundStyle(favorite ? Color.accentColor : .secondary)
        }.buttonStyle(.plain)
            .accessibilityLabel(copy(favorite ? "ui.mod.unfavorite" : "ui.mod.favorite"))
            .help(copy(favorite ? "ui.mod.unfavorite" : "ui.mod.favorite"))
            .accessibilityIdentifier("mods.favorite." + entry.id)
    }
}

struct ModPhoto: View {
    let listing: ModListing
    let url: URL
    let manager: ModManager
    @Environment(\.interfaceTheme) private var theme
    var full = false
    var index = 0
    @State private var image: CGImage?
    @State private var failed = false
    private struct Key: Hashable {
        let url: URL
        let revision: String
        let sync: Date?
        let online: Bool
    }
    var body: some View {
        let key = Key(url: url, revision: listing.imageRevision,
                      sync: manager.recommendations.snapshot.lastSuccess, online: manager.canLoadMedia)
        GeometryReader { geometry in
            Group {
                if let image {
                    Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: full ? .fit : .fill)
                } else if full {
                    if failed { ModIconCover(id: listing.id, tokenName: listing.cover, theme: theme) }
                    else { ProgressView().controlSize(.small) }
                } else { Color.clear }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .task(id: key) {
            failed = false
            let value = await ModImageCache.shared.image(url, revision: key.revision, sync: key.sync,
                pixels: full ? 2400 : 960, online: key.online,
                fallbackKey: listing.id + (full ? "-full-\(index)" : "-thumb"))
            guard !Task.isCancelled else { return }
            image = value
            failed = value == nil
        }
    }
}

/// Details show a lightweight preview; selecting a frame is the only way to
/// request full-size bytes. No timer, carousel or offscreen gallery prefetch.
struct ModPhotoStrip: View {
    let listing: ModListing
    let manager: ModManager
    let copy: ModCopy
    @Environment(\.interfaceTheme) private var theme
    var body: some View {
        if let url = listing.thumbnail {
            Button {
                manager.galleryIndex = 0
                manager.gallery = listing
            } label: {
                ModPhoto(listing: listing, url: url, manager: manager)
                    .frame(height: 120)
                    .background { ModIconCover(id: listing.id, tokenName: listing.cover, theme: theme) }
                    .clipShape(.rect(cornerRadius: 6))
                    .overlay(alignment: .bottomTrailing) {
                        Label(copy("ui.mod.previewImage") + " · " + String(listing.images.count),
                              systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(TacticalTypography.caption).padding(6)
                            .foregroundStyle(.white).background(.black.opacity(0.75), in: .rect(cornerRadius: 4))
                            .padding(6)
                    }
            }.buttonStyle(.plain)
        }
    }
}

struct ModGallery: View {
    let listing: ModListing
    @Bindable var manager: ModManager
    let copy: ModCopy

    var body: some View {
        let images = listing.images
        let index = min(manager.galleryIndex, max(0, images.count - 1))
        if images.indices.contains(index) {
            VStack(spacing: 10) {
                HStack {
                    Text(listing.name).font(TacticalTypography.module)
                    Text(listing.author).foregroundStyle(.secondary)
                    Spacer()
                    if images.count > 1 {
                        Button {
                            manager.galleryIndex = (index + images.count - 1) % images.count
                        } label: { Image(systemName: "chevron.left") }.accessibilityLabel(copy("ui.mod.previous"))
                        Text(verbatim: "\(index + 1) / \(images.count)").monospacedDigit()
                        Button {
                            manager.galleryIndex = (index + 1) % images.count
                        } label: { Image(systemName: "chevron.right") }.accessibilityLabel(copy("ui.mod.next"))
                    }
                    Button { manager.gallery = nil } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(copy("ui.mod.less"))
                }.buttonStyle(TacticalButtonStyle())
                ModPhoto(listing: listing, url: images[index], manager: manager, full: true, index: index)
                    .id(images[index]).frame(height: 398)
                TacticalLink(title: copy("ui.mod.source"), destination: listing.originalURL)
            }.padding(TacticalSpacing.panel)
                .background { TacticalPanelMaterial(cornerRadius: TacticalSpacing.corner) }
        }
    }
}

struct ModEvidenceDetails: View {
    let manager: ModManager
    let copy: ModCopy
    let id: String
    let item: ModInventory.Item?
    let target: String?

    var body: some View {
        let records = manager.recommendations.evidence.history(id, target: manager.inventory?.target)
        VStack(alignment: .leading, spacing: 6) {
            if let target { Text(copy("ui.mod.target") + " · " + target) }
            let result = item?.filesOK.map { copy($0 ? "ui.mod.verified" : "ui.mod.fileAbnormal") } ?? copy("ui.mod.unchecked")
            Text(copy("ui.mod.fileStatus") + " · " + result)
            if let inventory = manager.inventory {
                Text(verbatim: "Build \(inventory.build)  ·  FX \(inventory.fxVersion ?? copy("ui.366"))")
            }
            if let deps = item?.requires, !deps.isEmpty {
                Text(deps.keys.sorted().map { (manager.catalog?[$0]?.name ?? $0) + " " + (deps[$0] ?? "") }
                    .joined(separator: "  ·  "))
            }
            if !records.isEmpty {
                DisclosureGroup(copy("ui.mod.evidence") + " · " + String(records.count)) {
                    ForEach(records) { entry in
                        observation(entry)
                    }
                }
            }
        }
        .font(TacticalTypography.caption).foregroundStyle(.secondary)
    }

    private func observation(_ entry: ModEvidence.Entry) -> some View {
        let r = entry.record
        let status = copy(r.result == .deployed ? "ui.mod.deployed" :
                            r.result == .compatible ? "ui.mod.tested" : "ui.mod.incompatible")
        let source = entry.origin == .local ? copy("ui.mod.local") :
            (entry.origin == .project ? "GitHub" : "HD2FX") + " · " + r.source
        return VStack(alignment: .leading, spacing: 3) {
            Text(status + " · v" + r.version + " · Build " + r.gameBuild + " · FX " + r.fxVersion)
            Text(source + " · " + r.verifiedAt.formatted(date: .abbreviated, time: .shortened))
            if !r.dependencies.isEmpty {
                Text(r.dependencies.keys.sorted().map { $0 + " " + (r.dependencies[$0] ?? "") }.joined(separator: " · "))
            }
            DisclosureGroup("SHA-256") {
                Text(verbatim: ([r.archiveSHA256].compactMap { $0 } + r.fileSHA256).joined(separator: "\n"))
                    .font(TacticalTypography.log).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5)
    }
}

struct ModProfiles: View {
    @Bindable var manager: ModManager
    let copy: ModCopy
    let available: Bool
    @State private var name = ""
    @State private var editing: ModProfile?

    var body: some View {
        if let inventory = manager.inventory {
            TacticalPanel(number: "", title: copy("ui.mod.profiles"), symbol: "square.stack") {
                TacticalActionRow {
                    TextField(copy("ui.mod.name"), text: $name).textFieldStyle(.roundedBorder).frame(width: 190)
                    TacticalButton(title: copy(editing == nil ? "ui.mod.capture" : "ui.mod.save"),
                                   symbol: "square.and.arrow.down") {
                        var profile = editing ?? ModProfile(name: name, inventory: inventory)
                        profile.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        manager.change(.profile(profile))
                        editing = nil
                        name = ""
                    }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 64 ||
                               (editing == nil && manager.managed.isEmpty))
                    if editing != nil {
                        Button(copy("ui.037")) { editing = nil; name = "" }
                    }
                    Button(copy("ui.mod.vanilla")) { manager.run(.disableAll) }
                        .disabled(!available || !manager.canReturnToVanilla || manager.managed.isEmpty)
                }
                ForEach(manager.preferences.profiles) { profile in
                    let missing = profile.missingNames(in: inventory, catalog: manager.catalog)
                    TacticalActionRow {
                        Text(profile.name).font(TacticalTypography.module)
                        Text(copy("ui.mod.enabled") + " · " + String(profile.enabled.count))
                        Button(copy("ui.mod.applyProfile")) { manager.activate(profile) }
                            .disabled(!available || inventory.pending || !missing.isEmpty)
                        Menu {
                            Button(copy("ui.081")) {
                                var duplicate = profile
                                duplicate.id = UUID()
                                editing = duplicate
                                name = profile.name + " 2"
                            }
                            Button(copy("ui.mod.rename")) { editing = profile; name = profile.name }
                            Button(copy("ui.mod.capture")) {
                                var current = ModProfile(name: profile.name, inventory: inventory)
                                current.id = profile.id
                                manager.change(.profile(current))
                            }.disabled(manager.managed.isEmpty)
                            Button(copy("ui.network.stun.remove"), role: .destructive) {
                                manager.change(.remove(profile.id))
                                if editing?.id == profile.id { editing = nil; name = "" }
                            }
                        } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
                    }
                    if !missing.isEmpty {
                        Text(copy("ui.mod.errMissing") + " " + missing.joined(separator: ", "))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .font(TacticalTypography.body)
            .id(inventory.target)
        }
    }
}

struct ModUpdateRow: View {
    let manager: ModManager
    let update: ModUpdate
    let copy: ModCopy
    let available: Bool

    var body: some View {
        let offer = update.offer
        let version = offer.latest
        VStack(alignment: .leading, spacing: 5) {
            TacticalActionRow {
                if !update.ignored {
                    Text(copy("ui.mod.newVersion") + " · " + update.installed.version + " → " + version)
                    if update.canStage && !manager.live && !offer.entry.bundled {
                        Button(copy("ui.mod.download")) { manager.cacheOnly(offer) }
                            .disabled(!manager.canLoadMedia || manager.working)
                    } else if update.canStage {
                        Button(copy("ui.mod.update")) { manager.stageUpdates([update.id]) }
                            .disabled(!available || manager.staged != nil)
                    } else {
                        TacticalLink(title: copy("ui.mod.source"), destination: offer.advisory?.originalURL ?? offer.entry.source)
                    }
                }
                Button(copy(update.ignored ? "ui.mod.unignore" : "ui.mod.ignore") + " · " + version) {
                    manager.change(.ignore(update.id, update.ignored ? nil : version))
                }
            }
            if !update.ignored, let changes = offer.releaseNotes {
                Text(copy("ui.mod.changes") + " · " + changes.value(copy.language))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.font(TacticalTypography.caption)
    }
}

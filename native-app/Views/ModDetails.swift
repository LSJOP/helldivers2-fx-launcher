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

/// Only visible cards request thumbnails. The existing inline viewer fetches
/// a single selected original, never the rest of the gallery.
struct ModPhoto: View {
    let id: String
    let listing: ModListing?
    let manager: ModManager
    let copy: ModCopy
    var fullIndex: Int?
    var showCount = false
    var compact = false
    @State private var loaded: ModImageCache.Photo?
    @State private var failed = false

    private struct Key: Hashable {
        let candidates: [ModImageSource]
        let fallbackKeys: [String]
        let sync: Date?
        let online: Bool
    }
    private var candidates: [ModImageSource] {
        guard let listing else { return [] }
        guard let fullIndex else { return showCount ? listing.detailImages : listing.cardImages }
        return listing.viewerImages(at: fullIndex)
    }

    @ViewBuilder private func render(_ image: CGImage, in size: CGSize) -> some View {
        let picture = Image(decorative: image, scale: 1).resizable()
        let aspect = CGFloat(image.width) / CGFloat(image.height)
        if fullIndex != nil || showCount {
            picture.scaledToFit().frame(width: size.width, height: size.height)
                .background(Color(white: 0.055))
        } else {
            ModBannerPhoto(image: picture, aspect: aspect, size: size)
        }
    }

    var body: some View {
        let slot = showCount ? 0 : fullIndex
        let key = Key(candidates: candidates, fallbackKeys: listing?.fallbackKeys(fullIndex: slot) ?? [id + "-thumb"],
                      sync: manager.recommendations.snapshot.lastSuccess, online: manager.canLoadMedia)
        Group {
            if showCount, let listing {
                // Keep the loader mounted for a later refresh, but do not
                // duplicate the category banner when there is no preview.
                VStack(alignment: .leading, spacing: 6) {
                    if !failed {
                        content
                            .frame(width: compact ? 122 : nil, height: 120)
                            .clipShape(.rect(cornerRadius: 6))
                        if let loaded, listing.credits(loaded.origin ?? key.candidates.first) {
                            ModPhotoCredit(listing: listing, compact: compact)
                        }
                    }
                }
                .padding(.trailing, compact && !failed ? 13 : 0)
            } else {
                content
            }
        }
        .task(id: key) {
            if loaded?.origin?.platform == true && !key.candidates.contains(where: \.platform) { loaded = nil }
            let value = await ModImageCache.shared.load(key.candidates, sync: key.sync,
                pixels: slot == nil ? 960 : 2400, online: key.online, fallbackKeys: key.fallbackKeys)
            guard !Task.isCancelled else { return }
            loaded = value
            failed = value == nil
        }
    }

    private var content: some View {
        GeometryReader { geometry in
            Group {
                if let loaded {
                    let photo = render(loaded.image, in: geometry.size).contentShape(.rect)
                    if fullIndex == nil, let listing, !listing.images.isEmpty {
                        Button {
                            manager.galleryIndex = listing.galleryIndex(for: loaded.origin)
                            manager.gallery = listing
                        } label: {
                            photo.overlay(alignment: .bottomTrailing) {
                                if showCount {
                                    Label(compact ? String(listing.images.count) :
                                            copy("ui.mod.previewImage") + " · " + String(listing.images.count),
                                          systemImage: "arrow.up.left.and.arrow.down.right")
                                        .font(TacticalTypography.caption).padding(6)
                                        .foregroundStyle(.white).background(.black.opacity(0.75), in: .rect(cornerRadius: 4))
                                        .padding(6)
                                }
                            }
                        }.buttonStyle(.plain).accessibilityLabel(copy("ui.mod.previewImage"))
                            .accessibilityIdentifier((showCount ? "mods.strip." : "mods.photo.") + id)
                    } else { photo }
                } else if showCount {
                    ProgressView().controlSize(.small)
                } else if fullIndex != nil, let listing {
                    if failed { ModIconCover(id: id, function: listing.function, tokenName: listing.cover) }
                    else { ProgressView().controlSize(.small) }
                } else { Color.clear }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
    }
}

/// Only the banner is cropped. For narrow sources, extend the same decoded
/// image behind the label so the foreground can keep more of the subject.
private struct ModBannerPhoto: View {
    let image: Image
    let aspect: CGFloat
    let size: CGSize

    var body: some View {
        let ratio = size.width / max(1, size.height)
        ZStack {
            if aspect >= ratio * 0.72 && aspect <= ratio * 1.45 {
                image.scaledToFill().frame(width: size.width, height: size.height)
            } else {
                image.scaledToFill().frame(width: size.width, height: size.height).clipped()
                    .blur(radius: 12, opaque: true).opacity(0.78)
                if aspect > ratio {
                    image.scaledToFit().frame(width: size.width, height: size.height)
                } else {
                    subject
                }
            }
        }
        .frame(width: size.width, height: size.height).clipped()
        .background(Color(white: 0.055))
        .overlay {
            LinearGradient(stops: [
                .init(color: .black.opacity(0.81), location: 0),
                .init(color: .black.opacity(0.48), location: 0.30),
                .init(color: .clear, location: 0.62)
            ], startPoint: .leading, endPoint: .trailing)
        }
    }

    private var subject: some View {
        // Favour the upper part of portraits. Leave room for the lower
        // part of the subject on landscape screenshots.
        let landscape = min(1, max(0, (aspect - 0.86) / 0.64))
        let width = min(size.width, size.height * aspect * 4.5,
                        max(size.width * (0.68 - 0.04 * landscape), size.height * aspect * 1.55))
        let height = width / aspect
        let top = max(0, height - size.height) * (0.12 + 0.51 * landscape)
        let shift = min(size.width * 0.18, (size.width - width) / 2)
        let inset = width < size.width * 0.64
        return image.scaledToFill().frame(width: width, height: height)
            .offset(y: -top)
            .frame(width: width, height: size.height, alignment: .top).clipped()
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0), .init(color: .white, location: 0.23),
                    .init(color: .white, location: 0.86), .init(color: inset ? .clear : .white, location: 1)
                ], startPoint: .leading, endPoint: .trailing)
            }
            .offset(x: shift)
    }
}

private extension ModListing {
    func credits(_ origin: ModImageSource?) -> Bool {
        guard let origin else { return false }
        return origin.platform || (platform == .gamebanana &&
            platformPreview?.originals.contains(origin.url.absoluteString) == true)
    }
}

private struct ModPhotoCredit: View {
    let listing: ModListing
    var compact = false
    var body: some View {
        if let license = listing.platformPreview?.license, let link = license.link {
            let credit = ModPlatform.gamebanana.brand + " · " + listing.author + " · " + license.title
            TacticalLink(title: compact ? license.title : credit, destination: link)
                .help(credit).accessibilityLabel(credit)
        }
    }
}

struct ModPhotoStrip: View {
    let listing: ModListing
    let manager: ModManager
    let copy: ModCopy
    var compact = false
    var body: some View {
        if listing.thumbnail != nil {
            ModPhoto(id: listing.id, listing: listing, manager: manager, copy: copy, showCount: true, compact: compact)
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
                            .accessibilityIdentifier("mods.gallery.previous")
                        Text(verbatim: "\(index + 1) / \(images.count)").monospacedDigit()
                        Button {
                            manager.galleryIndex = (index + 1) % images.count
                        } label: { Image(systemName: "chevron.right") }.accessibilityLabel(copy("ui.mod.next"))
                            .accessibilityIdentifier("mods.gallery.next")
                    }
                    Button { manager.gallery = nil } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(copy("ui.mod.less"))
                        .accessibilityIdentifier("mods.gallery.close")
                }.buttonStyle(TacticalButtonStyle())
                ModPhoto(id: listing.id, listing: listing, manager: manager, copy: copy, fullIndex: index)
                    .id(images[index]).frame(height: 398)
                TacticalActionRow {
                    TacticalLink(title: copy("ui.mod.source"), destination: listing.originalURL)
                    if listing.credits(listing.galleryImages[index]) { ModPhotoCredit(listing: listing) }
                }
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
    var listedRequirements: [String: String]?

    var body: some View {
        let records = manager.recommendations.evidence.history(id, target: manager.inventory?.target)
        VStack(alignment: .leading, spacing: 6) {
            if let target { Text(copy("ui.mod.target") + " · " + target) }
            if let item {
                let result = item.filesOK.map { copy($0 ? "ui.mod.verified" : "ui.mod.fileAbnormal") } ?? copy("ui.mod.unchecked")
                Text(copy("ui.mod.fileStatus") + " · " + result)
            }
            if let inventory = manager.inventory {
                Text(verbatim: "Build \(inventory.build)  ·  FX \(inventory.fxVersion ?? copy("ui.366"))")
            }
            if let deps = item?.requires, !deps.isEmpty, deps != listedRequirements {
                let versions = deps.keys.sorted().map { (manager.catalog?[$0]?.name ?? $0) + " " + (deps[$0] ?? "") }
                    .joined(separator: "  ·  ")
                Text(listedRequirements == nil ? versions : copy("ui.mod.installed") + " · " + versions)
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
                            .disabled(!available || inventory.pending || !missing.isEmpty || manager.hasImport)
                        Menu {
                            Button(copy("ui.mod.exportProfile")) { manager.exportShare(profile) }
                                .disabled(manager.working || !missing.isEmpty)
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
                        Button(copy("ui.mod.download")) { if offer.entry.hostHUD { manager.cacheHost() } else { manager.cacheOnly(offer) } }
                            .disabled(!manager.canCheckManually || manager.working)
                    } else if update.canStage {
                        Button(copy("ui.mod.update")) { manager.stageUpdates([update.id]) }
                            .disabled(!available || manager.hasImport)
                    } else {
                        TacticalLink(title: copy("ui.mod.source"), destination: offer.advisory?.originalURL ?? offer.entry.source)
                    }
                }
                Button(copy(update.ignored ? "ui.mod.unignore" : "ui.mod.ignore") + " · " + version) {
                    manager.change(.ignore(update.id, update.ignored ? nil : version))
                }
            }
            if !update.ignored, let changes = offer.releaseNotes {
                DisclosureGroup(copy("ui.mod.changes")) {
                    Text(changes.value(copy.language)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.font(TacticalTypography.caption)
    }
}

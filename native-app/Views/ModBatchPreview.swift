import SwiftUI

/// Keep the current page and its toolbar in place during selection and retry.
struct ModBatchPreview: View {
    let manager: ModManager
    let copy: ModCopy
    let batch: ModBatch
    let available: Bool

    var body: some View {
        if let catalog = manager.catalog {
            let plan = batch.assess(manager.inventory, catalog: catalog)
            let selected = batch.selected
            TacticalPanel(number: "", title: copy("ui.mod.preview"), symbol: "shippingbox") {
                TacticalActionRow {
                    Text(copy("ui.mod.selected") + " · \(selected.count) / \(batch.rows.count)")
                        .font(TacticalTypography.module).monospacedDigit()
                    Button(copy("ui.mod.selectAll")) { manager.selectBatchRow(enabled: true) }
                        .disabled(!batch.rows.contains { $0.canSelect && !$0.selected && !$0.needsReview })
                        .accessibilityIdentifier("mods.selectAll")
                    Button(copy("ui.mod.selectNone")) { manager.selectBatchRow(enabled: false) }
                        .disabled(selected.isEmpty).accessibilityIdentifier("mods.selectNone")
                    if plan.requiredBytes > 0 {
                        Text(copy.size(plan.requiredBytes)).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(TacticalButtonStyle())
                .disabled(manager.working)
                ForEach(batch.rows) { row in
                    TacticalDivider()
                    ModBatchEntry(manager: manager, copy: copy, row: row, assessment: plan, available: available)
                }
                requirements(plan)
                actions(plan, selected: selected)
            }
            .font(TacticalTypography.body)
            .accessibilityIdentifier("mods.batch")
        }
    }

    @ViewBuilder private func requirements(_ plan: ModBatch.Assessment) -> some View {
        if !plan.resuming.isEmpty {
            Label(copy("ui.mod.enable") + " · " + plan.resuming.joined(separator: " + "), systemImage: "power")
                .font(TacticalTypography.body)
        }
        if !plan.dependencies.isEmpty {
            TacticalDivider()
            Text(copy("ui.mod.adding")).font(TacticalTypography.module)
            ForEach(plan.dependencies) { entry in
                Label([entry.name, entry.version, copy.size(entry.displaySize ?? -1),
                       copy(entry.bundled ? "ui.mod.bundled" : "ui.mod.download")].joined(separator: " · "),
                      systemImage: entry.bundled ? "shippingbox" : "arrow.down.circle")
            }
            if plan.dependencies.contains(where: { !$0.bundled }) {
                Text(copy("ui.mod.downloadNote")).fixedSize(horizontal: false, vertical: true)
                if let url = manager.catalog?["mdl3"]?.source { TacticalLink(title: copy("ui.mod.source"), destination: url) }
            }
        }
        if let inventory = manager.inventory {
            let required = plan.requiredBytes * 3 + (8 << 20)
            if plan.requiredBytes > 0 {
                Text(verbatim: "Helldivers 2/data  ·  \(copy("ui.mod.space")) \(copy.size(required))")
                    .font(TacticalTypography.caption).foregroundStyle(.secondary)
                if manager.live && inventory.free < required {
                    Label(copy("ui.mod.errSpace"), systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
        }
    }

    private func actions(_ plan: ModBatch.Assessment, selected: [ModBatch.Row]) -> some View {
        let replace = !plan.replacing.isDisjoint(with: selected.map(\.id))
        let retry = selected.contains { $0.failure != nil }
        let key = replace ? "ui.mod.replace" : retry ? "ui.graphics.session.retry" : "ui.mod.install"
        return TacticalActionRow {
            TacticalButton(title: copy(key) + " · \(plan.queue.count)",
                           symbol: retry ? "arrow.clockwise" : "square.and.arrow.down", primary: true) {
                manager.installBatch()
            }
            .disabled(!available || selected.isEmpty || manager.inventory?.pending == true || plan.queue.isEmpty)
            .help(copy(!manager.live ? "ui.mod.offline" : key))
            .accessibilityIdentifier("mods.apply")
            TacticalButton(title: copy("ui.mod.add"), symbol: "plus") { manager.pick() }
                .disabled(manager.working || batch.full)
                .keyboardShortcut("o", modifiers: .command)
            TacticalButton(title: copy("ui.069"), symbol: "xmark") { manager.clearImport() }
                .disabled(manager.working).accessibilityIdentifier("mods.clear")
        }
    }
}

private struct ModBatchEntry: View {
    let manager: ModManager
    let copy: ModCopy
    let row: ModBatch.Row
    let assessment: ModBatch.Assessment
    let available: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if row.installed {
                    Image(systemName: "checkmark.circle").foregroundStyle(.green)
                } else if row.invalid == nil {
                    Toggle(row.source, isOn: Binding(get: { row.selected },
                        set: { manager.selectBatchRow(row.id, enabled: $0) }))
                        .toggleStyle(.checkbox).labelsHidden()
                        .disabled(!row.canSelect || manager.working)
                        .accessibilityIdentifier("mods.select.\(row.id)")
                }
                Text(verbatim: row.choice?.package.name ?? row.source)
                    .font(TacticalTypography.module).lineLimit(2).help(row.source)
                Spacer(minLength: 0)
                if let choice = row.choice {
                    Text(copy.size(choice.payload.size)).foregroundStyle(.secondary).monospacedDigit().fixedSize()
                }
            }
            if row.choices.count > 1 {
                Picker(copy("ui.mod.variant"), selection: Binding(get: { row.index },
                    set: { manager.chooseVariant(row.id, index: $0) })) {
                    Text(copy("ui.mod.variant")).tag(nil as Int?)
                    ForEach(row.choices.indices, id: \.self) { index in
                        let option = row.choices[index]
                        Text(verbatim: option.name + " · " + copy.size(option.payload.size)).tag(Optional(index))
                    }
                }
                .tacticalMenuPicker()
                .disabled(manager.working || row.installed)
                .accessibilityIdentifier("mods.variant")
            }
            if let choice = row.choice {
                metadata(choice)
                if !row.installed { notices(choice) }
            } else if let invalid = row.invalid {
                warning(copy.message(invalid))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func metadata(_ choice: ModBatch.Choice) -> some View {
        let package = choice.package
        let compatibility = manager.compatibility(of: package)
        let labels = [package.author, package.version, copy.category(package.category),
                      copy("ui.mod.files") + " · \(package.files.count)", copy.compatibility(compatibility)]
        Text(labels.filter { !$0.isEmpty }.joined(separator: "   ·   "))
            .font(TacticalTypography.caption)
            .foregroundStyle(compatibility == .incompatible ? Color.orange : Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
        let requirements = package.requires ?? manager.catalog?[package.id]?.requires ?? [:]
        if !requirements.isEmpty {
            Text(copy.requirements(requirements, catalog: manager.catalog)).font(TacticalTypography.caption)
        }
        if choice.match != nil, let offer = manager.offer(for: package.id) {
            TacticalActionRow {
                Label(offer.platform.brand + " · " + copy("ui.mod.linked"), systemImage: "link")
                if !offer.latest.isEmpty { Text(copy("ui.mod.latestVersion") + " · " + offer.latest) }
                TacticalLink(title: copy("ui.mod.source"), destination: offer.entry.source)
            }.font(TacticalTypography.caption)
            if !copy.summary(offer).isEmpty { Text(copy.summary(offer)).font(TacticalTypography.caption) }
        } else if !choice.candidates.isEmpty {
            Menu(copy("ui.mod.candidates")) {
                ForEach(manager.recommendations.offers.filter { choice.candidates.contains($0.id) }) { offer in
                    Button([offer.entry.name, offer.entry.author, offer.platform.brand].joined(separator: " · ")) {
                        manager.confirmMatch(row.id, offer: offer)
                    }
                }
            }.fixedSize().disabled(manager.working || row.installed)
        }
        if package.id.hasPrefix("asset-") && !row.installed {
            ModTargetDetails(manager: manager, copy: copy, scope: manager.scopeForPackage(package, in: choice.payload),
                             preview: true, available: available, rowID: row.id)
        }
        DisclosureGroup(row.source) {
            if let offer = manager.offer(for: package.id), let listing = offer.listing, !listing.images.isEmpty {
                ModPhotoStrip(listing: listing, manager: manager, copy: copy)
            }
            if let info = manager.entry(for: package.id), !info.usage.isEmpty {
                Text(copy(info.usage)).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(package.files, id: \.key) { file in
                Text(verbatim: file.key + "  ·  " + copy.size(file.bytes))
                    .textSelection(.enabled).font(.caption.monospaced())
            }
        }
        .font(TacticalTypography.caption)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder private func notices(_ choice: ModBatch.Choice) -> some View {
        if row.needsReview {
            warning(copy("ui.mod.checkGroup"))
        }
        if let same = assessment.duplicates[row.id] {
            Label(copy("ui.mod.sameFiles") + " · " + same, systemImage: "equal.circle")
                .font(TacticalTypography.caption).foregroundStyle(.secondary)
        } else if let issue = row.failure ?? assessment.conflicts[row.id] {
            warning(copy.message(issue))
            if issue.code == .overlap, let approval = row.approvalToken, !approval.isEmpty,
               approval == manager.inventory?.token, row.selected {
                TacticalButton(title: copy("ui.mod.overlap"), symbol: "square.2.layers.3d") {
                    manager.installBatch(approving: row.id)
                }.disabled(!available)
            }
        } else if assessment.replacing.contains(row.id), let old = manager.inventory?[choice.package.id] {
            warning(copy("ui.mod.replace") + " · " + old.name + " " + old.version)
        }
        if assessment.unindexed.contains(row.id) {
            Text(copy("ui.mod.finalCheck")).font(TacticalTypography.caption).foregroundStyle(.secondary)
        }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(TacticalTypography.caption).foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }
}

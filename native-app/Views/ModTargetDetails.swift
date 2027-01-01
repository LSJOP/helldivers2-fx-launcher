import SwiftUI

extension ModManager {
    func scopeForItem(_ item: ModInventory.Item) -> ModScope {
        let saved = savedListings[item.id]
        let current = offer(for: item.id)?.listing
        let record = current?.version == item.version ? current : (saved?.version == item.version ? saved : nil)
        return ModScope(id: item.id, name: item.name, actual: item.resourceKeys.map(Set.init),
                        listing: record, offers: recommendations.offers)
    }

    func scopeForPackage(_ package: ModPackage, in payload: ModImport) -> ModScope {
        let listing = offer(for: package.id)?.listing
        return ModScope(id: package.id, name: package.name, actual: payload.resources[package.id],
                        listing: listing?.version == package.version ? listing : nil, offers: recommendations.offers)
    }

    func relationships(_ scope: ModScope, preview: Bool) -> [ModScope.Relationship] {
        var rows = [ModScope.Relationship]()
        for item in inventory?.items ?? [] where item.id != scope.id &&
            (item.id.hasPrefix("asset-") || item.origin == "unknown" || item.resourceKeys?.isEmpty == false) {
            if let result = scope.overlaps(scopeForItem(item), installed: true, enabled: item.enabled) {
                rows.append(result)
            }
        }
        if preview {
            for row in localImport?.selected ?? [] {
                if let payload = row.choice?.payload { append(payload, comparing: scope, to: &rows) }
            }
            if let staged { append(staged, comparing: scope, to: &rows) }
        }
        return rows
    }

    private func append(_ payload: ModImport, comparing scope: ModScope, to rows: inout [ModScope.Relationship]) {
        for package in payload.packages where package.id != scope.id && package.id.hasPrefix("asset-") {
            if let result = scope.overlaps(scopeForPackage(package, in: payload), installed: false) {
                rows.append(result)
            }
        }
    }
}

/// Shared by the card, installed list and both forms of inline preview.
struct ModTargetDetails: View {
    let manager: ModManager
    let copy: ModCopy
    let scope: ModScope
    var preview = false
    var available = false
    var rowID: UUID?
    @State private var expanded = false

    private func typeName(_ kind: ModReplacement.Kind) -> String {
        switch kind {
        case .armor: copy("ui.mod.armor")
        case .helmet: copy("ui.mod.helmet")
        case .cape: copy("ui.mod.cape")
        case .weapon: copy("ui.mod.weapon")
        case .backpack: copy("ui.mod.backpack")
        case .vehicle: copy("ui.mod.vehicle")
        case .character: copy("ui.mod.character")
        case .audio: copy("ui.mod.audio")
        case .other: copy("ui.mod.other")
        }
    }

    private var label: String {
        let targets = scope.targets.map { typeName($0.kind) + " · " + $0.title(copy.language) }
        let suffix = scope.keys.isEmpty ? "" : "   ·   " + copy("ui.mod.resources") + " \(scope.keys.count)"
        return copy("ui.mod.targetItem") + " · " +
            (targets.isEmpty ? copy("ui.366") : targets.joined(separator: " / ")) + suffix
    }

    var body: some View {
        let rows = manager.relationships(scope, preview: preview)
        let risks = rows.filter { $0.level == .exact || $0.level == .possible }
        let unknown = rows.filter { $0.level == .unknown }
        VStack(alignment: .leading, spacing: 5) {
            if rows.isEmpty && scope.keys.isEmpty {
                Text(verbatim: label).foregroundStyle(.secondary)
            } else {
                DisclosureGroup(isExpanded: $expanded) {
                    if expanded {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, relation in
                            relationView(relation)
                        }
                        if !scope.keys.isEmpty {
                            DisclosureGroup(copy("ui.mod.resources") + " · \(scope.keys.count)") {
                                Text(verbatim: scope.keys.sorted().prefix(32).joined(separator: "\n") +
                                     (scope.keys.count > 32 ? "\n…" : ""))
                                    .font(TacticalTypography.log).textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                } label: {
                    Text(verbatim: label).fixedSize(horizontal: false, vertical: true)
                }
                if !risks.isEmpty {
                    let certain = risks.contains { $0.level == .exact }
                    Button { expanded.toggle() } label: {
                        Label(copy(certain ? "ui.mod.exactConflict" : "ui.mod.possibleConflict") +
                              " · " + risks.map(\.name).prefix(3).joined(separator: ", ") +
                              (risks.count > 3 ? " …" : ""), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    }.buttonStyle(.plain)
                } else if !unknown.isEmpty {
                    Text(copy("ui.mod.noIndex") + " · \(unknown.count)").foregroundStyle(.secondary)
                }
            }
            if preview && (!risks.isEmpty || !unknown.isEmpty) {
                Button(copy("ui.mod.skipItem")) { manager.skipImport(rowID, package: scope.id) }
                    .disabled(manager.working)
            }
        }.font(TacticalTypography.caption).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func relationView(_ relation: ModScope.Relationship) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            let label = copy(relation.installed ? "ui.mod.installed" : "ui.mod.preview")
            Text(verbatim: label + " · " + relation.name).fontWeight(.medium)
            switch relation.level {
            case .exact: Text(copy("ui.mod.overlapNote")).foregroundStyle(.orange)
            case .possible: Text(copy("ui.mod.targetWarning")).foregroundStyle(.orange)
            case .unknown: Text(copy("ui.mod.noIndex")).foregroundStyle(.secondary)
            case .inactive: Text(copy("ui.mod.disabled")).foregroundStyle(.secondary)
            }
            if !relation.equipment.isEmpty {
                Text(verbatim: relation.equipment.map { $0.title(copy.language) }.joined(separator: " / "))
            }
            if !relation.common.isEmpty {
                Text(verbatim: copy("ui.mod.resources") + " · \(relation.common.count)\n" +
                     relation.common.sorted().prefix(4).joined(separator: "\n") +
                     (relation.common.count > 4 ? "\n…" : ""))
                    .textSelection(.enabled).font(TacticalTypography.log)
            }
            if preview, relation.installed, relation.level == .exact || relation.level == .possible,
               let item = manager.inventory?[relation.id], item.managed, item.enabled,
               item.requiredBy.isEmpty, !item.changed, manager.catalog?[item.id]?.component != true {
                Button(copy("ui.mod.disable") + " · " + item.name) { manager.run(.disable, ids: [item.id]) }
                    .disabled(!available || manager.inventory?.pending == true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3)
    }
}

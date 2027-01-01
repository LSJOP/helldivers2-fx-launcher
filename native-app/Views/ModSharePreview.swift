import SwiftUI

struct ModSharePreview: View {
    let manager: ModManager
    let copy: ModCopy
    let plan: ModSharePlan
    let available: Bool

    private var title: String {
        if plan.missing.isEmpty { return copy("ui.mod.applyProfile") }
        if manager.staged == nil { return copy("ui.mod.reviewMissing") + " · \(plan.missing.count)" }
        return copy("ui.mod.install") + " · " + copy("ui.mod.applyProfile")
    }

    var body: some View {
        TacticalPanel(number: "", title: copy("ui.mod.preview") + " · " + copy("ui.mod.profiles"), symbol: "square.stack") {
            Text(copy("ui.mod.shareNote")).font(TacticalTypography.caption).foregroundStyle(.secondary)
            if !plan.disabling.isEmpty {
                Text(copy("ui.mod.disable") + " · " + plan.disabling.joined(separator: ", "))
                    .font(TacticalTypography.caption).foregroundStyle(.orange)
            }
            ForEach(Array(plan.share.items.enumerated()), id: \.element.id) { index, row in
                TacticalDivider()
                line(row, number: index + 1)
            }
            if let failure = manager.previewIssue { TacticalWarningBanner(text: copy.message(failure), isError: true) }
            TacticalActionRow {
                TacticalButton(title: title, symbol: "checkmark", primary: true) { manager.continueShare() }
                    .disabled(!available || manager.inventory?.pending == true || !plan.allowed || manager.previewIssue != nil)
                    .help(copy(manager.live ? "ui.mod.applyProfile" : "ui.mod.offline"))
                TacticalButton(title: copy("ui.037"), symbol: "xmark") { manager.clearImport() }
                    .disabled(manager.working)
            }
        }.font(TacticalTypography.body).accessibilityIdentifier("mods.shared.preview")
    }

    private func title(for id: String) -> String {
        manager.inventory?[id]?.name ?? manager.entry(for: id)?.name ?? (id.count > 24 ? String(id.prefix(20)) + "…" : id)
    }

    private func line(_ row: ModShare.Item, number: Int) -> some View {
        let offer = manager.offer(for: row.id)
        let issue = plan.problems[row.id]
        let missing = plan.missing.contains(row.id)
        return VStack(alignment: .leading, spacing: 5) {
            TacticalActionRow {
                Text(verbatim: "\(number). " + title(for: row.id)).font(TacticalTypography.module)
                Text(verbatim: row.version)
                Text(copy(row.enabled ? "ui.mod.enabled" : "ui.mod.disabled"))
                if missing {
                    Label(copy(manager.staged == nil ? "ui.mod.missingItem" : "ui.mod.verified"),
                          systemImage: manager.staged == nil ? "arrow.down.circle" : "checkmark.circle")
                }
                if let offer {
                    Text(copy.compatibility(manager.compatibility(of: offer)))
                    if let size = offer.size { Text(copy.size(size)) }
                    TacticalLink(title: copy("ui.mod.source"), destination: offer.entry.source)
                }
            }
            if !row.dependencies.isEmpty {
                Text(copy.requirements(row.dependencies, catalog: manager.catalog)).foregroundStyle(.secondary)
            }
            if let issue { Text(copy.message(issue)).foregroundStyle(.orange) }
            if let overlaps = plan.conflicts[row.id] {
                Text(copy("ui.mod.exactConflict") + " · " + overlaps.sorted().map(title(for:)).joined(separator: ", "))
                    .foregroundStyle(.orange)
            }
            if let payload = manager.staged, let package = payload.packages.first(where: { $0.id == row.id }),
               package.id.hasPrefix("asset-") {
                ModTargetDetails(manager: manager, copy: copy, scope: manager.scopeForPackage(package, in: payload))
            }
        }.font(TacticalTypography.caption).fixedSize(horizontal: false, vertical: true)
    }
}

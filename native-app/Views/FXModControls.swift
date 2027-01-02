import SwiftUI

struct FXOfficialBadge: View {
    let copy: ModCopy
    @Environment(\.interfaceTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Label(copy("ui.mod.official"), systemImage: "checkmark.seal.fill")
            .font(TacticalTypography.caption).foregroundStyle(TacticalColors(scheme: scheme, theme: theme).accent)
            .fixedSize().help(copy("ui.mod.officialHelp"))
            .accessibilityHint(copy("ui.mod.officialHelp"))
    }
}

struct FXHUDOptions: View {
    let manager: ModManager
    let copy: ModCopy
    private typealias Options = FXHUDCard.Options

    private func field<T>(_ key: WritableKeyPath<Options, T>) -> Binding<T> {
        Binding(get: { manager.card.options[keyPath: key] }, set: { value in
            var card = manager.card
            card.options[keyPath: key] = value
            manager.setCard(card)
        })
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, step: Double) -> some View {
        HStack {
            Text(title)
            Slider(value: value, in: range, step: step).labelsHidden().accessibilityLabel(title)
            Text(value.wrappedValue, format: .number.precision(.fractionLength(step == 1 ? 0 : 2)))
                .monospacedDigit().frame(minWidth: 38, alignment: .trailing)
        }
    }

    private func optional(_ key: WritableKeyPath<Options, Double?>, fallback: Double) -> Binding<Double> {
        let value = field(key)
        return Binding(get: { value.wrappedValue ?? fallback }, set: { value.wrappedValue = $0 })
    }

    var body: some View {
        let o = manager.card.options
        VStack(alignment: .leading, spacing: 8) {
            Picker(copy("ui.mod.hud"), selection: field(\.mode)) {
                Text(copy("ui.mod.minimal")).tag("minimal")
                Text(copy("ui.mod.standard")).tag("standard")
                Text(copy("ui.mod.detailed")).tag("detailed")
            }.pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("mods.hud.mode")
            TacticalActionRow {
                Picker(copy("ui.mod.region"), selection: field(\.zone)) {
                    Text(copy("ui.mod.ship")).tag("ship")
                    Text(copy("ui.mod.mission")).tag("mission")
                }.tacticalMenuPicker().fixedSize()
                Toggle(copy("ui.mod.hud"), isOn: field(\.visible))
                Toggle(copy("ui.mod.textOnly"), isOn: field(\.textOnly))
            }
            if !o.textOnly {
                slider(copy("ui.mod.opacity"), optional(\.opacity, fallback: o.mode == "detailed" ? 0.4 :
                    o.mode == "standard" ? 0.3 : 0.25), 0...1, step: 0.05)
            }
            slider(copy("ui.mod.fontSize"), field(\.font), 10...22, step: 1)
            slider(copy("ui.mod.hudScale"), field(\.scale), 0.65...1.65, step: 0.05)
            DisclosureGroup(copy("ui.mod.region")) {
                slider("X", optional(\.x, fallback: o.mode == "detailed" && o.zone == "mission" ? 0.32 : 0.5), 0...1, step: 0.01)
                slider("Y", optional(\.y, fallback: o.mode == "detailed" ? 0.124 : 0.006), 0...1, step: 0.001)
                Text(copy("ui.mod.safePosition")).foregroundStyle(.secondary)
            }
            if o.mode == "standard" {
                TacticalActionRow {
                    Toggle(isOn: field(\.cpu)) { Text(verbatim: "CPU") }
                    Toggle(isOn: field(\.gpu)) { Text(verbatim: "GPU") }
                    Toggle(copy("ui.mod.ram"), isOn: field(\.memory))
                }
            } else if o.mode == "detailed" {
                TacticalActionRow {
                    Toggle(isOn: field(\.graphics)) { Text(verbatim: "DXMT") }
                    Toggle(copy("ui.mod.resolution"), isOn: field(\.resolution))
                    Toggle(copy("ui.mod.dataSource"), isOn: field(\.source))
                }
            }
            Text(copy("ui.mod.hudKeys")).foregroundStyle(.secondary)
            Button(copy("ui.theme.effects.reset")) { manager.setCard(.init()) }
        }.font(TacticalTypography.caption).toggleStyle(.switch).controlSize(.small)
    }
}

struct FXHUDInstalled: View {
    @Bindable var manager: ModManager
    let item: ModInventory.Item
    let copy: ModCopy
    let available: Bool
    @State private var details = false
    @State private var removing = false
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            TacticalActionRow {
                Text(item.name).font(TacticalTypography.module)
                FXOfficialBadge(copy: copy)
                Text(item.version).font(TacticalTypography.caption).monospacedDigit()
            }
            TacticalActionRow {
                Toggle(copy("ui.mod.enable"), isOn: Binding(get: { item.enabled }, set: {
                    manager.changeHost(.enabled($0))
                })).tacticalSwitch(size: .small).disabled(!available || (item.stale && !item.enabled))
                Text(copy.status(item)).font(TacticalTypography.caption)
                Text(copy.compatibility(item.stale ? .unknown : .targeted)).font(TacticalTypography.caption)
            }
            if let update = manager.updates.first(where: { $0.id == item.id }) {
                ModUpdateRow(manager: manager, update: update, copy: copy, available: available)
            }
            DisclosureGroup(copy("ui.mod.details"), isExpanded: $details) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(copy("ui.mod.officialHelp")).foregroundStyle(.secondary)
                    FXHUDOptions(manager: manager, copy: copy)
                    if let offer = manager.offer(for: item.id) {
                        TacticalLink(title: copy("ui.mod.source"), destination: offer.entry.source)
                    }
                }.font(TacticalTypography.caption)
            }.accessibilityIdentifier("mods.hud.options")
            TacticalActionRow {
                if item.rollback {
                    Menu(copy("ui.mod.rollback")) {
                        ForEach(manager.hostState.versions.dropFirst().map { $0 }, id: \.self) { version in
                            Button(version) { manager.changeHost(.rollback(version)) }
                        }
                    }
                }
                if removing {
                    Button(copy("ui.mod.remove"), role: .destructive) { manager.changeHost(.remove) }
                    Button(copy("ui.mod.keep")) { removing = false }
                } else {
                    Button(copy("ui.mod.remove")) { removing = true }
                }
            }.disabled(!available)
        }
        .padding(TacticalSpacing.panel)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { TacticalPanelMaterial(cornerRadius: TacticalSpacing.corner) }
    }
}

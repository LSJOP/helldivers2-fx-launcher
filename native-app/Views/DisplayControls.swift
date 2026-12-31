import SwiftUI

struct DisplayControls: View {
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    let colors: TacticalColors
    @State private var capabilities = DisplayCapabilities()
    private func t(_ key: String) -> String { state.t(key) }
    private var settings: DisplaySettings { state.displaySettings }
    private var row: DisplaySettings.Entry { settings.entry(state.displayScope) }
    private var value: DisplayChange { row.selected(settings.profile?.enabled) }
    private var choices: [GameSize] { capabilities.choices(row.reading) }
    private var enabled: Bool { state.canEditDisplay && !row.restoring }
    private var usingFX: Bool { state.selectedFXRunning == true }
    private var dx11: Bool { state.graphicsChoice == .dx11 }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(t("ui.display.plan")).fontWeight(.semibold)
                Spacer()
                if value.plan == nil && (row.pending != nil || row.reading != nil) && dx11 {
                    Text(t("ui.display.custom")).foregroundStyle(colors.accent)
                }
                actions
            }
            .font(TacticalTypography.caption)
            HStack(spacing: 6) {
                ForEach(DisplayPlan.allCases, id: \.self) { plan in planButton(plan) }
            }
            .tourTarget(.performance).id(TourStep.performance)
            setting("ui.display.resolution") {
                Menu {
                    Section(t("ui.display.modes")) {
                        ForEach(choices, id: \.self) { size in
                            Button(size.label) { state.editDisplay(.init(width: size.width, height: size.height)) }
                                .disabled(value.spatial == true && ![DisplayPlan.smooth.size, DisplayPlan.balanced.size].contains(size))
                        }
                    }
                } label: {
                    Text(dx11 ? value.size?.label ?? t("ui.display.unknown") : "—").monospacedDigit()
                }
                .fixedSize().disabled(!enabled || choices.isEmpty)
                .accessibilityIdentifier("graphics.resolution")
            }
            .tourTarget(.performance)
            setting("ui.display.scale") {
                Menu {
                    Button(t("ui.display.native")) { state.editDisplay(.init(scale: .native)) }
                    Button(t("ui.display.ultraQuality")) { state.editDisplay(.init(scale: .ultraQuality)) }
                        .disabled(value.spatial == true)
                } label: { Text(dx11 ? scaleTitle : "—") }
                .fixedSize().disabled(!enabled || row.reading?.scale == .unknown)
                .accessibilityIdentifier("graphics.render-scale")
            }
            .tourTarget(.performance)
            setting("ui.display.spatial") {
                if dx11 && value.spatial == nil {
                    Text(t("ui.display.unknown")).foregroundStyle(colors.muted).font(TacticalTypography.caption)
                }
                Toggle(t("ui.display.spatial"), isOn: Binding(get: { dx11 && value.spatial == true }, set: {
                    state.editDisplay(.init(spatial: $0))
                }))
                .labelsHidden().toggleStyle(.switch).tint(colors.accent)
                .disabled(!enabled || (value.spatial != true && (!capabilities.canUpscale(value, modes: choices) ||
                          (row.reading != nil && row.reading?.spatial == nil))))
                .accessibilityIdentifier("graphics.spatial")
            }
            .tourTarget(.metalFX).id(TourStep.metalFX)
            setting("ui.fg.official") {
                if usingFX {
                    Button(t("ui.fg.focus")) { state.focusOfficialFX() }
                        .help(t("ui.fg.settings")).accessibilityIdentifier("dashboard.official-fx")
                }
                Toggle(t("ui.fg.official"), isOn: Binding(get: { state.metalFXRequested }, set: state.requestMetalFX))
                    .labelsHidden().toggleStyle(.switch).tint(colors.accent)
                    .disabled(!enabled || (!state.metalFXRequested && (!capabilities.interpolation || value.spatial == true ||
                        (row.reading != nil && row.reading?.spatial == nil))))
                    .accessibilityIdentifier("dashboard.metalfx-request")
            }
            .tourTarget(.metalFX)
            Divider().overlay(colors.line.opacity(0.45))
            HStack(spacing: 6) {
                Circle().fill(state.dashboardRenderer == nil ? colors.muted : colors.accent)
                    .frame(width: 6, height: 6).accessibilityHidden(true)
                Text(state.dashboardRenderer?.rawValue ?? (dx11 ? "DXMT" : "VKD3D")).fontWeight(.semibold)
                Spacer(minLength: 4)
                Text(status).foregroundStyle(row.failed || settings.error != nil ? colors.warning : colors.muted)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .accessibilityIdentifier("graphics.display-status")
            }.font(TacticalTypography.caption)
        }
        .font(TacticalTypography.body)
        .controlSize(.small)
        .disabled(tasks.busy)
        .onAppear { updateScreen() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            updateScreen()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeScreenNotification)) { note in
            guard let window = note.object as? NSWindow, window.isMainWindow else { return }
            updateScreen()
        }
    }

    private func updateScreen() {
        capabilities = .current(NSApp.mainWindow?.screen ?? NSScreen.main)
    }

    private var actions: some View {
        Menu {
            Button(t("ui.display.read") + " · " + t("ui.fx.environment.check")) { state.checkFXEnvironment() }
                .disabled(!dx11 || !state.canCheckFXEnvironment || row.pending != nil)
            if row.pending != nil {
                Button(t("ui.display.cancel")) { state.editDisplay(nil) }.disabled(!state.canEditDisplay)
            } else if row.canUndoGuest || row.undo != nil {
                Button(t("ui.display.restore")) { state.editDisplay(.init(restore: true)) }.disabled(!enabled)
            }
            Divider()
            Text(t("ui.display.monitor") + " · " + (capabilities.panel?.label ?? t("ui.display.unknown")))
            if let size = capabilities.output {
                Text(verbatim: outputDescription(size))
            }
        } label: { Image(systemName: "ellipsis.circle").font(.system(size: 14)) }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(t("ui.display.plan")).accessibilityIdentifier("graphics.display-actions")
    }

    private func outputDescription(_ size: GameSize) -> String {
        let scale = capabilities.scale.formatted() + "×"
        var fields = [size.label, scale]
        if let hz = capabilities.hz {
            let rate: String = hz.formatted(.number.precision(.fractionLength(0...2)))
            fields.append(rate + " Hz")
        }
        return fields.joined(separator: " · ")
    }

    private func planHelp(_ plan: DisplayPlan) -> String {
        let flag = plan == .quality ? t("ui.fg.off") : t("ui.fg.enabled")
        var fields = [plan.size.label, t("ui.display.native"), t("ui.fg.official") + " " + flag]
        if plan == .balanced { fields.insert(t("ui.display.recommended"), at: 0) }
        return fields.joined(separator: " · ")
    }

    private var scaleTitle: String {
        switch value.scale {
        case .native: t("ui.display.native")
        case .ultraQuality: t("ui.display.ultraQuality")
        default: t("ui.display.unknown")
        }
    }

    private var status: String {
        if !dx11 { return state.dashboardRenderer == .vkd3d ? t("ui.display.renderer") : t("ui.display.unsupported") }
        if let error = settings.error { return error.message(state.languageCode) }
        if settings.applying != nil { return t("ui.display.changing") }
        if row.failed { return t("ui.display.failed") }
        if let edit = row.pending {
            let restart = usingFX && edit.generation != nil && edit.generation != settings.profile?.enabled
            return t(restart ? "ui.display.restart" : "ui.display.pending")
        }
        if state.dashboardRenderer != nil { return t("ui.display.renderer") }
        if row.saved { return t("ui.display.saved") }
        return t(row.reading == nil ? "ui.display.unknown" : "ui.graphics.session.idle")
    }

    private func setting<Control: View>(_ key: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 6) {
            Text(t(key)).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            control()
        }
        .frame(minHeight: 22)
    }

    private func planButton(_ plan: DisplayPlan) -> some View {
        let selected = value.plan == plan && dx11
        let allowed = enabled && choices.contains(plan.size) &&
            (capabilities.interpolation || plan == .quality) && (row.reading == nil || row.reading?.spatial != nil)
        let title = switch plan {
        case .smooth: t("ui.display.smooth")
        case .balanced: t("ui.display.balanced")
        case .quality: t("ui.display.quality")
        }
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return Button { state.editDisplay(plan.change) } label: {
            HStack(spacing: 3) {
                if plan == .balanced { Image(systemName: "star.fill").font(.system(size: 9)).accessibilityHidden(true) }
                Text(title).lineLimit(1).minimumScaleFactor(0.75)
            }
                .font(TacticalTypography.body.weight(.semibold))
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 28)
                .foregroundStyle(selected ? colors.ink : allowed ? colors.text : colors.muted)
                .background(selected ? colors.yellow : colors.secondary, in: shape)
                .overlay { shape.strokeBorder(selected ? colors.accent : colors.line) }
                .contentShape(shape)
        }
        .buttonStyle(.plain).disabled(!allowed)
        .help(planHelp(plan))
        .accessibilityIdentifier("graphics.plan." + plan.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

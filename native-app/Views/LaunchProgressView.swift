import SwiftUI

struct LaunchProgressView: View {
    @ObservedObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let workflow = state.environmentWorkflow
        let session = state.launchSession
        let failure = workflow.failure ?? state.operationError
        VStack(alignment: .leading, spacing: 6) {
            if workflow.launchesGame && workflow.active {
                let phase = if let graphics = state.graphicsProgressKey { state.t(graphics) }
                    else if session.running { session.current.title(state.languageCode) }
                    else { state.t(workflow.phase.titleKey) }
                if workflow.showsProgress {
                    ProgressView(value: workflow.fraction) {
                        Text(phase).font(TacticalTypography.caption)
                    } currentValueLabel: {
                        Text(workflow.fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                    }
                    .accessibilityIdentifier("dashboard.launch.progress")
                    .transition(.opacity)
                } else {
                    Text(phase).font(TacticalTypography.caption)
                }
            }
            if let failure {
                TacticalWarningBanner(text: failure.message(state.languageCode), isError: true)
                    .accessibilityIdentifier("dashboard.launch.error")
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: workflow.active)
    }
}

func memoryValue(_ value: Int?, locale: Locale, includeUnit: Bool = true) -> String {
    guard let value else { return "—" }
    return (Double(value) / 100).formatted(.number.precision(.fractionLength(2)).locale(locale)) +
        (includeUnit ? " GB" : "")
}

extension HostMemoryLevel {
    var pressureKey: String {
        switch self {
        case .unknown: "ui.memory.pressure.unknown"
        case .normal: "ui.memory.pressure.normal"
        case .warning: "ui.memory.pressure.warning"
        case .critical: "ui.memory.pressure.critical"
        }
    }

    func color(_ colors: TacticalColors) -> Color {
        switch self {
        case .unknown: colors.unknown
        case .normal: colors.success
        case .warning: colors.warning
        case .critical: colors.error
        }
    }
}

struct DashboardMetricLight: View {
    let level: HostMemoryLevel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle().fill(level.color(TacticalColors(scheme: scheme)))
            .frame(width: 8, height: 8)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: level)
            .accessibilityHidden(true)
    }
}

struct MemoryProgress: View {
    let fraction: Double?
    let level: HostMemoryLevel
    let thickness: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let colors = TacticalColors(scheme: scheme)
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(colors.line)
                Capsule().fill(level.color(colors))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: level)
                    .frame(width: geometry.size.width * (fraction ?? 0))
            }
        }
        .frame(height: thickness)
        .accessibilityHidden(true)
    }
}

struct DashboardMemoryCard: View {
    @ObservedObject var monitor: HostMemoryMonitor
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    @Environment(\.colorScheme) private var scheme

    private var colors: TacticalColors { TacticalColors(scheme: scheme) }

    var body: some View {
        let data = monitor.display
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(state.t("ui.memory.title"), systemImage: "memorychip")
                    .font(TacticalTypography.module)
                Spacer()
                indicator(data.pressure, key: data.pressure.pressureKey)
                    .accessibilityLabel(state.t("ui.memory.pressure") + ", " + state.t(data.pressure.pressureKey))
            }
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                metric("ui.memory.physical", data.physical, data.physical == nil ? .unknown : .normal)
                metric("ui.memory.used", data.used, data.pressure)
                metric("ui.memory.compressed", data.compressed, data.compressionBurden, help: "ui.memory.compressionHelp")
                metric("ui.memory.swap", data.swap, data.swapBurden, help: "ui.memory.swapHelp")
            }
            MemoryProgress(fraction: data.fraction, level: data.pressure, thickness: 8)
            HStack(spacing: 8) {
                Text(state.t("ui.memory.activity")).foregroundStyle(colors.muted)
                indicator(data.activity, key: activityKey(data.activity))
            }
            .font(TacticalTypography.caption)
            Spacer(minLength: 4)
            TacticalDivider()
            HStack {
                Toggle(state.t("ui.memory.auto"), isOn: Binding(get: { state.autoReclaimMemory }, set: state.setAutoReclaimMemory))
                    .toggleStyle(.switch).controlSize(.small)
                Spacer(minLength: 10)
                reclaimButton
            }
            if let key = state.memoryReclaimRunning ? "ui.memory.reclaiming" : state.memoryReclaimResult {
                Text(state.t(key)).foregroundStyle(colors.muted).font(TacticalTypography.caption)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("dashboard.memory")
    }

    private func metric(_ key: String, _ value: Int?, _ level: HostMemoryLevel, help: String? = nil) -> some View {
        let label = state.t(key)
        let status = state.t(level.pressureKey)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(label).font(TacticalTypography.caption).foregroundStyle(colors.muted)
                    .lineLimit(1).minimumScaleFactor(0.65)
                DashboardMetricLight(level: level)
            }
            Text(memoryValue(value, locale: Locale(identifier: state.languageCode)))
                .font(TacticalTypography.module).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityHint(status)
        .help([label, status, help.map(state.t)].compactMap { $0 }.joined(separator: " · "))
    }

    private func activityKey(_ level: HostMemoryLevel) -> String {
        switch level {
        case .unknown: "ui.memory.activity.unknown"
        case .normal: "ui.memory.activity.normal"
        case .warning: "ui.memory.activity.warning"
        case .critical: "ui.memory.activity.critical"
        }
    }

    private func indicator(_ level: HostMemoryLevel, key: String) -> some View {
        HStack(spacing: 5) {
            DashboardMetricLight(level: level)
            Text(state.t(key)).font(TacticalTypography.caption)
        }
    }

    private var reclaimButton: some View {
        TacticalButton(title: state.t("ui.memory.reclaim"), symbol: "arrow.clockwise", loading: state.memoryReclaimRunning) {
            state.reclaimMemory()
        }
        .disabled(!state.canReclaimMemory)
        .accessibilityIdentifier("dashboard.memory.reclaim")
    }
}

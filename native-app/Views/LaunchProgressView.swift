import SwiftUI

struct LaunchProgressView: View {
    @ObservedObject var state: AppState
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let colors = TacticalColors(scheme: scheme, theme: interfaceTheme)
        let workflow = state.environmentWorkflow
        let session = state.launchSession
        let phase = if let graphics = state.graphicsProgress.titleKey { state.t(graphics) }
                    else if session.running { session.current.title(state.languageCode) }
                    else { state.t(workflow.phase.titleKey) }
        let shape = RoundedRectangle(cornerRadius: TacticalControlMetrics.buttonRadius)
        ZStack {
            shape.fill(colors.selected)
            if workflow.showsProgress {
                GeometryReader { geometry in
                    Rectangle().fill(colors.yellow.opacity(0.27))
                        .frame(width: geometry.size.width * workflow.fraction)
                }
                .clipShape(shape)
                .accessibilityHidden(true)
            }
            HStack(spacing: 8) {
                if !workflow.showsProgress { ProgressView().controlSize(.small).accessibilityHidden(true) }
                Text(phase).lineLimit(1).truncationMode(.tail)
                if workflow.showsProgress {
                    Spacer(minLength: 4)
                    Text(workflow.fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }
            }
            .font(TacticalTypography.body.weight(.semibold))
            .foregroundStyle(colors.text)
            .padding(.horizontal, 12)
        }
        .overlay { shape.strokeBorder(colors.accent, lineWidth: TacticalControlMetrics.border) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(phase))
        .accessibilityValue(Text(workflow.showsProgress ? workflow.fraction.formatted(.percent.precision(.fractionLength(0))) : ""))
        .accessibilityIdentifier("dashboard.launch.progress")
    }
}

func memoryValue(_ value: Int?, locale: Locale, includeUnit: Bool = true) -> String {
    guard let value else { return "—" }
    return (Double(value) / 100).formatted(.number.precision(.fractionLength(2)).locale(locale)) +
        (includeUnit ? " GB" : "")
}

extension HostMemoryLevel {
    var dashboardPressureKey: String { self == .unknown ? "ui.368" : pressureKey }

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
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle().fill(level.color(TacticalColors(scheme: scheme, theme: interfaceTheme)))
            .frame(width: 8, height: 8)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: level)
            .accessibilityHidden(true)
    }
}

struct MemoryProgress: View {
    let fraction: Double?
    let thickness: CGFloat
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let colors = TacticalColors(scheme: scheme, theme: interfaceTheme)
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(colors.line)
                Capsule().fill(colors.accent)
                    .frame(width: geometry.size.width * (fraction ?? 0))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: fraction)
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
    var fillsHeight = false
    var active = true
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme

    private var colors: TacticalColors { TacticalColors(scheme: scheme, theme: interfaceTheme) }

    var body: some View {
        let data = monitor.display
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                DashboardCardTitle(title: state.t("ui.memory.title"), symbol: "memorychip")
                Spacer(minLength: 4)
                TacticalButton(title: state.t("ui.memory.reclaim"), symbol: "arrow.clockwise",
                               loading: state.memoryReclaimRunning) { state.reclaimMemory() }
                    .disabled(!state.canReclaimMemory || tasks.busy)
                    .accessibilityIdentifier("dashboard.memory.reclaim")
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 14) {
                    reading(data).frame(minWidth: 112)
                    Divider().opacity(0.45)
                    metrics(data).fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 8) {
                    reading(data)
                    metrics(data)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Text(state.t("ui.dashboard.memoryTrend")).font(TacticalTypography.caption.weight(.semibold))
            trend
            DashboardDivider()
            Toggle(isOn: Binding(get: { state.autoReclaimMemory }, set: state.setAutoReclaimMemory)) {
                HStack {
                    Text(state.t("ui.memory.auto"))
                    Spacer(minLength: 6)
                }
            }
            .tacticalSwitch(size: .small)
            if let key = state.memoryReclaimRunning ? "ui.memory.reclaiming" : state.memoryReclaimResult {
                Text(state.t(key)).foregroundStyle(colors.muted).font(TacticalTypography.caption)
            }
        }
        .modifier(DashboardSurface(fillsHeight: fillsHeight))
        .accessibilityIdentifier("dashboard.memory")
    }

    private func reading(_ data: HostMemoryMonitor.Display) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(state.t("ui.memory.used")).font(TacticalTypography.caption).foregroundStyle(colors.muted)
            DashboardMemoryReading(display: data, language: state.languageCode, prominent: true)
        }
    }

    private func metrics(_ data: HostMemoryMonitor.Display) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(state.t("ui.memory.pressure")).foregroundStyle(colors.muted)
                Spacer(minLength: 0)
                DashboardStatusPill(title: state.t(data.pressure.dashboardPressureKey), level: data.pressure)
            }
            DashboardDivider()
            metric("ui.memory.swap", data.swap, help: "ui.memory.swapHelp")
            DashboardDivider()
            metric("ui.memory.compressed", data.compressed, help: "ui.memory.compressionHelp")
        }
        .font(TacticalTypography.caption).frame(minWidth: 116)
        .help(state.t("ui.memory.activity") + " · " + state.t(activityKey(data.activity)))
    }

    private func metric(_ key: String, _ value: Int?, help: String) -> some View {
        HStack(spacing: 8) {
            Text(state.t(key)).foregroundStyle(colors.muted)
            Spacer(minLength: 0)
            Text(value.map { memoryValue($0, locale: Locale(identifier: state.languageCode)) }
                 ?? state.t("ui.dashboard.notMeasured")).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .help(state.t(help))
    }

    private func activityKey(_ level: HostMemoryLevel) -> String {
        switch level {
        case .unknown: "ui.memory.activity.unknown"
        case .normal: "ui.memory.activity.normal"
        case .warning: "ui.memory.activity.warning"
        case .critical: "ui.memory.activity.critical"
        }
    }

    private var trend: some View {
        let history = active ? monitor.usageHistory : []
        let end = history.last?.at ?? Date()
        let start = end.addingTimeInterval(-300)
        let points = history.enumerated().compactMap { index, sample -> DashboardTrendPoint? in
            guard sample.at >= start else { return nil }
            return DashboardTrendPoint(at: sample.at, value: sample.used, series: sample.series, index: index)
        }
        return DashboardTrend(points: points, window: DateInterval(start: start, end: end),
                              upperBound: max(1, Double(monitor.display.physical ?? 0) / 100),
                              unit: "GB", title: state.t("ui.dashboard.memoryTrend"), language: state.languageCode)
            .accessibilityIdentifier("dashboard.memory.trend")
    }
}

struct DashboardMemoryReading: View {
    let display: HostMemoryMonitor.Display
    let language: String
    let prominent: Bool
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let locale = Locale(identifier: language)
        let fallback = NativeStrings.text("ui.dashboard.notMeasured", language: language)
        let usage = display.used.map { memoryValue($0, locale: locale, includeUnit: false) }
        let capacity = display.physical.map { memoryValue($0, locale: locale) }
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                DashboardValue(number: usage, unit: "GB", fallback: fallback, size: prominent ? 28 : 16)
                if let capacity {
                    Text("/ " + capacity).font(TacticalTypography.caption).monospacedDigit()
                        .foregroundStyle(TacticalColors(scheme: scheme, theme: interfaceTheme).muted)
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            HStack(spacing: 6) {
                MemoryProgress(fraction: display.fraction, thickness: prominent ? 6 : 4)
                if let fraction = display.fraction {
                    Text(fraction.formatted(.percent.precision(.fractionLength(0)).locale(locale)))
                        .font(TacticalTypography.caption).monospacedDigit()
                        .frame(minWidth: 30, alignment: .trailing)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

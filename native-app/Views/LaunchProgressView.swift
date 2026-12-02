import SwiftUI

struct LaunchProgressView: View {
    @ObservedObject var state: AppState

    var body: some View {
        let workflow = state.environmentWorkflow
        let session = state.launchSession
        let failure = workflow.failure ?? state.operationError
        VStack(alignment: .leading, spacing: 6) {
            if workflow.launchesGame && workflow.phase != .idle {
                let phase = if workflow.phase == .completed, state.gameExitedInCurrentLaunch { state.t("ui.launch.exited") }
                    else if workflow.phase == .completed { session.current.title(state.languageCode) }
                    else if workflow.active, let graphics = state.graphicsProgressKey { state.t(graphics) }
                    else if workflow.active, session.running { session.current.title(state.languageCode) }
                    else { state.t(workflow.phase.titleKey) }
                if workflow.showsProgress {
                    ProgressView(value: workflow.fraction) {
                        Text(phase).font(TacticalTypography.caption)
                    } currentValueLabel: {
                        Text(workflow.fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                    }
                    .accessibilityIdentifier("dashboard.launch.progress")
                } else {
                    Text(phase).font(TacticalTypography.caption)
                }
            }
            if let failure {
                TacticalWarningBanner(text: failure.message(state.languageCode), isError: true)
                    .accessibilityIdentifier("dashboard.launch.error")
            }
        }
    }
}

struct DashboardMemoryCard: View {
    @ObservedObject var monitor: HostMemoryMonitor
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var colors: TacticalColors { TacticalColors(scheme: scheme) }

    var body: some View {
        let data = monitor.display
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(state.t("ui.memory.title"), systemImage: "memorychip")
                    .font(TacticalTypography.module)
                Spacer()
                indicator(data.pressure, key: pressureKey(data.pressure))
                    .accessibilityLabel(state.t("ui.memory.pressure") + ", " + state.t(pressureKey(data.pressure)))
            }
            TacticalAdaptiveLayout(minimumWidth: 125, maximumColumns: 4, fillsPartialRows: true) {
                metric("ui.memory.physical", data.physical)
                metric("ui.memory.used", data.used)
                metric("ui.memory.compressed", data.compressed)
                metric("ui.memory.swap", data.swap)
            }
            if let fraction = data.fraction {
                ProgressView(value: fraction).tint(colors.accent)
                    .accessibilityLabel(state.t("ui.memory.used"))
            }
            HStack(spacing: 8) {
                Text(state.t("ui.memory.activity")).foregroundStyle(colors.muted)
                indicator(data.activity, key: activityKey(data.activity))
            }
            .font(TacticalTypography.caption)
            ViewThatFits(in: .horizontal) {
                HStack { reclaimToggle; Spacer(minLength: 12); reclaimButton }
                VStack(alignment: .leading, spacing: 8) { reclaimToggle; reclaimButton }
            }
            if let result = state.memoryReclaimResult {
                Text(state.t(result)).foregroundStyle(colors.muted).font(TacticalTypography.caption)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.panel, in: RoundedRectangle(cornerRadius: TacticalControlMetrics.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: TacticalControlMetrics.cardRadius)
            .strokeBorder(colors.line, lineWidth: TacticalControlMetrics.border))
        .accessibilityIdentifier("dashboard.memory")
    }

    private func metric(_ key: String, _ value: Int?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.t(key)).font(TacticalTypography.caption).foregroundStyle(colors.muted)
            Text(value.map { (Double($0) / 100).formatted(.number.precision(.fractionLength(2))) + " GB" } ?? "—")
                .font(TacticalTypography.module).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func pressureKey(_ level: HostMemoryLevel) -> String {
        switch level {
        case .unknown: "ui.memory.pressure.unknown"
        case .normal: "ui.memory.pressure.normal"
        case .warning: "ui.memory.pressure.warning"
        case .critical: "ui.memory.pressure.critical"
        }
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
        let color = switch level {
        case .unknown: colors.unknown
        case .normal: colors.success
        case .warning: colors.warning
        case .critical: colors.error
        }
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: level)
            Text(state.t(key)).font(TacticalTypography.caption)
        }
    }

    private var reclaimToggle: some View {
        Toggle(state.t("ui.memory.auto"), isOn: Binding(get: { state.autoReclaimMemory }, set: state.setAutoReclaimMemory))
            .toggleStyle(.switch).controlSize(.small)
    }

    private var reclaimButton: some View {
        TacticalButton(title: state.t("ui.memory.reclaim"), symbol: "arrow.clockwise", loading: state.memoryReclaimRunning) {
            state.reclaimMemory()
        }
        .disabled(state.memoryReclaimRunning || tasks.busy)
        .accessibilityIdentifier("dashboard.memory.reclaim")
    }
}

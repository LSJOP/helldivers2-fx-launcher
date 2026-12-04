import AppKit
import SwiftUI

func networkNumber(_ value: Double, language: String) -> String {
    value.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: language)))
}

extension HostNetworkSnapshot {
    var dashboardIPv4: HostNetworkStatus { ipv4.status }

    var dashboardLoss: Double? { metrics.loss }

    var dashboardQuality: (key: String, level: HostMemoryLevel) {
        if dashboardIPv4 == .failed || udp.status == .failed {
            return ("ui.dashboard.abnormal", .critical)
        }
        switch metrics.rating {
        case .excellent: return ("ui.network.excellent", .normal)
        case .good: return ("ui.network.good", .normal)
        case .fair: return ("ui.network.fair", .warning)
        case .poor where dashboardLoss != nil: return ("ui.network.poor", .critical)
        case .unknown, .poor:
            if dashboardIPv4 == .passed && udp.status == .passed { return ("ui.memory.pressure.normal", .normal) }
            if dashboardIPv4 == .checking || udp.status == .checking { return ("ui.hostNet.status.checking", .warning) }
            return ("ui.hostNet.status.unverified", .unknown)
        }
    }
}

struct DashboardNetworkLight: View {
    let title: String
    let status: HostNetworkStatus
    let language: String
    var showsStatus = false

    var body: some View {
        let result = NativeStrings.text(status.textKey, language: language)
        HStack(spacing: 4) {
            DashboardMetricLight(level: status.indicatorLevel)
            Text(verbatim: title)
            if showsStatus {
                Text(result).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .font(TacticalTypography.caption.weight(.medium))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(Text(verbatim: result))
        .help(title + " · " + result)
        .accessibilityIdentifier("dashboard.network." + title.lowercased())
    }
}

struct DashboardNetworkDetail: View {
    @ObservedObject var monitor: HostNetworkMonitor
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    var fillsHeight = false
    @AppStorage("DashboardNetworkChartMinutes") private var savedRange = 5
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = true

    private let ranges = [
        1: "ui.network.range1", 5: "ui.network.range5", 10: "ui.network.range10",
        15: "ui.network.range15", 30: "ui.network.range30", 60: "ui.network.range60"
    ]
    private var range: Int { ranges[savedRange] != nil ? savedRange : 5 }
    private var colors: TacticalColors { TacticalColors(scheme: scheme) }
    private var language: String { state.languageCode }
    private var locale: Locale { Locale(identifier: language) }

    var body: some View {
        let snapshot = monitor.snapshot
        let end = snapshot.probeAt ?? Date()
        let history = visible ? monitor.history.samples(endingAt: end, minutes: range) : []
        let points = history.compactMap { sample -> DashboardTrendPoint? in
            guard let latency = sample.udp.latency else { return nil }
            return DashboardTrendPoint(at: sample.at, value: latency, series: sample.boundary, index: sample.cycle)
        }
        let ceiling = max(50, ceil((points.map(\.value).max() ?? 0) / 50) * 50)
        let interval = DateInterval(start: end.addingTimeInterval(-Double(range * 60)), end: end)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                DashboardCardTitle(title: state.t("ui.network.title"), symbol: "network")
                Spacer(minLength: 4)
                Button {
                    state.refreshDashboardNetwork()
                } label: {
                    Label(state.t("ui.network.refresh"), systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                .accessibilityIdentifier("dashboard.network.refresh")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { latency(snapshot).fixedSize(); Spacer(minLength: 0); lights(snapshot).fixedSize() }
                VStack(alignment: .leading, spacing: 5) { latency(snapshot); lights(snapshot) }
            }
            HStack(spacing: 12) {
                metric("ui.dashboard.probeLoss", snapshot.dashboardLoss.map {
                    $0.formatted(.percent.precision(.fractionLength(1)).locale(locale))
                })
                metric("ui.network.jitter", snapshot.metrics.jitter.map { networkNumber($0, language: language) + " ms" })
            }
            region(snapshot)
            HStack {
                Text(state.t("ui.network.trend")).font(TacticalTypography.caption.weight(.semibold))
                Spacer(minLength: 0)
                Picker(state.t("ui.network.trend"), selection: Binding(get: { range }, set: { savedRange = $0 })) {
                    ForEach(ranges.keys.sorted(), id: \.self) { minutes in
                        if let key = ranges[minutes] { Text(state.t(key)).tag(minutes) }
                    }
                }
                .labelsHidden().pickerStyle(.menu).controlSize(.small)
                .accessibilityIdentifier("dashboard.network.range")
            }
            DashboardTrend(points: points, window: interval, upperBound: ceiling, unit: "ms",
                           title: state.t("ui.network.rttScope"), language: language, showsSeconds: range == 1,
                           flexibleHeight: fillsHeight)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: range)
                .accessibilityIdentifier("dashboard.network.latency-chart")
                .help(state.t("ui.network.rttScope"))
            DashboardDivider()
            ipv6
        }
        .modifier(DashboardSurface(fillsHeight: fillsHeight))
        .accessibilityIdentifier("dashboard.network-detail")
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { notification in
            guard let window = notification.object as? NSWindow,
                  window.isMainWindow || window.identifier?.rawValue == "main" else { return }
            visible = window.occlusionState.contains(.visible) && !window.isMiniaturized
        }
    }

    private func region(_ snapshot: HostNetworkSnapshot) -> some View {
        let active = monitor.nodes.first { $0.id == snapshot.probeNode }
        let selected = monitor.regions.first { $0.region == monitor.selectedRegion }
        let title = (active ?? selected).map { monitor.regionTitle($0, locale: locale) } ?? state.t("ui.dashboard.notMeasured")
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(state.t("ui.network.stun.node")).foregroundStyle(colors.muted)
                Spacer(minLength: 2)
                Menu {
                    Button(state.t("ui.network.stun.auto")) { monitor.selectRegion(nil) }
                    ForEach(monitor.regions, id: \.id) { node in
                        Button(monitor.regionTitle(node, locale: locale)) { monitor.selectRegion(node.region) }
                    }
                } label: {
                    Text(monitor.selectedRegion == nil ? state.t("ui.network.stun.auto") + " · " + title : title)
                }
                .controlSize(.small).fixedSize()
                .disabled(monitor.regions.isEmpty)
                .accessibilityIdentifier("dashboard.network.node")
            }
            metric("ui.network.stun.exit", snapshot.exitCountry.flatMap { locale.localizedString(forRegionCode: $0) })
        }
        .font(TacticalTypography.caption)
        .help(state.t("ui.network.stun.scope"))
    }

    private func latency(_ snapshot: HostNetworkSnapshot) -> some View {
        DashboardValue(number: snapshot.latency.map { networkNumber($0, language: language) },
                       unit: "ms", fallback: state.t("ui.dashboard.notMeasured"), size: 30)
            .accessibilityLabel(state.t("ui.network.latency"))
            .help(state.t("ui.network.rttScope"))
    }

    private func lights(_ snapshot: HostNetworkSnapshot) -> some View {
        HStack(spacing: 10) {
            DashboardNetworkLight(title: "IPv4", status: snapshot.dashboardIPv4, language: language, showsStatus: true)
            DashboardNetworkLight(title: "UDP", status: snapshot.udp.status, language: language, showsStatus: true)
        }
    }

    private func metric(_ key: String, _ value: String?) -> some View {
        HStack(spacing: 5) {
            Text(state.t(key)).foregroundStyle(colors.muted)
            Text(value ?? state.t("ui.dashboard.notMeasured")).monospacedDigit()
        }
        .font(TacticalTypography.caption)
        .accessibilityElement(children: .combine)
    }

    private var ipv6: some View {
        let status = state.networkIPv6["status"]?.text
        let applying = state.networkApplyingIPv6
        return HStack(spacing: 8) {
            Image(systemName: "globe").foregroundStyle(colors.accent).accessibilityHidden(true)
            if status != "mixed" || applying {
                Toggle(isOn: Binding(get: { status == "enabled" }, set: state.setDashboardIPv6)) {
                    HStack {
                        Text(state.t("ui.net.ipv6"))
                        Spacer(minLength: 6)
                        if applying || status == nil {
                            Text(state.t(applying ? "ui.net.applying" : "ui.368"))
                                .font(TacticalTypography.caption).foregroundStyle(colors.muted)
                        }
                    }
                }
                .toggleStyle(.switch).controlSize(.small).tint(colors.yellow)
                .disabled(applying || !state.canChangeDashboardIPv6 || tasks.busy)
            } else {
                Text(state.t("ui.net.ipv6"))
                Spacer()
                Menu(state.t("ui.net.ipv6")) {
                    Button(state.t("ui.net.enableAction")) { state.setDashboardIPv6(true) }
                    Button(state.t("ui.net.disableAction")) { state.setDashboardIPv6(false) }
                }
                .controlSize(.small).fixedSize()
                .disabled(!state.canChangeDashboardIPv6 || tasks.busy)
            }
            if let error = state.networkError {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(colors.warning)
                    .help(error.message(language)).accessibilityLabel(error.message(language))
            }
        }
        .accessibilityIdentifier("dashboard.network.ipv6")
    }
}

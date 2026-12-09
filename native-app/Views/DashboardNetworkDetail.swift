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
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = true
    @State private var editingNode = false
    @State private var customHost = ""
    @State private var customPort = "3478"
    @State private var customInterval = "5"

    private let ranges = [
        1: "ui.network.range1", 5: "ui.network.range5", 10: "ui.network.range10",
        15: "ui.network.range15", 30: "ui.network.range30", 60: "ui.network.range60"
    ]
    private var range: Int { ranges[savedRange] != nil ? savedRange : 5 }
    private var colors: TacticalColors { TacticalColors(scheme: scheme, theme: interfaceTheme) }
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
                .labelsHidden().tacticalMenuPicker().controlSize(.small)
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
        let choice = monitor.selectedRegion
        let selected = monitor.regions.first { $0.manualSelection == choice }
            ?? monitor.regions.first { $0.region == choice }
        let title = (active ?? selected).map { monitor.regionTitle($0, locale: locale) }
            ?? (choice == STUNNode.customSelection ? monitor.custom?.host : nil)
            ?? state.t("ui.dashboard.notMeasured")
        let choices = monitor.regions.sorted {
            monitor.regionTitle($0, locale: locale).localizedStandardCompare(monitor.regionTitle($1, locale: locale)) == .orderedAscending
        }
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(state.t("ui.network.stun.node")).foregroundStyle(colors.muted)
                Spacer(minLength: 2)
                Menu {
                    nodeChoice(state.t("ui.network.stun.auto"), region: nil)
                    if !choices.isEmpty { Divider() }
                    ForEach(choices, id: \.id) { node in
                        nodeChoice(monitor.regionTitle(node, locale: locale), region: node.manualSelection)
                    }
                    if !monitor.globalNodes.isEmpty {
                        Divider()
                        nodeChoice(state.t("ui.network.stun.global"), region: STUNNode.globalSelection)
                    }
                    if !monitor.candidates.isEmpty {
                        Menu(state.t("ui.network.stun.candidates")) {
                            ForEach(candidateGroups, id: \.key) { group in
                                Menu(group.key) {
                                    ForEach(group.value, id: \.id) { node in
                                        Text(node.host + ":" + String(node.port) + " · " + candidateStatus(node))
                                    }
                                }
                            }
                        }
                    }
                    Divider()
                    if let custom = monitor.custom {
                        nodeChoice(custom.host, region: STUNNode.customSelection)
                    }
                    Button(state.t("ui.network.stun.custom"), action: editCustomNode)
                } label: {
                    Text(choice == nil ? state.t("ui.network.stun.auto") + " · " + title : title)
                        .lineLimit(1)
                }
                .frame(maxWidth: 240)
                .controlSize(.small)
                .accessibilityIdentifier("dashboard.network.node")
                .popover(isPresented: $editingNode, arrowEdge: .bottom) { customNodeEditor }
            }
            metric("ui.network.stun.exit", snapshot.exitCountry.flatMap { locale.localizedString(forRegionCode: $0) })
        }
        .font(TacticalTypography.caption)
        .help(state.t("ui.network.stun.scope"))
    }

    private var candidateGroups: [(key: String, value: [STUNNode])] {
        Dictionary(grouping: monitor.candidates) { node in
            if let country = node.country { return locale.localizedString(forRegionCode: country) ?? country }
            return node.city ?? state.t("ui.network.stun.global")
        }.sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
    }

    private func candidateStatus(_ node: STUNNode) -> String {
        switch node.catalogStatus {
        case "permission_unknown": state.t("ui.network.stun.unlicensed")
        case "unavailable": state.t("ui.dashboard.unavailable")
        default: state.t("ui.hostNet.status.unverified")
        }
    }

    private func nodeChoice(_ title: String, region: String?) -> some View {
        Button { monitor.selectRegion(region) } label: {
            if monitor.selectedRegion == region { Label(title, systemImage: "checkmark") }
            else { Text(title) }
        }
    }

    private func editCustomNode() {
        customHost = monitor.custom?.host ?? ""
        customPort = String(monitor.custom?.port ?? 3478)
        customInterval = String(monitor.custom?.seconds ?? 5)
        editingNode = true
    }

    private var customNodeEditor: some View {
        let node = STUNNode.Custom(host: customHost, port: customPort, seconds: customInterval)
        return VStack(alignment: .leading, spacing: 10) {
            Text(state.t("ui.network.stun.custom")).font(.headline)
            TextField(state.t("ui.network.stun.host"), text: $customHost)
            TextField(state.t("ui.network.stun.port"), text: $customPort)
            TextField(state.t("ui.network.stun.interval"), text: $customInterval)
            Text(state.t("ui.network.stun.owned")).font(TacticalTypography.caption).foregroundStyle(.secondary)
            HStack {
                if monitor.custom != nil {
                    Button(state.t("ui.network.stun.remove"), role: .destructive) {
                        monitor.removeCustom()
                        editingNode = false
                    }
                }
                Spacer()
                Button(state.t("ui.network.stun.use")) {
                    if let node { monitor.saveCustom(node) }
                    editingNode = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(node.map { !monitor.canSaveCustom($0) } ?? true)
            }
        }
        .padding(16)
        .frame(width: 305)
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
                .tacticalSwitch(size: .small)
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

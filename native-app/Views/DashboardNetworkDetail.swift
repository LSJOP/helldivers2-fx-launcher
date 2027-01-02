import AppKit
import SwiftUI

func networkNumber(_ value: Double, language: String) -> String {
    value.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: language)))
}

struct DashboardNetworkLight: View {
    let title: String
    let status: HostNetworkStatus
    let language: String

    var body: some View {
        let result = NativeStrings.text(status.textKey, language: language)
        HStack(spacing: 4) {
            DashboardMetricLight(level: status == .failed ? .warning : status.indicatorLevel)
            Text(verbatim: title)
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
    var active = true
    @AppStorage("DashboardNetworkChartMinutes") private var savedRange = 1
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = true
    @State private var expanded = false
    @State private var editingNode = false
    @State private var pending: SystemIPv6.Action?
    @State private var dismissedIssue: SystemIPv6.Issue?
    @State private var rotating = false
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

    private enum Section: String, CaseIterable, Identifiable {
        case environment, fx, services, nat, egress, regional, incidents
        var id: String { rawValue }
        var key: String {
            switch self {
            case .environment: "ui.path.environment"
            case .fx: "ui.path.fx"
            case .services: "ui.path.services"
            case .nat: "ui.path.nat"
            case .egress: "ui.path.egress"
            case .regional: "ui.path.regional"
            case .incidents: "ui.path.incidents"
            }
        }
        var symbol: String {
            switch self {
            case .environment: "cable.connector"
            case .fx: "desktopcomputer"
            case .services: "server.rack"
            case .nat: "arrow.left.arrow.right"
            case .egress: "globe"
            case .regional: "gauge.with.dots.needle.50percent"
            case .incidents: "clock.arrow.circlepath"
            }
        }
    }
    @State private var page: Section?
    @State private var exporting = false
    @State private var exportFailed = false
    @State private var exportName: String?
    @State private var revealAddresses = false
    @State private var document: NetworkEvidenceFile?
    @State private var choosingFeed = false
    private var modeName: String { state.t("ui.path.standard") }
    private var data: NetworkDashboard { NetworkDashboard(monitor, language: language) }

    var body: some View {
        let card = data
        VStack(alignment: .leading, spacing: 5) {
            header(card)
            Group {
                if let pending {
                    confirmation(pending)
                } else if let issue = visibleIssue {
                    issueMessage(issue)
                } else if expanded {
                    diagnostics(monitor.snapshot)
                } else {
                    overview(card)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 205, idealHeight: 205,
                   maxHeight: fillsHeight ? .infinity : 205, alignment: .topLeading)
            DashboardDivider()
            controls
            DashboardDivider()
            ipv6
        }
        .font(TacticalTypography.caption)
        .modifier(DashboardSurface(fillsHeight: fillsHeight))
        .accessibilityIdentifier("dashboard.network-detail")
        .onChange(of: active, initial: true) { _, selected in
            monitor.setDetail(selected)
            if !selected { pending = nil; revealAddresses = false }
            updateRegion()
        }
        .onChange(of: page) { revealAddresses = false; updateRegion() }
        .onChange(of: expanded) { revealAddresses = false; updateRegion() }
        .onChange(of: monitor.systemIPv6) { _, _ in pending = nil; dismissedIssue = nil }
        .onAppear { monitor.setDetail(active) }
        .onDisappear { monitor.setRegional(false); monitor.setDetail(false); pending = nil }
        .fileImporter(isPresented: $choosingFeed, allowedContentTypes: [.json]) { result in
            if case let .success(url) = result { monitor.selectFeed(url) }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "FX-Network") { result in
            if case .failure = result { exportFailed = true }
            document = nil
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .init("network-review-details"))) { _ in
            if NativeLocalization.isolatedUXSmoke { toggleDiagnostics() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .init("network-review-section"))) { event in
            guard NativeLocalization.isolatedUXSmoke, let label = event.object as? String else { return }
            let keys: [String: Section] = ["network-basic": .environment, "network-routes": .egress,
                                            "network-game": .services, "network-quality": .regional]
            page = keys[label] ?? Section(rawValue: label)
            expanded = page != nil || label == "index"
        }
        #endif
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { notification in
            guard let window = notification.object as? NSWindow,
                  window.isMainWindow || window.identifier?.rawValue == "main" else { return }
            visible = window.occlusionState.contains(.visible) && !window.isMiniaturized
            if !visible { revealAddresses = false }
        }
    }

    private func updateRegion() {
        monitor.setRegional(active && expanded && page == .regional)
    }

    private func refresh() {
        rotating.toggle()
        if expanded && page == .regional {
            monitor.sampleRegion()
        } else {
            state.refreshDashboardNetwork(deep: expanded)
        }
    }

    private func header(_ card: NetworkDashboard) -> some View {
        HStack(spacing: 8) {
            if expanded, let page {
                Button { self.page = nil } label: {
                    Label(state.t(page.key), systemImage: "chevron.left").font(.headline)
                }
                .buttonStyle(.plain)
                .help(state.t("ui.net.details"))
            } else {
                DashboardCardTitle(title: expanded ? state.t("ui.net.details") : card.detailTitle, symbol: "network")
            }
            Spacer(minLength: 0)
            if expanded && (page == .environment || page == .nat) {
                Button(state.t("ui.path.addresses"), systemImage: revealAddresses ? "eye.slash" : "eye") {
                    revealAddresses.toggle()
                }.labelStyle(.iconOnly).buttonStyle(.plain).help(state.t("ui.path.addresses"))
            }
            if !expanded && monitor.session.live == nil && !monitor.session.history.sessions.isEmpty {
                Menu {
                    Button(state.t("ui.network.title")) { monitor.selectHistory(nil) }
                    Divider()
                    ForEach(monitor.session.history.sessions) { item in
                        Button(item.start.formatted(.dateTime.month().day().hour().minute().locale(locale))) {
                            monitor.selectHistory(item.id)
                        }
                    }
                } label: {
                    Label(state.t("ui.path.history"), systemImage: "clock.arrow.circlepath")
                }
                .menuStyle(.borderlessButton).fixedSize()
            } else if let updated = card.updated, !expanded {
                Text(updated).monospacedDigit().foregroundStyle(colors.muted).accessibilityLabel(state.t("ui.net.checked") + updated)
            }
            if !expanded && card.isLive {
                Button(state.t("ui.path.mark"), systemImage: "flag", action: monitor.markIncident)
                    .controlSize(.small).accessibilityIdentifier("dashboard.network.mark")
            } else if !(monitor.pausedForGame || (!expanded && card.session != nil)) {
                Button(action: refresh) {
                    HStack(spacing: 5) {
                        if card.busy {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .rotationEffect(.degrees(rotating && !reduceMotion ? 360 : 0))
                                .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: rotating)
                        }
                        Text(state.t("ui.network.refresh"))
                    }
                }
                .controlSize(.small)
                .disabled(card.busy)
                .accessibilityIdentifier("dashboard.network.refresh")
            }
        }.frame(height: 23).lineLimit(1).minimumScaleFactor(0.78)
    }

    private var controls: some View {
        HStack(spacing: 6) {
            Button {
                pending = nil
                expanded = true
                page = .fx
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "network").foregroundStyle(colors.accent)
                    Text(modeName).lineLimit(1)
                    Image(systemName: "chevron.right").foregroundStyle(colors.muted)
                }
            }
            .buttonStyle(.plain).help(state.t("ui.net.mode"))
            Spacer(minLength: 4)
            Button(action: toggleDiagnostics) {
                HStack(spacing: 5) {
                    Label(state.t(expanded ? "ui.path.back" : "ui.net.details"), systemImage: "list.bullet.rectangle")
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                }.lineLimit(1).minimumScaleFactor(0.75)
            }
            .buttonStyle(.plain)
            .fontWeight(.semibold)
            .accessibilityIdentifier("dashboard.network.details")
        }.frame(height: 20)
    }

    private func overview(_ card: NetworkDashboard) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 9) {
                if let latency = card.latency {
                    DashboardValue(number: networkNumber(latency, language: language), unit: "ms", fallback: "", size: 31)
                        .fixedSize()
                    Text(card.metric).foregroundStyle(colors.muted).lineLimit(2)
                        .help(card.descriptor)
                } else if let time = card.sessionTime {
                    Text(time).font(.title2.bold()).monospacedDigit()
                    Text(state.t("ui.path.duration")).foregroundStyle(colors.muted)
                } else {
                    Text(card.stateText).font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.78)
                }
                Spacer(minLength: 3)
                if card.latency != nil || card.sessionTime != nil {
                    DashboardStatusPill(title: card.stateText, level: card.level)
                } else if card.isLive {
                    Label { Text(verbatim: "FX") } icon: { Image(systemName: "waveform.path.ecg") }.foregroundStyle(colors.muted)
                }
            }
            .frame(height: 36)
            if let item = card.session {
                sessionStats(item, card)
            } else {
                HStack(spacing: 17) {
                    if [.checking, .refreshing, .paused].contains(card.assessment.state) {
                        Color.clear.frame(height: 1).accessibilityHidden(true)
                    } else {
                        DashboardNetworkLight(title: "API · TLS", status: card.service, language: language)
                            .help(card.descriptor)
                        DashboardNetworkLight(title: state.t("ui.path.store"), status: card.steam, language: language)
                        DashboardNetworkLight(title: state.t("ui.path.twoWay"), status: card.udp, language: language)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.74)
                .frame(height: 22)
            }
            if let advice = card.assessment.advice {
                Label(state.t(advice.localizedKey), systemImage: "info.circle")
                    .lineLimit(1).minimumScaleFactor(0.76).foregroundStyle(card.level.color(colors))
            }
            if card.session != nil && card.points.isEmpty {
                recording(card)
            } else if !card.points.isEmpty && card.points.contains(where: { $0.ms != nil }) {
                if active && visible {
                    DashboardConnectionTrend(data: card)
                }
            } else if card.assessment.state == .offline {
                if let event = monitor.session.recorder.events.last { incident(event) }
            } else if card.assessment.state == .paused {
                hint("ui.path.pauseReason")
            } else if card.assessment.state == .checking || card.assessment.state == .refreshing {
                DashboardDivider()
                Text(card.descriptor).foregroundStyle(colors.muted).fixedSize(horizontal: false, vertical: true)
            } else if card.assessment.advice == nil {
                Text(card.descriptor).foregroundStyle(colors.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private func sessionStats(_ item: NetworkSession, _ card: NetworkDashboard) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                if let role = card.current?.role { Text(state.t(role.localizedKey)).fontWeight(.semibold) }
                if let count = card.current?.teammates { Text(state.t("ui.path.peers") + "  \(count)") }
                if let ms = item.p95 { Text(verbatim: "P95  " + milliseconds(ms)) }
                if let ms = item.maximum, !card.isLive { Text(state.t("ui.path.max") + "  " + milliseconds(ms)) }
                if !card.isLive, card.latency != nil, let time = card.sessionTime { Text(time) }
            }
            HStack(spacing: 12) {
                if let ms = card.isLive ? card.current?.jitter : item.jitter {
                    Text(state.t("ui.network.jitter") + "  " + milliseconds(ms))
                }
                if let lost = item.loss {
                    Text(state.t("ui.path.loss") + "  " + (lost / 100).formatted(.percent.precision(.fractionLength(1)).locale(locale)))
                }
                if item.interruptions > 0 { Text(state.t("ui.path.offline") + "  \(item.interruptions)") }
                Text(state.t("ui.path.events") + "  \(item.anomalies)")
            }
        }
        .lineLimit(1).minimumScaleFactor(0.72).monospacedDigit()
    }

    private func recording(_ card: NetworkDashboard) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            DashboardDivider()
            if card.isLive {
                if let feed = monitor.feed, let rx = feed.rxBytes, let tx = feed.txBytes {
                    Text(verbatim: "FX · UDP    ↓ \(rx) B    ↑ \(tx) B").monospacedDigit()
                }
                if let primary = monitor.environment.primary {
                    Text(connection(monitor.snapshot.link) + " · " + primary)
                }
            }
            if let item = card.session {
                ForEach(item.events.suffix(2).reversed()) { event in incident(event) }
            }
            hint("ui.path.passive")
        }
    }

    private func trend(_ history: [NetworkSample]) -> [DashboardTrendPoint] {
        var index = 0
        var previous: NetworkSample?
        return history.compactMap { sample in
            index += 1
            if let previous, sample.at.timeIntervalSince(previous.at) > 2 * max(sample.interval, previous.interval) + 1 {
                index += 1
            }
            previous = sample
            guard let latency = sample.udp.latency else { return nil }
            return DashboardTrendPoint(at: sample.at, value: latency, series: sample.boundary, index: index)
        }
    }

    private var node: STUNNode? { monitor.nodes.first { $0.id == monitor.snapshot.probeNode } }

    private func fullName(_ node: STUNNode) -> String {
        let title = monitor.regionTitle(node, locale: locale)
        if node.runtimeAdmission || node.id == STUNNode.customSelection || title == node.provider { return title }
        return title + " · " + node.provider
    }

    private func region(_ snapshot: HostNetworkSnapshot) -> some View {
        let choice = monitor.selectedRegion
        let choices = monitor.orderedRegions()
        let title = node?.country.map { monitor.countryTitle($0, locale: locale) }
            ?? (choice == STUNNode.customSelection ? state.t("ui.network.stun.custom") : state.t("ui.net.anycast"))
        let name = choice == nil ? state.t("ui.network.stun.auto") + " · " + title : title
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(state.t("ui.network.stun.node")).foregroundStyle(colors.muted)
                Spacer(minLength: 2)
                Menu {
                    nodeChoice(state.t("ui.network.stun.auto"), region: nil)
                    if !choices.isEmpty { Divider() }
                    ForEach(choices, id: \.id) { node in
                        nodeChoice(fullName(node), region: node.manualSelection)
                    }
                    if !monitor.globalNodes.isEmpty {
                        Divider()
                        nodeChoice(state.t("ui.network.stun.global"), region: STUNNode.globalSelection)
                    }
                    Divider()
                    if let custom = monitor.custom {
                        nodeChoice(custom.host, region: STUNNode.customSelection)
                    }
                    Button(state.t("ui.network.stun.custom"), action: editCustomNode)
                } label: {
                    HStack(spacing: 5) {
                        Text(name).lineLimit(1)
                        Image(systemName: "chevron.down")
                    }
                    .font(TacticalTypography.caption.weight(.medium))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(colors.text.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help((node.map(fullName) ?? title) + " · " + state.t("ui.network.stun.scope"))
                .accessibilityIdentifier("dashboard.network.node")
                .popover(isPresented: $editingNode, arrowEdge: .bottom) { customNodeEditor }
            }
            HStack(spacing: 7) {
                Text(state.t("ui.network.stun.exit")).foregroundStyle(colors.muted)
                Spacer(minLength: 2)
                Text(country(snapshot.paths.internationalUDP) ?? "—")
                    .fontWeight(.medium)
                    .help(snapshot.paths.references.first?.provider ?? state.t("ui.network.stun.exit"))
                if snapshot.mode != .unknown {
                    Text(state.t(shortMode(snapshot.mode)))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .foregroundStyle(colors.text.opacity(0.85))
                        .background(colors.text.opacity(0.09), in: Capsule())
                        .help(state.t("ui.net.limit"))
                }
            }
            .frame(height: 19)
        }
        .font(TacticalTypography.caption)
    }

    private func shortMode(_ mode: NetworkPaths.Mode) -> String {
        switch mode {
        case .protocolMismatch, .fxMismatch, .familyMismatch: "ui.net.different"
        default: modeKey(mode)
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

    private func toggleDiagnostics() {
        pending = nil
        dismissedIssue = monitor.systemIPv6?.issue
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { expanded.toggle() }
        page = nil
    }

    private func country(_ code: String?) -> String? {
        code.map { monitor.countryTitle($0, locale: locale) }
    }

    private func connection(_ link: HostNetworkSnapshot.Link) -> String {
        switch link {
        case .wifi: return "Wi-Fi"
        case .ethernet: return state.t("ui.net.ethernet")
        case .other: return state.t("ui.dashboard.connected")
        case .offline: return state.t("ui.hostNet.multiplayer.unavailable")
        case .unknown: return state.t("ui.hostNet.status.unverified")
        }
    }

    private func modeKey(_ mode: NetworkPaths.Mode) -> String {
        switch mode {
        case .direct: "ui.net.direct"
        case .global: "ui.net.global"
        case .split: "ui.net.split"
        case .protocolMismatch:
            monitor.snapshot.paths.internationalTCP && monitor.snapshot.paths.domesticTCP
                ? "ui.net.protocolMismatch" : "ui.net.ipComparison"
        case .fxMismatch: "ui.net.fxMismatch"
        case .familyMismatch: "ui.net.familyMismatch"
        case .unknown: "ui.041"
        }
    }

    private func check(_ title: String, _ result: PathResult) -> some View {
        let text: String? = switch result {
        case .disabled: state.t("ui.fg.off")
        case .noAddress: state.t("ui.net.noAddress")
        case .timeout: state.t("ui.359")
        case .dns: state.t("ui.hostNet.reason.dns")
        case .noRoute: state.t("ui.hostNet.reason.noRoute")
        case .failed: state.t("ui.hostNet.status.failed")
        case .unverified: "—"
        case .passed: nil
        }
        return row(title, text, result.status.indicatorLevel)
    }

    private func mark(_ level: HostMemoryLevel) -> some View {
        let icon = switch level {
        case .normal: "checkmark.circle.fill"
        case .unknown: "minus.circle"
        case .warning: "exclamationmark.triangle.fill"
        case .critical: "exclamationmark.circle.fill"
        }
        let label = level == .normal ? "ui.hostNet.status.passed" :
            level == .unknown ? "ui.hostNet.status.unverified" : "ui.hostNet.status.failed"
        return Image(systemName: icon).foregroundStyle(level.color(colors))
            .frame(width: 14).accessibilityLabel(state.t(label))
    }

    private func row(_ name: String, _ value: String?, _ level: HostMemoryLevel = .unknown) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(name).foregroundStyle(colors.muted).lineLimit(3).minimumScaleFactor(0.78).layoutPriority(1)
            Spacer(minLength: 4)
            if let value {
                Text(value).multilineTextAlignment(.trailing).monospacedDigit().lineLimit(3).minimumScaleFactor(0.78)
                    .textSelection(.enabled)
            }
            mark(level)
        }
        .frame(minHeight: 18)
        .accessibilityElement(children: .combine)
    }

    private func seen(_ value: Date?, key: String = "ui.integrated.048") -> some View {
        row(state.t(key), value?.formatted(.dateTime.hour().minute().second().locale(locale)) ?? "—",
            value == nil ? .unknown : .normal)
    }

    private func exit(_ label: String, _ code: String?) -> some View {
        row(label, country(code) ?? "—", code == nil ? .unknown : .normal)
    }

    private func hint(_ key: String) -> some View {
        Text(state.t(key)).fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(colors.muted)
    }

    private func reason(_ reason: HostProbeReason?) -> String? {
        switch reason {
        case .dns: "ui.hostNet.reason.dns"
        case .timeout: "ui.359"
        case .noRoute: "ui.hostNet.reason.noRoute"
        case .noReply: "ui.hostNet.reason.noReply"
        case .invalidMapping: "ui.net.invalid"
        case .endpoint: "ui.hostNet.reason.endpoint"
        case .denied: "ui.hostNet.reason.denied"
        case .confirming: "ui.hostNet.reason.confirming"
        case .expired: "ui.hostNet.reason.expired"
        case .offline: "ui.hostNet.reason.offline"
        case nil: nil
        }
    }

    @ViewBuilder private func diagnostics(_ sample: HostNetworkSnapshot) -> some View {
        if let page {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    switch page {
                    case .environment: basics(sample)
                    case .fx: fx(sample)
                    case .services: services(sample)
                    case .nat: behavior(sample)
                    case .egress: routes(sample)
                    case .regional: regional(sample)
                    case .incidents: incidents
                    }
                }.frame(maxWidth: .infinity, alignment: .topLeading).padding(.trailing, 6)
            }
            .id(page).scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("dashboard.network.checks")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Section.allCases) { item in
                    Button {
                        page = item
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.symbol).frame(width: 18).foregroundStyle(colors.accent)
                            Text(state.t(item.key)).fontWeight(.medium)
                            Spacer(minLength: 4)
                            if let value = preview(item) {
                                Text(value).monospacedDigit().foregroundStyle(colors.muted)
                                    .lineLimit(1).minimumScaleFactor(0.74)
                            }
                            Image(systemName: "chevron.right").foregroundStyle(colors.muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 24, idealHeight: 28, maxHeight: 34)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dashboard.network." + item.rawValue)
                    if item != .incidents { DashboardDivider() }
                }
            }
        }
    }

    private func preview(_ item: Section) -> String? {
        switch item {
        case .environment: return connection(monitor.snapshot.link)
        case .fx: return modeName
        case .services: return monitor.service.backend.map { state.t($0.result.status.textKey) }
        case .nat: return monitor.nat.map { state.t($0.comparison.localizedKey) }
        case .egress: return monitor.snapshot.mode == .unknown ? nil : state.t(shortMode(monitor.snapshot.mode))
        case .regional: return nil
        case .incidents: return String(monitor.session.viewing?.events.count ?? monitor.session.recorder.events.count)
        }
    }

    @ViewBuilder private func basics(_ sample: HostNetworkSnapshot) -> some View {
        let env = monitor.environment
        let paths = sample.paths
        let status = monitor.systemIPv6?.status
        row(state.t("ui.net.link"), connection(sample.link),
            sample.link == .unknown ? .unknown : sample.link == .offline ? .critical : .normal)
        ForEach(env.physical) { port in
            row(port.id, medium(port.medium), port.linked ? .normal : .unknown)
        }
        if let primary = env.primary { row(state.t("ui.path.default") + " · IPv4", primary, .normal) }
        if let primary = env.primary6 { row(state.t("ui.path.default") + " · IPv6", primary, .normal) }
        if let gateway = env.gateway ?? env.gateway6 { row(state.t("ui.path.gateway"), revealAddresses ? gateway : "••••") }
        if !env.resolvers.isEmpty { row("DNS", revealAddresses ? env.resolvers.joined(separator: " · ") : "••••") }
        if let address = env.ipv4 { row("IPv4", revealAddresses ? address : "••••") }
        if env.sharedRange == .suspected { hint("ui.path.sharedRange") }
        if let space = monitor.feed?.wanSpace,
           env.additionalNAT(wan: space, observed: monitor.health.last?.address) == .suspected {
            hint(space == "shared" ? "ui.path.wanShared" : "ui.path.layered")
        }
        if env.publicInterface(monitor.health.last?.address) == .confirmed { hint("ui.path.public") }
        if env.proxyConfigured == true { row(state.t("ui.path.proxy"), state.t("ui.net.enabled")) }
        if !env.tunnels.isEmpty { row(env.tunnelDefault ? "TUN · " + state.t("ui.path.default") : "TUN",
                                       String(env.tunnels.count)) }
        if env.vpnConnected { row("VPN", state.t("ui.dashboard.connected"), .normal) }
        if env.extensionConfigured { row("VPN", state.t("ui.path.profile")) }
        row(state.t("ui.net.ipv6"), state.t(settingKey(status)))
        if status == .enabled || status == .mixed {
            row("IPv6", state.t(env.hasGlobalIPv6 ? "ui.net.globalAddress" : "ui.net.noAddress"),
                env.hasGlobalIPv6 ? .normal : .unknown)
        }
        if paths.ipv6 != .unverified { check(state.t("ui.net.internet6"), paths.ipv6) }
        if paths.dns != .unverified { check("DNS · IPv4", paths.dns) }
        if paths.ipv4 != .unverified { check("IPv4 · HTTPS", paths.ipv4) }
        if paths.https != .unverified { check("HTTPS", paths.https) }
        if paths.checkedAt != nil { seen(paths.checkedAt, key: "ui.net.checked") }
        if let time = paths.dnsAt { seen(time, key: "ui.net.dnsTime") }
    }

    private func medium(_ type: NetworkEnvironmentDetector.Medium) -> String {
        switch type {
        case .wired: state.t("ui.net.ethernet")
        case .wifi: "Wi-Fi"
        case .usb: "USB · " + state.t("ui.net.ethernet")
        }
    }

    @ViewBuilder private func fx(_ sample: HostNetworkSnapshot) -> some View {
        let guest = sample.fx
        row(state.t("ui.net.mode"), modeName, guest.checkedAt != nil ? .normal : .unknown)
        if let active = state.selectedFXRunning {
            row("FX", state.t(active ? "ui.281" : "ui.mod.fxStopped"), active ? .normal : .unknown)
        }
        if guest.checkedAt != nil {
            check("FX · DNS", guest.dns)
            check("FX · IPv4", guest.ipv4)
            check("FX · UDP", guest.udp)
            check("FX · " + state.t("ui.net.login"), guest.steamLogin)
            check("FX · Steam Web API", guest.steamNetwork)
            check("FX · " + state.t("ui.net.backend"), guest.backend)
            if let peer = guest.steamPeerCountry { exit(state.t("ui.net.peer"), peer) }
            seen(guest.checkedAt)
        }
        if let feed = monitor.feed, let rx = feed.rxBytes, let tx = feed.txBytes {
            row("FX · UDP", "↓ \(rx) B    ↑ \(tx) B")
        }
        hint("ui.path.macOnly")
        if sample.guest == .failed { hint("ui.net.checkFX") }
    }

    @ViewBuilder private func behavior(_ sample: HostNetworkSnapshot) -> some View {
        let health = monitor.health
        HStack {
            row(state.t("ui.path.twoWay"), state.t(sample.udp.status.textKey), sample.udp.status.indicatorLevel)
            Button(state.t("ui.path.compare"), action: monitor.compareNAT)
                .controlSize(.small).disabled(!monitor.canCompareNAT)
        }
        if let endpoint = health.last, let port = endpoint.port {
            row("STUN", (revealAddresses ? endpoint.address : "••••") + ":" + String(port))
            row(state.t("ui.path.changes"), "\(health.changes) / \(health.samples)")
            if health.longestInterval > 0 {
                row(state.t("ui.path.spacing"), Duration.seconds(health.longestInterval).formatted(.units(allowed: [.seconds])))
            }
        }
        if let nat = monitor.nat {
            row(state.t("ui.path.mapping"), state.t(nat.comparison.localizedKey))
            ForEach(nat.replies, id: \.provider) { reply in
                row(reply.provider, (revealAddresses ? reply.mapping.text : "••••") + ":" + String(reply.mapping.port), .normal)
            }
            seen(nat.at)
        }
        row(state.t("ui.path.filter"), state.t("ui.366"))
        hint("ui.path.natScope")

    }

    @ViewBuilder private func services(_ sample: HostNetworkSnapshot) -> some View {
        hint("ui.path.transport")
        ForEach(GameServiceCatalog.bundled?.items ?? []) { item in
            if let value = monitor.service.readings[item.id] {
                let stage = item.probe == "head" ? "HTTPS" : item.probe.uppercased()
                row(item.host, stage + (value.http.map { " \($0)" } ?? ""), value.successful ? .normal : .warning)
                if value.dnsMS != nil || value.tcpMS != nil || value.tlsMS != nil {
                    HStack(spacing: 10) {
                        if let ms = value.dnsMS { Text(verbatim: "DNS  " + milliseconds(ms)) }
                        if let ms = value.tcpMS { Text(verbatim: "TCP  " + milliseconds(ms)) }
                        if let ms = value.tlsMS { Text(verbatim: "TLS  " + milliseconds(ms)) }
                    }
                    .monospacedDigit().foregroundStyle(colors.muted)
                }
                if !value.successful { check(stage, value.result) }
            }
        }
        if sample.paths.servicesAt != nil {
            check("Mac · " + state.t("ui.net.login"), sample.paths.steamLogin)
            check("Mac · Steam Web API", sample.paths.steamNetwork)
            seen(sample.paths.servicesAt)
        }
        if let connected = monitor.feed?.steamConnected, let stamp = monitor.feed?.steamAt {
            row("FX · Steam", nil, connected ? .normal : .warning)
            seen(Date(timeIntervalSince1970: stamp))
        }
        row("GameGuard", state.t("ui.path.historical"))
        hint("ui.net.steamLimit")
    }

    @ViewBuilder private func routes(_ sample: HostNetworkSnapshot) -> some View {
        let paths = sample.paths
        let domestic = state.t("ui.net.domestic")
        let international = state.t("ui.net.international")
        if let country = paths.domesticHTTPS { exit(domestic + " · HTTPS", country) }
        if let country = paths.domesticUDP { exit(domestic + " · UDP", country) }
        if let country = paths.internationalHTTPS { exit(international + " · HTTPS", country) }
        ForEach(paths.references, id: \.node) { reference in
            exit(international + " · UDP · " + reference.provider, reference.country)
        }
        if let country = paths.ipv6Country { exit("IPv6 · HTTPS", country) }
        if let country = sample.fx.exitCountry { exit("FX · UDP", country) }
        if sample.mode != .unknown { row(state.t("ui.net.routes"), state.t(modeKey(sample.mode))) }
        if let date = paths.internationalUDPAt { seen(date, key: "ui.net.udpTime") }
        if let date = paths.checkedAt { seen(date, key: "ui.net.checked") }
        hint("ui.net.limit")
        DisclosureGroup(state.t("ui.net.optimization")) {
            row(state.t("ui.net.router"), state.t("ui.net.pending"))
            row(state.t("ui.net.relay"), state.t("ui.net.pending"))
            row(state.t("ui.net.gameRoute"), state.t("ui.net.pending"))
            hint("ui.path.exits")
        }
    }

    @ViewBuilder private func regional(_ sample: HostNetworkSnapshot) -> some View {
        let end = sample.probeAt ?? Date()
        let points = trend(active && visible ? monitor.history.samples(endingAt: end, minutes: range) : [])
        let ceiling = max(50, ceil((points.map(\.value).max() ?? 0) / 50) * 50)
        let interval = DateInterval(start: end.addingTimeInterval(-Double(range * 60)), end: end)
        region(sample).disabled(monitor.pausedForGame)
        HStack {
            Text(state.t("ui.network.trend")).fontWeight(.semibold)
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
                       networkEmptyText: state.t("ui.dashboard.noData"))
        hint("ui.network.rttScope")
        if sample.metrics.consecutiveLoss >= 3 { hint("ui.net.nodeTimeout") }
        quality(sample)
    }

    private var incidents: some View {
        let events = monitor.session.viewing?.events ?? monitor.session.recorder.events
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(state.t("ui.path.mark"), systemImage: "flag", action: monitor.markIncident)
                    .disabled(monitor.session.viewing?.end != nil)
                Spacer()
                Button(state.t("ui.114"), systemImage: "square.and.arrow.up") {
                    exportFailed = false
                    exportName = nil
                    document = NetworkEvidenceFile(bytes: monitor.redactedReport)
                    exporting = true
                }
            }.controlSize(.small)
            HStack(spacing: 6) {
                Text(state.t("ui.path.center")).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                if monitor.feedSelected {
                    Button(state.t("ui.path.detach")) { monitor.selectFeed(nil) }
                } else {
                    Button(state.t("ui.path.attach")) { choosingFeed = true }
                        .help(state.t("ui.path.feedHelp"))
                }
            }.controlSize(.small)
            if monitor.feedFailed { hint("ui.path.feedHelp") }
            if exportFailed { hint("ui.path.exportFailure") }
            if let exportName {
                Text(state.t("ui.path.exported") + " · Reports/" + exportName)
                    .textSelection(.enabled).foregroundStyle(colors.muted)
            }
            if let frame = monitor.feed, let total = frame.nasTotal, let ok = frame.nasOK {
                row("NAS · " + state.t("ui.path.probes"), "\(ok) / \(total)")
                if let ms = frame.offsetMS, let error = frame.uncertaintyMS {
                    row(state.t("ui.path.clock"), networkNumber(ms, language: language) + " ± " + milliseconds(error))
                }
            }
            if let frame = monitor.feed {
                if let wan = frame.wan { row("WAN", nil, wan ? .normal : .critical) }
                else if let code = frame.wanCode { row(state.t("ui.path.wanCode"), String(code)) }
            }
            if events.isEmpty { hint("ui.path.passive") }
            ForEach(events.reversed()) { event in incident(event) }
        }
    }

    private func incident(_ item: NetworkIncident) -> some View {
        HStack {
            Text(item.at.formatted(.dateTime.hour().minute().second().locale(locale)))
                .monospacedDigit().foregroundStyle(colors.muted)
            Text(state.t(item.kind.localizedKey)).lineLimit(2)
            Spacer(minLength: 0)
        }
    }

    private func milliseconds(_ value: Double?) -> String {
        value.map { networkNumber($0, language: language) + " ms" } ?? "—"
    }

    @ViewBuilder private func quality(_ sample: HostNetworkSnapshot) -> some View {
        let m = sample.metrics
        row(state.t("ui.network.latency"), milliseconds(m.current), m.current == nil ? .unknown : .normal)
        row("P50", milliseconds(m.median), m.median == nil ? .unknown : .normal)
        row("P95", milliseconds(m.p95), m.p95 == nil ? .unknown : .normal)
        row(state.t("ui.network.jitter"), milliseconds(m.jitter), m.jitter == nil ? .unknown : .normal)
        row(state.t("ui.dashboard.probeLoss"), m.loss?.formatted(.percent.precision(.fractionLength(1)).locale(locale)) ?? "—",
            m.loss.map { $0 > 0.03 ? .warning : .normal } ?? .unknown)
        row(state.t("ui.net.samples"), String(m.received), m.received > 0 ? .normal : .unknown)
        row(state.t("ui.net.sent"), String(m.sent), m.sent > 0 ? .normal : .unknown)
        row(state.t("ui.net.streak"), String(m.consecutiveLoss), m.consecutiveLoss >= 3 ? .warning : m.sent > 0 ? .normal : .unknown)
        row(state.t("ui.net.burst"), String(m.longestLoss), m.longestLoss >= 3 ? .warning : m.sent > 0 ? .normal : .unknown)
        if let key = reason(sample.udp.reason) { hint(key) }
        seen(sample.probeAt)
    }

    private func settingKey(_ status: SystemIPv6.Status?) -> String {
        switch status {
        case .enabled: "ui.net.enabled"
        case .disabled: "ui.fg.off"
        case .mixed: "ui.net.mixed"
        case .readFailed: "ui.242"
        case .unsupported: "ui.net.unsupported"
        case .authorizationRequired: "ui.net.authorization"
        case .applying: "ui.net.applying"
        case nil: "ui.hostNet.status.checking"
        }
    }

    private func issueKey(_ issue: SystemIPv6.Issue) -> String {
        switch issue {
        case .cancelled: "ui.workflow.cancelled"
        case .authorizationRequired: "ui.net.authorization"
        case .backupFailed: "ui.net.backupFailed"
        case .changed: "ui.net.changed"
        case .applyFailed: "ui.net.applyFailed"
        case .verifyFailed: "ui.net.verifyFailed"
        case .readFailed: "ui.242"
        }
    }

    private var visibleIssue: SystemIPv6.Issue? {
        guard !monitor.applying, let issue = monitor.systemIPv6?.issue, issue != dismissedIssue,
              issue != .cancelled else { return nil }
        return issue
    }

    private func issueMessage(_ issue: SystemIPv6.Issue) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(state.t(issueKey(issue)), systemImage: "exclamationmark.triangle")
                .foregroundStyle(colors.warning)
            Button(state.t("ui.069")) { dismissedIssue = issue }
        }
        .frame(maxHeight: .infinity)
    }

    private func confirmation(_ action: SystemIPv6.Action) -> some View {
        let key = action == .disable ? "ui.net.disableAction" : action == .automatic ? "ui.net.automatic" : "ui.net.restore"
        return VStack(alignment: .leading, spacing: 10) {
            Label(state.t("ui.net.macScope"), systemImage: "info.circle")
            Text(state.t("ui.net.interruption")).font(TacticalTypography.caption).foregroundStyle(colors.muted)
            HStack {
                Button(state.t("ui.037")) { pending = nil }
                Button(state.t(key)) {
                    pending = nil
                    state.changeSystemIPv6(action)
                }
                .disabled(!state.canChangeDashboardIPv6 || tasks.busy || monitor.applying)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var ipv6: some View {
        let live = monitor.systemIPv6
        let status = live?.status
        let applying = monitor.applying
        let restore = live?.canRestore == true
        let automatic = live?.canAutomaticallyEnable == true
        let title = state.t("ui.net.ipv6")
        let value = state.t(settingKey(applying ? .applying : status))
        return HStack(spacing: 6) {
            Image(systemName: "globe").foregroundStyle(colors.accent).accessibilityHidden(true)
            Text(title).fontWeight(.semibold)
            Image(systemName: "info.circle").foregroundStyle(colors.muted)
                .accessibilityLabel(state.t("ui.net.macScope"))
                .help(state.t("ui.net.macScope"))
            Spacer(minLength: 2)
            if status == .mixed && (restore || automatic) {
                Button(state.t(restore ? "ui.native.backupRestore" : "ui.net.automatic")) {
                    pending = restore ? .restore : .automatic
                }
                .controlSize(.small)
                .disabled(!state.canChangeDashboardIPv6 || tasks.busy || applying)
            }
            Text(value).foregroundStyle(colors.muted)
            Toggle(isOn: Binding(get: { status == .enabled || status == .mixed }, set: { enabled in
                pending = enabled ? (restore ? .restore : .automatic) : .disable
            })) { Text(title) }
                .labelsHidden().tacticalSwitch(size: .small)
                .accessibilityValue(Text(value))
                .help(state.t(status == .disabled ? (restore ? "ui.net.restore" : "ui.net.automatic") : "ui.net.disableAction"))
                .disabled(!state.canChangeDashboardIPv6 || tasks.busy || applying ||
                    (status != .enabled && status != .mixed && !(status == .disabled && (restore || automatic))))
        }
        .font(TacticalTypography.caption)
        .accessibilityIdentifier("dashboard.network.ipv6")
    }
}

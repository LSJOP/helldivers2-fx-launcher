import SwiftUI

func networkMilliseconds(_ value: Double, language: String) -> String {
    value.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: language))) + " ms"
}

private enum NetworkChartRange: Int, CaseIterable {
    case one = 1, five = 5, ten = 10, fifteen = 15, thirty = 30, sixty = 60

    var titleKey: String {
        switch self {
        case .one: "ui.network.range1"
        case .five: "ui.network.range5"
        case .ten: "ui.network.range10"
        case .fifteen: "ui.network.range15"
        case .thirty: "ui.network.range30"
        case .sixty: "ui.network.range60"
        }
    }
}

struct DashboardNetworkDetail: View {
    @ObservedObject var monitor: HostNetworkMonitor
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    @AppStorage("DashboardNetworkChartMinutes") private var savedRange = 5
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var colors: TacticalColors { TacticalColors(scheme: scheme) }
    private var range: NetworkChartRange { NetworkChartRange(rawValue: savedRange) ?? .five }
    private var language: String { state.languageCode }
    private var locale: Locale { Locale(identifier: language) }

    var body: some View {
        let snapshot = monitor.snapshot
        let end = snapshot.probeAt ?? Date()
        let metrics = snapshot.metrics
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(state.t("ui.network.title"), systemImage: "network").font(TacticalTypography.module)
                Spacer()
                quality(metrics.rating)
            }
            HStack(spacing: 8) {
                metric("ui.network.latency", snapshot.latency.map(milliseconds))
                metric("ui.network.loss", metrics.loss.map { $0.formatted(.percent.precision(.fractionLength(1)).locale(locale)) })
                metric("ui.network.jitter", metrics.jitter.map(milliseconds))
                metric("ui.network.egress", snapshot.exitProtocol)
            }
            HStack {
                Text(state.t("ui.network.trend")).font(TacticalTypography.caption.weight(.semibold))
                    .help(state.t("ui.network.rttScope"))
                Spacer()
                Picker(state.t("ui.network.trend"), selection: Binding(get: { range }, set: { savedRange = $0.rawValue })) {
                    ForEach(NetworkChartRange.allCases, id: \.self) { option in
                        Text(state.t(option.titleKey)).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .fixedSize()
                .accessibilityIdentifier("dashboard.network.range")
            }
            LatencyTrend(samples: monitor.history.samples(endingAt: end, minutes: range.rawValue), end: end,
                         minutes: range.rawValue, language: language)
                .help(state.t("ui.network.rttScope"))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: range)
            udpHistory(endingAt: end)
            DashboardNetworkTopology(snapshot: snapshot, guestConnected: state.guestNetworkConnected, language: language)
                .frame(height: 40)
            HStack(spacing: 12) {
                service(state.t("ui.net.steam"), state.guestServices["steam"]?.text)
                service(state.t("ui.net.playfab"), state.guestServices["playfab"]?.text)
                Spacer(minLength: 4)
                light("IPv6", snapshot.ipv6.status.indicatorLevel)
            }
            .help(state.t("ui.network.serviceScope"))
            TacticalDivider()
            HStack(spacing: 8) {
                ipv6
                Spacer(minLength: 4)
                Button {
                    state.refreshDashboardNetwork()
                } label: {
                    Label(state.t("ui.network.refresh"), systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                .accessibilityIdentifier("dashboard.network.refresh")
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("dashboard.network-detail")
    }

    private func milliseconds(_ value: Double) -> String { networkMilliseconds(value, language: language) }

    private func metric(_ key: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(state.t(key)).font(TacticalTypography.caption).foregroundStyle(colors.muted)
                .lineLimit(1).minimumScaleFactor(0.75)
            Text(value ?? "—").font(TacticalTypography.body.weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func quality(_ rating: NetworkQuality) -> some View {
        switch rating {
        case .unknown: light(state.t("ui.hostNet.status.unverified"), .unknown)
        case .excellent: light(state.t("ui.network.excellent"), .normal)
        case .good: light(state.t("ui.network.good"), .normal)
        case .fair: light(state.t("ui.network.fair"), .warning)
        case .poor: light(state.t("ui.network.poor"), .critical)
        }
    }

    private func light(_ title: String, _ level: HostMemoryLevel) -> some View {
        HStack(spacing: 5) {
            DashboardMetricLight(level: level)
            Text(title).font(TacticalTypography.caption).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(state.t(level.pressureKey))
    }

    private func service(_ title: String, _ result: String?) -> some View {
        let level: HostMemoryLevel = switch result {
        case "PASS": .normal
        case "FAIL": .critical
        case "TIMEOUT": .warning
        default: .unknown
        }
        return light(title, level)
    }

    private func udpHistory(endingAt date: Date) -> some View {
        let end = NetworkSample.cycle(at: date)
        return VStack(alignment: .leading, spacing: 3) {
            Text(state.t("ui.network.udpHistory")).font(TacticalTypography.caption.weight(.semibold))
            HStack(spacing: 2) {
                ForEach((end - 59)...end, id: \.self) { cycle in
                    let sample = monitor.history.sample(in: cycle)
                    let result = sample?.udp ?? .unknown
                    let time = sample?.at ?? Date(timeIntervalSinceReferenceDate: Double(cycle) * 5)
                    let status = [udpDescription(result), sample?.reason.map { state.t($0.textKey) }].compactMap { $0 }.joined(separator: " · ")
                    RoundedRectangle(cornerRadius: 1)
                        .fill(udpLevel(result).color(colors))
                        .frame(maxWidth: .infinity).frame(height: 6)
                        .help(time.formatted(.dateTime.hour().minute().second().locale(locale)) + " · " + status)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityHidden(true)
        }
        .accessibilityIdentifier("dashboard.network.udp-history")
    }

    private func udpLevel(_ result: NetworkSample.UDP) -> HostMemoryLevel {
        switch result {
        case .reply(let latency): latency < 100 ? .normal : .warning
        case .failed: .critical
        case .unknown: .unknown
        }
    }

    private func udpDescription(_ result: NetworkSample.UDP) -> String {
        switch result {
        case .reply(let latency): state.t("ui.hostNet.status.passed") + " · " + milliseconds(latency)
        case .failed: state.t("ui.hostNet.status.failed")
        case .unknown: state.t("ui.hostNet.status.unverified")
        }
    }

    private var ipv6: some View {
        let status = state.networkIPv6["status"]?.text
        let applying = state.networkApplyingIPv6
        return HStack(spacing: 6) {
            if status != "mixed" || applying {
                Toggle(state.t("ui.net.ipv6"), isOn: Binding(get: { status == "enabled" }, set: state.setDashboardIPv6))
                    .toggleStyle(.switch).controlSize(.small).tint(colors.yellow)
                    .disabled(applying || !state.canChangeDashboardIPv6 || tasks.busy)
            } else {
                Menu(state.t("ui.net.ipv6")) {
                    Button(state.t("ui.net.enableAction")) { state.setDashboardIPv6(true) }
                    Button(state.t("ui.net.disableAction")) { state.setDashboardIPv6(false) }
                }
                .controlSize(.small).fixedSize()
                .disabled(!state.canChangeDashboardIPv6 || tasks.busy)
            }
            if applying {
                Text(state.t("ui.net.applying")).font(TacticalTypography.caption).foregroundStyle(colors.muted)
            }
            if let error = state.networkError {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(colors.warning)
                    .help(error.message(language)).accessibilityLabel(error.message(language))
            }
        }
        .accessibilityIdentifier("dashboard.network.ipv6")
    }
}

private func guestPathLevel(_ status: HostNetworkStatus?) -> HostMemoryLevel {
    status?.indicatorLevel ?? .unknown
}

private struct DashboardNetworkTopology: View {
    let snapshot: HostNetworkSnapshot
    let guestConnected: Bool
    let language: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let colors = TacticalColors(scheme: scheme)
        let hostLevel: HostMemoryLevel = if snapshot.ipv4.status == .passed || snapshot.udp.status == .passed ||
            snapshot.exitProtocol != nil { .normal }
            else if snapshot.ipv4.reason == .offline { .critical }
            else if snapshot.ipv4.status == .failed || snapshot.udp.status == .failed { .warning }
            else { .unknown }
        let connection: HostMemoryLevel = guestConnected ? .normal : .unknown
        let guest = guestPathLevel(snapshot.guest)
        let internet = NativeStrings.text("ui.network.internet", language: language)
        let mac = Label { Text(verbatim: "Mac") } icon: { Image(systemName: "desktopcomputer") }
        let steamOS = Label(NativeStrings.text("ui.net.vm", language: language), systemImage: "shippingbox")
        let endpoint = snapshot.probeNode.map { internet + " · " + $0 } ?? internet
        return GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let start = CGPoint(x: size.width * 0.15, y: 9)
                    let end = CGPoint(x: size.width * 0.78, y: 9)
                    let middle = CGPoint(x: size.width * 0.46, y: 30)
                    let segments = [(start, end, hostLevel), (start, middle, connection), (middle, end, guest)]
                    for (a, b, level) in segments {
                        var path = Path()
                        path.move(to: a)
                        path.addLine(to: b)
                        context.stroke(path, with: .color(level.color(colors)), lineWidth: 1)
                    }
                }
                DashboardMetricLight(level: hostLevel).position(x: width * 0.15, y: 9)
                DashboardMetricLight(level: hostLevel).position(x: width * 0.78, y: 9)
                DashboardMetricLight(level: connection).position(x: width * 0.46, y: 30)
                mac.position(x: width * 0.065, y: 9)
                steamOS.position(x: width * 0.56, y: 31)
                Label(internet, systemImage: "globe").lineLimit(1).minimumScaleFactor(0.7)
                    .position(x: width * 0.90, y: 9).help(endpoint)
            }
        }
        .font(TacticalTypography.caption)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([ "Mac → " + internet + " · " + NativeStrings.text(hostLevel.pressureKey, language: language),
                              "Mac → SteamOS · " + NativeStrings.text(connection.pressureKey, language: language),
                              "SteamOS → " + internet + " · " + NativeStrings.text(guest.pressureKey, language: language) ].joined(separator: ", "))
    }
}

private struct LatencyTrend: View {
    let samples: [NetworkSample]
    let end: Date
    let minutes: Int
    let language: String
    @Environment(\.colorScheme) private var scheme
    @State private var hoverCycle: Int?

    var body: some View {
        let colors = TacticalColors(scheme: scheme)
        let maximum = max(50, ceil((samples.compactMap { $0.udp.latency }.max() ?? 0) / 50) * 50)
        let start = end.addingTimeInterval(-Double(minutes * 60))
        let locale = Locale(identifier: language)
        let time = minutes <= 1 ? Date.FormatStyle().minute().second().locale(locale) : Date.FormatStyle().hour().minute().locale(locale)
        let style = Date.FormatStyle().hour().minute().second().locale(locale)
        let window = DateInterval(start: start, end: end)
        VStack(spacing: 1) {
            HStack(spacing: 5) {
                VStack(alignment: .trailing) {
                    Text(maximum, format: .number.precision(.fractionLength(0)))
                    Spacer(minLength: 0)
                    Text(verbatim: "0")
                }
                .frame(width: 24, alignment: .trailing)
                LatencyPlot(samples: samples, window: window, maximum: maximum, dark: scheme == .dark)
                    .equatable()
                    .overlay {
                        GeometryReader { geometry in
                            Color.clear.contentShape(Rectangle())
                                .onContinuousHover { phase in
                                    switch phase {
                                    case .active(let point):
                                        let position = min(1, max(0, point.x / max(1, geometry.size.width)))
                                        let cycle = NetworkSample.cycle(at: start.addingTimeInterval(window.duration * position))
                                        if hoverCycle != cycle { hoverCycle = cycle }
                                    case .ended: hoverCycle = nil
                                    }
                                }
                            if let hoverCycle, let sample = samples.first(where: { $0.cycle == hoverCycle }),
                               let latency = sample.udp.latency {
                                let x = geometry.size.width * sample.at.timeIntervalSince(start) / window.duration
                                Path { path in
                                    path.move(to: CGPoint(x: x, y: 0))
                                    path.addLine(to: CGPoint(x: x, y: geometry.size.height))
                                }
                                .stroke(colors.muted, style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                                .allowsHitTesting(false)
                                Text(sample.at.formatted(style) + " · " + networkMilliseconds(latency, language: language))
                                    .padding(4).background(colors.panel, in: RoundedRectangle(cornerRadius: 4))
                                    .position(x: min(max(63, x), max(63, geometry.size.width - 63)), y: 10)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
            }
            .frame(height: 55)
            HStack {
                Text(start.formatted(time))
                Spacer()
                let middle = start.addingTimeInterval(window.duration / 2).formatted(time)
                if middle != start.formatted(time) && middle != end.formatted(time) { Text(middle) }
                Spacer()
                Text(end.formatted(time))
            }
            .padding(.leading, 29)
        }
        .font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(colors.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(NativeStrings.text("ui.network.rttScope", language: language))
        .accessibilityIdentifier("dashboard.network.latency-chart")
    }
}

private struct LatencyPlot: View, Equatable {
    let samples: [NetworkSample]
    let window: DateInterval
    let maximum: Double
    let dark: Bool

    var body: some View {
        let colors = TacticalColors(scheme: dark ? .dark : .light)
        Canvas { context, size in
            var grid = Path()
            for step in 0...3 {
                let y = size.height * CGFloat(step) / 3
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                let x = size.width * CGFloat(step) / 3
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            context.stroke(grid, with: .color(colors.line), lineWidth: 1)
            var line = Path()
            var fill = Path()
            var previous: NetworkSample?
            var first: CGPoint?
            var last: CGPoint?
            func finish() {
                guard let first, let last else { return }
                if first == last {
                    line.addEllipse(in: CGRect(x: first.x - 1.2, y: first.y - 1.2, width: 2.4, height: 2.4))
                }
                fill.addLine(to: CGPoint(x: last.x, y: size.height))
                fill.addLine(to: CGPoint(x: first.x, y: size.height))
                fill.closeSubpath()
            }
            for sample in samples {
                guard let latency = sample.udp.latency else {
                    finish()
                    previous = nil
                    first = nil
                    last = nil
                    continue
                }
                let point = CGPoint(x: size.width * sample.at.timeIntervalSince(window.start) / window.duration,
                                    y: size.height * (1 - min(1, latency / maximum)))
                if let previous, previous.cycle + 1 == sample.cycle, previous.boundary == sample.boundary {
                    line.addLine(to: point)
                    fill.addLine(to: point)
                } else {
                    finish()
                    line.move(to: point)
                    fill.move(to: CGPoint(x: point.x, y: size.height))
                    fill.addLine(to: point)
                    first = point
                }
                previous = sample
                last = point
            }
            finish()
            context.fill(fill, with: .color(colors.yellow.opacity(0.16)))
            context.stroke(line, with: .color(colors.accent), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }
}

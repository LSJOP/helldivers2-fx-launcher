import SwiftUI
import UniformTypeIdentifiers

extension NetworkQualityEvaluator.Level {
    var dashboardLevel: HostMemoryLevel {
        switch self {
        case .normal: .normal
        case .warning: .warning
        case .critical: .critical
        case .unknown: .unknown
        }
    }
}

/// A value model shared by the compact summary and the selected detail.
/// A missing session RTT cannot fall through to a service or STUN result.
struct NetworkDashboard {
    let language: String
    let assessment: NetworkQualityEvaluator.Assessment
    let session: NetworkSession?
    let current: PlayerReading?
    let latency: Double?
    let checked: Date?
    let points: [NetworkPoint]
    let udp: HostNetworkStatus
    let service: HostNetworkStatus
    let steam: HostNetworkStatus
    let busy: Bool

    @MainActor init(_ monitor: HostNetworkMonitor, language: String, now: Date = Date()) {
        self.language = language
        assessment = monitor.assessment
        session = monitor.session.viewing
        current = session?.liveReading(at: now)
        if let session {
            latency = session.end == nil ? current?.rtt : session.mean
            checked = session.end ?? current?.time
            points = session.samples
        } else {
            let backend = monitor.service.backend
            latency = backend?.successful == true ? backend?.connectMS : nil
            checked = backend?.at ?? monitor.service.staleAt
            points = monitor.service.trend
        }
        service = monitor.service.backend?.result.status ?? .unverified
        steam = monitor.service.steam?.result.status ?? .unverified
        udp = monitor.snapshot.link == .offline ? .unverified : monitor.snapshot.udp.status
        busy = monitor.hasActiveProbe && session == nil
    }

    var level: HostMemoryLevel { assessment.state.level.dashboardLevel }
    var title: String { t(session == nil ? "ui.hostNet.title" : isLive ? "ui.path.playing" : "ui.path.last") }
    var detailTitle: String { session == nil ? t("ui.network.title") : title }
    var isLive: Bool { session != nil && session?.end == nil }
    var stateText: String { t(assessment.state.localizedKey) }
    var metric: String {
        if let session {
            let name = session.source == .hud ? "HUD" : "RTT"
            return isLive ? name : t("ui.path.mean") + " · " + name
        }
        return t("ui.path.connect")
    }
    var descriptor: String {
        guard let session else { return t("ui.path.transport") }
        return session.source == .hud ? t("ui.path.hud") : t("ui.net.gameRTT")
    }
    var sessionTime: String? {
        guard let seconds = session?.duration else { return nil }
        return Duration.seconds(seconds).formatted(.time(pattern: .hourMinuteSecond))
    }
    var updated: String? { checked?.formatted(.dateTime.hour().minute().second().locale(Locale(identifier: language))) }
    func t(_ key: String) -> String { NativeStrings.text(key, language: language) }
}

struct DashboardNetworkSummary: View {
    let data: NetworkDashboard
    let selected: Bool
    let compact: Bool

    var body: some View {
        DashboardSummary(title: data.title, symbol: "network", compact: compact, selected: selected) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let latency = data.latency {
                    DashboardValue(number: networkNumber(latency, language: data.language), unit: "ms", fallback: "", size: 20)
                        .fixedSize()
                    Text(data.metric).foregroundStyle(.secondary)
                } else if let duration = data.sessionTime {
                    Text(duration).font(.headline).monospacedDigit()
                } else {
                    Text(data.stateText).font(.headline)
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1).minimumScaleFactor(0.76).frame(height: 24)
            .help(data.latency == nil ? data.stateText : data.descriptor)
            HStack(spacing: 12) {
                if let session = data.session {
                    if let n = data.current?.teammates {
                        Text(data.t("ui.path.peers") + "  \(n)")
                    }
                    Text(data.t("ui.path.events") + "  \(session.anomalies)")
                } else if ![.checking, .refreshing, .paused].contains(data.assessment.state) {
                    DashboardNetworkLight(title: data.t("ui.path.game"), status: data.service, language: data.language)
                    DashboardNetworkLight(title: "UDP", status: data.udp, language: data.language)
                }
            }
            .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.74).frame(height: 16)
        } status: {
            if data.busy && data.checked == nil {
                ProgressView().controlSize(.mini).accessibilityLabel(data.stateText)
            } else {
                DashboardMetricLight(level: data.level)
            }
        }
        .font(TacticalTypography.caption)
        .accessibilityValue(data.stateText)
    }
}

struct DashboardConnectionTrend: View {
    let data: NetworkDashboard

    var body: some View {
        let end = data.session?.end ?? data.points.last?.at ?? Date()
        let start = data.session?.start ?? end.addingTimeInterval(-300)
        let window = DateInterval(start: min(start, end.addingTimeInterval(-1)), end: end)
        let points = trend
        let ceiling = max(50, ceil((points.map(\.value).max() ?? 1) / 50) * 50)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(data.session == nil ? data.t("ui.path.serviceTrend") : data.t("ui.network.trend"))
                    .fontWeight(.semibold)
                Spacer(minLength: 6)
                Text(data.session == nil ? data.t("ui.network.range5") : data.metric).foregroundStyle(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.74)
            DashboardTrend(points: points, window: window, upperBound: ceiling, unit: "ms",
                           title: data.descriptor, language: data.language, showsSeconds: window.duration < 150,
                           networkEmptyText: data.t("ui.dashboard.noData"))
                .frame(height: 82)
                .accessibilityIdentifier("dashboard.network.latency-chart")
        }
    }

    private var trend: [DashboardTrendPoint] {
        var series = 0
        var last: Date?
        var result: [DashboardTrendPoint] = []
        for (index, point) in data.points.enumerated() {
            guard let ms = point.ms else { series += 1; continue }
            if let last {
                let stale = point.at.timeIntervalSince(last) > (data.session == nil ? 145 : 15)
                if point.beginsAfterGap ?? stale { series += 1 }
            }
            result.append(DashboardTrendPoint(at: point.at, value: ms, series: series, index: index))
            last = point.at
        }
        return result
    }
}

struct NetworkEvidenceFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var bytes: Data
    init(configuration: ReadConfiguration) throws { bytes = configuration.file.regularFileContents ?? Data() }
    init(bytes: Data) { self.bytes = bytes }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: bytes) }
}

extension NetworkQualityEvaluator.State {
    var localizedKey: String {
        switch self {
        case .reachable: "ui.path.reachable"
        case .limited: "ui.path.limited"
        case .offline: "ui.path.offline"
        case .checking: "ui.path.checking"
        case .unknown: "ui.path.unknown"
        case .refreshing: "ui.path.refreshing"
        case .paused: "ui.path.paused"
        case .recording: "ui.path.recording"
        case .last: "ui.path.recap"
        case .outage: "ui.path.outage"
        }
    }
}

extension NetworkQualityEvaluator.Advice {
    var localizedKey: String {
        switch self {
        case .reconnect: "ui.path.advice.reconnect"
        case .backend: "ui.path.advice.backend"
        case .udp: "ui.path.advice.udp"
        case .fx: "ui.path.advice.fx"
        case .interrupted: "ui.path.advice.interrupted"
        }
    }
}

extension PlayerReading.Role {
    var localizedKey: String {
        switch self {
        case .host: "ui.path.host"
        case .client: "ui.path.client"
        }
    }
}

extension NATBehaviorDetector.Comparison {
    var localizedKey: String {
        switch self {
        case .same: "ui.path.same"
        case .different: "ui.path.different"
        case .insufficient: "ui.path.insufficient"
        }
    }
}

extension NetworkEventKind {
    var localizedKey: String {
        switch self {
        case .offline: "ui.path.event.offline"
        case .online: "ui.path.event.online"
        case .route: "ui.path.event.route"
        case .mapping: "ui.path.event.mapping"
        case .service: "ui.path.event.service"
        case .manual: "ui.path.event.manual"
        case .rxStopped: "ui.path.event.rxStopped"
        case .rebuild: "ui.path.event.rebuild"
        case .fxInvalid: "ui.path.event.fxInvalid"
        case .targets: "ui.path.event.targets"
        case .steam: "ui.path.event.steam"
        case .wan: "ui.path.event.wan"
        case .session: "ui.path.event.session"
        }
    }
}

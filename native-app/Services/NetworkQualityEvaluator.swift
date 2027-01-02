import Foundation

enum NetworkQualityEvaluator {
    enum Level { case normal, warning, critical, unknown }
    enum State: String {
        case reachable, limited, offline, checking, unknown, refreshing, paused, recording, last, outage
        var level: Level {
            switch self {
            case .reachable: .normal
            case .limited: .warning
            case .offline, .outage: .critical
            default: .unknown
            }
        }
    }
    enum Advice: String { case reconnect, backend, udp, fx, interrupted }
    struct Assessment {
        var state: State
        var advice: Advice?
    }

    static func assess(host: HostNetworkSnapshot, service: GameServiceMonitor,
                       session: NetworkSession? = nil, paused: Bool = false) -> Assessment {
        if let session, session.end != nil {
            return session.interruptions > 0 ? Assessment(state: .outage, advice: .interrupted) : Assessment(state: .last)
        }
        if host.link == .offline { return .init(state: .offline, advice: .reconnect) }
        if session != nil { return .init(state: .recording) }
        if paused { return .init(state: .paused) }
        if host.udp.status == .failed { return .init(state: .limited, advice: .udp) }
        if service.repeatedFailure && (service.steam?.successful == true || host.paths.https == .passed) {
            return .init(state: .limited, advice: .backend)
        }
        if host.fx.udp.failedCheck && host.fx.backend.failedCheck && host.udp.status == .passed {
            return .init(state: .limited, advice: .fx)
        }
        if service.backend?.successful == true && host.udp.status == .passed { return .init(state: .reachable) }
        if service.staleAt != nil && service.backend == nil { return .init(state: .refreshing) }
        if service.backend == nil && (service.refreshing || host.udp.status == .checking || host.link == .unknown) {
            return .init(state: .checking)
        }
        return .init(state: .unknown)
    }
}

import Foundation
import Observation

/// The two in-memory producers keep their original limits. A task's diagnostic
/// record and the Core event log have separate retention and export policies.
@MainActor @Observable
final class SessionLogs {
    private(set) var session: [AppSessionLog] = []
    private(set) var runtime: [[String: JSONValue]] = []

    func append(_ entry: AppSessionLog) {
        session.append(entry)
        if session.count > 200 { session.removeFirst() }
    }

    func appendRuntime(_ event: [String: JSONValue]) {
        runtime.append(event)
        if runtime.count > 500 { runtime.removeFirst() }
    }
}

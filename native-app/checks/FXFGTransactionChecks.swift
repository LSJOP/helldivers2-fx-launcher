import Foundation
import Darwin

/// Isolated session fixtures. Legacy catalogues cannot select another payload.
@main @MainActor struct FXFGTransactionChecks {
    static func reject(_ action: () async throws -> Void) async {
        do { try await action(); preconditionFailure("Expected transaction rejection") } catch {}
    }
    static func verify(_ condition: Bool) { precondition(condition) }
    static func main() async throws {
        typealias C = FXFGComponent
        let fm = FileManager.default
        let sandbox = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: sandbox) }
        let root = sandbox.appendingPathComponent("stable")
        let reopened = try C.Store(root: root)
        let control = sandbox.appendingPathComponent("session")
        try C.initializeBoundControl(at: control)
        func fixtureLease() throws -> C.Lease {
            let lease = C.Lease(token: UUID().uuidString, version: C.bundledVersion, fxPath: "fixture", diskIdentity: "disk",
                                controlPath: control.path, supervisorPID: nil, created: Date())
            try JSONEncoder().encode([lease]).write(to: root.appendingPathComponent("leases.json"))
            return lease
        }
        await reject { _ = try C.Store(root: sandbox.appendingPathComponent("beta")) }
        for name in ["catalog.json", "selection.json", "transaction.json"] {
            try Data("untrusted".utf8).write(to: root.appendingPathComponent(name))
        }
        // An empty CLI bundle has no component, even if an old store exists.
        verify(try C.installedBundle() == nil)
        // Persisted instance survives a launcher re-open; on/off writes remain
        // local to that worker's private directory and stale status is refused.
        fputs("fixture: runtime control\n", stderr)
        let lease = try fixtureLease()
        try reopened.attach(lease.token, pid: getpid())
        let status: [String: Any] = ["schema": 1, "worker_pid": Int(getpid()), "updated_at": Date().timeIntervalSince1970,
            "worker_nonce": UUID().uuidString.lowercased(), "requested": true, "supported": true,
            "active": true, "state": "image_approximation_generation"]
        try JSONSerialization.data(withJSONObject: status).write(to: control.appendingPathComponent("status.json"))
        let again = try C.Store(root: root)
        let active = try again.active(fxPath: "fixture", diskIdentity: "disk")!
        let keys = C.SessionKeys()
        keys.bind("fixture", to: lease, digest: "first")
        verify(keys.key(for: active, digest: "first") == "fixture")
        verify(keys.key(for: active, digest: "other") == nil)
        verify(C.SessionKeys().key(for: active, digest: "first") == nil)
        let held = open(root.appendingPathComponent("transaction.lock").path, O_RDWR)
        verify(held >= 0 && flock(held, LOCK_EX | LOCK_NB) == 0)
        await reject { _ = try again.active(fxPath: "fixture", diskIdentity: "disk") }
        await reject { _ = try again.active(fxPath: "fixture", diskIdentity: "disk", witness: true) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.035) { close(held) }
        verify(try again.active(fxPath: "fixture", diskIdentity: "disk", witness: true) == active)
        let observation = try again.status(active)
        _ = try again.control(active, observed: observation, enabled: false)
        verify(try String(contentsOf: control.appendingPathComponent("enabled"), encoding: .utf8) == "0\n")
        await reject { _ = try again.control(active, observed: observation, enabled: true) }
        verify(try String(contentsOf: control.appendingPathComponent("enabled"), encoding: .utf8) == "0\n")
        // End a disabled session and start another game on the same worker.
        let domain = "StableSessionCheck." + UUID().uuidString
        let preferences = UserDefaults(suiteName: domain)!
        defer { preferences.removePersistentDomain(forName: domain) }
        let nonce = observation.worker_nonce
        try again.stopWitness(active, nonce: nonce)
        verify(!fm.fileExists(atPath: control.appendingPathComponent("intent.json").path))
        var idle = status
        idle["compare_mode"] = 0
        idle["requested"] = false
        idle["active"] = false
        idle["state"] = "disabled"
        try JSONSerialization.data(withJSONObject: idle).write(to: control.appendingPathComponent("status.json"))
        let idleObservation = try again.status(active)
        _ = try again.control(active, observed: idleObservation, enabled: false)
        await reject { _ = try again.control(active, observed: idleObservation, enabled: true,
                                             origin: .bootstrap, defaults: preferences) }
        C.setRequested(true, defaults: preferences)
        _ = try again.control(active, observed: idleObservation, enabled: true, origin: .bootstrap, defaults: preferences)
        verify(try again.wantsAdmission(active, nonce: nonce))
        verify(try String(contentsOf: control.appendingPathComponent("enabled"), encoding: .utf8) == "0\n")
        C.setRequested(false, defaults: preferences)
        _ = try again.control(active, observed: idleObservation, enabled: false)
        await reject { _ = try again.control(active, observed: idleObservation, enabled: true,
                                             origin: .bootstrap, defaults: preferences) }
        await reject { _ = try again.control(active, observed: idleObservation, enabled: true,
                                             origin: .deferred, defaults: preferences) }
        verify(try !again.wantsAdmission(active, nonce: nonce))
        let boot = UUID().uuidString, digest = String(repeating: "a", count: 64)
        let tag = String(repeating: "b", count: 64)
        let sample: [String: Any] = ["schema":1, "pid":23, "start":456, "xid":7, "hwnd":8,
                                     "sequence":1, "boot":boot, "sha256":digest, "tag":tag]
        let layer: [String: Any] = ["layer":12, "hwnd":8, "session_attach_tag":tag,
                                    "visible":true, "foreground":true, "drawable_width":1920, "drawable_height":1080]
        func witness(_ sample: [String:Any], _ layers: [[String:Any]]) throws {
            var snap = status
            snap["wmtr_session_receipts"] = ["sequence":42, "loss":0, "layers":layers]
            try JSONSerialization.data(withJSONObject: snap).write(to: control.appendingPathComponent("status.json"))
            try again.admitGuestWitness(JSONSerialization.data(withJSONObject: ["pid":23, "start":456, "proof":sample]), lease: active,
                                        status: observation, boot: boot, digest: digest)
        }
        let target = control.appendingPathComponent("target.json")
        try witness(sample, [layer])
        let claim = try JSONSerialization.jsonObject(with: Data(contentsOf: target)) as! [String:Any]
        verify(claim.count == 6 && claim["session_attach_tag"] as? String == tag && claim["receipt_sequence"] as? Int == 42)
        verify(try fm.attributesOfItem(atPath: target.path)[.posixPermissions] as? Int == 0o600)
        await reject { try witness([:], [layer]) }
        verify(!fm.fileExists(atPath: target.path))
        await reject { try witness(sample, [layer, layer]) }
        for key in ["boot", "sha256", "tag"] {
            var wrong = sample; wrong[key] = "stale"
            await reject { try witness(wrong, [layer]) }
        }
        for key in ["pid", "start"] {
            var changed = sample
            changed[key] = 999
            do { try witness(changed, [layer]); fatalError("foreign lifetime accepted") }
            catch C.Store.Refusal.process {}
        }
        var wrong = layer; wrong["drawable_height"] = 720
        await reject { try witness(sample, [wrong]) }
        var admitted = status; admitted["target_admitted"] = true
        try JSONSerialization.data(withJSONObject: admitted).write(to: control.appendingPathComponent("status.json"))
        let admittedObservation = try again.status(active)
        let qualityFile = control.appendingPathComponent("quality")
        verify(try String(contentsOf: qualityFile, encoding: .utf8) == "0\n")
        await reject { _ = try again.control(active, observed: admittedObservation, enabled: true) }
        admitted["compare_mode"] = 1
        try JSONSerialization.data(withJSONObject: admitted).write(to: control.appendingPathComponent("status.json"))
        await reject { _ = try again.control(active, observed: admittedObservation, enabled: true) }
        // A stale experimental flag must never reach the new worker.
        try Data("1\n".utf8).write(to: qualityFile, options: .atomic)
        admitted["compare_mode"] = 0
        admitted["requested"] = false
        admitted["active"] = false
        admitted["state"] = "disabled"
        try JSONSerialization.data(withJSONObject: admitted).write(to: control.appendingPathComponent("status.json"))
        _ = try again.control(active, observed: admittedObservation, enabled: true)
        verify(try String(contentsOf: qualityFile, encoding: .utf8) == "0\n")
        verify(try String(contentsOf: control.appendingPathComponent("enabled"), encoding: .utf8) == "1\n")
        admitted["compare_mode"] = 1
        admitted["requested"] = true
        admitted["active"] = true
        admitted["state"] = "image_approximation_generation"
        try JSONSerialization.data(withJSONObject: admitted).write(to: control.appendingPathComponent("status.json"))
        verify(try again.status(active).quality == true)
        await reject { _ = try again.control(active, observed: admittedObservation, enabled: true) }
        _ = try again.control(active, observed: admittedObservation, enabled: false)
        verify(try String(contentsOf: qualityFile, encoding: .utf8) == "0\n")
        admitted["compare_mode"] = 2
        try JSONSerialization.data(withJSONObject: admitted).write(to: control.appendingPathComponent("status.json"))
        verify(try again.status(active).quality == nil)
        admitted["target_admitted"] = false
        try JSONSerialization.data(withJSONObject: admitted).write(to: control.appendingPathComponent("status.json"))
        _ = try again.control(active, observed: admittedObservation, enabled: false)
        verify(try String(contentsOf: control.appendingPathComponent("enabled"), encoding: .utf8) == "0\n")
        var changedWorker = admitted
        changedWorker["target_admitted"] = true
        // A new worker incarnation can reuse the same PID and a fresh status.
        changedWorker["worker_nonce"] = UUID().uuidString.lowercased()
        try JSONSerialization.data(withJSONObject: changedWorker).write(to: control.appendingPathComponent("status.json"))
        await reject { _ = try again.control(active, observed: admittedObservation, enabled: true) }
        verify(try String(contentsOf: control.appendingPathComponent("enabled"), encoding: .utf8) == "0\n")
        try JSONSerialization.data(withJSONObject: admitted).write(to: control.appendingPathComponent("status.json"))
        try reopened.retireIdle(fxPath: "fixture", diskIdentity: "disk")
        await reject { _ = try again.control(active, observed: admittedObservation, enabled: false) }
        let replacement = try fixtureLease()
        try again.attach(replacement.token, pid: getpid())
        let replacementLease = try again.active(fxPath: "fixture", diskIdentity: "disk")!
        verify(keys.key(for: replacementLease, digest: "first") == nil)
        keys.bind("new", to: replacementLease, digest: "first")
        verify(keys.key(for: active, digest: "first") == nil)
        verify(keys.key(for: replacementLease, digest: "first") == "new")
        var stale = status; stale["updated_at"] = 0.0
        try JSONSerialization.data(withJSONObject: stale).write(to: control.appendingPathComponent("status.json"))
        await reject { _ = try again.control(replacementLease, observed: admittedObservation, enabled: false) }
        verify(try Data(contentsOf: root.appendingPathComponent("catalog.json")) == Data("untrusted".utf8))
        print("Isolated store, lease, real-window binding, stale callbacks and dynamic control checked")
    }
}

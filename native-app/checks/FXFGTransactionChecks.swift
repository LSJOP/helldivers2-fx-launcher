import Foundation
import CryptoKit
import Darwin

/// Isolated protocol fixtures only. Test bytes are never loaded as a WMTR or
/// represented as an owner-certified component; no production key is generated.
@main @MainActor struct FXFGTransactionChecks {
    enum Injected: Error { case interruption, network }
    static func reject(_ action: () async throws -> Void) async {
        do { try await action(); preconditionFailure("Expected transaction rejection") } catch {}
    }
    static func verify(_ condition: Bool) { precondition(condition) }
    static func main() async throws {
        typealias C = FXFGComponent
        let args = CommandLine.arguments
        if args.count == 6, args[1] == "--reserve-fixture" {
            let root = URL(fileURLWithPath: args[2])
            let publicKey = Data(base64Encoded: args[3])!
            let store = try C.Store(root: root, trust: .init(key: publicKey, channel: "beta"))
            let lease = try store.reserve(version: "1.0.0", fxPath: "fixture", diskIdentity: "disk", control: URL(fileURLWithPath: args[5]))
            try store.attach(lease.token, pid: Int32(args[4])!)
            return // launcher fixture exits; its leased worker must remain protected
        }
        if args.count == 3, args[1] == "--hold-lock" {
            let fd = open(URL(fileURLWithPath: args[2]).appendingPathComponent("transaction.lock").path, O_RDWR)
            precondition(fd >= 0 && flock(fd, LOCK_EX) == 0)
            defer { close(fd) }
            try FileHandle.standardOutput.write(contentsOf: Data("locked\n".utf8))
            sleep(3)
            return
        }
        let fm = FileManager.default
        let sandbox = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("FXFG-transaction-check-" + UUID().uuidString)
        try fm.createDirectory(at: sandbox, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: sandbox) }
        let root = sandbox.appendingPathComponent("beta")
        let key = Curve25519.Signing.PrivateKey()
        let trust = C.Trust(key: key.publicKey.rawRepresentation, channel: "beta")
        fputs("fixture: store creation\n", stderr)
        let store = try C.Store(root: root, trust: trust)
        let payload = Data("isolated-transaction-fixture-never-executed".utf8)
        let host = C.Host(fxVersion: "fixture", fxBuild: "1", fxGitCommit: "0123456789", officialWMTRSHA256: String(repeating: "0", count: 64), macOS: "26.0", architecture: "arm64", protonMode: "fixture", graphicsMode: "dx11-dxmt", wmtrABI: 1, metalFXSupported: true)
        func manifest(_ version: String, paths: [String] = ["libwmtr_host.dylib", "FXFGInputs.metallib"],
                      fxGitCommit: String = "0123456789", renderExtent: C.RenderExtent? = nil) -> C.Manifest {
            C.Manifest(schema: 1, version: version, channel: "beta", sourceCommit: String(repeating: "0", count: 40), fxVersion: "fixture", fxBuild: "1", fxGitCommit: fxGitCommit, officialWMTRSHA256: String(repeating: "0", count: 64), wmtrABI: 1, minimumMacOS: "26.0", architecture: "arm64", protonMode: "fixture", graphicsMode: "dx11-dxmt", controlSchema: 1,
                acceptance: .init(realGame: true, p0Fixed: true, fiveMinutes: true, targetWindow: true, basicQuality: true, dynamicControl: true, safeFallback: true, officialRestore: true, launcherIndependent: true),
                files: paths.map { .init(path: $0, sha256: C.digest(payload), bytes: Int64(payload.count)) },
                payloadBaseURL: URL(string: "https://github.com/owner/fixture/"), renderExtent: renderExtent)
        }
        func signed(_ revision: Int, _ version: String?, revoked: [String] = [],
                    paths: [String] = ["libwmtr_host.dylib", "FXFGInputs.metallib"],
                    renderExtent: C.RenderExtent? = nil) throws -> C.SignedFeed {
            let feed = C.Feed(schema: 1, revision: revision, channel: "beta", expires: Date().addingTimeInterval(3600), revoked: revoked, component: version.map { manifest($0, paths: paths, renderExtent: renderExtent) })
            let bytes = try JSONEncoder().encode(feed)
            return .init(bytes: bytes, signature: try key.signature(for: bytes))
        }
        let canonical = URL(string: "https://raw.githubusercontent.com/owner/repository/commit/component.json")!
        precondition(C.Store.trustedDownloadURL(canonical))
        precondition(!C.Store.trustedDownloadURL(URL(string: "http://raw.githubusercontent.com/component.json")!))
        precondition(!C.Store.trustedDownloadURL(URL(string: "https://raw.githubusercontent.com.example.org/component.json")!))
        precondition(!C.Store.trustedDownloadURL(URL(string: "https://raw.githubusercontent.com:444/component.json")!))
        let noRedirect = C.Store.NoRedirect()
        let task = URLSession.shared.dataTask(with: canonical)
        defer { task.cancel() }
        let redirect = HTTPURLResponse(url: canonical, statusCode: 307, httpVersion: nil,
                                       headerFields: ["Location": "https://example.org/other"])!
        for target in [URL(string: "https://example.org/other")!, canonical.appendingPathComponent("other")] {
            let result = await noRedirect.urlSession(URLSession.shared, task: task,
                willPerformHTTPRedirection: redirect, newRequest: URLRequest(url: target))
            precondition(result == nil)
        }
        let fetch: C.Store.Fetch = { _, _ in payload }
        verify(!C.compatible(manifest("1.0.0", fxGitCommit: "9876543210"), host: host))
        fputs("fixture: signed Guest pairing contract\n", stderr)
        let companionVersion = "0.1.0-beta.1"
        let paths = ["libwmtr_host.dylib", "FXFGInputs.metallib", C.guestDeploymentManifest]
            + C.requiredGuestFiles.sorted()
        let h = C.digest(payload)
        func guest(baseTool: String = "fixture", deployment: String? = nil) -> C.GuestRuntime {
            .init(schema: 1, windowProtocol: 1, wineMetalSlots: 147,
                  componentVersion: companionVersion, baseTool: baseTool,
                  wineMetalPESHA256: h, wineMetalELFSHA256: h,
                  deploymentManifestSHA256: deployment ?? h, productionWindowEvidenceSHA256: h)
        }
        var paired = manifest(companionVersion, paths: paths, renderExtent: .beta1080p)
        await reject { try C.requireProductionGuest(paired) }
        paired.guestRuntime = guest(baseTool: "different-tool")
        await reject { try C.requireProductionGuest(paired) }
        paired.guestRuntime = guest(deployment: String(repeating: "0", count: 64))
        await reject { try C.requireProductionGuest(paired) }
        paired.guestRuntime = guest()
        try C.requireProductionGuest(paired)
        await reject { try C.requireCompatibleBeta(paired) }
        func checkGuestDeployment(files: [String: String], base: String = "fixture",
                                  wineMetal: String? = nil, corrupt: Bool = false) throws {
            let typed = C.GuestDeployment(schema: 1, windowProtocol: 1, wineMetalSlots: 147,
                componentVersion: companionVersion, baseTool: base, wineMetalPESHA256: wineMetal ?? h,
                wineMetalELFSHA256: h, files: files)
            let data = try JSONEncoder().encode(typed)
            let receiptEntry = C.File(path: C.guestDeploymentManifest, sha256: C.digest(data), bytes: Int64(data.count))
            let description = manifest(companionVersion, paths: paths)
            let candidate = C.Manifest(schema: description.schema, version: description.version, channel: description.channel,
                sourceCommit: description.sourceCommit, fxVersion: description.fxVersion, fxBuild: description.fxBuild,
                fxGitCommit: description.fxGitCommit, officialWMTRSHA256: description.officialWMTRSHA256,
                wmtrABI: description.wmtrABI, minimumMacOS: description.minimumMacOS, architecture: description.architecture,
                protonMode: description.protonMode, graphicsMode: description.graphicsMode, controlSchema: description.controlSchema,
                acceptance: description.acceptance, files: description.files.map { $0.path == receiptEntry.path ? receiptEntry : $0 },
                renderExtent: .beta1080p, guestRuntime: guest(deployment: receiptEntry.sha256))
            let received = try C.decodeGuestDeployment(corrupt ? data + Data([0]) : data, manifest: candidate)
            verify(received == typed)
        }
        let roles = Dictionary(uniqueKeysWithValues: C.requiredGuestFiles.map { (String($0.dropFirst("Guest/".count)), h) })
        try checkGuestDeployment(files: roles)
        await reject { try checkGuestDeployment(files: roles, base: "different-tool") }
        await reject { try checkGuestDeployment(files: roles, wineMetal: String(repeating: "1", count: 64)) }
        await reject { try checkGuestDeployment(files: roles, corrupt: true) }
        var extraRole = roles
        extraRole["../steamapps/foreign"] = h
        await reject { try checkGuestDeployment(files: extraRole) }
        await reject { try checkGuestDeployment(files: [:]) }
        fputs("fixture: Host readiness cannot substitute for Guest preparation\n", stderr)
        let officialStore = try C.Store(root: sandbox.appendingPathComponent("official/beta"),
            trust: .init(key: C.productionPublicKey!, channel: "beta"))
        verify(try officialStore.reserveSelected(host: host, fxPath: "fixture", diskIdentity: "disk",
                                                 control: sandbox.appendingPathComponent("unused")) == nil)
        let prepared = C.GuestBootPreparation(fxPath: "fixture", diskIdentity: "disk", baseTool: "fixture",
            version: companionVersion, deploymentSHA256: h, deployedFiles: roles)
        verify(prepared.matches(paired, fxPath: "fixture", diskIdentity: "disk"))
        verify(!prepared.matches(paired, fxPath: "other", diskIdentity: "disk"))
        verify(!prepared.matches(paired, fxPath: "fixture", diskIdentity: "other"))
        let partial = C.GuestBootPreparation(fxPath: "fixture", diskIdentity: "disk", baseTool: "fixture",
            version: companionVersion, deploymentSHA256: h, deployedFiles: [:])
        verify(!partial.matches(paired, fxPath: "fixture", diskIdentity: "disk"))
        var illegalVendorPayload = manifest(companionVersion, paths: paths + ["Guest/x86_64-unix/winemetal.so"])
        illegalVendorPayload.guestRuntime = guest()
        await reject { try C.requireProductionGuest(illegalVendorPayload) }
        verify(try store.selected(host: host) == nil)
        let one = try signed(1, "1.0.0"); try store.accept(one)
        fputs("fixture: first install\n", stderr)
        try await store.downloadAndInstall(one, host: host, fetch: fetch)
        verify(try store.selected(host: host)?.1.version == "1.0.0")
        let installedLibrary = root.appendingPathComponent("versions/1.0.0/libwmtr_host.dylib").path
        verify(try store.compatibleVersion("1.0.0", libraryPath: installedLibrary, host: host))
        verify(try !store.compatibleVersion("1.0.0", libraryPath: "/wrong/libwmtr_host.dylib", host: host))
        // An incompatible environment cannot select the installed runtime
        // or mutate selection for the original, compatible environment.
        let mismatches: [(String, Any)] = [("fxVersion", "other"), ("fxBuild", "2"),
                ("fxGitCommit", "9876543210"), ("protonMode", "other"),
                ("graphicsMode", "dx12"), ("architecture", "x86_64"),
                ("macOS", "25.0"), ("wmtrABI", 2), ("metalFXSupported", false)]
        for (field, replacement) in mismatches {
            var values = try JSONSerialization.jsonObject(with: JSONEncoder().encode(host)) as! [String: Any]
            values[field] = replacement
            let incompatible = try JSONDecoder().decode(C.Host.self, from: JSONSerialization.data(withJSONObject: values))
            verify(try store.selected(host: incompatible) == nil)
        }
        verify(try store.selected(host: host)?.1.version == "1.0.0")
        fputs("fixture: failure transactions\n", stderr)
        try await store.downloadAndInstall(one, host: host, fetch: { _, _ in preconditionFailure("must reuse verified installed version") })
        // A correctly signed but incomplete payload must not enter the catalog,
        // move its revision floor, or replace a working selected component.
        for paths in [["libwmtr_host.dylib"], ["FXFGInputs.metallib"]] {
            let incomplete = try signed(99, "1.0.9", paths: paths)
            do {
                try store.accept(incomplete)
                preconditionFailure("Accepted a signed but incomplete runtime")
            } catch C.Failure.manifest {}
            verify(try store.selected(host: host)?.1.version == "1.0.0")
        }
        let divergent = try signed(1, "1.0.9")
        await reject { try store.accept(divergent) }
        // A valid signature for a different manifest is not catalog admission.
        await reject { try await store.downloadAndInstall(divergent, host: host, fetch: fetch) }
        verify(try store.selected(host: host)?.1.version == "1.0.0")
        let zeroStore = try C.Store(root: sandbox.appendingPathComponent("zero/beta"), trust: trust)
        let zero = try signed(0, nil)
        try zeroStore.accept(zero)
        try zeroStore.accept(zero)
        await reject { try zeroStore.accept(signed(0, "1.0.9")) }
        let two = try signed(2, "1.0.1"); try store.accept(two)
        await reject { try await store.downloadAndInstall(two, host: host, fetch: { _, _ in throw Injected.network }) }
        await reject { try await store.downloadAndInstall(two, host: host, fetch: { _, _ in Data([0]) }) }
        await reject { try await store.downloadAndInstall(two, host: host, fetch: { _, _ in throw CancellationError() }) }
        await reject { try await store.downloadAndInstall(two, host: host, fetch: fetch, beforeActivation: { throw Injected.interruption }) }
        verify(try store.selected(host: host)?.1.version == "1.0.0")
        precondition(!fm.fileExists(atPath: root.appendingPathComponent("versions/1.0.1").path))
        // Simulate process death between rename and pointer commit. Constructor
        // recovers only a signature/inventory-proven orphan owned by its journal.
        let orphan = root.appendingPathComponent("versions/1.0.1")
        try fm.createDirectory(at: orphan, withIntermediateDirectories: false)
        for name in ["libwmtr_host.dylib", "FXFGInputs.metallib"] { try payload.write(to: orphan.appendingPathComponent(name)) }
        try JSONEncoder().encode(two).write(to: root.appendingPathComponent("transaction.json"))
        fputs("fixture: journal recovery\n", stderr)
        let reopened = try C.Store(root: root, trust: trust)
        precondition(!fm.fileExists(atPath: orphan.path))
        let child = Process(); child.executableURL = URL(fileURLWithPath: "/bin/sleep"); child.arguments = ["30"]
        try child.run(); defer { if child.isRunning { child.terminate(); child.waitUntilExit() } }
        let control = root.appendingPathComponent("control")
        try C.initializeBoundControl(at: control)
        verify(try String(contentsOf: control.appendingPathComponent("enabled"), encoding: .utf8) == "0\n")
        verify(!fm.fileExists(atPath: control.appendingPathComponent("target.json").path))
        await reject { try C.initializeBoundControl(at: control) }
        let owner = Process(); owner.executableURL = URL(fileURLWithPath: args[0])
        owner.arguments = ["--reserve-fixture", root.path, trust.key.base64EncodedString(), String(child.processIdentifier), control.path]
        try owner.run(); owner.waitUntilExit()
        precondition(owner.terminationStatus == 0 && child.isRunning)
        verify(try reopened.active(fxPath: "fixture", diskIdentity: "disk")?.supervisorPID == child.processIdentifier)
        let lockHolder = Process(); lockHolder.executableURL = URL(fileURLWithPath: args[0])
        lockHolder.arguments = ["--hold-lock", root.path]
        let ready = Pipe(); lockHolder.standardOutput = ready
        try lockHolder.run()
        precondition(ready.fileHandleForReading.readData(ofLength: 7) == Data("locked\n".utf8))
        let future = try signed(99, "1.0.99")
        do {
            _ = try reopened.accept(future)
            preconditionFailure("Reported an accepted revision without committing the catalog")
        } catch C.Failure.busy {}
        lockHolder.terminate(); lockHolder.waitUntilExit()
        verify(try reopened.accept(two).revision == 2)
        try await reopened.downloadAndInstall(two, host: host, fetch: fetch)
        fputs("fixture: lease retention\n", stderr)
        let three = try signed(3, "1.0.2"); try reopened.accept(three)
        try await reopened.downloadAndInstall(three, host: host, fetch: fetch)
        try reopened.cleanup()
        precondition(fm.fileExists(atPath: root.appendingPathComponent("versions/1.0.0").path))
        child.terminate(); child.waitUntilExit(); try reopened.cleanup()
        precondition(!fm.fileExists(atPath: root.appendingPathComponent("versions/1.0.0").path))
        precondition(fm.fileExists(atPath: root.appendingPathComponent("versions/1.0.1").path))
        fputs("fixture: withdrawal\n", stderr)
        let withdrawn = try signed(4, nil, revoked: ["1.0.2"]); try reopened.accept(withdrawn)
        verify(try reopened.selected(host: host)?.1.version == "1.0.1")
        await reject { try reopened.accept(one) }
        // Persisted instance survives a launcher re-open; on/off writes remain
        // local to that worker's private directory and stale status is refused.
        fputs("fixture: runtime control\n", stderr)
        let lease = try reopened.reserve(version: "1.0.1", fxPath: "fixture", diskIdentity: "disk", control: control)
        try reopened.attach(lease.token, pid: getpid())
        let status: [String: Any] = ["schema": 1, "worker_pid": Int(getpid()), "updated_at": Date().timeIntervalSince1970,
            "worker_nonce": UUID().uuidString.lowercased(), "requested": true, "supported": true,
            "active": true, "state": "image_approximation_generation"]
        try JSONSerialization.data(withJSONObject: status).write(to: control.appendingPathComponent("status.json"))
        let again = try C.Store(root: root, trust: trust)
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
        await reject { _ = try again.control(active, observed: admittedObservation, enabled: true, quality: true) }
        admitted["compare_mode"] = 0
        try JSONSerialization.data(withJSONObject: admitted).write(to: control.appendingPathComponent("status.json"))
        await reject { _ = try again.control(active, observed: admittedObservation, enabled: true, quality: true) }
        admitted["requested"] = false
        admitted["active"] = false
        admitted["state"] = "disabled"
        try JSONSerialization.data(withJSONObject: admitted).write(to: control.appendingPathComponent("status.json"))
        _ = try again.control(active, observed: admittedObservation, enabled: true, quality: true)
        verify(try String(contentsOf: qualityFile, encoding: .utf8) == "1\n")
        verify(try String(contentsOf: control.appendingPathComponent("enabled"), encoding: .utf8) == "1\n")
        admitted["compare_mode"] = 1
        admitted["requested"] = true
        admitted["active"] = true
        admitted["state"] = "image_approximation_generation"
        try JSONSerialization.data(withJSONObject: admitted).write(to: control.appendingPathComponent("status.json"))
        verify(try again.status(active).quality == true)
        _ = try again.control(active, observed: admittedObservation, enabled: false)
        verify(try String(contentsOf: qualityFile, encoding: .utf8) == "1\n")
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
        let replacement = try again.reserve(version: "1.0.1", fxPath: "fixture", diskIdentity: "disk", control: control)
        try again.attach(replacement.token, pid: getpid())
        let replacementLease = try again.active(fxPath: "fixture", diskIdentity: "disk")!
        verify(keys.key(for: replacementLease, digest: "first") == nil)
        keys.bind("new", to: replacementLease, digest: "first")
        verify(keys.key(for: active, digest: "first") == nil)
        verify(keys.key(for: replacementLease, digest: "first") == "new")
        var stale = status; stale["updated_at"] = 0.0
        try JSONSerialization.data(withJSONObject: stale).write(to: control.appendingPathComponent("status.json"))
        await reject { _ = try again.control(replacementLease, observed: admittedObservation, enabled: false) }
        let race = try C.Store(root: sandbox.appendingPathComponent("race/beta"), trust: trust)
        try race.accept(two)
        let revokedDuringDownload = try signed(3, nil, revoked: ["1.0.1"])
        await reject {
            try await race.downloadAndInstall(two, host: host, fetch: { _, _ in
                try race.accept(revokedDuringDownload); return payload
            })
        }
        verify(try race.selected(host: host) == nil)
        let bundle = sandbox.appendingPathComponent("Bundled")
        let bundledPayload = bundle.appendingPathComponent("payload")
        try fm.createDirectory(at: bundledPayload, withIntermediateDirectories: true)
        for name in ["libwmtr_host.dylib", "FXFGInputs.metallib"] { try payload.write(to: bundledPayload.appendingPathComponent(name)) }
        let receipt = bundle.appendingPathComponent("receipt.json")
        let signedExtent = try signed(1, "1.0.0", renderExtent: .beta1080p)
        let rawReceipt = try JSONEncoder().encode(signedExtent)
        try rawReceipt.write(to: receipt)
        let verifiedBundle = try C.verifyBundledReceipt(at: bundle, trust: trust)
        verify(verifiedBundle.receiptSHA256 == C.digest(rawReceipt))
        verify(verifiedBundle.manifest.renderExtent == .beta1080p)
        // The declared bundle fields are never accepted in place of the signed envelope.
        var tamperedReceipt = signedExtent.bytes
        tamperedReceipt.append(32)
        try JSONEncoder().encode(C.SignedFeed(bytes: tamperedReceipt, signature: signedExtent.signature)).write(to: receipt)
        await reject { _ = try C.verifyBundledReceipt(at: bundle, trust: trust) }
        try JSONEncoder().encode(signed(2, "1.0.0", revoked: ["1.0.0"])).write(to: receipt)
        await reject { _ = try C.verifyBundledReceipt(at: bundle, trust: trust) }
        try rawReceipt.write(to: receipt)
        await reject { _ = try C.verifyBundledReceipt(at: bundle, trust: .init(key: trust.key, channel: "stable")) }
        await reject { _ = try C.verifyBundledReceipt(at: bundle, trust: trust, now: Date().addingTimeInterval(7200)) }
        let extra = bundle.appendingPathComponent("public-key.txt")
        try payload.write(to: extra)
        await reject { _ = try C.verifyBundledReceipt(at: bundle, trust: trust) }
        try fm.removeItem(at: extra)
        let bundledInputs = bundledPayload.appendingPathComponent("FXFGInputs.metallib")
        try Data("tamper".utf8).write(to: bundledInputs)
        await reject { _ = try C.verifyBundledReceipt(at: bundle, trust: trust) }
        try payload.write(to: bundledInputs)
        try fm.removeItem(at: receipt)
        let external = sandbox.appendingPathComponent("external-receipt.json")
        try rawReceipt.write(to: external)
        try fm.createSymbolicLink(at: receipt, withDestinationURL: external)
        await reject { _ = try C.verifyBundledReceipt(at: bundle, trust: trust) }
        try fm.removeItem(at: receipt)
        try rawReceipt.write(to: receipt)
        let bundledRoot = sandbox.appendingPathComponent("bundled-test/beta")
        let bundledStore = try C.Store(root: bundledRoot, trust: trust, bundled: bundle)
        let bundledLibrary = bundledPayload.appendingPathComponent("libwmtr_host.dylib").path
        verify(try !bundledStore.compatibleVersion("1.0.0", libraryPath: bundledLibrary, host: host))
        let bundledLease = try bundledStore.reserveSelected(host: host, fxPath: "fixture", diskIdentity: "bundled", control: control)!.2
        verify(bundledLease.libraryPath == bundledLibrary)
        let bundledReopened = try C.Store(root: bundledRoot, trust: trust, bundled: bundle)
        verify(try bundledReopened.compatibleVersion(bundledLease.version, libraryPath: bundledLibrary, host: host))
        verify(try !bundledReopened.compatibleVersion("1.0.0", libraryPath: "/wrong/libwmtr_host.dylib", host: host))
        verify(try !bundledReopened.compatibleVersion("1.0.1", libraryPath: bundledLibrary, host: host))
        try bundledReopened.accept(try signed(2, nil, revoked: ["1.0.0"]))
        verify(try !bundledReopened.compatibleVersion("1.0.0", libraryPath: bundledLibrary, host: host))
        verify(try bundledReopened.selected(host: host) == nil)
        // Losing the catalog must not undo a persisted withdrawal floor.
        let lostRoot = sandbox.appendingPathComponent("lost/beta")
        let floor = C.Trust(key: trust.key, channel: "beta", minimumRevision: 2)
        let lost = try C.Store(root: lostRoot, trust: floor, bundled: bundle)
        await reject { try lost.accept(one) }
        verify(try lost.selected(host: host) == nil)
        let catalog = lostRoot.appendingPathComponent("catalog.json")
        verify(!fm.fileExists(atPath: catalog.path))
        try lost.accept(withdrawn)
        verify(try lost.selected(host: host)?.1.version == "1.0.0")
        try Data("partial".utf8).write(to: catalog)
        await reject { try lost.accept(two) }
        verify(try Data(contentsOf: catalog) == Data("partial".utf8))
        let stableRoot = sandbox.appendingPathComponent("stable")
        let stable = try C.Store(root: stableRoot, trust: .init(key: trust.key, channel: "stable"))
        await reject { try stable.accept(three) }
        precondition(C.productionPublicKey != trust.key)
        print("FXFG transactions: download/hash failure, interruption recovery, leases, retention, withdrawal fallback, channel isolation, reattachment and dynamic file control passed; actual FX/MetalFX NOT_TESTED")
    }
}

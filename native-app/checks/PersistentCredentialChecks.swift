import Foundation
import CryptoKit
import Darwin

private final class RetryStore: SavedCredentialStore {
    var attempts: [CredentialKind: Int] = [:]
    func load(scope: String, kind: CredentialKind) throws -> String? {
        attempts[kind, default: 0] += 1
        if kind == .ssh && attempts[kind] == 1 { throw LocalCredentialStoreError.io }
        return kind == .ssh ? "saved-ssh" : "saved-sudo"
    }
    func save(_ secret: String, scope: String, kind: CredentialKind) throws {}
    func remove(scope: String, kind: CredentialKind) throws {}
}

@main struct PersistentCredentialChecks {
 @MainActor static func main() async throws {
    let fixture = "fixture-encrypted-persistence-value"
    if CommandLine.arguments.count == 3, CommandLine.arguments[1].hasPrefix("--child-") {
        let store = LocalCredentialStore(root: URL(fileURLWithPath: CommandLine.arguments[2]))
        do {
            if CommandLine.arguments[1] == "--child-write" { try store.save(fixture, scope: "child-target", kind: .ssh) }
            else { guard try store.load(scope: "child-target", kind: .ssh) == fixture else { exit(2) } }
            exit(0)
        } catch { exit(3) }
    }
    var count = 0
    func check(_ value: @autoclosure () throws -> Bool, _ name: String) throws {
        guard try value() else { throw NSError(domain: "PersistentCredentialCheck", code: count + 1, userInfo: [NSLocalizedDescriptionKey:name]) }
        count += 1; print("PASS " + name)
    }
    func fails(_ name: String, _ action: () throws -> Void) throws {
        do { try action() } catch { try check(true, name); return }
        try check(false, name)
    }
    var startup = StartupGameObservationAttempt(root: "/selected/FX.app", fxFile: "known-file")
    try check(!startup.take(selectedRoot: "/foreign/FX.app", selectedFile: "known-file"),
              "startup reauthentication cannot target a different selected app")
    try check(!startup.take(selectedRoot: "/selected/FX.app", selectedFile: "replaced-file"),
              "same app path with a different file identity does not authorize startup observation")
    try check(startup.take(selectedRoot: "/selected/FX.app", selectedFile: "known-file"),
              "one startup attempt for the original app identity")
    try check(!startup.take(selectedRoot: "/selected/FX.app", selectedFile: "known-file"),
              "startup failure cannot resubmit authentication")
    try check(!startup.matches(selectedRoot: "/foreign/FX.app", selectedFile: "known-file"),
              "ignore startup success completed after a selection change")
    let retryStore = RetryStore()
    let retryManager = SessionCredentialManager(store: retryStore)
    await retryManager.prepare(for: "retry-process", savedTarget: "retry-target")
    try check(retryManager.storageIssue && retryManager.isEmpty, "canonical password load error remains visible")
    await retryManager.prepare(for: "retry-process", savedTarget: "retry-target")
    try check(retryManager.password == "saved-ssh" && !retryManager.storageIssue && retryStore.attempts[.sudo] == nil, "failed load retries without reading the legacy sudo entry")
    let manualStore = RetryStore()
    let manualManager = SessionCredentialManager(store: manualStore)
    await manualManager.prepare(for: "manual-process", savedTarget: "manual-target")
    manualManager.password = "fixture-invalid-manual-input"
    await manualManager.prepare(for: "manual-process", savedTarget: "manual-target")
    try check(manualManager.password == "fixture-invalid-manual-input", "retry never overwrites manual input")
    let root = URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent("hd2-saved-credentials-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions:0o700])
    defer { try? FileManager.default.removeItem(at:root) }
    let folder = root.appendingPathComponent("credentials")
    let store = LocalCredentialStore(root:folder)
    let modeStore = LocalCredentialStore(root: root.appendingPathComponent("modes"))
    let automatic = SessionCredentialManager(store: modeStore)
    try modeStore.save(fixture + "-manual", scope: "image-with-manual", kind: .ssh)
    try check(automatic.savedSSHForReadOnlyObservation(scope: "image-with-manual") == fixture + "-manual",
              "startup observation loads only an encrypted credential from the exact scope")
    try check(automatic.savedSSHForReadOnlyObservation(scope: "different-image") == nil &&
              automatic.isEmpty && automatic.source == .none && !automatic.reusable(.ssh),
              "startup lookup neither inherits a secret nor marks the live credential verified")
    await automatic.prepare(for: "selected-fx-first-boot", savedTarget: "image-with-manual", restoreManual: false)
    try check(!automatic.shouldFetchOfficial(for: "selected-fx-first-boot") && automatic.password == fixture + "-manual",
              "automatic mode restores a cached password before attempting the provider")
    await automatic.authenticated(.ssh, value: fixture + "-manual", target: "selected-fx-first-boot")
    await automatic.prepare(for: "same-disk-new-fx-build", savedTarget: "image-with-manual", restoreManual: false)
    try check(automatic.password == fixture + "-manual" && !automatic.reusable(.ssh),
              "same disk across FX changes retains the secret but revokes the live authorization")
    try check(!automatic.beginOfficialRefresh(afterRejectionOf: .ssh, for: "wrong-target"), "foreign rejection cannot refresh")
    try check(automatic.beginOfficialRefresh(afterRejectionOf: .sudo, for: "same-disk-new-fx-build"),
              "explicit saved sudo rejection permits a single provider refresh")
    try check(!automatic.useOfficial(fixture + "-manual", for: "same-disk-new-fx-build"),
              "provider may not resubmit the same rejected password")
    try check(!automatic.useOfficial(fixture, for: "selected-fx-first-boot"),
              "stale provider result cannot authorize a different scope")
    try check(automatic.useOfficial(fixture, for: "same-disk-new-fx-build"), "distinct scoped provider candidate accepted")
    try check(!automatic.beginOfficialRefresh(afterRejectionOf: .sudo, for: "same-disk-new-fx-build") &&
              !automatic.useSavedPasswordAfterOfficialRejection(), "refresh and fallback cannot retry in a loop")
    await automatic.authenticated(.sudo, value: fixture, target: "same-disk-new-fx-build")
    try check(try modeStore.load(scope: "image-with-manual", kind: .ssh) == fixture + "-manual",
              "sudo-only verification does not overwrite the working SSH record")
    await automatic.authenticated(.ssh, value: fixture, target: "same-disk-new-fx-build")
    try check(try modeStore.load(scope: "image-with-manual", kind: .ssh) == fixture,
              "independent successful SSH verification saves the refreshed candidate")
    let coldAutomatic = SessionCredentialManager(store: modeStore)
    await coldAutomatic.prepare(for: "empty-store-fx", savedTarget: "empty-store-image", restoreManual: false)
    try check(coldAutomatic.shouldFetchOfficial(for: "empty-store-fx") &&
              !coldAutomatic.shouldFetchOfficial(for: "empty-store-fx"), "missing store permits one provider lookup")
    try check(coldAutomatic.useOfficial(fixture, for: "empty-store-fx"), "scoped provider result is accepted")
    try check(try modeStore.load(scope: "empty-store-image", kind: .ssh) == nil, "unverified provider result is not saved")
    await coldAutomatic.authenticated(.ssh, value: fixture, target: "empty-store-fx")
    let firstRejection = SessionCredentialManager(store: modeStore)
    await firstRejection.prepare(for: "first-provider-scope", savedTarget: "first-provider-image")
    try check(firstRejection.shouldFetchOfficial(for: "first-provider-scope") &&
              firstRejection.useOfficial(fixture, for: "first-provider-scope"), "first provider result is bound to the verified scope")
    try check(firstRejection.beginOfficialRefresh(afterRejectionOf: .ssh, for: "first-provider-scope"),
              "a challenged first official password can refresh once even without a saved credential")
    try check(!firstRejection.useOfficial(fixture, for: "first-provider-scope"),
              "an unchanged first official password cannot be submitted a second time")
    try check(firstRejection.useOfficial(fixture + "-new", for: "first-provider-scope") &&
              !firstRejection.beginOfficialRefresh(afterRejectionOf: .ssh, for: "first-provider-scope"),
              "a distinct scoped replacement is accepted but cannot start another refresh")
    try check(try modeStore.load(scope: "first-provider-image", kind: .ssh) == nil,
              "the first official replacement is not persisted before successful SSH")
    let providerRestored = SessionCredentialManager(store: modeStore)
    await providerRestored.prepare(for: "new-process-for-image", savedTarget: "empty-store-image", restoreManual: false)
    try check(!providerRestored.shouldFetchOfficial(for: "new-process-for-image") && providerRestored.password == fixture &&
              !providerRestored.reusable(.ssh), "fresh process uses validated encrypted provider result without inheriting live proof")
    automatic.setMode(.manual)
    await automatic.prepare(for: "next-boot", savedTarget: "image-with-manual")
    try check(!automatic.shouldFetchOfficial(for: "next-boot") && automatic.password == fixture,
              "manual mode can restore the validated saved password without contacting the provider")
    await automatic.prepare(for: "next-boot-image-changed", savedTarget: "different-image")
    try check(automatic.isEmpty, "different image cannot inherit the current password")
    await automatic.prepare(for: "legacy-boot", savedTarget: "new-image-scope", legacyTarget: "image-with-manual")
    await automatic.authenticated(.ssh, value: fixture, target: "legacy-boot")
    try check(try modeStore.load(scope: "new-image-scope", kind: .ssh) == fixture,
              "a successfully revalidated v1.1.1 password migrates to the image scope")
    let manager = SessionCredentialManager(store:store)
    await manager.prepare(for:"process-a", savedTarget:"target-a")
    manager.password = fixture
    try check(try store.load(scope:"target-a", kind:.ssh) == nil, "unverified input is never persisted")
    await manager.authenticated(.ssh, value:fixture, target:"foreign")
    try check(try store.load(scope:"target-a", kind:.ssh) == nil, "foreign authentication cannot save")
    await manager.authenticated(.ssh, value:fixture, target:"process-a")
    await manager.authenticated(.sudo, value:fixture, target:"process-a")
    try check(manager.saved == [.ssh] && (try store.load(scope:"target-a", kind:.sudo)) == nil, "SSH and sudo proofs share one encrypted entry")
    let reopened = SessionCredentialManager(store:LocalCredentialStore(root:folder))
    await reopened.prepare(for:"process-b", savedTarget:"target-a")
    try check(reopened.password == fixture && reopened.status(.sudo) == .provided, "new manager supplies both roles from the shared saved value")
    try check(!reopened.reusable(.ssh) && !reopened.reusable(.sudo), "restoration does not fake current authentication")
    let other = SessionCredentialManager(store:store)
    await other.prepare(for:"process-c", savedTarget:"different-fx-or-port")
    try check(other.isEmpty, "different connection target cannot receive saved credentials")
    for url in try FileManager.default.contentsOfDirectory(at:folder, includingPropertiesForKeys:nil) where !url.lastPathComponent.hasSuffix(".lock") {
        let bytes = try Data(contentsOf:url)
        try check(bytes.range(of:Data(fixture.utf8)) == nil, "no plaintext fixture in storage files")
        let attrs = try FileManager.default.attributesOfItem(atPath:url.path)
        try check((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600, "credential/key files are owner-only")
    }
    try check((try FileManager.default.attributesOfItem(atPath:folder.path)[.posixPermissions] as? NSNumber)?.intValue == 0o700, "storage directory is owner-only")
    reopened.reject(.ssh)
    let afterReject = SessionCredentialManager(store:store)
    await afterReject.prepare(for:"process-d", savedTarget:"target-a")
    try check(afterReject.isEmpty, "rejected shared password stays rejected across reopening")
    afterReject.password = fixture + "-new"
    await afterReject.authenticated(.ssh, value:fixture + "-new", target:"process-d")
    try check(try store.load(scope:"target-a", kind:.ssh) == fixture + "-new", "fresh successful proof replaces rejected password")
    try store.save(fixture + "-other", scope:"target-b", kind:.ssh)
    afterReject.forgetSaved()
    try check(try store.load(scope:"target-a", kind:.ssh) == nil && store.load(scope:"target-a", kind:.sudo) == nil, "forget removes both roles for the selected environment")
    try check(try store.load(scope:"target-b", kind:.ssh) == fixture + "-other", "forget leaves unrelated environment untouched")
    let encrypted = try FileManager.default.contentsOfDirectory(at:folder, includingPropertiesForKeys:nil).first { $0.pathExtension == "sealed" }!
    var altered = try Data(contentsOf:encrypted); altered[0] ^= 1; try altered.write(to:encrypted)
    try fails("tampered ciphertext fails authenticated decryption") { _ = try store.load(scope:"target-b", kind:.ssh) }
    try FileManager.default.setAttributes([.posixPermissions:0o644], ofItemAtPath:folder.appendingPathComponent("installation.key").path)
    try fails("loose key permissions fail closed") { _ = try store.load(scope:"target-b", kind:.ssh) }
    try FileManager.default.setAttributes([.posixPermissions:0o600], ofItemAtPath:folder.appendingPathComponent("installation.key").path)
    let linked = root.appendingPathComponent("linked")
    try FileManager.default.createSymbolicLink(at:linked, withDestinationURL:folder)
    try fails("symlink storage root rejected") { _ = try LocalCredentialStore(root:linked).load(scope:"target-b", kind:.ssh) }
    let failedDeleteRoot = root.appendingPathComponent("delete-failure")
    let failedDeleteStore = LocalCredentialStore(root:failedDeleteRoot)
    try failedDeleteStore.save(fixture, scope:"delete-target", kind:.ssh)
    let entry = try FileManager.default.contentsOfDirectory(at:failedDeleteRoot, includingPropertiesForKeys:nil).first { $0.pathExtension == "sealed" }!
    try FileManager.default.removeItem(at:entry)
    try FileManager.default.createDirectory(at:entry, withIntermediateDirectories:false, attributes:[.posixPermissions:0o700])
    try fails("deletion failure is reported") { try failedDeleteStore.remove(scope:"delete-target", kind:.ssh) }
    try check(try LocalCredentialStore(root:failedDeleteRoot).load(scope:"delete-target", kind:.ssh) == nil, "durable tombstone blocks reuse even after deletion failure")
    let childFolder = root.appendingPathComponent("child")
    for mode in ["--child-write","--child-read"] {
        let p = Process(); p.executableURL = URL(fileURLWithPath:CommandLine.arguments[0]).standardizedFileURL
        p.arguments = [mode, childFolder.path]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit(); try check(p.terminationStatus == 0, "separate OS process " + mode)
    }
    try store.save(fixture, scope: "rebind-refresh-a", kind: .ssh)
    let refreshing = SessionCredentialManager(store: store)
    await refreshing.prepare(for: "old-endpoint", savedTarget: "rebind-refresh-a")
    try check(refreshing.beginOfficialRefresh(afterRejectionOf: .ssh, for: "old-endpoint"),
              "known rejection reserves one official refresh")
    await refreshing.prepare(for: "new-endpoint", savedTarget: "rebind-refresh-a", restoreManual: false)
    try check(!refreshing.useOfficial(fixture, for: "new-endpoint"),
              "attested endpoint rebind does not let the rejected password through")
    try check(!refreshing.useOfficial(fixture + "-updated", for: "old-endpoint"),
              "an official response bound to the old endpoint is ignored")
    try check(refreshing.useOfficial(fixture + "-updated", for: "new-endpoint"),
              "rebound same-image refresh accepts a different official password")
    await refreshing.authenticated(.ssh, value: fixture + "-updated", target: "new-endpoint")
    try check(try store.load(scope: "rebind-refresh-a", kind: .ssh) == fixture + "-updated",
              "only authenticated rebound replacement is saved")
    await refreshing.prepare(for: "other-image-endpoint", savedTarget: "rebind-refresh-b", restoreManual: false)
    try check(!refreshing.useOfficial(fixture + "-updated", for: "other-image-endpoint"),
              "changing physical image/account cannot carry its refresh reservation")
    let swapRoot = root.appendingPathComponent("scope-swap")
    let swapStore = LocalCredentialStore(root:swapRoot)
    try swapStore.save(fixture, scope:"scope-one", kind:.ssh)
    let firstFile = try FileManager.default.contentsOfDirectory(at:swapRoot, includingPropertiesForKeys:nil).first { $0.pathExtension == "sealed" }!
    let firstBytes = try Data(contentsOf:firstFile)
    try swapStore.save(fixture + "-two", scope:"scope-two", kind:.ssh)
    let secondFile = try FileManager.default.contentsOfDirectory(at:swapRoot, includingPropertiesForKeys:nil).first { $0.pathExtension == "sealed" && $0 != firstFile }!
    try firstBytes.write(to:secondFile)
    try fails("ciphertext cannot be swapped across target identities") { _ = try swapStore.load(scope:"scope-two", kind:.ssh) }
    let lockFD = open(swapRoot.appendingPathComponent(".lock").path, O_RDWR)
    guard lockFD >= 0, flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { throw LocalCredentialStoreError.io }
    let beforeLock = ProcessInfo.processInfo.systemUptime
    do {
        try fails("busy storage lock fails with a bounded timeout") { _ = try swapStore.load(scope:"scope-one", kind:.ssh) }
    } catch { _ = flock(lockFD, LOCK_UN); close(lockFD); throw error }
    _ = flock(lockFD, LOCK_UN); close(lockFD)
    try check(ProcessInfo.processInfo.systemUptime - beforeLock < 2, "storage lock never waits indefinitely")
    let brokenManager = SessionCredentialManager(store:FailingStore())
    await brokenManager.prepare(for:"process-fail", savedTarget:"target-fail")
    brokenManager.password = fixture
    await brokenManager.authenticated(.ssh, value:fixture, target:"process-fail")
    try check(brokenManager.storageIssue && brokenManager.reusable(.ssh) && !brokenManager.saved.contains(.ssh), "storage errors remain visible without claiming save or blocking current authenticated session")
    print("\(count) encrypted credential persistence checks PASS; fixture-only, no Keychain or real passwords")
 }
}
private struct FailingStore: SavedCredentialStore {
 func load(scope:String,kind:CredentialKind)throws->String? { throw LocalCredentialStoreError.io }
 func save(_ secret:String,scope:String,kind:CredentialKind)throws { throw LocalCredentialStoreError.io }
 func remove(scope:String,kind:CredentialKind)throws { throw LocalCredentialStoreError.io }
}

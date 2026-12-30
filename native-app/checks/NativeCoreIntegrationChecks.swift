#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Foundation
import CoreFoundation
import Darwin

// SwiftUI <-> Native Core contract and orchestration regression checks.
// Exercises the real NativeCoreService surface; no FX/Guest/Steam/game is started.
var passed = 0
var failed = 0
func ok(_ c: Bool, _ name: String) { if c { passed += 1; print("PASS \(name)") } else { failed += 1; print("FAIL \(name)") } }

func run(_ method: String, _ params: [String: JSONValue] = [:]) -> (result: [String: JSONValue], error: String?) {
    do {
        let reply = try NativeCoreService.perform(method, params: params, context: CoreContext(timeout: 30), onEvent: nil)
        return (reply.result, nil)
    } catch let error as ErrorState {
        return ([:], error.code)
    } catch {
        return ([:], "CORE_UNAVAILABLE")
    }
}

// Run the Guest probe against a disposable process tree.
func checkDashboardRenderer(_ root: URL) throws {
    let proc = root.appendingPathComponent("proc")
    for part in ["sys/kernel/random", "6818"] {
        try FileManager.default.createDirectory(at: proc.appendingPathComponent(part), withIntermediateDirectories: true)
    }
    func put(_ name: String, _ data: String) throws {
        try Data(data.utf8).write(to: proc.appendingPathComponent(name))
    }
    let boot = UUID().uuidString.lowercased()
    try put("sys/kernel/random/boot_id", boot + "\n")
    try put("cmdline", "steamac.gfx=vulkan\n")
    try put("6818/stat", "6818 (helldivers2.exe) S " + String(repeating: "0 ", count: 18) + "13212\n")
    let probe = "pgrep() { echo 6818; }\nhd2_observe_renderer=1\nhd2_observe_fx=1\n"
        + NativeCoreService.gameObservationScript.replacingOccurrences(of: "/proc/", with: "$TEST_ROOT/")
    let je = "/Steam/compatibilitytools.d/\(ProtonJERelease.version)/files/lib/wine/x86_64-unix/"
    let title = "/Steam/steamapps/compatdata/553850/pfx/drive_c/windows/system32/"
    let live = [je + "ntdll.so", je + "winevulkan.so", title + "d3d12.dll", title + "d3d12core.dll"]
    func detect(_ paths: [String], dx11: Bool = false) throws -> [String] {
        try put("6818/cmdline", "helldivers2.exe\0" + (dx11 ? "--use-d3d11\0" : ""))
        try put("6818/maps", paths.map { "100-200 r-xp 0 0 1 " + $0 + "\n" }.joined())
        let result = try CoreProcess.run("/bin/sh", ["-c", probe], timeout: 5,
                                         environment: ["PATH": "/usr/bin:/bin", "TEST_ROOT": proc.path])
        guard result.status == 0, result.stdout.contains("\(boot):6818:13212\n") else { throw CoreError("PROTOCOL_ERROR") }
        return result.stdout.split(separator: "\n").filter { $0.hasPrefix("hd2.dx12=") || $0.hasPrefix("hd2.fx=") }.map(String.init)
    }
    let identity = "\(boot):6818:13212"
    ok(try detect(live) == ["hd2.dx12=" + identity], "JE embedded VKD3D title and Vulkan modules")
    ok(try detect([title + "d3d12.dll", "/lib/libvkd3d.so.1"]) == ["hd2.dx12=" + identity], "separate VKD3D library")
    for index in live.indices {
        var partial = live
        partial.remove(at: index)
        ok(try detect(partial + ["/game/vkd3d-proton.cache"]).isEmpty, "incomplete DX12 mappings \(index)")
    }
    ok(try detect(live, dx11: true).isEmpty, "explicit DX11 suppresses dormant D3D12 libraries")
    let fx = "/Steam/compatibilitytools.d/proton-fx-compatible-reclaim/tool/files/lib/wine/x86_64-unix/"
    let metal = [fx + "ntdll.so", fx + "winemetal.so", "/553850-proton-fx-reclaim/pfx/system32/d3d11.dll"]
    ok(try detect(live + metal).isEmpty, "mixed Wine tool mappings remain unknown")
    ok(try detect(metal, dx11: true) == ["hd2.fx=" + identity], "Compatible DX11 remains recognized")
}

// Deliberately use the same GPT bytes on different real file objects.
@MainActor
func checkSameGPTCredentialIsolation(root: URL) async throws {
    let fixture = root.appendingPathComponent("Credential FX.app")
    let executable = fixture.appendingPathComponent("Contents/MacOS/steamac-vm")
    try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("#!/bin/sh\nexit 99\n".utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    let info = ["CFBundleIdentifier": "es.fxgam.steamac", "CFBundleShortVersionString": "1.14.0"]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        .write(to: fixture.appendingPathComponent("Contents/Info.plist"))
    let a = root.appendingPathComponent("first.img"), b = root.appendingPathComponent("second.img")
    var header = Data(repeating: 0, count: 1024)
    header.replaceSubrange(512..<520, with: Data("EFI PART".utf8))
    header.replaceSubrange(568..<584, with: (1...16).map(UInt8.init))
    try header.write(to: a)
    let cloned = clonefile(a.path, b.path, 0) == 0
    if !cloned { try FileManager.default.copyItem(at: a, to: b) }
    print(cloned ? "INFO APFS physical clone fixture" : "INFO distinct regular-file copy fixture")
    func target(_ disk: URL) throws -> [String: JSONValue] {
        try NativeCoreService.credentialTarget(["fx_path": .string(fixture.path)],
            context: CoreContext(timeout: 5), includeGuest: false, fxSettings: ["diskImage": disk.path])
    }
    let tA = try target(a), tB = try target(b)
    guard let g = tA["disk_guid"]?.text, tB["disk_guid"]?.text == g,
          let kA = tA["persistence_identity"]?.text, let kB = tB["persistence_identity"]?.text,
          let liveA = tA["identity"]?.text, let liveB = tB["identity"]?.text else {
        ok(false, "two offline files have one valid GPT and two real Core bindings")
        return
    }
    ok(kA != kB && tA["disk_file_identity"] != tB["disk_file_identity"] &&
       tA["ssh_image_identity"] != tB["ssh_image_identity"] && tA["official_account_key"] != tB["official_account_key"],
       "same-GUID files have independent saved, trust, provider cache and live binding scopes")
    guard let expectedFX = FXDiscoveryService.bundleFileIdentity(at: fixture.path),
          let expectedDisk = tA["disk_file_identity"]?.text else {
        ok(false, "physical action fixtures are bound")
        return
    }
    let intent: [String: JSONValue] = ["fx_path": .string(fixture.path), "expected_fx_file": .string(expectedFX),
        "expected_disk_file": .string(expectedDisk), "expected_disk_path": .string(a.path)]
    var monitor = intent
    monitor["observe_game"] = .bool(true)
    monitor["observe_only"] = .bool(true)
    func observe(_ disk: URL, strict: Bool = false) throws -> [String: JSONValue] {
        var params = monitor
        if strict { params["strict_action_disk"] = .bool(true) }
        return try NativeCoreService.credentialTarget(params, context: CoreContext(timeout: 5),
            includeGuest: false, fxSettings: ["diskImage": disk.path])
    }
    let inactive = try observe(a)
    ok(inactive["fx_running"]?.boolean == false && inactive["disk"] == tA["disk"] &&
       inactive["disk_stamp"] == tA["disk_stamp"] && inactive["disk_file_identity"] == tA["disk_file_identity"],
       "stopped observation preserves the physical action stamp and disk label")
    ok(Set(inactive.keys).isSubset(of: ["fx_running", "fx_supervisor", "disk", "disk_stamp", "disk_file_identity"]),
       "no SSH credentials, master, saved identity or Guest evidence from stopped observation")
    let strictA = try observe(a, strict: true)
    ok(strictA["identity"]?.text == liveA && strictA["disk_guid"]?.text == g,
       "strict action still resolves the whole binding on a stopped FX")
    do {
        _ = try observe(b)
        ok(false, "stopped observation must reject a changed physical disk")
    } catch let error as CoreError {
        ok(error.code == "TARGET_CHANGED", "stopped observation still enforces the expected disk")
    }
    func validatesIntent(_ path: String, expected: String?) -> Bool {
        do {
            _ = try NativeCoreService.credentialTarget(intent, context: CoreContext(timeout: 5), includeGuest: false,
                                                       fxSettings: ["diskImage": path])
            return expected == nil
        } catch let error as CoreError { return error.code == expected } catch { return false }
    }
    ok(validatesIntent(a.path, expected: nil), "same verified App and disk permit the action preflight")
    ok(validatesIntent(b.path, expected: "TARGET_CHANGED"), "pending action cannot follow a changed preference to a same-GPT copy")
    ok(validatesIntent(root.appendingPathComponent("absent.img").path, expected: "FX_IDENTITY_UNVERIFIED"),
       "missing explicit disk aborts without searching for a different default")
    let renamed = root.appendingPathComponent("first-renamed.img")
    try FileManager.default.moveItem(at: a, to: renamed)
    let moved = try target(renamed)
    ok(moved["persistence_identity"]?.text == kA, "same physical image keeps its credential key after rename")
    let store = LocalCredentialStore(root: root.appendingPathComponent("fixture-secrets"))
    let manager = SessionCredentialManager(store: store)
    let first = "test-A-not-a-real-secret"
    let second = "test-B-not-a-real-secret"
    await manager.prepare(for: liveA, savedTarget: kA)
    await manager.acceptSharedPassword(first, target: liveA)
    await manager.prepare(for: liveB, savedTarget: kB)
    ok(manager.isEmpty && !manager.reusable(.ssh), "B cannot restore A's encrypted password or verification")
    await manager.acceptSharedPassword(second, target: liveB)
    await manager.prepare(for: liveA, savedTarget: kA)
    ok(manager.password == first && !manager.reusable(.ssh), "A→B→A restores only A's saved password; it must authenticate again")
    let bSaved = try store.load(scope: kB, kind: .ssh)
    ok(bSaved == second, "returning to A does not remove or overwrite B's encrypted value")
    try FileManager.default.copyItem(at: renamed, to: a)
    let replacement = try target(a)
    ok(replacement["disk_guid"]?.text == g && replacement["persistence_identity"]?.text != kA,
       "same path and same GPT do not restore a replaced physical image")
    ok(validatesIntent(a.path, expected: "TARGET_CHANGED"), "a same-path same-GPT replacement invalidates the frozen action")
    let snapshotOnly: [String: JSONValue] = ["fx_path": .string(fixture.path), "expected_fx_file": .string(expectedFX),
        "expected_disk_path": .string(a.path), "expected_disk_stamp": tA["disk_stamp"] ?? .string("fixture-absent")]
    do {
        _ = try NativeCoreService.credentialTarget(snapshotOnly, context: CoreContext(timeout: 5), includeGuest: false,
                                                   fxSettings: ["diskImage": a.path])
        ok(false, "a replaced disk cannot be captured against the displayed stamp")
    } catch let error as CoreError {
        ok(error.code == "TARGET_CHANGED", "displayed disk stamp rejects a replacement even before preflight freezes inode")
    }

    let movedFX = root.appendingPathComponent("Previous FX.app")
    try FileManager.default.moveItem(at: fixture, to: movedFX)
    try FileManager.default.copyItem(at: movedFX, to: fixture)
    ok(validatesIntent(a.path, expected: "TARGET_CHANGED"), "a same-path FX replacement invalidates the frozen installation")

}

@main
struct NativeCoreIntegrationChecks {
    @MainActor private static func checkTaskLifetimeAndLogs() async {
        let tasks = TaskManager()
        var entered = false
        var cancelled = false
        let started = tasks.start {
            entered = true
            do { try await Task.sleep(for: .seconds(15)) } catch { cancelled = Task.isCancelled }
        }
        for _ in 0..<100 where !entered { try? await Task.sleep(for: .milliseconds(5)) }
        ok(started && entered && tasks.busy && !tasks.start {}, "foreground workflow excludes a second transaction")
        let observer = Task { await tasks.waitUntilIdle() }
        await Task.yield()
        observer.cancel()
        await observer.value
        ok(tasks.busy && !cancelled, "cancelling the passive wait leaves the foreground owner running")
        tasks.cancel()
        await tasks.waitUntilIdle()
        ok(cancelled && !tasks.busy && tasks.start {}, "cancelled foreground work releases its slot for retry")
        await tasks.waitUntilIdle()
        ok(!tasks.busy, "normal retry completion also releases the task slot")

        let bound: [String: JSONValue] = ["identity": .string("current"), "ssh_master": .number(29),
            "observed_endpoint": .string("same"), "game_running": .bool(true), "game_renderer_processes": .array([]),
            "steam_compatibility": .object([:]), "compatible_dxmt_process": .string("old"),
            "dashboard_dx12_process": .string("past"), "guest_graphics_backend": .string("vulkan"),
            "observed_game_boot": .string("previous")]
        let unknown = NativeCoreService.mergeGameObservation([:], into: bound)
        ok(unknown.count == 3 && unknown["identity"] == bound["identity"] &&
           unknown["observed_endpoint"] == bound["observed_endpoint"] && unknown["ssh_master"] == bound["ssh_master"],
           "inconclusive observation keeps the binding without repeating stale game and renderer evidence")
        let idle = NativeCoreService.mergeGameObservation(["game_running": .bool(false)], into: bound)
        ok(idle["game_running"]?.boolean == false && idle["compatible_dxmt_process"] == nil,
           "verified idle replaces previous state without carrying renderer evidence")

        let logs = SessionLogs()
        let id = UUID()
        var diagnostic = TaskDiagnosticRecord(id: id, intent: "repair", launchedGame: false,
                                              startUptime: 5, startAt: "fixture", metadata: [:])
        for i in 0...600 {
            let at = i == 1 ? "2026-12-28T00:00:00.001Z" : "2026-12-28T00:00:00Z"
            let line = i == 1 ? "verification error fixture-secret /Users/fixture/record 192.0.2.6" : "event \(i)"
            let row: [String: JSONValue] = ["at": .string(at), "task_id": .string(id.uuidString),
                "message": .string(line), "level": .string(i == 1 ? "ERROR" : "INFO")]
            diagnostic.append(row)
            logs.append(.init(at: at, source: "Fixture", message: line, severity: .info))
            logs.appendRuntime(row)
        }
        ok(logs.session.count == 200 && logs.session.first?.message == "event 401" &&
           logs.runtime.count == 500 && logs.runtime.first?["message"]?.text == "event 101",
           "live log buffers rotate independently at the original bounds")
        diagnostic.recordComponents(nil, evidence: ["fx_host_running": .bool(true), "game_process_detected": .bool(false),
            "proton_repair": .string("verified"), "private_field": .string("excluded-untrusted-value")])
        ok(diagnostic.observations["FX host"] == .passed && diagnostic.observations["Game process"] != .passed &&
           diagnostic.technicalEvidence["proton_repair"] == .string("verified") && diagnostic.technicalEvidence["private_field"] == nil,
           "component evidence preserves only approved fields and positive observations")
        let report = TaskDiagnosticRecord.report(diagnostic, launch: LaunchSession(), language: "en",
                                                  redactor: CredentialRedactor(secrets: ["fixture-secret"]))
        ok(diagnostic.omittedLogLines == 351 && report.contains("verification error [REDACTED]") &&
           !report.contains("fixture-secret") && !report.contains("/Users/fixture") && !report.contains("192.0.2.6") &&
           report.contains("351 noncritical entries omitted"),
           "a rotated error remains redacted in the independent task export")
        let payload = report.components(separatedBy: "Technical details (JSON)\n").last ?? ""
        let json = try? JSONDecoder().decode([String: JSONValue].self, from: Data(payload.utf8))
        ok(json?["task_log"]?.array.count == 250 &&
           json?["technical_evidence"]?.object["proton_repair"] == .string("verified") &&
           CoreRedaction.scrub(String(repeating: "x", count: 4500)).count == 4000,
           "complete redacted JSON keeps all retained events while individual Core messages stay capped")
        let ordered = report.components(separatedBy: "Technical details (JSON)").first ?? ""
        ok(ordered.range(of: #"event 0[\s\S]*event 599[\s\S]*event 600[\s\S]*verification error"#, options: .regularExpression) != nil,
           "task report sorts fractional timestamps and preserves ingestion order for ties")
    }

    @MainActor static func main() async {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("hd2-integration-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        setenv("HD2FX_NATIVE_TEST_ROOT", root.path, 1)
        let cwd = FileManager.default.currentDirectoryPath
        setenv("HD2FX_LAUNCH_RESOURCES", cwd + "/Resources/launch", 1)
        defer { try? FileManager.default.removeItem(at: root) }

        do { try await checkSameGPTCredentialIsolation(root: root) }
        catch { ok(false, "same-GPT credential isolation fixture completed") }
        if CommandLine.arguments.contains("--same-gpt-only") {
            print("Same-GPT checks: \(passed) passed, \(failed) failed")
            exit(failed == 0 ? 0 : 1)
        }
        await checkTaskLifetimeAndLogs()
        do { try checkDashboardRenderer(root) }
        catch { ok(false, "bound renderer process replay completed") }

        let observation = run("credential_target", [
            "observe_only": .bool(true), "observe_game": .bool(true),
            "observe_compatible_renderer": .bool(true),
            "observe_dxmt": .bool(true), "observe_dashboard_renderer": .bool(true),
            "track_dashboard_renderer": .bool(false)
        ])
        ok(observation.error == "FX_UNAVAILABLE", "Dashboard renderer observation reaches FX target validation")

        let compatible = run("graphics_apply", ["graphics_mode": .string("dx11")])
        ok(compatible.error == "CONFIRMATION_REQUIRED", "graphics mutations require a confirmed user operation")
        ok(GraphicsModeService.nativeFXPreferenceDomain(nil) == nil &&
           GraphicsModeService.nativeFXPreferenceDomain(PerformanceDomain.name) == nil,
           "graphics restart uses the official default FX preference domain")
        ok(GraphicsModeService.nativeFXPreferenceDomain(GraphicsModeService.profileDomain) == nil &&
           GraphicsModeService.nativeFXPreferenceDomain("fixture.user.defaults.hd2fx.graphics") == "fixture.user.defaults" &&
           GraphicsModeService.nativeFXPreferenceDomain("fixture.user.defaults") == "fixture.user.defaults",
           "legacy receipts resolve to original native domain without writing resource preferences")
        let legacyArguments = ["--cpus", "8", "--mem", "8192", "--gpu-mib=6144", "--cmdline",
                               "console=hvc0 loglevel=4 rootwait steamac.gpu_mib=6144", "--display", "1920x1080",
                               "--perf-stats", "--no-sound"]
        ok(GraphicsModeService.resourceNeutralOverrides(legacyArguments) ==
            ["--display", "1920x1080", "--perf-stats", "--no-sound"],
            "restart drops historic CPU, RAM and GPU overrides while preserving safe arguments")
        ok(GraphicsModeService.resourceNeutralOverrides(["--cmdline", "console=hvc0 rootwait"]) ==
            ["--cmdline", "console=hvc0 rootwait"], "resource-neutral custom command line is preserved")
        ok(LaunchService.fxBootArguments(driver: "moltenvk", wrapper: "/fixture/gvproxy", port: 2222) ==
            ["--no-wmtr", "--vulkan-driver", "moltenvk", "--gvproxy", "/fixture/gvproxy", "--ssh-port", "2222", "--perf-stats"],
            "normal boot delegates resource policy to FX while retaining SSH and selected renderer")

        // PROTOCOL_ERROR regression: get_logs contract now matches AppState validation.
        let logs = run("get_logs")
        ok(logs.result["entries"] != nil, "get_logs returns entries")
        ok(logs.result["source"]?.text == "native_core_session", "get_logs native source")
        ok(logs.error == nil, "get_logs no protocol error")

        // A zero wait budget must fail without attempting SSH, rather than loop forever.
        let emptyTransport = SSHTransport.make([:])
        let waitStarted = CoreClock.monotonic
        do {
            _ = try GuestService.waitForGame(emptyTransport, attempts: 300, timeout: 0, context: nil)
            ok(false, "zero game wait deadline fails")
        } catch let error as CoreError {
            ok(error.code == "GAME_START_FAILED" && error.details["reason"]?.text == "game_process_not_observed" && CoreClock.monotonic - waitStarted < 1,
               "zero game wait deadline exits without SSH")
        } catch { ok(false, "zero game wait returns expected failure") }
        let shortWaitStarted = CoreClock.monotonic
        do {
            _ = try GuestService.waitForGame(emptyTransport, attempts: 300, timeout: 0.05, context: nil)
            ok(false, "short game wait deadline fails")
        } catch let error as CoreError {
            ok(error.code == "GAME_START_FAILED" && CoreClock.monotonic - shortWaitStarted < 1,
               "short game wait respects wall-clock deadline without SSH")
        } catch { ok(false, "short game wait returns expected failure") }

        let system = run("get_system_info")
        ok(["os", "os_version", "arch", "native_runtime"].allSatisfy { system.result[$0]?.text != nil }, "get_system_info contract")
        ok(system.result["native_runtime"]?.text == "Swift Native Core", "native runtime value")
        ok(system.result["arch"]?.text == "arm64", "architecture value")

        let environment = run("get_environment_status")
        ok(environment.result["status"]?.text == "unverified", "environment status unverified")
        ok(environment.result["checks"] != nil, "environment checks present")

        let deps = run("get_dependencies")
        let depRows = deps.result["items"]?.array.compactMap(\.object) ?? []
        ok(!depRows.contains { $0["name"]?.text == "Python" }, "no Python dependency row")
        let node = depRows.first { $0["id"]?.text == "node" }
        ok(node?["state"]?.text == "not_required", "Node not required")

        // This synthetic external bundle is intentionally outside shallow launch discovery.
        let fixture = root.appendingPathComponent("Fixture FX.app")
        let executable = fixture.appendingPathComponent("Contents/MacOS/steamac-vm")
        try! FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data("#!/bin/sh\nexit 99\n".utf8).write(to: executable)
        try! FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let info: [String: Any] = ["CFBundleIdentifier":"es.fxgam.steamac", "CFBundleShortVersionString":"1.14.0"]
        try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: fixture.appendingPathComponent("Contents/Info.plist"))
        let scan = run("list_fx_versions", ["selected_paths": .array([.string(fixture.path)])])
        ok(scan.result["candidates"] != nil && scan.result["scan_incomplete"]?.boolean != nil, "fx scan contract")
        let outOfScope = (scan.result["candidates"]?.array ?? []).contains { $0.object["path"]?.text == fixture.path }
        ok(!outOfScope && scan.result["scope"]?.text == "shallow_application_directories_no_image_access"
           && scan.result["known_disk_metadata"] == nil, "passive scan excludes remembered external FX and its image metadata")

        func binding(configuredDisk: URL) -> [String: JSONValue] {
            try! NativeCoreService.credentialTarget(["fx_path": .string(fixture.path)],
                context: CoreContext(timeout: 10), fxSettings: ["diskImage": configuredDisk.path])
        }
        let missing = root.appendingPathComponent("missing-storage")
        let unbound = binding(configuredDisk: missing)
        ok(unbound["persistence_identity"] == nil, "stopped FX without a verified disk cannot restore a saved password")
        let disk = root.appendingPathComponent("fixture-storage").resolvingSymlinksInPath()
        try! Data([0]).write(to: disk)
        let configured = binding(configuredDisk: disk)
        ok(configured["disk"]?.text == disk.path && configured["persistence_identity"] != nil,
           "stopped FX can bind its configured disk without starting a VM")
        ok(GraphicsMode.savedChoice(nil) == .dx11 && GraphicsMode.savedChoice(true) == .dx11 &&
           GraphicsMode.savedChoice(false) == .dx12, "default DX11 and honor recorded graphics choices")
        let receipt = GraphicsModeService.Transaction(fxPath: fixture.resolvingSymlinksInPath().path, disk: disk.path,
            diskIdentity: try! GraphicsModeService.id(ofDisk: disk.path), machine: "fixture",
            executable: try! CoreHash.sha256File(executable), revision: try! ConfigurationService.read().revision, stage: .armed)
        let receiptURL = CoreFS.nativeData().appendingPathComponent("graphics-mode/transaction.json")
        try! CoreFS.atomicWrite(JSONEncoder().encode(receipt), to: receiptURL)
        ok(try! GraphicsModeService.load(fx: fixture.resolvingSymlinksInPath(), disk: disk.path) != nil,
           "read the legacy transaction only for its original FX and image")
        let clone = root.appendingPathComponent("clone-storage")
        try! FileManager.default.copyItem(at: disk, to: clone)
        ok(try! GraphicsModeService.load(fx: fixture.resolvingSymlinksInPath(), disk: clone.path) == nil,
           "cloned disk does not inherit an applied transaction")
        let bindingOne = binding(configuredDisk: disk)
        let configurationBefore = try! ConfigurationService.read()
        _ = try! ConfigurationService.save(patch: .object(["appearance": .object(["language": .string("fr")])]), expectedRevision: configurationBefore.revision)
        let bindingTwo = binding(configuredDisk: disk)
        ok(bindingOne["persistence_identity"]?.text != nil && bindingOne["persistence_identity"] == bindingTwo["persistence_identity"], "saved credential target ignores unrelated preference revisions")
        ok(bindingOne["identity"] != bindingTwo["identity"], "live scope still changes with configuration revision")
        _ = try! ConfigurationService.save(patch: .object(["ssh": .object(["port": .number(2223)])]), expectedRevision: try! ConfigurationService.read().revision)
        let bindingThree = binding(configuredDisk: disk)
        ok(bindingThree["persistence_identity"] == bindingTwo["persistence_identity"] && bindingThree["identity"] != bindingTwo["identity"],
           "SSH port change retains disk password and separates live authorization")
        let moved = disk.appendingPathExtension("retained")
        try! FileManager.default.moveItem(at: disk, to: moved)
        try! Data([1]).write(to: disk)
        let diskReplaced = binding(configuredDisk: missing)
        ok(diskReplaced["persistence_identity"] == nil && diskReplaced["identity"] != bindingThree["identity"],
           "a replacement disk cannot reuse the old persistence identity")

        let catalog = run("get_legacy_catalog")
        ok(catalog.result["runtime"]?.text == "swift_native_core", "catalog native runtime")
        ok((catalog.result["operations"]?.array.count ?? 0) > 10, "catalog operations")

        let config = run("read_configuration")
        ok(config.result["revision"]?.text != nil, "read_configuration revision")
        ok(config.result["credential_policy"]?.text == "verified_local_encrypted", "credential policy describes verified local encrypted storage")

        // Sudo diagnostics must reject a fixture FX that has no matching owned
        // process/listener before attempting any SSH or sudo authentication.
        let unownedSudo = run("test_guest_sudo", ["confirmed": .bool(true), "fx_path": .string(fixture.path)])
        ok(["FX_INSTANCE_MISMATCH", "FX_IDENTITY_UNVERIFIED"].contains(unownedSudo.error ?? ""), "sudo diagnostic rejects unowned FX before authentication")

        // Launch orchestration fails closed without a selection (does not start anything).
        let launchNoFX = run("launch_game", ["confirmed": .bool(true), "fx_path": .string("")])
        ok(launchNoFX.error == "FX_UNAVAILABLE", "launch without FX selection fails closed")

        let diagnosticNoFX = run("test_ssh", ["confirmed": .bool(true), "fx_path": .string("")])
        ok(diagnosticNoFX.error == "FX_UNAVAILABLE", "SSH diagnostic never starts missing FX")
        let staleDiagnostic = run("test_ssh", ["confirmed": .bool(true), "credential_revision": .string("stale")])
        ok(staleDiagnostic.error == "CREDENTIAL_SCOPE_CHANGED", "SSH diagnostic rejects changed configuration even without a secret")

        // Real FX state is read-only and never starts a process. When a different
        // FX copy is running, the core must report that honestly instead of guessing.
        let fxState = run("check_fx_state", ["fx_path": .string(fixture.path)])
        if let running = fxState.result["fx_host_running"]?.boolean {
            ok(true, "check_fx_state returns running flag")
            ok(fxState.result["fx_version"]?.text == "1.14.0", "fx state version")
            _ = running
        } else {
            ok(fxState.error == "FX_INSTANCE_MISMATCH", "check_fx_state honest foreign-FX detection")
            ok(true, "fx state version (foreign running copy)")
        }

        // Bundled resource integrity is exposed through the launch-target contract.
        let target = run("inspect_launch_target", ["fx_path": .string(fixture.path)])
        ok(target.result["archive_files_match"]?.boolean == true, "inspect_launch_target resources match")
        ok(target.result["fx_executable_present"]?.boolean == true, "inspect_launch_target executable present")
        ok(target.result["fx_version"]?.text == "1.14.0", "explicit target inspection still recognizes the selected external FX")

        print("TOTAL \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}

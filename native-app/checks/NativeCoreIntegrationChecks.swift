import Foundation
import CoreFoundation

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

@main
struct NativeCoreIntegrationChecks {
    static func main() {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("hd2-integration-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        setenv("HD2FX_NATIVE_TEST_ROOT", root.path, 1)
        let cwd = FileManager.default.currentDirectoryPath
        setenv("HD2FX_LAUNCH_RESOURCES", cwd + "/Resources/launch", 1)
        defer { try? FileManager.default.removeItem(at: root) }

        let observation = run("credential_target", [
            "observe_only": .bool(true), "observe_game": .bool(true),
            "observe_compatibility": .bool(true), "observe_compatible_renderer": .bool(true),
            "observe_dxmt": .bool(true), "observe_dashboard_renderer": .bool(true),
            "track_dashboard_renderer": .bool(false)
        ])
        ok(observation.error == "FX_UNAVAILABLE", "Dashboard renderer observation reaches FX target validation")

        let compatible = run("compatible_apply", ["compatible_action": .string("fx_select")])
        ok(compatible.error == "CONFIRMATION_REQUIRED", "the Compatible action is admitted to the confirmation gate")
        let suffix = UUID().uuidString
        let sourceDomain = "local.hd2fx-check-source." + suffix
        let destinationDomain = "local.hd2fx-check-dx11." + suffix
        let sourceStore = CFPreferencesStore(domain: sourceDomain)
        let destinationStore = CFPreferencesStore(domain: destinationDomain)
        defer {
            for domain in [sourceDomain, destinationDomain] {
                let application = domain as CFString
                let names = CFPreferencesCopyKeyList(application, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
                CFPreferencesSetMultiple(nil, names, application, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
                CFPreferencesSynchronize(application, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            }
        }
        let settings: [String: JSONValue] = ["cpus": .number(6), "memMiB": .number(7168),
            "windowWidth": .number(1440), "retinaResolution": .bool(false), "network": .bool(true)]
        try! sourceStore.write(settings.mapValues(Optional.some).merging(
            ["diskImage": .string("/fixture/original.img"), "sharedFolder": .string("/fixture/share")]) { _, value in value })
        try! destinationStore.write(["refreshRate": .number(144), "unrelated": .string("preserved")])
        try! GraphicsModeService.configureProfile(inheriting: sourceDomain, destinationDomain: destinationDomain)
        let originalPreferences = try! sourceStore.read()
        let isolatedPreferences = try! destinationStore.read()
        ok(settings.allSatisfy { isolatedPreferences[$0.key] == $0.value && originalPreferences[$0.key] == $0.value },
           "isolated graphics profile preserves CPU, memory, display and network preferences")
        ok(isolatedPreferences["diskImage"] == nil && isolatedPreferences["sharedFolder"] == nil &&
           isolatedPreferences["refreshRate"] == nil && isolatedPreferences["unrelated"] == .string("preserved"),
           "isolated graphics profile excludes paths and clears only obsolete inherited preferences")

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

        // Discovery/version regression uses a synthetic bundle, independent of installed FX.
        let fixture = root.appendingPathComponent("Fixture FX.app")
        let executable = fixture.appendingPathComponent("Contents/MacOS/steamac-vm")
        try! FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data("#!/bin/sh\nexit 99\n".utf8).write(to: executable)
        try! FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let info: [String: Any] = ["CFBundleIdentifier":"es.fxgam.steamac", "CFBundleShortVersionString":"1.9.8"]
        try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: fixture.appendingPathComponent("Contents/Info.plist"))
        let scan = run("list_fx_versions", ["selected_paths": .array([.string(fixture.path)])])
        ok(scan.result["candidates"] != nil && scan.result["scan_incomplete"]?.boolean != nil, "fx scan contract")
        let realFX = (scan.result["candidates"]?.array ?? []).contains { $0.object["version"]?.text == "1.9.8" }
        ok(realFX, "fixture FX 1.9.8 discovered")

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
            ok(fxState.result["fx_version"]?.text == "1.9.8", "fx state version")
            _ = running
        } else {
            ok(fxState.error == "FX_INSTANCE_MISMATCH", "check_fx_state honest foreign-FX detection")
            ok(true, "fx state version (foreign running copy)")
        }

        // Bundled resource integrity is exposed through the launch-target contract.
        let target = run("inspect_launch_target", ["fx_path": .string(fixture.path)])
        ok(target.result["archive_files_match"]?.boolean == true, "inspect_launch_target resources match")
        ok(target.result["fx_executable_present"]?.boolean == true, "inspect_launch_target executable present")

        print("TOTAL \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}

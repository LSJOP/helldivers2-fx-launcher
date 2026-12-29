#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Darwin
import Foundation
import CryptoKit

// Isolated native-core checks. Uses a temporary Application Support root and a
// temporary resource directory; never reads or writes real FX preferences.
enum CheckFailure: Error { case failed(String) }

var passed = 0
var failed = 0
func check(_ condition: Bool, _ name: String) {
    if condition { passed += 1; print("PASS \(name)") }
    else { failed += 1; print("FAIL \(name)") }
}
func checkThrows(_ code: String, _ name: String, _ body: () throws -> Void) {
    do { try body(); failed += 1; print("FAIL \(name) (no error)") }
    catch let error as CoreError { check(error.code == code, "\(name) [\(error.code)]") }
    catch let error as ErrorState { check(error.code == code, "\(name) [\(error.code)]") }
    catch { failed += 1; print("FAIL \(name) (unexpected)") }
}

func checkStablePreferenceMigration() {
    let suite = "hd2-beta-migration-check-" + UUID().uuidString
    guard let destination = UserDefaults(suiteName: suite) else {
        check(false, "create isolated Beta preferences suite")
        return
    }
    defer { destination.removePersistentDomain(forName: suite) }
    func migrate(_ source: [String: Any]) {
        LauncherDistribution.importStablePreferences(source: source, destination: destination, destinationDomain: suite)
    }
    let updateChoice = "NativeAutomaticUpdateChecks"
    let data = Data("remembered FX".utf8)
    destination.register(defaults: [updateChoice: true])
    migrate([:])
    check(destination.persistentDomain(forName: suite)?.isEmpty != false,
          "no installed Stable does not consume the migration")
    destination.set("existing Beta language", forKey: "NativeLanguage")
    migrate([updateChoice: false, "NativeLanguage": "stable language", "NativeAppearance": "dark",
             "NativeDefaultFXPath": "/fixture/FX.app", "NativeDefaultFXAutomatic": false,
             "NativeRememberedFXCandidatesV1": data, "DXMTRequested": 1,
             "AutoReclaimMemoryOnGameExit": true, "UnexpectedCredential": "test-only secret"])
    check(destination.persistentDomain(forName: suite)?[updateChoice] as? Bool == false,
          "explicit Stable update opt-out overrides the registered Beta default")
    check(destination.string(forKey: "NativeLanguage") == "existing Beta language" &&
          destination.string(forKey: "NativeAppearance") == "dark" &&
          destination.string(forKey: "NativeDefaultFXPath") == "/fixture/FX.app" &&
          destination.data(forKey: "NativeRememberedFXCandidatesV1") == data &&
          destination.object(forKey: "NativeDefaultFXAutomatic") as? Bool == false &&
          destination.object(forKey: "AutoReclaimMemoryOnGameExit") as? Bool == true,
          "import compatible preferences without overriding existing Beta values")
    check(destination.object(forKey: "DXMTRequested") == nil &&
          destination.object(forKey: "UnexpectedCredential") == nil,
          "reject invalid preference types and never import unlisted private data")
    destination.set(true, forKey: updateChoice)
    migrate([updateChoice: false, "NativeRememberedRuntimeRoot": "/fixture/late"])
    check(destination.bool(forKey: updateChoice) &&
          destination.object(forKey: "NativeRememberedRuntimeRoot") == nil,
          "completed one-time migration preserves later Beta choices")

    destination.setPersistentDomain([updateChoice: true], forName: suite)
    migrate([updateChoice: false, "NativeRememberedFXCandidatesV1": Data(count: 512 * 1024 + 1)])
    check(destination.bool(forKey: updateChoice) &&
          destination.object(forKey: "NativeRememberedFXCandidatesV1") == nil,
          "persisted Beta update choice wins and oversized remembered candidates are rejected")
}

func checkBoundFXBootDisk() {
    do {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("fx boot 磁盘 " + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: root) }
        let first = root.appendingPathComponent("selected.img"), copy = root.appendingPathComponent("copy.img")
        try Data([0]).write(to: first)
        try fm.copyItem(at: first, to: copy)
        let disk = try GraphicsModeService.id(ofDisk: first.path)
        try LaunchService.enforceFXBootDisk(selected: first.path, requiredIdentity: disk)
        checkThrows("TARGET_CHANGED", "a copy cannot substitute for the pinned image") {
            try LaunchService.enforceFXBootDisk(selected: copy.path, requiredIdentity: disk)
        }
        for selected in [nil, "", root.path, first.path + ":ro", first.path + "\0", first.path + ".missing"] as [String?] {
            checkThrows("FX_IDENTITY_UNVERIFIED", "no default or invalid image at boot") {
                try LaunchService.enforceFXBootDisk(selected: selected, requiredIdentity: nil)
            }
        }
        let link = root.appendingPathComponent("alias")
        try fm.createSymbolicLink(at: link, withDestinationURL: first)
        checkThrows("FX_IDENTITY_UNVERIFIED", "symlink is not an independent target") {
            try LaunchService.enforceFXBootDisk(selected: link.path, requiredIdentity: disk)
        }
        try fm.removeItem(at: link)
        try fm.linkItem(at: first, to: link)
        checkThrows("FX_IDENTITY_UNVERIFIED", "reject multiple names for the same writable file") {
            try LaunchService.enforceFXBootDisk(selected: first.path, requiredIdentity: disk)
        }
        try fm.removeItem(at: link)
        let childDisk = root.path + "/Library/Application Support/es.fxgam.steamac/steamos.img"
        var testEnv = ["HOME": root.path, "CFFIXED_USER_HOME": root.path, "HD2FX_NATIVE_TEST_ROOT": root.path + "/data"]
        checkThrows("TARGET_CHANGED", "private boot requires a physical binding") {
            try LaunchService.checkPrivateBoot(childDisk, identity: disk, environment: testEnv)
        }
        testEnv["HD2FX_NATIVE_TEST_REQUIRED_DISK"] = disk
        try LaunchService.checkPrivateBoot(childDisk, identity: disk, environment: testEnv)
        checkThrows("TARGET_CHANGED", "private boot cannot redirect outside its isolated home") {
            try LaunchService.checkPrivateBoot(first.path, identity: disk, environment: testEnv)
        }
        let cli = ["--gvproxy", root.path + "/network helper", "--ssh-port", "2222"]
        let layer = root.path + "/signed layer.img"
        let (argv, env) = try LaunchService.bootInvocation(arguments: cli,
            environment: ["WMTR_DRAWABLES=3", "WMTR_DRAWABLES=3", "PROTON_FX_FXFG_CONTROL=/a b=c"],
            disk: first.path, layer: layer, parent: testEnv.merging(["STEAMAC_VM_CHILD": "1"]) { a,_ in a })
        check(argv.suffix(4) == ["--disk", first.path, "--disk", layer + ":ro"] &&
              argv.prefix(cli.count).elementsEqual(cli) && env["WMTR_DRAWABLES"] == "3" &&
              env["PROTON_FX_FXFG_CONTROL"] == "/a b=c" && env["STEAMAC_VM_CHILD"] == nil &&
              env["HOME"] == root.path + "/data/fx-home", "direct launch preserves argument boundaries with a separate empty FX home")
        check(env["STEAMAC_GAME_STATS_FILE"] == root.path + "/data/fx-home/Library/Application Support/es.fxgam.steamac/game-stats.json",
              "private stats belong to the same isolated home as the worker log")
        let statsService = env["STEAMAC_GAME_STATS_URL"] ?? ""
        check(!statsService.isEmpty && URL(string: statsService) == nil, "private FX cannot upload a game session after consent")
        check(argv[cli.count..<(cli.count + 8)].elementsEqual(["--cpus", "8", "--mem", "6144", "--display", "1920x1080", "--refresh", "120"]),
              "private acceptance uses the measured profile without account preferences")
        let (normal, inherited) = try LaunchService.bootInvocation(arguments: cli, environment: [],
            disk: first.path, layer: layer, parent: ["STEAMAC_GAME_STATS_URL": "https://example.invalid"])
        check(inherited["STEAMAC_GAME_STATS_URL"] == nil && normal == cli + ["--disk", first.path, "--disk", layer + ":ro"],
              "ordinary launches keep the native service and player settings")
        let (custom, _) = try LaunchService.bootInvocation(arguments: cli + ["--mem", "4096"], environment: [],
            disk: first.path, layer: layer, parent: testEnv)
        check(custom.filter { $0 == "--mem" }.count == 1 && !custom.contains("6144") && custom.contains("4096"),
              "private launch preserves an explicit memory limit")
        func presenter(_ flags: [String], _ environment: [String: String] = [:],
                       _ backend: FXFGComponent.Backend = .official, _ reserved: String? = nil) throws {
            try LaunchService.checkPresenter(arguments: flags, environment: environment, vendor: "/signed",
                                             backend: backend, reserved: reserved)
        }
        let stock = ["--wmtr-lib", "/signed"]
        let old = ["--wmtr-lib", "/custom"]
        let stale = ["PROTON_FX_FXFG_CONTROL": "/session"]
        try presenter(stock)
        try presenter(["--no-wmtr"])
        try presenter(old, stale, .legacy, "/custom")
        for flags in [old, stock + stock, ["--wmtr-lib=/signed"], ["--wmtr-lib"], stock + ["--no-wmtr"]] {
            checkThrows("GRAPHICS_PROFILE_CONFLICT", "unbound or conflicting presenter") { try presenter(flags) }
        }
        for environment in [stale, ["WMTR_DRAWABLES": "3"]] {
            checkThrows("GRAPHICS_PROFILE_CONFLICT", "official FX never inherits custom options") {
                try presenter(stock, environment)
            }
        }
        for backend in [FXFGComponent.Backend.official, .unavailable] {
            checkThrows("GRAPHICS_PROFILE_CONFLICT", "saved legacy lease cannot bind to another host") {
                try presenter(old, stale, backend, "/custom")
            }
        }
        checkThrows("GRAPHICS_PROFILE_CONFLICT", "lease without corresponding control") {
            try presenter(old, [:], .legacy, "/custom")
        }
        for flags in [[], ["--"], ["--disk", copy.path], ["--disk=" + copy.path], ["--disk\0bad"]] {
            checkThrows("FX_IDENTITY_UNVERIFIED", "no missing flags or competing disk in launch overrides") {
                _ = try LaunchService.bootInvocation(arguments: flags, environment: [], disk: first.path, layer: layer, parent: [:])
            }
        }
        checkThrows("GRAPHICS_PROFILE_CONFLICT", "ambiguous environment fails before spawn") {
            _ = try LaunchService.bootInvocation(arguments: cli, environment: ["WMTR_DRAWABLES=2", "WMTR_DRAWABLES=3"],
                                                 disk: first.path, layer: layer, parent: [:])
        }
        try fm.removeItem(at: first)
        try fm.moveItem(at: copy, to: first)
        checkThrows("TARGET_CHANGED", "same path replacement before spawn") {
            try LaunchService.enforceFXBootDisk(selected: first.path, requiredIdentity: disk)
        }
    } catch {
        check(false, "isolated boot disk guard completed")
    }
}

func checkCompatibleMetalColdBoot(root: URL) {
    do {
        let folder = CoreFS.nativeData().appendingPathComponent("graphics-mode", isDirectory: true)
        guard CoreFS.appSupport().standardizedFileURL.path == root.standardizedFileURL.path else {
            throw CheckFailure.failed("fixture root")
        }
        try CoreFS.ensurePrivateDirectory(folder)
        let fx = root.appendingPathComponent("FX.app")
        let disk = root.appendingPathComponent("selected.img")
        try Data([1]).write(to: disk)
        let identity = try GraphicsModeService.id(ofDisk: disk.path)
        let scope = CoreHash.sha256(Data((fx.path + "|" + identity).utf8))
        let scoped = folder.appendingPathComponent(scope + ".json")
        let standalone = folder.appendingPathComponent(scope + ".compatible-metal")
        let digest = String(repeating: "b", count: 64)
        let original = GraphicsModeService.Transaction(fxPath: fx.path, disk: disk.path, diskIdentity: identity,
            machine: String(repeating: "a", count: 32), executable: digest, revision: "fixture",
            stage: .armed, launchOverrides: ["--no-share"])
        func boot(_ unified: Bool = true, verified: String? = nil) throws -> GraphicsModeService.Transaction {
            try GraphicsModeService.configuredMetalBootRecord(fx: fx, disk: disk.path,
                verifiedDiskID: verified ?? identity, executable: digest, unified: unified)
        }
        let bytes = try JSONEncoder().encode(original)
        try bytes.write(to: scoped)
        let current = try boot()
        let rollback = try GraphicsModeService.compatibleMetalRecord(fx: fx, disk: disk.path)
        let unchanged = try Data(contentsOf: scoped)
        check(current.machine == original.machine && rollback == nil && unchanged == bytes,
              "unified cold boot reuses an exact armed transaction without claiming standalone rollback")
        let refusal = "FX_CONFIGURED_BOOT_UNVERIFIED"
        checkThrows(refusal, "ordinary Compatible boot still needs its standalone receipt") { _ = try boot(false) }
        checkThrows(refusal, "scoped boot rejects a different verified image") { _ = try boot(verified: "other") }
        for field in ["disk", "fx", "executable", "restoring", "shutdown", "overrides", "machine"] {
            var invalid = original
            switch field {
            case "disk": invalid.disk += ".moved"
            case "fx": invalid.fxPath += ".other"
            case "executable": invalid.executable = String(repeating: "c", count: 64)
            case "restoring": invalid.stage = .restoring
            case "shutdown": invalid.shutdownIdentity = "stopping"
            case "overrides": invalid.launchOverrides = nil
            default: invalid = .init(fxPath: fx.path, disk: disk.path, diskIdentity: identity, machine: "",
                                    executable: digest, revision: "fixture", stage: .armed, launchOverrides: [])
            }
            try JSONEncoder().encode(invalid).write(to: scoped)
            checkThrows(refusal, "scoped cold boot rejects invalid \(field)") { _ = try boot() }
        }
        try bytes.write(to: scoped)
        try Data("invalid".utf8).write(to: standalone)
        checkThrows("GRAPHICS_RECOVERY_REQUIRED", "invalid standalone cannot fall through to scoped") { _ = try boot() }
        var direct = original
        direct.stage = .preparing
        try JSONEncoder().encode(direct).write(to: standalone)
        checkThrows(refusal, "unarmed standalone cannot fall through to scoped") { _ = try boot() }
        try bytes.write(to: standalone)
        let normal = try boot(false)
        check(normal.diskIdentity == identity, "standalone cold boot remains usable")
    } catch { check(false, "isolated Compatible cold boot fixture: \(error)") }
}

func checkFXFGDispatch() {
    let activationPhases = FXFGRuntime.ActivationPhase.allCases
    check(Set(activationPhases.map(\.rawValue)).count == activationPhases.count &&
          activationPhases.allSatisfy { $0.fields.count == 1 &&
              $0.fields["fxfg_activation_phase"]?.text == $0.rawValue &&
              $0.rawValue.range(of: #"^[a-z_]{1,24}$"#, options: .regularExpression) != nil },
          "FXFG launch reports fixed phase codes without paths, credentials, or Guest output")
    let root = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath()
        .appendingPathComponent("hd2-native-checks-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    do {
        let boot = UUID().uuidString.lowercased()
        let digest = String(repeating: "a", count: 64)
        let fx = root.appendingPathComponent("FX.app")
        let store = try FXFGComponent.Store(root: root.appendingPathComponent("beta"))
        let lease = FXFGComponent.Lease(token: UUID().uuidString, version: FXFGComponent.bundledVersion,
            fxPath: fx.path, diskIdentity: "1:2", controlPath: root.path, supervisorPID: nil, created: Date())
        let ticket = FXFGRuntime.DispatchTicket(store: store, lease: lease, boot: boot, digest: digest,
                                               epoch: String(repeating: "b", count: 64), nonce: "fixture", entryHash: digest)
        let settings = SSHTransport.Settings(host: "fixture.invalid", port: 0, username: "", auth: "",
                                             identityFile: "", cdpLocalPort: 0, socketPath: "")
        let dispatchCases: [([String: JSONValue], Int, [FXFGRuntime.ActivationPhase])] = [
            ([:], 1, [.notArmed]),
            (["fxfg_prefix_error": .bool(true)], 1, [.prefixDependency]),
            (["fxfg_armed": .bool(true)], 0, [.armed]),
            (["fxfg_armed": .bool(true)], 1, [.armed, .monitorRejected])
        ]
        for (result, count, expected) in dispatchCases {
            var phases: [FXFGRuntime.ActivationPhase] = []
            ticket.monitorAfterDispatch(result, gameCount: count, settings: settings) { phases.append($0) }
            check(phases == expected, "FXFG monitors only an armed dispatch with a process, missing worker fails closed")
        }
        let normal = GuestScripts.launchGame(boot: boot)
        check(!normal.contains("fxfg_guest_deploy") && normal.components(separatedBy: "steam -applaunch").count == 2,
              "ordinary launch has one Steam dispatch and no FXFG installer")
        let script = GuestScripts.launchGame(boot: boot, ticket: ticket)
        guard let boundary = script.range(of: "set -u\nboot_now=") else { throw CheckFailure.failed("script") }
        // Replace every external operation. Never inspect a real Guest or run Steam.
        let fixture = String(script[boundary.lowerBound...])
            .replacingOccurrences(of: "cat /proc/sys/kernel/random/boot_id", with: "echo \(boot)")
            .replacingOccurrences(of: "/usr/bin/timeout", with: "installer")
            .replacingOccurrences(of: "steam -applaunch", with: "mockSteam -applaunch")
        for (running, succeeds, expected) in [(0, 0, ""), (1, 0, "as"), (1, 1, "ads")] {
            let input = """
                HOME=/fixture
                log="\(root.path)/calls"
                : > "$log"
                hd2_live_game_pids() { return \(running); }
                installer() {
                    read -r session
                    [ "$session" = "\(ticket.epoch)" ] && [ "$#" = 10 ] || exit 2
                    case "$8" in
                    arm) printf a >> "$log"; return \(succeeds) ;;
                    disarm) printf d >> "$log" ;;
                    esac
                }
                mockSteam() { printf s >> "$log"; }
                trap 'cat "$log"; echo' EXIT
                """ + "\n" + fixture
            let result = try CoreProcess.run("/bin/sh", ["-s"], input: input, timeout: 2)
            check(result.status == 0 && result.stdout.hasSuffix("\n" + expected + "\n"),
                  "FXFG only arms after idle, dispatches once and disarms failed preparation [\(expected)]")
        }
        let files = FXFGComponent.requiredGuestFiles.map { FXFGComponent.File(path: $0, sha256: digest, bytes: 1) }
        let deployment = "38f824aa5da6aa0992ab72e138117db48461ce8ee8038e74696662f27e5760d5"
        var manifest = FXFGComponent.Manifest(schema: 1, version: lease.version, channel: "beta", sourceCommit: "",
            fxVersion: "", fxBuild: "", fxGitCommit: "", officialWMTRSHA256: "", wmtrABI: 1, minimumMacOS: "",
            architecture: "", protonMode: GuestService.protonFX, graphicsMode: "", controlSchema: 1,
            files: files, guestRuntime: .init(schema: 1, windowProtocol: 1,
                wineMetalSlots: 147, componentVersion: "0.1.0-beta.2", baseTool: GuestService.protonFX,
                wineMetalPESHA256: "", wineMetalELFSHA256: "", deploymentManifestSHA256: deployment))
        let hashes = Dictionary(uniqueKeysWithValues: files.map { (String($0.path.dropFirst(6)), $0.sha256) })
        let reply = FXFGRuntime.Receipt(boot: boot, sha256: deployment, files: hashes)
        let prepared = try reply.verified(boot: boot, manifest: manifest, fx: fx, disk: lease.diskIdentity)
        let saved = try JSONDecoder().decode(FXFGComponent.GuestBootPreparation.self, from: JSONEncoder().encode(prepared))
        check(prepared == saved && !saved.matches(manifest, fxPath: fx.path, diskIdentity: "other"),
              "cached Guest receipt retains dispatch identity across cold boot")
        let partial = FXFGRuntime.Receipt(boot: boot, sha256: deployment, files: [:])
        check((try? reply.verified(boot: "other", manifest: manifest, fx: fx, disk: lease.diskIdentity)) == nil &&
              (try? partial.verified(boot: boot, manifest: manifest, fx: fx, disk: lease.diskIdentity)) == nil,
              "stale boot and incomplete Guest response cannot authorize cold launch")
        let previous = FXFGComponent.GuestBootPreparation(fxPath: fx.path, diskIdentity: lease.diskIdentity,
            baseTool: GuestService.protonFX, version: "0.1.0-beta.2", deploymentSHA256: deployment, deployedFiles: hashes)
        check(!previous.matches(manifest, fxPath: fx.path, diskIdentity: lease.diskIdentity),
              "the previous host lease cannot authorize the new host with the same Guest")
        for (version, hash) in [(lease.version, deployment), ("0.1.0-beta.2", digest)] {
            manifest.guestRuntime = .init(schema: 1, windowProtocol: 1, wineMetalSlots: 147,
                componentVersion: version, baseTool: GuestService.protonFX, wineMetalPESHA256: "",
                wineMetalELFSHA256: "", deploymentManifestSHA256: hash)
            let wrong = FXFGRuntime.Receipt(boot: boot, sha256: hash, files: hashes)
            check((try? wrong.verified(boot: boot, manifest: manifest, fx: fx, disk: lease.diskIdentity)) == nil,
                  "reject a relabelled or substituted Guest even if the receipt agrees")
        }
    } catch { check(false, "FXFG dispatch fixture completed") }
}

func checkFXFGWatch() {
    typealias C = FXFGComponent
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        .appendingPathComponent("hd2-native-checks-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    do {
        let store = try C.Store(root: folder.appendingPathComponent("beta"))
        let control = folder.appendingPathComponent("session")
        try C.initializeBoundControl(at: control)
        let lease = C.Lease(token: UUID().uuidString, version: C.bundledVersion, fxPath: "fixture", diskIdentity: "disk",
                            controlPath: control.path, supervisorPID: nil, created: Date())
        try JSONEncoder().encode([lease]).write(to: store.root.appendingPathComponent("leases.json"))
        try store.attach(lease.token, pid: getpid())
        let active = try store.active(fxPath: "fixture", diskIdentity: "disk")!
        let nonce = UUID().uuidString.lowercased()
        func sample(_ admitted: Bool, state: String = "waiting_for_target") throws -> C.RuntimeStatus {
            let value: [String: Any] = ["schema": 1, "worker_pid": Int(getpid()), "updated_at": Date().timeIntervalSince1970,
                "worker_nonce": nonce, "requested": false, "supported": true,
                "active": 0, "state": state, "compare_mode": 0, "target_admitted": admitted]
            try JSONSerialization.data(withJSONObject: value).write(to: control.appendingPathComponent("status.json"))
            return try store.status(active)
        }
        func presented(_ changes: [String: Any]) throws -> Bool {
            var raw: [String: Any] = ["schema": 1, "worker_pid": Int(getpid()), "updated_at": Date().timeIntervalSince1970,
                "worker_nonce": nonce, "requested": true, "supported": true, "active": 1,
                "state": "image_approximation_generation", "target_admitted": true,
                "vendor_dispatch_abi": 1, "vendor_dispatch_slots": 147, "wmtr_ring_observed": true,
                "image_presented_in_interval": true, "image_generated_presentations": 2]
            raw.merge(changes) { _, next in next }
            return try JSONDecoder().decode(C.RuntimeStatus.self, from: JSONSerialization.data(withJSONObject: raw)).generationPresented
        }
        let intervalFlag = "image_presented_in_interval"
        for bit in [0, 1] {
            let observed = try presented([intervalFlag: bit])
            check(observed == (bit == 1), "decode the numeric interval flag from the shipping host")
        }
        for invalid in [-1, 2, 0.5, "1"] as [Any] {
            do {
                _ = try presented([intervalFlag: invalid])
                check(false, "reject malformed presentation flags")
            } catch is DecodingError {}
        }
        let real = try presented([:])
        check(real, "only a live generated presentation may turn on the indicator")
        let negatives: [String: Any] = ["vendor_dispatch_slots": 146, "vendor_dispatch_abi": 0,
            "wmtr_ring_observed": false, "target_admitted": false, "active": 0, "requested": false,
            "state": "waiting_for_target", "image_generated_presentations": 0, "image_presented_in_interval": false]
        for (field, value) in negatives {
            let rejected = try !presented([field: value])
            check(rejected, "no active generation without " + field)
        }
        let noEpoch = try !presented(["image_presented_in_interval": NSNull()])
        check(noEpoch, "a historical cumulative count alone cannot admit an image")
        func bit() throws -> String { try String(contentsOf: control.appendingPathComponent("enabled"), encoding: .utf8) }
        var retries = 0
        try store.awaitFirstStatus(active) {
            retries += 1
            _ = try sample(false)
            return retries == 1
        }
        check(retries == 1, "first status may arrive after Steam login")
        try Data("{}".utf8).write(to: control.appendingPathComponent("status.json"))
        do {
            try store.awaitFirstStatus(active) { retries += 1; return false }
            check(false, "invalid status must not pass")
        } catch is DecodingError {}
        check(retries == 1, "invalid status must not be retried")
        let off = try sample(false)
        _ = try store.control(active, observed: off, enabled: true, origin: .bootstrap)
        check(try bit() == "0\n", "bootstrap cannot pre-enable an unadmitted target")
        let second = try C.Store(root: store.root)
        _ = try second.control(active, observed: off, enabled: false)
        _ = try store.control(active, observed: off, enabled: true, origin: .bootstrap)
        check(try !store.wantsAdmission(active, nonce: nonce), "reopened App OFF wins over racing bootstrap")
        let admitted = try sample(true)
        check((try? store.control(active, observed: admitted, enabled: true, origin: .monitor)) == nil,
              "stale monitor ON rejected even after admission")
        let revoked = try sample(false, state: "disabled")
        // The launcher takes focus between observation and the locked command.
        let delayed = try FXFGRuntime.controlResponse(store: second, lease: active, observed: admitted,
                                                       worker: "same", enabled: true, quality: true)
        check(delayed["fxfg_worker"] == .string("same") && delayed["fxfg_deferred"] == .bool(true) &&
              delayed["component_version"] == .string(active.version) && delayed["state"] == .string("waiting_for_target") &&
              delayed["active"] == .bool(false) && delayed["requested"] == .bool(false) &&
              delayed["fxfg_target_admitted"] == .bool(false), "focus loss preserves identity, not authorization")
        let waiting = try FXFGRuntime.controlResponse(store: store, lease: active, observed: revoked,
                                                       worker: "same", enabled: nil, quality: nil)
        check(waiting["state"] == .string("waiting_for_target") && waiting["fxfg_presented"] == .bool(false),
              "an outstanding intent cannot be reported as disabled or presenting")
        _ = try second.control(active, observed: revoked, enabled: false)
        let cancelled = try FXFGRuntime.controlResponse(store: store, lease: active, observed: revoked,
                                                         worker: "same", enabled: nil, quality: nil)
        check(cancelled["state"] == .string("disabled") && cancelled["active"] == .bool(false),
              "OFF cancels the pending request")
        _ = try sample(true)
        let regained = try FXFGRuntime.controlResponse(store: second, lease: active, observed: revoked,
                                                       worker: "same", enabled: true, quality: false)
        check(try bit() == "1\n" && regained["fxfg_deferred"] == .bool(false),
              "a restored focus under lock uses the admitted path")
        _ = try second.control(active, observed: try sample(false), enabled: false)
        _ = try second.control(active, observed: revoked, enabled: true, origin: .deferred)
        check(try bit() == "0\n" && store.wantsAdmission(active, nonce: nonce), "deferred ON keeps original frames until fresh admission")
        check((try? store.control(active, observed: revoked, enabled: true, origin: .monitor)) == nil,
              "observer cannot switch on before foreground admission")
        _ = try store.control(active, observed: sample(true), enabled: true, origin: .monitor)
        check(try bit() == "1\n", "new admission fulfills pending ON")
        check((try? store.stopWitness(active, nonce: UUID().uuidString)) == nil,
              "different incarnation cannot stop a session")
        try store.stopWitness(active, nonce: nonce)
        check(try bit() == "0\n", "loss of monitor channel ends generation")
        let boot = UUID().uuidString.lowercased(), digest = String(repeating: "a", count: 64)
        let ticket = FXFGRuntime.DispatchTicket(store: store, lease: active, boot: boot, digest: digest,
                    epoch: String(repeating: "b", count: 64), nonce: nonce, entryHash: digest)
        check(!ticket.watchCommand.contains(ticket.epoch), "session key absent from command line")
        let mock = ticket.watchCommand.replacingOccurrences(of: GuestScripts.liveGameProcessFunction,
            with: "hd2_live_game_pids() { echo 23; }\nprobe() { read -r sample; [ \"$sample\" = expected ] && echo '{}'; }")
            .replacingOccurrences(of: "/usr/bin/timeout 2", with: "probe")
            .replacingOccurrences(of: "/proc/$game/stat", with: folder.appendingPathComponent("stat").path)
        try ("23 (fixture) S " + String(repeating: "0 ", count: 18) + "1234\n")
            .write(to: folder.appendingPathComponent("stat"), atomically: true, encoding: .utf8)
        let probe = try CoreProcess.run("/bin/sh", ["-c", SSHTransport.quoteWitness(mock)],
                                        input: "expected\np\nw\ninvalid\n", timeout: 3)
        check(probe.status == 1 && probe.stdout == "alive\n{}\n", "fixed witness and heartbeat only; unknown operation closes channel")
        let child = Process(), requests = Pipe(), replies = Pipe()
        child.executableURL = Bundle.main.executableURL
        child.arguments = ["--fxfg-watch-probe"]
        child.standardInput = requests; child.standardOutput = replies
        try child.run()
        try requests.fileHandleForWriting.write(contentsOf: Data("probe\n".utf8))
        try requests.fileHandleForWriting.close()
        let echoed = try FXFGRuntime.watchReply(replies.fileHandleForReading.fileDescriptor, limit: 16, timeout: 3)
        child.waitUntilExit()
        check(echoed == Data("accepted".utf8) && child.terminationStatus == 0, "identical child executable with anonymous pipes accepted")
        for (text, valid) in [("alive\n", true), ("bad\nnew\n", false), ("toolong\n", false), ("", false)] {
            let pipe = Pipe()
            try pipe.fileHandleForWriting.write(contentsOf: Data(text.utf8))
            try pipe.fileHandleForWriting.close()
            let reply = try? FXFGRuntime.watchReply(pipe.fileHandleForReading.fileDescriptor, limit: 5, timeout: 0.1)
            check((reply != nil) == valid, "bounded watch response: \(text.utf8.count) bytes")
        }
    } catch { check(false, "isolated session reentry: \(error)") }
}

func runChecks() {
    checkFXFGWatch()
    checkFXFGDispatch()
    checkStablePreferenceMigration()
    checkBoundFXBootDisk()
    checkFXLifecycle()
    let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("hd2-native-checks-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    setenv("HD2FX_NATIVE_TEST_ROOT", root.path, 1)
    checkCompatibleMetalColdBoot(root: root)
    let resources = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/launch")
    setenv("HD2FX_LAUNCH_RESOURCES", resources.path, 1)
    defer { try? FileManager.default.removeItem(at: root) }

    do {
        let first = root.appendingPathComponent("image.raw")
        let moved = root.appendingPathComponent("moved.raw")
        let copy = root.appendingPathComponent("copy.raw")
        try CoreFS.atomicWrite(Data([0]), to: first)
        let disk = try GraphicsModeService.id(ofDisk: first.path)
        let directory = root.appendingPathComponent("shared-guest-mutations")
        check(GuestMutationCoordinator.currentGeneration(forDiskFileIdentity: disk) == nil &&
              !FileManager.default.fileExists(atPath: directory.path),
              "host-only display does not create a coordination store")
        func probeFromSeparateProcess(_ identity: String) throws -> String {
            let executable = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.path
            let result = try CoreProcess.run(executable, ["--isolated-guest-lease-probe", identity],
                timeout: 5, environment: ["HD2FX_NATIVE_TEST_ROOT": root.path])
            guard result.status == 0, !result.timedOut else { throw CheckFailure.failed("isolated guest lease child") }
            return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let lease = try GuestMutationCoordinator.acquire(forDiskFileIdentity: disk)
        let initial = try lease.generation()
        check((try probeFromSeparateProcess(disk)) == "BUSY",
              "a separate process cannot read a generation or acquire the same held image lease")
        check(GuestMutationCoordinator.currentGeneration(forDiskFileIdentity: disk) == nil,
              "a verified read never returns stale history while the same image is locked")
        checkThrows("BUSY", "separate owners cannot mutate the same raw image") {
            _ = try GuestMutationCoordinator.acquire(forDiskFileIdentity: disk)
        }
        let changed = try lease.markMutation()
        let unchanged = try lease.markMutation()
        check(changed == unchanged && initial != changed, "one operation marks a new generation before its first write")
        try FileManager.default.moveItem(at: first, to: moved)
        let movedID = try GraphicsModeService.id(ofDisk: moved.path)
        check(movedID == disk, "same-volume mounted image rename does not escape the held lease")
        try FileManager.default.copyItem(at: moved, to: copy)
        let copyID = try GraphicsModeService.id(ofDisk: copy.path)
        let copyLease = try GuestMutationCoordinator.acquire(forDiskFileIdentity: copyID)
        let copyGeneration = try copyLease.generation()
        copyLease.release()
        check(copyID != disk && copyGeneration != changed &&
              GuestMutationCoordinator.currentGeneration(forDiskFileIdentity: copyID) == copyGeneration,
              "another raw image can be checked independently even if its contents match")
        check((try probeFromSeparateProcess(copyID)) == "AVAILABLE " + copyGeneration,
              "a separate process can read and acquire a different image while the first is held")
        lease.release()
        check((try probeFromSeparateProcess(movedID)) == "AVAILABLE " + changed,
              "after release a separate process acquires the renamed image and observes its new generation")
        check(GuestMutationCoordinator.currentGeneration(forDiskFileIdentity: movedID) == changed,
              "generation persists after the lease and through raw-image rename")
        let readOnly = try GuestMutationCoordinator.acquire(forDiskFileIdentity: movedID)
        check((try readOnly.generation()) == changed, "a scoped read does not invalidate history")
        readOnly.release()
        let name = CoreHash.sha256(Data(("local-guest-file-v1|" + disk).utf8))
        let marker = directory.appendingPathComponent(name + ".generation")
        let lockFile = directory.appendingPathComponent(name + ".lock")
        let lockAlias = directory.appendingPathComponent("coordinator-alias")
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: lockFile.path)
        check(GuestMutationCoordinator.currentGeneration(forDiskFileIdentity: disk) == nil,
              "nonprivate coordinator inode cannot make history current")
        checkThrows("UNSAFE_PATH", "writer refuses a nonprivate coordinator inode") {
            _ = try GuestMutationCoordinator.acquire(forDiskFileIdentity: disk)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: lockFile.path)
        try FileManager.default.linkItem(at: lockFile, to: lockAlias)
        checkThrows("UNSAFE_PATH", "writer refuses a multiply linked coordinator inode") {
            _ = try GuestMutationCoordinator.acquire(forDiskFileIdentity: disk)
        }
        try FileManager.default.removeItem(at: lockAlias)
        let displaced = try GuestMutationCoordinator.acquire(forDiskFileIdentity: disk)
        try FileManager.default.moveItem(at: lockFile, to: lockAlias)
        check(mkfifo(lockFile.path, 0o600) == 0, "fixture substitutes a FIFO for the coordinator file")
        checkThrows("UNSAFE_PATH", "writer promptly refuses a FIFO coordinator path") {
            _ = try GuestMutationCoordinator.acquire(forDiskFileIdentity: disk)
        }
        checkThrows("UNSAFE_PATH", "a held lease cannot mark a mutation after the lock name was displaced") {
            _ = try displaced.markMutation()
        }
        try FileManager.default.removeItem(at: lockFile)
        try FileManager.default.moveItem(at: lockAlias, to: lockFile)
        displaced.release()
        try FileManager.default.removeItem(at: marker)
        check(GuestMutationCoordinator.currentGeneration(forDiskFileIdentity: disk) == nil,
              "missing generation marker is not current and is not written by the display")
        let recovery = try GuestMutationCoordinator.acquire(forDiskFileIdentity: disk)
        let recovered = try recovery.generation()
        recovery.release()
        check(recovered != initial && recovered != changed,
              "losing a shared marker cannot resurrect a previous configured generation")
        try CoreFS.atomicWrite(Data("corrupt".utf8), to: marker)
        check(GuestMutationCoordinator.currentGeneration(forDiskFileIdentity: disk) == nil,
              "corrupt generation does not make a remembered configuration current")
        checkThrows("UNSAFE_PATH", "mutations fail closed on a corrupt generation marker") {
            let blocked = try GuestMutationCoordinator.acquire(forDiskFileIdentity: disk)
            _ = try blocked.markMutation()
        }
        checkThrows("GRAPHICS_DISK_UNVERIFIED", "unverified paths cannot select a shared lock") {
            _ = try GuestMutationCoordinator.acquire(forDiskFileIdentity: "../foreign")
        }
    } catch {
        check(false, "isolated guest mutation coordinator fixture completed")
    }

    let helperPID = root.appendingPathComponent("overflow-helper.pid")
    let overflowScript = """
    import os, pathlib, signal, sys, time
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    pathlib.Path(sys.argv[1]).write_text(str(os.getpid()))
    sys.stdout.buffer.write(b"x" * 2097152)
    sys.stdout.flush()
    time.sleep(30)
    """
    checkThrows("OUTPUT_LIMIT", "subprocess output overflow reports its own failure") {
        _ = try CoreProcess.run("/usr/bin/python3", ["-c", overflowScript, helperPID.path], timeout: 8)
    }
    let helper = (try? String(contentsOf: helperPID, encoding: .utf8)).flatMap(Int32.init)
    if let helper {
        let alive = kill(helper, 0) == 0
        if alive { kill(helper, SIGKILL) }
        check(!alive, "subprocess output overflow reaps its helper")
    } else {
        check(false, "subprocess output overflow fixture recorded a PID")
    }

    checkThrows("FX_UNAVAILABLE", "optional game observation uses the existing credential probe") {
        _ = try NativeCoreService.perform("credential_target",
            params: ["fx_path": .string(root.appendingPathComponent("missing.app").path),
                     "observe_only": .bool(true), "observe_game": .bool(true)],
            context: CoreContext(timeout: 1), onEvent: nil)
    }

    let diagnosticFixture = """
    username: deck-user
    SteamID: 76561199012345678
    guest: /home/deck-user/.local/share/Steam
    host: /Users/developer/Library/Application Support
    ssh_key=/Users/developer/.ssh/id_ed25519
    token=fixture-secret
    """
    let redactedDiagnostic = CoreRedaction.scrub(diagnosticFixture)
    check(!redactedDiagnostic.contains("deck-user") && !redactedDiagnostic.contains("developer"),
          "diagnostic report removes usernames and personal paths")
    check(!redactedDiagnostic.contains("76561199012345678") && redactedDiagnostic.contains("[STEAM_ID]"),
          "diagnostic report removes SteamID64")
    check(!redactedDiagnostic.contains("fixture-secret") && !redactedDiagnostic.contains("id_ed25519"),
          "diagnostic report removes credentials and SSH key paths")

    for method in ["first_run_fex_build", "first_run_fex_install", "first_run_fex_recover", "first_run_fex_repair"] {
        checkThrows("CONFIRMATION_REQUIRED", "FEX action requires explicit initiation: " + method) {
            _ = try NativeCoreService.perform(method, params: [:], context: CoreContext(timeout: 1), onEvent: nil)
        }
    }

    checkThrows("CREDENTIAL_SCOPE_CHANGED", "automatic FEX repair requires the verified Guest boot") {
        _ = try NativeCoreService.perform("first_run_fex_repair", params: ["confirmed": .bool(true)],
                                          context: CoreContext(timeout: 1), onEvent: nil)
    }

    try! verifySignedRFRecoveryChannels()
    try! verifyRFRecoveryCache()

    let fexSnapshot = DeploymentSnapshot(target: "fixture", boot: UUID().uuidString, revision: "fixture", fxVersion: "fixture", osVersion: "fixture", architecture: "aarch64", steamRunning: false, gameRunning: false, freeBytes: 0,
        facts: ["fx_path": "/fixture/FX.app", "machine_id": String(repeating: "a", count: 32), "fx_executable_sha256": String(repeating: "b", count: 64), "ssh_connection": String(repeating: "c", count: 64)], values: [:])
    var fexRecord = fexSnapshot.facts.mapValues(JSONValue.string)
    fexRecord["built"] = .bool(true)
    fexRecord["audit"] = .object(["ready": .bool(true), "source": .string("87c57f0a5f2a0e87c6b994e9d91f72ac6d512ab8"), "patch": .string("85999c4f3a82063c66095d5315a661f0eed8369ed7b4b03191ed5dc8521d7926"), "executable_sha256": .string(LaunchService.verifiedFEX)])
    fexRecord["installation"] = .object(["verified": .bool(true), "installed_manifest": .string(String(repeating: "d", count: 64))])
    check(FEXWorkflow.installedDigest(fexRecord, snapshot: fexSnapshot) != nil, "FEX full installed manifest has bound build approval")
    let reviews = CoreFS.nativeData().appendingPathComponent("fex-reviews", isDirectory: true)
    try! CoreFS.ensurePrivateDirectory(reviews)
    try! JSONEncoder().encode(fexRecord).write(to: reviews.appendingPathComponent("review.json"))
    check(FEXWorkflow.verifyInstalled(tree: String(repeating: "d", count: 64), snapshot: fexSnapshot),
          "review matches the exact tree selected for the runtime probe")
    check(!FEXWorkflow.verifyInstalled(tree: String(repeating: "e", count: 64), snapshot: fexSnapshot),
          "a different preflight tree cannot inherit an installed review")
    var wrongFEXRecord = fexRecord; wrongFEXRecord["machine_id"] = .string(String(repeating: "e", count: 32))
    check(FEXWorkflow.installedDigest(wrongFEXRecord, snapshot: fexSnapshot) == nil, "FEX approval never crosses Guest identity")
    wrongFEXRecord = fexRecord; wrongFEXRecord["built"] = .bool(false)
    check(FEXWorkflow.installedDigest(wrongFEXRecord, snapshot: fexSnapshot) == nil, "Guest provenance alone cannot establish FEX approval")
    wrongFEXRecord = fexRecord; wrongFEXRecord["installation"] = .object(["verified": .bool(true)])
    check(FEXWorkflow.installedDigest(wrongFEXRecord, snapshot: fexSnapshot) == nil, "FEX executable alone is not a complete installed manifest")

    let stock199 = "f9cbb7a70e804b9930fed02fd9d1349d49d7808faace703063a9b4944bc3568e"
    check(FEXWorkflow.hasKnownLaunchIncompatibility(fxVersion: "1.9.9", architecture: "aarch64", executableSHA256: stock199),
          "known failing stock FX 1.9.9 FEX cannot inherit probe success")
    check(FEXWorkflow.hasKnownLaunchIncompatibility(fxVersion: "1.9.12", architecture: "aarch64", executableSHA256: stock199),
          "reproduced FX 1.9.12 stock FEX failure cannot inherit probe success")
    check(!FEXWorkflow.hasKnownLaunchIncompatibility(fxVersion: "1.9.13", architecture: "aarch64", executableSHA256: stock199)
          && !FEXWorkflow.hasKnownLaunchIncompatibility(fxVersion: "1.9.12", architecture: "aarch64", executableSHA256: LaunchService.verifiedFEX)
          && !FEXWorkflow.hasKnownLaunchIncompatibility(fxVersion: "1.9.12", architecture: "x86_64", executableSHA256: stock199),
          "known incompatibility does not apply to other FX versions or FEX binaries")

    var installedFEX = fexSnapshot
    installedFEX.facts["fex_runtime"] = "ready"
    let existingPlan = DeploymentPlanBuilder.build(installedFEX, profile: try! EnvironmentProfile.load(resources.deletingLastPathComponent().appendingPathComponent("environment-profile-v1.json")))
    check(existingPlan.operations.first(where: { $0.component == "fex" })?.detectionPassed == true,
          "ready installed FEX does not require a candidate archive")
    installedFEX.facts["fex_runtime"] = "failed"
    let brokenPlan = DeploymentPlanBuilder.build(installedFEX, profile: try! EnvironmentProfile.load(resources.deletingLastPathComponent().appendingPathComponent("environment-profile-v1.json")))
    check(brokenPlan.operations.first(where: { $0.component == "fex" })?.detectionPassed == false,
          "failed installed FEX never becomes ready from candidate metadata")
    let managed = ["launch": "%command%", "tool": "proton", "ipv6.all": "0"]
    let fingerprint = SSHEnvironmentBackend.configurationFingerprint(values: managed, configurationRevision: "revision")
    check(fingerprint == SSHEnvironmentBackend.configurationFingerprint(values: managed, configurationRevision: "revision"),
          "deployment revision uses managed values independently of Steam VDF metadata")
    var drift = managed; drift["tool"] = "external"
    check(fingerprint != SSHEnvironmentBackend.configurationFingerprint(values: drift, configurationRevision: "revision"),
          "external managed-value drift changes deployment revision")
    check(fingerprint != SSHEnvironmentBackend.configurationFingerprint(values: managed, configurationRevision: "other"),
          "launcher configuration drift changes deployment revision")
    // MARK: SHA-256 / bounded file reads
    check(CoreHash.sha256(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "sha256 abc")
    check(CoreHash.sha256(Data()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "sha256 empty")
    let small = root.appendingPathComponent("digest.txt")
    try! Data("payload".utf8).write(to: small)
    check(CoreHash.digestFile(root, relative: "digest.txt").0 == CoreHash.sha256(Data("payload".utf8)), "digestFile")
    let streamed = root.appendingPathComponent("streamed.txt")
    let streamSize = (1 << 20) + 1
    try! Data(repeating: 0x61, count: streamSize).write(to: streamed)
    let streamedHash = try! CoreHash.sha256File(streamed, limit: streamSize)
    check(streamedHash == "4a3f0c0c213adea174f9a3d4c13177315b588bdb2e9c1012d3d0bf0453ca0f6a", "streamed SHA-256 crosses chunk boundary")
    checkThrows("OUTPUT_LIMIT", "streamed SHA-256 rejects over-limit input") {
        _ = try CoreHash.sha256File(streamed, limit: streamSize - 1)
    }
    let link = root.appendingPathComponent("link.txt")
    try! FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: small.path)
    check(CoreHash.digestFile(root, relative: "link.txt").1 == "unsafe_path", "symlink rejected")

    let sampleGUID = "a684b582-dead-beef-98fe-f4a9a2a2cfd9"
    let samplePassword = String(repeating: "A", count: 20)
    let output = "user steamos\npassword " + samplePassword + "\nstate applied\ndisk " + sampleGUID
    check(NativeCoreService.parseOfficialCredential(output, guid: sampleGUID)?.state == "applied", "FX credential output matches the expected disk GUID")
    check(NativeCoreService.parseOfficialCredential(output.replacingOccurrences(of: "applied", with: "pending"), guid: sampleGUID)?.state == "pending",
          "FX pending and applied passwords are distinct")
    check(NativeCoreService.parseOfficialCredential(output, guid: UUID().uuidString) == nil, "another disk's FX credential is refused")
    check(NativeCoreService.parseOfficialCredential("unknown option", guid: sampleGUID) == nil, "unsupported or malformed FX responses are refused")
    for (stdout, stderr, status, timedOut) in [
        ("", "unknown option", Int32(1), false),
        ("", "no generated SSH password", Int32(1), false),
        ("", "Permission denied", Int32(1), false),
        (output + "\nextra output", "", Int32(0), false),
        (output, "", Int32(-1), true),
    ] {
        let denied = CoreProcessResult(status: status, stdout: stdout, stderr: stderr, timedOut: timedOut)
        let resolved = NativeCoreService.officialCredentialResult(denied, guid: sampleGUID)
        check(resolved == ["state": .string("unavailable")], "FX failure is generic and carries no password or subprocess output")
    }
    let pendingOutput = output.replacingOccurrences(of: "state applied", with: "state pending")
    let pending = CoreProcessResult(status: 0, stdout: pendingOutput, stderr: "", timedOut: false)
    check(NativeCoreService.officialCredentialResult(pending, guid: sampleGUID) == ["state": .string("pending")],
          "pending FX password is never forwarded")
    let imageA = SSHTransport.make(ConfigurationService.defaults(), image: String(repeating: "a", count: 64))
    let imageB = SSHTransport.make(ConfigurationService.defaults(), image: String(repeating: "b", count: 64))
    check(imageA.settings.socketPath != imageB.settings.socketPath && imageA.settings.hostKeyAlias != imageB.settings.hostKeyAlias,
          "different images never share a control socket or pinned host key")
    check(imageA.commandPrefix.contains("StrictHostKeyChecking=accept-new") && imageA.commandPrefix.contains(where: { $0.hasPrefix("UserKnownHostsFile=") }),
          "image-specific host key pinning preserves first-use and subsequent strict verification")

    // MARK: Bundled launch resources
    let resourceState = LaunchResources.gvproxyState()
    check(resourceState.state == "ready", "bundled gvproxy hash")
    check(LaunchResources.wrapperState().state == "ready", "bundled wrapper hash")
    check(LaunchResources.report()["archive_files_match"]?.boolean == true, "resource report matches")
    let nonExecutable = root.appendingPathComponent("non-executable", isDirectory: true)
    try! FileManager.default.createDirectory(at: nonExecutable, withIntermediateDirectories: true)
    for name in ["gvproxy-eim", "gvproxy-eim-wrapper"] {
        let destination = nonExecutable.appendingPathComponent(name)
        try! FileManager.default.copyItem(at: resources.appendingPathComponent(name), to: destination)
        try! FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
    }
    setenv("HD2FX_LAUNCH_RESOURCES", nonExecutable.path, 1)
    check(LaunchResources.gvproxyState().state == "not_executable", "non-executable gvproxy detected")
    check(LaunchResources.wrapperState().state == "not_executable", "non-executable wrapper detected")
    checkThrows("GVPROXY_UNAVAILABLE", "launch refuses non-executable resource") { _ = try LaunchResources.verifiedForLaunch() }
    let tamper = root.appendingPathComponent("launch", isDirectory: true)
    try! FileManager.default.createDirectory(at: tamper, withIntermediateDirectories: true)
    try! Data("tampered".utf8).write(to: tamper.appendingPathComponent("gvproxy-eim"))
    try! Data("x".utf8).write(to: tamper.appendingPathComponent("gvproxy-eim-wrapper"))
    setenv("HD2FX_LAUNCH_RESOURCES", tamper.path, 1)
    check(LaunchResources.gvproxyState().state == "hash_mismatch", "tampered resource detected")
    checkThrows("GVPROXY_UNAVAILABLE", "launch refuses tampered resource") { _ = try LaunchResources.verifiedForLaunch() }
    setenv("HD2FX_LAUNCH_RESOURCES", resources.path, 1)
    let missingDirectory = root.appendingPathComponent("missing-resources")
    _ = missingDirectory
    setenv("HD2FX_LAUNCH_RESOURCES", missingDirectory.path, 1)
    check(LaunchResources.gvproxyState().state == "missing", "missing resource detected")
    setenv("HD2FX_LAUNCH_RESOURCES", resources.path, 1)

    // MARK: FX fixture + discovery
    func makeApp(_ name: String, bundleID: String, version: String) throws -> URL {
        let app = root.appendingPathComponent("\(name).app")
        let macos = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macos, withIntermediateDirectories: true)
        let info: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundleShortVersionString": version, "CFBundleExecutable": "steamac-vm"]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: app.appendingPathComponent("Contents/Info.plist"))
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: macos.appendingPathComponent("steamac-vm"))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: macos.appendingPathComponent("steamac-vm").path)
        return app
    }
    let fx194 = try! makeApp("FX194", bundleID: "es.fxgam.steamac", version: "1.9.4")
    let fx198 = try! makeApp("FX198", bundleID: "es.fxgam.steamac", version: "1.9.8")
    let foreign = try! makeApp("Other", bundleID: "com.example.other", version: "1.0")
    check(FXDiscoveryService.identity(of: fx194.path)?.version == "1.9.4", "FX 1.9.4 identity")
    check(FXDiscoveryService.identity(of: fx198.path)?.version == "1.9.8", "FX 1.9.8 identity")
    check(FXDiscoveryService.identity(of: foreign.path)?.valid == false, "foreign bundle rejected")
    check(FXDiscoveryService.identity(of: "/tmp/not-an-app.txt") == nil, "non-app path rejected")
    let scan = FXDiscoveryService.scan(directories: [root, root])
    let rows = scan["candidates"]?.array ?? []
    check(rows.count == 2, "shallow FX directories deduplicated")
    check(scan["scope"]?.text == "shallow_application_directories_no_image_access", "scan scope excludes images")
    check(scan["known_disk_metadata"] == nil, "scan never reads image metadata")
    check(FXDiscoveryService.isShallowApp(fx194.path, in: [root]), "direct child is within shallow scope")
    check(!FXDiscoveryService.isShallowApp("/Volumes/fixture/FX.app", in: [root]), "external history is out of scope")
    let linkedScanRoot = root.appendingPathComponent("LinkedApplications")
    try! FileManager.default.createSymbolicLink(at: linkedScanRoot, withDestinationURL: root)
    check(FXDiscoveryService.scan(directories: [linkedScanRoot])["candidates"]?.array.isEmpty == true,
          "shallow scans never follow linked roots")
    let target = FXDiscoveryService.launchTarget(fxPath: fx198.path)
    check(target["fx_version"]?.text == "1.9.8", "launch target version")
    check(target["archive_files_match"]?.boolean == true, "launch target resources")
    check(target["launch"]?.text == "unverified", "launch target not launch proof")
    check(FXDiscoveryService.launchTarget(fxPath: "/tmp/missing.app")["fx_executable_present"]?.boolean == false, "missing target fails closed")

    // A renamed local test copy remains selectable and launchable without claiming publisher trust.
    let localFX = try! makeApp("Local FX", bundleID: "es.fxgam.steamtc", version: "1.9.9")
    check(FXDiscoveryService.identity(of: localFX.path)?.valid == true, "local test identity recognized")
    let localScan = FXDiscoveryService.scan(directories: [root])
    check((localScan["candidates"]?.array ?? []).contains { $0.object["path"]?.text == localFX.path && $0.object["local_test_copy"]?.boolean == true }, "local test copy visible with honest marker")
    let localExe = localFX.appendingPathComponent("Contents/MacOS/steamac-vm")
    try! FileManager.default.removeItem(at: localExe)
    try! FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: localExe)
    let signing = try! CoreProcess.run("/usr/bin/codesign", ["--force", "--sign", "-", "--identifier", "es.fxgam.steamtc", localFX.path], timeout: 20)
    check(signing.status == 0, "isolated local fixture signed")
    let localIntegrity = FXDiscoveryService.integrity(app: localFX)
    check(localIntegrity["state"]?.text == "local_copy" && localIntegrity["publisher_signature"]?.boolean == false, "local seal does not claim publisher verification")
    check(FXDiscoveryService.launchAllowed(localIntegrity), "local sealed copy allowed to start")
    check(!FXDiscoveryService.launchAllowed(["state": .string("signature_invalid")]), "broken seal never accepted")
    let originalInfo = try! Data(contentsOf: localFX.appendingPathComponent("Contents/Info.plist"))
    try! (originalInfo + Data("\n<!-- changed after signing -->\n".utf8)).write(to: localFX.appendingPathComponent("Contents/Info.plist"))
    check(!FXDiscoveryService.launchAllowed(FXDiscoveryService.integrity(app: localFX)), "modified sealed resource rejected")

    // MARK: Configuration read/save/backup/restore
    let read = try! ConfigurationService.resultRead()
    check(read["configuration"]?.object["version"]?.integer == 1, "default settings")
    let revision = read["revision"]?.text ?? ""
    check(revision == CoreHash.sha256(Data()), "empty-file revision")
    let saved = try! ConfigurationService.save(patch: .object(["ssh": .object(["port": .number(2223)])]), expectedRevision: revision)
    check(saved["saved"]?.boolean == true, "settings saved")
    check(saved["backup"]?.text == nil, "missing original has no backup")
    let afterSave = try! ConfigurationService.read()
    check(afterSave.configuration["ssh"]?.object["port"]?.integer == 2223, "settings value written")
    checkThrows("CONFIG_CHANGED", "stale revision rejected") {
        _ = try ConfigurationService.save(patch: .object(["ssh": .object(["port": .number(2224)])]), expectedRevision: revision)
    }
    checkThrows("INVALID_ARGUMENT", "port range validated") {
        _ = try ConfigurationService.save(patch: .object(["ssh": .object(["port": .number(70000)])]),
                                          expectedRevision: afterSave.revision)
    }
    checkThrows("INVALID_ARGUMENT", "unknown field rejected") {
        _ = try ConfigurationService.save(patch: .object(["unknown": .bool(true)]), expectedRevision: afterSave.revision)
    }
    checkThrows("SENSITIVE_CONFIGURATION", "secret rejected") {
        _ = try ConfigurationService.save(patch: .object(["appearance": .object(["language": .string("password=abc123")])]),
                                          expectedRevision: afterSave.revision)
    }
    let blankPatch = try! ConfigurationService.connectionPatch(host: " ", port: "", username: "\t", current: ConfigurationService.sshDefaults)
    check(blankPatch.isEmpty, "blank SSH fields keep defaults without writes")
    let onlyPort = try! ConfigurationService.connectionPatch(host: "", port: " 2223 ", username: "", current: ConfigurationService.sshDefaults)
    check(onlyPort == ["port": .number(2223)], "only populated SSH field changes")
    let customSSH: [String: JSONValue] = ["host": .string("test-vm.local"), "port": .number(2223), "username": .string("customuser")]
    check(try! ConfigurationService.connectionPatch(host: "", port: "", username: "", current: customSSH).isEmpty, "blank fields preserve saved custom connection")
    let effectiveDefaults = try! ConfigurationService.validatedSSH([:])
    check(effectiveDefaults["host"]?.text == "127.0.0.1" && effectiveDefaults["port"]?.integer == 2222 && effectiveDefaults["username"]?.text == "steamos", "initial SSH defaults need no manual input")
    for invalidPort in ["abc", "0", "65536", "22.5", "２２２２"] {
        checkThrows("INVALID_ARGUMENT", "invalid populated SSH port rejected") { _ = try ConfigurationService.connectionPatch(host: "", port: invalidPort, username: "", current: ConfigurationService.sshDefaults) }
    }
    let endpoint = try! ConfigurationService.validatedSSH(["host": .string("test-vm.local"), "port": .number(2223), "username": .string("steamos")])
    check(endpoint["host"]?.text == "test-vm.local" && endpoint["port"]?.integer == 2223, "custom SSH endpoint accepted")
    for host in ["-oProxyCommand=bad", "host; command", "user@host", ""] {
        checkThrows("INVALID_ARGUMENT", "unsafe SSH endpoint rejected") { _ = try ConfigurationService.validatedSSH(["host": .string(host)]) }
    }
    checkThrows("INVALID_ARGUMENT", "SSH forwarding port collision rejected") {
        _ = try ConfigurationService.validatedSSH(["port": .number(18094)])
    }
    let snapshot = try! ConfigurationService.snapshot(reason: "checks")
    check(FileManager.default.fileExists(atPath: snapshot["path"]?.text ?? ""), "manual backup file")
    let secondSave = try! ConfigurationService.save(patch: .object(["ssh": .object(["port": .number(2224)])]),
                                                    expectedRevision: afterSave.revision)
    check(secondSave["backup"]?.text != nil, "existing settings backed up before write")
    let restoredOK = try! ConfigurationService.restore(path: snapshot["path"]!.text!, confirmed: true)
    check(restoredOK["restored"]?.boolean == true, "settings restored")
    check(try! ConfigurationService.read().configuration["ssh"]?.object["port"]?.integer == 2223, "restored value")
    checkThrows("CONFIRMATION_REQUIRED", "restore requires confirmation") {
        _ = try ConfigurationService.restore(path: snapshot["path"]!.text!, confirmed: false)
    }
    checkThrows("UNSAFE_PATH", "restore outside backup folder rejected") {
        _ = try ConfigurationService.restore(path: "/etc/passwd", confirmed: true)
    }
    check(ConfigurationService.backups()["backups"]?.array.isEmpty == false, "backup list")

    // MARK: Performance scoped preferences (in-memory store)
    let store = MemoryPreferencesStore(["cpus": .number(8), "memMiB": .number(8192),
                                        "vulkanDriver": .string("kosmickrisp"),
                                        "metalHUD": .bool(false), "superResolution": .bool(false), "gpuMemMiB": .number(6144),
                                        "unrelated": .string("keep")])
    let rules = PerformanceRules(version: "future-build", drivers: ["kosmickrisp", "moltenvk"],
                                 writable: PerformanceDomain.editable)
    let snapshotResult = try! PerformanceConfigurationService.snapshot(store: store, rules: rules)
    check(snapshotResult["current"]?.object["cpus"]?.integer == 8, "performance snapshot")
    check(snapshotResult["effective"]?.text == "unverified", "performance not claimed effective")
    let values: [String: JSONValue] = ["cpus": .number(8), "memMiB": .number(8192),
                                       "vulkanDriver": .string("moltenvk"), "metalHUD": .bool(true),
                                       "superResolution": .bool(false)]
    let preview = try! PerformanceConfigurationService.preview(values: values, revision: snapshotResult["revision"]!.text!,
                                                               restore: false, store: store, rules: rules, probe: {})
    check(preview["changes"]?.object.count == 2, "preview changes")
    let applied = try! PerformanceConfigurationService.commit(values: values, revision: snapshotResult["revision"]!.text!,
                                                              token: preview["token"]!.text!, restore: false,
                                                              store: store, rules: rules, probe: {}, emit: { _ in })
    check(applied["status"]?.text == "saved", "performance saved")
    check(store.box.writtenKeys == [Set(["vulkanDriver", "metalHUD"])], "apply sends only changed launcher-owned settings to the store")
    check(store.box.values["unrelated"]?.text == "keep", "unrelated preference preserved")
    check(applied["can_restore"]?.boolean == true, "restore receipt recorded")
    // An otherwise valid receipt from an older launcher may include resource
    // values. Restore must ignore those rather than replaying them.
    var legacyReceipt = try! PerformanceConfigurationService.receipt()
    var legacyBefore = legacyReceipt["before"]!.object
    legacyBefore["cpus"] = .number(3)
    legacyBefore["memMiB"] = .number(4096)
    legacyBefore["gpuMemMiB"] = .number(3072)
    legacyReceipt["before"] = .object(legacyBefore)
    try! PerformanceConfigurationService.save(PerformanceConfigurationService.envelope(legacyReceipt),
        to: PerformanceConfigurationService.directory.appendingPathComponent("last.json"))
    let restorePreview = try! PerformanceConfigurationService.preview(values: nil, revision: applied["revision"]!.text!,
                                                                      restore: true, store: store, rules: rules, probe: {})
    let restoredPerformance = try! PerformanceConfigurationService.commit(values: nil, revision: applied["revision"]!.text!,
                                                                         token: restorePreview["token"]!.text!, restore: true,
                                                                         store: store, rules: rules, probe: {}, emit: { _ in })
    check(restoredPerformance["status"]?.text == "restored", "performance restored")
    check(store.box.values["cpus"]?.integer == 8 && store.box.values["memMiB"]?.integer == 8192 &&
          store.box.values["gpuMemMiB"]?.integer == 6144 && store.box.values["vulkanDriver"]?.text == "kosmickrisp",
          "legacy restore applies the driver but preserves current FX CPU, RAM and GPU")
    check(store.box.writtenKeys.count == 2 && store.box.writtenKeys.last == Set(["vulkanDriver", "metalHUD"]),
          "restore sends no native resource fields to the store")
    checkThrows("PERF_PARAMETER", "attempted resource change rejected") {
        _ = try PerformanceConfigurationService.preview(values: ["cpus": .number(10), "memMiB": .number(999),
                                                                 "vulkanDriver": .string("kosmickrisp"),
                                                                 "metalHUD": .bool(false), "superResolution": .bool(false)],
                                                        revision: try PerformanceConfigurationService.snapshot(store: store, rules: rules)["revision"]!.text!,
                                                        restore: false, store: store, rules: rules, probe: {})
    }
    checkThrows("PERF_CONFLICT", "stale performance revision rejected") {
        _ = try PerformanceConfigurationService.preview(values: values, revision: "stale", restore: false,
                                                        store: store, rules: rules, probe: {})
    }

    // MARK: Guest protocol parsing
    let guestFixture = #"{"boot":"abc","marker":true,"ipv6":{"all":"1","default":"1","eth0":"1","lo":"1"},"proxy":"none","service":"stopped","game_count":0,"steam_count":0,"steam_logged_on":false,"apps":"","vulkan":true,"fex":"h","ntdll":"n","tool":"proton-je-11.0-20261014-3","launch":"","wine_core":{},"uid":1000}"#
    let guest = try! GuestService.parse(guestFixture, expected: "GUEST_INSPECTION_FAILED")
    check(guest["boot"]?.text == "abc", "guest state parsed")
    check(guest["service"]?.text == "stopped", "guest service parsed")
    let guestHome = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try! FileManager.default.createDirectory(at: guestHome, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: guestHome) }
    check(SteamRuntime4.installPhase(4) == "installed", "Steam runtime fully installed bit admits preflight")
    check(SteamRuntime4.installPhase(4 | 0x0010_0000) == "downloading", "an old installed Runtime is not ready during download")
    check(SteamRuntime4.installPhase(4 | 0x0040_0000) == "installing", "pending Steam commit is not readiness")
    check(SteamRuntime4.installPhase(4 | 2) == "pending", "Runtime requiring update remains pending")
    check(SteamSetupClient.runtime4InstallExpression.contains("app_install 4183110")
              && !SteamSetupClient.runtime4InstallExpression.contains("4185400"),
          "Steam client queue request targets only the required Runtime")
    let runtimeValidation = GuestScripts.requestRuntime4Validation(boot: "fixture")
    check(runtimeValidation.contains("steam 'steam://validate/4183110'")
              && runtimeValidation.contains("/proc/sys/kernel/random/boot_id") && !runtimeValidation.contains("4185400"),
          "Steam validates the dedicated Runtime only on the expected Guest boot")
    let libraryRuntime = #"/home/steamos/Library "Games" 雪\archive/steamapps/common/SteamLinuxRuntime_4"#
    let input = FEXWorkflow.runtimeProbeInput(boot: "fixture", tree: "tree", runtimePath: libraryRuntime)
    let decoded = try! CoreProcess.run("/usr/bin/python3", ["-c",
        "import base64,json,sys; print(json.loads(base64.b64decode(sys.argv[1]))['runtime_path'])", input])
    check(decoded.status == 0 && decoded.stdout.trimmingCharacters(in: .newlines) == libraryRuntime,
          "FEX Runtime path survives Swift JSON encoding and Guest Python decoding")
    let noSteamLog = try! CoreProcess.run("/bin/sh", ["-c", "HOME=\"$1\"\n" + GuestScripts.state, "guest-fixture", guestHome.path])
    let unreadLogin = try! GuestService.parse(noSteamLog.stdout, expected: "GUEST_INSPECTION_FAILED")
    check(unreadLogin["steam_logged_on"]?.text == "unknown" && !GuestService.steamReady(unreadLogin),
          "missing Steam login log returns valid JSON and does not establish readiness")
    let steamLogs = guestHome.appendingPathComponent(".local/share/Steam/logs", isDirectory: true)
    try! FileManager.default.createDirectory(at: steamLogs, withIntermediateDirectories: true)
    try! Data("[Disconnected, fixture]\n\0[Logging On, fixture]\n[Logged On, fixture]\n".utf8)
        .write(to: steamLogs.appendingPathComponent("connection_log.txt"))
    let binarySteamLog = try! CoreProcess.run("/bin/sh", ["-c", "HOME=\"$1\"\n" + GuestScripts.state, "guest-fixture", guestHome.path])
    let loggedIn = try! GuestService.parse(binarySteamLog.stdout, expected: "GUEST_INSPECTION_FAILED")
    check(loggedIn["steam_logged_on"]?.boolean == true, "Steam login marker is found even when the log contains binary bytes")
    checkThrows("GUEST_INSPECTION_FAILED", "corrupt guest output rejected") {
        _ = try GuestService.parse("not json", expected: "GUEST_INSPECTION_FAILED")
    }

    let graphicsRecovery = GraphicsModeService.recoveryFailure(
        primary: CoreError("GRAPHICS_TRANSACTION_FAILED", ["reason": .string("fx_thin_dxmt_je_unavailable")]),
        rollback: CoreError("TARGET_CHANGED", ["reason": .string("/private/guest/path")]),
        stage: "UpdatingDX11Configuration")
    check(graphicsRecovery.code == "GRAPHICS_RECOVERY_REQUIRED" &&
          graphicsRecovery.details["original_code"]?.text == "GRAPHICS_TRANSACTION_FAILED" &&
          graphicsRecovery.details["reason"]?.text == "fx_thin_dxmt_je_unavailable" &&
          graphicsRecovery.details["recovery_reason"]?.text == "TARGET_CHANGED" &&
          graphicsRecovery.details["stage"]?.text == "UpdatingDX11Configuration",
          "failed rollback preserves primary graphics failure and redacts untrusted inspection details")

    do {
        let fx = "/fixture/FX.app"
        let disk = "/fixture/steam.img"
        let diskID = "7:11"
        let machine = String(repeating: "a", count: 32)
        let digest = String(repeating: "b", count: 64)
        let baseline = GraphicsModeService.Transaction(fxPath: fx, disk: disk, diskIdentity: diskID,
            machine: machine, executable: digest, revision: "fixture", stage: .armed,
            launchOverrides: ["--display", "fixture"], originalPreferenceDomain: "fixture.fx")
        let valid = try GraphicsModeService.recoveryBaseline([baseline], fxPath: fx, disk: disk,
                                                               diskID: diskID, machine: machine)
        check(valid?.originalPreferenceDomain == "fixture.fx" && valid?.launchOverrides == ["--display", "fixture"],
              "historical host recovery retains the verified launch baseline")
        let empty = try GraphicsModeService.recoveryBaseline([], fxPath: fx, disk: disk,
                                                               diskID: diskID, machine: machine)
        let clone = try GraphicsModeService.recoveryBaseline([baseline], fxPath: fx, disk: disk,
                                                               diskID: "7:12", machine: machine)
        let moved = try GraphicsModeService.recoveryBaseline([baseline], fxPath: fx, disk: "/fixture/moved.img",
                                                               diskID: diskID, machine: machine)
        check(empty == nil && clone == nil && moved == nil,
              "missing or nonexact historical host receipts never synthesize rollback")
        checkThrows("GRAPHICS_RECOVERY_REQUIRED", "copied machine name cannot override authenticated Guest identity") {
            _ = try GraphicsModeService.recoveryBaseline([baseline], fxPath: fx, disk: disk,
                diskID: diskID, machine: String(repeating: "c", count: 32))
        }
        var incomplete = baseline
        incomplete.launchOverrides = nil
        checkThrows("GRAPHICS_RECOVERY_REQUIRED", "unknown original FX launch flags cannot become rollback defaults") {
            _ = try GraphicsModeService.recoveryBaseline([incomplete], fxPath: fx, disk: disk, diskID: diskID, machine: machine)
        }
        var conflicting = baseline
        conflicting.originalPreferenceDomain = "another.fx"
        checkThrows("GRAPHICS_RECOVERY_REQUIRED", "conflicting host rollback states cannot be arbitrarily selected") {
            _ = try GraphicsModeService.recoveryBaseline([baseline, conflicting], fxPath: fx,
                                                         disk: disk, diskID: diskID, machine: machine)
        }
    } catch { check(false, "historical host recovery fixtures could not complete") }

    // SteamOS may authenticate SSH before local auto-login has supplied the user bus.
    do {
        let boot = UUID().uuidString
        func response(_ status: Int32, _ output: String = "") -> CoreProcessResult {
            .init(status: status, stdout: output, stderr: "", timedOut: false)
        }
        var calls = 0, waits = 0
        let ready = try GuestService.awaitUserSession(boot: boot, context: CoreContext(timeout: 5),
                                                       verifyEndpoint: { "instance-1" }, requireIdle: true,
                                                       onWaiting: { waits += 1 }) { _, _ in
            calls += 1
            return response(0, boot)
        }
        check(ready == boot && calls == 1 && waits == 0, "ready SteamOS does not wait")
        calls = 0
        let delayed = try GuestService.awaitUserSession(boot: nil, context: CoreContext(timeout: 5),
                                                         verifyEndpoint: { "instance-1" }, requireIdle: true,
                                                         onWaiting: { waits += 1 }) { command, _ in
            calls += 1
            if calls == 1 { return response(10, boot) }
            check(command.hasPrefix("set -- " + boot), "wait is tied to the original boot")
            return response(0, boot)
        }
        check(delayed == boot && calls == 2 && waits == 1, "one event and one bounded wait resume the original request")
        for (status, expected): (Int32, String) in [(11, "TARGET_CHANGED"), (12, "STEAMOS_START_FAILED"), (14, "STEAMOS_SESSION_UNVERIFIED"),
                                                    (13, "GAME_RUNNING"), (124, "STEAMOS_LOGIN_TIMEOUT")] {
            checkThrows(expected, "readiness returns " + expected) {
                _ = try GuestService.awaitUserSession(boot: boot, context: CoreContext(timeout: 5),
                                                      verifyEndpoint: { "instance-1" }, requireIdle: true,
                                                      onWaiting: {}) { _, _ in response(status) }
            }
        }
        let cancelled = CoreContext(timeout: 5)
        checkThrows("CANCELLED", "cancelled readiness cannot proceed") {
            _ = try GuestService.awaitUserSession(boot: boot, context: cancelled, verifyEndpoint: { "instance-1" },
                                                  requireIdle: true, onWaiting: { cancelled.cancel() }) { _, _ in
                try cancelled.check()
                return response(10, boot)
            }
        }
        var instance = "instance-1"
        checkThrows("TARGET_CHANGED", "readiness rejects a replaced FX instance") {
            _ = try GuestService.awaitUserSession(boot: boot, context: CoreContext(timeout: 5),
                                                  verifyEndpoint: { instance }, requireIdle: true, onWaiting: {}) { _, _ in
                instance = "instance-2"
                return response(0, boot)
            }
        }
    } catch {
        check(false, "SteamOS readiness fixtures: " + String(describing: error))
    }

    do {
        let boot = UUID().uuidString
        func response(_ status: Int32, _ output: String = "") -> CoreProcessResult {
            .init(status: status, stdout: output, stderr: "", timedOut: false)
        }
        let pending = response(10, "steam_signin_transition")
        let positive = response(0, "steam_login_ready")
        var checks = 0, waiting: [GuestService.SteamLoginEvidence] = []
        let ready = try GuestService.awaitSteamLogin(boot: boot, context: CoreContext(timeout: 10),
                                                       verifyHost: { "fx/disk/listener/A" }, onWaiting: { waiting.append($0) }) { command, timeout in
            checks += 1
            check(command.contains(boot) && command.contains("LC_ALL=C") &&
                  command.contains("steamac-steam-signin") && !command.contains("sha256sum"),
                  "Steam readiness stays scoped to current boot without component inventory")
            check(timeout <= 100, "Steam readiness retains the existing upper bound")
            return checks == 1 ? pending : positive
        }
        check(ready == .ready && checks == 2 && waiting == [.accountTransition],
              "one lightweight probe plus one Guest wait; inherited login cache is not evidence")
        let stale = try GuestService.steamLoginEvidence(response(10, "steam_login_stale"))
        check(stale == .staleLogin, "stale Steam log classifies without allowing launch")
        let spoofed = try GuestService.steamLoginEvidence(response(10, "steam_login_ready"))
        check(spoofed == .unverified, "nonzero status cannot promote a positive readiness string")
        let existingGame = try GuestService.steamLoginEvidence(response(13))
        check(existingGame == .gameAlreadyRunning, "pre-existing game has a separate readiness outcome")
        checkThrows("STEAM_START_FAILED", "zero exit without positive evidence does not authorize dispatch") {
            _ = try GuestService.steamLoginEvidence(response(0, "steam_login_in_progress"))
        }
        checkThrows("SSH_DISCONNECTED", "Steam readiness distinguishes SSH transport loss") {
            _ = try GuestService.steamLoginEvidence(response(255))
        }
        var endpoint = "fx/disk/listener/A"
        checkThrows("TARGET_CHANGED", "Steam readiness rejects listener replacement at read-back") {
            _ = try GuestService.awaitSteamLogin(boot: boot, context: CoreContext(timeout: 10),
                                                  verifyHost: { endpoint }, onWaiting: { _ in }) { _, _ in
                endpoint = "fx/disk/listener/B"
                return positive
            }
        }
        checkThrows("TARGET_CHANGED", "Steam readiness rejects changed Guest boot") {
            _ = try GuestService.steamLoginEvidence(response(11))
        }
        do {
            _ = try GuestService.awaitSteamLogin(boot: boot, context: CoreContext(timeout: 10),
                                                  verifyHost: { "fx/disk/listener/A" }, onWaiting: { _ in }) { _, _ in
                response(10, "steam_service_starting")
            }
            check(false, "not-ready service cannot authorize dispatch")
        } catch let error as CoreError {
            check(error.code == "STEAM_START_FAILED" && error.details["reason"]?.text == "steam_service_starting",
                  "not-ready service reports a specific reason without exposing guest logs")
        }
    } catch {
        check(false, "Steam readiness fixtures: " + String(describing: error))
    }

    // MARK: Native dispatch contract
    let handshake = try! NativeCoreService.perform("handshake", params: [:], context: CoreContext(timeout: 5), onEvent: nil)
    check(handshake.result["protocol_min"]?.integer == 1, "handshake protocol")
    check(handshake.result["python_required"]?.boolean == false, "handshake no python")
    let system = try! NativeCoreService.perform("get_system_info", params: [:], context: CoreContext(timeout: 5), onEvent: nil)
    check(system.result["arch"]?.text == "arm64", "system arch")
    check(system.result["native_runtime"]?.text == "Swift Native Core", "native runtime")
    let dependencies = try! NativeCoreService.perform("get_dependencies", params: [:], context: CoreContext(timeout: 5), onEvent: nil)
    let dependencyRows = dependencies.result["items"]?.array.compactMap(\.object) ?? []
    check(!dependencyRows.contains(where: { $0["name"]?.text == "Python" }), "no Python dependency row")
    check((dependencies.result["items"]?.array.count ?? 0) > 0, "dependency rows")
    let catalog = try! NativeCoreService.perform("get_legacy_catalog", params: [:], context: CoreContext(timeout: 5), onEvent: nil)
    check((catalog.result["operations"]?.array.count ?? 0) > 10, "native catalog")
    check(catalog.result["runtime"]?.text == "swift_native_core", "catalog runtime")
    let settings = try! NativeCoreService.perform("read_configuration", params: [:], context: CoreContext(timeout: 5), onEvent: nil)
    check(settings.result["revision"]?.text != nil, "dispatch read configuration")
    checkThrows("CONFIRMATION_REQUIRED", "dispatch confirmation gate") {
        _ = try NativeCoreService.perform("save_configuration", params: ["expected_revision": .string("x")],
                                          context: CoreContext(timeout: 5), onEvent: nil)
    }

    // MARK: Localization catalogs
    let catalogURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/native-locales.json")
    let catalogs = (try? JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as? [String: [String: String]]) ?? [:]
    check(catalogs.count == 10, "ten language catalogs")
    let nativeKeys = ["ui.native.backup", "ui.native.backupHelp", "ui.native.backupCreate",
                      "ui.native.backupNone", "ui.native.backupRestore", "ui.native.backupDone",
                      "ui.native.restoreDone", "ui.update.frequency", "ui.update.skipVersion",
                      "ui.network.stun.scope"]
    check(catalogs.allSatisfy { pair in nativeKeys.allSatisfy { pair.value[$0] != nil } }, "native keys complete")

    print("TOTAL \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
}

@main
struct NativeCoreChecksEntry {
    static func main() {
        if CommandLine.arguments.dropFirst().first == "--isolated-guest-lease-probe" {
            // Never run the helper against a default (real App Support) store.
            guard CommandLine.arguments.count == 3,
                  let root = ProcessInfo.processInfo.environment["HD2FX_NATIVE_TEST_ROOT"],
                  URL(fileURLWithPath: root).lastPathComponent.hasPrefix("hd2-native-checks-") else { exit(2) }
            let identity = CommandLine.arguments[2]
            let observed = GuestMutationCoordinator.currentGeneration(forDiskFileIdentity: identity)
            do {
                let lease = try GuestMutationCoordinator.acquire(forDiskFileIdentity: identity)
                defer { lease.release() }
                let token = try lease.generation()
                guard token == observed else { exit(3) }
                print("AVAILABLE " + token)
            } catch let error as CoreError where error.code == "BUSY" && observed == nil {
                print(error.code)
            } catch { exit(4) }
            return
        }
        if CommandLine.arguments.contains("--fxfg-watch-probe") {
            guard FXFGRuntime.trustedWatchParent,
                  (try? FXFGRuntime.watchReply(STDIN_FILENO, limit: 16, timeout: 2)) == Data("probe".utf8) else { exit(2) }
            print("accepted")
            return
        }
        if CommandLine.arguments.contains("--fxfg-watch-only") {
            checkFXFGWatch()
            exit(failed == 0 ? 0 : 1)
        }
        if CommandLine.arguments.contains("--fxfg-dispatch-only") {
            checkFXFGDispatch()
            exit(failed == 0 ? 0 : 1)
        }
        if CommandLine.arguments.contains("--boot-disk-only") {
            checkBoundFXBootDisk()
            exit(failed == 0 ? 0 : 1)
        }
        runChecks()
    }
}


func verifySignedRFRecoveryChannels() throws {
    let key = Curve25519.Signing.PrivateKey()
    let pinned = key.publicKey.rawRepresentation.base64EncodedString()
    let beta = try FEXWorkflow.SignedRFFallback(bundleID: NativeReleaseService.betaBundleID,
        version: "1.6.0-beta.7", build: 7, configuredChannel: "beta", distributionReady: true, key: pinned)
    let stable = try FEXWorkflow.SignedRFFallback(bundleID: NativeReleaseService.bundleID,
        version: "1.5.1", build: 7, configuredChannel: "stable", distributionReady: false, key: pinned)
    check(beta.base.path.hasSuffix("/v1.6.0-beta.7") && beta.manifestName == "beta-update-manifest"
          && beta.archiveRoot == NativeReleaseService.betaRoot, "RF FEX fallback selects its exact Beta assets and App root")
    check(stable.base.path.hasSuffix("/v1.5.1") && stable.manifestName == "update-manifest-v3"
          && stable.archiveRoot == ComponentUpdate.rootName, "RF FEX fallback preserves existing Stable asset and root contract")

    let digest = String(repeating: "b", count: 64)
    func manifest(_ channel: String, _ version: String, build: Int = 7) throws -> (Data, String) {
        let beta = channel == "beta"
        func artifact(_ name: String, tagVersion: String) -> [String: Any] {
            ["url": "https://github.com/" + NativeUpdateHTTP.repository + "/releases/download/v" + tagVersion + "/" + name,
             "length": 10, "sha256": digest, "expandedBytes": 20]
        }
        let modules = ["rf-fex", "proton-je"].map { id -> [String: Any] in
            ["id": id, "version": "fixture", "path": ComponentUpdate.destinations[id]!, "treeSHA256": digest,
             "artifact": artifact((beta ? "beta-" : "") + id + "-" + digest + ".zip", tagVersion: beta ? "1.6.0-beta.6" : version)]
        }
        let data = try JSONSerialization.data(withJSONObject: [
            "schema": 3, "bundleID": beta ? NativeReleaseService.betaBundleID : NativeReleaseService.bundleID,
            "version": version, "build": build, "channel": channel, "platform": "macOS", "architecture": "arm64",
            "minimumSystemVersion": "14.0", "archive": "unused-fixture.zip", "length": 100, "sha256": digest,
            "components": ["protocolVersion": 1, "minimumBaseBuild": 1, "targetTreeSHA256": digest,
                           "targetBytes": 60, "core": artifact((beta ? "HELLDIVERS2-FX-Launcher-v" : "HD2FXNative-v") + version + "-core-arm64.zip", tagVersion: version),
                           "modules": modules]
        ])
        return (data, try key.signature(for: data).base64EncodedString())
    }
    let (b, bs) = try manifest("beta", "1.6.0-beta.7")
    let (s, ss) = try manifest("stable", "1.5.1")
    let betaModule = try beta.module(manifest: b, base64Signature: bs)
    let stableModule = try stable.module(manifest: s, base64Signature: ss)
    check(betaModule.id == "rf-fex" && betaModule.artifact.url.path.contains("/v1.6.0-beta.6/beta-rf-fex-"),
          "RF FEX recovery uses verified immutable Beta module references")
    check(stableModule.id == "rf-fex", "RF FEX recovery accepts the exact Stable module")
    checkThrows("ARTIFACT_UNAVAILABLE", "signed Stable metadata never becomes Beta recovery input") {
        _ = try beta.module(manifest: s, base64Signature: ss)
    }
    checkThrows("ARTIFACT_UNAVAILABLE", "signed Beta metadata never becomes Stable recovery input") {
        _ = try stable.module(manifest: b, base64Signature: bs)
    }
    checkThrows("ARTIFACT_HASH", "RF FEX recovery rejects signature and metadata mismatch") {
        _ = try beta.module(manifest: b, base64Signature: ss)
    }
    checkThrows("ARTIFACT_UNAVAILABLE", "RF FEX recovery refuses mismatching signed Beta build") {
        let (data, signature) = try manifest("beta", "1.6.0-beta.7", build: 8)
        _ = try beta.module(manifest: data, base64Signature: signature)
    }
    checkThrows("ARTIFACT_UNAVAILABLE", "manual-only Beta cannot inherit a trust root for RF FEX downloads") {
        _ = try FEXWorkflow.SignedRFFallback(bundleID: NativeReleaseService.betaBundleID,
            version: "1.6.0-beta.7", build: 7, configuredChannel: "beta", distributionReady: false, key: pinned)
    }
    checkThrows("ARTIFACT_UNAVAILABLE", "Beta RF FEX recovery rejects the Stable trust root") {
        _ = try FEXWorkflow.SignedRFFallback(bundleID: NativeReleaseService.betaBundleID,
            version: "1.6.0-beta.7", build: 7, configuredChannel: "beta", distributionReady: true, key: "JS/1dpmKP98EkSUxJU5BTnBpiMiQWgRVGdpx9anV9GI=")
    }
}


func verifyRFRecoveryCache() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: "/private/var/tmp", isDirectory: true)
        .appendingPathComponent("rf-cache-check-" + UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }
    let source = root.appendingPathComponent("verified-source", isDirectory: true)
    try fm.createDirectory(at: source, withIntermediateDirectories: false)
    let bytes = Data([1, 2, 3])
    try bytes.write(to: source.appendingPathComponent("fixture"))
    let cache = FEXWorkflow.RFRecoveryCache(base: root.appendingPathComponent("shared-cache", isDirectory: true))
    func verify(_ deployment: URL) throws -> Data {
        let location = deployment.appendingPathComponent("RF-FEX/fixture")
        guard CoreFS.noSymlink(location), let saved = try? Data(contentsOf: location), saved == bytes else { throw CoreError("ARTIFACT_HASH") }
        return saved
    }
    checkThrows("ARTIFACT_UNAVAILABLE", "cold RF FEX cache does not claim local availability") {
        _ = try cache.load(verify)
    }
    checkThrows("ARTIFACT_HASH", "RF FEX cache never publishes a rejected stage") {
        try cache.retain(root: source) { _ in throw CoreError("ARTIFACT_HASH") }
    }
    let empty = try fm.contentsOfDirectory(atPath: cache.base.path)
    check(empty.isEmpty, "RF FEX rejected stage cleans up only its own temporary directory")
    try cache.retain(root: source) { _ = try verify($0) }
    try fm.removeItem(at: source)
    let loaded = try cache.load(verify)
    check(loaded == bytes, "validated RF FEX cache reads offline after original payload disappears")
    var overwrote = false
    try cache.retain(root: root) { _ in overwrote = true }
    check(!overwrote, "a second RF FEX cache publication leaves the existing entry alone")
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cache.entry.path)
    checkThrows("ARTIFACT_UNAVAILABLE", "RF FEX cache does not trust a non-private entry") { _ = try cache.load(verify) }
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cache.entry.path)
    try Data([9]).write(to: cache.entry.appendingPathComponent("RF-FEX/fixture"))
    checkThrows("ARTIFACT_HASH", "RF FEX cache fully revalidates previously published bytes") { _ = try cache.load(verify) }
    let linked = root.appendingPathComponent("linked-cache")
    try fm.createSymbolicLink(at: linked, withDestinationURL: cache.base)
    let linkedCache = FEXWorkflow.RFRecoveryCache(base: linked)
    checkThrows("ARTIFACT_UNAVAILABLE", "RF FEX cache refuses a symlink directory for reads") { _ = try linkedCache.load(verify) }
    checkThrows("UNSAFE_PATH", "RF FEX cache refuses a symlink directory for publication") {
        try linkedCache.retain(root: root) { _ in }
    }
}

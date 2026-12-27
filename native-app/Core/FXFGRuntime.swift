import Foundation
import Metal
import MetalFX

/// App-side lifecycle adapter. This never changes a saved FX preference or Guest
/// setting and never starts/stops FX for a component update/control request.
enum FXFGRuntime {
    static let requestKey = "NativeBetaMetalFXFrameGenerationRequested"
    static var requested: Bool {
        FXFGComponent.productionPublicKey != nil && Bundle.main.bundleIdentifier == "com.lsjop.helldivers2fx.native.phase1.beta"
            && UserDefaults.standard.bool(forKey: requestKey)
    }
    struct Plan {
        let store: FXFGComponent.Store
        let lease: FXFGComponent.Lease
        let arguments: [String]
        let environment: [String]
    }
    static func productionStore() throws -> FXFGComponent.Store? {
        guard Bundle.main.bundleIdentifier == "com.lsjop.helldivers2fx.native.phase1.beta",
              let key = FXFGComponent.productionPublicKey else { return nil }
        #if FXFG_INTERNAL_ACCEPTANCE
        let base = CandidateIdentity.storage
        #else
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #endif
        let root = try FXFGComponent.dataRoot(applicationSupport: base,
                     bundleID: "com.lsjop.helldivers2fx.native.phase1.beta", channel: "beta")
        let store = try FXFGComponent.Store(root: root, trust: .init(key: key, channel: "beta", minimumRevision: UserDefaults.standard.integer(forKey: "FXFGFeedRevision.beta")), bundled: Bundle.main.resourceURL?.appendingPathComponent("FXFG"))
        try? store.cleanup()
        return store
    }
    static func host(fx: URL, tool: String, supportsMetalFX: Bool) throws -> FXFGComponent.Host {
        let bundle = Bundle(url: fx)
        let vendor = fx.appendingPathComponent("Contents/Frameworks/libwmtr_host.dylib")
        return .init(fxVersion: bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                     fxBuild: bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
                     fxGitCommit: bundle?.object(forInfoDictionaryKey: "SteamacGitCommit") as? String ?? "",
                     officialWMTRSHA256: FXFGComponent.digest(try Data(contentsOf: vendor, options: .mappedIfSafe)),
                     macOS: { let v = ProcessInfo.processInfo.operatingSystemVersion; return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)" }(),
                     architecture: "arm64", protonMode: tool, graphicsMode: "dx11-dxmt", wmtrABI: 1,
                     metalFXSupported: supportsMetalFX)
    }
    static var deviceSupported: Bool {
        guard FXFGComponent.productionPublicKey != nil else { return false }
        if #available(macOS 26.0, *), let device = MTLCreateSystemDefaultDevice() {
            return MTLFXFrameInterpolatorDescriptor.supportsDevice(device)
        }
        return false
    }
    static func prepare(fx: URL, diskIdentity: String, tool: String, supportsMetalFX: Bool,
                        guest: FXFGComponent.GuestBootPreparation?) throws -> Plan? {
        #if FXFG_INTERNAL_ACCEPTANCE
        guard CandidateIdentity.bound(fx, diskIdentity) else { return nil }
        #endif
        guard UserDefaults.standard.bool(forKey: requestKey), let guest, let store = try productionStore() else { return nil }
        try store.retireIdle(fxPath: fx.path, diskIdentity: diskIdentity)
        let control = store.root.appendingPathComponent("sessions").appendingPathComponent(UUID().uuidString)
        let verifiedHost = try host(fx: fx, tool: tool, supportsMetalFX: supportsMetalFX)
        // No session directory is exposed to a worker until immutable selection and
        // lease reservation have committed under the same cross-process lock.
        guard let (directory, manifest, lease) = try store.reserveSelected(host: verifiedHost, fxPath: fx.path,
                                diskIdentity: diskIdentity, control: control, guest: guest),
              manifest.files.contains(where: { $0.path == "FXFGInputs.metallib" }) else { return nil }
        try FileManager.default.createDirectory(at: control.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try FXFGComponent.initializeBoundControl(at: control, quality: UserDefaults.standard.bool(forKey: FXFGComponent.qualityKey))
        let epoch = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
        epochs.bind(epoch, to: lease, digest: guest.deploymentSHA256)
        return Plan(store: store, lease: lease, arguments: ["--wmtr-lib", directory.appendingPathComponent("libwmtr_host.dylib").path],
                    environment: ["PROTON_FX_FXFG_VENDOR=\(fx.appendingPathComponent("Contents/Frameworks/libwmtr_host.dylib").path)",
                        // A signed payload still needs an owned render window before interpolation.
                        "PROTON_FX_FXFG_CONTROL=\(control.path)", "PROTON_FX_FXFG_BOUND_SESSION=1",
                        "PROTON_FX_FXFG_SESSION_KEY=\(epoch)",
                        "PROTON_FX_FXFG_IMAGE=1", "PROTON_FX_FXFG_OFFSCREEN_REAL=1",
                        "PROTON_FX_FXFG_INPUT_LIBRARY=\(directory.appendingPathComponent("FXFGInputs.metallib").path)", "WMTR_DRAWABLES=3"] + FXFGComponent.workerProfile(manifest))
    }
    static func attach(_ plan: Plan?, fx: URL, context: CoreContext) throws {
        guard let plan else { return }
        let rows = try LaunchService.processTable(context: context)
        let pid = try LaunchService.fxSupervisorPID(rows: rows, executable: LaunchService.normalizedExecutable(fx))
        let workers = rows.values.filter { $0.pid != pid && LaunchService.normalizedCommand($0.command) == LaunchService.normalizedExecutable(fx)
            && LaunchService.descendant($0.pid, of: pid, rows: rows) }
        guard workers.count == 1, let worker = workers.first else { throw FXFGComponent.Failure.busy }
        try plan.store.attach(plan.lease.token, pid: Int32(pid), lifetime: rows[pid]?.start,
                              worker: Int32(worker.pid), workerLifetime: worker.start)
    }
    static func observe(fx: URL, diskIdentity: String, enabled: Bool?, quality: Bool? = nil, expectedWorker: String? = nil, context: CoreContext, phase: (ActivationPhase) -> Void = { _ in }) throws -> [String: JSONValue] {
        guard let store = try productionStore(), var lease = try store.active(fxPath: fx.path, diskIdentity: diskIdentity) else { return ["state": .string("waiting_for_component")] }
        phase(.hostTopology)
        let rows = try LaunchService.processTable(context: context)
        let executable = LaunchService.normalizedExecutable(fx)
        let actualSupervisor = try LaunchService.fxSupervisorPID(rows: rows, executable: executable)
        let supervisor = lease.supervisorPID ?? Int32(actualSupervisor)
        if lease.supervisorPID != nil {
            guard actualSupervisor == Int(supervisor), lease.supervisorStart == rows[actualSupervisor]?.start,
                  lease.supervisorStart != nil else { throw FXFGComponent.Failure.busy }
        }
        phase(.hostStatus)
        let status = try store.status(lease)
        phase(.hostTopology)
        guard let worker = rows[status.worker_pid], LaunchService.normalizedCommand(worker.command) == executable,
              LaunchService.descendant(status.worker_pid, of: Int(supervisor), rows: rows) else { throw FXFGComponent.Failure.busy }
        phase(.hostLibrary)
        guard let library = lease.libraryPath else { throw FXFGComponent.Failure.integrity }
        let mapped = try CoreProcess.run("/usr/sbin/lsof", ["-p", String(status.worker_pid), "-Fn"], timeout: 5, context: context)
        guard mapped.status == 0, mapped.stdout.split(separator: "\n").contains(Substring("n" + library)) else { throw FXFGComponent.Failure.integrity }
        phase(.hostTopology)
        if let recorded = lease.workerPID {
            guard recorded == Int32(status.worker_pid), lease.workerStart == worker.start, lease.workerStart != nil else { throw FXFGComponent.Failure.busy }
        }
        if lease.supervisorPID == nil {
            try store.attach(lease.token, pid: Int32(actualSupervisor), lifetime: rows[actualSupervisor]?.start,
                             worker: Int32(worker.pid), workerLifetime: worker.start)
            guard let recovered = try store.active(fxPath: fx.path, diskIdentity: diskIdentity) else { throw FXFGComponent.Failure.busy }
            lease = recovered
        }
        try context.check()
        let workerIdentity = FXFGComponent.digest(Data((lease.token + "|" + status.worker_nonce).utf8))
        if let expectedWorker, expectedWorker != workerIdentity { throw FXFGComponent.Failure.busy }
        phase(.hostCompatibility)
        let compatible: Bool
        if let tool = lease.protonMode, let host = try? host(fx: fx, tool: tool, supportsMetalFX: deviceSupported) {
            compatible = (try? store.compatibleVersion(lease.version, libraryPath: library, host: host)) == true
        } else { compatible = false }
        if !compatible || (try? store.isRevoked(lease.version)) == true {
            _ = try store.control(lease, observed: status, enabled: false)
            return ["state": .string("image_fallback"), "active": .bool(false), "requested": .bool(status.requested),
                    "supported": .bool(status.supported), "component_version": .string(lease.version)]
        }
        if enabled == true && !status.targetAdmitted {
            _ = try store.control(lease, observed: status, enabled: true, origin: .deferred, quality: quality)
            return ["state": .string("waiting_for_target"), "active": .bool(false), "requested": .bool(false),
                    "supported": .bool(status.supported), "component_version": .string(lease.version)]
        }
        if let enabled { _ = try store.control(lease, observed: status, enabled: enabled, quality: quality) }
        guard abs(Date().timeIntervalSince1970-status.updated_at) < 3 else { throw FXFGComponent.Failure.busy }
        return ["state": .string(status.state), "fxfg_worker": .string(workerIdentity), "fxfg_quality": status.quality.map(JSONValue.bool) ?? .null,
                "active": .bool(status.generationPresented),
                "fxfg_presented": .bool(status.generationPresented),
                "fxfg_target_admitted": .bool(status.targetAdmitted),
                "fxfg_ring_observed": .bool(status.ringObserved),
                "requested": .bool(status.requested), "supported": .bool(status.supported), "component_version": .string(lease.version)]
    }
}

extension FXFGRuntime {
    // A prior successful deployment only authorizes reserving the matching
    // signed pair. Every dispatch checks the current boot and actual files.
    static func receipt(_ store: FXFGComponent.Store, fx: URL, disk: String) -> URL {
        store.root.appendingPathComponent("guest-" + FXFGComponent.digest(Data((fx.path + "|" + disk).utf8)) + ".json")
    }

    static func cachedGuest(fx: URL, disk: String) -> FXFGComponent.GuestBootPreparation? {
        guard requested, let store = try? productionStore() else { return nil }
        let file = receipt(store, fx: fx, disk: disk)
        var info = stat()
        guard lstat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
              info.st_mode & 0o077 == 0, info.st_nlink == 1, (1...16384).contains(info.st_size) else { return nil }
        return try? JSONDecoder().decode(FXFGComponent.GuestBootPreparation.self, from: Data(contentsOf: file))
    }

    struct Receipt: Decodable {
        let boot, sha256: String
        let files: [String: String]
        var prefix: String? = nil

        func verified(boot expected: String, manifest: FXFGComponent.Manifest, fx: URL,
                      disk: String) throws -> FXFGComponent.GuestBootPreparation {
            let result = FXFGComponent.GuestBootPreparation(fxPath: fx.path, diskIdentity: disk,
                baseTool: GuestService.protonFX, version: manifest.version, deploymentSHA256: sha256, deployedFiles: files)
            guard boot == expected, result.matches(manifest, fxPath: fx.path, diskIdentity: disk) else {
                throw FXFGComponent.Failure.integrity
            }
            return result
        }
    }

    private static let dispatcher = "Guest/dispatch.pyz"
    private static func command(_ pin: String) -> String {
        // Verify before running any code from the Guest archive. Isolated Python
        // excludes user packages and working-directory imports.
        #"""
        /usr/bin/python3 -I -B -c 'import hashlib,os,runpy,sys; p="/run/user/%d/fxfg-%s.pyz"%(os.getuid(),sys.argv.pop(1)); f=os.open(p,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK); b=os.read(f,1048577); (len(b)<=1048576 and hashlib.sha256(b).hexdigest()=="\#(pin)") or sys.exit(1); sys.argv.extend([sys.stdin.readline().strip()] if sys.argv[1] in ("arm","witness","disarm") else []); runpy.run_path("/proc/self/fd/%d"%f,run_name="__main__")' \#(pin)
        """#
    }

    static func usesUnifiedPackage(fx: URL) -> Bool {
        guard LauncherDistribution.isBeta, let info = Bundle(url: fx),
              info.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == "1.12.1" else { return false }
        return deviceSupported
    }

    enum PreparationFailure: Error { case prefix }

    static func stage(fx: URL, disk: String, session: GuestSession, transport: SSHTransport,
                      context: CoreContext, unifiedInstall: Bool = false, verifyOnly: Bool = false, prepareInputs: (() throws -> Void)? = nil) throws -> FXFGComponent.GuestBootPreparation? {
        #if FXFG_INTERNAL_ACCEPTANCE
        guard CandidateIdentity.bound(fx, disk) else { return nil }
        #endif
        guard requested || unifiedInstall, context.verifiedSSHDiskFile == disk, !disk.isEmpty,
              UUID(uuidString: session.boot)?.uuidString.lowercased() == session.boot,
              let store = try productionStore() else { return nil }
        let file = receipt(store, fx: fx, disk: disk)
        var committed = verifyOnly
        defer { if !committed { _ = unlink(file.path) } }
        let host = try host(fx: fx, tool: GuestService.protonFX, supportsMetalFX: deviceSupported)
        guard let (dir, manifest) = try store.selected(host: host), let pair = manifest.guestRuntime else { return nil }
        try FXFGComponent.requireProductionGuest(manifest)
        let boot = session.boot
        let args = "\(boot) \(pair.deploymentManifestSHA256)"
        // Bound this optional work independently from the remaining Steam launch budget.
        let provision = manifest.files.contains { $0.path == "Compatible/release.json" }
        var deadline = min(CoreClock.monotonic + 45, context.deadline - 45)
        func remaining(_ limit: Double) throws -> Double {
            let seconds = min(limit, deadline - CoreClock.monotonic)
            guard seconds > 0 else { throw FXFGComponent.Failure.busy }
            return seconds
        }
        guard let entry = manifest.files.first(where: { $0.path == dispatcher }), entry.bytes <= 1048576 else { return nil }
        let command = command(entry.sha256)
        var response = try transport.run("\(command) check \(args)", timeout: remaining(6), context: context)
        // The final ticket path may validate but never install under a live title.
        if verifyOnly && response.status == 73 { throw PreparationFailure.prefix }
        if response.status != 0 {
            let name = "fxfg-upload-" + UUID().uuidString
            let create = try transport.run("""
                set -eu
                [ "$(cat /proc/sys/kernel/random/boot_id)" = "\(boot)" ] || exit 1
                umask 077
                uid=$(id -u)
                base=/run/user/$uid
                [ "$(stat -c '%u:%a' "$base")" = "$uid:700" ] || exit 1
                mkdir "$base/\(name)"
                printf '%s' "$uid"
                """, timeout: remaining(3), context: context)
            guard create.status == 0, let uid = UInt32(create.stdout), uid > 0, String(uid) == create.stdout else { return nil }
            let path = "/run/user/\(uid)/\(name)"
            let archive = path + "/dispatch.pyz"
            defer { _ = try? transport.run("rm -f -- \(archive); rmdir -- \(path)", timeout: 2) }
            try transport.upload(dir.appendingPathComponent(dispatcher), to: archive, context: context, timeout: remaining(5))
            guard try transport.run("""
                set -eu
                [ "$(cat /proc/sys/kernel/random/boot_id)" = "\(boot)" ]
                chmod 600 \(archive)
                echo '\(entry.sha256)  \(archive)' | sha256sum -c - >/dev/null
                mv -T -- \(archive) /run/user/\(uid)/fxfg-\(entry.sha256).pyz
                """, timeout: remaining(3), context: context).status == 0 else { return nil }
            response = try transport.run("\(command) check \(args)", timeout: remaining(6), context: context)
            if response.status != 0 && !verifyOnly {
                var files = FXFGComponent.requiredGuestFiles.union([FXFGComponent.guestDeploymentManifest]).sorted()
                var directories = ["x86_64-unix", "x86_64-windows"]
                if provision {
                    // Resolve large prerequisites only on a cache miss and only
                    // inside the identity-bound setup transaction.
                    try prepareInputs?()
                    deadline = min(CoreClock.monotonic + 210, context.deadline - 45)
                    files += FXFGComponent.compatibleInputs
                    directories += ["Compatible", "Compatible/renderer",
                                    "Compatible/renderer/x86_64-unix", "Compatible/renderer/x86_64-windows"]
                }
                let targets = files.map { path + "/" + ($0.hasPrefix("Guest/") ? String($0.dropFirst(6)) : $0) }
                let subdirs = directories.map { path + "/" + $0 }
                defer {
                    _ = try? transport.run("""
                        [ "$(cat /proc/sys/kernel/random/boot_id)" = "\(boot)" ] || exit 1
                        rm -f -- \(targets.joined(separator: " "))
                        rmdir -- \(subdirs.reversed().joined(separator: " "))
                        """, timeout: 3)
                }
                guard try transport.run("""
                    set -eu
                    [ "$(cat /proc/sys/kernel/random/boot_id)" = "\(boot)" ]
                    umask 077
                    mkdir \(subdirs.joined(separator: " "))
                    """, timeout: remaining(3), context: context).status == 0 else { return nil }
                for (relative, remote) in zip(files, targets) {
                    try transport.upload(dir.appendingPathComponent(relative), to: remote, context: context, timeout: remaining(10))
                }
                response = try transport.run("\(command) prepare \(path) \(args)", timeout: remaining(provision ? 180 : 35), context: context)
            }
        }
        if response.status == 73 { throw PreparationFailure.prefix }
        guard response.status == 0, response.stdout.utf8.count <= 16384 else { return nil }
        let decoded = try JSONDecoder().decode(Receipt.self, from: Data(response.stdout.utf8))
        if manifest.version == "0.1.0-beta.2" {
            guard let prefix = decoded.prefix, ["ready", "repaired", "pending"].contains(prefix) else {
                throw PreparationFailure.prefix
            }
        }
        let result = try decoded.verified(boot: boot, manifest: manifest, fx: fx, disk: disk)
        try context.check()
        if verifyOnly { return result }
        try CoreFS.atomicWrite(JSONEncoder().encode(result), to: file)
        committed = true
        // Historical data cannot become active again. If another session is
        // using it, retry retirement after its lease has drained.
        try? store.retireLegacySelection(host: host, guest: result)
        return result
    }
}

extension FXFGRuntime {
    // Process-local only. Reopening the App may control an already admitted
    // session through the existing lease, but cannot arm with a recovered key.
    private static let epochs = FXFGComponent.SessionKeys()

    // A just-booted worker can precede the first WMTR status. Avoid a second
    // reboot for this exact in-process pair. This never authorizes dispatch.
    static func ownsPreparedWorker(_ guest: FXFGComponent.GuestBootPreparation) -> Bool {
        guard let store = try? productionStore(),
              let lease = try? store.active(fxPath: guest.fxPath, diskIdentity: guest.diskIdentity),
              lease.workerPID != nil, lease.workerStart != nil, lease.version == guest.version,
              lease.protonMode == guest.baseTool else { return false }
        return epochs.key(for: lease, digest: guest.deploymentSHA256) != nil
    }

    struct DispatchTicket: Sendable {
        let store: FXFGComponent.Store
        let lease: FXFGComponent.Lease
        let boot, digest, epoch, nonce, entryHash: String
        private var command: String { FXFGRuntime.command(entryHash) }
        private var args: String { "\(boot) \(digest)" }
        private var input: String { "printf '%s\\n' '\(epoch)' | " }

        var arm: String {
            """
            if \(input)/usr/bin/timeout 6 \(command) arm \(args) >/dev/null 2>&1; then
                fxfg_armed=true
            else
                if [ "$?" = 73 ]; then fxfg_prefix_error=true; fi
                \(input)/usr/bin/timeout 2 \(command) disarm \(args) >/dev/null 2>&1 || :
            fi
            """
        }

        func disarm(_ transport: SSHTransport) {
            _ = try? transport.run("\(input)\(command) disarm \(args)", timeout: 2)
        }

        // No session key is put into the command line or transferred to the
        // local reader. Only this already-authenticated Guest sees that key.
        var watchCommand: String {
            GuestScripts.liveGameProcessFunction + "\n" + #"""
            IFS= read -r key || exit 1
            game=$(hd2_live_game_pids) || exit 1
            case "$game" in ''|*[!0-9]*) exit 1 ;; esac
            game_start() {
                read -r stat < "/proc/$game/stat" || return 1
                set -- ${stat##*) }
                case "$1" in Z|X|x) return 1 ;; esac
                [ -n "${20}" ] && printf '%s' "${20}"
            }
            birth=$(game_start) || exit 1
            while IFS= read -r op; do
                [ "$(game_start)" = "$birth" ] || exit 1
                case "$op" in
                  w) proof=$(printf '%s\n' "$key" | /usr/bin/timeout 2 \#(command) witness \#(args) 2>/dev/null) || exit 1
                     [ "$(game_start)" = "$birth" ] || exit 1
                     if [ "$proof" = '{}' ]; then printf '{}\n'
                     else printf '{"pid":%s,"start":%s,"proof":%s}\n' "$game" "$birth" "$proof"; fi ;;
                  p) printf 'alive\n' ;;
                  *) exit 1 ;;
                esac
            done
            """#
        }

        func monitor(_ settings: SSHTransport.Settings, report: (ActivationPhase) -> Void = { _ in }) {
            var phase = ActivationPhase.monitorRejected
            defer { report(phase) }
            guard requested, let executable = Bundle.main.executableURL,
                  let status = try? store.status(lease), status.worker_nonce == nonce,
                  !status.targetAdmitted else { return }
            let requests = Pipe(), replies = Pipe()
            defer {
                for pipe in [requests, replies] {
                    try? pipe.fileHandleForReading.close()
                    try? pipe.fileHandleForWriting.close()
                }
            }
            do {
                let header = SessionWatch(lease: lease, boot: boot, digest: digest, nonce: nonce)
                let data = try JSONEncoder().encode(header)
                guard data.count <= 4096 else { return }
                try replies.fileHandleForWriting.write(contentsOf: data + Data([10]))
                try requests.fileHandleForWriting.write(contentsOf: Data((epoch + "\n").utf8))
                let channel = try SSHTransport(settings: settings).openWitnessChannel(
                    watchCommand, input: requests.fileHandleForReading, output: replies.fileHandleForWriting)
                let reader = Process()
                reader.executableURL = executable
                reader.arguments = [watchArgument]
                reader.standardInput = replies.fileHandleForReading
                reader.standardOutput = requests.fileHandleForWriting
                reader.standardError = FileHandle.nullDevice
                do {
                    _ = try store.control(lease, observed: status, enabled: true, origin: .bootstrap)
                    try reader.run()
                    phase = .monitorStarted
                } catch {
                    if channel.isRunning { channel.terminate() }
                    throw error
                }
            } catch { _ = try? store.control(lease, observed: status, enabled: false, origin: .monitor) }
        }
    }

    static let watchArgument = "--fxfg-session-witness"
    private struct SessionWatch: Codable {
        let lease: FXFGComponent.Lease
        let boot, digest, nonce: String
    }

    // One outstanding request. No backlog can replay stale samples after
    // sleep or scheduling stalls, and EOF/oversize/timeout fails closed.
    static func watchReply(_ fd: Int32, limit: Int, timeout: Double) throws -> Data {
        var result = Data()
        let deadline = CoreClock.monotonic + timeout
        var pollFD = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        while result.count <= limit {
            let remaining = deadline - CoreClock.monotonic
            guard remaining > 0, poll(&pollFD, 1, Int32(remaining * 1000)) == 1,
                  pollFD.revents & Int16(POLLIN) != 0 else { throw FXFGComponent.Failure.busy }
            var buffer = [UInt8](repeating: 0, count: limit + 1)
            let count = read(fd, &buffer, buffer.count)
            guard count > 0, result.count + count <= limit + 1 else { throw FXFGComponent.Failure.integrity }
            result.append(contentsOf: buffer.prefix(count))
            if let newline = result.firstIndex(of: 10) {
                guard newline == result.count - 1 else { throw FXFGComponent.Failure.integrity }
                return result.prefix(newline)
            }
        }
        throw FXFGComponent.Failure.integrity
    }

    static var trustedWatchParent: Bool {
        // Not a general CLI. Require the identical executable as parent, two
        // anonymous pipes, and the exact active lease before accepting input.
        var parent = [CChar](repeating: 0, count: 4096), info = stat()
        guard getppid() > 1, proc_pidpath(getppid(), &parent, UInt32(parent.count)) > 0,
              String(cString: parent) == Bundle.main.executableURL?.path,
              fstat(STDIN_FILENO, &info) == 0, info.st_mode & S_IFMT == S_IFIFO,
              fstat(STDOUT_FILENO, &info) == 0, info.st_mode & S_IFMT == S_IFIFO else { return false }
        return true
    }

    static func watchSession() {
        guard trustedWatchParent else { return }
        signal(SIGPIPE, SIG_IGN)
        guard let data = try? watchReply(STDIN_FILENO, limit: 4096, timeout: 2),
              let header = try? JSONDecoder().decode(SessionWatch.self, from: data),
              let store = try? productionStore() else { return }
        let lease = header.lease
        guard (try? store.active(fxPath: lease.fxPath, diskIdentity: lease.diskIdentity)) == lease,
              let worker = lease.workerPID else { return }
        var stage = "worker"
        defer {
            try? store.stopWitness(lease, nonce: header.nonce)
            #if FXFG_INTERNAL_ACCEPTANCE
            let file = URL(fileURLWithPath: lease.controlPath).appendingPathComponent("witness-exit")
            try? Data(stage.utf8).write(to: file, options: .atomic)
            #endif
        }
        var previousReason = ""
        var revalidate = true
        do {
            while kill(worker, 0) == 0 {
                stage = "status"
                let s = try store.status(lease)
                stage = "lease"
                guard s.worker_pid == Int(worker), s.worker_nonce == header.nonce,
                      s.supported, try store.active(fxPath: lease.fxPath, diskIdentity: lease.diskIdentity, witness: true) == lease else { return }
                stage = "intent"
                let wanted = try store.wantsAdmission(lease, nonce: header.nonce)
                let prove = wanted && !s.targetAdmitted
                if prove && revalidate {
                    stage = "observation"
                    let check = try observe(fx: URL(fileURLWithPath: lease.fxPath), diskIdentity: lease.diskIdentity,
                                            enabled: nil, context: CoreContext(timeout: 8))
                    guard check["component_version"]?.text == lease.version,
                          check["state"]?.text != "image_fallback" else { return }
                    revalidate = false
                }
                if !wanted || s.targetAdmitted { revalidate = true }
                stage = "request"
                let start = CoreClock.monotonic
                try FileHandle.standardOutput.write(contentsOf: Data((prove ? "w\n" : "p\n").utf8))
                stage = "reply"
                let response = try watchReply(STDIN_FILENO, limit: 2048, timeout: 4)
                if prove {
                    let fresh = CoreClock.monotonic - start < 0.75
                    let reason: String
                    do {
                        try store.admitGuestWitness(fresh ? response : Data(), lease: lease, status: s,
                                                    boot: header.boot, digest: header.digest)
                        reason = "matched"
                    } catch let refusal as FXFGComponent.Store.Refusal { reason = refusal.rawValue }
                    catch { reason = "unavailable" }
                    #if FXFG_INTERNAL_ACCEPTANCE
                    if reason != previousReason {
                        let path = URL(fileURLWithPath: lease.controlPath).appendingPathComponent("witness-state")
                        try? Data(reason.utf8).write(to: path, options: .atomic)
                        previousReason = reason
                    }
                    #endif
                } else {
                    guard response == Data("alive".utf8) else { return }
                    if wanted && !s.requested {
                        _ = try? store.control(lease, observed: s, enabled: true, origin: .monitor)
                    }
                }
                stage = "worker"
                Thread.sleep(forTimeInterval: prove ? 0.3 : 0.9)
            }
        } catch { return }
    }

    enum ActivationPhase: String, CaseIterable {
        case preparingComponents = "preparing_components", initializing = "initializing_host"
        case prefixDependency = "prefix_dependency"
        case launchScope = "launch_scope", guestPair = "guest_pair", hostLease = "host_lease"
        case sessionKey = "session_key", hostObservation = "host_observation"
        case hostStatus = "host_status", hostTopology = "host_topology", hostLibrary = "host_library"
        case hostCompatibility = "host_compatibility", hostPair = "host_pair"
        case signedDispatcher = "signed_dispatcher", currentWorker = "current_worker", ticketReady = "ticket_ready"
        case armed = "guest_armed", notArmed = "guest_not_armed"
        case monitorStarted = "monitor_started", monitorRejected = "monitor_rejected"

        var fields: [String: JSONValue] { ["fxfg_activation_phase": .string(rawValue)] }
    }

    static func ticket(fx: URL, tool: String?, session: GuestSession, transport: SSHTransport,
                       context: CoreContext, report: (ActivationPhase) -> Void = { _ in }) -> DispatchTicket? {
        guard requested else { return nil }
        var phase = ActivationPhase.launchScope
        defer { report(phase) }
        do {
            guard tool == GuestService.protonFX, session.plan["graphics"]?.text == "dxmt",
                  let disk = context.verifiedSSHDiskFile else { return nil }
            report(.initializing)
            phase = .guestPair
            guard let guest = try stage(fx: fx, disk: disk, session: session, transport: transport, context: context, verifyOnly: true) else { return nil }
            phase = .hostLease
            guard let store = try productionStore(), let active = try store.active(fxPath: fx.path, diskIdentity: disk) else { return nil }
            phase = .sessionKey
            guard let key = epochs.key(for: active, digest: guest.deploymentSHA256) else { return nil }
            phase = .hostStatus
            let until = min(context.deadline - 15, CoreClock.monotonic + 12)
            try store.awaitFirstStatus(active) {
                try context.check()
                guard requested, CoreClock.monotonic < until,
                      let worker = active.workerPID, worker > 1, kill(worker, 0) == 0 else { return false }
                Thread.sleep(forTimeInterval: 0.2)
                return true
            }
            // Re-read the live topology, mapping, status and lease after waiting.
            phase = .hostObservation
            let state = try observe(fx: fx, diskIdentity: disk, enabled: nil, context: context) { phase = $0 }
            guard state["state"]?.text != "image_fallback" else { return nil }
            phase = .hostPair
            guard state["component_version"]?.text == guest.version,
                  let lease = try store.active(fxPath: fx.path, diskIdentity: disk), lease.token == active.token,
                  lease.version == guest.version, lease.protonMode == guest.baseTool else { return nil }
            phase = .signedDispatcher
            guard let host = try? host(fx: fx, tool: guest.baseTool, supportsMetalFX: deviceSupported),
                  let (_, manifest) = try store.selected(host: host), manifest.version == guest.version,
                  let entry = manifest.files.first(where: { $0.path == dispatcher }),
                  try !store.isRevoked(lease.version) else { return nil }
            phase = .currentWorker
            let status = try store.status(lease)
            guard status.supported, (manifest.version != "0.1.0-beta.2" || status.dispatchReady),
                  status.worker_pid == lease.workerPID.map(Int.init), !status.targetAdmitted,
                  requested else { return nil }
            phase = .ticketReady
            return .init(store: store, lease: lease, boot: session.boot, digest: guest.deploymentSHA256,
                         epoch: key, nonce: status.worker_nonce, entryHash: entry.sha256)
        } catch PreparationFailure.prefix {
            phase = .prefixDependency
            return nil
        } catch {
            // A failed optional activation must not replace the ordinary Steam launch.
            // Report only the fixed phase; errors and transport output may carry private data.
            return nil
        }
    }
}

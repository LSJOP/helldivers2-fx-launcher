import Foundation

/// Authenticated, user-initiated lifecycle of one local FX. The Guest performs
/// an orderly systemd power action; the FX supervisor owns its worker's exit
/// and, for a reboot, starts the next boot with its own native arguments.
enum FXLifecycleService {
    struct Worker: Equatable {
        let supervisorPID: Int
        let supervisorStart: String
        let workerPID: Int
        let workerStart: String

        static func capture(executable: String, rows: [Int: LaunchService.ProcessRow]) throws -> Self {
            let supervisorID = try LaunchService.fxSupervisorPID(rows: rows, executable: executable)
            guard let supervisor = rows[supervisorID] else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
            let children = rows.values.filter {
                $0.ppid == supervisorID && LaunchService.normalizedCommand($0.command) == executable
            }
            guard children.count == 1, let child = children.first else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
            return Self(supervisorPID: supervisorID, supervisorStart: supervisor.start, workerPID: child.pid, workerStart: child.start)
        }

        /// A replacement app is never a successful stop, and a reboot can
        /// only be attributed to the original supervisor's new worker.
        func transition(executable: String, rows: [Int: LaunchService.ProcessRow], restart: Bool) throws -> Bool {
            let selected = rows.values.filter { LaunchService.normalizedCommand($0.command) == executable }
            if selected.isEmpty {
                if restart { throw CoreError("FX_LIFECYCLE_UNCONFIRMED", ["reason": .string("supervisor_exited")]) }
                return true
            }
            guard let supervisor = rows[supervisorPID], supervisor.start == supervisorStart,
                  LaunchService.normalizedCommand(supervisor.command) == executable
            else { throw CoreError("TARGET_CHANGED") }
            if selected.count == 1 { return false } // Between workers or still closing.
            let current = try Self.capture(executable: executable, rows: rows)
            guard current.supervisorPID == supervisorPID else { throw CoreError("TARGET_CHANGED") }
            if current == self { return false }
            guard restart else { throw CoreError("TARGET_CHANGED") }
            return true
        }
    }

    private struct Guest: Equatable {
        let boot: String
        let machine: String

        init(_ response: CoreProcessResult) throws {
            let fields = response.stdout.split(whereSeparator: \.isWhitespace).map(String.init)
            guard response.status == 0, !response.timedOut, fields.count == 2,
                  UUID(uuidString: fields[0]) != nil,
                  fields[1].range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil
            else { throw CoreError("FX_LIFECYCLE_UNCONFIRMED", ["reason": .string("guest_identity_unverified")]) }
            self.boot = fields[0]; self.machine = fields[1]
        }
    }

    static func run(_ params: [String: JSONValue], restart: Bool, context: CoreContext,
                    emit: @escaping (String, String, [String: JSONValue]) -> Void) throws -> [String: JSONValue] {
        guard params["confirmed"]?.boolean == true else { throw CoreError("CONFIRMATION_REQUIRED") }
        guard let expected = params["credential_host_identity"]?.text,
              let expectedImage = context.verifiedSSHImage, let diskIdentity = context.verifiedSSHDiskFile,
              let revision = params["credential_revision"]?.text,
              let gvproxy = LaunchResources.gvproxyBinary else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
        let request = try NativeCoreService.launchRequest(params, context: context, emit: emit, confirmed: true)
        let fx = try LaunchService.selectedFX(request)
        let executable = LaunchService.normalizedExecutable(fx)
        guard FXDiscoveryService.integrity(app: fx, context: context)["publisher_signature"]?.boolean == true else {
            throw CoreError("FX_INTEGRITY_UNVERIFIED")
        }
        var settings = SSHTransport.make(request.configuration).settings
        settings.socketPath = "/tmp/hd2fx-fx-power-\(getuid())-\(UUID().uuidString).sock"
        let transport = SSHTransport(settings: settings)
        defer { transport.closeMaster() }
        guard SSHTransport.localHost(transport.settings.host) else { throw CoreError("LOCAL_FX_REQUIRED") }
        let lock = try CoreFileLock.acquire(LaunchService.lockURL)
        defer { lock.release() }
        let guestLease = try GuestMutationCoordinator.acquire(forDiskFileIdentity: diskIdentity)
        defer { guestLease.release() }

        let rows = try LaunchService.checkFXEntry(request: request, fx: fx, requireRunning: true)
        let current = try Worker.capture(executable: executable, rows: rows)
        let liveDisk = try GraphicsModeService.observedDisk(fx, rows: rows, context: context, requireSignedLayer: true)
        guard try GraphicsModeService.id(ofDisk: liveDisk) == diskIdentity else { throw CoreError("TARGET_CHANGED") }

        func endpoint(for worker: Worker, via route: SSHTransport) throws -> String {
            try context.check()
            guard try ConfigurationService.read().revision == revision else { throw CoreError("CONFIG_CHANGED") }
            let rows = try LaunchService.processTable(context: context)
            guard try Worker.capture(executable: executable, rows: rows) == worker,
                  try GraphicsModeService.observedDisk(fx, rows: rows, context: context, requireSignedLayer: true) == liveDisk,
                  try GraphicsModeService.id(ofDisk: liveDisk) == diskIdentity else { throw CoreError("TARGET_CHANGED") }
            return try LaunchService.endpointIdentity(fx: fx, gvproxy: gvproxy, transport: route, context: context)
        }
        func target(for route: SSHTransport) throws -> Guest {
            try Guest(route.run("set -eu\ncat /proc/sys/kernel/random/boot_id /etc/machine-id\n", timeout: 8, context: context))
        }

        let binding = try NativeCoreService.credentialTarget(params, context: context, includeGuest: false)
        guard binding["identity"]?.text == expected, binding["ssh_image_identity"]?.text == expectedImage
        else { throw CoreError("CREDENTIAL_SCOPE_CHANGED") }
        let initial = try endpoint(for: current, via: transport)
        transport.setSecret(password: request.password, passphrase: request.passphrase)
        try transport.connectOnce(context: context, forwarding: false) {
            guard try endpoint(for: current, via: transport) == initial else { throw CoreError("TARGET_CHANGED") }
        }
        _ = try LaunchService.hostIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context,
                                            requireCDP: false, allowPublisherNetwork: true)
        let previous = try target(for: transport)
        if let expectedBoot = params["credential_guest_boot"]?.text, expectedBoot != previous.boot {
            throw CoreError("CREDENTIAL_SCOPE_CHANGED")
        }

        let stage = restart ? "RestartingFX" : "StoppingFX"
        emit("INFO", stage, ["stage": .string(stage), "status": .string("running")])
        _ = try GuestPrivilegedExecutor.run(transport, operation: .fxLifecycle(boot: previous.boot,
            machine: previous.machine, restart: restart), password: request.sudoPassword, approved: true, context: context) {
            guard try endpoint(for: current, via: transport) == initial,
                  try target(for: transport) == previous else { throw CoreError("TARGET_CHANGED") }
            _ = try LaunchService.hostIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context,
                                                requireCDP: false, allowPublisherNetwork: true)
        }

        do {
            try SetupVMReboot.wait(context: context, seconds: 160) {
                try current.transition(executable: executable, rows: LaunchService.processTable(context: context), restart: restart)
            }
        } catch let error as CoreError where error.code == "VM_RECONNECT_TIMEOUT" {
            throw CoreError("FX_LIFECYCLE_UNCONFIRMED", ["reason": .string("worker_transition_not_observed")])
        }
        var result: [String: JSONValue] = [
            "fx_host_running": .bool(restart), "fx_path": .string(fx.path), "fx_version": .string(LaunchService.fxVersion(fx)),
            "transport_verified": .bool(false), "ssh_connected": .bool(false),
            "fx_lifecycle": .string(restart ? "restarted" : "stopped")
        ]
        if restart {
            transport.closeMaster()
            let replacement = try Worker.capture(executable: executable, rows: LaunchService.processTable(context: context))
            var recovered: Guest?
            try SetupVMReboot.wait(context: context, seconds: 110) {
                let endpointIdentity: String
                do {
                    endpointIdentity = try endpoint(for: replacement, via: transport)
                } catch let error as CoreError where
                    error.code == "GRAPHICS_DISK_UNVERIFIED" ||
                    (error.code == "FX_IDENTITY_UNVERIFIED" &&
                        ["ssh_listener_not_ready", "network_not_ready"].contains(error.details["reason"]?.text ?? "")) {
                    return false
                }
                transport.setSecret(password: request.password, passphrase: request.passphrase)
                do {
                    try transport.connectOnce(context: context, forwarding: false) {
                        guard try endpoint(for: replacement, via: transport) == endpointIdentity else {
                            throw CoreError("TARGET_CHANGED")
                        }
                    }
                } catch let error as CoreError where
                    ["SSH_HANDSHAKE_INTERRUPTED", "SSH_CONNECTION_REFUSED", "SSH_CONNECTION_TIMEOUT"].contains(error.code)
                        && error.details["before_credentials"]?.boolean == true {
                    return false
                }
                _ = try LaunchService.hostIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context,
                                                    requireCDP: false, allowPublisherNetwork: true)
                let guest = try target(for: transport)
                guard guest.machine == previous.machine, guest.boot != previous.boot,
                      try endpoint(for: replacement, via: transport) == endpointIdentity
                else { throw CoreError("TARGET_CHANGED") }
                recovered = guest
                return true
            }
            guard let recovered else { throw CoreError("FX_LIFECYCLE_UNCONFIRMED") }
            result["guest_boot"] = .string(recovered.boot)
            result["transport_verified"] = .bool(true)
        }
        emit("INFO", stage, ["stage": .string(stage), "status": .string("done")])
        return result
    }
}

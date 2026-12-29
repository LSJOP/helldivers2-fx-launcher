import Foundation

/// Native host/FX/Guest launch orchestration. Each stage is evidence, never a claim of
/// gameplay: process existence is reported separately from main-menu or multiplayer state.
struct LaunchRequest {
    var configuration: [String: JSONValue]
    var fxPath: String
    var password: String?
    var passphrase: String?
    var sudoPassword: String?
    var approvedChanges: [JSONValue]
    var context: CoreContext
    var emit: (String, String, [String: JSONValue]) -> Void
}

enum LaunchService {
    static let requiredLaunchTokens = ["FEX_DISKCACHE=0", "FEX_NEEDSSECCOMP=1", "PROTON_USE_XALIA=0", "VKD3D_CONFIG=single_queue"]
    static let verifiedFEX = "ce93cadae7b7d3ef01376ba2acd58aedb602a7fc077e49592179766d13c294bf"
    static let verifiedNTDLL = "a699b73899f8a3ae464dd5ee237dd1f1f1587287a0941fbab5934698d633cbfe"
    static let verifiedTool = "proton-je-11.0-20261014-3"
    static let verifiedWine: [String: String] = [
        "x86_64-windows/user32.dll": "e51cd4a5e451b5bf6c2f89582bd1b341bfec9309c468bed5ed5f49d3dd5c7e09",
        "x86_64-windows/win32u.dll": "1bfc85f5aacb14b405794bbe82cbf733eb7f09701697aa2300dbb9e22a123a92",
        "x86_64-windows/kernelbase.dll": "1c4eb48f08594541605e31391835b5d150a4bf46691236df7896cda51001b5b8",
        "x86_64-unix/win32u.so": "05a159f75fb302bfe3c67386a6d17b53f4db521e0726281a8dad7121006e627c"]

    static var lockURL: URL {
        URL(fileURLWithPath: "/tmp/hd2fx-targets-\(getuid())", isDirectory: true).appendingPathComponent("fx-launch.lock")
    }

    static func selectedFX(_ request: LaunchRequest) throws -> URL {
        guard !request.fxPath.isEmpty else { throw CoreError("FX_UNAVAILABLE") }
        guard let identity = FXDiscoveryService.identity(of: request.fxPath), identity.valid else { throw CoreError("FX_UNAVAILABLE") }
        let fx = URL(fileURLWithPath: identity.path)
        try enforceFXActionInstance(fx, expected: request.context.actionExpectedFXFile)
        return fx
    }

    static func enforceFXActionInstance(_ fx: URL, expected: String?) throws {
        if let expected, FXDiscoveryService.bundleFileIdentity(at: fx.path) != expected {
            throw CoreError("TARGET_CHANGED", ["reason": .string("fx_installation_changed")])
        }
    }

    static func enforceFXActionDisk(_ disk: String?, expectedFile: String?, expectedPath: String?,
                                    expectedStamp: String? = nil) throws {
        guard expectedFile != nil || expectedPath != nil || expectedStamp != nil else { return }
        guard let disk else { throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("selected_image_unavailable")]) }
        if let expectedPath, disk != expectedPath {
            throw CoreError("TARGET_CHANGED", ["reason": .string("selected_image_path_changed")])
        }
        if let expectedStamp, FXDiscoveryService.diskMetadata(at: disk) != expectedStamp {
            throw CoreError("TARGET_CHANGED", ["reason": .string("selected_image_file_changed")])
        }
        try enforceFXBootDisk(selected: disk, requiredIdentity: expectedFile)
    }

    static func fxVersion(_ app: URL) -> String { DependencyProbe.bundleVersion(app) ?? "unknown" }

    // MARK: - Host process identity

    struct ProcessRow { let pid: Int; let ppid: Int; let start: String; let command: String }

    static func processTable(context: CoreContext?) throws -> [Int: ProcessRow] {
        parseProcessTable(try CoreProcess.psCommandTable(context: context))
    }

    /// Pure parser for `ps -ww -axo pid=,ppid=,lstart=,comm=`; kept separate for testing.
    static func parseProcessTable(_ text: String) -> [Int: ProcessRow] {
        var rows: [Int: ProcessRow] = [:]
        for line in text.split(separator: "\n") {
            // `ps` right-aligns columns, so the command field carries leading padding;
            // split at most 7 times (pid, ppid, 5 lstart tokens) and trim the remainder.
            let fields = line.split(separator: " ", maxSplits: 7, omittingEmptySubsequences: true)
            guard fields.count == 8, let pid = Int(fields[0]), let ppid = Int(fields[1]) else { continue }
            let start = fields[2..<7].joined(separator: " ")
            let command = String(fields[7]).trimmingCharacters(in: .whitespaces)
            rows[pid] = ProcessRow(pid: pid, ppid: ppid, start: start, command: command)
        }
        return rows
    }

    /// A positive process-table hint can suspend optional work for an
    /// out-of-scope remembered bundle. It opens no path and authorizes nothing.
    static func rememberedBundleHasProcess(_ path: String, rows: [Int: ProcessRow]) -> Bool {
        guard path.hasPrefix("/"), path.lowercased().hasSuffix(".app"),
              path.count <= 4096, !path.contains("\0") else { return false }
        let prefix = path + "/Contents/MacOS/"
        return rows.values.contains { row in
            guard row.command.hasPrefix(prefix) else { return false }
            let leaf = row.command.dropFirst(prefix.count)
            return !leaf.isEmpty && !leaf.contains("/")
        }
    }

    /// Canonical executable path: resolves symlinks and standardizes, so the same FX
    /// bundle reached through a symlink or App Translocation is not misread as foreign.
    static func normalizedExecutable(_ fx: URL) -> String {
        (FXDiscoveryService.identity(of: fx.resolvingSymlinksInPath().path)?.executable
            ?? fx.appendingPathComponent("Contents/MacOS/steamac-vm"))
            .resolvingSymlinksInPath().standardizedFileURL.path
    }
    static func normalizedCommand(_ command: String) -> String {
        URL(fileURLWithPath: command).resolvingSymlinksInPath().standardizedFileURL.path
    }

    // Scope path resolution to this process snapshot. New observations must
    // resolve the selected FX again, including after a restart or replacement.
    static func hasFXProcess(_ fx: URL, rows: [Int: ProcessRow]) -> Bool {
        guard !rows.isEmpty else { return false }
        let executable = normalizedExecutable(fx)
        return rows.values.contains { normalizedCommand($0.command) == executable }
    }

    /// Require one common supervisor for every process of the exact executable.
    /// Worker count and intermediary helpers vary; disconnected roots and cycles
    /// never authorize a write. The endpoint and disk are verified independently.
    struct FXProcessGroup {
        let rows: [Int: ProcessRow]
        let supervisor: ProcessRow
        let members: [ProcessRow]

        var credentialIdentity: String {
            get throws {
                guard !supervisor.start.isEmpty else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
                return "\(supervisor.pid)|\(supervisor.start)"
            }
        }
    }

    static func runningFX(rows: [Int: ProcessRow], executable: String) throws -> FXProcessGroup? {
        // Resolve aliases once per distinct command in this snapshot only.
        // Use exact path bytes so even canonically equivalent names stay separate.
        var matches: [Data: Bool] = [:]
        let members = rows.values.filter { row in
            let path = Data(row.command.utf8)
            if let match = matches[path] { return match }
            let match = normalizedCommand(row.command) == executable
            matches[path] = match
            return match
        }
        guard !members.isEmpty else { return nil }
        let roots = members.filter { candidate in
            members.allSatisfy { descendant($0.pid, of: candidate.pid, rows: rows) }
        }
        guard roots.count == 1, let root = roots.first else {
            throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("duplicate_fx_processes")])
        }
        var cursor = root.ppid
        var seen: Set<Int> = [root.pid]
        while let parent = rows[cursor] {
            guard seen.insert(cursor).inserted else {
                throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("fx_topology_unverified")])
            }
            cursor = parent.ppid
        }
        return FXProcessGroup(rows: rows, supervisor: root, members: members)
    }

    static func fxProcessGroup(rows: [Int: ProcessRow], executable: String) throws -> FXProcessGroup {
        guard let group = try runningFX(rows: rows, executable: executable) else {
            throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("selected_fx_not_running")])
        }
        return group
    }

    static func fxSupervisorPID(rows: [Int: ProcessRow], executable: String) throws -> Int {
        try fxProcessGroup(rows: rows, executable: executable).supervisor.pid
    }

    /// The supervisor owns the launch. A legitimate same-executable VM
    /// child becoming visible does not replace that supervisor or its authorization.
    static func credentialSupervisor(rows: [Int: ProcessRow], executable: String) throws -> String {
        try fxProcessGroup(rows: rows, executable: executable).credentialIdentity
    }

    /// Recognize foreign FX from the owning bundle and its executable metadata.
    /// Keep the legacy executable match as a conservative conflict guard for
    /// older local installations that don't expose readable bundle metadata.
    static func foreignProcesses(rows: [Int: ProcessRow], executable: String) -> [ProcessRow] {
        var candidates: [String: Bool] = [:]
        return rows.values.filter { row in
            let path = normalizedCommand(row.command)
            guard path != executable else { return false }
            if let result = candidates[path] { return result }
            let entry = URL(fileURLWithPath: path)
            let bin = entry.deletingLastPathComponent()
            let contents = bin.deletingLastPathComponent()
            let bundle = contents.deletingLastPathComponent()
            let legacy = entry.lastPathComponent == "steamac-vm"
            let result = legacy || (bin.lastPathComponent == "MacOS" && contents.lastPathComponent == "Contents"
                && FXDiscoveryService.identity(of: bundle.path).map { $0.valid && $0.executable.path == path } == true)
            candidates[path] = result
            return result
        }
    }

    /// Diagnostic-only stock FX transport. Accept it only inside the selected,
    /// publisher-sealed or intact local test bundle, with stable bytes across validation.
    static func diagnosticNetworkExecutable(fx: URL, context: CoreContext?) throws -> String {
        let network = fx.appendingPathComponent("Contents/Resources/gvproxy")
        let canonicalFX = fx.resolvingSymlinksInPath().standardizedFileURL.path
        let canonicalNetwork = network.resolvingSymlinksInPath().standardizedFileURL.path
        guard canonicalNetwork.hasPrefix(canonicalFX + "/Contents/Resources/"),
              CoreFS.isRegularExecutable(network),
              let before = try? CoreHash.sha256File(network) else {
            throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("diagnostic_network_path_untrusted")])
        }
        let seal = FXDiscoveryService.integrity(app: fx, context: context)
        guard FXDiscoveryService.launchAllowed(seal), let after = try? CoreHash.sha256File(network), before == after else {
            throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("diagnostic_network_signature_untrusted")])
        }
        return canonicalNetwork
    }

    static func descendant(_ pid: Int, of supervisor: Int, rows: [Int: ProcessRow]) -> Bool {
        var seen = Set<Int>(); var current = pid
        while let row = rows[current], !seen.contains(current) {
            if current == supervisor { return true }
            seen.insert(current); current = row.ppid
        }
        return false
    }

    static func verifiedBundledNetworkPath(rows: [Int: ProcessRow], supervisor: Int? = nil) -> String? {
        let paths = Set(rows.values.filter { row in
            guard URL(fileURLWithPath: row.command).lastPathComponent == "gvproxy-eim" else { return false }
            if let supervisor { return descendant(row.pid, of: supervisor, rows: rows) }
            return true
        }.map { normalizedCommand($0.command) })
        let verified = paths.filter { (try? CoreHash.sha256File(URL(fileURLWithPath: $0))) == LaunchResources.gvproxySHA256 }
        return verified.count == 1 ? verified.first : nil
    }

    /// Match the network implementation before reading its live forward or using its listener.
    static func networkProcesses(fx: URL, supervisor: Int,
                                 rows: [Int: ProcessRow], context: CoreContext?) throws -> [ProcessRow] {
        let stock = fx.appendingPathComponent("Contents/Resources/gvproxy").resolvingSymlinksInPath().path
        let bundled = verifiedBundledNetworkPath(rows: rows, supervisor: supervisor)
        var managed: [ProcessRow] = [], upstream: [ProcessRow] = []
        for row in rows.values where descendant(row.pid, of: supervisor, rows: rows) {
            let path = normalizedCommand(row.command)
            if path == bundled { managed.append(row) }
            if path == stock { upstream.append(row) }
        }
        if !upstream.isEmpty { _ = try diagnosticNetworkExecutable(fx: fx, context: context) }
        return managed + upstream
    }

    /// FX passes the active SSH forward to its own gvproxy as -ssh-port. The value
    /// includes changes made in FX settings or on the command line.
    static func forwardedSSHPort(_ arguments: String) -> Int? {
        let fields = arguments.split(whereSeparator: \.isWhitespace)
        let flags = fields.indices.filter { fields[$0] == "-ssh-port" }
        guard flags.count == 1, let index = flags.first, fields.indices.contains(index + 1),
              let port = Int(fields[index + 1]), port == -1 || (1024...65535).contains(port) else { return nil }
        return port
    }

    static func activeSSHPort(fx: URL, group: FXProcessGroup, context: CoreContext) throws -> Int? {
        // Discovery reads only argv. Before using the hint, endpointIdentity
        // verifies the selected binary and the listener's actual ownership.
        let stock = fx.appendingPathComponent("Contents/Resources/gvproxy").resolvingSymlinksInPath().path
        let network = group.rows.values.filter { row in
            descendant(row.pid, of: group.supervisor.pid, rows: group.rows) &&
            (normalizedCommand(row.command) == stock || URL(fileURLWithPath: row.command).lastPathComponent == "gvproxy-eim")
        }
        guard network.count == 1, let process = network.first else { return nil }
        let command = try CoreProcess.run("/bin/ps", ["-ww", "-p", String(process.pid), "-o", "args="], timeout: 5, context: context)
        return command.status == 0 ? forwardedSSHPort(command.stdout) : nil
    }

    /// Identity of the local endpoint before any password may be transmitted.
    static func endpointIdentity(fx: URL, gvproxy: URL, transport: SSHTransport, context: CoreContext?) throws -> String {
        guard SSHTransport.localHost(transport.settings.host) else { throw CoreError("LOCAL_FX_REQUIRED") }
        let rows = try processTable(context: context)
        let group = try fxProcessGroup(rows: rows, executable: normalizedExecutable(fx))
        let supervisor = group.supervisor.pid
        if let context, let expected = context.verifiedSSHDiskFile {
            let disk = try GraphicsModeService.observedDisk(fx, group: group, context: context)
            guard try GraphicsModeService.id(ofDisk: disk) == expected else { throw CoreError("TARGET_CHANGED") }
        }
        let listeners = try fileDescriptors(arguments: ["-nP", "-iTCP:\(transport.settings.port)", "-sTCP:LISTEN", "-Fpn"],
                                            context: context, allowEmpty: true)
        guard !listeners.isEmpty else { throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("ssh_listener_not_ready")]) }
        let network = try networkProcesses(fx: fx, supervisor: supervisor, rows: rows, context: context)
        guard !network.isEmpty else { throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("network_not_ready")]) }
        guard Set(listeners.keys).isSubset(of: Set(network.map(\.pid))) else { throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("ssh_listener_not_owned_by_fx")]) }
        let workers = network.sorted { $0.pid < $1.pid }.map { "\($0.pid):\($0.start)" }
        return "\(supervisor)|\(rows[supervisor]?.start ?? "")|\(workers)"
    }

    /// The FX setting is staged for the next boot. Never use it to mark
    /// a running launch disabled when its explicit live arguments are unknown.
    static func openSSHExpectation(fxRunning: Bool, livePort: Int?, enabledForNextBoot: Bool) -> Bool? {
        fxRunning ? livePort.map { $0 > 0 } : enabledForNextBoot
    }

    /// While the same selected FX is running, an absent loopback forward is
    /// transport evidence only. A disabled/different live port is actionable;
    /// the configured preferences alone may be for the next boot.
    static func incompleteSSHForward(reason: String, observedPort: Int?, expectedPort: Int,
                                     timedOut: Bool) -> CoreError? {
        guard ["ssh_listener_not_ready", "network_not_ready"].contains(reason) else { return nil }
        if observedPort == -1 {
            return CoreError("FX_SSH_DISABLED", ["reason": .string("ssh_forward_disabled")])
        }
        if let observedPort, observedPort != expectedPort {
            return CoreError("FX_SSH_PORT_MISMATCH", ["reason": .string("ssh_forward_port_mismatch"),
                "expected_port": .number(Double(expectedPort)), "forwarded_port": .number(Double(observedPort))])
        }
        return timedOut ? CoreError("SSH_CONNECTION_TIMEOUT", ["reason": .string(reason)]) : nil
    }

    /// Only an incomplete listener for the same FX process is eligible for a startup wait.
    static func waitForSSHEndpoint(fx: URL, gvproxy: URL, transport: SSHTransport,
                                   context: CoreContext, onWaiting: () -> Void = {}) throws -> String {
        let executable = normalizedExecutable(fx)
        var instance: (pid: Int, start: String)?
        let deadline = CoreClock.monotonic + 30
        var didWait = false
        while true {
            try context.check()
            let rows = try processTable(context: context)
            guard let group = try runningFX(rows: rows, executable: executable) else {
                throw CoreError("FX_NOT_RUNNING")
            }
            let supervisor = group.supervisor.pid, start = group.supervisor.start
            if let instance, instance.pid != supervisor || instance.start != start { throw CoreError("TARGET_CHANGED") }
            instance = (supervisor, start)
            do {
                let endpoint = try endpointIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context)
                guard endpoint.hasPrefix("\(supervisor)|\(start)|") else { throw CoreError("TARGET_CHANGED") }
                return endpoint
            } catch let error as CoreError where ["ssh_listener_not_ready", "network_not_ready"].contains(error.details["reason"]?.text ?? "") {
                // The port is read only as a hint from the selected supervisor's
                // network child. It never changes or authorizes the SSH target.
                // Inspect once, not on every retry; an unknown hint is harmless.
                let timedOut = CoreClock.monotonic >= deadline
                let port = (!didWait || timedOut) ? try activeSSHPort(fx: fx, group: group, context: context) : nil
                if let failure = incompleteSSHForward(reason: error.details["reason"]?.text ?? "",
                                                      observedPort: port, expectedPort: transport.settings.port,
                                                      timedOut: timedOut) { throw failure }
                if !didWait { didWait = true; onWaiting() }
                let retry = min(deadline, CoreClock.monotonic + 2)
                while CoreClock.monotonic < retry {
                    try context.check()
                    Thread.sleep(forTimeInterval: 0.1)
                }
            }
        }
    }

    static func hostIdentity(fx: URL, gvproxy: URL, transport: SSHTransport, context: CoreContext?, requireCDP: Bool = true,
                             allowPublisherNetwork: Bool = false) throws -> String {
        let rows = try processTable(context: context)
        let executable = normalizedExecutable(fx)
        let fxPID = try fxSupervisorPID(rows: rows, executable: executable)
        let network = try networkProcesses(fx: fx, supervisor: fxPID, rows: rows, context: context)
        guard !network.isEmpty else { throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("gvproxy_not_child_of_fx")]) }
        let listeners = try fileDescriptors(arguments: ["-nP", "-iTCP:\(transport.settings.port)", "-sTCP:LISTEN", "-Fpn"], context: context)
        let owners = listeners.compactMap { pid, names in names.contains { $0.hasSuffix(":\(transport.settings.port)") } ? pid : nil }
        guard !owners.isEmpty, Set(owners).isSubset(of: Set(network.map(\.pid))) else {
            throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("ssh_listener_not_owned_by_fx")])
        }
        guard let master = transport.masterPID(context: context), let masterRow = rows[master],
              URL(fileURLWithPath: masterRow.command).lastPathComponent == "ssh" else {
            throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("ssh_master_unverified")])
        }
        if requireCDP {
            let command = (try? CoreProcess.run("/bin/ps", ["-ww", "-p", String(master), "-o", "command="], timeout: 5, context: context))?.stdout ?? ""
            let expectedForward = "127.0.0.1:\(transport.settings.cdpLocalPort):127.0.0.1:8080"
            guard command.contains("-L \(expectedForward)") || command.contains("-L\(expectedForward)") else {
                throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("cdp_forward_unverified")])
            }
            let cdp = try fileDescriptors(arguments: ["-nP", "-iTCP:\(transport.settings.cdpLocalPort)", "-sTCP:LISTEN", "-Fpn"], context: context)
            guard Set(cdp.keys) == [master] else {
                throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("cdp_listener_not_owned_by_master")])
            }
        }
        let peers = try fileDescriptors(arguments: ["-nP", "-a", "-p", String(master), "-iTCP", "-sTCP:ESTABLISHED", "-Fpn"], context: context)
        let actual = (peers[master] ?? []).compactMap { $0.split(separator: "->").last.map(String.init) }
        let allowed = ["127.0.0.1:\(transport.settings.port)", "[::1]:\(transport.settings.port)"]
        guard actual.count == 1, let peer = actual.first, allowed.contains(peer) else {
            throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("ssh_peer_unverified")])
        }
        return "\(fxPID)|\(network.map(\.pid).sorted())|\(master)|\(peer)|\(rows[fxPID]?.start ?? "")"
    }

    private static func fileDescriptors(arguments: [String], context: CoreContext?, allowEmpty: Bool = false) throws -> [Int: [String]] {
        let result = try CoreProcess.run("/usr/sbin/lsof", arguments, timeout: 8, context: context)
        guard result.status == 0 || !result.stdout.isEmpty || (allowEmpty && result.status == 1 && result.stderr.isEmpty) else {
            throw CoreError("FX_IDENTITY_UNVERIFIED")
        }
        var rows: [Int: [String]] = [:]
        var current: Int?
        for line in result.stdout.split(separator: "\n") {
            if line.hasPrefix("p"), let pid = Int(line.dropFirst()) { current = pid; rows[pid] = [] }
            else if line.hasPrefix("n"), let pid = current { rows[pid, default: []].append(String(line.dropFirst())) }
        }
        return rows
    }

    // MARK: - FX process state

    static func checkFXEntry(request: LaunchRequest, fx: URL, requireRunning: Bool) throws -> [Int: ProcessRow] {
        let rows = try processTable(context: request.context)
        let executable = normalizedExecutable(fx)
        if requireRunning { _ = try fxSupervisorPID(rows: rows, executable: executable) }
        return rows
    }

    static func fxState(request: LaunchRequest, fx: URL) throws -> [String: JSONValue] {
        let rows = try checkFXEntry(request: request, fx: fx, requireRunning: false)
        let executable = normalizedExecutable(fx)
        let processes = rows.values.filter { normalizedCommand($0.command) == executable }
        let running = !processes.isEmpty
        let endpoint = (running ? LaunchResources.gvproxyBinary : nil).flatMap { binary in
            try? endpointIdentity(fx: fx, gvproxy: binary, transport: SSHTransport.make(request.configuration), context: request.context)
        }
        return ["fx_host_running": .bool(running),
                "fx_process_count": .number(Double(processes.count)),
                "fx_path": .string(fx.path), "fx_version": .string(fxVersion(fx)),
                "transport_verified": .bool(endpoint != nil),
                "guest": .string("unverified"), "ssh_connected": .bool(false),
                "main_menu": .string("unverified"), "eac": .string("unverified"),
                "multiplayer": .string("unverified")]
    }

    // MARK: - Launch arguments

    static func observedVulkanDriver(command: String, executable: String) -> String? {
        let line = command.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = executable + " "
        guard line.hasPrefix(prefix) else { return nil }
        // App-owned launch arguments put the driver before the opaque Guest command line.
        let options = Array(line.dropFirst(prefix.count).split(whereSeparator: \.isWhitespace).prefix(while: { $0 != "--cmdline" }))
        let flags = options.indices.filter { options[$0] == "--vulkan-driver" }
        guard flags.count == 1, let index = flags.first, options.indices.contains(index + 1) else { return nil }
        let driver = String(options[index + 1])
        return ["kosmickrisp", "moltenvk"].contains(driver) ? driver : nil
    }

    static func observedVulkanDriver(fx: URL, context: CoreContext) throws -> String? {
        let executable = normalizedExecutable(fx)
        let supervisor = try fxSupervisorPID(rows: processTable(context: context), executable: executable)
        let result = try CoreProcess.run("/bin/ps", ["-ww", "-p", String(supervisor), "-o", "args="], timeout: 5, context: context)
        return result.status == 0 ? observedVulkanDriver(command: result.stdout, executable: executable) : nil
    }

    static func launchArguments(transport: SSHTransport) -> [String] {
        let values = (try? CFPreferencesStore(domain: PerformanceDomain.name).read()) ?? [:]
        let configuredDriver = values["vulkanDriver"]?.text ?? ""
        let driver = ["kosmickrisp", "moltenvk"].contains(configuredDriver) ? configuredDriver : "kosmickrisp"
        guard let wrapper = LaunchResources.wrapper else { return [] }
        return fxBootArguments(driver: driver, wrapper: wrapper.path, port: transport.settings.port)
    }

    static func fxBootArguments(driver: String, wrapper: String, port: Int) -> [String] {
        ["--no-wmtr", "--vulkan-driver", driver, "--gvproxy", wrapper, "--ssh-port", String(port), "--perf-stats"]
    }

    static func verifyDiskAvailable(_ disk: String?, fx: URL, context: CoreContext) throws {
        let rows = try processTable(context: context)
        let copies = Set(foreignProcesses(rows: rows, executable: normalizedExecutable(fx)).map { normalizedCommand($0.command) })
        guard !copies.isEmpty else { return }
        guard let disk else { throw CoreError("FX_INSTANCE_MISMATCH") }
        let selectedID = try GraphicsModeService.id(ofDisk: disk)
        for executable in copies {
            let other = URL(fileURLWithPath: executable).deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
            guard let otherDisk = try? GraphicsModeService.observedDisk(other, rows: rows, context: context),
                  let otherID = try? GraphicsModeService.id(ofDisk: otherDisk), selectedID != otherID else {
                throw CoreError("FX_INSTANCE_MISMATCH", ["reason": .string("disk_in_use_or_unverified")])
            }
        }
    }

    static func enforceFXBootDisk(selected: String?, requiredIdentity: String?) throws {
        guard let selected, selected.hasPrefix("/"), !selected.contains("\0"),
              !selected.contains(where: \.isNewline), !selected.contains(":"),
              URL(fileURLWithPath: selected).resolvingSymlinksInPath().path == selected else {
            throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("selected_image_unavailable")])
        }
        var disk = stat()
        guard lstat(selected, &disk) == 0, disk.st_mode & S_IFMT == S_IFREG, disk.st_nlink == 1 else {
            throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("configured_disk_missing")])
        }
        if let requiredIdentity, "\(disk.st_dev):\(disk.st_ino)" != requiredIdentity {
            throw CoreError("TARGET_CHANGED", ["reason": .string("expected_boot_disk_mismatch")])
        }
    }

    // Additional constraints on private launches. These values can never
    // redirect a selection, grant access or substitute for an OS boundary.
    static func checkPrivateBoot(_ disk: String, identity: String, environment: [String: String]) throws {
        let required = environment["HD2FX_NATIVE_TEST_REQUIRED_DISK"]
        guard environment["HD2FX_NATIVE_TEST_ROOT"] != nil || required != nil else { return }
        guard let root = environment["HD2FX_NATIVE_TEST_ROOT"], root.hasPrefix("/"),
              let home = environment["CFFIXED_USER_HOME"], home == environment["HOME"],
              root == home + "/data", required == identity,
              disk == home + "/Library/Application Support/es.fxgam.steamac/steamos.img" else {
            throw CoreError("TARGET_CHANGED", ["reason": .string("local_acceptance_disk_mismatch")])
        }
    }

    // Launch Services may discard the complete argument vector and environment
    // of a sandboxed caller. Construct the only disk pair here and execute the
    // verified binary directly, inheriting the caller's file restrictions.
    static func bootInvocation(arguments: [String], environment: [String], disk: String,
                               layer: String, parent: [String: String]) throws -> ([String], [String: String]) {
        guard disk.hasPrefix("/"), !disk.contains(":"), !disk.contains("\0"), !disk.contains(where: \.isNewline),
              !arguments.isEmpty, !arguments.contains(where: {
            $0 == "--" || $0 == "--disk" || $0.hasPrefix("--disk=") || $0.contains("\0")
        }), layer.hasPrefix("/"), !layer.contains(":"), !layer.contains("\0"),
              !layer.contains(where: \.isNewline), disk != layer else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
        var child = parent.filter { ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "__CF_USER_TEXT_ENCODING"].contains($0.key) }
        child["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        for item in environment {
            let parts = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { throw CoreError("GRAPHICS_PROFILE_CONFLICT") }
            let name = String(parts[0])
            guard !parts[1].isEmpty, !item.contains("\0"), !item.contains(where: \.isNewline),
                  ["STEAMAC_DEFAULTS_DOMAIN", "CFFIXED_USER_HOME", "STEAMAC_GAME_STATS_FILE", "STEAMAC_STREAM_DIR",
                   "WMTR_DRAWABLES"].contains(name) || name.hasPrefix("PROTON_FX_"),
                  child[name] == nil || child[name] == String(parts[1]) else { throw CoreError("GRAPHICS_PROFILE_CONFLICT") }
            child[name] = String(parts[1])
        }
        var result = arguments
        if let root = parent["HD2FX_NATIVE_TEST_ROOT"] {
            // No bootable disk in the FX worker's own default location.
            let home = root + "/fx-home"
            child["CFFIXED_USER_HOME"] = home
            child["HOME"] = home
            child["STEAMAC_DEFAULTS_DOMAIN"] = "io.github.lsjop.hd2fx.dev"
            child["STEAMAC_GAME_STATS_FILE"] = home + "/Library/Application Support/es.fxgam.steamac/game-stats.json"
            // FX 1.14 falls back to the public service for an empty override.
            // A nonempty, unparseable override makes GameStatsStore.flush a no-op
            // even if the consent panel is accepted during private acceptance.
            let disabledService = "https://["
            guard URL(string: disabledService) == nil else { throw CoreError("GRAPHICS_PROFILE_CONFLICT") }
            child["STEAMAC_GAME_STATS_URL"] = disabledService
            child["STEAMAC_STREAM_DIR"] = home + "/stream"
            // A private home cannot depend on the login account's FX defaults.
            for (flag, value) in [("--cpus", "8"), ("--mem", "6144"), ("--display", "1920x1080"), ("--refresh", "120")]
                where !result.contains(flag) {
                result += [flag, value]
            }
            for flag in ["--no-share", "--no-share-library", "--no-lan-remote-play"] where !result.contains(flag) {
                result.append(flag)
            }
        }
        return (result + ["--disk", disk, "--disk", layer + ":ro"], child)
    }

    /// Reject a stale override even if a caller supplies a historical environment.
    /// The only non-vendor path is a reserved Beta worker on the old host.
    static func checkPresenter(arguments: [String], environment: [String: String], vendor: String,
                               backend: FXFGComponent.Backend, reserved: String?) throws {
        let positions = arguments.indices.filter { arguments[$0] == "--wmtr-lib" }
        let override = environment.keys.contains { $0.hasPrefix("PROTON_FX_") }
        guard positions.count <= 1, !arguments.contains(where: { $0.hasPrefix("--wmtr-lib=") }),
              (reserved == nil) == !override, reserved == nil || backend == .legacy,
              backend != .official || environment["WMTR_DRAWABLES"] == nil else {
            throw CoreError("GRAPHICS_PROFILE_CONFLICT")
        }
        if let index = positions.first {
            guard index + 1 < arguments.count, !arguments.contains("--no-wmtr"),
                  arguments[index + 1] == (reserved ?? vendor) else { throw CoreError("GRAPHICS_PROFILE_CONFLICT") }
        } else if reserved != nil {
            throw CoreError("GRAPHICS_PROFILE_CONFLICT")
        }
    }

    static func launchBoundFX(_ fx: URL, disk: String, identity: String, executableDigest: String,
                              arguments: [String], environment: [String] = [], component: FXFGRuntime.Plan? = nil,
                              context: CoreContext) throws -> Int {
        let parent = ProcessInfo.processInfo.environment
        try checkPrivateBoot(disk, identity: identity, environment: parent)
        let executable = normalizedExecutable(fx)
        let layer = fx.appendingPathComponent("Contents/Resources/steamac-layer.img")
        let (argv, env) = try bootInvocation(arguments: arguments, environment: environment, disk: disk,
                                             layer: layer.path, parent: parent)
        if let component {
            guard component.lease.fxPath == fx.path, component.lease.diskIdentity == identity,
                  component.lease.libraryPath != nil else { throw CoreError("GRAPHICS_PROFILE_CONFLICT") }
        }
        try checkPresenter(arguments: argv, environment: env, vendor: GraphicsModeService.wmtr(fx).path,
                           backend: FXFGRuntime.backend(fx: fx), reserved: component?.lease.libraryPath)
        let binary = URL(fileURLWithPath: executable)
        let process = Process()
        process.executableURL = binary
        process.arguments = argv
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try enforceFXActionInstance(fx, expected: context.actionExpectedFXFile)
        var info = stat()
        guard executable == fx.appendingPathComponent("Contents/MacOS/steamac-vm").path,
              try CoreHash.sha256File(binary) == executableDigest,
              context.verifiedSSHDiskFile.map({ $0 == identity }) ?? true,
              layer.resolvingSymlinksInPath().path == layer.path, lstat(layer.path, &info) == 0,
              info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
        try enforceFXActionDisk(disk, expectedFile: context.actionExpectedDiskFile ?? context.verifiedSSHDiskFile,
                                expectedPath: context.actionExpectedDiskPath, expectedStamp: context.actionExpectedDiskStamp)
        try enforceFXBootDisk(selected: disk, requiredIdentity: identity)
        try context.check()
        do { try process.run() } catch { throw CoreError("FX_START_FAILED") }
        return Int(process.processIdentifier)
    }

    @discardableResult
    static func startFX(request: LaunchRequest, fx: URL, graphicsMode: GraphicsMode? = nil,
                        configuredTool: String? = nil, configuredImage: String? = nil,
                        resumeArmedGraphics: Bool = false) throws -> Bool {
        let lock = try CoreFileLock.acquire(lockURL)
        defer { lock.release() }
        try enforceFXActionInstance(fx, expected: request.context.actionExpectedFXFile)
        guard let expectedBootDisk = request.context.actionExpectedDiskFile ?? request.context.verifiedSSHDiskFile else {
            throw CoreError("FX_IDENTITY_UNVERIFIED", ["reason": .string("missing_boot_binding")])
        }
        if let verified = request.context.verifiedSSHDiskFile, verified != expectedBootDisk {
            throw CoreError("TARGET_CHANGED")
        }
        let current = try fxState(request: request, fx: fx)
        if current["fx_host_running"]?.boolean == true {
            let rows = try processTable(context: request.context)
            let disk = try GraphicsModeService.observedDisk(fx, rows: rows, context: request.context)
            try enforceFXBootDisk(selected: disk, requiredIdentity: expectedBootDisk)
            try checkPrivateBoot(disk, identity: expectedBootDisk, environment: ProcessInfo.processInfo.environment)
            _ = try checkFXEntry(request: request, fx: fx, requireRunning: true)
            return false
        }
        let integrity = FXDiscoveryService.integrity(app: fx)
        guard FXDiscoveryService.launchAllowed(integrity) else {
            throw CoreError("FX_PROFILE_MISMATCH", ["state": integrity["state"] ?? .string("unverified")])
        }
        _ = try LaunchResources.verifiedForLaunch()
        let transport = SSHTransport.make(request.configuration)
        let preferences = NativeCoreService.fxPreferences(fx)
        let disk = NativeCoreService.configuredCredentialDisk(fx, preferences: preferences, context: request.context)
        try enforceFXBootDisk(selected: disk, requiredIdentity: expectedBootDisk)
        guard let disk, let digest = integrity["actual_sha256"]?.text else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
        try checkPrivateBoot(disk, identity: expectedBootDisk, environment: ProcessInfo.processInfo.environment)
        try verifyDiskAvailable(disk, fx: fx, context: request.context)
        if resumeArmedGraphics {
            guard let graphics = try GraphicsModeService.load(fx: fx, disk: disk),
                  graphics.stage == .armed else { throw CoreError("GRAPHICS_RECOVERY_REQUIRED") }
            try GraphicsModeService.start(.dx11, record: graphics, request: request, fx: fx, transport: transport, componentTool: configuredTool)
            return true
        }
        if graphicsMode == .dx11, configuredTool == GuestService.protonFX {
            guard let configuredImage, request.configuration["verified_ssh_image"]?.text == configuredImage else {
                throw CoreError("FX_CONFIGURED_BOOT_UNVERIFIED")
            }
            let record = try GraphicsModeService.configuredMetalBootRecord(
                fx: fx, disk: disk, verifiedDiskID: request.context.verifiedSSHDiskFile,
                executable: integrity["actual_sha256"]?.text, unified: FXFGRuntime.usesUnifiedPackage(fx: fx))
            try GraphicsModeService.start(.dx11, record: record, request: request, fx: fx, transport: transport,
                                          compatibleEnvironment: [], componentTool: configuredTool)
            return true
        }
        if graphicsMode == .dx11,
           let graphics = try GraphicsModeService.load(fx: fx, disk: disk), graphics.stage == .armed {
            try GraphicsModeService.start(.dx11, record: graphics, request: request, fx: fx, transport: transport, componentTool: configuredTool)
            return true
        }
        let arguments = launchArguments(transport: transport)
        guard !arguments.isEmpty else { throw CoreError("GVPROXY_UNAVAILABLE") }
        request.emit("StartingFX", "running", [:])
        let launched = try launchBoundFX(fx, disk: disk, identity: expectedBootDisk, executableDigest: digest,
                                         arguments: arguments, context: request.context)
        request.emit("WaitingForFXReady", "running", [:])
        let deadline = CoreClock.monotonic + 30
        while CoreClock.monotonic < deadline {
            try request.context.check()
            Thread.sleep(forTimeInterval: 0.25)
            let rows = try processTable(context: request.context)
            do {
                guard try fxSupervisorPID(rows: rows, executable: normalizedExecutable(fx)) == launched else {
                    throw CoreError("TARGET_CHANGED")
                }
            } catch let error as CoreError where error.details["reason"]?.text == "selected_fx_not_running" {
                continue
            }
            // Opening FX is a host action. Connect/launch independently verify
            // the owned listener, bind the disk and authenticate the Guest.
            request.emit("VerifyingFXIdentity", "done", [:])
            request.emit("WaitingForFXReady", "done", [:])
            return true
        }
        throw CoreError("TIMEOUT", ["stage": .string("StartingFX")])
    }

    // MARK: - Stages

    static func preflight(_ request: LaunchRequest) throws -> [String: JSONValue] {
        let fx = try selectedFX(request)
        _ = try ConfigurationService.read()
        let resources = LaunchResources.report()
        guard resources["archive_files_match"]?.boolean == true else {
            throw CoreError("SOURCE_MISMATCH", resources)
        }
        let integrity = FXDiscoveryService.integrity(app: fx)
        let items = DependencyProbe.items(selectedFX: fx, integrity: integrity)
        let ready = items.filter { $0["state"]?.text != "unverified" }
            .allSatisfy { ["ready", "not_required"].contains($0["state"]?.text ?? "") }
        guard FXDiscoveryService.launchAllowed(integrity) else {
            throw CoreError("FX_PROFILE_MISMATCH", ["state": integrity["state"] ?? .string("unverified")])
        }
        guard ready else {
            let bad = items.filter { !["ready", "not_required", "unverified"].contains($0["state"]?.text ?? "") }
            throw CoreError("ENVIRONMENT_CHECK_FAILED", ["items": .array(bad.map { .object($0) })])
        }
        if !SSHTransport.localHost(SSHTransport.make(request.configuration).settings.host) {
            throw CoreError("LOCAL_FX_REQUIRED")
        }
        return ["host_ready": .bool(true), "items": .array(items.map { .object($0) }),
                "fx_version": .string(fxVersion(fx)), "fx_path": .string(fx.path),
                "resource_scope": .string("app_bundle_resources_only"),
                "guest": .string("unverified"), "main_menu": .string("unverified"),
                "single_player": .string("unverified"), "eac": .string("unverified"),
                "multiplayer": .string("unverified")]
    }

    static func connect(_ request: LaunchRequest, fx: URL, transport: SSHTransport,
                        configured: Bool = false, allowDXMT: Bool = false) throws -> (GuestSession, [String: JSONValue], [String: JSONValue]) {
        guard let gvproxy = LaunchResources.gvproxyBinary else { throw CoreError("GVPROXY_UNAVAILABLE") }
        let endpoint = {
            try endpointIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: request.context)
        }
        let initial = try waitForSSHEndpoint(fx: fx, gvproxy: gvproxy, transport: transport, context: request.context) {
            request.emit("INFO", "Waiting for SteamOS SSH", ["graphics_stage": .string("StartingSteamOS")])
        }
        transport.setSecret(password: request.password, passphrase: request.passphrase)
        try transport.connectWhileGuestStarts(context: request.context, endpointIdentity: {
            guard try endpoint() == initial else { throw CoreError("TARGET_CHANGED") }
            return initial
        })
        let session = try GuestService.connect(transport, password: request.password, passphrase: request.passphrase,
                                               context: request.context, allowDXMT: allowDXMT, verifyChallenge: {
            guard try endpoint() == initial else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
        }) {
            try hostIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: request.context, allowPublisherNetwork: true)
        }
        let state = try GuestService.state(transport, context: request.context, includeComponentHashes: !configured)
        guard state["boot"]?.text == session.boot else {
            throw CoreError("FX_ENTRY_MISMATCH", ["reason": .string("guest_boot_changed")])
        }
        return (session, state, session.plan)
    }

    static func compatibility(_ state: [String: JSONValue]) throws {
        guard state["vulkan"]?.boolean == true else {
            throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("vulkan_cmdline_missing")])
        }
        guard state["tool"]?.text == verifiedTool else {
            throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("compat_tool_mismatch")])
        }
        guard state["ntdll"]?.text == verifiedNTDLL else {
            throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("ntdll_hash_mismatch")])
        }
        let wine = state["wine_core"]?.object ?? [:]
        for (key, expected) in verifiedWine where wine[key]?.text != expected {
            throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("wine_core_mismatch"), "component": .string(key)])
        }
    }

    static func launchOptionsReady(_ launch: String?) -> Bool {
        guard let launch else { return false }
        return requiredLaunchTokens.allSatisfy { launch.contains($0) }
    }

    static func checkProxyPort() -> Bool {
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(UInt16(7890).bigEndian)
        inet_pton(AF_INET, "127.0.0.1", &address.sin_addr)
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var tv = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 }
        }
    }

    static func sudoFailure(_ result: CoreProcessResult) -> String {
        if result.timedOut { return "SSH_CONNECTION_TIMEOUT" }
        if result.status == 255 { return SSHTransport.failureCode(result.stderr) }
        let text = result.stderr.lowercased()
        if text.contains("not in the sudoers") || text.contains("not allowed") || text.contains("may not run sudo") { return "SUDO_PERMISSION_DENIED" }
        if text.contains("usage: sudo") || text.contains("command not found") { return "SUDO_COMMAND_FAILED" }
        if text.contains("sorry, try again") || text.contains("incorrect password") || text.contains("authentication failure") { return "SUDO_AUTH_FAILED" }
        if text.contains("a password is required") || text.contains("no password was provided") { return "AUTH_REQUIRED" }
        return "SUDO_COMMAND_FAILED"
    }


}

extension SSHTransport {
    func sudoVerifyArgs() -> [String] {
        ["-S", settings.socketPath, "-p", String(settings.port), "-l", settings.username,
         "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", settings.host, "LC_ALL=C sudo -S -p '' -v"]
    }

}

/// Only approved fixed operations can cross this boundary. Every passworded
/// invocation ignores prior timestamps (-k); target stdin is detached explicitly.
enum GuestPrivilegedExecutor {
    enum Operation {
        case verify
        case reboot(boot: String, machine: String, ticket: UUID)
        case fxLifecycle(boot: String, machine: String, restart: Bool)
        case ipv6(boot: String, values: [String: String])
        case networkIPv6(boot: String, before: [String: String], after: [String: String])
    }
    static let challenge = "HD2FX_SUDO_CHALLENGE:"
    static func quote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    static func script(_ operation: Operation) throws -> String {
        switch operation {
        case .verify: return "exec </dev/null\nid -u\n"
        case .reboot(let boot, let machine, let ticket):
            guard UUID(uuidString: boot) != nil, machine.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil else { throw CoreError("INVALID_ARGUMENT") }
            return """
            exec </dev/null
            set -eu
            [ "$(cat /proc/sys/kernel/random/boot_id)" = \(quote(boot)) ] || exit 73
            [ "$(cat /etc/machine-id)" = \(quote(machine)) ] || exit 73
            command -v systemd-run >/dev/null && [ -x /usr/bin/systemctl ] && command -v pgrep >/dev/null || exit 77
            for n in reaper helldivers2.exe; do
              if pgrep -x "$n" >/dev/null; then exit 75; else [ "$?" -eq 1 ] || exit 77; fi
            done
            printf 'HD2FX_COMMAND_STARTED\\n' >&2
            systemd-run --on-active=5s --collect --unit=hd2-native-reboot-\(ticket.uuidString.lowercased()) /usr/bin/systemctl reboot >/dev/null 2>&1 || exit 78
            printf 'HD2FX_REBOOT_SCHEDULED\\n'
            """

        case .fxLifecycle(let boot, let machine, let restart):
            guard UUID(uuidString: boot) != nil,
                  machine.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil else {
                throw CoreError("INVALID_ARGUMENT")
            }
            let action = restart ? "reboot" : "poweroff"
            // Recheck game/target in the timer too, immediately before dispatch.
            // One unit per Guest boot prevents repeating or racing opposite actions.
            let preflight = """
            set -eu
            [ "$(cat /proc/sys/kernel/random/boot_id)" = \(quote(boot)) ] || exit 73
            [ "$(cat /etc/machine-id)" = \(quote(machine)) ] || exit 73
            command -v systemd-run >/dev/null && [ -x /usr/bin/systemctl ] && command -v pgrep >/dev/null || exit 77
            for n in reaper helldivers2.exe; do
              if pgrep -x "$n" >/dev/null; then exit 75; else [ "$?" -eq 1 ] || exit 77; fi
            done
            """
            let dispatch = preflight + "\nexec /usr/bin/systemctl " + action
            return """
            exec </dev/null
            \(preflight)
            printf 'HD2FX_COMMAND_STARTED\\n' >&2
            systemd-run --on-active=5s --collect --unit=hd2-native-fx-power-\(boot.lowercased()) /bin/sh -c \(quote(dispatch)) >/dev/null 2>&1 || exit 79
            printf 'HD2FX_LIFECYCLE_SCHEDULED\\n'
            """
        case .networkIPv6(let boot, let before, let after):
            guard GuestIPv6Snapshot(boot: boot, values: before).valid,
                  GuestIPv6Snapshot(boot: boot, values: after).valid, Set(before.keys) == Set(after.keys) else { throw CoreError("INVALID_ARGUMENT") }
            var body = "exec </dev/null\nset -eu\n[ \"$(cat /proc/sys/kernel/random/boot_id)\" = " + quote(boot) + " ] || exit 73\n"
            body += "command -v pgrep >/dev/null || exit 77\nif pgrep -x helldivers2.exe >/dev/null || pgrep -x reaper >/dev/null; then exit 75; fi\n"
            body += "set -- /proc/sys/net/ipv6/conf/*/disable_ipv6\n[ \"$#\" -eq " + String(before.count) + " ] || exit 76\n"
            for key in before.keys.sorted() {
                body += "[ \"$(cat /proc/sys/net/ipv6/conf/" + key + "/disable_ipv6)\" = " + quote(before[key]!) + " ] || exit 76\n"
            }
            body += "printf 'HD2FX_COMMAND_STARTED\\n' >&2\n"
            let order = ["all", "default"] + after.keys.filter { $0 != "all" && $0 != "default" }.sorted()
            for key in order { body += "printf '%s' " + quote(after[key]!) + " > /proc/sys/net/ipv6/conf/" + key + "/disable_ipv6\n" }
            for key in order { body += "[ \"$(cat /proc/sys/net/ipv6/conf/" + key + "/disable_ipv6)\" = " + quote(after[key]!) + " ] || exit 74\n" }
            return body + "printf 'HD2FX_IPV6_OK\\n'\n"
        case .ipv6(let boot, let values):
            guard UUID(uuidString: boot) != nil, Set(values.keys) == Set(["all", "default", "eth0", "lo"]),
                  values.values.allSatisfy({ ["0", "1"].contains($0) }) else { throw CoreError("INVALID_ARGUMENT") }
            var body = "exec </dev/null\nset -eu\nprintf 'HD2FX_COMMAND_STARTED\\n' >&2\n[ \"$(cat /proc/sys/kernel/random/boot_id)\" = " + quote(boot) + " ] || exit 73\n"
            for key in ["all", "default", "eth0", "lo"] {
                body += "printf '%s' " + quote(values[key]!) + " > /proc/sys/net/ipv6/conf/" + key + "/disable_ipv6\n"
            }
            for key in ["all", "default", "eth0", "lo"] {
                body += "[ \"$(cat /proc/sys/net/ipv6/conf/" + key + "/disable_ipv6)\" = " + quote(values[key]!) + " ] || exit 74\n"
            }
            return body + "printf 'HD2FX_IPV6_OK\\n'\n"
        }
    }
    static func arguments(_ transport: SSHTransport, operation: Operation, hasPassword: Bool) throws -> [String] {
        let options = hasPassword ? "-k -S -p " + quote(challenge) : "-k -n -p ''"
        let remote = "LC_ALL=C sudo " + options + " -- /bin/sh -c " + quote(try script(operation))
        return ["-S", transport.settings.socketPath, "-p", String(transport.settings.port), "-l", transport.settings.username,
                "-o", "BatchMode=yes", "-o", "ProxyCommand=false", "-o", "StrictHostKeyChecking=yes", "-o", "ConnectTimeout=8"]
            + transport.imageHostKeyOptions + [transport.settings.host, remote]
    }
    static func run(_ transport: SSHTransport, operation: Operation, password: String?, approved: Bool = false,
                    context: CoreContext, verifyTarget: () throws -> Void,
                    process: (([String], String?, CoreContext) throws -> CoreProcessResult)? = nil) throws -> [String: JSONValue] {
        try context.check()
        try verifyTarget()
        switch operation { case .verify: break; default: if !approved { throw CoreError("CONFIRMATION_REQUIRED") } }
        let provided = password.flatMap { $0.isEmpty ? nil : $0 }
        if let provided, provided.contains("\n") || provided.contains("\r") || provided.contains("\0") {
            throw CoreError("SUDO_CREDENTIAL_INVALID")
        }
        let args = try arguments(transport, operation: operation, hasPassword: provided != nil)
        context.record("sudo_commands")
        let input = provided.map { $0 + "\n" }
        let result: CoreProcessResult
        if let process { result = try process(args, input, context) }
        else { result = try CoreProcess.run("/usr/bin/ssh", args, input: input, timeout: 30, context: context) }
        if result.stderr.contains(challenge) { context.record("sudo_password_challenges") }
        try context.check()
        if result.status != 0 {
            if result.status == 73 { throw CoreError("FX_ENTRY_MISMATCH", ["reason": .string("guest_boot_changed")]) }
            if result.status == 78 { throw CoreError("VM_REBOOT_REQUEST_FAILED") }
            if result.status == 79 { throw CoreError("FX_LIFECYCLE_REQUEST_FAILED") }
            if result.status == 77 { throw CoreError("UNSUPPORTED_CONFIGURATION") }
            if result.status == 75 { throw CoreError("GAME_ALREADY_RUNNING") }
            if result.status == 76 { throw CoreError("CONFIG_CHANGED") }
            if result.status == 74 { throw CoreError("IPV6_VERIFY_FAILED", ["command_started": .bool(true)]) }
            let code = LaunchService.sudoFailure(result)
            var details: [String: JSONValue] = ["command_started": .bool(result.stderr.contains("HD2FX_COMMAND_STARTED"))]
            if code == "AUTH_REQUIRED" { details["credential_kind"] = .string("sudo_password") }
            throw CoreError(code, details)
        }
        // A scheduled reboot intentionally invalidates the old connection; the dedicated
        // workflow must observe the new boot and reauthenticate before reporting success.
        switch operation {
        case .reboot, .fxLifecycle: break
        default: try verifyTarget()
        }
        let output = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        switch operation {
        case .verify:
            guard output == "0" else { throw CoreError("SUDO_COMMAND_FAILED") }
        case .reboot:
            guard output == "HD2FX_REBOOT_SCHEDULED" else { throw CoreError("VM_REBOOT_UNCONFIRMED") }
        case .fxLifecycle:
            guard output == "HD2FX_LIFECYCLE_SCHEDULED" else { throw CoreError("FX_LIFECYCLE_UNCONFIRMED") }
        case .ipv6, .networkIPv6:
            guard output == "HD2FX_IPV6_OK" else { throw CoreError("COMPATIBILITY_CHECK_FAILED") }
        }
        return ["sudo": .string("authenticated"), "command": .string("completed"),
                "password_verified": .bool(provided != nil && result.stderr.contains(challenge)),
                "cache_dependency": .bool(false)]
    }
}

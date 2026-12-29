import Foundation
import Darwin

/// Controlled OpenSSH transport. Secrets reach ssh only through the allocated PTY,
/// never argv, environment, files or logs.
final class SSHTransport {
    // Multiplexed authorization belongs to this App process, never another copy/restart.
    private static let namespace = "\(getpid())-" + String(UUID().uuidString.prefix(8))
    // Keep each App process's Steam API tunnel separate from other running copies.
    // OpenSSH still rejects a bind race and endpointIdentity verifies its ownership.
    private static let automaticCDPPort = availableCDPPort() ?? 18094
    private static func availableCDPPort() -> Int? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else { return nil }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let result = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &length)
            }
        }
        return result == 0 ? Int(UInt16(bigEndian: address.sin_port)) : nil
    }
    private static let ownershipLock = NSLock()
    private static var owned: Set<String> = []
    private static var reconnected: [String: Settings] = [:]
    private static var witnessChannels: [String: (pid: Int32, port: Int)] = [:]
    static func closeOwnedMasters(finishingApp: Bool = false) {
        ownershipLock.lock()
        let paths = owned, channels = witnessChannels
        owned = []; reconnected = [:]; witnessChannels = [:]
        ownershipLock.unlock()
        for path in paths {
            // Normal GUI exit only. Remove CDP forwarding and the listening socket;
            // OpenSSH -N exits after the already-open read-only channel ends.
            // Explicit credential revocation still terminates all channels immediately.
            if finishingApp, let channel = channels[path], kill(channel.pid, 0) == 0,
               (try? CoreProcess.run("/usr/bin/ssh", ["-S", path, "-O", "cancel", "-L",
                  "127.0.0.1:\(channel.port):127.0.0.1:8080", "127.0.0.1"], timeout: 3).status) == 0,
               (try? CoreProcess.run("/usr/bin/ssh", ["-S", path, "-O", "stop", "127.0.0.1"], timeout: 3).status) == 0 {
                continue
            }
            _ = try? CoreProcess.run("/usr/bin/ssh", ["-S", path, "-O", "exit", "127.0.0.1"], timeout: 3)
        }
    }
    struct Settings: Sendable, Equatable {
        var host: String
        var port: Int
        var username: String
        var auth: String
        var identityFile: String
        var cdpLocalPort: Int
        var socketPath: String
        var hostKeyAlias: String? = nil
    }

    let settings: Settings
    private(set) var passwordWasSent = false
    private(set) var password: String?
    private(set) var passphrase: String?

    init(settings: Settings) {
        self.settings = settings
    }

    private static func configuredSettings(_ configuration: [String: JSONValue], image: String? = nil) -> Settings {
        let ssh = configuration["ssh"]?.object ?? [:]
        let host = ssh["host"]?.text ?? "127.0.0.1"
        let port = ssh["port"]?.integer ?? 2222
        let username = ssh["username"]?.text ?? "steamos"
        let configuredCDP = ssh["cdp_local_port"]?.integer ?? 18094
        let cdp = configuredCDP == 18094 ? automaticCDPPort : configuredCDP
        let hostKeyAlias = (image ?? configuration["verified_ssh_image"]?.text).map { "hd2fx-steamos-" + $0 }
        let encoded = CoreJSON.encode(.object(["branch": .number(2), "host": .string(host),
                                               "port": .number(Double(port)), "user": .string(username),
                                               "image": hostKeyAlias.map(JSONValue.string) ?? .null,
                                               "cdp": .number(Double(cdp))]))
        let suffix = String(CoreHash.sha256(Data(encoded.utf8)).prefix(14))
        return Settings(host: host, port: port, username: username,
                        auth: ssh["auth"]?.text ?? "password", identityFile: ssh["identity_file"]?.text ?? "",
                        cdpLocalPort: cdp, socketPath: "/tmp/hd2fx-\(getuid())-\(namespace)-\(suffix).sock",
                        hostKeyAlias: hostKeyAlias)
    }

    static func make(_ configuration: [String: JSONValue], image: String? = nil) -> SSHTransport {
        let configured = configuredSettings(configuration, image: image)
        ownershipLock.lock(); let active = reconnected[configured.socketPath]; ownershipLock.unlock()
        return SSHTransport(settings: active ?? configured)
    }

    /// Adopt only this process's freshly authenticated, verified post-reboot master.
    /// Only connection metadata is registered; no password or authorization is persisted.
    static func adoptReconnected(_ transport: SSHTransport, configuration: [String: JSONValue], context: CoreContext) throws {
        let configured = configuredSettings(configuration), actual = transport.settings
        guard actual.host == configured.host, actual.port == configured.port, actual.username == configured.username,
              actual.auth == configured.auth, actual.identityFile == configured.identityFile,
              actual.hostKeyAlias == configured.hostKeyAlias,
              transport.masterPID(context: context) != nil else { throw CoreError("TARGET_CHANGED") }
        ownershipLock.lock(); defer { ownershipLock.unlock() }
        guard owned.contains(actual.socketPath) else { throw CoreError("TARGET_CHANGED") }
        reconnected[configured.socketPath] = actual
    }

    /// Setup/sudo checks own a fresh master and never alter/reuse the launch CDP tunnel.
    static func isolatedSetup(_ configuration: [String: JSONValue]) throws -> SSHTransport {
        guard let port = availableCDPPort() else { throw CoreError("SSH_LOCAL_PORT_BUSY") }
        var settings = make(configuration).settings
        settings.cdpLocalPort = port
        settings.socketPath = "/tmp/hd2fx-setup-\(getuid())-\(UUID().uuidString).sock"
        return SSHTransport(settings: settings)
    }

    /// A local forwarding bind race can retry once without weakening host checks.
    static func connectIsolatedSetup(_ configuration: [String: JSONValue], password: String?, passphrase: String?,
                                     context: CoreContext, endpointIdentity: (SSHTransport) throws -> String,
                                     onRetry: (String, Int) -> Void) throws -> SSHTransport {
        let first = try isolatedSetup(configuration)
        let pinnedEndpoint = try endpointIdentity(first)
        func connect(_ candidate: SSHTransport) throws -> SSHTransport {
            candidate.setSecret(password: password, passphrase: passphrase)
            do {
                try candidate.connectWhileGuestStarts(context: context, endpointIdentity: {
                    let identity = try endpointIdentity(candidate)
                    guard identity == pinnedEndpoint else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
                    return identity
                }, onRetry: onRetry)
                return candidate
            } catch {
                candidate.closeMaster()
                throw error
            }
        }
        do { return try connect(first) }
        catch let failure as CoreError where failure.code == "SSH_LOCAL_PORT_BUSY" {
            try context.check()
            onRetry(failure.code, 2)
            return try connect(isolatedSetup(configuration))
        }
    }

    static func localHost(_ host: String) -> Bool {
        ["127.0.0.1", "localhost", "::1"].contains(host)
    }

    var commandPrefix: [String] {
        ["-S", settings.socketPath, "-p", String(settings.port), "-l", settings.username,
         "-o", "ConnectTimeout=8", "-o", "StrictHostKeyChecking=accept-new",
         "-o", "NumberOfPasswordPrompts=1"] + imageHostKeyOptions
    }

    private var imageHostKeys: URL {
        CoreFS.nativeData().appendingPathComponent("steamOS-host-keys", isDirectory: true)
            .appendingPathComponent("known_hosts")
    }

    var imageHostKeyOptions: [String] {
        guard let alias = settings.hostKeyAlias else { return [] }
        let path = imageHostKeys.path.replacingOccurrences(of: "%", with: "%%")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return ["-o", "HostKeyAlias=" + alias, "-o", "UserKnownHostsFile=\"" + path + "\""]
    }

    private func prepareImageHostKeys() throws {
        guard settings.hostKeyAlias != nil else { return }
        let file = imageHostKeys
        guard CoreFS.noSymlink(file.deletingLastPathComponent()) else { throw CoreError("UNSAFE_PATH") }
        try CoreFS.ensurePrivateDirectory(file.deletingLastPathComponent())
        let fd = open(file.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK, mode_t(0o600))
        guard fd >= 0 else { throw CoreError("UNSAFE_PATH") }
        defer { close(fd) }
        var attributes = stat()
        guard fstat(fd, &attributes) == 0, attributes.st_mode & S_IFMT == S_IFREG,
              attributes.st_uid == getuid(), attributes.st_mode & 0o077 == 0, attributes.st_nlink == 1 else {
            throw CoreError("UNSAFE_PATH")
        }
    }

    private func requireExistingImageHostKeys() throws {
        let file = imageHostKeys
        guard settings.hostKeyAlias != nil, CoreFS.noSymlink(file.deletingLastPathComponent()) else {
            throw CoreError("SSH_HOST_KEY_MISMATCH")
        }
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw CoreError("SSH_HOST_KEY_MISMATCH") }
        defer { close(fd) }
        var attributes = stat()
        guard fstat(fd, &attributes) == 0, attributes.st_mode & S_IFMT == S_IFREG,
              attributes.st_uid == getuid(), attributes.st_mode & 0o077 == 0, attributes.st_nlink == 1 else {
            throw CoreError("UNSAFE_PATH")
        }
    }

    private var authArguments: [String] {
        if settings.auth == "key" {
            var args = ["-o", "PreferredAuthentications=publickey"]
            if !settings.identityFile.isEmpty {
                args += ["-i", (settings.identityFile as NSString).expandingTildeInPath, "-o", "IdentitiesOnly=yes"]
            }
            return args
        }
        return ["-o", "PreferredAuthentications=password,keyboard-interactive"]
    }

    func reachable(timeout: TimeInterval = 0.7) -> Bool {
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(UInt16(settings.port).bigEndian)
        if inet_pton(AF_INET, settings.host, &address.sin_addr) != 1 {
            // Hostnames resolve through the system resolver.
            guard let host = gethostbyname(settings.host), let first = host.pointee.h_addr_list?[0] else { return false }
            memcpy(&address.sin_addr, UnsafeRawPointer(first), Int(host.pointee.h_length))
        }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    /// Returns the master pid when an authenticated multiplexed connection already exists.
    func masterPID(context: CoreContext? = nil) -> Int? {
        guard let result = try? CoreProcess.run("/usr/bin/ssh",
                                                 ["-S", settings.socketPath, "-O", "check", settings.host],
                                                 timeout: 8, context: context) else { return nil }
        let text = result.stderr + result.stdout
        guard let match = text.range(of: #"Master running \(pid=(\d+)\)"#, options: .regularExpression) else { return nil }
        let digits = text[match].filter(\.isNumber)
        return Int(digits)
    }

    /// macOS script uses forkpty/login_tty. Process + openpty alone does not
    /// supply /dev/tty to OpenSSH when launched from Finder/LaunchServices.
    static func interactiveCommand(_ arguments: [String], executable: String = "/usr/bin/ssh") -> (String, [String]) {
        ("/usr/bin/script", ["-q", "/dev/null", executable] + arguments)
    }

    static func failureCode(_ output: String, timedOut: Bool = false) -> String {
        let text = output.lowercased()
        if text.contains("host identification has changed") || text.contains("host key verification failed") { return "SSH_HOST_KEY_MISMATCH" }
        if text.contains("address already in use") || text.contains("cannot listen to port") { return "SSH_LOCAL_PORT_BUSY" }
        if text.contains("kex_exchange_identification") &&
            (text.contains("connection reset") || text.contains("connection closed")) {
            return "SSH_HANDSHAKE_INTERRUPTED"
        }
        if text.contains("connection refused") { return "SSH_CONNECTION_REFUSED" }
        if timedOut || text.contains("connection timed out") || text.contains("operation timed out") { return "SSH_CONNECTION_TIMEOUT" }
        if text.contains("permission denied") || text.contains("authentication failed") { return "SSH_AUTH_FAILED" }
        if text.contains("could not resolve hostname") || text.contains("no route to host") { return "SSH_CONNECTION_UNREACHABLE" }
        return "SSH_PROTOCOL_ERROR"
    }

    /// Retry a bounded startup failure only on the original, verified FX endpoint.
    /// Host-key failures and failures after a credential challenge are terminal.
    func connectWhileGuestStarts(context: CoreContext, endpointIdentity: () throws -> String,
                                 onRetry: (String, Int) -> Void = { _, _ in }) throws {
        let original = try endpointIdentity()
        for attempt in 1...3 {
            try context.check()
            if attempt > 1 {
                guard try endpointIdentity() == original else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
            }
            do {
                try connectOnce(context: context) {
                    guard try endpointIdentity() == original else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
                }
                return
            } catch let error as CoreError {
                let transient = ["SSH_HANDSHAKE_INTERRUPTED", "SSH_CONNECTION_REFUSED", "SSH_CONNECTION_TIMEOUT"]
                guard attempt < 3, transient.contains(error.code),
                      error.details["before_credentials"]?.boolean == true else { throw error }
                onRetry(error.code, attempt + 1)
                let until = CoreClock.monotonic + Double(attempt)
                while CoreClock.monotonic < until {
                    try context.check()
                    Thread.sleep(forTimeInterval: 0.1)
                }
            }
        }
    }

    func connectOnce(context: CoreContext? = nil, forwarding: Bool = true, requireKnownHost: Bool = false,
                     verifyChallenge: () throws -> Void = {}) throws {
        if masterPID(context: context) != nil {
            context?.record("ssh_master_reused")
            return
        }
        if requireKnownHost {
            try requireExistingImageHostKeys()
        } else {
            try prepareImageHostKeys()
        }
        context?.record("ssh_connection_attempts")
        // SSH takes the first value of an option. Strict, image-scoped
        // known-host checking therefore comes before the normal connect options.
        let strict = ["-o", "StrictHostKeyChecking=yes", "-o", "GlobalKnownHostsFile=/dev/null",
                      "-o", "UpdateHostKeys=no", "-o", "ProxyCommand=none", "-o", "ProxyJump=none"]
        var arguments = (requireKnownHost ? strict : []) + commandPrefix + authArguments
        arguments += ["-M", "-N", "-f", "-o", "ControlMaster=yes", "-o", "ExitOnForwardFailure=yes",
                      "-o", "ServerAliveInterval=5", "-o", "ServerAliveCountMax=3"]
        arguments += forwarding ? ["-L", "127.0.0.1:\(settings.cdpLocalPort):127.0.0.1:8080"] : ["-o", "ClearAllForwardings=yes"]
        arguments.append(settings.host)
        let process = Process()
        let command = Self.interactiveCommand(arguments)
        process.executableURL = URL(fileURLWithPath: command.0)
        process.arguments = command.1
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8"]
        var masterFD: Int32 = 0, slaveFD: Int32 = 0
        var size = winsize(ws_row: 40, ws_col: 120, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&masterFD, &slaveFD, nil, nil, &size) == 0 else { throw CoreError("SSH_UNAVAILABLE") }
        var terminal = termios()
        if tcgetattr(slaveFD, &terminal) == 0 {
            terminal.c_lflag &= ~tcflag_t(ECHO | ECHONL)
            _ = tcsetattr(slaveFD, TCSANOW, &terminal)
        }
        let slave = FileHandle(fileDescriptor: slaveFD, closeOnDealloc: false)
        process.standardInput = slave
        process.standardOutput = slave
        process.standardError = slave
        do { try process.run() } catch { close(masterFD); close(slaveFD); throw CoreError("SSH_UNAVAILABLE") }
        close(slaveFD)
        defer { close(masterFD) }
        let deadline = min(context?.deadline ?? .greatestFiniteMagnitude, CoreClock.monotonic + 25)
        var buffer = Data()
        var sent = false
        var exited = false
        // All early exits close the PTY, terminating the script-owned SSH session.
        defer {
            if process.isRunning { process.terminate() }
        }
        while CoreClock.monotonic < deadline {
            if context?.isCancelled == true { process.terminate(); throw CoreError("CANCELLED") }
            var descriptor = pollfd(fd: masterFD, events: Int16(POLLIN), revents: 0)
            let ready = poll(&descriptor, 1, 150)
            if ready > 0, (descriptor.revents & Int16(POLLIN)) != 0 {
                var chunk = [UInt8](repeating: 0, count: 4096)
                let count = read(masterFD, &chunk, chunk.count)
                if count > 0 {
                    buffer.append(contentsOf: chunk.prefix(count))
                    if buffer.count > 8192 { buffer = buffer.suffix(8192) }
                }
            }
            if !process.isRunning { exited = true; break }
            let text = String(decoding: buffer, as: UTF8.self).lowercased()
            if !sent, text.contains("password" + ":"), !text.contains("passphrase for key") {
                guard let value = password else {
                    process.terminate()
                    throw CoreError("AUTH_REQUIRED", ["credential_kind": .string("password")])
                }
                guard !value.contains("\n"), !value.contains("\r") else {
                    process.terminate(); throw CoreError("SSH_AUTH_FAILED")
                }
                try verifyChallenge()
                let payload = Array((value + "\n").utf8)
                _ = payload.withUnsafeBytes { write(masterFD, $0.baseAddress, payload.count) }
                sent = true
                passwordWasSent = true
                context?.record("ssh_password_challenges")
            } else if !sent, text.contains("passphrase for key") {
                guard let value = passphrase else {
                    process.terminate()
                    throw CoreError("AUTH_REQUIRED", ["credential_kind": .string("passphrase")])
                }
                guard !value.contains("\n"), !value.contains("\r") else {
                    process.terminate(); throw CoreError("SSH_AUTH_FAILED")
                }
                try verifyChallenge()
                let payload = Array((value + "\n").utf8)
                _ = payload.withUnsafeBytes { write(masterFD, $0.baseAddress, payload.count) }
                sent = true
                context?.record("ssh_key_passphrase_challenges")
            }
        }
        if !exited {
            process.terminate()
            let grace = CoreClock.monotonic + 1
            while process.isRunning && CoreClock.monotonic < grace { Thread.sleep(forTimeInterval: 0.01) }
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
            throw CoreError(Self.failureCode(String(decoding: buffer, as: UTF8.self), timedOut: true), ["before_credentials": .bool(!sent)])
        }
        process.waitUntilExit()
        let text = String(decoding: buffer, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            let code = Self.failureCode(text)
            if code == "SSH_AUTH_FAILED" { password = nil; passphrase = nil }
            throw CoreError(code, ["before_credentials": .bool(!sent), "password_challenged": .bool(passwordWasSent)])
        }
        guard masterPID(context: context) != nil else { throw CoreError("SSH_PROTOCOL_ERROR") }
        context?.record("ssh_authentications_succeeded")
        Self.ownershipLock.lock(); Self.owned.insert(settings.socketPath); Self.ownershipLock.unlock()
    }

    func setSecret(password: String?, passphrase: String?) {
        if let password { self.password = password }
        if let passphrase { self.passphrase = passphrase }
    }

    static func quoteWitness(_ script: String) -> String { "sh -c " + "'" + script.replacingOccurrences(of: "'", with: #"'\''"#) + "'" }

    /// One fixed Guest command over the existing authenticated master. No auth
    /// fallback, no new forwards; the child's stdin contains only a session key
    /// followed by single-letter witness/heartbeat requests.
    func openWitnessChannel(_ script: String, input: FileHandle, output: FileHandle) throws -> Process {
        Self.ownershipLock.lock()
        defer { Self.ownershipLock.unlock() }
        guard Self.owned.contains(settings.socketPath) else { throw CoreError("SSH_UNAVAILABLE") }
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        child.arguments = ["-T"] + multiplexArguments + [Self.quoteWitness(script)]
        child.standardInput = input; child.standardOutput = output; child.standardError = FileHandle.nullDevice
        try child.run()
        Self.witnessChannels[settings.socketPath] = (child.processIdentifier, settings.cdpLocalPort)
        return child
    }

    private var multiplexArguments: [String] {
        ["-S", settings.socketPath, "-p", String(settings.port), "-l", settings.username,
         "-o", "BatchMode=yes", "-o", "ProxyCommand=false", "-o", "StrictHostKeyChecking=yes", "-o", "ConnectTimeout=8"]
            + imageHostKeyOptions + [settings.host]
    }

    /// Runs a command through the existing master with BatchMode (never prompts).
    func run(_ script: String, timeout: TimeInterval = 30, context: CoreContext? = nil,
             onStderrLine: ((String) -> Void)? = nil) throws -> CoreProcessResult {
        let arguments = multiplexArguments + ["sh", "-s"]
        let result = try CoreProcess.run("/usr/bin/ssh", arguments, input: script, timeout: timeout, context: context,
                                         startedCounter: "ssh_guest_command_processes", onStderrLine: onStderrLine)
        if result.timedOut { throw CoreError("TIMEOUT") }
        if result.status == 255 { throw CoreError(Self.failureCode(result.stderr)) }
        return result
    }

    /// Transfers a verified local archive through this process's authenticated SSH master.
    func upload(_ file: URL, to remote: String, context: CoreContext, timeout: TimeInterval = 180) throws {
        guard masterPID(context: context) != nil,
              remote.range(of: "^/[A-Za-z0-9/_.-]+$", options: .regularExpression) != nil,
              !file.path.contains(where: \.isNewline) else { throw CoreError("TARGET_CHANGED") }
        let escaped = file.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let arguments = ["-q", "-b", "-", "-P", String(settings.port),
                         "-o", "ControlPath=" + settings.socketPath, "-o", "ControlMaster=no",
                         "-o", "ProxyCommand=false", "-o", "StrictHostKeyChecking=yes"]
            + imageHostKeyOptions + [settings.username + "@" + settings.host]
        let result = try CoreProcess.run("/usr/bin/sftp", arguments, input: "put \"\(escaped)\" \"\(remote)\"\n",
                                         timeout: timeout, context: context, startedCounter: "sftp_upload_processes")
        guard result.status == 0 else { throw CoreError(result.timedOut ? "TIMEOUT" : "COMPONENT_INSTALL_FAILED") }
    }

    func closeMaster() {
        Self.ownershipLock.lock(); Self.owned.remove(settings.socketPath)
        Self.reconnected = Self.reconnected.filter { $0.value.socketPath != settings.socketPath }
        Self.ownershipLock.unlock()
        _ = try? CoreProcess.run("/usr/bin/ssh", ["-S", settings.socketPath, "-O", "exit", settings.host], timeout: 8)
    }
}

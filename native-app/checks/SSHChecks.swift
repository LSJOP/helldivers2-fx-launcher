#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Foundation
import Darwin

@main struct SSHChecks {
    static func main() throws {
        if CommandLine.arguments.contains("--socket-probe") { print(SSHTransport.make([:]).settings.socketPath); return }
        if CommandLine.arguments.contains("--tty-child") {
            let fd = open("/dev/tty", O_RDWR | O_NOCTTY)
            guard fd >= 0 else { exit(41) }
            var terminal = termios()
            guard tcgetattr(fd, &terminal) == 0 else { exit(42) }
            terminal.c_lflag &= ~tcflag_t(ECHO | ECHONL)
            _ = tcsetattr(fd, TCSANOW, &terminal)
            let prompt = Array("Password:".utf8)
            _ = prompt.withUnsafeBytes { write(fd, $0.baseAddress, prompt.count) }
            var bytes = [UInt8](repeating: 0, count: 128)
            let count = read(fd, &bytes, bytes.count)
            let good = String(decoding: bytes.prefix(max(0, count)), as: UTF8.self) == "fixture-secret\n"
            close(fd)
            print(good ? "TTY_AUTH_OK" : "TTY_AUTH_FAILED")
            exit(good ? 0 : 43)
        }
        var failures = 0, passes = 0
        func check(_ value: Bool, _ name: String) {
            if value { passes += 1; print("PASS \(name)") }
            else { failures += 1; print("FAIL \(name)") }
        }
        let measured = CoreContext(timeout: 5)
        for input: String? in [nil, "", String(repeating: "流水 abc\n", count: 16_384)] {
            var messages: [String] = []
            let result = try CoreProcess.run("/bin/sh", ["-c", "echo start >&2; cat; echo end >&2"],
                                             input: input, timeout: 5, onStderrLine: { messages.append($0) })
            check(result.status == 0 && !result.timedOut && result.stdout == (input ?? "") &&
                  messages == ["start", "end"], "streaming subprocess handles EOF, output and diagnostic lines")
        }
        let timed = try CoreProcess.run("/bin/sleep", ["5"], timeout: 0.1)
        check(timed.timedOut && timed.status == -1, "timed worker is reaped without a stdin pipe")
        _ = try CoreProcess.run("/usr/bin/true", [], context: measured, startedCounter: "fixture_processes")
        _ = try CoreProcess.run("/usr/bin/true", [], context: measured)
        do { _ = try CoreProcess.run("/nonexistent-fixture-binary", [], context: measured, startedCounter: "fixture_processes") }
        catch let error as CoreError { check(error.code == "PROCESS_UNAVAILABLE", "failed process start is distinguished") }
        measured.markElapsed("fixture_first_milestone_ms")
        let firstMilestone = measured.measurements["fixture_first_milestone_ms"]
        measured.cancel()
        measured.markElapsed("fixture_first_milestone_ms")
        do { _ = try CoreProcess.run("/usr/bin/true", [], context: measured, startedCounter: "fixture_processes") }
        catch let error as CoreError { check(error.code == "CANCELLED", "cancelled process is not started") }
        check(measured.measurements["fixture_processes"]?.integer == 1, "counts only requested subprocesses actually started")
        check(firstMilestone != nil && measured.measurements["fixture_first_milestone_ms"] == firstMilestone,
              "retains the first milestone in the request")
        check(LaunchService.openSSHExpectation(fxRunning: true, livePort: nil, enabledForNextBoot: false) == nil &&
              LaunchService.openSSHExpectation(fxRunning: true, livePort: 2222, enabledForNextBoot: false) == true &&
              LaunchService.openSSHExpectation(fxRunning: true, livePort: -1, enabledForNextBoot: true) == false &&
              LaunchService.openSSHExpectation(fxRunning: false, livePort: nil, enabledForNextBoot: false) == false,
              "next-boot preference never masquerades as a running FX forward")
        let unavailable = "ssh_listener_not_ready"
        check(LaunchService.incompleteSSHForward(reason: unavailable, observedPort: nil, expectedPort: 2222,
                                                  timedOut: false) == nil,
              "running FX can wait for an unopened listener without claiming Guest boot failed")
        check(LaunchService.incompleteSSHForward(reason: unavailable, observedPort: 2222, expectedPort: 2222,
                                                  timedOut: true)?.code == "SSH_CONNECTION_TIMEOUT",
              "stable host with expected forward and no listener reports SSH timeout")
        check(LaunchService.incompleteSSHForward(reason: unavailable, observedPort: -1, expectedPort: 2222,
                                                  timedOut: false)?.code == "FX_SSH_DISABLED",
              "upstream -1 disables the live forward and fails without sending credentials")
        let mismatch = LaunchService.incompleteSSHForward(reason: unavailable, observedPort: 2226, expectedPort: 2222,
                                                           timedOut: false)
        check(mismatch?.code == "FX_SSH_PORT_MISMATCH" && mismatch?.details["forwarded_port"]?.integer == 2226,
              "changed live port gives precise evidence without falling back to an unbound target")
        check(LaunchService.incompleteSSHForward(reason: "ssh_listener_not_owned_by_fx", observedPort: 2222,
                                                  expectedPort: 2222, timedOut: true) == nil,
              "unowned listener remains an identity failure, never a retry")
        check(LaunchService.forwardedSSHPort("/Applications/FX Steam Launcher.app/Contents/Resources/gvproxy -ssh-port 2226 -debug") == 2226,
              "FX's active non-default SSH forward is recognized")
        check(LaunchService.forwardedSSHPort("/fx/gvproxy -ssh-port -1") == -1 &&
              LaunchService.forwardedSSHPort("/fx/gvproxy -ssh-port 2226 -ssh-port 2227") == nil &&
              LaunchService.forwardedSSHPort("/fx/gvproxy -ssh-port 65536") == nil,
              "disabled, ambiguous and invalid forwards remain distinct")
        let transport = SSHTransport.make(["ssh": .object(["host": .string("127.0.0.1"),
            "port": .number(2222), "username": .string("steamos"), "auth": .string("password")])])
        check(SSHTransport.make([:]).settings.cdpLocalPort == SSHTransport.make([:]).settings.cdpLocalPort,
              "automatic tunnel port is stable within this App process")
        let customPort = SSHTransport.make(["ssh": .object(["cdp_local_port": .number(19094)])])
        check(customPort.settings.cdpLocalPort == 19094, "explicit custom tunnel port is retained")
        let isolatedA = try SSHTransport.isolatedSetup([:]), isolatedB = try SSHTransport.isolatedSetup([:])
        check(isolatedA.settings.socketPath != isolatedB.settings.socketPath, "setup actions own distinct SSH masters")
        check(isolatedA.settings.socketPath != transport.settings.socketPath, "setup never occupies the launch tunnel socket")
        check(isolatedA.settings.host == transport.settings.host && isolatedA.settings.port == transport.settings.port, "setup retains effective local endpoint")
        check(isolatedA.settings.cdpLocalPort >= 1024 && isolatedA.settings.cdpLocalPort <= 65_535,
              "setup uses a kernel-selected nonprivileged tunnel port")
        let rejectedDetails: [String: JSONValue] = [
            "password": .string("fixture-never-bridge"), "password_challenged": .bool(true),
            "nested": .object(["password_challenged": .bool(true)])]
        let bridged = CoreRedaction.operationFailureDetails(rejectedDetails)
        check(bridged["password_challenged"]?.boolean == true, "redacted Core error preserves typed SSH challenge proof for recovery")
        check(bridged["password"] == nil && bridged["nested"]?.object["password_challenged"] == nil,
              "Core error does not preserve a secret or nested lookalike")
        check(CoreRedaction.operationFailureDetails(["password_challenged": .bool(false)])["password_challenged"]?.boolean == false,
              "explicit absence of challenge survives the bridge")
        check(CoreRedaction.operationFailureDetails(["password_challenged": .string("fixture-never-bridge")])["password_challenged"] == nil,
              "a nonboolean challenge lookalike remains redacted")
        check(CoreRedaction.container(.object(rejectedDetails)).object["password_challenged"] == nil,
              "general diagnostic filtering remains unchanged")
        let passwordRejected = CoreError("SSH_AUTH_FAILED", ["password_challenged": .bool(true)])
        let liveGraphics = GraphicsModeService.initialConnectionFailure(passwordRejected, fxWasRunning: true)
        let liveFailure = CoreRedaction.operationFailureDetails(liveGraphics.details)
        check(liveFailure["password_challenged"]?.boolean == true && liveFailure["reason"]?.text == "password_rejected_before_operation" &&
              liveGraphics.details["recovery"]?.text == "unchanged", "only the initial live graphics SSH challenge is eligible for bounded recovery")
        let coldGraphics = GraphicsModeService.initialConnectionFailure(passwordRejected, fxWasRunning: false)
        check(coldGraphics.details["reason"] == nil, "graphics authentication after starting FX cannot replay the operation")
        let graphicTimeout = GraphicsModeService.initialConnectionFailure(
            CoreError("SSH_CONNECTION_TIMEOUT", ["password_challenged": .bool(true)]), fxWasRunning: true)
        check(graphicTimeout.details["reason"] == nil, "transport timeout does not retry credentials even after a challenge")
        let graphicsNoChallenge = GraphicsModeService.initialConnectionFailure(CoreError("SSH_AUTH_FAILED"), fxWasRunning: true)
        check(graphicsNoChallenge.details["reason"] == nil, "SSH error with no password challenge does not authorize retry")
        let graphicWrongImage = GraphicsModeService.initialConnectionFailure(CoreError("TARGET_CHANGED"), fxWasRunning: true)
        check(graphicWrongImage.details["reason"] == nil, "different graphics target does not authorize retry")
        let binding = try SSHEnvironmentBackend.deploymentBinding("100|[200]|300|127.0.0.1:2222|fixture-start", fxPath: "/fixture/FX.app")
        check(binding == (try SSHEnvironmentBackend.deploymentBinding("100|[200]|301|127.0.0.1:2222|fixture-start", fxPath: "/fixture/FX.app")), "new authenticated master preserves deployment target")
        check(binding != (try SSHEnvironmentBackend.deploymentBinding("101|[200]|301|127.0.0.1:2222|fixture-start", fxPath: "/fixture/FX.app")), "changed FX process invalidates deployment target")
        check(binding != (try SSHEnvironmentBackend.deploymentBinding("100|[200]|301|127.0.0.1:2222|fixture-start", fxPath: "/fixture/Other.app")), "changed FX selection invalidates deployment target")
        do { _ = try SSHEnvironmentBackend.deploymentBinding("malformed", fxPath: "/fixture/FX.app"); check(false, "malformed target rejected") }
        catch { check(true, "malformed target rejected") }
        check(transport.commandPrefix.first == "-S", "argv begins with option, never duplicate executable")
        let command = SSHTransport.interactiveCommand(transport.commandPrefix)
        check(command.1.filter { $0 == "/usr/bin/ssh" }.count == 1, "exactly one OpenSSH executable")
        check(command.1.contains("StrictHostKeyChecking=accept-new"), "host identity checking retained")
        check(transport.settings.port == 2222 && transport.settings.username == "steamos", "effective configured endpoint")
        check(SSHTransport.make([:]).settings.socketPath == transport.settings.socketPath, "same process reuses its own transport namespace")
        let childSocket = try CoreProcess.run(URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.path, ["--socket-probe"])
        check(childSocket.status == 0 && childSocket.stdout.trimmingCharacters(in: .whitespacesAndNewlines) != transport.settings.socketPath, "new process cannot restore old SSH master authorization")
        let cases = [("Connection refused", "SSH_CONNECTION_REFUSED"),
                     ("Operation timed out", "SSH_CONNECTION_TIMEOUT"),
                     ("Permission denied", "SSH_AUTH_FAILED"),
                     ("REMOTE HOST IDENTIFICATION HAS CHANGED!", "SSH_HOST_KEY_MISMATCH"),
                     ("Host key verification failed", "SSH_HOST_KEY_MISMATCH"),
                     ("bind: Address already in use", "SSH_LOCAL_PORT_BUSY"),
                     ("Could not resolve hostname", "SSH_CONNECTION_UNREACHABLE"),
                     ("kex_exchange_identification: read: Connection reset by peer", "SSH_HANDSHAKE_INTERRUPTED"),
                     ("kex_exchange_identification: closed", "SSH_PROTOCOL_ERROR")]
        for (text, code) in cases { check(SSHTransport.failureCode(text) == code, code) }
        check(SSHTransport.failureCode("", timedOut: true) == "SSH_CONNECTION_TIMEOUT", "deadline classification")
        check(transport.sudoVerifyArgs().last == "LC_ALL=C sudo -S -p '' -v", "remote shell preserves empty sudo prompt")
        let sudoCases: [(Int32, String, Bool, String)] = [
            (1, "sudo: a password is required", false, "AUTH_REQUIRED"),
            (1, "sudo: no password was provided", false, "AUTH_REQUIRED"),
            (1, "Sorry, try again.", false, "SUDO_AUTH_FAILED"),
            (1, "not in the sudoers file", false, "SUDO_PERMISSION_DENIED"),
            (1, "usage: sudo -v", false, "SUDO_COMMAND_FAILED"),
            (255, "Connection refused", false, "SSH_CONNECTION_REFUSED"),
            (-1, "", true, "SSH_CONNECTION_TIMEOUT"),
            (1, "unexpected remote failure", false, "SUDO_COMMAND_FAILED")]
        for (status, stderr, timedOut, expected) in sudoCases {
            check(LaunchService.sudoFailure(CoreProcessResult(status: status, stdout: "", stderr: stderr, timedOut: timedOut)) == expected, "sudo distinguishes \(expected)")
        }
        // Run the same native controlling-terminal wrapper against a synthetic password
        // challenge. No real Guest, password, known_hosts or SSH server is used.
        let child = SSHTransport.interactiveCommand(["--tty-child"], executable: URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.path)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: child.0); process.arguments = child.1
        var master: Int32 = 0, slave: Int32 = 0
        guard openpty(&master, &slave, nil, nil, nil) == 0 else { fatalError("fixture PTY") }
        var term = termios(); _ = tcgetattr(slave, &term); term.c_lflag &= ~tcflag_t(ECHO | ECHONL); _ = tcsetattr(slave, TCSANOW, &term)
        let handle = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
        process.standardInput = handle; process.standardOutput = handle; process.standardError = handle
        try process.run(); close(slave)
        var output = Data(); var sent = false
        let deadline = CoreClock.monotonic + 5
        while CoreClock.monotonic < deadline {
            var descriptor = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
            if poll(&descriptor, 1, 100) > 0 && descriptor.revents & Int16(POLLIN) != 0 {
                var chunk = [UInt8](repeating: 0, count: 4096)
                let n = read(master, &chunk, chunk.count)
                if n > 0 { output.append(contentsOf: chunk.prefix(n)) }
            }
            if !sent && String(decoding: output, as: UTF8.self).contains("Password:") {
                let payload = Array("fixture-secret\n".utf8)
                _ = payload.withUnsafeBytes { write(master, $0.baseAddress, payload.count) }; sent = true
            }
            if !process.isRunning { break }
        }
        if process.isRunning { process.terminate() }
        process.waitUntilExit(); close(master)
        let text = String(decoding: output, as: UTF8.self)
        check(sent && text.contains("TTY_AUTH_OK") && process.terminationStatus == 0, "GUI-style PTY opens controlling tty and answers password")
        check(!text.contains("fixture-secret"), "synthetic password never echoed")
        // Exercise the production transport against a deliberately closed local fixture port.
        let closed = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in(); address.sin_family = sa_family_t(AF_INET); address.sin_addr.s_addr = inet_addr("127.0.0.1")
        _ = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(closed, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(closed, $0, &length) } }
        close(closed)
        let refusal = SSHTransport.make(["ssh": .object(["port": .number(Double(UInt16(bigEndian: address.sin_port)))])])
        do { try refusal.connectOnce(forwarding: false); check(false, "closed port rejected") }
        catch let error as CoreError { check(error.code == "SSH_CONNECTION_REFUSED", "production transport closed port classification [\(error.code)]") }
        check(!transport.passwordWasSent, "cached or absent authentication never proves password")
        print("SSH checks: \(passes) passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}

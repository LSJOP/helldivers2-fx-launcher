#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Foundation

// Simulated process rows and sudo reply only. No FX or Guest is launched.
func checkFXLifecycle() {
    let executable = "/tmp/lifecycle-fixture/Contents/MacOS/steamac-vm"
    func process(_ pid: Int, parent: Int, started: String = "original", command: String? = nil) -> LaunchService.ProcessRow {
        .init(pid: pid, ppid: parent, start: started, command: command ?? executable)
    }
    let supervisor = process(11, parent: 1)
    let initial = [11: supervisor, 12: process(12, parent: 11)]
    let replacement = [11: supervisor, 14: process(14, parent: 11, started: "new boot")]
    let current = try! FXLifecycleService.Worker.capture(executable: executable, rows: initial)
    check(try! !current.transition(executable: executable, rows: initial, restart: false), "FX Stop never confirms while exact worker remains")
    check(try! !current.transition(executable: executable, rows: [11: supervisor], restart: true), "FX restart waits through the original supervisor's between-worker state")
    check(try! current.transition(executable: executable, rows: replacement, restart: true), "FX restart requires worker replacement beneath original supervisor")
    check(try! current.transition(executable: executable, rows: [20: process(20, parent: 1, command: "/tmp/another/steamac-vm")], restart: false), "FX stop can complete while unrelated FX still runs")
    checkThrows("TARGET_CHANGED", "FX stop never reports success after a new same-path worker appears") {
        _ = try current.transition(executable: executable, rows: replacement, restart: false)
    }
    checkThrows("TARGET_CHANGED", "FX restart rejects same PID with different start time") {
        _ = try current.transition(executable: executable, rows: [11: process(11, parent: 1, started: "replacement"), 12: process(12, parent: 11)], restart: true)
    }
    checkThrows("FX_LIFECYCLE_UNCONFIRMED", "FX restart cannot report success on supervisor exit") {
        _ = try current.transition(executable: executable, rows: [:], restart: true)
    }
    checkThrows("FX_IDENTITY_UNVERIFIED", "FX Stop refuses ambiguous extra workers") {
        _ = try FXLifecycleService.Worker.capture(executable: executable,
                                                rows: [11: supervisor, 12: process(12, parent: 11), 13: process(13, parent: 11)])
    }

    let boot = "c0ef269c-d79d-432f-ba31-387cb288ec01"
    let machine = String(repeating: "e", count: 32)
    for restart in [false, true] {
        let operation = GuestPrivilegedExecutor.Operation.fxLifecycle(boot: boot, machine: machine, restart: restart)
        let script = try! GuestPrivilegedExecutor.script(operation)
        let action = restart ? "reboot" : "poweroff"
        check(script.components(separatedBy: boot).count == 4 && script.components(separatedBy: machine).count == 3,
            "FX \(action) verifies boot and machine before scheduling and dispatch")
        check(script.components(separatedBy: "for n in reaper helldivers2.exe").count == 3,
            "FX \(action) rechecks gameplay immediately before actually acting")
        check(script.contains("systemctl " + action) && !script.contains("--force") && !script.contains("kill "),
            "FX \(action) uses only an orderly systemd action")
    }
    checkThrows("INVALID_ARGUMENT", "FX lifecycle rejects boot input outside the fixed script grammar") {
        _ = try GuestPrivilegedExecutor.script(.fxLifecycle(boot: "not-a-boot", machine: machine, restart: true))
    }
}

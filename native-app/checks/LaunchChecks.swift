import Foundation

@main struct LaunchChecks {
    static func main() throws {
        func check(_ value: Bool, _ message: String) throws {
            guard value else { throw ErrorState("ASSERTION_FAILED", method: message) }
            print("PASS " + message)
        }
        let now = ContinuousClock.now
        let dispatched = GameRuntime.dispatching(now + .seconds(30))
        func observed(_ state: GameRuntime, _ running: Bool?, host: Bool = true, failed: Bool = false,
                      after: Duration = .zero) -> GameRuntime {
            state.observing(running: running, hostRunning: host, dispatchFailed: failed, now: now + after)
        }
        try check(dispatched.locked && dispatched.gameRunning == nil, "dispatch blocks mutation without claiming play")
        try check(observed(dispatched, false, after: .seconds(29)) == dispatched, "wait through the pre-process grace window")
        try check(observed(dispatched, false, after: .seconds(30)) == .idle, "grace ends at the exact deadline")
        try check(observed(dispatched, nil, failed: true) == dispatched && observed(dispatched, false, failed: true) == .idle,
                  "a failed dispatch still requires trusted idle evidence")
        try check(observed(.unobserved, true) == .running && observed(dispatched, true) == .running,
                  "reopening and dispatch both restore the running lock")
        let exiting = observed(.running, false)
        try check(exiting.observationDelay(waitingForConnection: true) == .seconds(2) &&
                  exiting.observationDelay(waitingForConnection: false) == .seconds(2),
                  "exit confirmation has priority over waiting for a connection")
        try check([dispatched, .running].allSatisfy { $0.observationDelay(waitingForConnection: false) == .seconds(3) },
                  "dispatch and running observations keep their three-second cadence")
        try check([GameRuntime.idle, .unobserved].allSatisfy {
            $0.observationDelay(waitingForConnection: false) == .seconds(10) &&
            $0.observationDelay(waitingForConnection: true) == .seconds(3)
        }, "normal idle and disconnected observation cadences")
        try check(exiting == .exiting && exiting.locked && exiting.gameRunning == true, "first exit observation keeps the lock")
        try check(observed(exiting, nil) == .exiting && observed(exiting, true) == .running, "disconnect cannot prove exit")
        try check(observed(exiting, false) == .idle && observed(.running, false, host: false) == .idle,
                  "second exit observation or verified host shutdown resumes idle")
        try check(observed(.idle, nil) == .unobserved && observed(.idle, false) == .idle,
                  "a lost observation revokes idle without replaying exit")
        var session = LaunchSession(); session.begin(root: "fixture")
        let firstID = session.taskID
        try check(firstID != nil && session.diagnostic(appVersion: "fixture")["task_id"]?.text == firstID?.uuidString, "launch task has a diagnostic identifier")
        session.begin(root: "fixture")
        try check(session.taskID != firstID, "retry creates a fresh launch task identifier")
        let shanghai = TimeZone(identifier: "Asia/Shanghai")!
        try check(LogTimestamp.display("2026-11-14T08:22:57Z", timeZone: shanghai) == "2026-11-14 16:22:57", "UTC log timestamps render in the chosen local time zone")
        try check(LogTimestamp.display("2026-11-14T08:22:57.125Z", timeZone: shanghai) == "2026-11-14 16:22:57", "fractional UTC timestamps render locally")
        try check(LogTimestamp.display("not-a-timestamp", timeZone: shanghai) == "not-a-timestamp", "unknown timestamps are preserved")
        try check(LogTimestamp.displayTimestamps(in: "start=2026-11-14T08:22:57Z end=2026-11-14T08:23:57Z", timeZone: shanghai) == "start=2026-11-14 16:22:57 end=2026-11-14 16:23:57", "embedded UTC timestamps display locally")
        session.consume(["kind": .string("launch_request"), "command_succeeded": .bool(true)])
        try check(session.launchCommandSucceeded == true && !session.processDetected,
                  "successful launch command is distinct from process and gameplay")
        session.consume(["stage":.string("StartingSteam"), "status":.string("done"), "sequence":.number(5)])
        session.consume(["stage":.string("StartingFX"), "status":.string("done"), "sequence":.number(2)])
        try check(session.current == .startingSteam && session.evidence[.startingFX] == "done", "out-of-order progress preserves stage evidence without moving current stage backwards")
        session.complete(["game_process_detected":.bool(true)], at:"fixture")
        try check(session.processDetected && session.diagnostic(appVersion: "fixture")["main_menu"]?.text == "unverified", "process success never infers gameplay")
        session.begin(root:"new attempt")
        try check(!session.processDetected, "new attempt clears prior gameplay evidence")
        session.complete(["game_process_detected":.bool(true)], at:"fixture")
        session.fail(ErrorState("GAME_EXITED", details:["stage":.string("GameProcessDetected")]))
        session.consume(["stage":.string("GameProcessDetected"),"status":.string("done"),"sequence":.number(99)])
        try check(!session.processDetected && session.current == .failed, "late progress cannot revive a process after final exit")
        session.begin(root: "fixture")
        session.consume(["stage": .string("GameProcessDetected"), "status": .string("done"), "sequence": .number(3)])
        session.fail(ErrorState("TIMEOUT"))
        session.consume(["stage": .string("GameProcessDetected"), "status": .string("done"), "sequence": .number(4)])
        try check(!session.processDetected && session.current == .failed, "failure clears process evidence and ignores late progress")
        session.complete(["game_process_detected": .bool(true)], at: "fresh-observation")
        try check(session.processDetected && session.failure == nil, "fresh observation clears stale failure without inferring menu success")
        session.begin(root: "fixture")
        session.consume(["kind": .string("launch_context"), "fx_path": .string("fixture.app"), "fx_version": .string("1.9.4")])
        let initial = session.diagnostic(appVersion: "fixture-version")
        try check(initial["fx_path"]?.text == "fixture.app" && initial["started_at"]?.text != nil && initial["app_version"]?.text == "fixture-version", "diagnostics bind actual target and start/version metadata")
        session.complete(["game_process_detected": .bool(true)], at: "fixture")
        try check(session.diagnostic(appVersion: "fixture")["main_menu"]?.text == "unverified" && session.diagnostic(appVersion: "fixture")["game_window"]?.text == "unverified", "process detection never records window or menu success")
        session.begin(root: "fixture")
        session.fail(ErrorState("SUDO_AUTH_FAILED", details: ["stage": .string("CheckingCompatibility")]))
        let failure = session.diagnostic(appVersion: "fixture")
        try check(failure["error_code"]?.text == "SUDO_AUTH_FAILED" && !(failure["error_summary"]?.text ?? "").isEmpty && failure["main_menu"]?.text == "unverified", "sudo refusal has an actionable summary without menu success")
        try check(!GUIAction.connect.accepts(["fx_host_running":.bool(true)]) && !GUIAction.connect.accepts(["ssh_connected":.bool(false), "guest_ready":.bool(true)]), "host existence and negative SSH are never connected")
        try check(GUIAction.connect.accepts(["ssh_connected":.bool(true),"guest_ready":.bool(true)]) && !GUIAction.inspect.accepts(["ssh_connected":.bool(true),"guest_ready":.bool(true),"guest_os":.string("Linux"),"components":.array([])]), "connection needs identity and inspection needs typed component evidence")
        try check(GUIAction.fxState.accepts(["fx_host_running":.bool(false)]) && !GUIAction.startFX.accepts(["fx_host_running":.bool(false)]) && !GUIAction.steam.accepts(["ssh_connected":.bool(true),"steam_running":.bool(false)]), "successful status query can report stopped without start success")
        for (code, expected) in [("CANCELLED", GUIOperationStatus.cancelled),("TIMEOUT",.timedOut),("SSH_AUTH_FAILED",.failed)] {
            var record=GUIOperationRecord(method:"connect_fx",target:"fixture")
            record.finish(ErrorState(code))
            try check(record.status == expected && record.endedAt! >= record.startedAt, "terminal action status and actual timing: " + code)
        }
        session.begin(root: "fixture")
        session.consume(["stage": .string("StartingFX"), "status": .string("done"), "sequence": .number(1)])
        session.complete(["fx_host_running": .bool(true), "game_process_detected": .bool(false)], at: "fixture")
        try check(!session.processDetected && session.current == .waitingForGame, "opened FX without a game is never game launch success")
        var workflow = EnvironmentWorkflow(phase: .detecting, completedSteps: 2, launchesGame: true)
        try check(workflow.totalSteps == 6 && workflow.active && workflow.fraction < 1, "launch workflow reports completed steps")
        workflow.phase = .failed
        try check(!workflow.active && !workflow.showsProgress && workflow.fraction < 1, "failed workflow ends without displaying a stale percentage")
        workflow.phase = .cancelled
        try check(!workflow.active && !workflow.showsProgress, "cancelled workflow ends without displaying a stale percentage")
        workflow = EnvironmentWorkflow(phase: .completed, completedSteps: 5, launchesGame: false)
        try check(workflow.totalSteps == 5 && workflow.fraction == 1, "setup-only workflow completes without a game stage")
        try check(!workflow.canShowSetupCompletion(busy: false, deploymentCompleted: true, hasCurrentBinding: true, hasRequiredObservations: true, inspectionReady: false), "completed workflow alone cannot claim unverified setup is ready")
        try check(!workflow.canShowSetupCompletion(busy: true, deploymentCompleted: true, hasCurrentBinding: true, hasRequiredObservations: true, inspectionReady: true), "busy state cannot display setup completion")
        try check(!workflow.canShowSetupCompletion(busy: false, deploymentCompleted: false, hasCurrentBinding: true, hasRequiredObservations: true, inspectionReady: true), "unfinished deployment cannot display setup completion")
        try check(!workflow.canShowSetupCompletion(busy: false, deploymentCompleted: true, hasCurrentBinding: true, hasRequiredObservations: false, inspectionReady: true), "missing required observations cannot display setup completion")
        try check(!workflow.canShowSetupCompletion(busy: false, deploymentCompleted: true, hasCurrentBinding: false, hasRequiredObservations: true, inspectionReady: true), "changed FX or Guest boot cannot display stale setup completion")
        workflow.completedSteps = 4
        try check(!workflow.canShowSetupCompletion(busy: false, deploymentCompleted: true, hasCurrentBinding: true, hasRequiredObservations: true, inspectionReady: false), "incomplete step count cannot display setup completion")
        workflow.phase = .failed
        try check(!workflow.canShowSetupCompletion(busy: false, deploymentCompleted: true, hasCurrentBinding: true, hasRequiredObservations: true, inspectionReady: false), "failed workflow without a ready inspection cannot display completion")
        try check(workflow.canShowSetupCompletion(busy: false, deploymentCompleted: true, hasCurrentBinding: true, hasRequiredObservations: true, inspectionReady: true), "fresh ready inspection supports completed manual deployment")
        workflow = EnvironmentWorkflow(phase: .completed, completedSteps: 6, launchesGame: true)
        try check(!workflow.canShowSetupCompletion(busy: false, deploymentCompleted: true, hasCurrentBinding: true, hasRequiredObservations: true, inspectionReady: false), "game workflow alone cannot claim setup completion")
        let diagnosticID = UUID()
        var diagnostic = TaskDiagnosticRecord(id: diagnosticID, intent: "launch_game", launchedGame: true,
                                              startUptime: 1, startAt: "2026-12-06T00:00:00Z",
                                              metadata: ["fx_version": .string("1.10.1")])
        diagnostic.append(["task_id": .string(UUID().uuidString), "message": .string("unrelated previous task")])
        diagnostic.append(["task_id": .string(diagnosticID.uuidString), "status": .string("started"),
                           "message": .string("current task start")])
        let reason = "steam_login_not_observed"
        for index in 0..<300 {
            diagnostic.append(["task_id": .string(diagnosticID.uuidString), "level": .string(index == 10 ? "ERROR" : "INFO"),
                               "message": .string(index == 10 ? reason : "bounded progress")])
        }
        diagnostic.measurements = [
            ["operation": .string("start_fx"), "elapsed_ms": .number(300)],
            ["operation": .string("graphics_apply"), "elapsed_ms": .number(105_370),
             "ssh_master_reused": .number(2), "steamos_session_reused": .number(1)]
        ]
        diagnostic.observe(stage: "SSH", status: "authenticated")
        diagnostic.observe(stage: "StartingSteam", status: "running")
        diagnostic.finish(ErrorState("GAME_START_FAILED", method: "graphics_apply",
                                     details: ["reason": .string(reason)]),
                          fallbackStage: "deploying", at: "2026-12-06T00:02:00Z", uptime: 122)
        diagnostic.observe(stage: "GameProcessDetected", status: "done")
        let statuses = diagnostic.evidence(launchCommand: nil)
        try check(diagnostic.operation == "graphics_apply" && diagnostic.stage == "SteamLogin"
                  && diagnostic.failure?.details["reason"]?.text == reason && diagnostic.result == "Failed",
                  "failure preserves actual operation and Steam login reason rather than claiming game launch")
        try check(diagnostic.operationElapsedMS == 105_370 && diagnostic.taskElapsedMS == 121_000
                  && diagnostic.measurements.last?["ssh_master_reused"]?.integer == 2
                  && diagnostic.measurements.last?["steamos_session_reused"]?.integer == 1,
                  "measured operation time, task duration and reuse counts remain distinct")
        try check(statuses["SSH"] == .passed && statuses["Steam login"] == .unverified
                  && statuses["Game launch command"] == .notExecuted && statuses["Game process"] == .notExecuted,
                  "a pre-dispatch Steam login failure cannot infer a game launch or revive from late progress")
        try check(diagnostic.logs.first?["message"]?.text == "current task start"
                  && diagnostic.omittedLogLines > 0
                  && diagnostic.logs.contains(where: { $0["message"]?.text == reason })
                  && !diagnostic.logs.contains(where: { $0["message"]?.text == "unrelated previous task" }),
                  "task-bound log keeps the start and exact errors while dropping only verbose rows")
        for code in ["SSH_CONNECTION_TIMEOUT", "FX_SSH_DISABLED", "FX_SSH_PORT_MISMATCH"] {
            var fxOnly = TaskDiagnosticRecord(id: diagnosticID, intent: "launch_game", launchedGame: true,
                                              startUptime: 1, startAt: "fixture", metadata: [:])
            fxOnly.observe(stage: "StartingFX", status: "done")
            fxOnly.finish(ErrorState(code), fallbackStage: "WaitingForGuest", at: "fixture", uptime: 2)
            let fxEvidence = fxOnly.evidence(launchCommand: nil)
            try check(fxOnly.stage == "SSH" && fxEvidence["FX host"] == .passed && fxEvidence["SSH"] == .failed
                      && fxEvidence["SteamOS boot"] == .unverified && fxEvidence["sudo"] == .unverified
                      && fxEvidence["Game launch command"] == .notExecuted,
                      "running FX with a failed SSH prerequisite does not report a failed SteamOS boot: " + code)
        }
        try check(TaskDiagnosticRecord.failureStage(ErrorState("STEAMOS_START_FAILED")) == "SteamOSBoot" &&
                  TaskDiagnosticRecord.failureStage(ErrorState("STEAMOS_SESSION_UNVERIFIED")) == "SteamOSUserSession",
                  "explicit boot failure and inconclusive user-session probe have separate diagnostic boundaries")
        let layerSwitch: [String: JSONValue] = ["reason": .string("dxmt_restore_before_layer_switch")]
        let failedRollback = layerSwitch.merging(["recovery": .string("failed")]) { _, new in new }
        try check(ErrorState("GRAPHICS_RECOVERY_REQUIRED", details: layerSwitch).message("en") ==
                    NativeStrings.text("ui.fx.environment.changed", language: "en") &&
                  ErrorState("GRAPHICS_RECOVERY_REQUIRED", details: failedRollback).message("en") ==
                    NativeStrings.text("ui.graphics.session.unconfirmed", language: "en"),
                  "only the observed layer switch directs players to Check Environment, not an unverified rollback")
        let checkOnly = TaskDiagnosticRecord(id: UUID(), intent: "check_environment", launchedGame: false,
                                             startUptime: 0, startAt: "fixture", metadata: [:])
        try check(checkOnly.evidence(launchCommand: nil)["Game launch command"] == .notApplicable
                  && checkOnly.evidence(launchCommand: nil)["SSH"] == .unverified,
                  "check-only task groups out-of-scope game work and never invents SSH evidence")
        print("Launch and GUI state checks PASS")
    }
}

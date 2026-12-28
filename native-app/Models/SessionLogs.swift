import Foundation
import Observation

/// The two in-memory producers keep their original limits. A task's diagnostic
/// record and the Core event log have separate retention and export policies.
@MainActor @Observable
final class SessionLogs {
    private(set) var session: [AppSessionLog] = []
    private(set) var runtime: [[String: JSONValue]] = []

    func append(_ entry: AppSessionLog) {
        session.append(entry)
        if session.count > 200 { session.removeFirst() }
    }

    func appendRuntime(_ event: [String: JSONValue]) {
        runtime.append(event)
        if runtime.count > 500 { runtime.removeFirst() }
    }
}

extension TaskDiagnosticRecord {
    mutating func recordComponents(_ plan: DeploymentPlan?, evidence: [String: JSONValue]) {
        if let plan {
            metadata["profile"] = .string(plan.profileID)
            metadata["steamos_version"] = .string(plan.snapshot.osVersion)
            metadata["environment"] = .string(plan.detectionState.rawValue)
            if let tool = plan.snapshot.values["tool"] { metadata["proton_observed"] = .string(tool) }
            componentChecks = plan.operations.map { op in
                let status: TaskDiagnosticRecord.Evidence
                if op.advisory { status = .notApplicable }
                else if plan.setupObservationVerified(op) { status = .passed }
                else { status = .unverified }
                return ["component": .string(op.component), "status": .string(status.rawValue),
                        "reason": op.blocked.map(JSONValue.string) ?? .null,
                        "observed_version": .string(op.currentVersion), "target_version": .string(op.targetVersion)]
            }
            let allowedFacts: Set<String> = ["os_build", "kernel", "guest_cpus", "guest_mem_kib", "fex_release",
                                "fex_executable_sha256", "fex_tree", "proton_manifest", "runtime_build",
                                "runtime_version", "steam_runtime_build", "steam_runtime_version", "vulkan", "kosmickrisp", "network"]
            technicalEvidence.merge(plan.snapshot.facts.filter { allowedFacts.contains($0.key) }.mapValues(JSONValue.string)) { _, value in value }
        }
        let allowedEvidence: Set<String> = ["renderer", "dxmt_modules_loaded", "actual_graphics_argument", "d3d_feature_level",
                               "wmtr_drawables", "wmtr_sha256", "dxmt_d3d11_sha256", "dxmt_winemetal_sha256",
                               "taa", "audio_profile", "audio_restore", "game_process_detected", "steam_running",
                               "ssh_connected", "guest_ready", "steamos_session_ready", "steam_login_ready",
                               "game_launch_command_succeeded", "proton_reason", "proton_repair", "proton_expected",
                               "proton_actual", "configuration_action", "compat_tool_writes", "proton_deployments",
                               "proton_file_repairs", "wmtr_connection_observed", "render_device_lost", "wine_exception"]
        technicalEvidence.merge(evidence.filter { allowedEvidence.contains($0.key) }) { _, value in value }
        if let actual = evidence["tool"] ?? evidence["compatibility_tool"] { metadata["proton_observed"] = actual }
        if let version = evidence["runtime_version"] ?? evidence["proton_version"] { metadata["proton_version"] = version }
        if let applied = evidence["graphics_mode"], evidence["state"]?.text == "configured" || evidence["state"]?.text == "restored" {
            metadata["graphics_applied"] = applied
        }
        if let renderer = evidence["renderer"] { metadata["renderer_observed"] = renderer }
        for (key, label) in [("ssh_connected", "SSH"), ("steamos_session_ready", "SteamOS user session"),
                             ("steam_login_ready", "Steam login"), ("steam_running", "Steam process"),
                             ("fx_host_running", "FX host"), ("game_process_detected", "Game process")]
            where evidence[key]?.boolean == true {
            observations[label] = .passed
        }
    }

    /// Export only the captured task. Never borrow a result from another launch.
    static func report(_ report: Self?, launch: LaunchSession, language: String,
                       redactor: CredentialRedactor) -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        let missing = "Unverified"
        let product = language == "zh-CN" ? "绝地潜兵2 FX启动器" : language == "zh-TW" ? "絕地潛兵 2 FX 啟動器" : "HELLDIVERS 2 FX Launcher"
        func elapsed(_ milliseconds: Int?) -> String { milliseconds.map { "\($0) ms" } ?? missing }
        func configuration(_ key: String) -> String { report?.metadata[key]?.text ?? missing }
        let failure = report?.failure
        let reason = failure?.details["reason"]?.text ?? failure?.details["diagnostic_reason"]?.text ?? failure?.details["summary"]?.text
        let boundLaunch = report?.id == launch.taskID
        let launchCommand = boundLaunch ? launch.launchCommandSucceeded
            : report?.technicalEvidence["game_launch_command_succeeded"]?.boolean
        let checks = report?.evidence(launchCommand: launchCommand) ?? [:]
        let checkOrder = ["FX host", "SSH", "sudo", "SteamOS boot", "SteamOS user session", "Steam service", "Steam process", "Steam login",
                          "Environment", "Proton", "Graphics apply", "Game launch command", "Game process", "Ship bridge", "Multiplayer"]
        let items = checkOrder.compactMap { key -> String? in
            guard let status = checks[key], status != .notExecuted, status != .notApplicable else { return nil }
            return "- \(key): \(status.rawValue)"
        }
        let grouped = [TaskDiagnosticRecord.Evidence.notExecuted, .notApplicable].compactMap { status -> String? in
            let names = checkOrder.filter { checks[$0] == status }
            return names.isEmpty ? nil : "- \(status.rawValue): " + names.joined(separator: ", ")
        }
        let measurements = report?.measurements ?? []
        func count(_ counter: String) -> String {
            let values = measurements.compactMap { $0[counter]?.integer }
            return values.isEmpty ? missing : String(values.reduce(0, +))
        }
        typealias Row = (time: Date, index: Int, row: [String: JSONValue])
        var dated = [Row]()
        for (index, row) in (report?.logs ?? []).enumerated() {
            let time = LogTimestamp.date(row["at"]?.text ?? "") ?? .distantPast
            dated.append((time, index, row))
        }
        dated.sort { a, b in a.time == b.time ? a.index < b.index : a.time < b.time }
        let logs = dated.map(\.row)
        var timeline = [String]()
        for row in logs {
            let at = row["at"]?.text ?? "?"
            let level = row["level"]?.text ?? "INFO"
            let annotationParts: [String?] = [row["operation"]?.text, row["stage"]?.text, row["status"]?.text]
            let annotation = annotationParts.compactMap { $0 }.joined(separator: " / ")
            var line = at + " [" + level + "] "
            if !annotation.isEmpty { line += annotation + ": " }
            line += row["message"]?.text ?? ""
            if let elapsed = row["elapsed_ms"]?.integer { line += " (\(elapsed) ms)" }
            timeline.append(line)
        }
        let components = report?.componentChecks ?? []
        let componentText = components.map { row in
            "- \(row["component"]?.text ?? "?"): \(row["status"]?.text ?? missing)"
                + (row["reason"]?.text.map { " (\($0))" } ?? "")
        }
        let structured: [String: JSONValue] = [
            "task_id": report.map { .string($0.id.uuidString) } ?? .null,
            "intent": report.map { .string($0.intent) } ?? .null,
            "operation": report?.operation.map(JSONValue.string) ?? .null,
            "stage": report?.stage.map(JSONValue.string) ?? .null,
            "result": report.map { .string($0.result) } ?? .null,
            "error_code": failure.map { .string($0.code) } ?? .null,
            "error_details": .object(failure?.details ?? [:]),
            "operation_elapsed_ms": report?.operationElapsedMS.map { .number(Double($0)) } ?? .null,
            "task_elapsed_ms": report?.taskElapsedMS.map { .number(Double($0)) } ?? .null,
            "configuration": .object(report?.metadata ?? [:]),
            "status_evidence": .object(checks.mapValues { .string($0.rawValue) }),
            "technical_evidence": .object(report?.technicalEvidence ?? [:]),
            "component_checks": .array(components.map(JSONValue.object)),
            "work_measurements": .array(measurements.map(JSONValue.object)),
            "reused_checks": .array((report?.reusedChecks ?? []).map(JSONValue.string)),
            "task_log": .array(logs.map(JSONValue.object)),
            "omitted_noncritical_log_lines": .number(Double(report?.omittedLogLines ?? 0))
        ]
        let text = """
        \(product)
        Task: \(report?.id.uuidString ?? missing)
        Result: \(report?.result ?? "Not Executed")
        Requested action: \(report?.intent ?? missing)
        Operation: \(report?.operation ?? missing)
        Stage: \(report?.stage ?? missing)
        Error code: \(failure?.code ?? (report?.result == "Passed" ? "none" : missing))
        Exact reason: \(reason ?? missing)
        Operation elapsed: \(elapsed(report?.operationElapsedMS))
        Task elapsed: \(elapsed(report?.taskElapsedMS))
        Started: \(report?.startAt ?? missing)
        Finished: \(report?.endAt ?? missing)

        Device and distributions
        App: \(LauncherDistribution.version ?? missing) (\(info["CFBundleVersion"] as? String ?? missing), \(LauncherDistribution.isBeta ? "Beta" : "Stable"))
        Mac: \(SystemProbe.sysctlString("hw.model") ?? missing) · \(SystemProbe.chipName() ?? missing)
        Mac memory (bytes): \(SystemProbe.memoryBytes().map(String.init) ?? missing)
        macOS: \(SystemProbe.systemInfo()["os_version"]?.text ?? missing) (\(SystemProbe.sysctlString("kern.osversion") ?? missing))
        FX version / build: \(configuration("fx_version")) / \(configuration("fx_build"))
        SteamOS: \(configuration("steamos_version"))

        Current task configuration
        FX instance: \(configuration("fx_instance")) (\(configuration("fx_instance_id")))
        Image ID (redacted): \(configuration("image_id_redacted"))
        Profile: \(configuration("profile"))
        Proton requested / observed / version: \(configuration("proton_requested")) / \(configuration("proton_observed")) / \(configuration("proton_version"))
        Graphics requested / applied / observed: \(configuration("graphics_requested")) / \(configuration("graphics_applied")) / \(configuration("renderer_observed"))
        Environment / prior receipt: \(configuration("environment")) / \(configuration("environment_history"))

        Evidence
        \((items + grouped).isEmpty ? "- No task observations" : (items + grouped).joined(separator: "\n"))
        SSH master reuses: \(count("ssh_master_reused"))
        SteamOS session reuses: \(count("steamos_session_reused"))
        Reused checks: \((report?.reusedChecks ?? []).joined(separator: ", "))

        Component checks
        \(componentText.isEmpty ? "- No component observations" : componentText.joined(separator: "\n"))

        Task log (UTC; only this task; \(report?.omittedLogLines ?? 0) noncritical entries omitted)
        \(timeline.isEmpty ? "- No matching log entries" : timeline.joined(separator: "\n"))

        Technical details (JSON)
        \(CoreJSON.pretty(.object(structured)))
        """
        return CoreRedaction.scrubReport(redactor.text(text.replacingOccurrences(of: NSHomeDirectory(), with: "~")))
    }
}

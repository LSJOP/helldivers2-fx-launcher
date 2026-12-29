import Foundation

/// Single native entry point replacing the Python bridge. Same request/reply contract so the
/// existing supervised UI keeps its bindings while no interpreter or script directory is used.
actor NativeCoreService {
    static let protocolVersion = 1
    private static let officialAccounts: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.countLimit = 32
        return cache
    }()

    private var inFlight = false
    private var backgroundInFlight = false
    private var sharedRequest: (method: String, params: [String: JSONValue], work: Task<CoreReply, Error>)?
    private static let shareableMethods: Set<String> = [
        "credential_target", "fx_credential_secret", "test_ssh", "test_guest_sudo", "first_run_detect",
        "list_fx_versions", "inspect_launch_target"
    ]
    private var logRing: [[String: JSONValue]] = []

    struct Operation { let method: String; let scope: String; let confirmation: Bool; let external: Bool }

    static let operations: [Operation] = [
        Operation(method: "fxfg_control", scope: "fx", confirmation: false, external: false),
        Operation(method: "compatible_apply", scope: "performance", confirmation: true, external: true),
        Operation(method: "graphics_apply", scope: "performance", confirmation: true, external: true),
        Operation(method: "first_run_fex_audit", scope: "setup", confirmation: true, external: true),
        Operation(method: "first_run_fex_build", scope: "setup", confirmation: true, external: true),
        Operation(method: "first_run_fex_install", scope: "setup", confirmation: true, external: true),
        Operation(method: "first_run_fex_repair", scope: "setup", confirmation: true, external: true),
        Operation(method: "first_run_fex_recover", scope: "setup", confirmation: true, external: true),
        Operation(method: "first_run_detect", scope: "setup", confirmation: true, external: true),
        Operation(method: "first_run_deploy", scope: "setup", confirmation: true, external: true),
        Operation(method: "first_run_recover", scope: "setup", confirmation: true, external: true),
        Operation(method: "first_run_receipts", scope: "setup", confirmation: false, external: false),
        Operation(method: "read_configuration", scope: "settings", confirmation: false, external: false),
        Operation(method: "save_configuration", scope: "settings", confirmation: true, external: false),
        Operation(method: "backup_configuration", scope: "settings", confirmation: false, external: false),
        Operation(method: "list_configuration_backups", scope: "settings", confirmation: false, external: false),
        Operation(method: "restore_configuration", scope: "settings", confirmation: true, external: false),
        Operation(method: "inspect_legacy_runtime", scope: "fx", confirmation: false, external: false),
        Operation(method: "read_steamos_ipv6", scope: "environment", confirmation: false, external: false),
        Operation(method: "preview_steamos_ipv6", scope: "environment", confirmation: false, external: false),
        Operation(method: "apply_steamos_ipv6", scope: "environment", confirmation: true, external: true),
        Operation(method: "run_network_diagnostics", scope: "environment", confirmation: false, external: false),
        Operation(method: "inspect_network", scope: "environment", confirmation: false, external: false),
        Operation(method: "test_network", scope: "environment", confirmation: false, external: false),
        Operation(method: "test_ssh", scope: "environment", confirmation: true, external: true),
        Operation(method: "test_guest_sudo", scope: "settings", confirmation: true, external: true),
        Operation(method: "connect_fx", scope: "environment", confirmation: true, external: true),
        Operation(method: "inspect_guest_environment", scope: "environment", confirmation: true, external: true),
        Operation(method: "check_fx_state", scope: "fx", confirmation: false, external: false),
        Operation(method: "start_fx", scope: "fx", confirmation: true, external: true),
        Operation(method: "stop_fx", scope: "fx", confirmation: true, external: true),
        Operation(method: "restart_fx", scope: "fx", confirmation: true, external: true),
        Operation(method: "start_steam", scope: "fx", confirmation: true, external: true),
        Operation(method: "inspect_guest", scope: "environment", confirmation: true, external: true),
        Operation(method: "launch_game", scope: "dashboard", confirmation: true, external: true),
        Operation(method: "preflight_launch", scope: "dashboard", confirmation: false, external: false),
        Operation(method: "observe_launch", scope: "dashboard", confirmation: true, external: true),
        Operation(method: "apply_performance", scope: "settings", confirmation: true, external: true),
        Operation(method: "read_performance", scope: "performance", confirmation: false, external: false),
        Operation(method: "performance_read", scope: "performance", confirmation: false, external: false),
        Operation(method: "performance_preview", scope: "performance", confirmation: false, external: false),
        Operation(method: "performance_apply", scope: "performance", confirmation: true, external: true),
        Operation(method: "performance_restore_preview", scope: "performance", confirmation: false, external: false),
        Operation(method: "performance_restore", scope: "performance", confirmation: true, external: true),
        Operation(method: "apply_network_profile", scope: "environment", confirmation: true, external: true),
        Operation(method: "restore_network_profile", scope: "environment", confirmation: true, external: true),
        Operation(method: "toggle_network_check", scope: "environment", confirmation: true, external: false),
        Operation(method: "save_network_snapshot", scope: "environment", confirmation: true, external: true),
        Operation(method: "record_match", scope: "environment", confirmation: true, external: false),
        Operation(method: "read_network_history", scope: "environment", confirmation: false, external: false),
        Operation(method: "export_network_report", scope: "logs", confirmation: true, external: false),
        Operation(method: "export_environment_report", scope: "logs", confirmation: true, external: false),
        Operation(method: "get_legacy_catalog", scope: "settings", confirmation: false, external: false),
    ]

    static let readMethods: Set<String> = ["handshake", "get_launcher_version", "get_system_info",
                                           "get_environment_status", "get_dependencies", "list_fx_versions",
                                           "get_logs", "inspect_launch_target", "credential_target", "fx_credential_secret", "graphics_status",
                                           "observe_host_fx_only", "fxfg_status", "fxfg_host"]

    private static let allowedParams: Set<String> = [
        "fx_path", "confirmed", "runtime_root", "password", "passphrase", "sudo_password",
        "credential_guest_boot", "credential_host_identity", "credential_revision", "await_launch_ssh",
        "expected_fx_file", "expected_disk_file", "expected_disk_path", "expected_disk_stamp", "strict_action_disk",
        "selected_only", "observe_only", "observe_game", "observe_compatibility", "observe_compatible_renderer",
        "observe_dxmt", "observe_game_boot", "observe_dashboard_renderer", "track_dashboard_renderer", "observe_ipv6",
        "expected_ipv6_status", "fresh_ssh", "approved_changes", "configuration", "expected_revision",
        "channel", "match_result", "note", "values", "preview_token", "backup_path",
        "compatible_action", "graphics_mode", "configured_image", "configured_tool", "configured_mutation_generation", "resume_armed_graphics", "requested_launch_tools", "requested_launch_graphics", "graphics_launch", "graphics_restore_tool", "selected_paths", "fxfg_enabled", "fxfg_worker", "ipv6_enabled", "network_plan", "deployment_plan", "approved_steps", "receipt_id", "restart_vm_approved"]

    func request(_ method: String, timeout: TimeInterval = 5,
                 params: [String: JSONValue] = [:], background: Bool = false,
                 onEvent: (@Sendable ([String: JSONValue]) -> Void)? = nil) async throws -> CoreReply {
        if let sharedRequest, sharedRequest.method == method, sharedRequest.params == params {
            let reply = try await sharedRequest.work.value
            if Task.isCancelled { throw ErrorState("CANCELLED", method: method) }
            onEvent?(["kind": .string("work_measurements"), "method": .string(method),
                      "measurements": .object(["requests_coalesced": .number(1)])])
            return reply
        }
        // A foreground action can wait for a short, read-only connection probe.
        while inFlight && backgroundInFlight && !background {
            try await Task.sleep(for: .milliseconds(80))
        }
        guard !inFlight else { throw ErrorState("BUSY", method: method) }
        guard !Task.isCancelled else { throw ErrorState("CANCELLED", method: method) }
        inFlight = true
        backgroundInFlight = background
        defer { inFlight = false; backgroundInFlight = false; sharedRequest = nil }
        let context = CoreContext(timeout: timeout)
        let work = Task.detached(priority: background ? .utility : .userInitiated) {
            try Self.perform(method, params: params, context: context, onEvent: onEvent)
        }
        if Self.shareableMethods.contains(method) { sharedRequest = (method, params, work) }
        return try await withTaskCancellationHandler {
            let reply = try await work.value
            self.appendReplyLog(method, reply: reply)
            return reply
        } onCancel: {
            context.cancel()
        }
    }

    /// OFF only affects the currently bound Host worker. It cannot wait
    /// behind Guest launch or renderer discovery. Register synchronously so
    /// AppKit also waits for the write when the user quits immediately.
    nonisolated static func stopMetalFX(_ captured: [String: JSONValue]) -> Task<CoreReply, Error> {
        CoreWorkerStatus.enter()
        return Task.detached(priority: .userInitiated) {
            defer { CoreWorkerStatus.leave() }
            var params = captured
            params["fxfg_enabled"] = .bool(false)
            return try perform("fxfg_control", params: params, context: CoreContext(timeout: 8), onEvent: nil)
        }
    }

    /// Read-only, authenticated existing Guest connection. This advisory probe
    /// does not reserve the foreground operation slot.
    nonisolated func observeDashboardGuest(_ params: [String: JSONValue]) async throws -> CoreReply {
        let context = CoreContext(timeout: 28)
        let probe = Task.detached(priority: .utility) {
            try Self.perform("observe_dashboard_guest", params: params, context: context, onEvent: nil)
        }
        return try await withTaskCancellationHandler { try await probe.value } onCancel: { context.cancel() }
    }

    private func appendReplyLog(_ method: String, reply: CoreReply) {
        logRing.append(["at": .string(reply.observedAt), "source": .string("native_core"),
                        "level": .string(SessionLogSeverity.debug.rawValue), "message": .string(method + ": OK")])
        if logRing.count > 200 { logRing.removeFirst(logRing.count - 200) }
    }

    // MARK: - Dispatch

    nonisolated static func perform(_ method: String, params: [String: JSONValue], context: CoreContext,
                                    onEvent: (@Sendable ([String: JSONValue]) -> Void)?) throws -> CoreReply {
        let requestID = UUID().uuidString
        let secrets = ["password", "passphrase", "sudo_password"].compactMap { params[$0]?.text }
        var eventSequence = 0
        func emit(_ level: String, _ message: String, _ extra: [String: JSONValue] = [:]) {
            eventSequence += 1
            var row: [String: JSONValue] = ["at": .string(CoreClock.stamp(precise: true)), "source": .string("native_core"),
                                            "level": .string(SessionLogSeverity(explicit: level).rawValue), "message": .string(CoreRedaction.scrub(message, secrets: secrets))]
            for (key, value) in extra { row[key] = value }
            row["sequence"] = .number(Double(eventSequence))
            row["request_id"] = .string(requestID)
            onEvent?(row)
        }
        defer {
            let measurements = context.measurements
            if measurements.count > 1 {
                emit("DEBUG", "Measured operation", ["kind": .string("work_measurements"), "method": .string(method),
                      "measurements": .object(measurements)])
            }
        }
        do {
            try context.check()
            guard Set(params.keys).isSubset(of: allowedParams) else { throw CoreError("INVALID_ARGUMENT") }
            context.actionExpectedFXFile = params["expected_fx_file"]?.text
            context.actionExpectedDiskFile = params["expected_disk_file"]?.text
            context.actionExpectedDiskPath = params["expected_disk_path"]?.text
            context.actionExpectedDiskStamp = params["expected_disk_stamp"]?.text
            if let revision = params["credential_revision"]?.text {
                let (_, current) = try ConfigurationService.read()
                guard current == revision else { throw CoreError("CREDENTIAL_SCOPE_CHANGED") }
            }
            if let operation = operations.first(where: { $0.method == method }), operation.confirmation,
               params["confirmed"]?.boolean != true {
                throw CoreError("CONFIRMATION_REQUIRED")
            }
            if method != "fx_credential_secret", let expected = params["credential_host_identity"]?.text {
                let binding = try credentialTarget(params, context: context, includeGuest: false)
                guard binding["identity"]?.text == expected else {
                    throw CoreError("CREDENTIAL_SCOPE_CHANGED", ["reason": .string("credential_host_binding_changed_before_dispatch")])
                }
                context.verifiedSSHImage = binding["ssh_image_identity"]?.text
                context.verifiedSSHDiskFile = binding["disk_file_identity"]?.text
                context.verifiedSSHSettings = binding["effective_ssh"]?.object
            }
            let result = try dispatch(method, params: params, context: context, emit: emit)
            return CoreReply(result: result, observedAt: CoreClock.stamp(precise: true), requestID: requestID)
        } catch let error as CoreError {
            if ["SSH_AUTH_FAILED", "SUDO_AUTH_FAILED"].contains(error.code) {
                emit("ERROR", error.code, ["kind": .string("authentication_failed"), "method": .string(method)])
            }
            throw ErrorState(error.code, method: method,
                             details: CoreRedaction.operationFailureDetails(error.details))
        } catch {
            emit("ERROR", method + " failed")
            throw ErrorState("CORE_UNAVAILABLE", method: method)
        }
    }

    nonisolated static func dispatch(_ method: String, params: [String: JSONValue], context: CoreContext,
                                     emit: @escaping (String, String, [String: JSONValue]) -> Void) throws -> [String: JSONValue] {
        switch method {
        case "first_run_detect", "first_run_deploy", "first_run_recover", "first_run_receipts", "first_run_fex_audit", "first_run_fex_build", "first_run_fex_install", "first_run_fex_recover":
            guard method == "first_run_receipts" || params["confirmed"]?.boolean == true else { throw CoreError("CONFIRMATION_REQUIRED") }
            return try deployment(method, params: params, context: context, emit: emit)
        case "first_run_fex_repair":
            guard params["confirmed"]?.boolean == true else { throw CoreError("CONFIRMATION_REQUIRED") }
            guard let boot = params["credential_guest_boot"]?.text, UUID(uuidString: boot) != nil else {
                throw CoreError("CREDENTIAL_SCOPE_CHANGED")
            }
            return try deployment(method, params: params, context: context, emit: emit)
        case "credential_target":
            return try params["await_launch_ssh"]?.boolean == true
                ? launchCredentialTarget(params, context: context)
                : credentialTarget(params, context: context, includeGuest: params["observe_only"]?.boolean != true)
        case "fxfg_host":
            let request = try launchRequest(params, context: context, emit: emit, confirmed: false)
            let fx = try LaunchService.selectedFX(request)
            guard FXDiscoveryService.launchAllowed(FXDiscoveryService.integrity(app: fx)),
                  params["graphics_mode"]?.text == "dx11", let tool = params["configured_tool"]?.text else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
            let host = try FXFGRuntime.host(fx: fx, tool: tool, supportsMetalFX: FXFGRuntime.deviceSupported)
            var result = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder().encode(host))
            if tool == GuestService.protonFX, host.metalFXSupported, let store = try FXFGRuntime.productionStore(),
               try store.selected(host: host) != nil {
                result["bundled_ready"] = .bool(true)
            }
            return result
        case "fxfg_status", "fxfg_control":
            let request = try launchRequest(params, context: context, emit: emit, confirmed: false)
            let fx = try LaunchService.selectedFX(request)
            guard FXDiscoveryService.launchAllowed(FXDiscoveryService.integrity(app: fx)) else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
            let rows = try LaunchService.processTable(context: context)
            let disk = try GraphicsModeService.observedDisk(fx, rows: rows, context: context)
            try LaunchService.enforceFXActionDisk(disk, expectedFile: context.actionExpectedDiskFile, expectedPath: params["expected_disk_path"]?.text, expectedStamp: params["expected_disk_stamp"]?.text)
            let identity = try GraphicsModeService.id(ofDisk: disk)
            return try FXFGRuntime.observe(fx: fx, diskIdentity: identity,
                       enabled: method == "fxfg_control" ? params["fxfg_enabled"]?.boolean : nil,
                       expectedWorker: params["fxfg_worker"]?.text, context: context)
        case "fx_credential_secret": return try officialCredential(params, context: context)
        case "handshake":
            return ["protocol_min": .number(1), "protocol_max": .number(1),
                    "capabilities": .array((Array(readMethods).sorted() + operations.map(\.method)).map { .string($0) }),
                    "read_only": .bool(false), "permission_model": .string("explicit_actions"),
                    "read_only_default": .bool(true), "runtime": .string("swift_native_core"),
                    "python_required": .bool(false)]
        case "get_launcher_version":
            return SystemProbe.launcherVersion()
        case "get_system_info":
            return SystemProbe.systemInfo()
        case "get_environment_status":
            return SystemProbe.environmentStatus()
        case "get_dependencies":
            return DependencyProbe.summary(selectedFX: selectedFXURL(params))
        case "list_fx_versions":
            return FXDiscoveryService.scan()
        case "get_logs":
            return ["entries": .array([]), "source": .string("native_core_session"),
                    "game_logs": .string("NOT_CAPTURED"), "next_cursor": .null]
        case "inspect_launch_target":
            guard let fxPath = params["fx_path"]?.text else { return FXDiscoveryService.launchTarget(fxPath: nil) }
            return FXDiscoveryService.launchTarget(fxPath: fxPath)
        case "read_configuration":
            return try ConfigurationService.resultRead()
        case "save_configuration":
            guard let revision = params["expected_revision"]?.text, let configuration = params["configuration"] else {
                throw CoreError("INVALID_ARGUMENT")
            }
            return try ConfigurationService.save(patch: configuration, expectedRevision: revision)
        case "backup_configuration":
            return try ConfigurationService.snapshot(reason: params["note"]?.text ?? "manual")
        case "list_configuration_backups":
            return ConfigurationService.backups()
        case "restore_configuration":
            guard let path = params["backup_path"]?.text else { throw CoreError("INVALID_ARGUMENT") }
            return try ConfigurationService.restore(path: path, confirmed: params["confirmed"]?.boolean == true)
        case "read_performance":
            return readPerformance()
        case "performance_read":
            let (store, rules, fx) = try performanceContext(params)
            var result = try PerformanceConfigurationService.snapshot(store: store, rules: rules)
            result["hardware"] = .object(SystemProbe.hardware())
            result["fx_path"] = .string(fx.path)
            return result
        case "performance_preview", "performance_restore_preview":
            let (store, rules, _) = try performanceContext(params)
            guard let revision = params["expected_revision"]?.text else { throw CoreError("INVALID_ARGUMENT") }
            return try PerformanceConfigurationService.preview(values: params["values"]?.object,
                                                               revision: revision,
                                                               restore: method == "performance_restore_preview",
                                                               store: store, rules: rules)
        case "performance_apply", "performance_restore":
            let (store, rules, _) = try performanceContext(params)
            guard let revision = params["expected_revision"]?.text, let token = params["preview_token"]?.text else {
                throw CoreError("INVALID_ARGUMENT")
            }
            return try PerformanceConfigurationService.commit(values: params["values"]?.object, revision: revision,
                                                              token: token,
                                                              restore: method == "performance_restore",
                                                              store: store, rules: rules) { status in
                emit("INFO", "Performance configuration", ["performance_status": .string(status)])
            }
        case "apply_performance":
            // Legacy broad profile apply stays unavailable: no validated portable ranges.
            throw CoreError("PROFILE_NOT_APPLICABLE", ["reason": .string("no_validated_ranges_or_scoped_backend")])
        case "read_steamos_ipv6", "preview_steamos_ipv6", "apply_steamos_ipv6", "set_steamos_ipv6":
            let bound = try SteamOSNetworkService.bind(params, context: context, allowDXMT: true, emit: emit)
            if let expected = params["credential_guest_boot"]?.text, expected != bound.session.boot { throw CoreError("CREDENTIAL_SCOPE_CHANGED") }
            if method == "read_steamos_ipv6" {
                var result = SteamOSNetworkService.result(try bound.read(context), bound: bound)
                let names = (try? FileManager.default.contentsOfDirectory(atPath: SteamOSNetworkService.receipts.path)) ?? []
                result["backups"] = .array(names.filter { $0.hasPrefix("ipv6-") && $0.hasSuffix(".json") }.sorted().suffix(30).compactMap { name in
                    let path = SteamOSNetworkService.receipts.appendingPathComponent(name).path
                    guard let receipt = try? SteamOSNetworkService.load(path), receipt["guest_boot"]?.text == bound.session.boot,
                          receipt["fx_identity"]?.text == bound.receiptIdentity else { return nil }
                    return .object(["name": .string(name), "path": .string(path)])
                })
                return result
            }
            if method == "preview_steamos_ipv6" {
                return try SteamOSNetworkService.preview(bound, enabled: params["ipv6_enabled"]?.boolean, backup: params["backup_path"]?.text)
            }
            if method == "set_steamos_ipv6" {
                guard params["credential_guest_boot"]?.text == bound.session.boot,
                      let expectedStatus = params["expected_ipv6_status"]?.text,
                      let enabled = params["ipv6_enabled"]?.boolean else { throw CoreError("INVALID_ARGUMENT") }
                let plan = try SteamOSNetworkService.preview(bound, enabled: enabled)
                let current = GuestIPv6Snapshot(boot: bound.session.boot,
                                                values: plan["before"]?.object.compactMapValues(\.text) ?? [:])
                guard current.status == expectedStatus else { throw CoreError("CONFIG_CHANGED") }
                return try SteamOSNetworkService.apply(bound, plan: plan, password: params["sudo_password"]?.text,
                                                       confirmed: params["confirmed"]?.boolean == true)
            }
            guard let plan = params["network_plan"]?.object else { throw CoreError("INVALID_ARGUMENT") }
            // Recompute the permitted plan; arbitrary desired values are never accepted.
            let desiredEnabled = plan["after"]?.object["all"]?.text == "0"
            let expectedPlan = try SteamOSNetworkService.preview(bound, enabled: desiredEnabled, backup: plan["backup_path"]?.text)
            for key in ["operation", "guest_boot", "fx_identity", "before", "after", "backup_path"] {
                guard plan[key] == expectedPlan[key] else { throw CoreError("CONFIG_CHANGED") }
            }
            return try SteamOSNetworkService.apply(bound, plan: plan, password: params["sudo_password"]?.text, confirmed: params["confirmed"]?.boolean == true)
        case "observe_dashboard_guest":
            let bound = try SteamOSNetworkService.bind(params, context: context, allowDXMT: true, emit: emit)
            if let expected = params["credential_guest_boot"]?.text, expected != bound.session.boot {
                throw CoreError("CREDENTIAL_SCOPE_CHANGED")
            }
            var result: [String: JSONValue] = ["vm": .bool(true), "boot": .string(bound.session.boot)]
            if params["observe_ipv6"]?.boolean == true, let snapshot = try? bound.read(context) {
                result["ipv6"] = .object(SteamOSNetworkService.result(snapshot, bound: bound))
            }
            return result
        case "verify_guest_game_network":
            let bound = try SteamOSNetworkService.bind(params, context: context, allowDXMT: true, emit: emit)
            return try NetworkDiagnosticsService.verifyGamePath(bound, context: context)
        case "run_network_diagnostics":
            var binding: SteamOSNetworkService.Bound?; var failure: String?
            do { binding = try SteamOSNetworkService.bind(params, context: context, emit: emit) }
            catch { failure = (error as? CoreError)?.code ?? "SSH_DISCONNECTED" }
            try context.check()
            return try NetworkDiagnosticsService.run(bound: binding, bindingFailure: failure, context: context, emit: emit)
        case "inspect_network":
            return ["host": .object(try NetworkProfileService.inspect()),
                    "conditions": .object(NetworkProfileService.successConditions()),
                    "guest": .string("unverified"), "multiplayer": .string("unverified")]
        case "test_network":
            let proxy = LaunchService.checkProxyPort()
            let host = try NetworkProfileService.inspect()
            return ["proxy_port": .bool(proxy), "wifi": host["wifi"] ?? .array([]),
                    "routes": .object(NetworkProfileService.successConditions()),
                    "scope": .string("host_local_only"), "guest": .string("unverified"),
                    "eac": .string("unverified"), "multiplayer": .string("unverified")]
        case "apply_network_profile":
            return try NetworkProfileService.apply(confirmed: params["confirmed"]?.boolean == true)
        case "restore_network_profile":
            return try NetworkProfileService.restore(confirmed: params["confirmed"]?.boolean == true)
        case "toggle_network_check":
            return try NetworkProfileService.toggleCheck()
        case "test_ssh":
            return try testSSH(params, context: context, emit: emit)
        case "test_guest_sudo":
            return try testSudo(params, context: context, emit: emit)
        case "graphics_status":
            let fx = selectedFXURL(params)
            let disk = try fx.flatMap { try graphicsDisk($0, context: context) }
            return try GraphicsModeService.report(fx: fx, disk: disk)
        case "compatible_apply":
            guard let action = params["compatible_action"]?.text else { throw CoreError("INVALID_ARGUMENT") }
            let request = try launchRequest(params, context: context, emit: emit, confirmed: true)
            let fx = try LaunchService.selectedFX(request)
            if let expected = params["credential_host_identity"]?.text {
                guard try credentialTarget(params, context: context, includeGuest: false)["identity"]?.text == expected else {
                    throw CoreError("CREDENTIAL_SCOPE_CHANGED", ["reason": .string("credential_host_binding_changed_before_dispatch")])
                }
            }
            var result = try GraphicsModeService.run(mode: .dx11, launch: params["graphics_launch"]?.boolean == true,
                                                     request: request, fx: fx, compatibleAction: action,
                                                     compatibleBoot: params["credential_guest_boot"]?.text,
                                                     requestedLaunchTools: params["requested_launch_tools"]?.array.compactMap(\.text),
                                                     beforeDispatch: { result in
                                                         bindGraphicsReboot(&result, params: params, context: context)
                                                     })
            bindGraphicsReboot(&result, params: params, context: context)
            return result
        case "graphics_apply":
            guard let raw = params["graphics_mode"]?.text, let mode = GraphicsMode(rawValue: raw) else { throw CoreError("INVALID_ARGUMENT") }
            let request = try launchRequest(params, context: context, emit: emit, confirmed: true)
            let fx = try LaunchService.selectedFX(request)
            let launch = params["graphics_launch"]?.boolean == true
            var result = try GraphicsModeService.run(mode: mode, launch: launch, request: request, fx: fx,
                                                     restoreTool: params["graphics_restore_tool"]?.boolean == true,
                                                     compatibleBoot: params["credential_guest_boot"]?.text,
                                                     requestedLaunchTools: params["requested_launch_tools"]?.array.compactMap(\.text),
                                                     beforeDispatch: { result in
                                                         bindGraphicsReboot(&result, params: params, context: context)
                                                     })
            bindGraphicsReboot(&result, params: params, context: context)
            return result
        case "observe_host_fx_only":
            guard let path = params["fx_path"]?.text else { throw CoreError("FX_UNAVAILABLE") }
            let rows = try LaunchService.processTable(context: context)
            if !FXDiscoveryService.isShallowApp(path, in: FXDiscoveryService.applicationsDirectories()) {
                // An unverified remembered path may only report a positive
                // activity hint. An absent match is not proof of guest idle.
                return ["fx_host_running": LaunchService.rememberedBundleHasProcess(path, rows: rows) ? .bool(true) : .null,
                        "scope": .string("process_table_hint_only")]
            }
            guard let identity = FXDiscoveryService.identity(of: path), identity.valid else {
                throw CoreError("FX_UNAVAILABLE")
            }
            let fx = URL(fileURLWithPath: identity.path)
            let executable = LaunchService.normalizedExecutable(fx)
            let matches = rows.values.contains { $0.command == executable }
            return ["fx_host_running": .bool(matches), "scope": .string("host_metadata_only")]
        case "check_fx_state":
            let request = try launchRequest(params, context: context, emit: emit, confirmed: false)
            let fx = try LaunchService.selectedFX(request)
            return try LaunchService.fxState(request: request, fx: fx)
        case "start_fx":
            let request = try launchRequest(params, context: context, emit: emit, confirmed: true)
            let fx = try LaunchService.selectedFX(request)
            let mode = params["graphics_mode"]?.text.flatMap(GraphicsMode.init(rawValue:))
            let started = try LaunchService.startFX(request: request, fx: fx, graphicsMode: mode,
                configuredTool: params["configured_tool"]?.text, configuredImage: params["configured_image"]?.text,
                resumeArmedGraphics: params["resume_armed_graphics"]?.boolean == true)
            var current = try LaunchService.fxState(request: request, fx: fx)
            current["already_running"] = .bool(!started)
            return current
        case "stop_fx", "restart_fx":
            return try FXLifecycleService.run(params, restart: method == "restart_fx", context: context, emit: emit)
        case "connect_fx", "inspect_guest_environment", "inspect_guest", "start_steam",
             "save_network_snapshot", "observe_launch", "launch_game":
            return try runGUI(method, params: params, context: context, emit: emit)
        case "preflight_launch":
            let request = try launchRequest(params, context: context, emit: emit, confirmed: false)
            return try LaunchService.preflight(request)
        case "inspect_legacy_runtime":
            let request = try launchRequest(params, context: context, emit: emit, confirmed: false)
            let fx = try LaunchService.selectedFX(request)
            let integrity = FXDiscoveryService.integrity(app: fx)
            let items = DependencyProbe.items(selectedFX: fx, integrity: integrity)
            return ["items": .array(items.map { .object($0) }),
                    "resources": .object(LaunchResources.report()),
                    "runtime_path": .string(fx.path),
                    "gvproxy_path": .string(LaunchResources.gvproxyBinary?.path ?? ""),
                    "fx_version": .string(LaunchService.fxVersion(fx)),
                    "integrity": .object(integrity),
                    "guest": .string("unverified"), "eac": .string("unverified"),
                    "multiplayer": .string("unverified")]
        case "read_network_history":
            let rows = DiagnosticsStore.historyRows()
            return ["records": .array(rows.map { .object($0) }), "summary": .object(DiagnosticsStore.summary(rows))]
        case "record_match":
            guard let result = params["match_result"]?.text else { throw CoreError("INVALID_ARGUMENT") }
            return ["record": .object(try DiagnosticsStore.recordMatch(result, note: params["note"]?.text ?? "")),
                    "source": .string("user_reported")]
        case "export_network_report":
            let rows = DiagnosticsStore.historyRows()
            return try DiagnosticsStore.exportNetwork(rows, windows: NetworkProfileService.successConditions())
        case "export_environment_report":
            return try DiagnosticsStore.exportEnvironment()
        case "get_legacy_catalog":
            return catalog()
        case "check_updates":
            throw CoreError("NOT_IMPLEMENTED", ["reason": .string("sparkle_owns_launcher_updates")])
        default:
            throw CoreError("NOT_IMPLEMENTED")
        }
    }

    // MARK: - Helpers

    static func selectedFXURL(_ params: [String: JSONValue]) -> URL? {
        if let path = params["fx_path"]?.text, !path.isEmpty { return URL(fileURLWithPath: path) }
        if let stored = UserDefaults.standard.string(forKey: "NativeDefaultFXPath"), !stored.isEmpty {
            return URL(fileURLWithPath: stored)
        }
        return nil
    }

    static func performanceContext(_ params: [String: JSONValue]) throws -> (PreferencesStore, PerformanceRules, URL) {
        guard let fx = selectedFXURL(params), let identity = FXDiscoveryService.identity(of: fx.path), identity.valid else {
            throw CoreError("FX_UNAVAILABLE")
        }
        let rules = try PerformanceConfigurationService.capabilities(app: URL(fileURLWithPath: identity.path))
        return (CFPreferencesStore(domain: PerformanceDomain.name), rules, URL(fileURLWithPath: identity.path))
    }

    static func readPerformance() -> [String: JSONValue] {
        let hardware = SystemProbe.hardware()
        var current: [String: JSONValue] = [:]
        var issues: [JSONValue] = []
        let store = CFPreferencesStore(domain: PerformanceDomain.name)
        let values = (try? store.read()) ?? [:]
        for key in PerformanceDomain.keys {
            if let value = values[key] { current[key] = value } else { current[key] = .null; issues.append(.string(key)) }
        }
        return ["hardware": .object(hardware), "current": .object(current),
                "reference": .object(PerformanceDomain.keys.enumerated().reduce(into: [String: JSONValue]()) { result, pair in
                    let reference: [String: JSONValue] = ["cpus": .number(8), "memMiB": .number(8192),
                                                          "vulkanDriver": .string("kosmickrisp"),
                                                          "metalHUD": .bool(false), "superResolution": .bool(false)]
                    result[pair.element] = reference[pair.element]
                }),
                "source": .string("es.fxgam.steamac"),
                "preference_domain": .string(PerformanceDomain.name),
                "read_errors": .array(issues), "effective": .string("unverified"),
                "can_apply": .bool(false), "can_restore": .bool(false),
                "reason": .string("legacy_broad_profile_apply_disabled_use_scoped_performance_panel")]
    }

    private nonisolated static func bindGraphicsReboot(_ result: inout [String: JSONValue], params: [String: JSONValue],
                                           context: CoreContext) {
        if let previousBoot = result.removeValue(forKey: "previous_boot")?.text,
           let binding = try? credentialTarget(params, context: context),
           binding["guest_boot"]?.text == result["boot"]?.text,
           binding["revision"]?.text == params["credential_revision"]?.text,
           let boot = binding["guest_boot"], let identity = binding["identity"] {
            result["reboot_transition"] = .object(["from": .string(previousBoot), "to": boot, "host_identity": identity])
        }
    }

    static func credentialTarget(_ params: [String: JSONValue], context: CoreContext,
                                 includeGuest: Bool = true, fxSettings: [String: Any]? = nil,
                                 allowUnopenedExpectedDisk: Bool = false) throws -> [String: JSONValue] {
        var (configuration, revision) = try ConfigurationService.read()
        configuration.removeValue(forKey: "verified_ssh_image")
        guard let path = params["fx_path"]?.text, let identity = FXDiscoveryService.identity(of: path), identity.valid else { throw CoreError("FX_UNAVAILABLE") }
        let fx = URL(fileURLWithPath: identity.path)
        try LaunchService.enforceFXActionInstance(fx, expected: params["expected_fx_file"]?.text ?? context.actionExpectedFXFile)
        let executable = LaunchService.normalizedExecutable(fx)
        let rows = try LaunchService.processTable(context: context)
        let group = try LaunchService.runningFX(rows: rows, executable: executable)
        let running = group != nil
        let supervisor = try group?.credentialIdentity ?? ""
        // A stopped game observation only feeds the disk label and action stamp.
        // Never mint a credential identity from this limited answer. A connection,
        // a launch and every preflight still resolve the complete binding.
        let stoppedObservation = !running && !includeGuest && !allowUnopenedExpectedDisk &&
            params["observe_only"]?.boolean == true && params["observe_game"]?.boolean == true &&
            params["credential_host_identity"] == nil && params["strict_action_disk"]?.boolean != true
        let digest = stoppedObservation ? nil : try CoreHash.sha256File(URL(fileURLWithPath: executable))
        let preferences = fxSettings ?? fxPreferences(fx)
        let disk: String?
        if let group {
            do {
                disk = try GraphicsModeService.observedDisk(fx, group: group, context: context)
            } catch let issue as CoreError {
                // Background observation can report missing evidence without authorizing writes.
                // A launch wait may retry only unopened disk evidence on the same supervisor.
                let unopened = issue.code == "GRAPHICS_DISK_UNVERIFIED" &&
                    issue.details["reason"]?.text == "fx_open_disk_not_ready"
                if (allowUnopenedExpectedDisk && !unopened) || params["strict_action_disk"]?.boolean == true {
                    throw issue
                }
                disk = nil
            }
        } else {
            // A running FX uses only its opened image. Read the next-boot
            // preference (and any saved transaction) only for a stopped FX.
            let configured = configuredCredentialDisk(fx, preferences: preferences, context: context)
            if let configured, let transaction = try GraphicsModeService.load(fx: fx, disk: configured), let digest,
               (try? GraphicsModeService.id(ofDisk: transaction.disk)) == transaction.diskIdentity,
               (transaction.executable == digest || FXDiscoveryService.integrity(app: fx, context: context)["state"]?.text == "verified") {
                disk = transaction.disk
            } else {
                disk = configured
            }
        }
        let fileIdentity = disk.flatMap { try? GraphicsModeService.id(ofDisk: $0) }
        if !(allowUnopenedExpectedDisk && running && disk == nil) {
            var expectedPath = params["expected_disk_path"]?.text
            if params["strict_action_disk"]?.boolean == true, let path = expectedPath, path.hasPrefix("/") {
                expectedPath = URL(fileURLWithPath: path, isDirectory: false).resolvingSymlinksInPath().path
            }
            try LaunchService.enforceFXActionDisk(disk,
                expectedFile: params["expected_disk_file"]?.text ?? context.actionExpectedDiskFile,
                expectedPath: expectedPath,
                expectedStamp: params["expected_disk_stamp"]?.text)
        }
        var value: [String: JSONValue] = ["fx_running": .bool(running), "fx_supervisor": .string(supervisor)]
        if let disk, let fileIdentity {
            value["disk"] = .string(disk)
            value["disk_file_identity"] = .string(fileIdentity)
            if let stamp = FXDiscoveryService.diskMetadata(at: disk) { value["disk_stamp"] = .string(stamp) }
        }
        guard let digest else { return value }
        let guid = disk.flatMap { diskGUID($0, context: context) }
        let diskIdentity = [guid, fileIdentity].compactMap { $0 }.joined(separator: "|")
        let savedSSH = configuration["ssh"]?.object ?? ConfigurationService.sshDefaults
        let accountKey = CoreHash.sha256(Data((identity.path + "|" + digest + "|" + diskIdentity).utf8))
        var ssh = savedSSH
        let livePort = try group.flatMap { try LaunchService.activeSSHPort(fx: fx, group: $0, context: context) }
        let configuredPort = preferences["sshPort"] as? Int
        if UserDefaults.standard.string(forKey: "SteamOSCredentialMode") != "manual" {
            // FX's published host-side forward binds loopback. Its generated
            // credentials use the SteamOS account returned by --ssh-password.
            ssh["host"] = ConfigurationService.sshDefaults["host"]
            ssh["auth"] = .string("password")
            ssh["identity_file"] = .string("")
            if let username = officialAccounts.object(forKey: accountKey as NSString) {
                ssh["username"] = .string(username as String)
            }
            if let port = livePort ?? configuredPort, (1024...65535).contains(port) {
                ssh["port"] = .number(Double(port))
            }
            if ssh["port"] == ssh["cdp_local_port"] { ssh["cdp_local_port"] = ConfigurationService.sshDefaults["cdp_local_port"] }
        }
        configuration["ssh"] = .object(ssh)
        let endpoint = CoreJSON.encode(.object(ssh))
        let key = CoreHash.sha256(Data((identity.path + "|" + digest + "|" + revision + "|" + supervisor + "|" + diskIdentity + "|" + endpoint).utf8))
        let legacyBinding: [String: JSONValue] = [
            "fx": .string(executable), "executable_sha256": .string(digest),
            "host": savedSSH["host"] ?? .null, "port": savedSSH["port"] ?? .null,
            "username": savedSSH["username"] ?? .null, "auth": savedSSH["auth"] ?? .null,
            "identity_file": savedSSH["identity_file"] ?? .null, "guest_disk": fileIdentity.map(JSONValue.string) ?? .null]
        value["identity"] = .string(key)
        value["revision"] = .string(revision)
        value["effective_ssh"] = .object(ssh)
        value["official_account_key"] = .string(accountKey)
        if disk != nil, fileIdentity != nil {
            let user = ssh["username"]?.text ?? "steamos"
            value["persistence_identity"] = .string(CoreHash.sha256(Data(("steamos-image-v2|" + diskIdentity + "|" + user).utf8)))
            if guid != nil {
                value["ssh_image_identity"] = .string(CoreHash.sha256(Data(diskIdentity.utf8)))
            }
            value["legacy_persistence_identity"] = .string(CoreHash.sha256(Data(CoreJSON.encode(.object(legacyBinding)).utf8)))
        }
        if let guid { value["disk_guid"] = .string(guid) }
        let releaseDefaults = Bundle(url: fx)?.object(forInfoDictionaryKey: "SteamacReleaseDefaults") as? Bool ?? false
        let enabled = preferences["sshEnabled"] as? Bool ?? !releaseDefaults
        if let configured = LaunchService.openSSHExpectation(fxRunning: running, livePort: livePort,
                                                            enabledForNextBoot: enabled && configuredPort != 0) {
            value["ssh_configured"] = .bool(configured)
        }
        let transport = SSHTransport.make(configuration, image: value["ssh_image_identity"]?.text)
        value["ssh_user"] = .string(transport.settings.username)
        let observedMaster = running ? transport.masterPID(context: context) : nil
        if let observedMaster { value["ssh_master"] = .number(Double(observedMaster)) }
        if (params["observe_game"]?.boolean == true || params["observe_compatibility"]?.boolean == true),
           observedMaster != nil, let gvproxy = LaunchResources.gvproxyBinary {
            let originalDisk = context.verifiedSSHDiskFile
            context.verifiedSSHDiskFile = fileIdentity
            defer { context.verifiedSSHDiskFile = originalDisk }
            if let endpoint = try? LaunchService.endpointIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context) {
                let observation = try observeConnection(params, transport: transport, context: context)
                if (try? LaunchService.endpointIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context)) == endpoint {
                    value["observed_endpoint"] = .string(endpoint)
                    value.merge(observation) { _, observed in observed }
                }
            }
        }
        if includeGuest, observedMaster != nil, let gvproxy = LaunchResources.gvproxyBinary {
            _ = try LaunchService.endpointIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context)
            _ = try LaunchService.hostIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context, requireCDP: false, allowPublisherNetwork: true)
            let hasJEProfile = try GraphicsModeService.load(fx: fx, disk: disk) != nil
            let hasCompatibleProfile = try GraphicsModeService.compatibleMetalRecord(fx: fx, disk: disk) != nil
            // Upstream FX can boot DXMT without a launcher transaction. Accept
            // its readiness marker for this already-authenticated binding only
            // when the signed graphics layer and actual open image both agree.
            // This is not a deployment receipt and grants no additional writes.
            var verifiedNativeDXMT = false
            if !hasJEProfile && !hasCompatibleProfile, let disk, let fileIdentity, guid != nil,
               let loaded = try? GraphicsModeService.observedDisk(fx, rows: rows, context: context, requireSignedLayer: true),
               loaded == disk, (try? GraphicsModeService.id(ofDisk: loaded)) == fileIdentity,
               (try? GraphicsModeService.capability(fx, context: context)) != nil {
                verifiedNativeDXMT = true
            }
            value["guest_boot"] = try GuestService.inspect(transport, context: context,
                allowDXMT: hasJEProfile || hasCompatibleProfile || verifiedNativeDXMT)["boot"]
        }
        return value
    }

    /// Read-only warm-up for a launch. Do not resolve or transmit a password
    /// until the selected supervisor, physical disk and owned listener agree.
    /// A temporary absence is not a changed identity; a conflicting identity
    /// or untrusted listener is never retried here.
    private static func launchCredentialTarget(_ params: [String: JSONValue], context: CoreContext) throws -> [String: JSONValue] {
        guard let fx = selectedFXURL(params), let gvproxy = LaunchResources.gvproxyBinary else {
            throw CoreError("GVPROXY_UNAVAILABLE")
        }
        let deadline = CoreClock.monotonic + 30
        var supervisor: String?
        var observedDisk: String?
        var pending = "ssh_listener_not_ready"
        while true {
            try context.check()
            let binding = try credentialTarget(params, context: context, includeGuest: false, allowUnopenedExpectedDisk: true)
            guard binding["fx_running"]?.boolean == true, let current = binding["fx_supervisor"]?.text,
                  !current.isEmpty else { throw CoreError("FX_NOT_RUNNING") }
            if let supervisor, supervisor != current { throw CoreError("TARGET_CHANGED") }
            supervisor = current
            if binding["ssh_configured"]?.boolean == false {
                throw CoreError("FX_SSH_DISABLED", ["reason": .string("ssh_forward_disabled")])
            }
            if let disk = binding["disk_file_identity"]?.text {
                if let observedDisk, observedDisk != disk { throw CoreError("TARGET_CHANGED") }
                observedDisk = disk
            }
            if let disk = binding["disk_file_identity"]?.text, let image = binding["ssh_image_identity"]?.text,
               let ssh = binding["effective_ssh"]?.object {
                let original = context.verifiedSSHDiskFile
                context.verifiedSSHDiskFile = disk
                defer { context.verifiedSSHDiskFile = original }
                let transport = SSHTransport.make(["ssh": .object(ssh)], image: image)
                do {
                    let owned = try LaunchService.endpointIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context)
                    guard owned.hasPrefix(current + "|") else { throw CoreError("TARGET_CHANGED") }
                    return binding
                } catch let failure as CoreError where
                    ["ssh_listener_not_ready", "network_not_ready"].contains(failure.details["reason"]?.text ?? "") {
                    pending = failure.details["reason"]?.text ?? pending
                }
            } else {
                pending = "fx_open_disk_not_ready"
            }
            if CoreClock.monotonic >= deadline {
                throw CoreError("SSH_CONNECTION_TIMEOUT", ["reason": .string(pending)])
            }
            let next = min(deadline, CoreClock.monotonic + 1)
            while CoreClock.monotonic < next {
                try context.check()
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
    }

    /// Re-establish only a previously trusted, selected Guest observation after
    /// an App relaunch. One host-checked password challenge, with strict known
    /// host policy. No provider, sudo, Steam operations, retry or new poller.
    func reopenKnownGameObservation(_ params: [String: JSONValue], binding: [String: JSONValue],
                                    savedPassword: String) async throws -> [String: JSONValue]? {
        guard !inFlight, !Task.isCancelled, !savedPassword.isEmpty else { return nil }
        inFlight = true
        backgroundInFlight = true
        defer { inFlight = false; backgroundInFlight = false }
        let context = CoreContext(timeout: 10)
        let work = Task.detached(priority: .utility) { () throws -> [String: JSONValue]? in
            guard let fx = Self.selectedFXURL(params), let expectedFX = params["expected_fx_file"]?.text,
                  binding["fx_running"]?.boolean == true, binding["ssh_configured"]?.boolean != false,
                  let settings = binding["effective_ssh"]?.object, settings["auth"]?.text == "password",
                  let account = settings["username"]?.text, account == binding["ssh_user"]?.text,
                  let disk = binding["disk_file_identity"]?.text, let guid = binding["disk_guid"]?.text,
                  UUID(uuidString: guid) != nil, let image = binding["ssh_image_identity"]?.text,
                  let revision = binding["revision"]?.text, let supervisor = binding["fx_supervisor"]?.text,
                  binding["persistence_identity"]?.text?.isEmpty == false,
                  let gvproxy = LaunchResources.gvproxyBinary else { return nil }

            context.verifiedSSHDiskFile = disk
            let transport = SSHTransport.make(["ssh": .object(settings)], image: image)
            func pinnedEndpoint() throws -> String {
                try context.check()
                try LaunchService.enforceFXActionInstance(fx, expected: expectedFX)
                guard try ConfigurationService.read().revision == revision else { throw CoreError("TARGET_CHANGED") }
                let value = try LaunchService.endpointIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context)
                guard value.hasPrefix(supervisor + "|") else { throw CoreError("TARGET_CHANGED") }
                return value
            }
            let endpoint = try pinnedEndpoint()
            let existingMaster = transport.masterPID(context: context)
            var accepted = false
            defer {
                if !accepted && existingMaster == nil { transport.closeMaster() }
            }
            if existingMaster == nil {
                transport.setSecret(password: savedPassword, passphrase: nil)
                try transport.connectOnce(context: context, requireKnownHost: true) {
                    guard try pinnedEndpoint() == endpoint else { throw CoreError("TARGET_CHANGED") }
                }
            }
            guard let master = transport.masterPID(context: context) else { return nil }
            _ = try LaunchService.hostIdentity(fx: fx, gvproxy: gvproxy, transport: transport,
                                               context: context, requireCDP: false, allowPublisherNetwork: true)
            let program = "id -un; cat /proc/sys/kernel/random/boot_id; grep '^ID=' /etc/os-release\n"
                + GuestScripts.gameProcess
            let result = try transport.run(program, timeout: 4, context: context)
            let lines = result.stdout.split(whereSeparator: \.isNewline).map(String.init)
            let expectedBoot = binding["guest_boot"]?.text
            guard [0, 1].contains(result.status), lines.count >= 3, lines[0] == account,
                  UUID(uuidString: lines[1]) != nil, expectedBoot == nil || expectedBoot == lines[1],
                  ["ID=steamos", "ID=\"steamos\""].contains(lines[2]),
                  result.status == 0 ? lines.dropFirst(3).contains(where: { Int($0) != nil }) : lines.count == 3,
                  try pinnedEndpoint() == endpoint,
                  transport.masterPID(context: context) == master else { return nil }
            var observation = binding
            observation["guest_boot"] = .string(lines[1])
            observation["ssh_master"] = .number(Double(master))
            observation["observed_endpoint"] = .string(endpoint)
            observation["game_running"] = .bool(result.status == 0)
            accepted = true
            return observation
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { context.cancel() }
    }

    /// The selected VM and SSH master were already authenticated. Recheck the
    /// endpoint and disk identity before using that connection for process state.
    nonisolated func observeLiveGame(_ params: [String: JSONValue],
                                     binding: [String: JSONValue]) async throws -> [String: JSONValue]? {
        let context = CoreContext(timeout: 8)
        let probe = Task.detached(priority: .utility) { () throws -> [String: JSONValue]? in
            guard let fx = Self.selectedFXURL(params), let settings = binding["effective_ssh"]?.object,
                  let master = binding["ssh_master"]?.integer, let disk = binding["disk_file_identity"]?.text,
                  let endpoint = binding["observed_endpoint"]?.text,
                  let revision = binding["revision"]?.text, try ConfigurationService.read().revision == revision,
                  let gvproxy = LaunchResources.gvproxyBinary else { return nil }
            context.verifiedSSHDiskFile = disk
            var configuration: [String: JSONValue] = ["ssh": .object(settings)]
            configuration["verified_ssh_image"] = binding["ssh_image_identity"]
            let transport = SSHTransport.make(configuration)
            guard transport.masterPID(context: context) == master,
                  (try? LaunchService.endpointIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context)) == endpoint
            else { return nil }
            let observation = try Self.observeConnection(params, transport: transport, context: context)
            try context.check()
            guard (try? LaunchService.endpointIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context)) == endpoint else { return nil }
            // An inconclusive Guest reply on the same connection is unknown.
            // Do not send the identical SSH command again through the slow path.
            if observation["game_running"] == nil, transport.masterPID(context: context) != master { return nil }
            return Self.mergeGameObservation(observation, into: binding)
        }
        return try await withTaskCancellationHandler { try await probe.value } onCancel: { context.cancel() }
    }

    static func mergeGameObservation(_ observation: [String: JSONValue],
                                     into binding: [String: JSONValue]) -> [String: JSONValue] {
        var value = binding
        for key in ["steam_compatibility", "game_running", "game_renderer_processes",
                    "dashboard_dx12_process", "guest_graphics_backend", "compatible_dxmt_process", "observed_game_boot"] {
            value.removeValue(forKey: key)
        }
        value.merge(observation) { _, observed in observed }
        return value
    }

    private static func observeConnection(_ params: [String: JSONValue], transport: SSHTransport,
                                          context: CoreContext) throws -> [String: JSONValue] {
        var value = params["observe_game"]?.boolean == true
            ? try observeGame(params, transport: transport, context: context) : [:]
        // Require an affirmative idle observation before reading Steam files.
        if params["observe_compatibility"]?.boolean == true, value["game_running"]?.boolean == false {
            let report = (try? GuestService.compatibilityReport(transport, context: context)) ?? ["unreadable": .bool(true)]
            value["steam_compatibility"] = .object(report)
        }
        return value
    }

    private static func observeGame(_ params: [String: JSONValue], transport: SSHTransport,
                                    context: CoreContext) throws -> [String: JSONValue] {
        var value: [String: JSONValue] = [:]
        let observeRenderer = params["observe_dashboard_renderer"]?.boolean == true
        let observeCompatibleRenderer = params["observe_compatible_renderer"]?.boolean == true
        let observeDXMT = params["observe_dxmt"]?.boolean == true
        let observeBoot = params["observe_game_boot"]?.boolean == true
        let observeIdentity = observeBoot || observeDXMT || observeRenderer || observeCompatibleRenderer || params["track_dashboard_renderer"]?.boolean == true
        let gameProbe = observeIdentity
            ? "hd2_observe_renderer=\(observeRenderer ? 1 : 0)\nhd2_observe_fx=\(observeCompatibleRenderer ? 1 : 0)\n" + Self.gameObservationScript
            : GuestScripts.gameProcess
        guard let game = try? transport.run(gameProbe, timeout: 3, context: context),
              [0, 1].contains(game.status) else { return value }
        value["game_running"] = .bool(game.status == 0)
        if observeIdentity {
            let lines = game.stdout.split(separator: "\n").map(String.init)
            if let line = lines.first(where: { $0.hasPrefix("hd2.boot=") }) {
                let boot = String(line.dropFirst("hd2.boot=".count))
                if UUID(uuidString: boot) != nil { value["observed_game_boot"] = .string(boot) }
            }
            let liveProcesses = lines.filter { $0.contains(":") && !$0.contains("=") }
            value["game_renderer_processes"] = .array(liveProcesses.map(JSONValue.string))
            if let dx12 = lines.first(where: { $0.hasPrefix("hd2.dx12=") })?.dropFirst("hd2.dx12=".count),
               liveProcesses.contains(String(dx12)) {
                value["dashboard_dx12_process"] = .string(String(dx12))
            }
            value["guest_graphics_backend"] = lines.first(where: { $0.hasPrefix("steamac.gfx=") })
                .map { .string(String($0.dropFirst("steamac.gfx=".count))) }
            if let renderer = lines.first(where: { $0.hasPrefix("hd2.fx=") })?.dropFirst("hd2.fx=".count),
               liveProcesses.contains(String(renderer)) {
                value["compatible_dxmt_process"] = .string(String(renderer))
            }
        }
        return value
    }

    // Reuse the existing process observation. Dashboard renderer evidence reads
    // maps only for the live game PIDs identified by pgrep.
    private static let gameObservationScript = GuestScripts.liveGameProcessFunction + "\n" + #"""
        if read -r commandline < /proc/cmdline; then
            for arg in $commandline; do
                case "$arg" in steamac.gfx=*) printf '%s\n' "$arg"; break ;; esac
            done
        fi
        read -r boot < /proc/sys/kernel/random/boot_id || exit 3
        printf 'hd2.boot=%s\n' "$boot"
        pids=$(hd2_live_game_pids) || exit "$?"
        for pid in $pids; do
            read -r stat < "/proc/$pid/stat" 2>/dev/null || continue
            set -- ${stat##*) }
            [ "$#" -ge 20 ] || continue
            case "$1" in Z|X|x) continue ;; esac
            identity="$boot:$pid:${20}"
            printf '%s\n' "$identity"
            [ "$hd2_observe_renderer$hd2_observe_fx" != 00 ] && [ -r "/proc/$pid/maps" ] || continue
            mode=$(awk -v dx12="$hd2_observe_renderer" -v fx="$hd2_observe_fx" '
                tolower($0) ~ /\/d3d12(core)?\.dll( \(deleted\))?$/ { d3d12 = 1 }
                tolower($0) ~ /\/(lib)?vkd3d[^\/ ]*\.(dll|so)(\.[0-9]+)*( \(deleted\))?$/ { vkd3d = 1 }
                $0 ~ /\/proton-fx-compatible-reclaim\/tool\/files\/lib\/wine\/x86_64-unix\/ntdll\.so$/ { wine = 1 }
                $0 ~ /\/proton-fx-compatible-reclaim\/tool\/files\/lib\/wine\/x86_64-unix\/winemetal\.so$/ { metal = 1 }
                $0 ~ /(-proton-fx-reclaim\/pfx\/|\/proton-fx-compatible-reclaim\/tool\/files\/lib\/wine\/dxvk\/).*\/d3d11\.dll$/ { dxmt = 1 }
                END {
                    if (fx && wine && metal && dxmt) print "fx"
                    else if (dx12 && d3d12 && vkd3d) print "dx12"
                }
            ' "/proc/$pid/maps" 2>/dev/null)
            case "$mode" in
                fx) tr '\000' '\n' < "/proc/$pid/cmdline" | grep -Fxq -- --use-d3d11 || continue ;;
                dx12) ;;
                *) continue ;;
            esac
            read -r current < "/proc/$pid/stat" 2>/dev/null || continue
            set -- ${current##*) }
            [ "$#" -ge 20 ] && [ "$identity" = "$boot:$pid:${20}" ] &&
                printf 'hd2.%s=%s\n' "$mode" "$identity"
        done
        exit 0
        """#

    private static func graphicsDisk(_ fx: URL, context: CoreContext) throws -> String? {
        let rows = try LaunchService.processTable(context: context)
        let executable = LaunchService.normalizedExecutable(fx)
        if rows.values.contains(where: { LaunchService.normalizedCommand($0.command) == executable }) {
            return try? GraphicsModeService.observedDisk(fx, rows: rows, context: context)
        }
        return configuredCredentialDisk(fx, preferences: fxPreferences(fx), context: context)
    }

    static func fxPreferences(_ fx: URL) -> [String: Any] {
        let domain = Bundle(url: fx)?.bundleIdentifier ?? FXDiscoveryService.officialBundleIdentifier
        return UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
    }

    static func configuredCredentialDisk(_ fx: URL, preferences: [String: Any], context: CoreContext) -> String? {
        if let value = preferences["diskImage"] {
            guard let selected = value as? String, !selected.isEmpty else { return nil }
            let path = (selected as NSString).expandingTildeInPath
            return try? checkedDiskPath(path)
        }
        var candidates = [
            CoreFS.home().appendingPathComponent("Library/Application Support/es.fxgam.steamac/steamos.img").path,
            fx.deletingLastPathComponent().appendingPathComponent("steamos.img").path
        ]
        if let build = Bundle(url: fx)?.object(forInfoDictionaryKey: "SteamacBuildOut") as? String {
            candidates.append(URL(fileURLWithPath: build).appendingPathComponent("steamos.img").path)
        }
        // An unconfigured FX may have a single standard installation. Never
        // guess which mirror the user intended when several are available.
        let images = Set(candidates.compactMap { try? checkedDiskPath($0) })
        guard images.count == 1, let only = images.first, diskGUID(only, context: context) != nil else { return nil }
        return only
    }

    private static func checkedDiskPath(_ path: String) throws -> String {
        guard path.hasPrefix("/") else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
        let canonical = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        guard path == canonical else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
        _ = try GraphicsModeService.id(ofDisk: canonical)
        return canonical
    }

    /// The official UUID uses the mixed-endian GPT encoding. Read the fixed header
    /// only and compare it with FX's independently validated GPT result.
    private static func diskGUID(_ path: String, context: CoreContext) -> String? {
        // Keep removable-volume authorization or an unresponsive disk from blocking
        // the actor. This fixed, read-only helper can be stopped at its deadline.
        guard let result = try? CoreProcess.run("/usr/bin/xxd", ["-p", "-s", "512", "-l", "92", path],
                                                timeout: 5, context: context), result.status == 0 else { return nil }
        let hex = Array(result.stdout.filter { !$0.isWhitespace })
        guard hex.count == 184, String(hex.prefix(16)) == "4546492050415254" else { return nil }
        let bytes = stride(from: 112, to: 144, by: 2).compactMap { UInt8(String(hex[$0...$0 + 1]), radix: 16) }
        guard bytes.count == 16, bytes.contains(where: { $0 != 0 }) else { return nil }
        return UUID(uuid: (bytes[3], bytes[2], bytes[1], bytes[0], bytes[5], bytes[4], bytes[7], bytes[6],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
            .uuidString.lowercased()
    }

    static func parseOfficialCredential(_ output: String, guid: String) -> (state: String, password: String, username: String)? {
        let lines = output.split(whereSeparator: \.isNewline)
        guard lines.count == 4, lines[0].hasPrefix("user "),
              lines[1].hasPrefix("password "), lines[2].hasPrefix("state "), lines[3] == "disk " + guid else { return nil }
        let password = String(lines[1].dropFirst("password ".count))
        let state = String(lines[2].dropFirst("state ".count))
        let username = String(lines[0].dropFirst("user ".count))
        guard username.range(of: #"^[A-Za-z_][A-Za-z0-9_.-]{0,30}\$?$"#, options: .regularExpression) != nil,
              ["pending", "applied"].contains(state),
              password.range(of: #"^[A-Za-z2-9]{20}$"#, options: .regularExpression) != nil else { return nil }
        return (state, password, username)
    }

    static func officialCredentialResult(_ result: CoreProcessResult, guid: String) -> [String: JSONValue] {
        // FX groups missing and inaccessible Keychain items in the same CLI error.
        // Never forward subprocess stderr or malformed stdout to callers.
        guard !result.timedOut, result.status == 0,
              let parsed = parseOfficialCredential(result.stdout, guid: guid) else {
            return ["state": .string("unavailable")]
        }
        if parsed.state == "pending" { return ["state": .string("pending")] }
        return ["state": .string("applied"), "password": .string(parsed.password), "username": .string(parsed.username)]
    }

    private static func officialCredential(_ params: [String: JSONValue], context: CoreContext) throws -> [String: JSONValue] {
        let target = try credentialTarget(params, context: context, includeGuest: false)
        guard let expected = params["credential_host_identity"]?.text else { return [:] }
        guard target["identity"]?.text == expected else {
            // Mark this separately: the official interface has not been called.
            throw CoreError("CREDENTIAL_SCOPE_CHANGED", ["reason": .string("credential_provider_binding_changed_before_read")])
        }
        guard let path = params["fx_path"]?.text, let disk = target["disk"]?.text,
              let guid = target["disk_guid"]?.text, let accountKey = target["official_account_key"]?.text,
              UserDefaults.standard.string(forKey: "SteamOSCredentialMode") != "manual" else { return [:] }
        if target["ssh_configured"]?.boolean == false && target["fx_running"]?.boolean != true {
            return ["state": .string("disabled")]
        }
        let fx = URL(fileURLWithPath: path)
        let executable = LaunchService.normalizedExecutable(fx)
        // Only the publisher-sealed executable may access its own credential store.
        let seal = FXDiscoveryService.integrity(app: fx, context: context)
        guard seal["trust"]?.text == "fx_publisher_signature", seal["actual_path"]?.text == executable else { return [:] }
        let environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8",
                           "STEAMAC_DEFAULTS_DOMAIN": "es.fxgam.steamac.hd2-credential-reader"]
        let result = try CoreProcess.run(executable, ["--no-crash-reports", "--ssh-password", disk],
                                         timeout: 8, environment: environment, context: context)
        try context.check()
        let resolved = officialCredentialResult(result, guid: guid)
        guard let username = resolved["username"]?.text else { return resolved }
        guard try credentialTarget(params, context: context, includeGuest: false)["identity"]?.text == expected else {
            throw CoreError("CREDENTIAL_SCOPE_CHANGED")
        }
        officialAccounts.setObject(username as NSString, forKey: accountKey as NSString)
        return resolved
    }

    static func launchRequest(_ params: [String: JSONValue], context: CoreContext,
                              emit: @escaping (String, String, [String: JSONValue]) -> Void,
                              confirmed: Bool) throws -> LaunchRequest {
        guard !confirmed || params["confirmed"]?.boolean == true else { throw CoreError("CONFIRMATION_REQUIRED") }
        var (configuration, _) = try ConfigurationService.read()
        configuration.removeValue(forKey: "verified_ssh_image")
        if let image = context.verifiedSSHImage { configuration["verified_ssh_image"] = .string(image) }
        guard let fxPath = params["fx_path"]?.text ?? UserDefaults.standard.string(forKey: "NativeDefaultFXPath") else {
            throw CoreError("FX_UNAVAILABLE")
        }
        if context.verifiedSSHSettings == nil, !fxPath.isEmpty {
            var target = params
            target["fx_path"] = .string(fxPath)
            let binding = try credentialTarget(target, context: context, includeGuest: false)
            context.verifiedSSHSettings = binding["effective_ssh"]?.object
            context.verifiedSSHDiskFile = binding["disk_file_identity"]?.text
            if let image = binding["ssh_image_identity"]?.text { configuration["verified_ssh_image"] = .string(image) }
        }
        if let ssh = context.verifiedSSHSettings { configuration["ssh"] = .object(ssh) }
        if ["password", "sudo_password", "passphrase"].contains(where: { params[$0]?.text?.isEmpty == false }) {
            guard configuration["verified_ssh_image"]?.text != nil else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
        }
        return LaunchRequest(configuration: configuration, fxPath: fxPath,
                             password: params["password"]?.text, passphrase: params["passphrase"]?.text,
                             sudoPassword: params["sudo_password"]?.text,
                             approvedChanges: params["approved_changes"]?.array ?? [],
                             context: context, emit: emit)
    }

    /// Dedicated read-only connection diagnosis: no forwarding, sudo, Steam or game.
    static func testSSH(_ params: [String: JSONValue], context: CoreContext,
                        emit: @escaping (String, String, [String: JSONValue]) -> Void) throws -> [String: JSONValue] {
        let request = try launchRequest(params, context: context, emit: emit, confirmed: true)
        let fx = try LaunchService.selectedFX(request)
        let transport = SSHTransport.make(request.configuration)
        // Saving newly entered credentials must prove a fresh challenge.
        if params["fresh_ssh"]?.boolean == true { transport.closeMaster() }
        guard SSHTransport.localHost(transport.settings.host) else { throw CoreError("LOCAL_FX_REQUIRED") }
        var result: [String: JSONValue] = ["host": .string(transport.settings.host),
            "port": .number(Double(transport.settings.port)), "username": .string(transport.settings.username),
            "authentication_method": .string(transport.settings.auth), "port_reachable": .string("unverified"),
            "protocol": .string("unverified"), "authentication": .string("unverified"),
            "guest_identity": .string("unverified")]
        var stage = "CheckingFXEntry"
        func progress(_ name: String) {
            stage = name
            emit("INFO", name, result.merging(["stage": .string(name)]) { _, new in new })
        }
        do {
            let host = try LaunchService.fxState(request: request, fx: fx)
            result["fx_host_running"] = host["fx_host_running"] ?? .bool(false)
            guard host["fx_host_running"]?.boolean == true else { throw CoreError("FX_NOT_RUNNING") }
            progress("CheckingSSHPort")
            guard let gvproxy = LaunchResources.gvproxyBinary else { throw CoreError("GVPROXY_UNAVAILABLE") }
            // OpenSSH supplies bounded port/protocol errors; avoid a second divergent socket implementation.
            transport.setSecret(password: request.password, passphrase: request.passphrase)
            progress("AuthenticatingSSH")
            try transport.connectWhileGuestStarts(context: context, endpointIdentity: {
                try LaunchService.endpointIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context)
            }, onRetry: { code, attempt in
                emit("WARNING", "SSH handshake retry", ["reason": .string(code), "attempt": .number(Double(attempt))])
            })
            result["port_reachable"] = .bool(true)
            result["protocol"] = .string("negotiated")
            result["authentication"] = .string("authenticated")
            // A fresh master only counts as password proof if our secret was challenged.
            progress("VerifyingGuestIdentity")
            let before = try LaunchService.hostIdentity(fx: fx, gvproxy: gvproxy,
                transport: transport, context: context, requireCDP: false, allowPublisherNetwork: true)
            let probe = try transport.run("id -un; cat /proc/sys/kernel/random/boot_id; grep '^ID=' /etc/os-release\n", timeout: 15, context: context)
            let lines = probe.stdout.split(whereSeparator: \.isNewline).map(String.init)
            guard probe.status == 0, lines.count == 3, lines[0] == transport.settings.username,
                  UUID(uuidString: lines[1]) != nil, ["ID=steamos", "ID=\"steamos\""].contains(lines[2]) else { throw CoreError("SSH_GUEST_NOT_READY") }
            let after = try LaunchService.hostIdentity(fx: fx, gvproxy: gvproxy,
                transport: transport, context: context, requireCDP: false, allowPublisherNetwork: true)
            guard before == after else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
            result["guest_boot"] = .string(lines[1])
            result["guest_identity"] = .string("verified")
            result["ssh_password_verified"] = .bool(transport.passwordWasSent)
            if transport.passwordWasSent {
                emit("SUCCESS", "SSH authenticated", ["kind": .string("credential_status"),
                    "credential_kind": .string("ssh"), "status": .string("authenticated")])
            }

            result["stage"] = .string("Complete")
            return result
        } catch let error as CoreError {
            if ["AUTH_REQUIRED", "SSH_AUTH_FAILED"].contains(error.code) {
                result["port_reachable"] = .bool(true); result["protocol"] = .string("negotiated")
                stage = "AuthenticatingSSH"
            } else if ["SSH_CONNECTION_REFUSED", "SSH_CONNECTION_TIMEOUT", "SSH_CONNECTION_UNREACHABLE"].contains(error.code) {
                result["port_reachable"] = .bool(false); stage = "CheckingSSHPort"
            } else if ["SSH_HOST_KEY_MISMATCH", "SSH_PROTOCOL_ERROR", "SSH_HANDSHAKE_INTERRUPTED"].contains(error.code) {
                stage = "NegotiatingSSH"
            }
            result["stage"] = .string(stage)
            for (key, value) in error.details { result[key] = value }
            throw CoreError(error.code, result)
        }
    }

    static func testSudo(_ params: [String: JSONValue], context: CoreContext,
                         emit: @escaping (String, String, [String: JSONValue]) -> Void) throws -> [String: JSONValue] {
        let request = try launchRequest(params, context: context, emit: emit, confirmed: true)
        let fx = try LaunchService.selectedFX(request)
        let transport = SSHTransport.make(request.configuration)
        // Read-only sudo verification can use the same publisher-verified FX network
        // as SSH diagnostics. endpointIdentity checks the selected process tree and
        // SSH listener before credentials leave the host; the game launch guard remains stricter.
        _ = try LaunchService.checkFXEntry(request: request, fx: fx, requireRunning: false)
        guard let gvproxy = LaunchResources.gvproxyBinary else { throw CoreError("GVPROXY_UNAVAILABLE") }
        let endpoint = {
            try LaunchService.endpointIdentity(fx: fx, gvproxy: gvproxy, transport: transport, context: context)
        }
        let initial = try endpoint()
        let graphics = try GraphicsModeService.load(fx: fx, disk: graphicsDisk(fx, context: context))
        let allowDXMT: Bool
        if let graphics, graphics.stage == .armed, graphics.fxPath == fx.path {
            let rows = try LaunchService.processTable(context: context)
            let disk = try GraphicsModeService.observedDisk(fx, rows: rows, context: context)
            guard disk == graphics.disk, try GraphicsModeService.id(ofDisk: disk) == graphics.diskIdentity else {
                throw CoreError("TARGET_CHANGED")
            }
            try GraphicsModeService.capability(fx, context: context)
            allowDXMT = true
        } else {
            allowDXMT = false
        }
        let session = try GuestService.connect(transport, password: request.password, passphrase: request.passphrase,
                                               context: context, allowDXMT: allowDXMT, verifyChallenge: {
            guard try endpoint() == initial else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
        }) {
            try LaunchService.hostIdentity(fx: fx, gvproxy: LaunchResources.gvproxyBinary!,
                                           transport: transport, context: context, requireCDP: false, allowPublisherNetwork: true)
        }
        if session.plan["graphics"]?.text == "dxmt" {
            let guest = try transport.run("cat /etc/machine-id", timeout: 10, context: context)
            guard guest.status == 0, guest.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == graphics?.machine else {
                throw CoreError("TARGET_CHANGED")
            }
        }
        if let expected = params["credential_guest_boot"]?.text, expected != session.boot { throw CoreError("CREDENTIAL_SCOPE_CHANGED") }
        var result = try GuestPrivilegedExecutor.run(transport, operation: .verify, password: request.sudoPassword,
            context: context) {
                _ = try GuestService.verify(transport, session: session, context: context, allowDXMT: allowDXMT) {
                    try LaunchService.hostIdentity(fx: fx, gvproxy: LaunchResources.gvproxyBinary!, transport: transport, context: context, requireCDP: false, allowPublisherNetwork: true)
                }
            }
        if result["password_verified"]?.boolean == true {
            emit("SUCCESS", "Guest sudo authenticated", ["kind": .string("credential_status"),
                "credential_kind": .string("sudo"), "status": .string("authenticated")])
        }
        result["ssh_password_verified"] = .bool(transport.passwordWasSent)
        result["sudo_password_verified"] = result["password_verified"] ?? .bool(false)
        result["guest_boot"] = .string(session.boot)
        result["configuration_changed"] = .bool(false)
        return result
    }

    static func runGUI(_ method: String, params: [String: JSONValue], context: CoreContext,
                       emit: @escaping (String, String, [String: JSONValue]) -> Void) throws -> [String: JSONValue] {
        var stage = "CheckingFXEntry"
        func stageEmit(_ name: String, _ status: String) {
            stage = name
            emit(status == "failed" ? "ERROR" : "INFO", name, ["stage": .string(name), "status": .string(status)])
        }
        do {
            let request = try launchRequest(params, context: context, emit: emit, confirmed: method != "observe_launch")
            let fx = try LaunchService.selectedFX(request)
            let transport = SSHTransport.make(request.configuration)
            guard SSHTransport.localHost(transport.settings.host) else { throw CoreError("LOCAL_FX_REQUIRED") }
            stageEmit("CheckingFXEntry", "running")
            var host = try LaunchService.fxState(request: request, fx: fx)
            if host["fx_host_running"]?.boolean != true {
                // The game-launch path auto-handles the prerequisite: start the
                // verified FX once, then continue. Connection-only actions still
                // require an already-running FX so a surprise start is never forced.
                if method == "launch_game" || method == "start_steam" {
                    stageEmit("StartingFX", "running")
                    try LaunchService.startFX(request: request, fx: fx)
                    stageEmit("StartingFX", "done")
                    host = try LaunchService.fxState(request: request, fx: fx)
                } else {
                    throw CoreError("FX_NOT_RUNNING")
                }
            }
            _ = try LaunchService.checkFXEntry(request: request, fx: fx, requireRunning: true)
            stageEmit("CheckingFXEntry", "done")
            if method == "check_fx_state" { return host }
            stageEmit("WaitingForGuest", "running")
            let configuredImage = method == "launch_game" ? params["configured_image"]?.text : nil
            let configuredTool = configuredImage == nil ? nil : params["configured_tool"]?.text
            let configuredDXMT = configuredImage != nil && params["graphics_mode"]?.text == GraphicsMode.dx11.rawValue
            var configuredLease: GuestMutationCoordinator.Lease?
            defer { configuredLease?.release() }
            if let expected = params["credential_host_identity"]?.text {
                let binding = try Self.credentialTarget(params, context: context, includeGuest: false)
                guard binding["identity"]?.text == expected else {
                    throw CoreError("CREDENTIAL_SCOPE_CHANGED", ["reason": .string("credential_host_binding_changed_before_dispatch")])
                }
                if method == "launch_game" {
                    guard let disk = binding["disk_file_identity"]?.text,
                          binding["ssh_image_identity"]?.text != nil else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
                    if let configuredImage {
                        guard binding["ssh_image_identity"]?.text == configuredImage,
                              params["configured_mutation_generation"]?.text != nil else {
                            throw CoreError("CONFIGURED_ENVIRONMENT_CHANGED")
                        }
                    }
                    let lease = try GuestMutationCoordinator.acquire(forDiskFileIdentity: disk)
                    configuredLease = lease
                    if configuredImage != nil,
                       try lease.generation() != params["configured_mutation_generation"]?.text {
                        throw CoreError("CONFIGURED_ENVIRONMENT_CHANGED", ["reason": .string("mutation_generation_changed")])
                    }
                }
            } else if method == "launch_game" {
                // Internal post-switch DX12 dispatch can lack the old host token.
                // Resolve the current signed/owned endpoint without reusing it.
                let binding = try Self.credentialTarget(params, context: context, includeGuest: false)
                guard configuredImage == nil, let disk = binding["disk_file_identity"]?.text,
                      binding["ssh_image_identity"]?.text != nil else {
                    throw CoreError("CREDENTIAL_SCOPE_CHANGED")
                }
                configuredLease = try GuestMutationCoordinator.acquire(forDiskFileIdentity: disk)
            }
            let session: GuestSession
            let state: [String: JSONValue]
            let plan: [String: JSONValue]
            do {
                (session, state, plan) = try LaunchService.connect(request, fx: fx, transport: transport,
                    configured: configuredImage != nil,
                    allowDXMT: configuredDXMT || (method == "launch_game" &&
                        params["requested_launch_graphics"]?.text == GraphicsMode.dx11.rawValue))
            } catch let failure as CoreError where failure.code == "SSH_AUTH_FAILED" && transport.passwordWasSent {
                // No Steam command, mapping or deployment has run yet. Only
                // this explicit challenge rejection qualifies for a safe retry.
                throw CoreError(failure.code, failure.details.merging(["reason": .string("password_rejected_before_operation")]) { _, new in new })
            }
            if let expected = params["credential_guest_boot"]?.text, expected != session.boot {
                let reason = method == "launch_game" ? ["reason": JSONValue.string("credential_guest_boot_changed_before_dispatch")] : [:]
                throw CoreError("CREDENTIAL_SCOPE_CHANGED", reason)
            }
            if ["start_steam", "launch_game"].contains(method), let gvproxy = LaunchResources.gvproxyBinary {
                _ = try GuestService.waitForUserSession(transport, boot: session.boot, context: context,
                                                        verifyEndpoint: {
                    try LaunchService.hostIdentity(fx: fx, gvproxy: gvproxy, transport: transport,
                                                   context: context, requireCDP: false, allowPublisherNetwork: true)
                }, requireIdle: method == "launch_game") {
                    emit("INFO", "Waiting for SteamOS login", ["graphics_stage": .string("WaitingForSteamOSLogin")])
                }
            }
            stageEmit("WaitingForGuest", "done")
            if transport.passwordWasSent {
                emit("INFO", "Guest identity verified", ["kind": .string("credential_status"),
                    "credential_kind": .string("ssh"), "status": .string("authenticated")])
            }
            let connected: [String: JSONValue] = {
                var value = host
                value["ssh_connected"] = .bool(true)
                value["guest_ready"] = .bool(true)
                value["guest_service"] = plan["service"] ?? .string("unknown")
                value["guest_boot"] = .string(session.boot)
                value["ssh_password_verified"] = .bool(transport.passwordWasSent)
                return value
            }()
            switch method {
            case "connect_fx":
                return connected
            case "start_steam":
                stageEmit("StartingSteam", "running")
                _ = try GuestService.verify(transport, session: session, context: context) {
                    try LaunchService.hostIdentity(fx: fx, gvproxy: LaunchResources.gvproxyBinary!, transport: transport, context: context, allowPublisherNetwork: true)
                }
                let result = try GuestService.steam(transport, session: session, context: context)
                let final = try GuestService.inspect(transport, context: context)
                guard final["service"]?.text == "running" else { throw CoreError("STEAM_START_FAILED") }
                var value = connected
                value["steam_running"] = .bool(true)
                value["steam_started"] = .bool(result["started"]?.boolean == true)
                return value
            case "launch_game":
                if configuredImage != nil {
                    guard let configuredTool, !configuredTool.isEmpty,
                          plan["graphics"]?.text == (configuredDXMT ? "dxmt" : "vulkan"),
                          let gvproxy = LaunchResources.gvproxyBinary else {
                        throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("configured_graphics_changed")])
                    }
                    let verifyHost = {
                        try LaunchService.hostIdentity(fx: fx, gvproxy: gvproxy, transport: transport,
                                                       context: context, requireCDP: false, allowPublisherNetwork: true)
                    }
                    stageEmit("StartingSteam", "running")
                    let ready = try GuestService.waitForSteamLogin(transport, session: session, context: context,
                                                                    verifyHost: verifyHost) { evidence in
                        emit("INFO", "Waiting for Steam sign-in", ["stage": .string("StartingSteam"), "status": .string("waiting"),
                                                                   "reason": .string(evidence.rawValue)])
                    }
                    guard ready == .ready else { throw CoreError("GAME_RUNNING") }
                    stageEmit("StartingSteam", "done")
                    _ = try GuestService.verify(transport, session: session, context: context,
                                                allowDXMT: configuredDXMT, hostIdentity: verifyHost)
                    let compatibility = try GuestService.compatibilityReport(transport, context: context)
                    let requested = params["requested_launch_tools"]?.array.compactMap(\.text)
                    guard compatibility["tool"]?.text == configuredTool,
                          requested?.contains(configuredTool) != false,
                          configuredDXMT || configuredTool == ProtonJERelease.version else {
                        throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("configured_tool_changed")])
                    }
                    if configuredDXMT, configuredTool == GuestService.protonJE,
                       try GraphicsModeService.thinJERequired(fx: fx, session: session, transport: transport, context: context) {
                        throw CoreError("CONFIGURED_ENVIRONMENT_CHANGED", ["reason": .string("managed_thin_je_required")])
                    }
                    if configuredTool == GuestService.protonFX {
                        // Provision only inside the idle, disk-bound graphics transaction.
                        if FXFGRuntime.usesUnifiedPackage(fx: fx) && (FXFGRuntime.requested ||
                            ["0.3.3-beta.1", "0.3.3-beta.2"].contains(compatibility["fx_version"]?.text ?? "")) {
                            throw CoreError("CONFIGURED_ENVIRONMENT_CHANGED", ["reason": .string("configured_tool_changed")])
                        }
                        try GraphicsModeService.verifyProtonFXLaunchLayer(fx, session: session,
                                                                           transport: transport, context: context)
                        guard try verifyHost() == session.identitySignature else { throw CoreError("TARGET_CHANGED") }
                    }
                    stageEmit("LaunchingGame", "running")
                    emit("INFO", "Dispatching configured game", FXFrameRateDispatch.event(
                        fx: fx, disk: context.verifiedSSHDiskFile, boot: session.boot,
                        renderer: session.plan["graphics"]?.text, tool: configuredTool, context: context))
                    let ticket = FXFGRuntime.ticket(fx: fx, tool: configuredTool, session: session,
                                                          transport: transport, context: context) { phase in
                        emit("INFO", "MetalFX activation", phase.fields)
                    }
                    defer { ticket?.disarm(transport) }
                    let dispatch = try GuestService.launchGame(transport, session: session, context: context, ticket: ticket)
                    stageEmit("WaitingForGame", "running")
                    let count = try GuestService.waitForGame(transport, attempts: 180, timeout: 240, context: context)
                    ticket?.monitorAfterDispatch(dispatch, gameCount: count, settings: transport.settings) {
                        emit("INFO", "MetalFX activation", $0.fields)
                    }
                    stageEmit("GameProcessDetected", "done")
                    var value = connected
                    value["game_process_detected"] = .bool(count > 0)
                    value["game_launch_command_succeeded"] = dispatch["started"] ?? .bool(false)
                    value["game_process_count"] = .number(Double(count))
                    value["configured_fast_path"] = .bool(true)
                    return value
                }
                var evidence = connected
                if let configuredLease, let disk = context.verifiedSSHDiskFile,
                   let generation = try? configuredLease.generation() {
                    evidence["guest_mutation_disk"] = .string(disk)
                    evidence["guest_mutation_generation"] = .string(generation)
                }
                return try launchGame(request, fx: fx, transport: transport, session: session, state: state,
                                      connected: evidence, context: context, emit: emit, stage: &stage,
                                      requestedTools: params["requested_launch_tools"]?.array.compactMap(\.text),
                                      requestedGraphics: params["requested_launch_graphics"]?.text)
            case "observe_launch":
                let current = try GuestService.state(transport, context: context)
                let count = current["game_count"]?.integer ?? 0
                return ["game_process_detected": .bool(count > 0),
                        "game_process_count": .number(Double(count)),
                        "steam_process_count": .number(Double(current["steam_count"]?.integer ?? 0)),
                        "main_menu": .string("unverified"), "single_player": .string("unverified"),
                        "eac": .string("unverified"), "multiplayer": .string("unverified")]
            default:
                break
            }
            stageEmit("ReadingGuest", "running")
            let environment = try guestEnvironment(transport, state: state, context: context)
            _ = try GuestService.verify(transport, session: session, context: context) {
                try LaunchService.hostIdentity(fx: fx, gvproxy: LaunchResources.gvproxyBinary!, transport: transport, context: context, allowPublisherNetwork: true)
            }
            var value = environment
            for (key, item) in connected { value[key] = item }
            if method == "inspect_guest" {
                return CoreRedaction.container(.object(value)).object
            }
            if method == "save_network_snapshot" {
                try DiagnosticsStore.append(["id": .string(UUID().uuidString), "kind": .string("snapshot"),
                                             "time": .string(CoreClock.stamp()), "data": .object(value)])
                return ["saved": .string(DiagnosticsStore.history.path), "snapshot": .object(value)]
            }
            return value
        } catch let error as CoreError {
            var details = error.details
            details["stage"] = details["stage"] ?? .string(stage)
            if details["reason"]?.text != "credential_host_binding_changed_before_dispatch" {
                emit("ERROR", error.code, ["stage": .string(stage), "status": .string("failed")])
            }
            // The caller can safely rebind this one pre-dispatch case. Only a
            // failed request after that bounded retry is rendered as a failure.
            throw CoreError(error.code, details)
        } catch {
            emit("ERROR", "launch step failed", ["stage": .string(stage), "status": .string("failed")])
            throw CoreError("GUEST_INSPECTION_FAILED", ["stage": .string(stage)])
        }
    }

    static func guestEnvironment(_ transport: SSHTransport, state: [String: JSONValue],
                                 context: CoreContext) throws -> [String: JSONValue] {
        let steam = try transport.run(#"""
S="$HOME/.local/share/Steam"
J="$S/compatibilitytools.d/proton-je-11.0-20261014-3"
os=$(uname -s) || os=unknown
arch=$(uname -m) || arch=unknown
sf=false; [ -d "$S" ] && sf=true
gm=false; [ -f "$S/steamapps/appmanifest_553850.acf" ] && gm=true
gd=false; [ -d "$S/steamapps/common/Helldivers 2" ] && gd=true
ge=false; [ -f "$S/steamapps/common/Helldivers 2/bin/helldivers2.exe" ] && ge=true
pf=false; [ -f "$J/proton" ] && pf=true
ff=false; [ -f "$S/steamapps/common/FEX-Emu/usr/bin/FEX" ] && ff=true
printf '{"guest_os":"%s","guest_arch":"%s","components":{"steam_files":%s,"game_manifest":%s,"game_directory":%s,"game_executable":%s,"proton_files":%s,"fex_files":%s}}\n' "$os" "$arch" "$sf" "$gm" "$gd" "$ge" "$pf" "$ff"
"""#, timeout: 20, context: context)
        guard steam.status == 0, let value = try? GuestService.parse(steam.stdout, expected: "GUEST_INSPECTION_FAILED") else {
            throw CoreError("GUEST_INSPECTION_FAILED")
        }
        var result = value
        result["steam_process_count"] = .number(Double(state["steam_count"]?.integer ?? 0))
        result["game_process_count"] = .number(Double(state["game_count"]?.integer ?? 0))
        result["steam_logged_on"] = state["steam_logged_on"] ?? .string("unverified")
        result["scope"] = .string("read_only_file_presence_and_processes")
        result["eac"] = .string("unverified")
        result["multiplayer"] = .string("unverified")
        result["main_menu"] = .string("unverified")
        return result
    }

    static func launchGame(_ request: LaunchRequest, fx: URL, transport: SSHTransport, session: GuestSession,
                           state: [String: JSONValue], connected: [String: JSONValue], context: CoreContext,
                           emit: @escaping (String, String, [String: JSONValue]) -> Void, stage: inout String,
                           requestedTools: [String]? = nil, requestedGraphics: String? = nil) throws -> [String: JSONValue] {
        func advance(_ name: String, _ status: String) {
            stage = name
            emit(status == "failed" ? "ERROR" : "INFO", name, ["stage": .string(name), "status": .string(status)])
        }
        advance("CheckingCompatibility", "running")
        if let count = state["game_count"]?.integer, count > 0 {
            var value = connected
            value["game_process_detected"] = .bool(true)
            value["game_process_count"] = .number(Double(count))
            value["main_menu"] = .string("unverified")
            value["single_player"] = .string("unverified")
            value["eac"] = .string("unverified")
            value["multiplayer"] = .string("unverified")
            return value
        }
        let backend = try SSHEnvironmentBackend(fx: fx, transport: transport, context: context, revision: ConfigurationService.read().revision)
        backend.expectedGuestBoot = session.boot
        let fexSnapshot = try backend.snapshot()
        try FEXWorkflow.requireCompatible(fexSnapshot)
        if let tool = fexSnapshot.values["tool"], !tool.isEmpty, tool != LaunchService.verifiedTool {
            emit("INFO", "compatibility_tool_preserved", ["configuration_action": .string("preserved_user_tool")])
        } else {
            try LaunchService.compatibility(state)
        }
        guard LaunchService.launchOptionsReady(fexSnapshot.values["launch"]) else {
            throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("steam_launch_options_action_required")])
        }
        if let apps = state["apps"]?.text, !apps.isEmpty, !apps.split(separator: " ").allSatisfy({ $0 == "553850" }) {
            throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("other_steam_game_running")])
        }
        // IPv6 is optional runtime configuration, never a launch prerequisite.
        emit("INFO", "ipv6_optional_no_startup_write", ["ipv6": state["ipv6"] ?? .null])
        advance("CheckingCompatibility", "done")
        advance("StartingSteam", "running")
        let steamResult = try GuestService.steam(transport, session: session, context: context)
        if steamResult["started"]?.boolean == true { emit("INFO", "Steam started once; not stopped by this app", [:]) }
        // Wait for Steam to finish network login before sending the launch request;
        // a reachable process is not a logged-in session.
        let ready = try GuestService.waitForSteamLogin(transport, session: session, context: context, seconds: 120,
                                                        verifyHost: backend.hostIdentity) { evidence in
            emit("INFO", "Waiting for Steam sign-in", ["stage": .string("StartingSteam"), "status": .string("waiting"),
                                                       "reason": .string(evidence.rawValue)])
        }
        if ready == .gameAlreadyRunning {
            let count = try GuestService.state(transport, context: context, includeComponentHashes: false)["game_count"]?.integer ?? 0
            guard count > 0 else { throw CoreError("GAME_START_FAILED", ["reason": .string("game_appeared_during_preparation")]) }
            var value = connected
            value["game_process_detected"] = .bool(true)
            value["game_process_count"] = .number(Double(count))
            value["main_menu"] = .string("unverified")
            value["single_player"] = .string("unverified")
            value["eac"] = .string("unverified")
            value["multiplayer"] = .string("unverified")
            return value
        }
        advance("StartingSteam", "done")
        advance("LaunchingGame", "running")
        let before = try GuestService.state(transport, context: context, includeComponentHashes: false)
        guard (before["game_count"]?.integer ?? 0) == 0 else {
            throw CoreError("GAME_START_FAILED", ["reason": .string("game_appeared_during_preparation")])
        }
        let dispatchIdentity = try backend.hostIdentity()
        var dispatchSnapshot = fexSnapshot
        try FEXWorkflow.observe(backend, snapshot: &dispatchSnapshot)
        guard try backend.hostIdentity() == dispatchIdentity else { throw CoreError("TARGET_CHANGED") }
        try FEXWorkflow.requireCompatible(dispatchSnapshot)
        guard dispatchSnapshot.facts["fex_fingerprint"] == fexSnapshot.facts["fex_fingerprint"] else { throw CoreError("FEX_CHANGED") }
        // Steam sign-in may have refreshed the effective mapping. Confirm the
        // captured choice at the dispatch boundary rather than silently using it.
        var verifiedTool: String?
        if let requestedTools {
            let actual = try GuestService.compatibilityReport(transport, context: context)["tool"]?.text
            guard let actual, requestedTools.contains(actual),
                  requestedGraphics != GraphicsMode.dx12.rawValue || actual == ProtonJERelease.version else {
                throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("requested_launch_tool_changed")])
            }
            verifiedTool = actual
        }
        if requestedGraphics == GraphicsMode.dx11.rawValue, fexSnapshot.values["tool"] == GuestService.protonJE,
           try GraphicsModeService.thinJERequired(fx: fx, session: session, transport: transport, context: context) {
            throw CoreError("CONFIGURED_ENVIRONMENT_CHANGED", ["reason": .string("managed_thin_je_required")])
        }
        if let requestedGraphics,
           session.plan["graphics"]?.text != (requestedGraphics == GraphicsMode.dx11.rawValue ? "dxmt" : "vulkan") {
            throw CoreError("COMPATIBILITY_CHECK_FAILED", ["reason": .string("configured_graphics_changed")])
        }
        emit("INFO", "Dispatching game", FXFrameRateDispatch.event(
            fx: fx, disk: context.verifiedSSHDiskFile, boot: session.boot,
            renderer: session.plan["graphics"]?.text, tool: verifiedTool, context: context))
        let ticket = FXFGRuntime.ticket(fx: fx, tool: verifiedTool, session: session,
                                              transport: transport, context: context) { phase in
            emit("INFO", "MetalFX activation", phase.fields)
        }
        defer { ticket?.disarm(transport) }
        let launch = try GuestService.launchGame(transport, session: session, context: context, ticket: ticket)
        emit("INFO", "Game launch request", ["kind": .string("launch_request"),
                                                "command_succeeded": .bool(launch["started"]?.boolean == true)])
        advance("LaunchingGame", "done")
        advance("WaitingForGame", "running")
        let count = try GuestService.waitForGame(transport, attempts: 300, timeout: 150, context: context) {
            emit("INFO", "Waiting for game process", ["stage": .string("WaitingForGame"), "status": .string("waiting")])
        }
        ticket?.monitorAfterDispatch(launch, gameCount: count, settings: transport.settings) {
            emit("INFO", "MetalFX activation", $0.fields)
        }
        advance("WaitingForGame", "done")
        var value = connected
        value["game_launch_command_succeeded"] = .bool(launch["started"]?.boolean == true)
        if let verifiedTool { value["tool"] = .string(verifiedTool) }
        value["game_process_detected"] = .bool(true)
        value["game_process_count"] = .number(Double(count))
        value["main_menu"] = .string("unverified")
        value["single_player"] = .string("unverified")
        value["multiplayer"] = .string("not_requested")
        value["eac"] = .string("unverified")
        advance("GameProcessDetected", "done")
        return value
    }

    static func catalog() -> [String: JSONValue] {
        ["languages": .array(NativeLanguageCodes.all.map { .object(["code": .string($0), "name": .string($0)]) }),
         "operations": .array(operations.map { operation in
             .object(["method": .string(operation.method), "scope": .string(operation.scope),
                      "confirmation": .bool(operation.confirmation), "external_effects": .bool(operation.external)])
         }),
         "help": .object([:]), "help_scope": .string("native_localization_catalogs"),
         "automatic_install": .bool(false), "runtime": .string("swift_native_core")]
    }
}


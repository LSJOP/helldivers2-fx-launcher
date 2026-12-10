import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var state: AppState
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            TacticalPageHeader(title: state.t("ui.308"))
            TacticalPanel(number: "1", title: state.t("ui.166"), symbol: "slider.horizontal.3") {
                Picker(state.t("ui.170"), selection: $state.languageCode) {
                    ForEach(NativeLocalization.languages, id: \.0) { code, title in Text(title).tag(code) }
                }.tacticalMenuPicker().accessibilityIdentifier("settings.language")
                Picker(state.t("ui.020"), selection: $state.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { item in Text(item.title(state.languageCode)).tag(item) }
                }.tacticalMenuPicker().accessibilityIdentifier("settings.appearance")
                Text(UpdateString.languageRestart.text(state.languageCode))
                    .font(TacticalTypography.caption).foregroundStyle(.secondary)
                TacticalDivider()
                Toggle(state.t("ui.audio.enabled"), isOn: Binding(
                    get: { state.interfaceSounds }, set: state.setInterfaceSounds))
                    .tacticalSwitch().accessibilityIdentifier("settings.interfaceSounds")
                HStack(spacing: 10) {
                    Slider(value: Binding(get: { state.interfaceVolume }, set: state.setInterfaceVolume),
                           in: 0...1, step: 0.01, onEditingChanged: { if !$0 { state.commitInterfaceVolume() } }) {
                        Text(state.t("ui.audio.volume"))
                    }
                    Text(state.interfaceVolume, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit().accessibilityHidden(true)
                }
                .disabled(!state.interfaceSounds)
                .accessibilityIdentifier("settings.interfaceVolume")
            }
            ConnectionSettingsView(state: state, credentials: state.credentials, tasks: state.tasks)
            SoftwareUpdateView(manager: state.updates, language: state.languageCode,
                               protonFXVersion: state.protonFXVersionText, protonFXStatus: state.protonFXUpdateStatus,
                               checkProtonFX: { state.checkProtonFXUpdate(force: true) })
            ConfigurationBackupView(state: state)
            BuildIdentityView(state: state)

        }
    }
}

// One native operation surface; all execution is delegated to AppState/NativeCoreService.
struct LegacyOperationsView: View {
    @ObservedObject var state: AppState
    let scope: String
    @ObservedObject private var tasks: TaskManager
    init(state: AppState, scope: String) {
        self.state = state; self.scope = scope; self.tasks = state.tasks
    }
    private var title: String {
        switch scope {
        case "environment": return state.t("ui.194")
        case "fx": return state.t("ui.119")
        case "logs": return state.t("ui.096")
        default: return state.t("ui.008")
        }
    }
    var body: some View {
        TacticalPanel(number: "+", title: title, symbol: "slider.horizontal.3") {
            if scope == "settings" {
                TacticalInfoRow(title: state.t("ui.226"), value: state.t("ui.249"))
                TacticalInfoRow(title: state.t("ui.073"), value: state.t("ui.233"))
            }
            if state.rows("get_legacy_catalog", "operations").isEmpty {
                Text(state.t("ui.265"))
            }
            Text(state.t("ui.001"))
                .font(TacticalTypography.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(state.rows("get_legacy_catalog", "operations").filter { $0["scope"]?.text == scope && !(["check_updates", "test_guest_sudo", "observe_launch"] + GUIAction.allCases.map(\.rawValue)).contains($0["method"]?.text ?? "") }, id: \.operationID) { row in
                    let method = row["method"]?.text ?? ""
                    let requiresConsent = row["confirmation"]?.boolean == true
                    TacticalButton(title: operationTitle(method, state), symbol: requiresConsent ? "lock" : "doc.text.magnifyingglass",
                                   disabledReason: tasks.busy ? state.t("ui.016") : nil) {
                        state.operationSelection = NativeOperation(method: method)
                    }
                    .help(tasks.busy ? state.t("ui.016") : requiresConsent ? state.t("ui.222") : state.t("ui.223"))
                }
            }
        }
    }
}

private extension Dictionary where Key == String, Value == JSONValue {
    var operationID: String { self["method"]?.text ?? "unknown" }
}

@MainActor private func operationTitle(_ method: String, _ state: AppState) -> String {
    let titles: [String: String] = [
        "read_configuration": "ui.244",
        "save_configuration": "ui.234",
        "inspect_legacy_runtime": "ui.161",
        "inspect_network": "ui.160",
        "test_network": "ui.278",
        "test_ssh": "ui.329",
        "test_guest_sudo": "ui.378",
        "restore_guest_ipv6": "ui.session.restoreIPv6",
        "list_guest_ipv6_backups": "ui.session.backups",
        "connect_fx": "ui.076",
        "inspect_guest_environment": "ui.159",
        "check_fx_state": "ui.048",
        "start_fx": "ui.316",
        "start_steam": "ui.317",
        "inspect_guest": "ui.158",
        "launch_game": "ui.176",
        "preflight_launch": "ui.253",
        "apply_performance": "ui.022",
        "read_performance": "ui.246",
        "apply_network_profile": "ui.024",
        "restore_network_profile": "ui.274",
        "toggle_network_check": "ui.361",
        "save_network_snapshot": "ui.295",
        "record_match": "ui.261",
        "read_network_history": "ui.245",
        "export_network_report": "ui.114",
        "export_environment_report": "ui.113",
        "check_updates": "ui.052",
        "get_legacy_catalog": "ui.150"]
    return titles[method].map { state.t($0) } ?? method
}

struct LegacyOperationSheet: View {
    @ObservedObject var state: AppState
    let operation: String
    @ObservedObject private var tasks: TaskManager
    init(state: AppState, operation: String) {
        self.state = state; self.operation = operation
        self._tasks = ObservedObject(wrappedValue: state.tasks)
    }
    @Environment(\.dismiss) private var dismiss
    @State private var configuration = "{}"
    @State private var revision = ""
    @State private var approved: [JSONValue] = []
    @State private var matchResult = "success"
    @State private var note = ""
    @State private var channel = "preview"
    @State private var inputError = false
    private var needsRoot: Bool { ["connect_fx","inspect_guest_environment","check_fx_state","start_fx","start_steam","inspect_legacy_runtime","test_ssh","test_guest_sudo","restore_guest_ipv6","inspect_guest","launch_game","preflight_launch","observe_launch","apply_performance","save_network_snapshot"].contains(operation) }
    private var needsConsent: Bool {
        state.rows("get_legacy_catalog", "operations").first { $0["method"]?.text == operation }?["confirmation"]?.boolean ?? true
    }
    private var disabledReason: String? {
        if tasks.busy { return state.t("ui.014") }
        if operation == "launch_game" && state.fxSelection.selected == nil { return state.t("ui.fx.choose") }
        if needsRoot && state.fxSelection.selected == nil { return state.t("ui.fx.choose") }
        if operation == "launch_game" && state.targetInspection["archive_files_match"]?.boolean == false { return state.t("ui.178") }
        return nil
    }
    private var effect: String {
        switch GUIAction(rawValue: operation) {
        case .connect: return state.t("ui.162")
        case .inspect: return state.t("ui.251")
        case .fxState: return state.t("ui.248")
        case .startFX: return state.t("ui.318")
        case .steam: return state.t("ui.078")
        default: return state.t("ui.252")
        }
    }
    private var jsonResult: String { pretty(.object(state.operationResult)) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(operationTitle(operation, state)).font(TacticalTypography.page)
                TacticalWarningBanner(text: effect)
                if operation == "restore_guest_ipv6" {
                    Text(state.guestRestorePath).font(TacticalTypography.log).textSelection(.enabled)
                }
                if operation == "apply_network_profile" {
                    TacticalWarningBanner(text: state.t("ui.342"))
                }
                if needsRoot { RuntimeTargetPanel(state: state, tasks: tasks) }
                if operation == "launch_game" {
                    DisclosureGroup(state.t("ui.ux.details")) {
                        TacticalButton(title: state.t("ui.279"), symbol: "checklist") { state.runOperation("preflight_launch") }
                            .disabled(tasks.busy || state.fxSelection.selected == nil)
                        Text(state.t("ui.195")).font(TacticalTypography.caption)
                    }
                }
                if operation == "save_configuration" {
                    Text(state.operationResult["target"]?.text ?? state.t("ui.247")).textSelection(.enabled)
                    TacticalButton(title: state.t("ui.266"), symbol: "arrow.clockwise") { state.runOperation("read_configuration") }
                    TextEditor(text: $configuration).tacticalHiddenScrollIndicators().font(TacticalTypography.log).frame(minHeight: 220)
                    Text(state.t("ui.106"))
                        .font(TacticalTypography.caption)
                }
                if operation == "record_match" {
                    Picker(state.t("ui.007"), selection: $matchResult) {
                        Text(state.t("ui.326")).tag("success")
                        Text(state.t("ui.360")).tag("timeout")
                        Text(state.t("ui.099")).tag("disconnect")
                    }.tacticalMenuPicker()
                    TextField(state.t("ui.218"), text: $note)
                }
                if operation == "check_updates" {
                    Picker(state.t("ui.047"), selection: $channel) {
                        Text(state.t("ui.232")).tag("preview"); Text(state.t("ui.314")).tag("stable")
                    }.tacticalMenuPicker()
                }
                if operation == "test_ssh" {
                    SSHDiagnosisView(state: state)
                }
                if let error = state.operationError, AppState.credentialErrorCodes.contains(error.code) {
                    CredentialSettingsLink(state: state, error: error)
                } else if let error = state.operationError {
                    TacticalWarningBanner(text: error.message(state.languageCode), isError: true)
                    if let change = error.details["change"] {
                        Text(pretty(change)).font(TacticalTypography.log).textSelection(.enabled)
                        TacticalButton(title: state.t("ui.025"), symbol: "checkmark.shield") {
                            approved.append(change); run()
                        }.disabled(tasks.busy)
                    }
                }
                if inputError { TacticalWarningBanner(text: state.t("ui.072"), isError: true) }
                if let record = state.guiRecords[operation] {
                    TacticalInfoRow(title: state.t("ui.109"), value: record.status == .running ? state.t("ui.281") : record.status == .succeeded ? state.t("ui.071") : record.status == .cancelled ? state.t("ui.039") : record.status == .timedOut ? state.t("ui.359") : state.t("ui.125"))
                }
                DisclosureGroup(state.t("ui.094")) {
                    if !state.operationResult.isEmpty { Text(jsonResult).font(TacticalTypography.log).textSelection(.enabled) }
                    if let error = state.operationError { Text(error.code + " · " + pretty(.object(error.details))).font(TacticalTypography.log).textSelection(.enabled) }
                    ForEach(Array(state.operationEvents.enumerated()), id: \.offset) { _, event in
                        HStack { Text(event["level"]?.text ?? "INFO"); Text(event["message"]?.text ?? ""); Text(event["status"]?.text ?? "") }.font(TacticalTypography.log)
                    }
                }


            }.padding(24)
        }
        .tacticalHiddenScrollIndicators()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                TacticalDivider()
                if let disabledReason { Text(disabledReason).font(TacticalTypography.caption).foregroundStyle(.secondary) }
                HStack {
                    TacticalButton(title: tasks.busy ? state.t("ui.282") : operation == "launch_game" ? state.t("ui.176") : state.t("ui.280"), symbol: "play.fill", primary: true, loading: tasks.busy, disabledReason: disabledReason) { run() }
                    if tasks.busy { Button(state.t("ui.038")) { state.tasks.cancel() } }
                    Spacer(minLength: 8)
                    Button(state.t("ui.069")) { dismiss() }.disabled(tasks.busy)
                }
            }.padding(16).background(.background)
        }
        .frame(minWidth: 620, idealWidth: 750, minHeight: 550, idealHeight: 700)
            .interactiveDismissDisabled(tasks.busy)
            .onReceive(state.$operationResult) { result in
                if let value = result["configuration"], let current = result["revision"]?.text {
                    configuration = pretty(value); revision = current
                }
            }
            .task {
                if operation == "save_configuration" { state.runOperation("read_configuration") }
            }
    }
    private func pretty(_ value: JSONValue) -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? String(data: encoder.encode(value), encoding: .utf8)) ?? "{}"
    }
    private func run() {
        inputError = false
        var params: [String: JSONValue] = [:]
        if needsConsent { params["confirmed"] = .bool(true) }
        params["approved_changes"] = .array(approved)
        if operation == "restore_guest_ipv6" { params["backup_path"] = .string(state.guestRestorePath) }
        if operation == "save_configuration" {
            guard !revision.isEmpty, let data = configuration.data(using: .utf8), let value = try? JSONDecoder().decode(JSONValue.self, from: data), case .object = value else { inputError = true; return }
            params["configuration"] = value; params["expected_revision"] = .string(revision)
        }
        if operation == "record_match" { params["match_result"] = .string(matchResult); params["note"] = .string(note) }
        if operation == "check_updates" { params["channel"] = .string(channel) }
        state.runOperation(operation, params: params)
    }
}


private struct ConfigurationBackupView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var tasks: TaskManager
    init(state: AppState) { self.state = state; self._tasks = ObservedObject(wrappedValue: state.tasks) }
    private var backups: [[String: JSONValue]] { state.operationResult["backups"]?.array.map(\.object) ?? [] }
    var body: some View {
        TacticalPanel(number: "4", title: state.t("ui.native.backup"), symbol: "externaldrive") {
            Text(state.t("ui.native.backupHelp")).font(TacticalTypography.caption).foregroundStyle(.secondary)
            TacticalActionRow {
                TacticalButton(title: state.t("ui.native.backupCreate"), symbol: "plus", disabledReason: tasks.busy ? state.t("ui.016") : nil) {
                    state.runOperation("backup_configuration", params: ["note": .string("manual"), "confirmed": .bool(true)])
                }
                TacticalButton(title: state.t("ui.262"), symbol: "arrow.clockwise", disabledReason: tasks.busy ? state.t("ui.016") : nil) {
                    state.runOperation("list_configuration_backups")
                }
            }
            if let path = state.operationResult["path"]?.text {
                TacticalInfoRow(title: state.t("ui.native.backupDone"), value: URL(fileURLWithPath: path).lastPathComponent)
            }
            if let revision = state.operationResult["revision"]?.text, state.operationResult["restored"]?.boolean == true {
                TacticalInfoRow(title: state.t("ui.native.restoreDone"), value: String(revision.prefix(12)))
            }
            if !backups.isEmpty {
                ForEach(backups, id: \.selfName) { row in
                    HStack {
                        Text(row["name"]?.text ?? "—").font(TacticalTypography.log).lineLimit(1)
                        Spacer(minLength: 8)
                        TacticalButton(title: state.t("ui.native.backupRestore"), symbol: "arrow.uturn.backward",
                                       disabledReason: tasks.busy ? state.t("ui.016") : nil) {
                            if let path = row["path"]?.text {
                                state.runOperation("restore_configuration", params: ["backup_path": .string(path), "confirmed": .bool(true)])
                            }
                        }
                    }
                }
            } else {
                Text(state.t("ui.native.backupNone")).font(TacticalTypography.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private extension Dictionary where Key == String, Value == JSONValue {
    var selfName: String { self["name"]?.text ?? "backup" }
}

/// Read only signed bundle resources, never the development checkout.
struct BuildIdentityView: View {
    @ObservedObject var state: AppState
    private var metadata: [String: JSONValue] {
        guard let url = Bundle.main.url(forResource: "BuildMetadata", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let result = try? JSONDecoder().decode([String: JSONValue].self, from: data) else { return [:] }
        return result
    }
    private var rows: [(String, String)] {
        let info = Bundle.main.infoDictionary ?? [:]
        let unknown = state.t("ui.368")
        return [("ui.build.version", LauncherDistribution.version ?? unknown),
                ("ui.build.number", info["CFBundleVersion"] as? String ?? unknown),
                ("ui.build.commit", (metadata["commit"]?.text ?? unknown) + (metadata["source_dirty"]?.boolean == true ? " (DIRTY)" : "")),
                ("ui.build.time", metadata["built_at"]?.text ?? unknown),
                ("ui.build.core", metadata["core_version"]?.text ?? unknown),
                ("ui.build.path", Bundle.main.bundleURL.path)]
    }
    var body: some View {
        TacticalPanel(number: "5", title: state.t("ui.build.about"), symbol: "info.circle") {
            Text(LauncherDistribution.name(state.t("ui.brand.name"))).font(TacticalTypography.body.weight(.semibold))
            ForEach(rows.prefix(2), id: \.0) { row in
                TacticalInfoRow(title: state.t(row.0), value: row.1)
            }
            TacticalDivider()
            TacticalInfoRow(title: state.t("ui.integrated.047"), value: LauncherDistribution.isBeta ? "Beta" : "Stable")
            TacticalInfoRow(title: "Proton-FX", value: state.protonFXVersionText)
            if let version = LauncherDistribution.version,
               ["1.6.0-beta.9", "1.6.0-beta.10", "1.6.1-beta.1"].contains(version),
               let summary = LauncherUpdateHighlights.installed(version, language: state.languageCode).first {
                Text(summary).font(TacticalTypography.caption).foregroundStyle(.secondary)
            }
            let repository = URL(string: "https://github.com/LSJOP/helldivers2-fx-launcher")!
            TacticalLink(title: repository.absoluteString, destination: repository)
                .contextMenu {
                    Button(state.t("ui.build.copyLink")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(repository.absoluteString, forType: .string)
                    }
                }
            TacticalLink(title: "Proton-FX · GitHub", destination: URL(string: "https://github.com/LSJOP/Proton-FX")!)
            TacticalLink(title: "IP Geolocation by DB-IP", destination: URL(string: "https://db-ip.com")!)
            Text(state.t("ui.art.creditTitle")).font(TacticalTypography.body.weight(.semibold))
            Text(verbatim: "MOTR7").font(TacticalTypography.body.weight(.semibold))
            TacticalButton(title: state.t("ui.build.copy"), symbol: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(rows.map { state.t($0.0) + ": " + $0.1 }.joined(separator: "\n"), forType: .string)
            }
        }
    }
}

struct SSHDiagnosisView: View {
    @ObservedObject var state: AppState
    private var facts: [String: JSONValue] {
        if !state.operationResult.isEmpty { return state.operationResult }
        if let error = state.operationError { return error.details }
        return state.operationEvents.last ?? [:]
    }
    private func value(_ field: String) -> String {
        let itemValue = ["host", "port", "username"].contains(field) ? state.sshConnectionTarget[field] ?? facts[field] : facts[field]
        guard let item = itemValue else { return state.t("ui.368") }
        if let text = item.text {
            if let stage = LaunchStage(rawValue: text) { return stage.title(state.languageCode) }
            let keys = ["unverified": "ui.368", "negotiated": "ui.241", "authenticated": "ui.241", "verified": "ui.241",
                        "Complete": "ui.071", "CheckingSSHPort": "ui.ssh.reachable", "AuthenticatingSSH": "ui.ssh.auth",
                        "VerifyingGuestIdentity": "ui.ssh.identity", "NegotiatingSSH": "ui.ssh.protocol"]
            return keys[text].map { state.t($0) } ?? text
        }
        if let number = item.integer { return String(number) }
        if let flag = item.boolean { return state.t(flag ? "ui.241" : "ui.242") }
        return state.t("ui.368")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(state.t("ui.ssh.scope")).font(TacticalTypography.caption)
            ForEach([("ui.ssh.fx", "fx_host_running"), ("ui.ssh.host", "host"),
                     ("ui.ssh.port", "port"), ("ui.ssh.user", "username"),
                     ("ui.ssh.reachable", "port_reachable"), ("ui.ssh.protocol", "protocol"),
                     ("ui.ssh.auth", "authentication"), ("ui.ssh.identity", "guest_identity"),
                     ("ui.ssh.stage", "stage")], id: \.0) { row in
                TacticalInfoRow(title: state.t(row.0), value: value(row.1))
            }
        }
    }
}

private struct ConnectionSettingsView: View {
    @ObservedObject var state: AppState
    @ObservedObject var credentials: SessionCredentialManager
    @ObservedObject var tasks: TaskManager
    @State private var host = ""
    @State private var port = ""
    @State private var username = ""
    @State private var password = ""
    @State private var passphrase = ""

    private var current: [String: JSONValue] {
        state.sshConfiguration["configuration"]?.object["ssh"]?.object ?? ConfigurationService.sshDefaults
    }
    private var revision: String? { state.sshConfiguration["revision"]?.text }
    private var patch: [String: JSONValue]? {
        try? ConfigurationService.connectionPatch(host: host, port: port, username: username, current: current)
    }
    private var automatic: Bool { credentials.mode == .automatic }

    var body: some View {
        TacticalPanel(number: "2", title: state.t("ui.ssh.settings"), symbol: "network") {
            Picker(state.t("ui.credentials.mode"), selection: Binding(get: { credentials.mode }, set: { state.setCredentialMode($0) })) {
                ForEach(CredentialMode.allCases, id: \.self) { mode in
                    Text(state.t(mode.titleKey)).tag(mode)
                }
            }.tacticalMenuPicker().accessibilityIdentifier("settings.credential-mode")
            TacticalInfoRow(title: state.t("ui.credentials.disk"), value: state.credentialDisk.map {
                URL(fileURLWithPath: $0).lastPathComponent
            } ?? state.t("ui.368"))
            statusRow(state.t("ui.144"), status: state.credentialConnectionStatus, key: state.credentialConnectionStatusKey)
            statusRow(state.t("ui.credentials.sudo"), status: state.credentialSudoStatus, key: state.credentialSudoStatusKey)
            if !automatic { manualFields }
            TacticalActionRow {
                if automatic {
                    TacticalButton(title: state.t("ui.credentials.reload"), symbol: "arrow.clockwise") {
                        state.reloadOfficialCredential()
                    }.disabled(state.fxSelection.selected == nil)
                } else {
                    TacticalButton(title: state.t("ui.ssh.settingsSave"), symbol: "checkmark") {
                        guard let patch, let revision else { return }
                        state.saveConnectionSettings(patch, revision: revision, password: password, passphrase: passphrase)
                    }.disabled(revision == nil || patch == nil ||
                               (patch?.isEmpty == true && password.isEmpty && passphrase.isEmpty))
                }
                TacticalButton(title: state.t("ui.ssh.test"), symbol: "network") {
                    state.connectCredential("", keyPassphrase: "")
                }.disabled(state.fxSelection.selected == nil || (!automatic && patch?.isEmpty != true))
            }
            if credentials.storageIssue {
                TacticalWarningBanner(text: state.t("ui.credentials.storageIssue"), isError: true)
            }
            if let error = state.credentialConnectionError ?? state.credentialIssue {
                TacticalWarningBanner(text: error.code == "FX_SSH_DISABLED" ? state.t("ui.credentials.fxDisabled") : error.message(state.languageCode),
                                      isError: state.credentialConnectionStatus == "failed" || state.credentialSudoStatus == "failed")
            }
        }
        .disabled(tasks.busy)
        .task(id: credentials.mode) {
            if !automatic && !tasks.busy && revision == nil { state.runOperation("read_configuration") }
        }
        .onChange(of: revision) { _ in host = ""; port = ""; username = "" }
        .onChange(of: state.credentialConnectionStatus) { status in
            if status == "connected" && credentials.saved.contains(.ssh) { clearSecretFields() }
        }
        .onChange(of: credentials.mode) { _ in clearSecretFields() }
        .onChange(of: state.runtimeRoot) { _ in clearSecretFields() }
    }

    private func statusRow(_ title: String, status: String, key: String) -> some View {
        LabeledContent(title) {
            Label(state.t(key), systemImage: "circle.fill")
                .foregroundStyle(status == "connected" ? Color.green : status == "failed" ? Color.red : Color.secondary)
                .labelStyle(.titleAndIcon)
        }
    }

    private var manualFields: some View {
        Group {
            LabeledContent(state.t("ui.ssh.host")) {
                TextField(current["host"]?.text ?? "", text: $host).accessibilityIdentifier("settings.ssh.host")
            }
            LabeledContent(state.t("ui.ssh.port")) {
                TextField(current["port"]?.integer.map(String.init) ?? "", text: $port).accessibilityIdentifier("settings.ssh.port")
            }
            LabeledContent(state.t("ui.ssh.user")) {
                TextField(current["username"]?.text ?? "", text: $username).accessibilityIdentifier("settings.ssh.user")
            }
            SecureField(state.t(credentials.saved.contains(.ssh) ? "ui.credentials.savedPlaceholder" : "ui.credentials.passwordPlaceholder"), text: $password)
                .accessibilityIdentifier("settings.manual-password")
            if current["auth"]?.text == "key" { SecureField(state.t("ui.168"), text: $passphrase) }
            if revision != nil && patch == nil { TacticalWarningBanner(text: state.t("ui.ssh.settingsInvalid"), isError: true) }
            if credentials.saved.contains(.ssh) {
                Button(state.t("ui.credentials.clear")) { state.clearCurrentCredentials(); clearSecretFields() }
                    .disabled(state.fxSelection.selected == nil)
            }
            if let error = state.operationError, error.method == "read_configuration" {
                TacticalWarningBanner(text: error.message(state.languageCode), isError: true)
                Button(state.t("ui.266")) { state.runOperation("read_configuration") }
            }
        }
    }

    private func clearSecretFields() { password = ""; passphrase = "" }
}

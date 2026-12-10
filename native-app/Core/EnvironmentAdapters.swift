import Foundation
import Darwin

/// Lossless, bounded Valve KeyValues editor. Reject duplicate keys and unsupported syntax.
/// Writes are offline only: Steam must be closed, and files are backed up and CAS-guarded.
struct SteamVDF {
    struct Token { var text: String; var range: Range<String.Index>; var quoted: Bool }
    let source: String
    let tokens: [Token]
    init(_ source: String) throws {
        guard source.utf8.count <= CoreLimits.maxSmallFile else { throw CoreError("OUTPUT_LIMIT") }
        self.source = source
        var result: [Token] = [], i = source.startIndex
        while i < source.endIndex {
            if source[i].isWhitespace { i = source.index(after: i); continue }
            if source[i...].hasPrefix("//") { i = source[i...].firstIndex(of: "\n") ?? source.endIndex; continue }
            let start = i, ch = source[i]; i = source.index(after: i)
            if ch == "{" || ch == "}" { result.append(.init(text: String(ch), range: start..<i, quoted: false)); continue }
            guard ch == "\"" else { throw CoreError("VDF_CONFLICT") }
            var text = "", closed = false
            while i < source.endIndex {
                let c = source[i]; i = source.index(after: i)
                if c == "\"" { closed = true; break }
                if c == "\\" {
                    guard i < source.endIndex, ["\\", "\""].contains(source[i]) else { throw CoreError("VDF_CONFLICT") }
                    text.append(source[i]); i = source.index(after: i)
                } else { text.append(c) }
            }
            guard closed else { throw CoreError("VDF_CONFLICT") }
            result.append(.init(text: text, range: start..<i, quoted: true))
        }
        tokens = result
        _ = try fields() // Validate nesting/duplicates before any edit.
    }
    struct Field { let path: [String]; let value: Token?; let end: String.Index? }
    func fields() throws -> [Field] {
        var i = 0, result: [Field] = []
        func parse(_ path: [String], depth: Int) throws {
            guard depth < 32 else { throw CoreError("VDF_CONFLICT") }
            var seen = Set<String>()
            while i < tokens.count && tokens[i].text != "}" {
                let key = tokens[i]; i += 1
                guard key.quoted, seen.insert(key.text.lowercased()).inserted, i < tokens.count else { throw CoreError("VDF_CONFLICT") }
                let full = path + [key.text.lowercased()]
                if !tokens[i].quoted && tokens[i].text == "{" {
                    i += 1; try parse(full, depth: depth + 1)
                    guard i < tokens.count, tokens[i].text == "}", !tokens[i].quoted else { throw CoreError("VDF_CONFLICT") }
                    result.append(.init(path: full, value: nil, end: tokens[i].range.lowerBound)); i += 1
                } else {
                    guard tokens[i].quoted else { throw CoreError("VDF_CONFLICT") }
                    result.append(.init(path: full, value: tokens[i], end: nil)); i += 1
                }
            }
        }
        try parse([], depth: 0)
        guard i == tokens.count else { throw CoreError("VDF_CONFLICT") }
        return result
    }
    func value(_ path: [String]) throws -> String? { try fields().first { $0.path == path.map { $0.lowercased() } }?.value?.text }
    func steamLibraryRoots() throws -> [String] {
        let roots = try fields().compactMap { field -> String? in
            guard field.path.count == 3, field.path[0] == "libraryfolders",
                  Int(field.path[1]) != nil, field.path[2] == "path" else { return nil }
            return field.value?.text
        }
        guard roots.count <= 32 else { throw CoreError("OUTPUT_LIMIT") }
        return Array(Set(roots)).sorted()
    }
    func mostRecentSteamAccountID() throws -> String? {
        let users = try fields().compactMap { field -> UInt64? in
            guard field.path.count == 3, field.path[0] == "users", field.path[2] == "mostrecent",
                  field.value?.text == "1", let steamID = UInt64(field.path[1]) else { return nil }
            return steamID
        }
        guard users.count <= 1 else { throw CoreError("VDF_CONFLICT") }
        return users.first.map { String(UInt32(truncatingIfNeeded: $0)) }
    }
    static func quote(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
    func setting(_ path: [String], value: String) throws -> String {
        guard !path.isEmpty, !value.contains("\n"), !value.contains("\r") else { throw CoreError("VDF_CONFLICT") }
        let all = try fields(), target = path.map { $0.lowercased() }
        if let token = all.first(where: { $0.path == target })?.value {
            var changed = source; changed.replaceSubrange(token.range, with: Self.quote(value)); return changed
        }
        guard let end = all.first(where: { $0.path == Array(target.dropLast()) })?.end else { throw CoreError("VDF_CONFLICT") }
        var changed = source; changed.insert(contentsOf: "\n\t" + Self.quote(path.last!) + "\t" + Self.quote(value) + "\n", at: end)
        return changed
    }
    func removing(_ path: [String]) throws -> String {
        guard let token = try fields().first(where: { $0.path == path.map { $0.lowercased() } })?.value,
              let i = tokens.firstIndex(where: { $0.range == token.range }), i > 0 else { return source }
        var changed = source; changed.removeSubrange(tokens[i-1].range.lowerBound..<token.range.upperBound); return changed
    }
    static let launchPath = ["userlocalconfigstore", "software", "valve", "steam", "apps", "553850", "launchoptions"]
    static let toolPath = ["installconfigstore", "software", "valve", "steam", "compattoolmapping", "553850", "name"]
}

/// Resolve AppID 4183110 from Steam's registered libraries. The historical
/// compatibility baseline remains a gate until another Valve build is qualified.
enum SteamRuntime4 {
    static let missing = "FEX_LOCAL_RUNTIME_MISSING"
    static let unverified = "STEAM_RUNTIME_INCOMPATIBLE"

    struct Observation {
        let phase: String
        var path: String? = nil
        var build: String? = nil
        var version: String? = nil
    }

    static func observe(_ backend: SSHEnvironmentBackend, snapshot: DeploymentSnapshot) throws -> Observation {
        let identity = try backend.hostIdentity()
        let home = snapshot.facts["home"] ?? ""
        guard home.hasPrefix("/"), !home.contains("\n") else { throw CoreError("TARGET_CHANGED") }
        var roots = [home + "/.local/share/Steam", home + "/.steam/root"]
        if let raw = snapshot.facts["libraryfolders_data"], let bytes = Data(base64Encoded: raw),
           let vdf = String(data: bytes, encoding: .utf8) {
            roots += try SteamVDF(vdf).steamLibraryRoots()
        }
        guard roots.allSatisfy({ $0.hasPrefix("/") && $0.utf8.count <= 4096 && !$0.contains("\n") && !$0.contains("\0") }) else {
            throw CoreError("UNSAFE_PATH")
        }
        let input = Data(CoreJSON.encode(.object(["boot": .string(snapshot.boot), "roots": .array(roots.map(JSONValue.string))])).utf8)
        let command = "python3 - <<'HD2_STEAM_RUNTIME'\nimport base64,json\nrequest=json.loads(base64.b64decode('" +
            input.base64EncodedString() + "'))\n" + probe + "\nHD2_STEAM_RUNTIME\n"
        let result = try backend.transport.run(command, timeout: 20, context: backend.context)
        guard try backend.hostIdentity() == identity else { throw CoreError("TARGET_CHANGED") }
        guard result.status == 0, let records = try? JSONDecoder().decode([[String: JSONValue]].self, from: Data(result.stdout.utf8)) else {
            throw CoreError("STEAM_RUNTIME_CHECK_FAILED")
        }
        guard records.count <= 1 else { throw CoreError("COMPONENT_CONFLICT") }
        guard let record = records.first else { return Observation(phase: "missing") }
        guard let manifest = record["manifest"]?.text, let path = record["path"]?.text else {
            throw CoreError("STEAM_RUNTIME_CHECK_FAILED")
        }
        let vdf = try SteamVDF(manifest)
        guard try vdf.value(["appstate", "appid"]) == "4183110",
              try vdf.value(["appstate", "installdir"]) == "SteamLinuxRuntime_4",
              let flags = try vdf.value(["appstate", "stateflags"]).flatMap(UInt32.init) else {
            throw CoreError("STEAM_RUNTIME_CHECK_FAILED")
        }
        let build = try vdf.value(["appstate", "buildid"])
        // Steam also includes the FullyInstalled bit while updating a previous build.
        let phase = installPhase(flags)
        guard phase == "installed" else { return Observation(phase: phase, build: build) }
        let version = record["version"]?.text
        guard let build, let buildNumber = UInt64(build), buildNumber > 0,
              let version, record["verified"]?.boolean == true,
              let depot = try vdf.value(["appstate", "installeddepots", "4183111", "manifest"]).flatMap(UInt64.init),
              depot > 0 else {
            return Observation(phase: "incompatible", build: build, version: version)
        }
        return Observation(phase: "installed", path: path, build: build, version: version)
    }

    static func installPhase(_ flags: UInt32) -> String {
        // Runtime can remain marked FullyInstalled while Steam replaces an old build.
        if flags & 0x0010_0000 != 0 { return "downloading" }
        if flags & 0x006F_0000 != 0 { return "installing" }
        return flags == 4 ? "installed" : "pending"
    }

    static func ensure(_ backend: SSHEnvironmentBackend, snapshot: DeploymentSnapshot,
                       progress: (String) -> Void) throws {
        progress("checking")
        let deadline = CoreClock.monotonic + 900
        var requested = false, startedSteam = false, lastPhase = "checking"
        while CoreClock.monotonic < deadline {
            try backend.context.check()
            let runtime = try observe(backend, snapshot: snapshot)
            if runtime.phase == "installed" { progress("verifying"); return }
            let state = try GuestService.state(backend.transport, context: backend.context)
            guard state["boot"]?.text == snapshot.boot, state["game_count"]?.integer == 0 else { throw CoreError("TARGET_CHANGED") }
            if runtime.phase == "downloading" || runtime.phase == "installing" {
                if lastPhase != runtime.phase { progress(runtime.phase); lastPhase = runtime.phase }
            } else if !GuestService.steamReady(state) {
                if lastPhase != "login" { progress("login"); lastPhase = "login" }
                if !startedSteam, state["steam_count"]?.integer == 0, state["service"]?.text == "stopped" {
                    let session = GuestSession(boot: snapshot.boot, identitySignature: snapshot.target, plan: state)
                    _ = try GuestService.steam(backend.transport, session: session, context: backend.context)
                    startedSteam = true
                }
            } else if !requested {
                progress("requesting")
                if runtime.phase == "incompatible" {
                    try GuestService.requestRuntime4Validation(backend.transport, boot: snapshot.boot, context: backend.context)
                } else {
                    try backend.verifySteamTunnel()
                    let request = try SteamSetupClient.evaluate(SteamSetupClient.runtime4InstallExpression,
                        port: backend.transport.settings.cdpLocalPort, context: backend.context)
                    guard request["requested"]?.boolean == true else { throw CoreError("STEAM_RUNTIME_REQUEST_FAILED") }
                }
                requested = true
                lastPhase = "requesting"
            }
            Thread.sleep(forTimeInterval: min(3, max(0, deadline - CoreClock.monotonic)))
        }
        if lastPhase == "login" { throw CoreError("STEAM_RUNTIME_LOGIN_REQUIRED") }
        let final = try observe(backend, snapshot: snapshot)
        if final.phase == "installed" { progress("verifying"); return }
        if final.phase == "incompatible" {
            throw CoreError(unverified, ["runtime_build": .string(final.build ?? "unknown"),
                                         "runtime_version": .string(final.version ?? "unknown")])
        }
        throw CoreError("STEAM_RUNTIME_DOWNLOAD_INCOMPLETE")
    }

    static let evidence = #"""
import os,pathlib,hashlib,re
def runtime_regular(path,limit):
 return path.resolve()==path and path.is_file() and path.stat().st_size<=limit
def runtime_evidence(runtime):
 versions=runtime/'VERSIONS.txt'
 if not runtime_regular(versions,4096):return None,False
 data=versions.read_bytes()
 match=re.search(rb'(?m)^depot[\t ]+(\d+(?:\.\d+){2,5})\b',data)
 version=match[1].decode() if match else None
 if not version or not version.startswith('4.0.'):return version,False
 legacy=version=='4.0.20261021.265997'
 if legacy and hashlib.sha256(data).hexdigest()!='936cb7e1a2de6463e81b08443f3096ea6900de05d1723c0f0f7bcef946aad88a':return version,False
 expected={
  '_v2-entry-point':('ab9beb61c7c614caeb53e70ea0f4a1736d18b71eacb907ab09832db53cf6e46d',None),
  'pressure-vessel/bin/pressure-vessel-wrap':('5357ec29b464961bfd1a743d4a28732d971062719933c9cbbea6ae95eb7110ad',62),
  'pressure-vessel-arm64/bin/pressure-vessel-wrap':('0f08831d92b7747b113a967ba2eba2d3266c426ccd8854f872dc5130582e8079',183)}
 for relative,(digest,machine) in expected.items():
  file=runtime/relative
  if not runtime_regular(file,2**20) or not os.access(file,os.X_OK):return version,False
  content=file.read_bytes()
  if legacy and hashlib.sha256(content).hexdigest()!=digest:return version,False
  if machine is not None and (content[:6]!=b'\x7fELF\x02\x01' or int.from_bytes(content[18:20],'little')!=machine):return version,False
 return version,True
"""#

    static let probe = evidence + "\n" + #"""
import json
if pathlib.Path('/proc/sys/kernel/random/boot_id').read_text().strip()!=request['boot']:raise SystemExit(1)
records=[]
for library in sorted({pathlib.Path(root).resolve() for root in request['roots']}):
 steamapps=library/'steamapps'
 manifest=steamapps/'appmanifest_4183110.acf'
 runtime=steamapps/'common/SteamLinuxRuntime_4'
 if not os.path.lexists(manifest):continue
 if not runtime_regular(manifest,8192):raise SystemExit(1)
 version,verified=runtime_evidence(runtime)
 records.append({'manifest':manifest.read_text(),'path':str(runtime),'version':version,'verified':verified})
print(json.dumps(records))
"""#
}

final class SSHEnvironmentBackend: DeploymentBackend {
    let transport: SSHTransport, fx: URL, context: CoreContext, configurationRevision: String
    var expectedGuestBoot: String?
    let fxVersion: String
    var restartCompleted = false
    var archiveProgress: (String, String) -> Void = { _, _ in }
    var sudoPassword: String? // Memory only; never included in a snapshot or receipt.
    private var documents: [String: String] = [:]
    private var paths: [String: String] = [:]
    init(fx: URL, transport: SSHTransport, context: CoreContext, revision: String) throws {
        self.fx = fx; self.transport = transport; self.context = context; configurationRevision = revision
        guard let identity = FXDiscoveryService.identity(of: fx.path), identity.valid else { throw CoreError("FX_ENTRY_MISMATCH") }
        fxVersion = identity.version
    }
    func hostIdentity() throws -> String {
        guard try ConfigurationService.read().revision == configurationRevision else { throw CoreError("CONFIG_CHANGED") }
        let resources = try LaunchResources.verifiedForLaunch()
        return try LaunchService.hostIdentity(fx: fx, gvproxy: resources.binary, transport: transport,
                                             context: context, requireCDP: false, allowPublisherNetwork: true)
    }
    /// The authenticated master is verified for every probe, but its transient PID is
    /// excluded from the plan identity so a separately authenticated action can apply it.
    /// FX/network process identities, peer, selected path and Guest boot remain bound.
    static func deploymentBinding(_ signature: String, fxPath: String) throws -> String {
        let fields = signature.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 5, Int(fields[0]) != nil, Int(fields[2]) != nil,
              !fields[1].isEmpty, !fields[3].isEmpty, !fields[4].isEmpty else { throw CoreError("TARGET_CHANGED") }
        let stable = [fxPath, fields[0], fields[1], fields[3], fields[4]].joined(separator: "|")
        return CoreHash.sha256(Data(stable.utf8))
    }
    func snapshot() throws -> DeploymentSnapshot {
        let identity = try hostIdentity()
        context.record("environment_snapshots")
        context.record("proton_inventory_checks")
        let packageProbe = try ProtonJERelease.script(mode: "probe", manifest: ProtonJERelease.manifest())
        let result = try transport.run(Self.probe + "\n" + packageProbe, timeout: 90, context: context)
        guard result.status == 0 else { throw CoreError("ENVIRONMENT_DETECTION_FAILED") }
        var fields: [String: String] = [:]
        for line in result.stdout.split(separator: "\n") {
            let row = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard row.count == 2, fields[String(row[0])] == nil else { throw CoreError("ENVIRONMENT_DETECTION_FAILED") }
            fields[String(row[0])] = String(row[1])
        }
        guard let boot = fields["boot"], UUID(uuidString: boot) != nil, fields["os"] == "steamos",
              fields["user"] == transport.settings.username, let free = fields["free"].flatMap(Int64.init),
              let sp = fields["steam_count"].flatMap(Int.init), let gp = fields["game_count"].flatMap(Int.init),
              try hostIdentity() == identity else { throw CoreError("TARGET_CHANGED") }
        if let expectedGuestBoot, boot != expectedGuestBoot { throw CoreError("CREDENTIAL_SCOPE_CHANGED") }
        if fields["launch_data"] == nil, let encoded = fields["loginusers_data"],
           let data = Data(base64Encoded: encoded), let document = String(data: data, encoding: .utf8),
           let account = try? SteamVDF(document).mostRecentSteamAccountID(),
           let home = fields["home"], home.hasPrefix("/"), !home.contains("\n") {
            let path = home + "/.local/share/Steam/userdata/" + account + "/config/localconfig.vdf"
            let script = "p=" + Self.quote(path) + "; [ -f \"$p\" ] && [ ! -L \"$p\" ] && [ \"$(wc -c < \"$p\")\" -le 262144 ] || exit 1; base64 < \"$p\" | tr -d '\\n'"
            if let selected = try? transport.run(script, timeout: 15, context: context), selected.status == 0,
               Data(base64Encoded: selected.stdout) != nil {
                fields["launch_path"] = path
                fields["launch_data"] = selected.stdout
                fields["steam_account_selection"] = "loginusers_most_recent"
            }
        }
        documents = [:]; paths = [:]
        var values: [String: String] = [:], facts = fields
        if let encoded = fields["libraryfolders_data"], let data = Data(base64Encoded: encoded),
           let document = String(data: data, encoding: .utf8), let parsed = try? SteamVDF(document),
           let roots = try? parsed.steamLibraryRoots() {
            let candidates = roots.filter { $0.hasPrefix("/") && !$0.contains("\n") && $0.count <= 4096 }
            if !candidates.isEmpty {
                let checks = candidates.map { root in
                    let path = Self.quote(root)
                    return "p=\(path); if [ -f \"$p/steamapps/appmanifest_553850.acf\" ] && [ -f \"$p/steamapps/common/Helldivers 2/bin/helldivers2.exe\" ]; then printf '%s\\n' \"$p\" | base64 | tr -d '\\n'; printf '\\n'; fi"
                }.joined(separator: "\n")
                if let located = try? transport.run("set -eu\n" + checks, timeout: 20, context: context), located.status == 0 {
                    let libraries = located.stdout.split(whereSeparator: \.isNewline).compactMap {
                        Data(base64Encoded: String($0)).flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .newlines)
                    }
                    facts["game_library_count"] = String(libraries.count)
                    if !libraries.isEmpty {
                        facts["game"] = "present"
                        facts["game_manifest"] = "present"
                        facts["game_library"] = libraries.count == 1 ? libraries[0] : "MULTIPLE"
                    }
                }
            }
        }
        facts["fx_path"] = fx.resolvingSymlinksInPath().path
        facts["fx_executable_sha256"] = try CoreHash.sha256File(fx.appendingPathComponent("Contents/MacOS/steamac-vm"))
        let connection: [String: JSONValue] = ["host": .string(transport.settings.host), "port": .number(Double(transport.settings.port)),
            "user": .string(transport.settings.username), "auth": .string(transport.settings.auth), "identity": .string(transport.settings.identityFile)]
        facts["ssh_connection"] = CoreHash.sha256(Data(CoreJSON.encode(.object(connection)).utf8))
        for (key, vdfPath) in [("launch", SteamVDF.launchPath), ("tool", SteamVDF.toolPath)] {
            if let raw = fields[key + "_data"], let data = Data(base64Encoded: raw), let doc = String(data: data, encoding: .utf8),
               let parsed = try? SteamVDF(doc), let current = try? parsed.value(vdfPath) {
                documents[key] = doc; paths[key] = fields[key + "_path"]; values[key] = current; values[key + "_present"] = "true"
            } else if let raw = fields[key + "_data"], let data = Data(base64Encoded: raw), let doc = String(data: data, encoding: .utf8),
                      let parsed = try? SteamVDF(doc), (try? parsed.setting(vdfPath, value: "")) != nil {
                documents[key] = doc; paths[key] = fields[key + "_path"]; values[key] = ""; values[key + "_present"] = "false"
            } else { facts[key] = "UNKNOWN" }
            facts.removeValue(forKey: key + "_data"); facts.removeValue(forKey: key + "_path")
        }
        // Sample hashes are evidence only. Full-manifest readiness stays unknown until an
        // approved artifact exists; never promote the historical FEX or five Wine hashes.
        facts["fex_manifest"] = "UNKNOWN"
        // Keep legacy receipt values readable; all new installs use the full reviewed inventory.
        values["component.proton"] = fields["proton_component"] ?? "UNKNOWN"
        let package = fields["proton_package"] ?? "unknown"
        values["proton_package"] = package
        facts["proton_manifest"] = package == ProtonJERelease.digest ? "verified" : "UNKNOWN"
        facts["proton"] = package == "missing" ? "missing" : package == ProtonJERelease.digest ? "verified" : "UNKNOWN"
        if package == "unknown" || ProtonJERelease.damagedState(package),
           let diagnostic = fields["proton_diagnostic"],
           let values = try? JSONDecoder().decode([String: String].self, from: Data(diagnostic.utf8)) {
            for key in ["reason", "path", "expected", "actual"] {
                facts["proton_" + key] = values[key].map { String($0.prefix(512)) }
            }
        }
        facts.removeValue(forKey: "proton_diagnostic")
        facts["restart_completed"] = restartCompleted ? "true" : "false"
        if sp > 0 {
            do {
                try verifySteamTunnel()
                let live = try SteamSetupClient.evaluate(SteamSetupClient.launchExpression(), port: transport.settings.cdpLocalPort, context: context)
                guard let launch = live["launch"]?.text else { throw CoreError("STEAM_LAUNCH_READ_FAILED") }
                values["launch"] = launch; values["launch_present"] = "true"; facts["steam_api"] = "available"
                facts["launch"] = "available" // Do not retain UNKNOWN from an unreadable on-disk config after a successful live read.
            } catch {
                values.removeValue(forKey: "launch"); values.removeValue(forKey: "launch_present")
                facts["steam_api"] = "UNKNOWN"; facts["steam_api_error"] = Self.steamError(error)
            }
            do {
                try verifySteamTunnel()
                let live = try SteamSetupClient.evaluate(SteamSetupClient.toolExpression(), port: transport.settings.cdpLocalPort, context: context)
                guard let tool = live["tool"]?.text else { throw CoreError("STEAM_TOOL_READ_FAILED") }
                values["tool"] = tool; values["tool_present"] = "true"; facts["tool"] = tool
                facts["steam_tool_api"] = "available"
                facts["proton_discovered"] = tool == ProtonJERelease.version && !(live["display"]?.text ?? "").isEmpty ? "true" : "UNKNOWN"
            } catch {
                values.removeValue(forKey: "tool"); values.removeValue(forKey: "tool_present")
                facts["steam_tool_api"] = "UNKNOWN"; facts["steam_tool_api_error"] = Self.steamError(error)
            }
        }
        for (key, value) in fields where key.hasPrefix("net6_") { values["ipv6." + key.dropFirst(5)] = value }
        if fields["vulkan"] == "configured",
           let driver = try? LaunchService.observedVulkanDriver(fx: fx, context: context) {
            facts["kosmickrisp"] = driver == "kosmickrisp" ? "configured" : "unavailable"
        }
        // This is Steam Store HTTPS reachability from the attested Guest only.
        // SSH, the default route and Steam's local API do not establish it.
        facts["network"] = "UNKNOWN"
        if gp == 0, fields["reaper_count"] == "0" {
            let probe = NetworkDiagnosticsService.guestCurl(host: "store.steampowered.com", proxy: nil)
            if let result = try? transport.run(probe, timeout: 6, context: context),
               NetworkDiagnosticsService.classifyCurl(result) == .pass,
               let tls = Double(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)), tls > 0 {
                facts["network"] = "available"
            }
        }
        try context.check()
        let pref = try? CFPreferencesStore(domain: PerformanceDomain.name).read()
        for key in ["cpus", "memMiB", "gpuMemMiB", "graphicsPath", "vulkanDriver", "metalHUD", "superResolution"] {
            facts["fx_" + key] = pref?[key].map { CoreJSON.encode($0) } ?? "UNKNOWN"
        }
        let revision = Self.configurationFingerprint(values: values, configurationRevision: configurationRevision)
        var snapshot = DeploymentSnapshot(target: try Self.deploymentBinding(identity, fxPath: fx.path), boot: boot, revision: revision, fxVersion: fxVersion,
                     osVersion: fields["os_version"] ?? "UNKNOWN", architecture: fields["arch"] ?? "UNKNOWN",
                     steamRunning: sp > 0, gameRunning: gp > 0 || (fields["reaper_count"].flatMap(Int.init) ?? 1) > 0, freeBytes: free, facts: facts, values: values)
        if !restartCompleted, SetupVMReboot.hasCompletedReceipt(for: snapshot) {
            snapshot.facts["restart_completed"] = "true"
        }
        try FEXWorkflow.observe(self, snapshot: &snapshot)
        return snapshot
    }
    /// Steam updates unrelated VDF metadata while running. Compare managed values
    /// read through its live API. Offline writes retain a full destination-file CAS.
    static func configurationFingerprint(values: [String: String], configurationRevision: String) -> String {
        CoreHash.sha256(Data((CoreJSON.encode(.object(values.mapValues { .string($0) })) + configurationRevision).utf8))
    }
    static func steamError(_ error: Error) -> String {
        if let error = error as? CoreError { return error.code }
        if let error = error as? URLError { return "STEAM_CDP_NETWORK_" + String(error.code.rawValue) }
        return "STEAM_API_UNAVAILABLE"
    }
    func verifySteamTunnel() throws {
        _ = try LaunchService.hostIdentity(fx: fx, gvproxy: LaunchResources.gvproxyBinary!, transport: transport,
            context: context, requireCDP: true, allowPublisherNetwork: true)
    }
    func replace(_ changes: [String: String], expected: DeploymentSnapshot) throws {
        if let target = changes["proton_package"] {
            guard changes.count == 1, (["missing", ProtonJERelease.digest].contains(target) || ProtonJERelease.damagedState(target)) else { throw CoreError("INVALID_ARGUMENT") }
            let current = try snapshot()
            guard EnvironmentDeploymentService.identity(current, expected), current.revision == expected.revision,
                  current.values == expected.values else { throw CoreError("CONFIG_CHANGED") }
            try EnvironmentDeploymentService.idle(current, requiresStoppedSteam: false)
            let manifest = try ProtonJERelease.manifest()
            let ticket = UUID().uuidString
            let installing = target == ProtonJERelease.digest
            let prior = installing ? current.values["proton_package"] ?? "unknown" : target
            func run(_ mode: String, timeout: TimeInterval, context operationContext: CoreContext,
                     bundled: Bool = false, useProxy: Bool = false) throws -> CoreProcessResult {
                let script = try ProtonJERelease.script(mode: mode, manifest: manifest, boot: current.boot,
                    suffix: ticket, useHostProxy: useProxy, bundled: bundled, prior: prior)
                let result = try transport.run(script, timeout: timeout, context: operationContext)
                if result.status != 0 {
                    let reasons = ["ARTIFACT_HASH", "STEAM_ROOT_CONFLICT", "INSUFFICIENT_SPACE", "GAME_RUNNING",
                                   "TARGET_CHANGED", "EXTERNAL_DRIFT", "UNSAFE_PATH", "VERIFY_FAILED", "CANCELLED"]
                    throw CoreError(reasons.first { result.stderr.contains($0) } ?? "COMPONENT_INSTALL_FAILED")
                }
                return result
            }
            _ = try hostIdentity()
            guard installing else {
                _ = try run("recover", timeout: 750, context: context)
                return
            }
            // This transaction tries the same immutable, digest-pinned payload
            // already on the selected Guest before reading or uploading its Bundle copy.
            let cached = try run("install_cached", timeout: 750, context: context)
                .stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if cached == "PROTON_JE_CACHE_INSTALLED" { return }
            guard cached == "PROTON_JE_CACHE_MISS" else { throw CoreError("PROTOCOL_ERROR") }
            let archive = try DeploymentArchive.verified("Proton-JE", context: context)
            _ = try hostIdentity()
            if let archive {
                defer {
                    _ = try? run("cleanup", timeout: 15, context: CoreContext(timeout: 20), bundled: true)
                    archiveProgress("Proton-JE", "finished")
                }
                let staged = try run("prepare", timeout: 30, context: context, bundled: true)
                let remote = staged.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                guard remote.hasSuffix("/.hd2-proton-incoming-" + ticket + "/payload.tar.xz") else {
                    throw CoreError("PROTOCOL_ERROR")
                }
                archiveProgress("Proton-JE", "sftp")
                try transport.upload(archive, to: remote, context: context)
                archiveProgress("Proton-JE", "install")
                _ = try hostIdentity()
                _ = try run("install", timeout: 750, context: context, bundled: true)
            } else {
                let useProxy = SSHTransport.localHost(transport.settings.host) && LaunchService.checkProxyPort()
                _ = try run("install", timeout: 750, context: context, useProxy: useProxy)
            }
            return
        }
        if expected.steamRunning, let key = changes.keys.first(where: { ["launch", "tool"].contains($0) }) {
            guard Set(changes.keys).isSubset(of: [key, key + "_present"]), let desired = changes[key] else { throw CoreError("INVALID_ARGUMENT") }
            let current = try snapshot()
            guard EnvironmentDeploymentService.identity(current, expected), current.revision == expected.revision,
                  current.values == expected.values else { throw CoreError("CONFIG_CHANGED") }
            try EnvironmentDeploymentService.idle(current, requiresStoppedSteam: false)
            try verifySteamTunnel()
            let bootCheck = try transport.run("cat /proc/sys/kernel/random/boot_id", timeout: 5, context: context)
            guard bootCheck.status == 0, bootCheck.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == current.boot else { throw CoreError("TARGET_CHANGED") }
            let expression: String
            if key == "launch" {
                guard let previous = current.values[key] else { throw CoreError("STEAM_API_UNAVAILABLE") }
                expression = SteamSetupClient.launchExpression(previous: previous, desired: desired)
            } else {
                guard current.facts["proton_manifest"] == "verified" else { throw CoreError("ARTIFACT_UNAPPROVED") }
                expression = SteamSetupClient.toolExpression(desired: desired, previous: current.values["tool"])
            }
            let reply = try SteamSetupClient.evaluate(expression, port: transport.settings.cdpLocalPort, context: context)
            guard reply["saved"]?.boolean == true else { throw CoreError("VERIFY_FAILED") }
            return
        }

        if !changes.isEmpty && changes.keys.allSatisfy({ $0.hasPrefix("ipv6.") }) { try replaceIPv6(changes, expected: expected); return }
        if Set(changes.keys) == ["component.proton"] {
            try replaceProton(changes["component.proton"]!, expected: expected); return
        }
        guard let key = changes.keys.first(where: { ["launch", "tool"].contains($0) }), Set(changes.keys).isSubset(of: [key, key + "_present"]) else { throw CoreError("INVALID_ARGUMENT") }
        let current = try snapshot()
        guard EnvironmentDeploymentService.identity(current, expected), current.revision == expected.revision else { throw CoreError("CONFIG_CHANGED") }
        try EnvironmentDeploymentService.idle(current)
        guard let original = documents[key], let path = paths[key], let after = changes[key],
              path.range(of: "^[A-Za-z0-9_./ -]+$", options: .regularExpression) != nil,
              !CoreRedaction.containsSecret(after) else { throw CoreError("VDF_CONFLICT") }
        let valuePath = key == "launch" ? SteamVDF.launchPath : SteamVDF.toolPath
        let edited = changes[key + "_present"] == "false" ? try SteamVDF(original).removing(valuePath) : try SteamVDF(original).setting(valuePath, value: after)
        let encoded = Data(edited.utf8).base64EncodedString(), digest = CoreHash.sha256(Data(original.utf8))
        let boot = expected.boot, quoted = Self.quote(path)
        // A guest-side lock, boot check, running-process check, symlink walk, and full-file
        // digest protect the actual destination. No Steam/VM process is stopped.
        let script = """
        set -eu
        umask 077
        p=\(quoted)
        lock="$HOME/.hd2-native-deployment-lock"
        mkdir "$lock" || exit 70
        tmp=''
        trap '[ -z "$tmp" ] || rm -f "$tmp"; rmdir "$lock"' EXIT
        [ "$(cat /proc/sys/kernel/random/boot_id)" = '\(boot)' ] || exit 71
        for n in steam reaper helldivers2.exe; do
          processes=$(pgrep -a -x "$n") || [ "$?" -eq 1 ] || exit 72
          if [ "$n" = reaper ]; then
            processes=$(printf '%s\n' "$processes" | awk '!/SteamLaunch AppId=0([[:space:]]|$)/')
          fi
          [ -z "$processes" ] || exit 72
        done
        walk="$p"
        while [ "$walk" != / ]; do [ ! -L "$walk" ] || exit 73; walk=$(dirname "$walk"); done
        [ "$(sha256sum "$p" | cut -d' ' -f1)" = '\(digest)' ] || exit 74
        backup="$p.hd2-native-\(UUID().uuidString).backup"
        cp -p "$p" "$backup"
        tmp=$(mktemp "$p.hd2-stage.XXXXXXXX")
        printf '%s' '\(encoded)' | base64 -d > "$tmp"
        chmod --reference="$p" "$tmp"
        [ "$(sha256sum "$p" | cut -d' ' -f1)" = '\(digest)' ] || exit 74
        mv "$tmp" "$p"
        tmp=''
        [ "$(sha256sum "$p" | cut -d' ' -f1)" = '\(CoreHash.sha256(Data(edited.utf8)))' ] || exit 75
        """
        _ = try hostIdentity()
        let result = try transport.run(script, timeout: 30, context: context)
        guard result.status == 0 else { throw CoreError("CONFIGURATION_TRANSACTION_FAILED") }
    }
    static func quote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    static let probe = #"""
set -eu
S="$HOME/.local/share/Steam"
printf 'machine_id=%s\n' "$(cat /etc/machine-id)"
printf 'boot=%s\nuser=%s\narch=%s\nhome=%s\n' "$(cat /proc/sys/kernel/random/boot_id)" "$(id -un)" "$(uname -m)" "$HOME"
os=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"')
os_version=$(sed -n 's/^VERSION_ID=//p' /etc/os-release | tr -d '"')
printf 'os=%s\nos_version=%s\n' "$os" "$os_version"
printf 'os_build=%s\n' "$(sed -n 's/^BUILD_ID=//p' /etc/os-release | tr -d '"')"
printf 'kernel=%s\nguest_cpus=%s\nguest_mem_kib=%s\n' "$(uname -r)" "$(nproc)" "$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)"
for n in steam helldivers2.exe reaper; do
  matches=$(pgrep -a -x "$n") || [ "$?" -eq 1 ] || exit 2
  if [ "$n" = reaper ]; then
    matches=$(printf '%s\n' "$matches" | awk '!/SteamLaunch AppId=0([[:space:]]|$)/')
  fi
  count=$(printf '%s\n' "$matches" | awk 'NF { n++ } END { print n+0 }')
  case "$n" in steam) printf 'steam_count=%s\n' "$count";; helldivers2.exe) printf 'game_count=%s\n' "$count";; reaper) printf 'reaper_count=%s\n' "$count";; esac
done
free=$(df -Pk "$HOME" | awk 'NR==2 {printf "%.0f", $4*1024}')
printf 'free=%s\n' "$free"
present(){ if [ -e "$2" ]; then printf '%s=present\n' "$1"; else printf '%s=missing\n' "$1"; fi; }
present steam "$S/steam.sh"
present game "$S/steamapps/common/Helldivers 2/bin/helldivers2.exe"
libraries="$S/steamapps/libraryfolders.vdf"
if [ ! -f "$libraries" ]; then libraries="$HOME/.steam/root/steamapps/libraryfolders.vdf"; fi
for pair in "libraryfolders:$libraries" "loginusers:$S/config/loginusers.vdf"; do
 key=${pair%%:*}; file=${pair#*:}
 if [ -f "$file" ] && [ ! -L "$file" ] && [ "$(wc -c < "$file")" -le 262144 ]; then
  printf '%s_data=' "$key"; base64 < "$file" | tr -d '\n'; printf '\n'
 fi
done
# Bounded file discovery only: do not run unknown FEX/Proton executables.
fex_found=missing
for f in "$S/steamapps/common/FEX-Emu/usr/bin/FEX" "$S/steamapps/common/FEX-Emu/usr/bin/FEXInterpreter" /usr/bin/FEX /usr/bin/FEXInterpreter /usr/local/bin/FEXInterpreter; do
 if [ -f "$f" ]; then fex_found=present; fi
done
printf 'fex=%s\n' "$fex_found"
proton_found=missing
for root in "$S/compatibilitytools.d" "$HOME/.steam/compatibilitytools.d"; do
 count=0
 for d in "$root"/*; do
  [ -d "$d" ] || continue
  count=$((count+1)); [ "$count" -le 64 ] || { proton_found=UNKNOWN; break; }
  name=$(basename "$d")
  case "$name" in *[Pp][Rr][Oo][Tt][Oo][Nn]*[Jj][Ee]*)
   if [ -f "$d/proton" ] && [ -f "$d/compatibilitytool.vdf" ]; then proton_found=present; fi;;
  esac
 done
done
printf 'proton=%s\n' "$proton_found"
proton_target="$S/compatibilitytools.d/proton-je-11.0-20261014-3"
proton_component=missing
proton_manifest=UNKNOWN
if [ -d "$proton_target" ] && [ ! -L "$proton_target" ]; then
 proton_component=unverified
 if [ "$(sha256sum "$proton_target/proton" 2>/dev/null | cut -d' ' -f1)" = 4d8392f0ec4adebed83513589f4be30ad6a9c669230a94724a18dff0acdd203a ] &&
    [ "$(sha256sum "$proton_target/compatibilitytool.vdf" 2>/dev/null | cut -d' ' -f1)" = 43a068c09d826c90c2a67147293a58b8289244cb34302cda89f19b8e6f0b0eaa ] &&
    [ "$(sha256sum "$proton_target/toolmanifest.vdf" 2>/dev/null | cut -d' ' -f1)" = bb81d44a687cc6f4ea7ae05fa9f0502f35c48e462051809dce3b2a58492e3498 ] &&
    [ "$(sha256sum "$proton_target/files/lib/wine/x86_64-windows/ntdll.dll" 2>/dev/null | cut -d' ' -f1)" = a699b73899f8a3ae464dd5ee237dd1f1f1587287a0941fbab5934698d633cbfe ]; then
   proton_component=a699b73899f8a3ae464dd5ee237dd1f1f1587287a0941fbab5934698d633cbfe
   proton_manifest=verified
 fi
fi
printf 'proton_component=%s\nproton_manifest=%s\n' "$proton_component" "$proton_manifest"
for pair in 'fex:FEX-Emu/usr/bin/FEX'; do
 f="$S/steamapps/common/${pair#*:}"; if [ -f "$f" ]; then printf 'fex_sha256=%s\n' "$(sha256sum "$f" | cut -d' ' -f1)"; fi
done
if grep -qw 'steamac.gfx=vulkan' /proc/cmdline; then
 printf 'vulkan=configured\ngraphics_backend=vulkan\n'
elif grep -qw 'steamac.gfx=dxmt' /proc/cmdline; then
 printf 'vulkan=UNKNOWN\ngraphics_backend=dxmt\n'
else
 printf 'vulkan=UNKNOWN\ngraphics_backend=unknown\n'
fi
printf 'kosmickrisp=UNKNOWN\ngvproxy=available\n'
for file in /proc/sys/net/ipv6/conf/*/disable_ipv6; do
 [ -f "$file" ] || continue
 name=$(basename "$(dirname "$file")")
 printf 'net6_%s=%s\n' "$name" "$(cat "$file")"
done
for family in ipv4 ipv6; do
 if [ "$family" = ipv4 ]; then ip -4 route show default | head -1 | sed 's/.*/ipv4=available/'; else
   for k in all default eth0 lo; do
    printf 'ipv6_%s=%s\n' "$k" "$(cat "/proc/sys/net/ipv6/conf/$k/disable_ipv6" 2>/dev/null || printf UNKNOWN)"
   done
 fi
done
if [ -d "$S" ]; then
 for kind in launch tool; do
  if [ "$kind" = tool ]; then set -- "$S/config/config.vdf"; else set -- "$S"/userdata/*/config/localconfig.vdf; fi
  if [ "$#" = 1 ] && [ -f "$1" ] && [ ! -L "$1" ]; then
   [ "$(wc -c < "$1")" -le 262144 ] || exit 3
   printf '%s_path=%s\n' "$kind" "$1"
   printf '%s_data=' "$kind"; base64 < "$1" | tr -d '\n'; printf '\n'
  fi
 done
fi
"""#
}

/// FX writes reuse the audited version/hardware bounds, stopped-VM guard, scoped backup,
/// preview token and readback. No historical CPU/RAM/GPU values are forced by setup.
enum GraphicsConfigurationAdapter {
    static func inspect(app: URL) throws -> [String: JSONValue] {
        let rules = try PerformanceConfigurationService.capabilities(app: app)
        var result = try PerformanceConfigurationService.snapshot(store: CFPreferencesStore(domain: PerformanceDomain.name), rules: rules)
        result["hardware"] = .object(SystemProbe.hardware()); return result
    }
    static func apply(app: URL, values: [String: JSONValue], revision: String, token: String) throws -> [String: JSONValue] {
        let rules = try PerformanceConfigurationService.capabilities(app: app)
        return try PerformanceConfigurationService.commit(values: values, revision: revision, token: token, restore: false,
            store: CFPreferencesStore(domain: PerformanceDomain.name), rules: rules) { _ in }
    }
}

/// Network candidates are never automatically folded into the approved base plan.
/// This adapter produces reversible per-interface changes only for a separately approved
/// profile and an exact interface snapshot. Host global IPv6 is outside this API.
enum NetworkConfigurationAdapter {
    static func ipv4Plan(current: [String: String], profileAllows: Bool, consent: Bool) throws -> [String: String] {
        guard profileAllows, consent, !current.isEmpty, current.allSatisfy({ key, value in
            key.range(of: "^[A-Za-z0-9_.:-]+$", options: .regularExpression) != nil && ["0", "1"].contains(value)
        }) else { throw CoreError("PROFILE_NOT_APPLICABLE") }
        return current.mapValues { _ in "1" }
    }
}

extension NativeCoreService {
    static var deploymentReceipts: DeploymentReceiptStore {
        DeploymentReceiptStore(directory: CoreFS.nativeData().appendingPathComponent("environment-deployments", isDirectory: true))
    }
    static func deployment(_ method: String, params: [String: JSONValue], context: CoreContext,
                           emit: @escaping (String, String, [String: JSONValue]) -> Void) throws -> [String: JSONValue] {
        func json<T: Encodable>(_ value: T) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value)) }
        if method == "first_run_receipts" { return ["receipts": try json(deploymentReceipts.list())] }
        let request = try launchRequest(params, context: context, emit: emit, confirmed: true)
        let fx = try LaunchService.selectedFX(request)
        let integrity = FXDiscoveryService.integrity(app: fx, context: context)
        guard FXDiscoveryService.launchAllowed(integrity) else {
            throw CoreError("FX_ENTRY_MISMATCH", ["integrity_state": integrity["state"] ?? .string("unverified")])
        }
        guard let gvproxy = LaunchResources.gvproxyBinary else { throw CoreError("GVPROXY_UNAVAILABLE") }
        let existing = SSHTransport.make(request.configuration)
        let waitsForLogin = ["first_run_detect", "first_run_deploy", "first_run_fex_repair"].contains(method)
        let initialEndpoint = waitsForLogin ? try LaunchService.waitForSSHEndpoint(
            fx: fx, gvproxy: gvproxy, transport: existing, context: context) {
                emit("INFO", "Waiting for SteamOS SSH", ["graphics_stage": .string("StartingSteamOS")])
            } : nil
        let reuseMaster = params["fresh_ssh"]?.boolean != true && existing.masterPID(context: context) != nil
        let transport: SSHTransport
        if reuseMaster {
            _ = try LaunchService.endpointIdentity(fx: fx, gvproxy: gvproxy, transport: existing, context: context)
            context.record("ssh_master_reused")
            transport = existing
        } else {
            do {
                transport = try SSHTransport.connectIsolatedSetup(
                    request.configuration, password: request.password, passphrase: request.passphrase,
                    context: context, endpointIdentity: { candidate in
                        let endpoint = try LaunchService.endpointIdentity(fx: fx, gvproxy: gvproxy, transport: candidate, context: context)
                        guard initialEndpoint == nil || endpoint == initialEndpoint else { throw CoreError("TARGET_CHANGED") }
                        return endpoint
                    }, onRetry: { code, attempt in
                        emit("WARNING", "SSH handshake retry", ["reason": .string(code), "attempt": .number(Double(attempt)),
                            "graphics_stage": .string("RecoveringConnection")])
                    })
            } catch let error as CoreError where method == "first_run_detect" && error.code == "SSH_AUTH_FAILED" &&
                     error.details["password_challenged"]?.boolean == true {
                throw CoreError(error.code, error.details.merging(["reason": .string("password_rejected_before_operation")]) { _, value in value })
            }
        }
        var keepMaster = reuseMaster
        defer { if !keepMaster { transport.closeMaster() } }
        var readyBoot = params["credential_guest_boot"]?.text
        if waitsForLogin {
            do {
                readyBoot = try GuestService.waitForUserSession(transport, boot: readyBoot,
                    context: context, verifyEndpoint: {
                        try LaunchService.hostIdentity(fx: fx, gvproxy: gvproxy, transport: transport,
                                                       context: context, requireCDP: false, allowPublisherNetwork: true)
                    }, requireIdle: true) {
                        emit("INFO", "Waiting for SteamOS login", ["graphics_stage": .string("WaitingForSteamOSLogin")])
                    }
            } catch let error as CoreError where method == "first_run_detect" && error.code == "TARGET_CHANGED" &&
                     error.details["reason"]?.text == "guest_boot_changed" {
                throw CoreError("CREDENTIAL_SCOPE_CHANGED", ["reason": .string("credential_guest_boot_changed_before_dispatch")])
            }
        }
        let backend = try SSHEnvironmentBackend(fx: fx, transport: transport, context: context, revision: ConfigurationService.read().revision)
        backend.archiveProgress = { component, phase in
            emit("INFO", "Bundle archive stage", ["kind": .string("bundle_archive_stage"),
                "component": .string(component), "archive_phase": .string(phase)])
        }
        backend.sudoPassword = request.sudoPassword
        backend.expectedGuestBoot = readyBoot
        func openedDiskIdentity() throws -> String {
            let rows = try LaunchService.checkFXEntry(request: request, fx: fx, requireRunning: true)
            let disk = try GraphicsModeService.observedDisk(fx, rows: rows, context: context)
            return try GraphicsModeService.id(ofDisk: disk)
        }
        let mutationDisk = try openedDiskIdentity()
        if let expected = context.verifiedSSHDiskFile, expected != mutationDisk {
            throw CoreError("TARGET_CHANGED")
        }
        let mutation = try GuestMutationCoordinator.acquire(forDiskFileIdentity: mutationDisk)
        defer { mutation.release() }
        func proveMutationTarget(verifiedBy active: SSHEnvironmentBackend) throws {
            _ = try active.hostIdentity()
            guard try openedDiskIdentity() == mutationDisk else {
                throw CoreError("TARGET_CHANGED")
            }
        }
        func markMutation() throws {
            try proveMutationTarget(verifiedBy: backend)
            try mutation.markMutation()
        }
        func scopedResult(_ result: [String: JSONValue], verifiedBy active: SSHEnvironmentBackend? = nil) throws -> [String: JSONValue] {
            try proveMutationTarget(verifiedBy: active ?? backend)
            return result.merging(["guest_mutation_generation": .string(try mutation.generation()),
                                   "guest_mutation_disk": .string(mutationDisk)]) { _, evidence in evidence }
        }
        if method.hasPrefix("first_run_fex_") {
            emit("INFO", "FX runtime workflow", ["deployment_state": .string(method == "first_run_fex_audit" ? "Checking" : "Deploying")])
            if method == "first_run_fex_repair" {
                try markMutation()
                return try scopedResult(FEXWorkflow.repair(backend: backend, emit: emit))
            }
            if method != "first_run_fex_audit" { try markMutation() }
            return try scopedResult(FEXWorkflow.run(method, backend: backend, params: params))
        }
        let service = EnvironmentDeploymentService(backend: backend, receipts: deploymentReceipts)
        if method == "first_run_detect" {
            let snapshot = try backend.snapshot()
            if transport.passwordWasSent {
                emit("SUCCESS", "SSH authenticated", ["kind": .string("credential_status"), "credential_kind": .string("ssh"), "status": .string("authenticated")])
            }
            let plan = DeploymentPlanBuilder.build(snapshot, profile: try EnvironmentProfile.bundled(forFXVersion: snapshot.fxVersion))
            if !reuseMaster {
                try SSHTransport.adoptReconnected(transport, configuration: request.configuration, context: context)
                keepMaster = true
            }
            return try scopedResult(["plan": try json(plan), "ssh_password_verified": .bool(transport.passwordWasSent)])
        }
        if method == "first_run_deploy" {
            guard let raw = params["deployment_plan"] else { throw CoreError("INVALID_ARGUMENT") }
            let plan = try JSONDecoder().decode(DeploymentPlan.self, from: JSONEncoder().encode(raw))
            let actual = try backend.snapshot()
            let policy = try EnvironmentProfile.bundled(forFXVersion: actual.fxVersion)
            guard actual.values["tool"] != GuestService.protonFX else { throw CoreError("PROTON_FX_HANDOFF_REQUIRED") }
            guard actual.values == plan.snapshot.values else { throw CoreError("CONFIG_CHANGED") }
            let rebuilt = DeploymentPlanBuilder.build(actual, profile: policy)
            guard plan.profileID == policy.id, plan.profileVersion == policy.version else { throw CoreError("PROFILE_INVALID") }
            guard plan.operations == rebuilt.operations else { throw CoreError("CONFIG_CHANGED") }
            let restartApproved = params["restart_vm_approved"]?.boolean == true
            let needsRestart = plan.executable.contains { $0.needsRestart }
            guard !needsRestart || restartApproved else { throw CoreError("CONFIRMATION_REQUIRED") }
            if needsRestart {
                let verification = try GuestPrivilegedExecutor.run(transport, operation: .verify, password: request.sudoPassword, context: context) {
                    let current = try backend.snapshot()
                    guard EnvironmentDeploymentService.identity(current, actual), current.values == actual.values else { throw CoreError("CONFIG_CHANGED") }
                    try EnvironmentDeploymentService.idle(current, requiresStoppedSteam: false)
                }
                if verification["password_verified"]?.boolean == true {
                    emit("SUCCESS", "Sudo authenticated", ["kind": .string("credential_status"), "credential_kind": .string("sudo"), "status": .string("authenticated")])
                }
            }
            let onComponent: (String, String) -> Void = { component, status in
                emit(status == "failed" ? "ERROR" : status == "deferred" ? "WARNING" : status == "done" ? "SUCCESS" : "INFO", "Deployment component",
                     ["kind": .string("deployment_component"), "component": .string(component), "status": .string(status)])
            }
            try markMutation()
            var receipt = try service.execute(plan, approved: Set(params["approved_steps"]?.array.compactMap(\.text) ?? []), context: context, componentProgress: onComponent) { status in
                emit("INFO", "Environment deployment", ["deployment_state": .string(status.rawValue)])
            }
            var active = backend
            var rebooted: SSHEnvironmentBackend?
            var keepReconnected = false
            defer { if !keepReconnected { rebooted?.transport.closeMaster() } }
            var result: [String: JSONValue] = [:]
            if restartApproved && needsRestart && [.Completed, .NeedsConfiguration].contains(receipt.state) {
                let before = try backend.snapshot()
                let connected = try SetupVMReboot.run(backend: backend, old: before, request: request, ticket: plan.id) { status in
                    emit("INFO", "VM configuration workflow", ["deployment_state": .string(status.rawValue)])
                }
                rebooted = connected; active = connected
                let after = try connected.snapshot()
                try SetupVMReboot.validateTransition(old: before, new: after)
                // Explicitly rebind existing receipts across this one verified machine reboot.
                // Originals and applied IDs remain unchanged for compare-and-swap recovery.
                var rebound = receipt.plan.snapshot; rebound.boot = after.boot; rebound.target = after.target
                receipt.plan = DeploymentPlan(id: receipt.plan.id, profileID: receipt.plan.profileID, profileVersion: receipt.plan.profileVersion,
                                              snapshot: rebound, operations: receipt.plan.operations)
                try deploymentReceipts.save(receipt)
                let reboundIdentity = try credentialTarget(params, context: context)["identity"]?.text
                guard let reboundIdentity else { throw CoreError("TARGET_CHANGED") }
                result["reboot_transition"] = .object(["from": .string(before.boot), "to": .string(after.boot), "host_identity": .string(reboundIdentity)])
                result["ssh_password_verified"] = .bool(connected.transport.passwordWasSent)
                let fresh = DeploymentPlanBuilder.build(after, profile: policy)
                let nextPlan = SetupVMReboot.approvedFollowup(original: plan, fresh: fresh)
                if !nextPlan.executable.isEmpty {
                    let nextService = EnvironmentDeploymentService(backend: connected, receipts: deploymentReceipts)
                    receipt = try nextService.execute(nextPlan, approved: Set(nextPlan.executable.map(\.id)), context: context, componentProgress: onComponent) { status in
                        emit("INFO", "Steam configuration after VM reboot", ["deployment_state": .string(status.rawValue)])
                    }
                }
            }
            result["receipt"] = try json(receipt)
            if [.Completed, .NeedsConfiguration].contains(receipt.state), let refreshed = try? active.snapshot() {
                result["next_plan"] = try json(DeploymentPlanBuilder.build(refreshed, profile: policy))
            }
            if let rebooted, [.Completed, .NeedsConfiguration].contains(receipt.state) {
                _ = try rebooted.hostIdentity()
                try SSHTransport.adoptReconnected(rebooted.transport, configuration: request.configuration, context: context)
                keepReconnected = true
                result["ssh_connected"] = .bool(true)
            }
            return try scopedResult(result, verifiedBy: active)
        }
        if method == "first_run_recover" {
            guard let id = params["receipt_id"]?.text.flatMap(UUID.init(uuidString:)) else { throw CoreError("INVALID_ARGUMENT") }
            try markMutation()
            return try scopedResult(["receipt": try json(service.recover(id, selected: Set(params["approved_steps"]?.array.compactMap(\.text) ?? [])))])
        }
        throw CoreError("INVALID_ARGUMENT")
    }
}


extension SSHEnvironmentBackend {
    private static let protonVersion = "proton-je-11.0-20261014-3"
    private static let protonURL = "https://github.com/jegglest/proton-je/releases/download/proton-je-11.0-20261014-3/proton-je-11.0-20261014-3.tar.xz"
    private static let protonArchiveHash = "aa5430696ca39451299e2f007ef652bc030e6419242776343d48947e21827485"
    private static let protonNTDLLHash = "a699b73899f8a3ae464dd5ee237dd1f1f1587287a0941fbab5934698d633cbfe"

    /// Install or roll back only the exact reviewed Proton release. The pinned archive hash
    /// authenticates the complete tar.xz bytes; extraction is confined to a private stage,
    /// rejects special files and escaping links, and the final move is atomic.
    func replaceProton(_ desired: String, expected: DeploymentSnapshot) throws {
        let live = try snapshot()
        guard EnvironmentDeploymentService.identity(live, expected), live.revision == expected.revision else { throw CoreError("CONFIG_CHANGED") }
        try EnvironmentDeploymentService.idle(live)
        guard live.fxVersion == "1.9.4", live.osVersion == "0.4.5", live.architecture == "aarch64" else { throw CoreError("BASELINE_UNAVAILABLE") }
        let profile = try EnvironmentProfile.bundled()
        guard let artifact = profile.artifacts.first(where: { $0.component == "proton" && $0.version == Self.protonVersion }),
              artifact.source == Self.protonURL, artifact.archiveSHA256 == Self.protonArchiveHash,
              artifact.files["files/lib/wine/x86_64-windows/ntdll.dll"] == Self.protonNTDLLHash else { throw CoreError("ARTIFACT_UNAPPROVED") }
        let script: String
        if desired == Self.protonNTDLLHash {
            guard live.values["component.proton"] == "missing" else { throw CoreError("COMPONENT_CONFLICT") }
            script = Self.protonInstallScript(boot: live.boot)
        } else if desired == "missing" {
            guard live.values["component.proton"] == Self.protonNTDLLHash else { throw CoreError("EXTERNAL_DRIFT") }
            script = Self.protonRollbackScript(boot: live.boot, suffix: UUID().uuidString)
        } else { throw CoreError("ARTIFACT_UNAPPROVED") }
        _ = try hostIdentity()
        let result = try transport.run(script, timeout: desired == "missing" ? 90 : 1_200, context: context)
        guard result.status == 0 else { throw CoreError(desired == "missing" ? "RECOVERY_REQUIRED" : "COMPONENT_INSTALL_FAILED") }
    }

    static func protonInstallScript(boot: String) -> String {
        """
        set -eu
        umask 077
        S="$HOME/.local/share/Steam"
        p="$S/compatibilitytools.d/\(protonVersion)"
        cache="$HOME/.cache/hd2-native"
        lock="$HOME/.hd2-native-deployment-lock"
        mkdir "$lock" || exit 80
        work=''
        cleanup(){ case "$work" in "$cache"/proton-stage.*) rm -rf -- "$work";; '') :;; *) exit 87;; esac; rmdir "$lock"; }
        trap cleanup EXIT HUP INT TERM
        [ "$(cat /proc/sys/kernel/random/boot_id)" = '\(boot)' ] || exit 81
        for n in steam reaper helldivers2.exe; do if pgrep -x "$n" >/dev/null; then exit 81; else [ "$?" -eq 1 ] || exit 81; fi; done
        walk="$p"; while [ "$walk" != / ]; do [ ! -L "$walk" ] || exit 81; walk=$(dirname "$walk"); done
        [ ! -e "$p" ] || exit 82
        mkdir -p "$cache"
        [ -d "$cache" ] && [ ! -L "$cache" ] || exit 82
        chmod 700 "$cache"
        work=$(mktemp -d "$cache/proton-stage.XXXXXXXX")
        archive="$work/archive.tar.xz"
        curl --fail --show-error --silent --location --proto '=https' --proto-redir '=https' --tlsv1.2 \
          --connect-timeout 15 --max-time 900 --speed-time 30 --speed-limit 1024 \
          --max-filesize 348245820 --output "$archive" '\(protonURL)'
        [ "$(wc -c < "$archive" | tr -d ' ')" = 348245820 ] || exit 83
        [ "$(sha256sum "$archive" | cut -d' ' -f1)" = '\(protonArchiveHash)' ] || exit 83
        mkdir "$work/unpack"
        tar --extract --xz --file "$archive" --directory "$work/unpack" --no-same-owner --no-same-permissions
        stage="$work/unpack/\(protonVersion)"
        [ -d "$stage" ] && [ ! -L "$stage" ] || exit 84
        [ "$(find "$work/unpack" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" = 1 ] || exit 84
        [ "$(find "$stage" -type f | wc -l | tr -d ' ')" = 5609 ] || exit 84
        [ "$(find "$stage" -type l | wc -l | tr -d ' ')" = 1896 ] || exit 84
        [ -z "$(find "$stage" ! -type d ! -type f ! -type l -print -quit)" ] || exit 84
        find "$stage" -type l -exec sh -c 'root=$1; shift; for link do resolved=$(realpath -m -- "$link") || exit 1; case "$resolved" in "$root"/*) :;; *) exit 1;; esac; done' sh "$stage" {} + || exit 84
        [ "$(sha256sum "$stage/proton" | cut -d' ' -f1)" = 4d8392f0ec4adebed83513589f4be30ad6a9c669230a94724a18dff0acdd203a ] || exit 85
        [ "$(sha256sum "$stage/compatibilitytool.vdf" | cut -d' ' -f1)" = 43a068c09d826c90c2a67147293a58b8289244cb34302cda89f19b8e6f0b0eaa ] || exit 85
        [ "$(sha256sum "$stage/toolmanifest.vdf" | cut -d' ' -f1)" = bb81d44a687cc6f4ea7ae05fa9f0502f35c48e462051809dce3b2a58492e3498 ] || exit 85
        [ "$(sha256sum "$stage/files/lib/wine/x86_64-windows/ntdll.dll" | cut -d' ' -f1)" = '\(protonNTDLLHash)' ] || exit 85
        [ "$(cat /proc/sys/kernel/random/boot_id)" = '\(boot)' ] || exit 81
        for n in steam reaper helldivers2.exe; do if pgrep -x "$n" >/dev/null; then exit 81; else [ "$?" -eq 1 ] || exit 81; fi; done
        [ ! -e "$p" ] || exit 82
        mkdir -p "$(dirname "$p")"
        mv "$stage" "$p"
        [ "$(sha256sum "$p/files/lib/wine/x86_64-windows/ntdll.dll" | cut -d' ' -f1)" = '\(protonNTDLLHash)' ] || exit 86
        """
    }

    static func protonRollbackScript(boot: String, suffix: String) -> String {
        """
        set -eu
        p="$HOME/.local/share/Steam/compatibilitytools.d/\(protonVersion)"
        retained="$p.hd2-recovered-\(suffix)"
        lock="$HOME/.hd2-native-deployment-lock"
        mkdir "$lock" || exit 80
        trap 'rmdir "$lock"' EXIT HUP INT TERM
        [ "$(cat /proc/sys/kernel/random/boot_id)" = '\(boot)' ] || exit 81
        for n in steam reaper helldivers2.exe; do if pgrep -x "$n" >/dev/null; then exit 81; else [ "$?" -eq 1 ] || exit 81; fi; done
        [ -d "$p" ] && [ ! -L "$p" ] && [ ! -e "$retained" ] || exit 82
        [ "$(sha256sum "$p/files/lib/wine/x86_64-windows/ntdll.dll" | cut -d' ' -f1)" = '\(protonNTDLLHash)' ] || exit 82
        mv "$p" "$retained"
        [ ! -e "$p" ] || exit 83
        """
    }

    /// Only the exact Guest interface set is writable. Linux conf/all cascades, so all
    /// interfaces (including originally unchanged ones) must be in both plan and receipt.
    func replaceIPv6(_ changes: [String: String], expected: DeploymentSnapshot) throws {
        let current = try snapshot()
        guard EnvironmentDeploymentService.identity(current, expected), current.revision == expected.revision else { throw CoreError("CONFIG_CHANGED") }
        try EnvironmentDeploymentService.idle(current)
        let originals = current.values.filter { $0.key.hasPrefix("ipv6.") }
        guard !originals.isEmpty, Set(changes.keys) == Set(originals.keys), changes.allSatisfy({ key, value in
            String(key.dropFirst(5)).range(of: "^[A-Za-z0-9_.:-]+$", options: .regularExpression) != nil && ["0", "1"].contains(value)
        }) else { throw CoreError("PROFILE_NOT_APPLICABLE") }
        let before = Dictionary(uniqueKeysWithValues: originals.map { (String($0.key.dropFirst(5)), $0.value) })
        let after = Dictionary(uniqueKeysWithValues: changes.map { (String($0.key.dropFirst(5)), $0.value) })
        _ = try GuestPrivilegedExecutor.run(transport,
            operation: .networkIPv6(boot: current.boot, before: before, after: after),
            password: sudoPassword, approved: true, context: context) {
                let live = try self.snapshot()
                guard EnvironmentDeploymentService.identity(live, current) else { throw CoreError("TARGET_CHANGED") }
                try EnvironmentDeploymentService.idle(live)
            }
    }
}

/// Steam's own in-memory settings API, reached only through this setup-owned SSH tunnel.
/// No external websocket endpoint, process start, or Steam shutdown is permitted here.
enum SteamSetupClient {
    final class ReplyBox<T>: @unchecked Sendable {
        let lock = NSLock()
        var value: Result<T, Error>?
        func set(_ result: Result<T, Error>) { lock.lock(); value = result; lock.unlock() }
        func get() -> Result<T, Error>? { lock.lock(); defer { lock.unlock() }; return value }
    }
    static func wait<T>(context: CoreContext, action: @escaping @Sendable () async throws -> T) throws -> T {
        let box = ReplyBox<T>()
        let task = Task.detached { do { box.set(.success(try await action())) } catch { box.set(.failure(error)) } }
        defer { task.cancel() }
        let end = CoreClock.monotonic + 20
        while true {
            try context.check()
            if let result = box.get() { return try result.get() }
            guard CoreClock.monotonic < end else { throw CoreError("STEAM_API_UNAVAILABLE") }
            Thread.sleep(forTimeInterval: 0.025)
        }
    }
    static func endpoint(_ text: String, port: Int) throws -> URL {
        guard var parts = URLComponents(string: text), parts.scheme == "ws",
              ["127.0.0.1", "localhost", "[::1]", "::1"].contains(parts.host ?? ""),
              [8080, port].contains(parts.port ?? 0), parts.user == nil, parts.password == nil,
              parts.path.hasPrefix("/devtools/page/"), parts.query == nil, parts.fragment == nil else { throw CoreError("STEAM_API_UNAVAILABLE") }
        parts.host = "127.0.0.1"; parts.port = port
        guard let url = parts.url else { throw CoreError("STEAM_API_UNAVAILABLE") }; return url
    }
    static func evaluate(_ expression: String, port: Int, context: CoreContext) throws -> [String: JSONValue] {
        try wait(context: context) {
            let config = URLSessionConfiguration.ephemeral
            config.connectionProxyDictionary = [:]; config.timeoutIntervalForRequest = 15
            let session = URLSession(configuration: config); defer { session.invalidateAndCancel() }
            let (data, response) = try await session.data(from: URL(string: "http://127.0.0.1:\(port)/json/list")!)
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < CoreLimits.maxSmallFile,
                  let pages = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let page = pages.first(where: { $0["title"] as? String == "SharedJSContext" }),
                  let address = page["webSocketDebuggerUrl"] as? String else { throw CoreError("STEAM_API_UNAVAILABLE") }
            let socket = session.webSocketTask(with: try endpoint(address, port: port))
            socket.maximumMessageSize = CoreLimits.maxSmallFile
            socket.resume(); defer { socket.cancel(with: .normalClosure, reason: nil) }
            let payload: [String: Any] = ["id": 1, "method": "Runtime.evaluate", "params": ["expression": expression, "returnByValue": true, "awaitPromise": true]]
            let encoded = try JSONSerialization.data(withJSONObject: payload)
            try await socket.send(.string(String(decoding: encoded, as: UTF8.self)))
            for _ in 0..<32 {
                let message = try await socket.receive()
                let bytes: Data
                switch message { case .data(let d): bytes = d; case .string(let s): bytes = Data(s.utf8); @unknown default: throw CoreError("STEAM_API_UNAVAILABLE") }
                guard bytes.count <= CoreLimits.maxSmallFile, let reply = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { throw CoreError("STEAM_API_UNAVAILABLE") }
                if reply["id"] as? Int != 1 { continue }
                guard reply["error"] == nil, let result = reply["result"] as? [String: Any] else { throw CoreError("STEAM_CDP_PROTOCOL_ERROR") }
                if let exception = result["exceptionDetails"] as? [String: Any] {
                    let description = ((exception["exception"] as? [String: Any])?["description"] as? String) ?? ""
                    let codes = ["game_running":"GAME_RUNNING", "running_state_unavailable":"STEAM_RUNNING_STATE_UNAVAILABLE", "changed":"CONFIG_CHANGED", "tool_unconfirmed":"STEAM_TOOL_UNCONFIRMED", "tool_read_unavailable":"STEAM_TOOL_READ_FAILED", "tool_api_unavailable":"STEAM_TOOL_API_UNAVAILABLE"]
                    throw CoreError(codes.first { description.contains($0.key) }?.value ?? "STEAM_SCRIPT_FAILED")
                }
                guard let value = (result["result"] as? [String: Any])?["value"] as? String,
                      let decoded = value.data(using: .utf8) else { throw CoreError("STEAM_API_UNAVAILABLE") }
                return try JSONDecoder().decode([String: JSONValue].self, from: decoded)
            }
            throw CoreError("STEAM_API_UNAVAILABLE")
        }
    }
    static let runtime4InstallExpression = #"""
    (() => {
      const console = globalThis.SteamClient?.Console;
      if (typeof console?.ExecCommand !== "function") return JSON.stringify({requested: false});
      console.ExecCommand("app_install 4183110");
      return JSON.stringify({requested: true});
    })()
    """#

    static func launchExpression(previous: String? = nil, desired: String? = nil) -> String {
        let input = CoreJSON.encode(.object(["previous": previous.map(JSONValue.string) ?? .null, "desired": desired.map(JSONValue.string) ?? .null]))
        return #"""
        (async()=>{
          const {previous,desired}=PAYLOAD;
          if(typeof SteamClient?.Apps?.SetAppLaunchOptions!=="function" || typeof appDetailsStore?.RegisterForAppData!=="function") throw Error('unavailable');
          let observed=null;
          const sub=appDetailsStore.RegisterForAppData(553850,d=>{if(d && typeof d.strLaunchOptions==="string") observed=d.strLaunchOptions;});
          try {
            for(let i=0;i<30 && observed===null;i++) await new Promise(r=>setTimeout(r,200));
            if(observed===null) throw Error('unavailable');
            if(desired===null) return JSON.stringify({launch:observed});
            const running = Array.isArray(globalThis.SteamUIStore?.RunningApps) ? SteamUIStore.RunningApps :
              typeof globalThis.SteamClient?.GameSessions?.GetRunningApps==='function' ? await SteamClient.GameSessions.GetRunningApps() : null;
            if(!Array.isArray(running)) throw Error('running_state_unavailable');
            if(running.length) throw Error('game_running');
            if(observed===desired) return JSON.stringify({saved:true});
            if(observed!==previous) throw Error('changed');
            SteamClient.Apps.SetAppLaunchOptions(553850,desired);
            for(let i=0;i<30;i++) {
              if(observed===desired) return JSON.stringify({saved:true});
              await new Promise(r=>setTimeout(r,200));
            }
            throw Error('unconfirmed');
          } finally {sub.unregister();}
        })()
        """#.replacingOccurrences(of: "PAYLOAD", with: input)
    }
    static func toolExpression(desired: String? = nil, previous: String? = nil) -> String {
        let payload = CoreJSON.encode(.object(["desired": desired.map(JSONValue.string) ?? .null, "previous": previous.map(JSONValue.string) ?? .null]))
        return #"""
        (async()=>{
          const {desired,previous}=PAYLOAD;
          if(typeof globalThis.appDetailsStore?.RegisterForAppData!=='function' || typeof globalThis.SteamClient?.Apps?.SpecifyCompatTool!=='function') throw Error('tool_api_unavailable');
          let tool=null,display='';
          const sub=appDetailsStore.RegisterForAppData(553850,d=>{if(d && typeof d.strCompatToolName==='string'){tool=d.strCompatToolName;display=d.strCompatToolDisplayName||'';}});
          try {
            for(let i=0;i<30 && tool===null;i++) await new Promise(r=>setTimeout(r,200));
            if(tool===null) throw Error('tool_read_unavailable');
            if(desired===null) return JSON.stringify({tool,display});
            const running = Array.isArray(globalThis.SteamUIStore?.RunningApps) ? SteamUIStore.RunningApps :
              typeof globalThis.SteamClient?.GameSessions?.GetRunningApps==='function' ? await SteamClient.GameSessions.GetRunningApps() : null;
            if(!Array.isArray(running)) throw Error('running_state_unavailable');
            if(running.length) throw Error('game_running');
            if(tool===desired && display) return JSON.stringify({saved:true});
            if(tool!==previous) throw Error('changed');
            SteamClient.Apps.SpecifyCompatTool(553850,desired);
            for(let i=0;i<30;i++) {
              if(tool===desired && display) return JSON.stringify({saved:true});
              await new Promise(r=>setTimeout(r,200));
            }
            throw Error('tool_unconfirmed');
          } finally {sub.unregister();}
        })()
        """#.replacingOccurrences(of: "PAYLOAD", with: payload)
    }
}

/// One explicitly approved graceful reboot, never a forced FX stop or reboot retry.
/// Durable phase records contain identity and receipt IDs only, never credentials.
enum SetupVMReboot {
    static func reconnectMayWait(_ error: CoreError) -> Bool {
        error.code == "FX_IDENTITY_UNVERIFIED" &&
            ["ssh_listener_not_ready", "network_not_ready"].contains(error.details["reason"]?.text ?? "")
    }
    static func hasCompletedReceipt(for snapshot: DeploymentSnapshot) -> Bool {
        guard UUID(uuidString: snapshot.boot) != nil,
              let machine = snapshot.facts["machine_id"], machine.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil,
              let executable = snapshot.facts["fx_executable_sha256"], ApprovedArtifact.hash(executable),
              let connection = snapshot.facts["ssh_connection"], ApprovedArtifact.hash(connection) else { return false }
        let directory = CoreFS.nativeData().appendingPathComponent("environment-reboots", isDirectory: true)
        guard let receipts = try? NativeCoreService.deploymentReceipts.list(), receipts.count <= 1024 else { return false }
        return receipts.contains { receipt in
            let previous = receipt.plan.snapshot
            guard previous.facts["fx_path"] == snapshot.facts["fx_path"],
                  previous.facts["machine_id"] == snapshot.facts["machine_id"],
                  previous.facts["fx_executable_sha256"] == snapshot.facts["fx_executable_sha256"],
                  previous.facts["ssh_connection"] == snapshot.facts["ssh_connection"] else { return false }
            let file = directory.appendingPathComponent(receipt.id.uuidString + ".json")
            guard !FileManager.default.isSymbolicLink(atPath: file.path),
                  let data = try? Data(contentsOf: file), data.count < 16_384,
                  let record = try? JSONDecoder().decode([String: JSONValue].self, from: data) else { return false }
            if record["state"]?.text == "completed" {
                return previous.target == snapshot.target && previous.boot == snapshot.boot &&
                    record["new_boot"]?.text == snapshot.boot && record["machine_id"]?.text == snapshot.facts["machine_id"]
            }
            var transitionSource = previous
            if previous.boot == snapshot.boot, previous.target == snapshot.target, let originalBoot = record["old_boot"]?.text {
                transitionSource.boot = originalBoot
            }
            guard record["state"]?.text == "attention_required", record["error"]?.text == "FX_IDENTITY_UNVERIFIED",
                  record["old_boot"]?.text == transitionSource.boot, record["machine_id"]?.text == machine,
                  snapshot.facts["steam_api"] == "available", snapshot.facts["steam_tool_api"] == "available",
                  !receipt.applied.isEmpty, receipt.pending == nil,
                  Set(receipt.applied).isSubset(of: Set(receipt.plan.operations.filter { !$0.changes.isEmpty }.map(\.id))),
                  receipt.plan.operations.filter({ receipt.applied.contains($0.id) }).allSatisfy({ operation in
                      operation.changes.allSatisfy { snapshot.values[$0.key] == $0.value }
                  }), (try? validateTransition(old: transitionSource, new: snapshot)) != nil else { return false }
            // Recognition is based on a fresh authenticated snapshot, never a local
            // completion flag. Rebind originals for recovery without repeating reboot.
            do {
                let lock = try CoreFileLock.acquire(directory.appendingPathComponent(".reboot.lock")); defer { lock.release() }
                var rebound = previous; rebound.boot = snapshot.boot; rebound.target = snapshot.target
                var updated = receipt
                updated.plan = DeploymentPlan(id: receipt.plan.id, profileID: receipt.plan.profileID, profileVersion: receipt.plan.profileVersion,
                                              snapshot: rebound, operations: receipt.plan.operations)
                try NativeCoreService.deploymentReceipts.save(updated)
                var completed = record
                completed["state"] = .string("completed"); completed["new_boot"] = .string(snapshot.boot)
                try CoreFS.atomicWrite(try JSONEncoder().encode(completed), to: file)
                return true
            } catch { return false }
        }
    }
    static func validateTransition(old: DeploymentSnapshot, new: DeploymentSnapshot) throws {
        guard old.fxVersion == new.fxVersion, old.osVersion == new.osVersion,
              let digest = old.facts["fx_executable_sha256"], ApprovedArtifact.hash(digest), new.facts["fx_executable_sha256"] == digest,
              let connection = old.facts["ssh_connection"], ApprovedArtifact.hash(connection), new.facts["ssh_connection"] == connection,
              let path = old.facts["fx_path"], !path.isEmpty, new.facts["fx_path"] == path,
              old.architecture == new.architecture, old.boot != new.boot, UUID(uuidString: new.boot) != nil,
              let machine = old.facts["machine_id"], machine.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil,
              new.facts["machine_id"] == machine else { throw CoreError("TARGET_CHANGED") }
    }
    static func approvedFollowup(original: DeploymentPlan, fresh: DeploymentPlan) -> DeploymentPlan {
        let approved = Set(original.executable.map(\.id))
        let operations = fresh.operations.filter { operation in
            guard approved.contains(operation.id), !operation.changes.isEmpty,
                  let before = original.operations.first(where: { $0.id == operation.id }), before.changes == operation.changes else { return false }
            return operation.changes.keys.allSatisfy { fresh.snapshot.values[$0] == original.snapshot.values[$0] }
        }
        return DeploymentPlan(id: UUID(), profileID: fresh.profileID, profileVersion: fresh.profileVersion, snapshot: fresh.snapshot, operations: operations)
    }
    static func wait(context: CoreContext, seconds: TimeInterval, condition: () throws -> Bool) throws {
        let end = CoreClock.monotonic + seconds
        while true {
            try context.check()
            if try condition() { return }
            guard CoreClock.monotonic < end else { throw CoreError("VM_RECONNECT_TIMEOUT") }
            for _ in 0..<10 { try context.check(); Thread.sleep(forTimeInterval: 0.1) }
        }
    }
    static func run(backend: SSHEnvironmentBackend, old: DeploymentSnapshot, request: LaunchRequest,
                    ticket: UUID, progress: (DeploymentState) -> Void) throws -> SSHEnvironmentBackend {
        let store = CoreFS.nativeData().appendingPathComponent("environment-reboots", isDirectory: true)
        try CoreFS.ensurePrivateDirectory(store)
        let lock = try CoreFileLock.acquire(store.appendingPathComponent(".reboot.lock")); defer { lock.release() }
        let file = store.appendingPathComponent(ticket.uuidString + ".json")
        guard !FileManager.default.fileExists(atPath: file.path), let machine = old.facts["machine_id"],
              machine.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil else { throw CoreError("VM_REBOOT_UNCONFIRMED") }
        var record: [String: JSONValue] = ["receipt": .string(ticket.uuidString), "target": .string(old.target), "old_boot": .string(old.boot), "machine_id": .string(machine), "state": .string("prepared")]
        func save(_ state: String) throws {
            record["state"] = .string(state); try CoreFS.atomicWrite(try JSONEncoder().encode(record), to: file)
            let handle = try FileHandle(forWritingTo: file); defer { try? handle.close() }; try handle.synchronize()
            let fd = open(store.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            guard fd >= 0 else { throw CoreError("WRITE_FAILED") }; defer { close(fd) }
            guard fsync(fd) == 0 else { throw CoreError("WRITE_FAILED") }
        }
        try save("prepared")
        progress(.Rebooting)
        do {
            _ = try GuestPrivilegedExecutor.run(backend.transport, operation: .reboot(boot: old.boot, machine: machine, ticket: ticket),
                    password: request.sudoPassword, approved: true, context: request.context) {
                let current = try backend.snapshot()
                guard EnvironmentDeploymentService.identity(current, old), current.values == old.values,
                      current.facts["machine_id"] == machine else { throw CoreError("TARGET_CHANGED") }
                try EnvironmentDeploymentService.idle(current, requiresStoppedSteam: false)
            }
            try save("reboot_scheduled")
            // Observe the old SSH connection going away. Merely seeing a TCP listener is
            // insufficient: FX's host listener can survive the Guest reboot.
            try wait(context: request.context, seconds: 90) {
                do {
                    let result = try backend.transport.run("cat /proc/sys/kernel/random/boot_id", timeout: 5, context: request.context)
                    if result.status != 0 { return true }
                    return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) != old.boot
                } catch let error as CoreError {
                    if ["CANCELLED", "TARGET_CHANGED", "CONFIG_CHANGED"].contains(error.code) { throw error }
                    return true
                }
            }
            backend.transport.closeMaster()
            progress(.Reconnecting); try save("waiting_for_ssh")
            var connected: SSHEnvironmentBackend?
            try wait(context: request.context, seconds: 240) {
                let endpoint = {
                    try LaunchService.endpointIdentity(fx: backend.fx, gvproxy: LaunchResources.gvproxyBinary!, transport: backend.transport, context: request.context)
                }
                let initial: String
                do {
                    initial = try endpoint()
                } catch let error as CoreError {
                    if reconnectMayWait(error) { return false }
                    throw error
                }
                let banner = try CoreProcess.run("/usr/bin/nc", ["-G", "2", "-w", "2", backend.transport.settings.host, String(backend.transport.settings.port)], timeout: 3, context: request.context)
                guard banner.stdout.hasPrefix("SSH-2.0-") else { return false }
                var settings = backend.transport.settings
                settings.socketPath = "/tmp/hd2fx-setup-reboot-\(getuid())-\(UUID().uuidString).sock"
                settings.cdpLocalPort = Int.random(in: 30000...59000)
                let transport = SSHTransport(settings: settings)
                transport.setSecret(password: request.password, passphrase: request.passphrase)
                do {
                    try transport.connectOnce(context: request.context) {
                        guard try endpoint() == initial else { throw CoreError("FX_IDENTITY_UNVERIFIED") }
                    }
                } catch let error as CoreError {
                    transport.closeMaster()
                    if transport.passwordWasSent || !["SSH_CONNECTION_REFUSED", "SSH_CONNECTION_UNREACHABLE", "SSH_CONNECTION_TIMEOUT"].contains(error.code) { throw error }
                    return false
                }
                let next = try SSHEnvironmentBackend(fx: backend.fx, transport: transport, context: request.context, revision: backend.configurationRevision)
                next.sudoPassword = request.sudoPassword; next.restartCompleted = true
                do {
                    let snapshot = try next.snapshot()
                    try validateTransition(old: old, new: snapshot)
                    next.expectedGuestBoot = snapshot.boot
                    record["new_boot"] = .string(snapshot.boot)
                    connected = next
                } catch { transport.closeMaster(); throw error }
                return true
            }
            guard let connected else { throw CoreError("VM_RECONNECT_TIMEOUT") }
            do {
                progress(.CheckingSteam); try save("ssh_reauthenticated")
                try wait(context: request.context, seconds: 150) {
                    let snapshot = try connected.snapshot()
                    return snapshot.steamRunning && snapshot.facts["steam_api"] == "available" && snapshot.facts["steam_tool_api"] == "available"
                }
                try save("completed")
                return connected
            } catch { connected.transport.closeMaster(); throw error }
        } catch {
            // Never repeat a reboot after an ambiguous acknowledgement or lost connection.
            record["error"] = .string((error as? CoreError)?.code ?? "VM_REBOOT_FAILED")
            try save("attention_required")
            throw error
        }
    }
}

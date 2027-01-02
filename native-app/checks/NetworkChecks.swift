#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
import Foundation
@main struct NetworkChecks {
 static var count = 0
 static func check(_ condition: Bool, _ name: String) { if !condition { fatalError("FAIL " + name) }; count += 1; print("PASS " + name) }
 static func expect(_ code: String, _ name: String, _ body: () throws -> Void) {
  do { try body(); fatalError("FAIL " + name) } catch let e as CoreError { check(e.code == code, name + " [" + e.code + "]") } catch { fatalError("unexpected \(error)") }
 }
 static func main() throws {
  let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("hd2-network-fixture-" + UUID().uuidString)
  setenv("HD2FX_NATIVE_TEST_ROOT", root.path, 1); defer { try? FileManager.default.removeItem(at: root) }
  let masked = CoreRedaction.scrubReport("16:42:18 [2001:4860:4860::8888] ::1 1.1.1.1 ::ffff:8.8.4.4")
  check(masked == "16:42:18 [[IP]] [IP] [IP] [IP]", "IPv6, mapped and IPv4 redacted without masking time")
  let report = try DiagnosticsStore.exportNetwork([["note":.string("2001:db8:1:2:3:4:5:6")]], windows:["peer":.string("8.8.8.8")])
  let exported = try String(contentsOfFile: report["export"]!.text!, encoding:.utf8)
  check(!exported.contains("2001:") && !exported.contains("8.8.8.8"), "export sanitizes both rows and metadata")
  let boot = UUID().uuidString
  let initial = ["all":"0", "default":"0", "eth0":"0", "lo":"0", "veth-test":"1"]
  var current = GuestIPv6Snapshot(boot: boot, values: initial)
  check(current.status == "enabled", "four controls enabled, other interface preserved")
  check(GuestIPv6Snapshot(boot: boot, values: initial.mapValues { _ in "1" }).status == "disabled", "disabled")
  var mixed = initial; mixed["eth0"] = "1"
  check(GuestIPv6Snapshot(boot: boot, values: mixed).status == "mixed", "mixed not repaired")
  check(GuestIPv6Snapshot(boot: boot, values: [:]).status == "unknown", "missing means unknown")
  check(!GuestIPv6Snapshot.validName("..") && !GuestIPv6Snapshot.validName("eth0/../../"), "interface traversal rejected")
  let t = SSHTransport.make(ConfigurationService.defaults())
  let session = GuestSession(boot: boot, identitySignature: "fixture-target", plan: [:])
  var bound = SteamOSNetworkService.Bound(transport: t, session: session, fx: root, context: CoreContext(timeout: 100))
  bound.identityProbe = { _ in }; bound.readProbe = { _ in current }; bound.idleProbe = { _ in }
  var calls = 0
  let apply: (GuestIPv6Snapshot, [String:String], CoreContext) throws -> Void = { snapshot, values, _ in
   check(snapshot == current, "executor receives compare-and-swap before snapshot"); calls += 1; current = GuestIPv6Snapshot(boot: boot, values: values)
  }
  let plan = try SteamOSNetworkService.preview(bound, enabled: false)
  check(plan["after"]?.object["veth-test"]?.text == "1", "preview preserves nonprimary interfaces")
  expect("CONFIRMATION_REQUIRED", "cancel causes no write") { _ = try SteamOSNetworkService.apply(bound, plan: plan, password: nil, confirmed: false, executor: apply) }
  check(calls == 0, "zero writes after cancellation")
  let done = try SteamOSNetworkService.apply(bound, plan: plan, password: nil, confirmed: true, executor: apply)
  check(current.status == "disabled" && done["status"]?.text == "disabled", "disable plus readback")
  let backup = done["backup_path"]!.text!
  let saved = try SteamOSNetworkService.load(backup)
  check(saved["before"]?.object == initial.mapValues(JSONValue.string), "complete durable prewrite backup")
  let unchanged = try SteamOSNetworkService.preview(bound, enabled: false)
  let previous = calls
  _ = try SteamOSNetworkService.apply(bound, plan: unchanged, password: nil, confirmed: true, executor: apply)
  check(calls == previous, "idempotent no auth or writes")
  var reconnected = bound
  reconnected.stableTarget = "fixture-target"
  check(reconnected.receiptIdentity == bound.receiptIdentity, "same stable target can reuse trusted receipt after SSH reconnect")
  let restore = try SteamOSNetworkService.preview(bound, enabled: nil, backup: backup)
  _ = try SteamOSNetworkService.apply(bound, plan: restore, password: nil, confirmed: true, executor: apply)
  check(current.values == initial, "manual restore exact original values")
  expect("UNTRUSTED_BACKUP", "no trusted snapshot forbids restore") { _ = try SteamOSNetworkService.preview(bound, enabled: nil, backup: root.appendingPathComponent("fake.json").path) }
  let enablePlan = try SteamOSNetworkService.preview(bound, enabled: true)
  check(enablePlan["changed"]?.boolean == false, "enable already enabled is no-op")
  current = GuestIPv6Snapshot(boot: boot, values: initial.mapValues { _ in "1" })
  let enable = try SteamOSNetworkService.preview(bound, enabled: true)
  _ = try SteamOSNetworkService.apply(bound, plan: enable, password: nil, confirmed: true, executor: apply)
  check(current.status == "enabled", "user enables IPv6")
  current = GuestIPv6Snapshot(boot: boot, values: initial)
  let authPlan = try SteamOSNetworkService.preview(bound, enabled: false)
  var rejectedCalls = 0
  expect("SUDO_AUTH_FAILED", "rejected password is never retried as recovery") {
   _ = try SteamOSNetworkService.apply(bound, plan: authPlan, password: "fixture-wrong-synthetic", confirmed: true, executor: { _,_,_ in
    rejectedCalls += 1
    var external = current.values; external["all"] = "1"; current = GuestIPv6Snapshot(boot: boot, values: external)
    throw CoreError("SUDO_AUTH_FAILED")
   })
  }
  check(rejectedCalls == 1, "one authentication attempt despite concurrent external value change")
  current = GuestIPv6Snapshot(boot: boot, values: initial)
  let failurePlan = try SteamOSNetworkService.preview(bound, enabled: false)
  var failures = 0
  let partial: (GuestIPv6Snapshot,[String:String],CoreContext) throws -> Void = { _,values,_ in
   failures += 1
   if failures == 1 { var part = current.values; part["all"] = "1"; current = GuestIPv6Snapshot(boot: boot, values: part); throw CoreError("IPV6_APPLY_FAILED") }
   current = GuestIPv6Snapshot(boot: boot, values: values)
  }
  do { _ = try SteamOSNetworkService.apply(bound, plan: failurePlan, password: nil, confirmed: true, executor: partial); fatalError("must fail") }
  catch let e as CoreError { check(e.details["recovery_status"]?.text == "rolled_back" && current.values == initial, "partial failure automatically restored and verified") }
  var remainingBackup = ""
  do { _ = try SteamOSNetworkService.apply(bound, plan: failurePlan, password: nil, confirmed: true, executor: { _,_,_ in
    var part = current.values; part["all"] = "1"; current = GuestIPv6Snapshot(boot: boot, values: part); throw CoreError("IPV6_APPLY_FAILED")
   }); fatalError("must fail") }
  catch let e as CoreError { remainingBackup = e.details["backup_path"]!.text!; check(e.details["recovery_status"]?.text == "restore_required" && e.details["actual_values"]?.object["all"]?.text == "1", "failed recovery exposes actual residue") }
  let recoverPartial = try SteamOSNetworkService.preview(bound, enabled: nil, backup: remainingBackup)
  _ = try SteamOSNetworkService.apply(bound, plan: recoverPartial, password: nil, confirmed: true, executor: apply)
  check(current.values == initial, "manual recovery from partial application")
  var changed = failurePlan; changed["fx_identity"] = .string("wrong")
  expect("CONFIG_CHANGED", "target mismatch prevents mutation") { _ = try SteamOSNetworkService.apply(bound, plan: changed, password: nil, confirmed: true, executor: apply) }
  bound.identityProbe = { _ in throw CoreError("FX_ENTRY_MISMATCH") }
  expect("FX_ENTRY_MISMATCH", "identity verification required") { _ = try SteamOSNetworkService.preview(bound, enabled: true) }
  bound.identityProbe = { _ in }
  let after = current.desired(enabled: false)
  let script = try GuestPrivilegedExecutor.script(.networkIPv6(boot: boot, before: current.values, after: after))
  check(script.contains("exit 76") && script.contains("veth-test") && script.contains("pgrep"), "production privileged script guards interface drift and active game")
  check(!script.contains("sysctl.d") && !script.contains("sudoers"), "no persistent config or sudo policy edits")
  let syntax = try CoreProcess.run("/bin/sh", ["-n", "-c", script], timeout: 3)
  check(syntax.status == 0, "actual production shell quoting parses")
  let proc = root.appendingPathComponent("proc")
  let bootFile = proc.appendingPathComponent("sys/kernel/random/boot_id")
  try FileManager.default.createDirectory(at: bootFile.deletingLastPathComponent(), withIntermediateDirectories: true)
  try Data((boot + "\n").utf8).write(to: bootFile)
  for (key,value) in current.values {
   let file = proc.appendingPathComponent("sys/net/ipv6/conf/" + key + "/disable_ipv6")
   try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
   try Data((value + "\n").utf8).write(to: file)
  }
  let shim = root.appendingPathComponent("sudo-fixture")
  let synthetic = "fixture-network-secret"
  let shimBody = """
  #!/bin/sh
  while [ "$#" -gt 0 ]; do
    case "$1" in -k|-S) shift;; -p) printf '%s' "$2" >&2; shift 2;; --) shift; break;; *) exit 99;; esac
  done
  IFS= read -r supplied
  [ "$supplied" = 'fixture-network-secret' ] || exit 1
  exec "$@"
  """
  try Data(shimBody.utf8).write(to: shim)
  try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:shim.path)
  let runner: ([String],String?,CoreContext)throws->CoreProcessResult = { args,input,context in
   check(!args.joined().contains(synthetic), "production IPv6 executor keeps secret out of argv")
   let remote = args.last!.replacingOccurrences(of: "LC_ALL=C sudo ", with: "LC_ALL=C " + GuestPrivilegedExecutor.quote(shim.path) + " ").replacingOccurrences(of:"/proc/",with:proc.path + "/")
   return try CoreProcess.run("/bin/sh",["-c",remote],input:input,timeout:3,context:context)
  }
  let actual = try GuestPrivilegedExecutor.run(t, operation:.networkIPv6(boot:boot,before:current.values,after:after), password:synthetic,approved:true,context:CoreContext(timeout:5),verifyTarget:{},process:runner)
  check(actual["password_verified"]?.boolean == true, "actual production IPv6 shell executed through independent auth fixture")
  for (key,value) in after {
   let observed = try String(contentsOf:proc.appendingPathComponent("sys/net/ipv6/conf/" + key + "/disable_ipv6")).trimmingCharacters(in:.whitespacesAndNewlines)
   check(observed == value, "production shell readback " + key)
  }
  expect("CONFIG_CHANGED", "privileged command rechecks old values before writing") {
   _ = try GuestPrivilegedExecutor.run(t,operation:.networkIPv6(boot:boot,before:current.values,after:after),password:synthetic,approved:true,context:CoreContext(timeout:5),verifyTarget:{},process:runner)
  }
  let nonce = Array<UInt8>(0..<12)
  var response = STUNBinding.requestBytes(transaction: nonce); response[0] = 1; response[1] = 1
  check(STUNBinding.matchesSuccess(Data(response), transaction: nonce), "STUN response transaction matched")
  var wrong = response; wrong[8] = 100
  check(!STUNBinding.matchesSuccess(Data(wrong), transaction: nonce), "wrong STUN transaction rejected")
  wrong = response; wrong[3] = 8
  check(!STUNBinding.matchesSuccess(Data(wrong), transaction: nonce), "truncated STUN attributes rejected")
  let curl = NetworkDiagnosticsService.curlArgs(host: "store.steampowered.com", proxy: "http://127.0.0.1:7890")
  check(!curl.contains("--insecure") && curl.contains("--disable") && curl.contains("--max-time"), "TLS certificate checks retained with bounded timeout")
  let tlsPass = CoreProcessResult(status: 0, stdout: "0.025", stderr: "", timedOut: false)
  let tlsFail = CoreProcessResult(status: 60, stdout: "", stderr: "certificate rejected", timedOut: false)
  check(NetworkDiagnosticsService.classifyCurl(tlsPass) == .pass && NetworkDiagnosticsService.classifyCurl(tlsFail) == .fail, "TLS success and certificate failure")
  check(NetworkDiagnosticsService.classifyCurl(CoreProcessResult(status: 28, stdout: "", stderr: "", timedOut: false)) == .timeout, "timeout inconclusive distinct from fail")
  var guestCalls = 0
  let guest: (String,TimeInterval,CoreContext)throws->CoreProcessResult = { script,_,_ in
   guestCalls += 1
   check(!script.contains("sudo") && !script.contains("disable_ipv6") && !script.contains("sysctl -w") && !script.contains("systemctl"), "diagnostic has no configuration mutator")
   if script.contains("printf 'idle'") { return CoreProcessResult(status: 0, stdout: "idle", stderr: "", timedOut: false) }
   if script.contains("curl") { return tlsPass }
   if script.contains("AF_INET") {
    let hex = script.components(separatedBy: "fromhex(\"")[1].prefix(40)
    var reply = stride(from: 0, to: 40, by: 2).map { UInt8(String(hex.dropFirst($0).prefix(2)), radix: 16)! }
    reply[0] = 1; reply[1] = 1; reply[3] = 12
    let ipv4Attribute: [UInt8] = [0, 0x20, 0, 8, 0, 1, 0x21, 0x13, 8 ^ 0x21, 8 ^ 0x12, 4 ^ 0xa4, 4 ^ 0x42]
    reply += ipv4Attribute
    return CoreProcessResult(status: 0, stdout: Data(reply).base64EncodedString(), stderr: "", timedOut: false)
   }

   return CoreProcessResult(status: 0, stdout: "InDatagrams=2\nOutDatagrams=3\ngame_sockets=0\nconnected_sockets=0\n", stderr: "", timedOut: false)
  }
  let result = try NetworkDiagnosticsService.run(bound: nil, bindingFailure: nil, context: CoreContext(timeout: 30), emit: { _,_,_ in }, hostProbe: { _,_ in tlsPass }, guestProbe: guest, fixtureEndpoint: ("localhost", 3478))
  check(result["items"]!.array.allSatisfy { $0.object["status"]?.text == "PASS" }, "all four real probe algorithms with controlled responses")
  check(result["multiplayer"]?.text == "NOT_TESTED", "probe pass never becomes multiplayer pass")
  let paused = try NetworkDiagnosticsService.run(bound: nil, bindingFailure: "SSH_DISCONNECTED", context: CoreContext(timeout: 5), emit: { _,_,_ in })
  check(paused["items"]!.array.allSatisfy { $0.object["status"]?.text == "PAUSED" }, "disconnected Guest pauses without authentication or sudo")
  let cancel = CoreContext(timeout: 5); cancel.cancel()
  expect("CANCELLED", "user cancels diagnosis") { _ = try NetworkDiagnosticsService.run(bound: nil, bindingFailure: nil, context: cancel, emit: { _,_,_ in }) }
  let fail = try NetworkDiagnosticsService.run(bound: nil, bindingFailure: nil, context: CoreContext(timeout: 30), emit: { _,_,_ in }, hostProbe: { _,_ in tlsFail }, guestProbe: { script,_,_ in
   if script.contains("printf 'idle'") { return CoreProcessResult(status: 0, stdout: "idle", stderr: "", timedOut: false) }
   return CoreProcessResult(status: script.contains("curl") ? 60 : 124, stdout: "", stderr: "", timedOut: false)
  }, fixtureEndpoint: ("localhost", 3478))
  check(fail["items"]!.array[1].object["status"]?.text == "FAIL" && fail["items"]!.array[2].object["status"]?.text == "FAIL" && fail["items"]!.array[3].object["status"]?.text == "UNVERIFIED" &&
        fail["items"]!.array[3].object["reason"]?.text == "no_reply", "single UDP timeout is inconclusive, independent of TLS failures")
  check(result["items"]!.array[3].object["samples"]?.integer == 1, "a successful mapping is not immediately repeated")
  let endpoints: [HostNetworkProbe.Endpoint] = [("one.invalid", 3478), ("one.invalid", 3478), ("two.invalid", 3478)]
  let webHarness = #"""
  pgrep() { return 1; }
  getent() { return 2; }
  timeout() { case "$*" in *store.steampowered.com*) return 124 ;; *) return 0 ;; esac; }
  curl() {
    case "$*" in
      *api.ipify.org*) return 7 ;;
      *checkip.amazonaws.com*) printf '8.8.4.4' ;;
      *store.steampowered.com/login/*) printf '200' ;;
      *GetServerInfo*) return 28 ;;
      *) return 127 ;;
    esac
  }
  """# + "\n"
  func simulatedWeb(_ overrides: String = "") throws -> CoreProcessResult {
   // Shell builtins only. Even a broken fixture cannot run curl, pgrep or getent.
   try CoreProcess.run("/bin/sh", ["-s"], input: webHarness + overrides + "\n" + NetworkDiagnosticsService.guestWebScript,
                       timeout: 3, environment: ["PATH": "/nonexistent"])
  }
  func client(_ lines: String, peer: String = "8.8.4.4:443", pid: String = "321") throws -> Bool {
   let log = try CoreProcess.run("/usr/bin/awk",
    ["-v","since=2027-01-01 10:00:00","-v","now=2027-01-01 11:00:00",NetworkDiagnosticsService.clientLogFilter],
    input: lines, timeout: 3)
   let address = log.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
   guard log.status == 0, !address.isEmpty else { return false }
   let socket = "0 0 192.0.2.1:9999 \(peer) users:((\"steam\",pid=\(pid),fd=11))\n"
   return try CoreProcess.run("/usr/bin/awk", ["-v","peer="+address,"-v","pid=321",NetworkDiagnosticsService.clientSocketFilter],
                              input: socket, timeout: 3).status == 0
  }
  let cm = "[2027-01-01 10:01:01] [Connecting, 0, 0] [U:1:0] ConnectionCompleted() (8.8.4.4:443, WebSocket)\n"
  let online = "[2027-01-01 10:01:02] [Logged On, 0, 0] [U:1:0] RecvMsgClientLogOnResponse() : OK\n"
  check(try client(cm + online), "Steam CM requires matching client login and established socket")
  check(try !client(cm + online, pid: "3210"), "Steam CM rejects a different socket owner")
  check(try !client(cm + online, peer: "8.8.4.4:444"), "Steam CM peer must match the full endpoint")
  check(try !client(cm + online + "[2027-01-01 10:01:03] [Logged Off, 0, 0] [U:1:0]\n"), "Steam CM rejects disconnected sessions")
  check(try !client(cm.replacingOccurrences(of:"10:01",with:"09:01") + online), "Steam CM rejects prior process logs")
  check(try !client(cm), "Steam CM never treats a candidate as a logged-in session")
  let peerOnly = NetworkDiagnosticsService.webEvidence(.init(status: 0, stdout: "cmAddress=8.8.4.4\n", stderr: "", timedOut: false))
  check(peerOnly["exitCountry"] == nil && peerOnly["backend"]?.text == "unverified" &&
        !CoreJSON.encode(.object(peerOnly)).contains("8.8.4.4"), "CM evidence never becomes egress or game evidence")
  let web = try simulatedWeb()
  let evidence = NetworkDiagnosticsService.webEvidence(web)
  check(evidence["ipv4"]?.text == "passed" && evidence["dns"]?.text == "passed", "independent DNS and IPv4 fallbacks")
  check(evidence["steamLogin"]?.text == "passed" && evidence["steamNetwork"]?.text == "timeout" &&
        evidence["backend"]?.text == "unverified", "Steam login page and Web API reachability are separate from game services")
  check(!CoreJSON.encode(.object(evidence)).contains("8.8.4.4"), "Guest IPv4 report does not contain the address")
  let proxied = try simulatedWeb("HTTPS_PROXY=http://example.invalid")
  check(NetworkDiagnosticsService.webEvidence(proxied)["ipv4"]?.text == "unverified", "do not force direct IPv4 around a proxy")
  let dnsTimeout = try simulatedWeb("timeout() { return 124; }")
  let noDNS = try simulatedWeb("timeout() { return 2; }; curl() { return 6; }")
  check(NetworkDiagnosticsService.webEvidence(dnsTimeout)["dns"]?.text == "timeout" &&
        NetworkDiagnosticsService.webEvidence(noDNS)["dns"]?.text == "failed", "DNS timeout and resolution failure are distinct")
  let privateIP = try simulatedWeb("curl() { printf '10.0.0.4'; }")
  check(NetworkDiagnosticsService.webEvidence(privateIP)["ipv4"]?.text == "unverified", "IPv4 needs a validated public exit")
  let busy = try simulatedWeb("pgrep() { return 0; }")
  let unavailable = try simulatedWeb("pgrep() { return 2; }")
  check(busy.status == 75 && unavailable.status == 127 && busy.stdout.isEmpty && unavailable.stdout.isEmpty,
        "idle must be proven before external calls, even on pgrep failure")
  var probes: [String] = []
  var checks = 0
  var verified = bound
  verified.identityProbe = { _ in checks += 1 }
  let recovered = try NetworkDiagnosticsService.verifyGamePath(verified, context: CoreContext(timeout: 3), guestProbe: { script, timeout, context in
   if script.contains("getent") { return noDNS }
   probes.append(script)
   if probes.count == 1 { return CoreProcessResult(status: 124, stdout: "", stderr: "", timedOut: false) }
   return try guest(script, timeout, context)
  }, fixtureEndpoints: endpoints)
  check(probes.count == 2 && probes[0].contains("one.invalid") && probes[1].contains("two.invalid"),
        "fallback uses a distinct endpoint and skips the duplicate")
  check(checks == 6 && recovered["boot"]?.text == boot && recovered["vm"]?.boolean == true,
        "verify the exact Guest before and after each command")
  check(recovered["udp"]?.text == "passed" && recovered["dns"]?.text == "failed" && recovered["ipv4"]?.text == "unverified",
        "a STUN reply cannot promote DNS or IPv4")
  check(recovered["multiplayer"]?.text == "NOT_TESTED" && recovered["nat"]?.text == "unknown" &&
        !CoreJSON.encode(.object(recovered)).contains("8.8.4.4"), "no raw mapping, NAT type or multiplayer claim")
  for (status, reason, expected) in [(Int32(68), "dns", "unverified"), (69, "no_route", "failed"), (124, "no_reply", "timeout"),
                                     (0, "invalid_mapping", "unverified"), (127, "unsupported", "unverified")] {
   let path = try NetworkDiagnosticsService.verifyGamePath(bound, context: CoreContext(timeout: 3), guestProbe: { script, _, _ in
    script.contains("getent") ? web : CoreProcessResult(status: status, stdout: "invalid", stderr: "", timedOut: false)
   }, fixtureEndpoints: endpoints)
   check(path["udp"]?.text == expected && path["udpReason"]?.text == reason && path["ipv4"]?.text == "passed",
         "independent Guest UDP result for " + reason)
  }
  let pausedGame = try NetworkDiagnosticsService.verifyGamePath(bound, context: CoreContext(timeout: 3), guestProbe: { script, _, _ in
   check(!script.contains("AF_INET"), "no UDP requests while the game is running")
   return busy
  }, fixtureEndpoints: endpoints)
  check(pausedGame["udp"]?.text == "unverified" && pausedGame["reason"]?.text == "busy", "game guard is inconclusive")
  var changedGuest = bound
  var verifications = 0
  changedGuest.identityProbe = { _ in
   verifications += 1
   if verifications == 2 { throw CoreError("FX_ENTRY_MISMATCH") }
  }
  expect("FX_ENTRY_MISMATCH", "drop a late result when the Guest changes") {
   _ = try NetworkDiagnosticsService.verifyGamePath(changedGuest, context: CoreContext(timeout: 3), guestProbe: { _, _, _ in web })
  }
  expect("CREDENTIAL_SCOPE_CHANGED", "refuse deep probes without the full bound scope") {
   _ = try NativeCoreService.dispatch("verify_guest_game_network", params: [:], context: CoreContext(timeout: 3), emit: { _, _, _ in })
  }
  for (method, expected) in [("verify_guest_game_network", "CREDENTIAL_SCOPE_CHANGED"), ("handshake", "INVALID_ARGUMENT")] {
   do {
    _ = try NativeCoreService.perform(method, params: ["dashboard_probe_id": .string("cloudflare-global")],
                                      context: CoreContext(timeout: 3), onEvent: nil)
    fatalError("probe exclusion must never bypass the bound scope")
   } catch let error as ErrorState {
    check(error.code == expected, "probe exclusion parameter is scoped to guest diagnostics " + method)
   }
  }
  let source = try String(contentsOfFile: "Core/NativeCoreService.swift")
  let graphics = try String(contentsOfFile: "Core/GraphicsModeService.swift")
  let guestSource = try String(contentsOfFile: "Core/GuestService.swift")
  guard let entry = source.range(of: #"case "graphics_apply", "launch_game":"#),
        let end = source[entry.upperBound...].range(of: "\n        case ") else { fatalError("missing graphics dispatch") }
  let launch = [String(source[entry.upperBound..<end.lowerBound]), graphics, guestSource].joined(separator: "\n")
  check(source[entry.upperBound..<end.lowerBound].contains("GraphicsModeService.run(") &&
        graphics.contains("GuestService.launchGame("), "inspect the active graphics and game dispatch")
  // Guest inventory reads disable_ipv6. Only a write belongs to the privileged settings transaction.
  let writeIPv6 = launch.range(of: #"(?:>|\btee\b)[^\n]*disable_ipv6|disable_ipv6\s*="#, options: .regularExpression)
  let forbidden = ["ensureIPv4", "GuestPrivilegedExecutor", "GuestScripts.ipv6", "sudo ", "sysctl -w"]
  check(writeIPv6 == nil && !forbidden.contains(where: launch.contains),
        "production launch chain contains no IPv6 writer or sudo")
  let compatible = ["vulkan":JSONValue.bool(true), "tool":.string(LaunchService.verifiedTool), "fex":.string(LaunchService.verifiedFEX), "ntdll":.string(LaunchService.verifiedNTDLL), "wine_core":.object(LaunchService.verifiedWine.mapValues(JSONValue.string))]
  for value in [JSONValue.object(initial.mapValues(JSONValue.string)), .object(mixed.mapValues(JSONValue.string)), .object(initial.mapValues { _ in .string("1") }), .null, .object([:])] {
   var state = compatible; state["ipv6"] = value; try LaunchService.compatibility(state); check(true,"compatibility permits enabled/disabled/mixed/unknown/unreadable IPv6")
  }
  let transportSource = try String(contentsOfFile: "Core/SSHTransport.swift")
  check(transportSource.contains("ProxyCommand=false"), "lost master cannot fallback to new authentication")
  print("\(count) network checks PASS; isolated fixtures, no real Guest writes or game launch")
 }
}

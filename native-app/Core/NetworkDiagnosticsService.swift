import Foundation
import Network

enum NetworkDiagnosticStatus: String { case inconclusive = "UNVERIFIED", notTested = "NOT_TESTED", running = "RUNNING", pass = "PASS", fail = "FAIL", paused = "PAUSED", timeout = "TIMEOUT", unsupported = "UNSUPPORTED", cancelled = "CANCELLED" }

/// Explicit bounded probes. No configuration mutators, sudo or launch operations.
enum NetworkDiagnosticsService {
    static let targets = ["vm": "identity-bound Guest SSH", "steam": "store.steampowered.com:443 via Host 127.0.0.1:7890",
                          "playfab": "title.playfabapi.com:443 (Guest direct + Guest gateway proxy)",
                          "udp": "Approved IPv4 STUN catalog (Guest UDP)"]
    static func row(_ name: String, _ status: NetworkDiagnosticStatus, reason: String = "", ms: Double? = nil,
                    details: [JSONValue] = []) -> [String: JSONValue] {
        ["name": .string(name), "target": .string(targets[name] ?? ""), "status": .string(status.rawValue),
         "at": .string(CoreClock.stamp()), "reason": .string(reason), "ms": ms.map(JSONValue.number) ?? .null,
         "details": .array(details), "advice": .string(status == .pass ? "scope_only" : status == .paused ? "connect_or_idle" : "retry_check_route")]
    }
    static func classifyCurl(_ result: CoreProcessResult) -> NetworkDiagnosticStatus {
        if result.timedOut || result.status == 28 { return .timeout }
        if result.status == 127 { return .unsupported }
        return result.status == 0 ? .pass : .fail
    }
    static func curlArgs(host: String, proxy: String?) -> [String] {
        var args = ["--disable", "--silent", "--show-error", "--head", "--output", "/dev/null", "--connect-timeout", "2", "--max-time", "3",
                    "--proto", "=https", "--write-out", "%{time_appconnect}"]
        // Ignore ambient proxy config. Never use --insecure or authentication.
        args += ["--proxy", proxy ?? "", "--noproxy", proxy == nil ? "*" : ""]
        return args + ["https://" + host + "/"]
    }
    static func udpScript(host: String, port: Int, transaction: [UInt8]) -> String {
        guard host.range(of: #"^[a-zA-Z0-9.-]{1,253}$"#, options: .regularExpression) != nil,
              (1...65535).contains(port), transaction.count == 12 else { return "exit 64\n" }
        let bytes = STUNBinding.requestBytes(transaction: transaction).map { String(format: "%02x", $0) }.joined()
        return """
            python3 -I - <<'HD2FX_STUN'
            import base64, errno, socket, sys
            sent = False
            try:
                with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
                    sock.settimeout(1.4)
                    sock.connect(("\(host)", \(port)))
                    sock.send(bytes.fromhex("\(bytes)"))
                    sent = True
                    reply = sock.recv(2049)
                    if len(reply) > 2048:
                        sys.exit(66)
                    print(base64.b64encode(reply).decode("ascii"))
            except socket.gaierror:
                sys.exit(68)
            except socket.timeout:
                sys.exit(124 if sent else 66)
            except OSError as error:
                sys.exit(69 if error.errno in (errno.ENETDOWN, errno.ENETUNREACH, errno.EHOSTUNREACH) else 66)
            HD2FX_STUN
            """ + "\n"
    }
    static func shellQuote(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    static func guestCurl(host: String, proxy: String?) -> String {
        "command -v curl >/dev/null || exit 127\ncurl " + curlArgs(host: host, proxy: proxy).map(shellQuote).joined(separator: " ") + "\n"
    }
    /// pgrep reports 1 on a complete, empty scan. Any other error cannot
    /// establish idle. Recheck inside the Guest before each external request.
    private static let idleGuard = #"""
    check_idle() {
      for process in helldivers2.exe reaper; do
        pgrep -x "$process" >/dev/null
        case $? in 1) ;; 0) exit 75 ;; *) exit 127 ;; esac
      done
    }
    check_idle
    """# + "\n"

    // A client manager peer is neither a relay nor the public exit. Only
    // consider a completed TCP/WebSocket connection from this process start,
    // followed by a login response. Ignore free text, candidate lists and
    // samples without a matching, still-established socket owned by Steam.
    static let clientLogFilter = #"""
    /^\[[0-9-]+ [0-9:]+\] \[/ {
      stamp=substr($0,2,19)
      if (stamp < since || stamp > now) next
      line=substr($0,23)
      if (line ~ /^\[(Disconnected|Logged Off|Connecting)(,|\])/ ||
          line ~ /LogOff\(\)|AsyncDisconnect|Session Replaced|RecvMsgClientLoggedOff/) {
        peer=""; logged=0
      }
      if (line ~ /^\[Connecting,[^]]*\] \[[^]]+\] ConnectionCompleted\(\) \([0-9.]+:[0-9]+, (TCP|WebSocket)\)/) {
        sub(/^.*ConnectionCompleted\(\) \(/,"",line)
        sub(/,.*/,"",line)
        peer=line
      }
      if (line ~ /^\[Logged On,[^]]*\] \[[^]]+\] RecvMsgClientLogOnResponse\(\)/ && peer!="") logged=1
    }
    END { if (logged && peer!="") print peer }
    """#

    static let clientSocketFilter = #"""
    $4 == peer && index($0, "\"steam\",pid=" pid ",") > 0 { matches++ }
    END { if (matches!=1) exit 1 }
    """#

    static let clientObservation = #"""
    steam_peer() (
      export LC_ALL=C
      command -v ss >/dev/null && command -v timeout >/dev/null || exit 0
      uid=$(id -u) || exit 0
      pid=$(pgrep -u "$uid" -x steam 2>/dev/null) || exit 0
      case "$pid" in ''|*[!0-9]*) exit 0 ;; esac
      root=$(readlink -f "$HOME/.local/share/Steam") || exit 0
      exe=$(readlink "/proc/$pid/exe") || exit 0
      case "$exe" in "$root"/steam|"$root"/*/steam) ;; *) exit 0 ;; esac
      start=$(ps -p "$pid" -o lstart= 2>/dev/null) || exit 0
      [ -n "$start" ] || exit 0
      since=$(date -d "$start" '+%Y-%m-%d %H:%M:%S') || exit 0
      log="$root/logs/connection_log.txt"
      [ -f "$log" ] && [ ! -L "$log" ] || exit 0
      peer=$(tail -c 65536 "$log" 2>/dev/null | tr -d '\000' |
         awk -v since="$since" -v now="$(date '+%Y-%m-%d %H:%M:%S')" '\#(clientLogFilter)')
      [ -n "$peer" ] || exit 0
      timeout 1 ss -Hntp4 state established 2>/dev/null |
         awk -v peer="$peer" -v pid="$pid" '\#(clientSocketFilter)' || exit 0
      [ "$(ps -p "$pid" -o lstart= 2>/dev/null)" = "$start" ] &&
        [ "$(pgrep -u "$uid" -x steam 2>/dev/null)" = "$pid" ] || exit 0
      printf 'cmAddress=%s\n' "${peer%:*}"
    )
    steam_peer
    """# + "\n"

    /// One bounded SSH invocation for the Guest resolver, IPv4 and Steam web
    /// paths. Do not follow redirects, load curlrc, or force a gateway proxy.
    /// The login page and documented public GetServerInfo API require no user
    /// credentials. They cannot establish a Steam session or HD2 connectivity.
    static let guestWebScript = idleGuard + clientObservation + #"""
    dns=unverified
    if command -v getent >/dev/null && command -v timeout >/dev/null; then
      for name in store.steampowered.com api.ipify.org; do
        check_idle
        timeout 2 getent ahosts "$name" >/dev/null
        case $? in
          0) dns=passed; break ;;
          124) dns=timeout ;;
          2) [ "$dns" = timeout ] || dns=failed ;;
          *) dns=unverified; break ;;
        esac
      done
    fi
    printf 'dns=%s\n' "$dns"
    command -v curl >/dev/null || exit 0
    request() {
      curl --disable --silent --proto '=https' --connect-timeout 1.5 --max-time 2.5 "$@"
    }
    # An explicit HTTP proxy may resolve/connect from a different family.
    # Do not bypass it or credit the proxy's IPv4 result to the Guest.
    if [ -z "$https_proxy$HTTPS_PROXY$all_proxy$ALL_PROXY" ]; then
      ipv4=failed
      for host in api.ipify.org checkip.amazonaws.com; do
        check_idle
        ip=$(request --ipv4 --fail --max-filesize 64 "https://$host/")
        case $? in
          0) case "$ip" in
               ''|*[!0-9.]*) ipv4=unverified ;;
               *.*.*.*) ipv4=unverified; printf 'address=%s\n' "$ip"; break ;;
               *) ipv4=unverified ;;
             esac ;;
          6) ipv4=unverified ;;
          28) [ "$ipv4" = unverified ] || ipv4=timeout ;;
          7|35|60) ;;
          *) ipv4=unverified ;;
        esac
      done
      printf 'ipv4=%s\n' "$ipv4"
    fi
    steam() {
      check_idle
      code=$(request --write-out '%{http_code}' --output /dev/null "$2")
      case $? in
        0) case "$1:$code" in
             *:2??|steamLogin:3??) state=passed ;;
             *:5??) state=failed ;;
             *) state=unverified ;;
           esac ;;
        28) state=timeout ;;
        7|35|60) state=failed ;;
        *) state=unverified ;;
      esac
      printf '%s=%s\n' "$1" "$state"
    }
    steam steamLogin https://store.steampowered.com/login/
    steam steamNetwork https://api.steampowered.com/ISteamWebAPIUtil/GetServerInfo/v1/
    """# + "\n"

    private enum State: String {
        case passed, failed, timeout, unverified
        var value: JSONValue { .string(rawValue) }
    }

    static func webEvidence(_ response: CoreProcessResult) -> [String: JSONValue] {
        let keys = ["dns", "ipv4", "steamLogin", "steamNetwork"]
        var result = Dictionary(uniqueKeysWithValues: keys.map { ($0, State.unverified.value) })
        // The legacy PlayFab TLS target isn't a verified title-specific endpoint.
        result["backend"] = State.unverified.value
        guard response.status == 0, !response.timedOut, response.stdout.utf8.count <= 512 else {
            result["reason"] = .string(response.status == 75 ? "busy" : "unsupported")
            return result
        }
        var address: IPv4Address?
        for line in response.stdout.split(separator: "\n") {
            let pair = line.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { continue }
            let key = String(pair[0]), value = String(pair[1])
            if key == "address" { address = IPv4Address(value) }
            if key == "cmAddress", let peer = IPv4Address(value), PublicNetworkAddress.isIPv4(peer),
               let code = UDPExitGeoIP.bundled()?.country(value) {
                result["steamPeerCountry"] = .string(code)
            }
            if keys.contains(key), let state = State(rawValue: value), key != "ipv4" || state != .passed {
                result[key] = state.value
            }
        }
        if let address {
            result["ipv4"] = PublicNetworkAddress.isIPv4(address) ? State.passed.value : State.unverified.value
        }
        return result
    }

    private struct UDPObservation {
        var status = NetworkDiagnosticStatus.notTested
        var reason = "no_available_node"
        var country: String?
        var nodeID: String?
        var elapsed: Double?
        var samples: [JSONValue] = []

        var dashboard: JSONValue {
            switch status {
            case .pass: State.passed.value
            case .fail: State.failed.value
            case .timeout: State.timeout.value
            default: State.unverified.value
            }
        }
    }

    typealias GuestProbe = (String, TimeInterval, CoreContext) throws -> CoreProcessResult

    private static func readGuest(_ bound: SteamOSNetworkService.Bound?, context: CoreContext,
                                  script: String, timeout: TimeInterval, probe: GuestProbe?,
                                  node: STUNNode? = nil) throws -> CoreProcessResult {
        try context.check()
        guard bound != nil || probe != nil else { throw CoreError("SSH_DISCONNECTED") }
        try bound?.verify(context)
        // Reserve immediately before sending over SSH. Include the full command
        // window so Host + Guest cannot exceed the provider's minimum interval.
        if let node, !STUNRateLimit.reserve(node, extra: .seconds(timeout)) { throw CoreError("STUN_COOLDOWN") }
        guard let reply = try probe?(script, timeout, context) ?? bound?.transport.run(script, timeout: timeout, context: context)
        else { throw CoreError("SSH_DISCONNECTED") }
        try context.check()
        try bound?.verify(context)
        return reply
    }

    /// A valid mapping establishes a single UDP path. Failure is corroborated
    /// against another provider. No request is retried on the same node.
    private static func observeUDP(_ bound: SteamOSNetworkService.Bound?, context: CoreContext,
                                   guestProbe: GuestProbe?, fixtureEndpoints: [HostNetworkProbe.Endpoint],
                                   excluding: String? = nil) throws -> UDPObservation {
        var result = UDPObservation()
        let nodes = guestProbe == nil ? STUNNode.bundled().filter {
            $0.region == nil && $0.permission != nil && $0.id != excluding
        } : []
        var providers: Set<String> = []
        var attempts: [NetworkDiagnosticStatus] = []
        for index in 0..<(guestProbe == nil ? nodes.count : fixtureEndpoints.count) {
            try context.check()
            let node = guestProbe == nil ? nodes[index] : nil
            let endpoint: HostNetworkProbe.Endpoint = node.map { ($0.host, $0.port) } ?? fixtureEndpoints[index]
            guard providers.insert(node?.provider ?? endpoint.host).inserted else { continue }
            let nonce = (0..<12).map { _ in UInt8.random(in: 0...255) }
            let start = CoreClock.monotonic
            let script = udpScript(host: endpoint.host, port: Int(endpoint.port), transaction: nonce)
            let r: CoreProcessResult
            do {
                r = try readGuest(bound, context: context, script: idleGuard + script, timeout: 5, probe: guestProbe, node: node)
            } catch let error as CoreError where error.code == "STUN_COOLDOWN" {
                continue
            }
            let status: NetworkDiagnosticStatus
            switch r.status {
            case 0 where !r.timedOut:
                if r.stdout.utf8.count <= 3000,
                   let data = Data(base64Encoded: r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)),
                   let mapping = STUNBinding.mappedPublicAddress(data, transaction: nonce), mapping.family == 4 {
                    status = .pass
                    result.reason = "stun_only_not_nat_or_multiplayer"
                    result.elapsed = (CoreClock.monotonic - start) * 1000
                    result.nodeID = node?.id
                    result.country = UDPExitGeoIP.bundled()?.lookup(mapping.text)?.country
                } else {
                    status = .inconclusive
                    result.reason = "invalid_mapping"
                }
            case 124: status = .timeout; result.reason = "no_reply"
            case 75: status = .paused; result.reason = "busy"
            case 127: status = .unsupported; result.reason = "unsupported"
            case 68: status = .inconclusive; result.reason = "dns"
            case 69: status = .fail; result.reason = "no_route"
            default: status = .inconclusive; result.reason = "endpoint"
            }
            attempts.append(status)
            result.samples.append(.object(["target": .string(endpoint.host + ":" + String(endpoint.port)),
                "status": .string(status.rawValue), "reason": .string(result.reason),
                "ms": result.elapsed.map(JSONValue.number) ?? .null]))
            if [.pass, .paused, .unsupported].contains(status) {
                result.status = status
                break
            }
            result.status = .inconclusive
            if attempts.count >= 2 {
                if attempts.allSatisfy({ $0 == status }) { result.status = status }
                break
            }
        }
        return result
    }

    static func verifyGamePath(_ bound: SteamOSNetworkService.Bound, context: CoreContext,
                               guestProbe: GuestProbe? = nil,
                               fixtureEndpoints: [HostNetworkProbe.Endpoint] = [],
                               excluding: String? = nil) throws -> [String: JSONValue] {
        var result = webEvidence(try readGuest(bound, context: context, script: guestWebScript, timeout: 16, probe: guestProbe))
        result["vm"] = .bool(true)
        result["boot"] = .string(bound.session.boot)
        result["udp"] = State.unverified.value
        result["multiplayer"] = .string("NOT_TESTED")
        result["nat"] = .string("unknown")
        guard result["reason"] == nil else { return result }
        let udp = try observeUDP(bound, context: context, guestProbe: guestProbe,
                                 fixtureEndpoints: fixtureEndpoints, excluding: excluding)
        result["udp"] = udp.dashboard
        result["udpReason"] = .string(udp.reason)
        if let node = udp.nodeID { result["exitNode"] = .string(node) }
        if let country = udp.country { result["exitCountry"] = .string(country) }
        return result
    }

    static func run(bound: SteamOSNetworkService.Bound?, bindingFailure: String?, context: CoreContext,
                    emit: (String, String, [String: JSONValue]) -> Void,
                    hostProbe: (([String], CoreContext) throws -> CoreProcessResult)? = nil,
                    guestProbe: GuestProbe? = nil,
                    fixtureEndpoint: (host: String, port: UInt16)? = nil) throws -> [String: JSONValue] {
        var rows: [[String: JSONValue]] = []
        func publish(_ value: [String: JSONValue]) { emit("INFO", "network_diagnostic", ["kind": .string("network_diagnostic"), "diagnostic": .object(value)]) }
        func add(_ value: [String: JSONValue]) { rows.append(value); publish(value) }
        func guest(_ script: String, _ timeout: TimeInterval = 8) throws -> CoreProcessResult {
            try readGuest(bound, context: context, script: script, timeout: timeout, probe: guestProbe)
        }
        for name in ["vm", "steam", "playfab", "udp"] { publish(row(name, .notTested)) }
        let start = CoreClock.monotonic
        var idle = false
        do {
            publish(row("vm", .running))
            let r = try guest(idleGuard + "printf 'idle'\n")
            if r.status == 127 {
                add(row("vm", .unsupported, reason: "pgrep_unavailable"))
            } else {
                idle = r.status == 0 && r.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "idle"
                guard idle || r.status == 75 else { throw CoreError("GUEST_INSPECTION_FAILED") }
                add(row("vm", .pass, ms: (CoreClock.monotonic - start) * 1000))
            }
        } catch {
            if context.isCancelled { throw CoreError("CANCELLED") }
            add(row("vm", (error as? CoreError)?.code == "TIMEOUT" ? .timeout : bindingFailure == nil ? .fail : .paused, reason: bindingFailure ?? (error as? CoreError)?.code ?? "SSH_DISCONNECTED"))
        }
        // Original status_monitor only sends external TLS when game absence is known.
        guard idle else {
            for name in ["steam", "playfab", "udp"] { add(row(name, .paused, reason: "game_running_or_guest_unverified")) }
            return ["items": .array(rows.map(JSONValue.object)), "read_only": .bool(true), "multiplayer": .string("NOT_TESTED")]
        }
        try context.check()
        publish(row("steam", .running))
        if hostProbe == nil && !LaunchService.checkProxyPort() { add(row("steam", .paused, reason: "local_proxy_not_ready")) } else { do {
            let args = curlArgs(host: "store.steampowered.com", proxy: "http://127.0.0.1:7890")
            let r = try hostProbe?(args, context) ?? CoreProcess.run("/usr/bin/curl", args, timeout: 5, context: context)
            let status = classifyCurl(r)
            add(row("steam", status, reason: status == .pass ? "verified_tls_only" : "curl_" + String(r.status), ms: Double(r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)).map { $0 * 1000 }))
        } catch { try context.check(); add(row("steam", .fail, reason: (error as? CoreError)?.code ?? "probe_failed")) }
        }
        publish(row("playfab", .running))
        var routes: [JSONValue] = []
        var routeStatuses: [NetworkDiagnosticStatus] = []
        for route in ["direct", "proxy"] {
            try context.check()
            do {
                let r = try guest(idleGuard + guestCurl(host: "title.playfabapi.com", proxy: route == "proxy" ? "http://192.168.127.254:7890" : nil))
                let status = classifyCurl(r); routeStatuses.append(status)
                routes.append(.object(["route": .string(route), "status": .string(status.rawValue), "curl_code": .number(Double(r.status)),
                    "ms": Double(r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)).map { .number($0 * 1000) } ?? .null]))
            } catch { try context.check(); routeStatuses.append(.fail); routes.append(.object(["route": .string(route), "status": .string("FAIL"), "reason": .string((error as? CoreError)?.code ?? "probe_failed")])) }
        }
        let playfab: NetworkDiagnosticStatus = routeStatuses.contains(.pass) ? .pass : routeStatuses.allSatisfy({ $0 == .timeout }) ? .timeout : routeStatuses.allSatisfy({ $0 == .unsupported }) ? .unsupported : .fail
        add(row("playfab", playfab, reason: "tls_reachability_not_login", details: routes))
        publish(row("udp", .running))
        let counterScript = #"""
awk '/^Udp:/{if(!seen++){for(i=2;i<=NF;i++)h[i]=$i}else{for(i=2;i<=NF;i++)if(h[i]=="InDatagrams" || h[i]=="OutDatagrams")print h[i] "=" $i}}' /proc/net/snmp
if sockets=$(ss -uanp 2>/dev/null); then printf '%s\n' "$sockets" | awk '/helldivers2.exe/{n++;if($5!="*:*" && $5!="0.0.0.0:*" && $5!="[::]:*")c++} END{print "game_sockets=" (n+0);print "connected_sockets=" (c+0)}'; fi
"""#
        func counters() -> [String: Int] {
            guard let result = try? guest(counterScript), result.status == 0 else { return [:] }
            var values: [String: Int] = [:]
            for line in result.stdout.split(separator: "\n") {
                let pair = line.split(separator: "=")
                if pair.count == 2, let value = Int(pair[1]), value >= 0 { values[String(pair[0])] = value }
            }
            return values
        }
        let countersBefore = counters()
        let observation = try observeUDP(bound, context: context, guestProbe: guestProbe,
                                         fixtureEndpoints: fixtureEndpoint.map { [$0] } ?? [])
        var udp = row("udp", observation.status, reason: observation.reason, ms: observation.elapsed, details: observation.samples)
        udp["successes"] = .number(observation.status == .pass ? 1 : 0)
        udp["samples"] = .number(Double(observation.samples.count))
        udp["jitter_ms"] = .null
        if let country = observation.country { udp["exitCountry"] = .string(country) }
        let countersAfter = counters()
        for key in ["InDatagrams", "OutDatagrams"] {
            if let before = countersBefore[key], let after = countersAfter[key], after >= before { udp[key + "_delta"] = .number(Double(after - before)) }
        }
        for key in ["game_sockets", "connected_sockets"] {
            if let value = [countersBefore[key], countersAfter[key]].compactMap({ $0 }).max() { udp[key] = .number(Double(value)) }
        }
        udp["latency_scope"] = .string("includes_ssh_command_and_identity_checks")
        add(udp)
        return ["items": .array(rows.map(JSONValue.object)), "read_only": .bool(true), "multiplayer": .string("NOT_TESTED"), "nat": .string("unknown")]
    }
}

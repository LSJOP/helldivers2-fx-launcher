import Foundation

/// Guest probes and narrowly scoped transactions delivered over the verified SSH master.
/// Scripts are fixed, POSIX-only and never interpolate user input.
enum GuestScripts {
    static let state = #"""
set -u
S="$HOME/.local/share/Steam"
PROTON="$S/compatibilitytools.d/proton-je-11.0-20261014-3"
hashf(){ if [ "${HD2_SKIP_COMPONENT_HASHES:-0}" = 0 ] && [ -f "$1" ]; then sha256sum "$1" 2>/dev/null | cut -d' ' -f1; else printf ''; fi; }
json_escape(){ printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || printf 'unknown')
marker=false; grep -q 'steamac.gfx=vulkan' /proc/cmdline 2>/dev/null && marker=true
ipv6_all=$(cat /proc/sys/net/ipv6/conf/all/disable_ipv6 2>/dev/null || printf '?')
ipv6_default=$(cat /proc/sys/net/ipv6/conf/default/disable_ipv6 2>/dev/null || printf '?')
ipv6_eth0=$(cat /proc/sys/net/ipv6/conf/eth0/disable_ipv6 2>/dev/null || printf '?')
ipv6_lo=$(cat /proc/sys/net/ipv6/conf/lo/disable_ipv6 2>/dev/null || printf '?')
gp=$(pgrep -x helldivers2.exe 2>/dev/null | wc -l | tr -d ' ')
sp=$(pgrep -x steam 2>/dev/null | wc -l | tr -d ' ')
login='"unknown"'
log="$S/logs/connection_log.txt"
if [ -f "$log" ]; then
  last=$(tail -c 65536 "$log" 2>/dev/null | LC_ALL=C grep -aoE '\[(Logged On|Logged Off|Connecting|Connected|Logging On|Disconnected),' | tail -1)
  case "$last" in *"Logged On"*) login=true ;; "") ;; *) login=false ;; esac
fi
apps=$(pgrep -a -x reaper 2>/dev/null | grep -o 'SteamLaunch AppId=[0-9]*' | grep -o '[0-9]*$' | sort -u | tr '\n' ' ')
vulkan=false; grep -q 'steamac.gfx=vulkan' /proc/cmdline 2>/dev/null && vulkan=true
fex=$(hashf "$S/steamapps/common/FEX-Emu/usr/bin/FEX")
ntdll=$(hashf "$PROTON/files/lib/wine/x86_64-windows/ntdll.dll")
u32=$(hashf "$PROTON/files/lib/wine/x86_64-windows/user32.dll")
w32u=$(hashf "$PROTON/files/lib/wine/x86_64-windows/win32u.dll")
kb=$(hashf "$PROTON/files/lib/wine/x86_64-windows/kernelbase.dll")
u32s=$(hashf "$PROTON/files/lib/wine/x86_64-unix/win32u.so")
tool=""
if [ -f "$S/config/config.vdf" ]; then
  tool=$(sed -n '/"CompatToolMapping"/,$p' "$S/config/config.vdf" 2>/dev/null | awk '/"553850"/{seen=1} seen && /"name"/{print; exit}' | sed 's/.*"name"[[:space:]]*"\([^"]*\)".*/\1/')
fi
launch=""
for cfg in "$S"/userdata/*/config/localconfig.vdf; do
  [ -f "$cfg" ] || continue
  candidate=$(awk '/"553850"/{seen=1} seen && /"LaunchOptions"/{print; exit}' "$cfg" 2>/dev/null | sed 's/.*"LaunchOptions"[[:space:]]*"\([^"]*\)".*/\1/')
  if [ -n "$candidate" ]; then launch="$candidate"; break; fi
done
uid=$(id -u)
proxy=none
p="/run/user/$uid/systemd/user/steam.service.d/90-hd2-proxy.conf"
if [ -f "$p" ]; then
  if grep -q '192.168.127.254:7890' "$p" 2>/dev/null; then proxy=current; elif grep -q '127.0.0.1:17890' "$p" 2>/dev/null; then proxy=legacy; else proxy=unknown; fi
fi
svc=$(systemctl --user show steam.service --property=LoadState,ActiveState,SubState 2>/dev/null | tr '\n' ' ')
service=unknown
case "$svc" in *"LoadState=loaded"*"ActiveState=active"*"SubState=running"*) service=running ;; *"ActiveState=inactive"*|*"ActiveState=failed"*) service=stopped ;; esac
printf '{"boot":"%s","marker":%s,"ipv6":{"all":"%s","default":"%s","eth0":"%s","lo":"%s"},"proxy":"%s","service":"%s","service_raw":"%s","game_count":%s,"steam_count":%s,"steam_logged_on":%s,"apps":"%s","vulkan":%s,"fex":"%s","ntdll":"%s","tool":"%s","launch":"%s","wine_core":{"x86_64-windows/user32.dll":"%s","x86_64-windows/win32u.dll":"%s","x86_64-windows/kernelbase.dll":"%s","x86_64-unix/win32u.so":"%s"},"uid":%s}\n' \
 "$boot" "$marker" "$ipv6_all" "$ipv6_default" "$ipv6_eth0" "$ipv6_lo" "$proxy" "$service" "$svc" "$gp" "$sp" "$login" "$apps" "$vulkan" "$fex" "$ntdll" "$(json_escape "$tool")" "$(json_escape "$launch")" "$u32" "$w32u" "$kb" "$u32s" "$uid"
"""#

    static let compatibility = #"""
set -eu
S="$HOME/.local/share/Steam"
config="$S/config/config.vdf"
[ -d "$S" ] || exit 3
if [ -e "$config" ]; then
  [ -f "$config" ] && [ ! -L "$config" ] && [ "$(wc -c < "$config")" -le 262144 ] || exit 4
  printf 'config='; base64 -w 0 "$config"; printf '\n'
fi
for tool in steamac-dxmt-hd2fx-je proton-je-11.0-20261014-3-dxmt-local proton-je-11.0-20261014-3 proton-fx-compatible-reclaim; do
  root="$S/compatibilitytools.d/$tool"
  [ -d "$root" ] || continue
  printf 'installed=%s\n' "$tool"
  [ ! -L "$root" ] || continue
  if [ "$tool" = proton-fx-compatible-reclaim ]; then
    previous="$S/.proton-fx-compatible-reclaim/previous"
    if [ -x "$previous/tool/proton" ] && [ -f "$previous/.proton-fx-compatible.json" ] && [ ! -L "$previous" ]; then
      printf 'fx_rollback_available=1\n'
    fi
    receipt="$root/.proton-fx-compatible.json"
    if [ -f "$receipt" ] && [ ! -L "$receipt" ]; then
      if [ -x "$root/tool/proton" ]; then
        printf 'fx_receipt='; head -c 8193 "$receipt" | base64 -w 0; printf '\n'
      elif [ -x "$root/proton" ]; then
        printf 'fx_legacy_receipt='; head -c 8193 "$receipt" | base64 -w 0; printf '\n'
      fi
    fi
    continue
  fi
  [ -x "$root/proton" ] || continue
  file="$root/compatibilitytool.vdf"
  if [ -f "$file" ] && [ ! -L "$file" ]; then
    printf '%s=' "$tool"; head -c 8193 "$file" | base64 -w 0; printf '\n'
  fi
done
"""#

    static let inspect = #"""
set -u
boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || printf 'unknown')
graphics=unknown
case " $(cat /proc/cmdline) " in
  *" steamac.gfx=vulkan "*) graphics=vulkan ;;
  *" steamac.gfx=dxmt "*) graphics=dxmt ;;
esac
marker=false; [ "$graphics" = vulkan ] && marker=true
ok=true
a=""; d=""; e=""; l=""
for k in all default eth0 lo; do
  v=$(cat "/proc/sys/net/ipv6/conf/$k/disable_ipv6" 2>/dev/null || printf '?')
  case "$k" in all) a="$v";; default) d="$v";; eth0) e="$v";; lo) l="$v";; esac
  case "$v" in 0|1) ;; *) ok=false ;; esac
done
uid=$(id -u)
p="/run/user/$uid/systemd/user/steam.service.d/90-hd2-proxy.conf"
proxy=none
if [ -f "$p" ]; then
  if grep -q '192.168.127.254:7890' "$p" 2>/dev/null; then proxy=current; elif grep -q '127.0.0.1:17890' "$p" 2>/dev/null; then proxy=legacy; else proxy=unknown; fi
fi
svc=$(systemctl --user show steam.service --property=LoadState,ActiveState,SubState 2>/dev/null | tr '\n' ' ')
service=unknown
case "$svc" in *"LoadState=loaded"*"ActiveState=active"*"SubState=running"*) service=running ;; *"ActiveState=inactive"*|*"ActiveState=failed"*) service=stopped ;; esac
printf '{"boot":"%s","marker":%s,"graphics":"%s","ipv6_ok":%s,"ipv6":{"all":"%s","default":"%s","eth0":"%s","lo":"%s"},"proxy":"%s","service":"%s"}\n' "$boot" "$marker" "$graphics" "$ok" "$a" "$d" "$e" "$l" "$proxy" "$service"
"""#

    // Read only the current client's service/process/log timing. Never read
    // component hashes, dump raw logs, or infer login from a remembered account.
    static func steamReadiness(boot: String, checks: Int) -> String {
        #"""
        export LC_ALL=C
        uid=$(id -u)
        runtime="/run/user/$uid"
        export XDG_RUNTIME_DIR="$runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/bus"
        check_steam() {
            [ "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)" = "\#(boot)" ] || return 11
            if pgrep -u "$uid" -x helldivers2.exe >/dev/null 2>&1; then return 13; fi
            [ -S "$runtime/bus" ] || { printf '%s\n' steam_service_unavailable; return 10; }
            if [ -e "$runtime/steamac-steam-signin" ]; then printf '%s\n' steam_signin_transition; return 10; fi
            service=$(systemctl --user show steam.service -p ActiveState -p LoadState 2>/dev/null) ||
                { printf '%s\n' steam_service_unavailable; return 10; }
            case "$service" in
              *ActiveState=activating*|*ActiveState=deactivating*|*ActiveState=reloading*)
                printf '%s\n' steam_service_starting; return 10 ;;
              *ActiveState=failed*) printf '%s\n' steam_service_unavailable; return 10 ;;
            esac

            # The upstream Desktop autostart may run outside steam.service.
            # In either mode require the same user, Steam installation and PID.
            ids=$(pgrep -u "$uid" -x steam 2>/dev/null) || { printf '%s\n' steam_process_missing; return 10; }
            set -- $ids
            [ "$#" -eq 1 ] || { printf '%s\n' steam_process_ambiguous; return 10; }
            pid=$1
            root=$(readlink -f "$HOME/.local/share/Steam") ||
                { printf '%s\n' steam_probe_unverified; return 10; }
            exe=$(readlink "/proc/$pid/exe") || { printf '%s\n' steam_process_missing; return 10; }
            case "$exe" in "$root"/steam|"$root"/*/steam) ;; *) printf '%s\n' steam_probe_unverified; return 10 ;; esac
            process_start=$(ps -p "$pid" -o lstart= 2>/dev/null) ||
                { printf '%s\n' steam_process_missing; return 10; }
            since=$(date -d "$process_start" '+%Y-%m-%d %H:%M:%S' 2>/dev/null) ||
                { printf '%s\n' steam_probe_unverified; return 10; }
            log="$root/logs/connection_log.txt"
            [ -f "$log" ] && [ ! -L "$log" ] || { printf '%s\n' steam_login_not_observed; return 10; }
            reason=$(tail -c 65536 "$log" 2>/dev/null | tr -d '\000' | awk -v since="$since" '
              BEGIN { result="steam_login_not_observed" }
              /^\[[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]\]/ {
                # State is anchored immediately after the timestamp: a printed
                # discussion, secondary text, or account data is not evidence.
                line=substr($0,22); sub(/^[[:space:]]+/, "", line)
                if (line !~ /^\[(Logged On|Logged Off|Logging On|Connecting|Connected|Disconnected)(,|\])/) next
                if (substr($0,2,19) < since) {
                    if (line ~ /^\[Logged On(,|\])/) stale=1
                    next
                }
                if (line ~ /RecvMsgClientLoggedOff|Session Replaced|AsyncDisconnect/ ||
                    line ~ /^\[(Logged Off|Disconnected)(,|\])/) result="steam_login_in_progress"
                else if (line ~ /^\[Logged On(,|\])/) result="steam_login_ready"
                else result="steam_login_in_progress"
              }
              END { if (result=="steam_login_not_observed" && stale) result="steam_login_stale"; print result }
            ')
            [ "$(ps -p "$pid" -o lstart= 2>/dev/null)" = "$process_start" ] ||
                { printf '%s\n' steam_process_missing; return 10; }
            [ "$(pgrep -u "$uid" -x steam 2>/dev/null)" = "$pid" ] ||
                { printf '%s\n' steam_process_ambiguous; return 10; }
            [ "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)" = "\#(boot)" ] || return 11
            printf '%s\n' "$reason"
            [ "$reason" = steam_login_ready ] || return 10
        }
        remaining=\#(checks)
        while [ "$remaining" -gt 0 ]; do
            output=$(check_steam); status=$?
            remaining=$((remaining-1))
            if [ "$status" -ne 10 ] || [ "$remaining" -eq 0 ]; then
                printf '%s\n' "$output"
                exit "$status"
            fi
            sleep 2
        done
        """# + "\n"
    }

    /// Steam is started at most once; the probe never stops it and never retries a transaction.
    static func steam(boot: String) -> String {
        #"""
set -u
boot_now=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || printf 'unknown')
[ "$boot_now" = "\#(boot)" ] || { printf '{"ok":false,"reason":"guest_identity_changed"}\n'; exit 0; }
grep -q 'steamac.gfx=vulkan' /proc/cmdline 2>/dev/null || { printf '{"ok":false,"reason":"guest_marker_unverified"}\n'; exit 0; }
for n in reaper helldivers2.exe; do
  if pgrep -x "$n" >/dev/null 2>&1; then printf '{"ok":false,"reason":"game_or_launch_active"}\n'; exit 0; fi
done
svc=$(systemctl --user show steam.service --property=LoadState,ActiveState,SubState 2>/dev/null | tr '\n' ' ')
case "$svc" in
  *"LoadState=loaded"*) ;;
  *) printf '{"ok":false,"reason":"steam_service_unloaded"}\n'; exit 0 ;;
esac
case "$svc" in
  *"ActiveState=active"*"SubState=running"*) printf '{"ok":true,"started":false,"service":"running"}\n'; exit 0 ;;
  *"ActiveState=inactive"*|*"ActiveState=failed"*) ;;
  *) printf '{"ok":false,"reason":"steam_service_transitioning"}\n'; exit 0 ;;
esac
if ! systemctl --user start steam.service >/dev/null 2>&1; then
  printf '{"ok":false,"reason":"steam_start_failed"}\n'; exit 0
fi
printf '{"ok":true,"started":true,"service":"started"}\n'
"""#
    }

    static func requestRuntime4Validation(boot: String) -> String {
        #"""
set -eu
[ "$(cat /proc/sys/kernel/random/boot_id)" = "\#(boot)" ] || exit 1
pgrep -u "$(id -u)" -x steam >/dev/null || exit 1
uid=$(id -u)
DISPLAY=:0 XDG_RUNTIME_DIR="/run/user/$uid" steam 'steam://validate/4183110' >/dev/null 2>&1
"""#
    }

    // pgrep alone still finds an unreaped child after a crash. Probe the
    // actual Linux process state; unreadable status is unknown, not idle.
    static let liveGameProcessFunction = #"""
hd2_live_game_pids() {
    command -v pgrep >/dev/null || return 3
    hd2_pids=$(pgrep -x helldivers2.exe)
    hd2_status=$?
    case "$hd2_status" in 0) ;; 1) return 1 ;; *) return 3 ;; esac
    hd2_found=1
    for hd2_pid in $hd2_pids; do
        case "$hd2_pid" in ''|*[!0-9]*) return 3 ;; esac
        if ! read -r hd2_stat < "/proc/$hd2_pid/stat" 2>/dev/null; then
            [ ! -d "/proc/$hd2_pid" ] || return 3
            continue
        fi
        case "${hd2_stat##*) }" in
            Z\ *|X\ *|x\ *) continue ;;
            [A-Za-z]\ *) printf '%s\n' "$hd2_pid"; hd2_found=0 ;;
            *) return 3 ;;
        esac
    done
    return "$hd2_found"
}
"""#
    static let gameProcess = liveGameProcessFunction + "\nhd2_live_game_pids"

    static func launchGame(boot: String, ticket: FXFGRuntime.DispatchTicket? = nil) -> String {
        liveGameProcessFunction + "\n" + #"""
set -u
boot_now=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || printf 'unknown')
[ "$boot_now" = "\#(boot)" ] || { printf '{"ok":false,"reason":"guest_identity_changed"}\n'; exit 0; }
hd2_live_game_pids >/dev/null
case "$?" in
    0) printf '{"ok":true,"started":false,"reason":"already_running"}\n'; exit 0 ;;
    1) ;;
    *) printf '{"ok":false,"reason":"game_process_probe_failed"}\n'; exit 0 ;;
esac
uid=$(id -u)
fxfg_armed=false
fxfg_prefix_error=false
\#(ticket?.arm ?? "")
DISPLAY=:0 XDG_RUNTIME_DIR="/run/user/$uid" steam -applaunch 553850 >/dev/null 2>&1 || { printf '{"ok":false,"reason":"steam_rejected_launch","steam_exit_code":%s}\n' "$?"; exit 0; }
printf '{"ok":true,"started":true,"fxfg_armed":%s,"fxfg_prefix_error":%s}\n' "$fxfg_armed" "$fxfg_prefix_error"
"""#
    }


}

struct GuestSession {
    var boot: String
    var identitySignature: String
    var plan: [String: JSONValue]
}

enum GuestService {
    static let protonJE = ProtonJERelease.version + "-dxmt-local"
    static let protonJEThin = "steamac-dxmt-hd2fx-je"
    static let protonFX = "proton-fx-compatible-reclaim" // Proton-FX Compatible publication metadata.

    static func compatibilityReport(_ transport: SSHTransport, context: CoreContext?) throws -> [String: JSONValue] {
        let result = try transport.run(GuestScripts.compatibility, timeout: 5, context: context)
        if result.status == 3 { return try parseCompatibilityReport("") }
        guard result.status == 0 else { throw CoreError("VDF_CONFLICT") }
        return try parseCompatibilityReport(result.stdout)
    }

    static func parseCompatibilityReport(_ output: String) throws -> [String: JSONValue] {
        var fields: [String: String] = [:]
        var installed = Set<String>()
        for line in output.split(separator: "\n") {
            let pair = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else { throw CoreError("VDF_CONFLICT") }
            if pair[0] == "installed" { installed.insert(String(pair[1])) }
            else { fields[String(pair[0])] = String(pair[1]) }
        }
        var report: [String: JSONValue] = [
            "tool": .string(try mappedTool(fields["config"]) ?? ""),
            "fx_installed": .bool(installed.contains(protonFX)),
            "fx_rollback_available": .bool(fields["fx_rollback_available"] == "1"),
            "je_installed": .bool(installed.contains(protonJE) || installed.contains(protonJEThin)),
            "je_stock_installed": .bool(installed.contains(ProtonJERelease.version))
        ]
        if installed.contains(protonFX), let encoded = fields["fx_receipt"], let bytes = Data(base64Encoded: encoded), bytes.count <= 8192,
           let receipt = try? JSONDecoder().decode(ProtonFXReceipt.self, from: bytes),
           receipt.schema == 2, receipt.tool == protonFX, (try? NativeVersion(receipt.version)) != nil {
            report["fx_version"] = .string(receipt.version)
        } else if installed.contains(protonFX), let encoded = fields["fx_legacy_receipt"],
                  let bytes = Data(base64Encoded: encoded), bytes.count <= 8192,
                  let receipt = try? JSONDecoder().decode(LegacyProtonFXReceipt.self, from: bytes),
                  receipt.ntdll_sha256.range(of: #"^[0-9a-f]{64}$"#, options: .regularExpression) != nil,
                  (try? NativeVersion(receipt.version)) != nil {
            report["fx_version"] = .string(receipt.version)
        }
        let currentTool = report["tool"]?.text
        let managedVersions = [(protonJE, "je_legacy_version"), (protonJEThin, "je_thin_version"),
                               (ProtonJERelease.version, "je_stock_version")]
        for (id, key) in managedVersions {
            guard installed.contains(id), let encoded = fields[id], let bytes = Data(base64Encoded: encoded), bytes.count <= 8192,
                  let source = String(data: bytes, encoding: .utf8),
                  let label = try? SteamVDF(source).value(["compatibilitytools", "compat_tools", id, "display_name"]),
                  label.utf8.count <= 128, !label.contains(where: \.isNewline),
                  let range = label.range(of: #"[0-9]+\.[0-9]+(?:[.][0-9]+)?(?:-[A-Za-z0-9]+)*"#, options: .regularExpression) else { continue }
            report[key] = .string(String(label[range]))
            if currentTool == id && id != ProtonJERelease.version { report["je_version"] = report[key] }
        }
        // Historical consumers still receive installed managed JE metadata
        // even when the default (stock) tool is selected.
        if report["je_version"] == nil {
            report["je_version"] = report["je_thin_version"] ?? report["je_legacy_version"]
        }
        return report
    }

    private struct ProtonFXReceipt: Decodable {
        let schema: Int
        let tool: String
        let version: String
    }

    private struct LegacyProtonFXReceipt: Decodable {
        let version: String
        let ntdll_sha256: String
    }

    static func mappedTool(_ encoded: String?) throws -> String? {
        guard let encoded else { return nil }
        guard let bytes = Data(base64Encoded: encoded), let source = String(data: bytes, encoding: .utf8) else {
            throw CoreError("VDF_CONFLICT")
        }
        guard let tool = try SteamVDF(source).value(SteamVDF.toolPath) else { return nil }
        guard tool.utf8.count <= 128, !tool.contains(where: { $0.isNewline || $0.isASCII && $0.asciiValue.map { $0 < 32 } == true }) else {
            throw CoreError("VDF_CONFLICT")
        }
        return tool
    }

    static func steamReady(_ state: [String: JSONValue]) -> Bool {
        state["steam_logged_on"]?.boolean == true && (state["steam_count"]?.integer ?? 0) > 0 && state["service"]?.text == "running"
    }
    static func parse(_ text: String, expected: String) throws -> [String: JSONValue] {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CoreError(expected)
        }
        return CoreJSON.value(object).object
    }

    static func state(_ transport: SSHTransport, context: CoreContext?, timeout: TimeInterval = 40,
                      includeComponentHashes: Bool = true) throws -> [String: JSONValue] {
        let command = (includeComponentHashes ? "" : "HD2_SKIP_COMPONENT_HASHES=1\n") + GuestScripts.state
        let result = try transport.run(command, timeout: timeout, context: context)
        guard result.status == 0 else { throw CoreError("GUEST_INSPECTION_FAILED", ["summary": .string(CoreRedaction.scrub(result.stderr))]) }
        return try parse(result.stdout, expected: "GUEST_INSPECTION_FAILED")
    }

    static func inspect(_ transport: SSHTransport, context: CoreContext?, allowDXMT: Bool = false) throws -> [String: JSONValue] {
        let result = try transport.run(GuestScripts.inspect, timeout: 25, context: context)
        guard result.status == 0 else { throw CoreError("GUEST_INSPECTION_FAILED") }
        let plan = try parse(result.stdout, expected: "GUEST_INSPECTION_FAILED")
        guard plan["boot"]?.text != nil, plan["marker"]?.boolean == true || (allowDXMT && plan["graphics"]?.text == "dxmt") else {
            throw CoreError("FX_ENTRY_MISMATCH", ["reason": .string("guest_identity_or_marker_unverified")])
        }
        return plan
    }

    static func connect(_ transport: SSHTransport, password: String?, passphrase: String?,
                        context: CoreContext?, allowDXMT: Bool = false, verifyChallenge: () throws -> Void = {},
                        hostIdentity: () throws -> String) throws -> GuestSession {
        transport.setSecret(password: password, passphrase: passphrase)
        try transport.connectOnce(context: context, verifyChallenge: verifyChallenge)
        let first = try hostIdentity()
        let plan = try inspect(transport, context: context, allowDXMT: allowDXMT)
        let second = try hostIdentity()
        guard first == second, let boot = plan["boot"]?.text else {
            throw CoreError("FX_ENTRY_MISMATCH", ["reason": .string("target_changed_during_binding")])
        }
        return GuestSession(boot: boot, identitySignature: second, plan: plan)
    }

    static func verify(_ transport: SSHTransport, session: GuestSession, context: CoreContext?, allowDXMT: Bool = false,
                       hostIdentity: () throws -> String) throws -> [String: JSONValue] {
        guard try hostIdentity() == session.identitySignature else {
            throw CoreError("FX_ENTRY_MISMATCH", ["reason": .string("fx_instance_changed")])
        }
        let plan = try inspect(transport, context: context, allowDXMT: allowDXMT)
        guard plan["boot"]?.text == session.boot else {
            throw CoreError("FX_ENTRY_MISMATCH", ["reason": .string("guest_identity_changed")])
        }
        return plan
    }

    private static let readySessions: NSCache<NSString, NSNumber> = {
        let cache = NSCache<NSString, NSNumber>()
        cache.countLimit = 8
        return cache
    }()

    /// The SSH master can answer before the local desktop session has started.
    /// One bounded command waits in the Guest, so it neither reconnects nor polls SSH.
    static func waitForUserSession(_ transport: SSHTransport, boot: String?, context: CoreContext,
                                   verifyEndpoint: () throws -> String, requireIdle: Bool = false,
                                   onWaiting: () -> Void) throws -> String {
        try context.check()
        let identity = try verifyEndpoint()
        let scope = identity + "|" + transport.settings.host + "|" + String(transport.settings.port) + "|" + transport.settings.username
        let known = boot.map { (scope + "|" + $0) as NSString }
        if let boot, let known, let deadline = readySessions.object(forKey: known),
           CoreClock.monotonic < deadline.doubleValue {
            // The current boot and process still match. Game idleness is checked by
            // the read-before-write guards of each workflow.
            context.record("steamos_session_reused")
            return boot
        }
        let ready = try awaitUserSession(boot: boot, context: context, verifyEndpoint: {
            guard try verifyEndpoint() == identity else { throw CoreError("TARGET_CHANGED") }
            return identity
        }, requireIdle: requireIdle, onWaiting: onWaiting) { command, timeout in
            try transport.run(command, timeout: timeout, context: context)
        }
        readySessions.setObject(NSNumber(value: CoreClock.monotonic + 15), forKey: (scope + "|" + ready) as NSString)
        return ready
    }

    static func awaitUserSession(boot: String?, context: CoreContext, verifyEndpoint: () throws -> String,
                                 requireIdle: Bool, onWaiting: () -> Void,
                                 probe: (String, TimeInterval) throws -> CoreProcessResult) throws -> String {
        let endpoint = try verifyEndpoint()
        if let boot, UUID(uuidString: boot) == nil { throw CoreError("TARGET_CHANGED") }
        let expected = boot ?? ""
        let script = #"""
        expected="${1:-\#(expected)}"
        uid=$(id -u)
        check_session() {
            boot=$(cat /proc/sys/kernel/random/boot_id) || return 14
            [ -z "$expected" ] || [ "$expected" = "$boot" ] || return 11
            case "$(systemctl is-system-running 2>/dev/null)" in
                maintenance|stopping|offline) return 12 ;;
            esac
            if [ "\#(requireIdle ? 1 : 0)" = 1 ] && pgrep -x helldivers2.exe >/dev/null; then return 13; fi
            [ -S "/run/user/$uid/bus" ] || { printf '%s\n' "$boot"; return 10; }
            sessions=$(loginctl list-sessions --no-legend --no-pager 2>/dev/null |
                awk -v uid="$uid" '$2 == uid { print $1 }')
            for session in $sessions; do
                info=$(loginctl show-session "$session" -p Remote -p Active -p Class 2>/dev/null) || continue
                printf '%s\n' "$info" | grep -qx 'Remote=no' || continue
                printf '%s\n' "$info" | grep -qx 'Active=yes' || continue
                printf '%s\n' "$info" | grep -qx 'Class=user' || continue
                export XDG_RUNTIME_DIR="/run/user/$uid" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus"
                [ "$(systemctl --user show steam.service -p LoadState --value 2>/dev/null)" = loaded ] || continue
                printf '%s\n' "$boot"
                return 0
            done
            printf '%s\n' "$boot"
            return 10
        }
        """# + "\n"
        func run(_ command: String, expected: String?, timeout: TimeInterval) throws -> (ready: Bool, boot: String) {
            let result: CoreProcessResult
            do {
                let binding = expected.map { "set -- " + $0 + "\n" } ?? ""
                result = try probe(binding + script + command, timeout)
            } catch let error as CoreError where error.code == "TIMEOUT" {
                try context.check()
                _ = try verifyEndpoint()
                throw CoreError("STEAMOS_LOGIN_TIMEOUT")
            }
            try context.check()
            if result.timedOut || result.status == 124 { throw CoreError("STEAMOS_LOGIN_TIMEOUT") }
            switch result.status {
            case 0, 10:
                let observed = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                guard UUID(uuidString: observed) != nil, expected == nil || observed == expected,
                      try verifyEndpoint() == endpoint else { throw CoreError("TARGET_CHANGED") }
                return (result.status == 0, observed)
            case 11: throw CoreError("TARGET_CHANGED", ["reason": .string("guest_boot_changed")])
            case 12: throw CoreError("STEAMOS_START_FAILED", ["reason": .string("steamos_boot_unavailable")])
            case 13: throw CoreError("GAME_RUNNING")
            case 255:
                _ = try verifyEndpoint()
                throw CoreError("SSH_DISCONNECTED")
            default: throw CoreError("STEAMOS_SESSION_UNVERIFIED", ["reason": .string("steamos_session_probe_unverified"),
                                                                   "exit_code": .number(Double(result.status))])
            }
        }
        try context.check()
        let initial = try run("check_session\n", expected: boot, timeout: 12)
        if initial.ready { return initial.boot }
        onWaiting()
        let wait = """
        wait_session() {
            for attempt in $(seq 1 40); do
                output=$(check_session)
                status=$?
                if [ "$status" != 10 ]; then
                    printf '%s\n' "$output"
                    return "$status"
                fi
                sleep 3
            done
            return 124
        }
        wait_session
        """ + "\n"
        let ready = try run(wait, expected: initial.boot, timeout: 125)
        guard ready.ready else { throw CoreError("STEAMOS_LOGIN_TIMEOUT") }
        return ready.boot
    }

    enum SteamLoginEvidence: String, Equatable {
        case ready = "steam_login_ready"
        case serviceUnavailable = "steam_service_unavailable"
        case serviceStarting = "steam_service_starting"
        case noClient = "steam_process_missing"
        case ambiguousClient = "steam_process_ambiguous"
        case accountTransition = "steam_signin_transition"
        case loginMissing = "steam_login_not_observed"
        case loginPending = "steam_login_in_progress"
        case staleLogin = "steam_login_stale"
        case unverified = "steam_probe_unverified"
        case gameAlreadyRunning = "steam_game_already_running"
    }

    static func steamLoginEvidence(_ result: CoreProcessResult) throws -> SteamLoginEvidence {
        if result.timedOut || result.status == 124 {
            throw CoreError("STEAM_START_FAILED", ["reason": .string(SteamLoginEvidence.unverified.rawValue)])
        }
        switch result.status {
        case 0:
            let value = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            guard value == SteamLoginEvidence.ready.rawValue else {
                throw CoreError("STEAM_START_FAILED", ["reason": .string(SteamLoginEvidence.unverified.rawValue)])
            }
            return .ready
        case 10:
            let value = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            let evidence = SteamLoginEvidence(rawValue: value) ?? .unverified
            return evidence == .ready || evidence == .gameAlreadyRunning ? .unverified : evidence
        case 11: throw CoreError("TARGET_CHANGED")
        case 13: return .gameAlreadyRunning
        case 255: throw CoreError("SSH_DISCONNECTED", ["reason": .string("steam_transport_lost")])
        default: throw CoreError("STEAM_START_FAILED", ["reason": .string(SteamLoginEvidence.unverified.rawValue)])
        }
    }

    /// Use one immediate bounded probe and, only if needed, one Guest-side
    /// wait on the existing master. No successful readiness survives the call.
    static func waitForSteamLogin(_ transport: SSHTransport, session: GuestSession, context: CoreContext,
                                  seconds: Int = 100, verifyHost: () throws -> String,
                                  onWaiting: (SteamLoginEvidence) -> Void = { _ in }) throws -> SteamLoginEvidence {
        try awaitSteamLogin(boot: session.boot, context: context, seconds: seconds, verifyHost: verifyHost,
                            onWaiting: onWaiting) { command, timeout in
            try transport.run(command, timeout: timeout, context: context)
        }
    }

    static func awaitSteamLogin(boot: String, context: CoreContext, seconds: Int = 100,
                                verifyHost: () throws -> String, onWaiting: (SteamLoginEvidence) -> Void,
                                probe: (String, TimeInterval) throws -> CoreProcessResult) throws -> SteamLoginEvidence {
        guard UUID(uuidString: boot) != nil, (2...120).contains(seconds) else { throw CoreError("TARGET_CHANGED") }
        try context.check()
        let deadline = CoreClock.monotonic + Double(seconds)
        let endpoint = try verifyHost()
        func evidence(checks: Int, timeout: Double) throws -> SteamLoginEvidence {
            try context.check()
            let result: CoreProcessResult
            do {
                result = try probe(GuestScripts.steamReadiness(boot: boot, checks: checks), timeout)
            } catch let failure as CoreError where failure.code == "TIMEOUT" {
                try context.check()
                guard try verifyHost() == endpoint else { throw CoreError("TARGET_CHANGED") }
                throw CoreError("STEAM_START_FAILED", ["reason": .string(SteamLoginEvidence.unverified.rawValue)])
            }
            try context.check()
            guard try verifyHost() == endpoint else { throw CoreError("TARGET_CHANGED") }
            return try steamLoginEvidence(result)
        }
        let initial = try evidence(checks: 1, timeout: min(8, Double(seconds)))
        if initial == .ready || initial == .gameAlreadyRunning { return initial }
        onWaiting(initial)
        let remaining = deadline - CoreClock.monotonic
        guard remaining >= 1 else { throw CoreError("STEAM_START_FAILED", ["reason": .string(initial.rawValue)]) }
        let final = try evidence(checks: max(1, Int((remaining - 1) / 2)), timeout: remaining)
        if final == .ready || final == .gameAlreadyRunning { return final }
        throw CoreError("STEAM_START_FAILED", ["reason": .string(final.rawValue)])
    }

    static func steam(_ transport: SSHTransport, session: GuestSession, context: CoreContext?) throws -> [String: JSONValue] {
        let result = try transport.run(GuestScripts.steam(boot: session.boot), timeout: 45, context: context)
        guard result.status == 0 else { throw CoreError("STEAM_START_FAILED") }
        let value = try parse(result.stdout, expected: "STEAM_START_FAILED")
        guard value["ok"]?.boolean == true else {
            throw CoreError("STEAM_START_FAILED", ["reason": .string(value["reason"]?.text ?? "unknown")])
        }
        return value
    }

    static func requestRuntime4Validation(_ transport: SSHTransport, boot: String, context: CoreContext) throws {
        guard UUID(uuidString: boot) != nil else { throw CoreError("TARGET_CHANGED") }
        let result = try transport.run(GuestScripts.requestRuntime4Validation(boot: boot), timeout: 20, context: context)
        guard result.status == 0 else { throw CoreError("STEAM_RUNTIME_REQUEST_FAILED") }
    }

    static func launchGame(_ transport: SSHTransport, session: GuestSession, context: CoreContext?,
                           ticket: FXFGRuntime.DispatchTicket? = nil) throws -> [String: JSONValue] {
        let result = try transport.run(GuestScripts.launchGame(boot: session.boot, ticket: ticket), timeout: ticket == nil ? 40 : 50, context: context)
        guard result.status == 0 else {
            throw CoreError("GAME_START_FAILED", ["reason": .string("guest_launch_command_failed"),
                                                 "exit_code": .number(Double(result.status))])
        }
        let value = try parse(result.stdout, expected: "GAME_START_FAILED")
        guard value["ok"]?.boolean == true else {
            var details: [String: JSONValue] = ["reason": .string(value["reason"]?.text ?? "unknown")]
            if let code = value["steam_exit_code"]?.integer, (1...255).contains(code) {
                details["steam_exit_code"] = .number(Double(code))
            }
            throw CoreError("GAME_START_FAILED", details)
        }
        if value["started"]?.boolean == true { context?.markElapsed("steam_launch_acknowledged_ms") }
        return value
    }

    static func waitForGame(_ transport: SSHTransport, attempts: Int = 90, timeout: TimeInterval = 150,
                            context: CoreContext?, onWaiting: (() -> Void)? = nil) throws -> Int {
        let deadline = CoreClock.monotonic + max(0, timeout)
        var nextNotice = CoreClock.monotonic + 15
        for _ in 0..<attempts {
            try context?.check()
            guard CoreClock.monotonic < deadline else { break }
            Thread.sleep(forTimeInterval: min(2, max(0, deadline - CoreClock.monotonic)))
            guard CoreClock.monotonic < deadline else { break }
            let current = try transport.run(GuestScripts.gameProcess, timeout: max(0.1, min(5, deadline - CoreClock.monotonic)), context: context)
            guard [0, 1].contains(current.status) else {
                throw CoreError("GAME_START_FAILED", ["reason": .string("game_process_probe_failed")])
            }
            if current.status == 0 { return current.stdout.split(whereSeparator: \.isNewline).count }
            if CoreClock.monotonic >= nextNotice { onWaiting?(); nextNotice = CoreClock.monotonic + 15 }
        }
        throw CoreError("GAME_START_FAILED", ["reason": .string("game_process_not_observed")])
    }
}

"""Run the real read-only Guest readiness shell against isolated Linux/Steam fixtures."""

import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest


SOURCE = Path(__file__).resolve().parents[1] / "Core/GuestService.swift"
BOOT = "11111111-2222-4333-8444-555555555555"
ONLINE = b"[2026-12-06 12:10:30] [Logged On, 4, 19] [U:1:123456] RecvMsgClientLogOnResponse() : processing complete\n"
STUB = r"""
import os
from pathlib import Path
import sys

name = Path(sys.argv[0]).name
args = sys.argv[1:]
if name == "id":
    print(1000)
elif name == "cat":
    assert args == ["/proc/sys/kernel/random/boot_id"], args
    print(os.environ["FAKE_BOOT"])
elif name == "pgrep":
    if args[-1] == "helldivers2.exe":
        sys.exit(0 if os.environ.get("FAKE_GAME") == "1" else 1)
    assert args == ["-u", "1000", "-x", "steam"], args
    procs = os.environ.get("FAKE_STEAM", "123")
    if not procs:
        sys.exit(1)
    print(procs)
elif name == "systemctl":
    print("LoadState=loaded\nActiveState=" + os.environ.get("FAKE_SERVICE", "active"))
elif name == "readlink":
    root = Path.home() / ".local/share/Steam"
    print(root if args[0] == "-f" else root / "ubuntu12_64/steam")
elif name == "ps":
    state = Path(os.environ["FAKE_PS"])
    if state.exists() and os.environ.get("FAKE_REPLACED") == "1":
        print("Sun Dec 6 12:10:40 2026")
    else:
        print("Sun Dec 6 12:10:00 2026")
    state.touch()
elif name == "date":
    assert args[0] == "-d" and args[2] == "+%Y-%m-%d %H:%M:%S", args
    print("2026-12-06 12:10:00")
else:
    raise RuntimeError(name)
"""


class SteamReadinessChecks(unittest.TestCase):
    def probe(self, expected_status, expected_reason, *, log=ONLINE, sign_in=False, **state):
        source = SOURCE.read_text()
        match = re.search(r'static func steamReadiness.*?\n\s*#"""\n(.*?)\n\s*"""#', source, re.S)
        self.assertIsNotNone(match)
        with tempfile.TemporaryDirectory(prefix="hd2-steam-ready-") as tmp:
            root = Path(tmp)
            shims = root / "bin"
            shims.mkdir()
            home = root / "home"
            logs = home / ".local/share/Steam/logs"
            logs.mkdir(parents=True)
            if log is not None:
                (logs / "connection_log.txt").write_bytes(log)
            runtime = root / "r"
            runtime.mkdir()
            if sign_in:
                (runtime / "steamac-steam-signin").touch()
            stub = shims / "steam-fixture-shim"
            stub.write_text("#!" + sys.executable + "\n" + STUB)
            stub.chmod(0o700)
            for name in ("cat", "id", "pgrep", "systemctl", "readlink", "ps", "date"):
                (shims / name).symlink_to(stub)
            body = (match.group(1).replace(r"\#(boot)", BOOT).replace(r"\#(checks)", "1")
                    .replace('runtime="/run/user/$uid"', 'runtime="' + str(runtime) + '"'))
            self.assertNotIn(r"\#(", body)
            # The sandbox cannot bind a Unix socket; mock only this assumed Guest bus.
            # Service/process/log/boot decisions still run through the production shell.
            (runtime / "bus").touch()
            self.assertIn('-S "$runtime/bus"', body)
            result = subprocess.run(
                ["/bin/sh", "-c", body.replace('-S "$runtime/bus"', '-f "$runtime/bus"')],
                text=True, capture_output=True, timeout=8,
                env={"HOME": str(home), "PATH": str(shims) + ":/usr/bin:/bin",
                     "FAKE_BOOT": BOOT, "FAKE_PS": str(root / "ps-state"), **state},
            )
            self.assertEqual(result.returncode, expected_status, result.stderr)
            self.assertEqual(result.stdout.strip(), expected_reason)
            self.assertNotIn("123456", result.stdout)

    def test_current_process_and_recent_signin(self):
        self.probe(0, "steam_login_ready", log=b"\0\n" + ONLINE)

    def test_direct_desktop_client_with_inactive_unit(self):
        self.probe(0, "steam_login_ready", FAKE_SERVICE="inactive")

    def test_boot_replaced(self):
        self.probe(11, "", FAKE_BOOT="different")

    def test_game_already_running(self):
        self.probe(13, "", FAKE_GAME="1")

    def test_unit_transition(self):
        self.probe(10, "steam_service_starting", FAKE_SERVICE="activating")

    def test_sign_in_client_switch(self):
        self.probe(10, "steam_signin_transition", sign_in=True)

    def test_no_selected_process(self):
        self.probe(10, "steam_process_missing", FAKE_STEAM="")

    def test_ambiguous_processes(self):
        self.probe(10, "steam_process_ambiguous", FAKE_STEAM="123\n124")

    def test_same_pid_new_start_time(self):
        self.probe(10, "steam_process_missing", FAKE_REPLACED="1")

    def test_log_missing(self):
        self.probe(10, "steam_login_not_observed", log=None)

    def test_older_session_log(self):
        self.probe(10, "steam_login_stale", log=ONLINE.replace(b"12:10:30", b"12:09:30"))

    def test_late_disconnect_rejects_sticky_logged_on_header(self):
        log = ONLINE + b"[2026-12-06 12:10:40] [Logged On, 4, 19] [U:1:123456] RecvMsgClientLoggedOff('Session Replaced')\n"
        self.probe(10, "steam_login_in_progress", log=log)

    def test_logged_on_must_be_current_record_header(self):
        log = b"[2026-12-06 12:10:40] unrelated event reporting [Logged On] for a prior account\n"
        self.probe(10, "steam_login_not_observed", log=log)


if __name__ == "__main__":
    unittest.main()

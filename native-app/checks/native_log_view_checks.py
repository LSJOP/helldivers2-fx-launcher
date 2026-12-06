#!/usr/bin/env python3
"""Exercise the actual native log text reconciler without a game or log files."""
import subprocess
import tempfile
from pathlib import Path

app = Path(__file__).resolve().parents[1]
source = (app / "Views/LogsView.swift").read_text()
line = source[source.index("private struct SessionLogLine"):source.index("struct LogsView: View")]
native = source[source.index("private final class SessionLogTextTarget"):]
fixture = r"""
@main struct NativeLogChecks {
    @MainActor static func main() {
        _ = NSApplication.shared
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 200))
        let text = NativeSessionLogTextView(frame: scroll.bounds)
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        scroll.documentView = text
        let coordinator = SessionLogTextView.Coordinator()
        text.delegate = coordinator
        let target = SessionLogTextTarget()
        target.view = text
        var copied: String?
        text.onPlainCopy = { copied = $0 }
        func row(_ timestamp: String, _ message: String) -> SessionLogLine {
            SessionLogLine(time: timestamp, source: "Fixture", message: message, level: "ERROR")
        }
        let base = row("2026-12-06T21:00:00Z", "first\n{\"context\":\"" + String(repeating: "界", count: 4096) + "\"}")
        let newer = row("2026-12-06T21:00:00.01Z", "second")
        let tied = row("2026-12-06T21:00:00.01Z", "third")
        precondition(base.chronologicalKey < newer.chronologicalKey)
        precondition(newer.chronologicalKey == tied.chronologicalKey)
        func show(_ rows: [SessionLogLine], key: String = "ALL") {
            coordinator.update(SessionLogTextView(rows: rows, followLatest: true, scheme: .dark,
                target: target, filterKey: key, emptyText: "Empty", copyTitle: "Copy", selectAllTitle: "Select All",
                onCopy: { copied = $0 }), scroll: scroll, text: text)
        }
        let initial = Array(SessionLogLine.chronological([newer, base]).reversed())
        let refreshed = Array(SessionLogLine.chronological([newer, base, tied]).reversed())
        precondition(refreshed == [tied, newer, base])
        show(initial)
        let original = newer.plainText + "\n" + base.plainText + "\n"
        precondition(text.string == original)
        let selection = NSRange(location: 0, length: (original as NSString).length - 1)
        text.setSelectedRange(selection)
        show(refreshed)
        precondition(text.selectedRange() == selection)
        precondition(text.string == original)
        text.copy(nil)
        precondition(copied == newer.plainText + "\n" + base.plainText)
        text.setSelectedRange(NSRange(location: 0, length: 0))
        coordinator.applyPending()
        precondition(text.string == tied.plainText + "\n" + original)
        text.selectAll(nil)
        text.copy(nil)
        precondition(copied == text.string)
        show([base], key: "first")
        precondition(text.string == base.plainText + "\n" && !text.hasSelection)
        show([], key: "not found")
        precondition(text.string == "Empty")
        print("PASS log timestamps, ordered prepend, cross-entry native plain copy, selection preservation and filter changes")
    }
}
"""
with tempfile.TemporaryDirectory(prefix="hd2-native-logs-") as directory:
    tmp = Path(directory)
    checks = tmp / "NativeLogsChecks.swift"
    checks.write_text("import SwiftUI\nimport AppKit\n" + line + native + fixture)
    binary = tmp / "native-log-checks"
    subprocess.run(["/usr/bin/xcrun", "swiftc", "-parse-as-library", str(checks),
                    str(app / "App/DesignSystem/TacticalColors.swift"), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)

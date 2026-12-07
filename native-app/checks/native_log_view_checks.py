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
        let text = NativeSessionLogTextView.structured(frame: scroll.bounds)
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        text.isVerticallyResizable = true
        text.maxSize = NSSize(width: 420, height: 12000)
        text.textContainer?.widthTracksTextView = true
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
        func show(_ rows: [SessionLogLine], key: String = "ALL", follow: Bool = true) {
            coordinator.update(SessionLogTextView(rows: rows, followLatest: follow, scheme: .dark,
                target: target, filterKey: key, emptyText: "Empty", unclassifiedTitle: "Unclassified", copyTitle: "Copy", selectAllTitle: "Select All",
                onCopy: { copied = $0 }), scroll: scroll, text: text)
        }
        let initial = Array(SessionLogLine.chronological([newer, base]).reversed())
        let refreshed = Array(SessionLogLine.chronological([newer, base, tied]).reversed())
        precondition(refreshed == [tied, newer, base])
        show(initial)
        func displayed(_ row: SessionLogLine) -> String { row.displayedText(unclassified: "Unclassified") }
        let original = displayed(newer) + displayed(base)
        precondition(scroll.contentView.bounds.minY == 0)
        precondition(text.string == original)
        let east = TimeZone(secondsFromGMT: 8 * 3600)!
        let west = TimeZone(secondsFromGMT: -(5 * 3600 + 30 * 60))!
        precondition(newer.displayTime(in: east) == "2026-12-07 05:00:00.01 +08:00")
        precondition(newer.displayTime(in: west) == "2026-12-06 15:30:00.01 -05:30")
        precondition(newer.plainText.hasPrefix("2026-12-06T21:00:00.01Z"))
        precondition(row("invalidZ", "unknown").displayTime(in: east) == "invalidZ")
        precondition(original.hasPrefix(newer.displayTime() + "   [Fixture]   [ERROR]\nsecond\n\n"))
        precondition(text.layoutManager is SessionLogLayoutManager)
        let firstSeparator = (displayed(newer) as NSString).length - 1
        precondition(text.textStorage?.attribute(SessionLogLayoutManager.separator,
                     at: firstSeparator, effectiveRange: nil) is NSColor)
        precondition(text.textStorage?.attribute(SessionLogLayoutManager.separator,
                     at: firstSeparator - 1, effectiveRange: nil) == nil)
        let layout = text.layoutManager!
        let container = text.textContainer!
        layout.ensureLayout(for: container)
        let glyph = layout.glyphIndexForCharacter(at: firstSeparator)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 420, pixelsHigh: 200,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.black.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 420, height: 200)).fill()
        layout.drawBackground(forGlyphRange: NSRange(location: glyph, length: 1), at: .zero)
        NSGraphicsContext.restoreGraphicsState()
        precondition((0..<200).contains { (bitmap.colorAt(x: 100, y: $0)?.redComponent ?? 0) > 0.05 },
                     "The actual TextKit separator must paint into the blank row")
        let selection = NSRange(location: 0, length: (original as NSString).length - 2)
        text.setSelectedRange(selection)
        show(refreshed)
        precondition(text.selectedRange() == selection)
        precondition(text.string == original)
        text.copy(nil)
        precondition(copied == String(original.dropLast(2)))
        text.setSelectedRange(NSRange(location: 0, length: 0))
        coordinator.applyPending()
        precondition(text.string == displayed(tied) + original)
        text.selectAll(nil)
        text.copy(nil)
        precondition(copied == text.string)
        show([base], key: "first")
        precondition(text.string == displayed(base) && !text.hasSelection)

        // Exercise the native scroll observation, not just a duplicated state model.
        let clip = scroll.contentView
        text.setFrameSize(NSSize(width: 420, height: 5000))
        func moveViewport(to y: CGFloat) {
            clip.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(clip)
        }
        moveViewport(to: 75)
        precondition(clip.bounds.minY > 20)
        show([newer, base], key: "first")
        precondition(clip.bounds.minY > 20, "Reading older entries must pause automatic following")
        let bottom = clip.documentRect.maxY - clip.bounds.height
        moveViewport(to: bottom)
        let atBottom = clip.bounds.minY
        precondition(atBottom > 200)
        show([newer, base], key: "first")
        precondition(clip.bounds.minY == atBottom, "Reaching bottom must not jump until the next arrival")
        show([tied, newer, base], key: "first")
        precondition(clip.bounds.minY == 0, "Reaching bottom re-arms newest-first follow")

        moveViewport(to: 75)
        show([tied, newer, base], key: "first", follow: false)
        moveViewport(to: clip.documentRect.maxY - clip.bounds.height)
        let afterDisable = row("2026-12-06T21:00:01Z", "new after switch off")
        show([afterDisable, tied, newer, base], key: "first", follow: false)
        precondition(clip.bounds.minY > 20)
        show([afterDisable, tied, newer, base], key: "first")
        precondition(clip.bounds.minY == 0, "Explicitly re-enabling Follow Latest jumps back to newest")
        show([], key: "not found")
        precondition(text.string == "Empty")
        print("PASS log timestamps, ordered prepend, cross-entry native plain copy, selection preservation, filter changes, and pause/resume through actual viewport bounds")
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

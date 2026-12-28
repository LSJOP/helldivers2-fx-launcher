#!/usr/bin/env python3
"""Exercise the actual native log text reconciler without a game or log files."""
import subprocess
import tempfile
from pathlib import Path

app = Path(__file__).resolve().parents[1]
source = (app / "Views/LogsView.swift").read_text()
line = source[source.index("private struct SessionLogLine"):source.index("struct LogsView: View")]
native = source[source.index("private final class SessionLogTextTarget"):]
contract = (app / "Core/CoreSupport.swift").read_text()
severity = contract[contract.index("enum SessionLogSeverity"):contract.index("enum CoreClock")]
launch = (app / "Models/LaunchSession.swift").read_text()
timestamp = launch[launch.index("enum LogTimestamp"):launch.index("/// An in-memory export snapshot")]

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
            SessionLogLine(time: timestamp, source: "Fixture", message: message, level: .error)
        }
        let base = row("2026-12-06T21:00:00Z", "first\n{\"context\":\"" + String(repeating: "界", count: 4096) + "\"}")
        let newer = row("2026-12-06T21:00:00.01Z", "second")
        let tied = row("2026-12-06T21:00:00.01Z", "third")
        precondition(base.chronologicalKey < newer.chronologicalKey)
        precondition(newer.chronologicalKey == tied.chronologicalKey)
        let titles = Dictionary(uniqueKeysWithValues: SessionLogSeverity.allCases.map { ($0, $0.rawValue) })
        func show(_ rows: [SessionLogLine], key: String = "ALL", follow: Bool = true) {
            coordinator.update(SessionLogTextView(rows: rows, followLatest: follow, scheme: .dark,
                target: target, filterKey: key, emptyText: "Empty", titles: titles, copyTitle: "Copy", selectAllTitle: "Select All",
                onCopy: { copied = $0 }), scroll: scroll, text: text)
        }
        let initial = Array(SessionLogLine.chronological([newer, base]).reversed())
        let refreshed = Array(SessionLogLine.chronological([newer, base, tied]).reversed())
        precondition(refreshed == [tied, newer, base])
        show(initial)
        func displayed(_ row: SessionLogLine) -> String { row.displayedText(titles: titles) }
        let original = displayed(newer) + displayed(base)
        precondition(scroll.contentView.bounds.minY == 0)
        precondition(text.string == original)
        let east = TimeZone(secondsFromGMT: 8 * 3600)!
        let west = TimeZone(secondsFromGMT: -(5 * 3600 + 30 * 60))!
        precondition(newer.displayTime(in: east) == "2026-12-07 05:00:00")
        precondition(newer.displayTime(in: west) == "2026-12-06 15:30:00")
        precondition(newer.plainText.hasPrefix("2026-12-06T21:00:00.01Z"))
        precondition(row("invalidZ", "unknown").displayTime(in: east) == "invalidZ")
        precondition(original.hasPrefix(newer.displayTime() + "   [Fixture]\tERROR\nsecond\n\n"))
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
        show([tied, newer, base], key: "first")
        precondition(clip.bounds.minY > 200, "Reaching the oldest end must not re-arm follow")
        moveViewport(to: 0)
        let afterReturn = row("2026-12-06T21:00:00.015Z", "new after return to top")
        show([afterReturn, tied, newer, base], key: "first")
        precondition(clip.bounds.minY == 0, "Returning to the newest end re-arms follow")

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
        let levels = SessionLogSeverity.allCases
        precondition(levels.count == 6)
        precondition(SessionLogSeverity(explicit: "warning") == .warning)
        precondition(SessionLogSeverity(explicit: "OK") == .unclassified)
        precondition(SessionLogSeverity(explicit: nil) == .unclassified)
        let six = levels.enumerated().map { index, severity in
            SessionLogLine(time: "2026-12-06T21:00:00.00\(index)Z", source: "Fixture",
                           message: "Sample \(index)", level: severity)
        }
        for row in six {
            precondition(SessionLogLine.filtered(six, level: row.level, search: "", titles: titles) == [row])
            precondition(SessionLogLine.filtered(six, level: nil, search: row.message, titles: titles) == [row])
        }
        show(Array(six.reversed()), key: "all-levels")
        guard let storage = text.textStorage else { fatalError("Missing text storage") }
        var colors: [NSColor] = []
        var bounds: [NSRect] = []
        let badgeLayout = layout as! SessionLogLayoutManager
        layout.ensureLayout(for: container)
        storage.enumerateAttribute(SessionLogLayoutManager.badge, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let value = value as? NSColor else { return }
            colors.append(value)
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let box = badgeLayout.badgeBounds(glyphs: glyphs)!
            let label = layout.boundingRect(forGlyphRange: glyphs, in: container)
            precondition(abs(label.midX - box.midX - SessionLogLayoutManager.titleShift) < 1.5, "Selectable title is not horizontally centered in \(box): \(label)")
            bounds.append(box)
        }
        precondition(colors.count == 6 && Set(colors).count == 5, "Only DEBUG and UNCLASSIFIED intentionally share a color")
        precondition(Set(bounds.map(\.maxX)).count == 1 && Set(bounds.map(\.width)).count == 1,
                     "All six badge outlines must share a trailing edge and width: \(bounds)")
        precondition(bounds.allSatisfy { $0.maxX > 300 && $0.height == 26 },
                     "Badges must keep a uniform height and use the trailing viewport")
        let badgeRange = (storage.string as NSString).range(of: "UNCLASSIFIED")
        let badgeGlyphs = layout.glyphRange(forCharacterRange: badgeRange, actualCharacterRange: nil)
        let badgeRect = badgeLayout.badgeBounds(glyphs: badgeGlyphs)!
        let badgeBitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 420, pixelsHigh: 200,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let badgeBitmapContext = NSGraphicsContext(bitmapImageRep: badgeBitmap)!.cgContext
        badgeBitmapContext.translateBy(x: 0, y: 200)
        badgeBitmapContext.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: badgeBitmapContext, flipped: true)
        NSColor.black.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 420, height: 200)).fill()
        layout.drawBackground(forGlyphRange: badgeGlyphs, at: NSPoint(x: 0, y: 25))
        NSGraphicsContext.restoreGraphicsState()
        let outlineX = Int(badgeRect.maxX - 1)
        let borderYs = (0..<200).filter { (badgeBitmap.colorAt(x: outlineX, y: $0)?.redComponent ?? 0) > 0.15 }
        precondition(!borderYs.isEmpty, "The actual TextKit badge must paint a colored outline")
        let inkBitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 420, pixelsHigh: 200,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let inkBitmapContext = NSGraphicsContext(bitmapImageRep: inkBitmap)!.cgContext
        inkBitmapContext.translateBy(x: 0, y: 200)
        inkBitmapContext.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: inkBitmapContext, flipped: true)
        NSColor.black.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 420, height: 200)).fill()
        layout.drawGlyphs(forGlyphRange: badgeGlyphs, at: NSPoint(x: 0, y: 25))
        NSGraphicsContext.restoreGraphicsState()
        let inkXs = Int(badgeRect.midX - 15)..<Int(badgeRect.maxX - 2)
        let inkYs = (0..<200).filter { y in
            inkXs.contains { (inkBitmap.colorAt(x: $0, y: y)?.redComponent ?? 0) > 0.3 }
        }
        precondition(!inkYs.isEmpty, "The actual selectable badge text must paint, not a separate label")
        let borderCenter = Double(borderYs.first! + borderYs.last!) / 2
        let inkCenter = Double(inkYs.first! + inkYs.last!) / 2
        precondition(abs(borderCenter - inkCenter) <= 2,
                     "Badge glyph ink must be vertically centered: border \(borderYs), ink \(inkYs)")
        let badgeTitleWidth = storage.attribute(SessionLogLayoutManager.badgeTitleWidth,
            at: badgeRange.location, effectiveRange: nil) as! CGFloat
        let iconX = badgeRect.midX - (badgeTitleWidth + SessionLogLayoutManager.iconSize
            + SessionLogLayoutManager.iconGap) / 2
        precondition((Int(ceil(iconX))..<Int(iconX + SessionLogLayoutManager.iconSize)).contains { x in
            (0..<200).contains { y in (inkBitmap.colorAt(x: x, y: y)?.redComponent ?? 0) > 0.2 }
        }, "Decorative icon must paint separately from the selectable title")

        let token = String(repeating: "abcdefgh0123456789", count: 45)
        let longMessages = ["https://example.invalid/" + token, "{\"value\":\"" + token + "\"}",
                            "/tmp/testing/" + token, token]
        let wraps = longMessages.map { row("2026-12-06T21:00:00Z", $0) }
        show(wraps, key: "wrap")
        layout.ensureLayout(for: container)
        let plain = wraps.map(displayed).joined()
        precondition(storage.string == plain && wraps.map(\.message) == longMessages,
                     "Display wraps must not insert text, shorten URLs or change raw messages")
        let maxBodyX = badgeRect.minX - 12
        for message in longMessages {
            let characters = (storage.string as NSString).range(of: message)
            let glyphs = layout.glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
            var lines = 0
            layout.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
                lines += 1
                precondition(used.maxX <= maxBodyX,
                             "Message ran into the badge column: \(used.maxX) > \(maxBodyX)")
            }
            precondition(lines > 3, "Long unbroken text must wrap into several native fragments")
        }
        text.selectAll(nil)
        text.copy(nil)
        precondition(copied == plain)
        print("PASS unbroken URL, JSON, paths and identifiers wrap with a gap without altering native copy")
        // Model the representable's real lifecycle: start without a frame,
        // install mixed Chinese labels and real-width sources, then tile.
        let delayed = SessionLogScrollView(frame: .zero)
        delayed.hasVerticalScroller = true
        delayed.autohidesScrollers = true
        let lateText = NativeSessionLogTextView.structured(frame: .zero)
        lateText.isSelectable = true
        lateText.isVerticallyResizable = true
        lateText.isHorizontallyResizable = false
        lateText.autoresizingMask = [.width]
        lateText.minSize = .zero
        lateText.maxSize = NSSize(width: 1200, height: 12000)
        lateText.textContainerInset = NSSize(width: 10, height: 10)
        delayed.documentView = lateText
        let lateTarget = SessionLogTextTarget()
        lateTarget.view = lateText
        let late = SessionLogTextView.Coordinator()
        lateText.delegate = late
        let chinese: [SessionLogSeverity: String] = [.debug: "调试", .info: "信息", .success: "成功",
                .warning: "警告", .error: "错误", .unclassified: "未分类"]
        let mixed = zip(six, ["App", "Workflow", "Native action", "SSH", "Updates", "External"]).map {
            SessionLogLine(time: $0.time, source: $1, message: $0.message, level: $0.level)
        }
        late.update(SessionLogTextView(rows: mixed, followLatest: true, scheme: .dark,
            target: lateTarget, filterKey: "ALL", emptyText: "无记录", titles: chinese, copyTitle: "复制", selectAllTitle: "全选",
            onCopy: { _ in }), scroll: delayed, text: lateText)
        precondition(lateText.string.isEmpty, "The zero-size native view must wait to assign tab stops")
        func checkLateWidth(_ width: CGFloat) {
            delayed.setFrameSize(NSSize(width: width, height: 380))
            delayed.tile()
            delayed.layoutSubtreeIfNeeded()
            // Wait for the actual deferred viewport update on a hosted Mac.
            // A fixed 50 ms can expire before AppKit and the main queue reflow.
            let deadline = ProcessInfo.processInfo.systemUptime + 2
            while ProcessInfo.processInfo.systemUptime < deadline {
                let widthChanged = abs((lateText.textContainer?.containerSize.width ?? 0) - (width - 20)) < 32
                if widthChanged, (lateText.textStorage?.length ?? 0) > 0 {
                    let layout = lateText.layoutManager as! SessionLogLayoutManager
                    let storage = lateText.textStorage!
                    var trailingEdge: CGFloat?
                    storage.enumerateAttribute(SessionLogLayoutManager.badge, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
                        guard value != nil else { return }
                        trailingEdge = layout.badgeBounds(glyphs: layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil))?.maxX
                        stop.pointee = true
                    }
                    if let trailingEdge, abs(trailingEdge - (width - 25)) < 30 { break }
                }
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            let storage = lateText.textStorage!
            let layout = lateText.layoutManager!
            let container = lateText.textContainer!
            layout.ensureLayout(for: container)
            var trailing: [CGFloat] = []
            storage.enumerateAttribute(SessionLogLayoutManager.badge, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                guard value != nil else { return }
                let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                let box = (layout as! SessionLogLayoutManager).badgeBounds(glyphs: glyphs)!
                precondition(abs(layout.boundingRect(forGlyphRange: glyphs, in: container).midX - box.midX - SessionLogLayoutManager.titleShift) < 1.5,
                             "Late layout no longer centers the localized text")
                trailing.append(box.maxX)
            }
            precondition(trailing.count == 6 && trailing.max()! - trailing.min()! < 1, "Late layout lost right alignment at \(width): \(trailing)")
            precondition(trailing.min()! > width - 60, "Late layout retained a stale width: \(trailing)")
        }
        checkLateWidth(910)
        checkLateWidth(468)
        text.setSelectedRange(NSRange(location: 0, length: 0))
        let oldest = row("2026-12-06T21:00:00Z", "旧行 👩🏽‍🔧\nsecond line")
        let added = row("2026-12-06T21:00:02Z", "新行 🚀")
        for next in [[newer, base, oldest], [tied, newer, base, oldest], [added, tied, newer, base],
                     [added, tied], [added, tied, oldest], [added, base]] {
            show(next, key: "rolling")
            precondition(text.string == next.map(displayed).joined(), "Rolling UTF-16 patch must match full rendering")
        }
        print("PASS native log prepend, rotation, suffix replacement and trimming with multiline and non-BMP text")

        print("PASS late zero-to-wide AppKit tile and subsequent narrow resize with mixed Chinese labels and source widths")
        print("PASS all six explicit levels, filtering, palette and actual glyph/outline centering")
        print("PASS log timestamps, ordered prepend, cross-entry native plain copy, selection preservation, filter changes, and pause/resume through actual viewport bounds")
    }
}
"""
with tempfile.TemporaryDirectory(prefix="hd2-native-logs-") as directory:
    tmp = Path(directory)
    checks = tmp / "NativeLogsChecks.swift"
    # This extracted Log/TextKit executable is not an application distribution.
    # Keep the normal Release branch of TacticalColors compilable without linking
    # the entire launcher; production identity comes from CoreSupport in the App.
    non_beta_identity = "enum LauncherDistribution { static let stableID = \"com.lsjop.helldivers2fx.native.phase1\"; static let isBeta = false }\n"
    checks.write_text("import SwiftUI\nimport AppKit\nimport CoreText\n" +
                      non_beta_identity + severity + timestamp + line + native + fixture)
    binary = tmp / "native-log-checks"
    subprocess.run(["/usr/bin/xcrun", "swiftc", "-parse-as-library", str(checks),
                    str(app / "App/DesignSystem/TacticalColors.swift"), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)

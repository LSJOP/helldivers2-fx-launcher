import SwiftUI
import AppKit
import UniformTypeIdentifiers

private struct LogExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

private struct SessionLogLine: Equatable {
    let time: String
    let source: String
    let message: String
    let level: String

    var header: String { "\(time) [\(source)] [\(level)]" }
    var plainText: String { "\(header) \(message)" }

    private static let utcClock = ISO8601DateFormatter()
    private static let utcClockWithFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    func displayTime(in zone: TimeZone = .autoupdatingCurrent) -> String {
        guard time.hasSuffix("Z") else { return time }
        let split = time.dropLast().split(separator: ".", maxSplits: 1)
        let hasFraction = split.count > 1
        decoder: do {
            let parser = hasFraction ? Self.utcClockWithFraction : Self.utcClock
            guard let date = parser.date(from: time) else { break decoder }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let dateParts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            guard let year = dateParts.year, let month = dateParts.month, let day = dateParts.day,
                  let hour = dateParts.hour, let minute = dateParts.minute, let second = dateParts.second else { break decoder }
            let offset = zone.secondsFromGMT(for: date)
            let suffix = hasFraction ? "." + String(split[1]) : ""
            return String(format: "%04d-%02d-%02d %02d:%02d:%02d%@ %@%02d:%02d",
                          year, month, day, hour, minute, second, suffix,
                          offset < 0 ? "-" : "+", abs(offset) / 3600, (abs(offset) % 3600) / 60)
        }
        return time
    }

    // Display local time without changing UTC sources, sorting or export.
    func displayHeader(unclassified: String) -> (time: String, source: String, severity: String) {
        (displayTime() + "   ", "[" + source + "]   ", "[" + (level == "UNCLASSIFIED" ? unclassified : level) + "]")
    }
    func displayedText(unclassified: String) -> String {
        let fields = displayHeader(unclassified: unclassified)
        return fields.time + fields.source + fields.severity + "\n" + message + "\n\n"
    }

    // Producers use UTC ISO8601 with optional fractional seconds. A bare
    // second sorts before its fractional forms; the trailing Z must not flip it.
    var chronologicalKey: String {
        guard time.hasSuffix("Z") else { return time == "—" ? "" : time }
        let fields = time.dropLast().split(separator: ".", maxSplits: 1)
        guard let seconds = fields.first else { return "" }
        let fraction = fields.count > 1 ? String(fields[1].prefix(9)) : ""
        return String(seconds) + "." + fraction.padding(toLength: 9, withPad: "0", startingAt: 0)
    }

    // Each existing producer buffer is in ingestion order. The bridge does
    // not provide a shared sequence number for records from other producers.
    static func chronological(_ lines: [Self]) -> [Self] {
        let ordered = lines.enumerated().map { ($0.offset, $0.element.chronologicalKey, $0.element) }
        return ordered.sorted { a, b in a.1 == b.1 ? a.0 < b.0 : a.1 < b.1 }.map { $0.2 }
    }
}

struct LogsView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var tasks: TaskManager
    @State private var search = ""
    @State private var level = "ALL"
    @State private var followLatest = true
    @State private var showExporter = false
    @State private var exportFailed = false
    @State private var exportText = ""
    @State private var copied: CopyKind?
    @State private var feedbackTask: Task<Void, Never>?
    @State private var textTarget = SessionLogTextTarget()
    @Environment(\.colorScheme) private var scheme

    private enum CopyKind { case diagnostic, logs }

    init(state: AppState) {
        self.state = state
        _tasks = ObservedObject(wrappedValue: state.tasks)
    }

    private var chronologicalLines: [SessionLogLine] {
        let redactor = state.credentials.redactor
        let swift = state.sessionLogs.map { text in
            guard let separator = text.range(of: "  ") else {
                return SessionLogLine(time: "—", source: "App", message: redactor.text(text), level: "UNCLASSIFIED")
            }
            return SessionLogLine(time: redactor.text(String(text[..<separator.lowerBound])),
                                  source: "App", message: redactor.text(String(text[separator.upperBound...])),
                                  level: "UNCLASSIFIED")
        }
        func line(_ row: [String: JSONValue], runtime: Bool) -> SessionLogLine {
            let severity = row["level"]?.text?.uppercased() ?? "UNCLASSIFIED"
            let message = row["message"]?.text ?? ""
            let status = runtime ? row["status"]?.text ?? "" : ""
            return SessionLogLine(time: redactor.text(row["at"]?.text ?? "—"),
                                  source: redactor.text(runtime ? row["source"]?.text ?? "Core" : "Core"),
                                  message: redactor.text(status.isEmpty ? message : message + " " + status),
                                  level: ["INFO", "SUCCESS", "WARNING", "ERROR", "DEBUG"].contains(severity) ? severity : "UNCLASSIFIED")
        }
        let bridge = state.rows("get_logs", "entries").map { line($0, runtime: false) }
        let runtime = state.runtimeLogs.map { line($0, runtime: true) }
        return SessionLogLine.chronological(swift + bridge + runtime)
    }

    var body: some View {
        let c = TacticalColors(scheme: scheme)
        let all = chronologicalLines
        let filtered = all.reversed().filter {
            (level == "ALL" || $0.level == level)
                && (search.isEmpty || $0.plainText.localizedCaseInsensitiveContains(search))
        }
        VStack(alignment: .leading, spacing: 8) {
            TacticalPageHeader(title: state.t("ui.306"))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { refreshButton; diagnosticButton; copyButton(filtered); exportButton(all) }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) { refreshButton; diagnosticButton }
                    HStack(spacing: 8) { copyButton(filtered); exportButton(all) }
                }
            }
            if exportFailed { TacticalWarningBanner(text: state.t("ui.logs.exportFailed"), isError: true) }
            DisclosureGroup(state.t("ui.096")) { LegacyOperationsView(state: state, scope: "logs") }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { filters; searchField; followToggle }
                VStack(alignment: .leading, spacing: 6) { searchField; HStack { filters; followToggle } }
            }
            SessionLogTextView(rows: filtered, followLatest: followLatest, scheme: scheme,
                               target: textTarget, filterKey: level + "\0" + search, emptyText: state.t("ui.200"),
                               unclassifiedTitle: state.t("ui.364"), copyTitle: state.t("ui.081"), selectAllTitle: state.t("ui.logs.selectAll"),
                               onCopy: { value in copy(value, kind: .logs) })
                .frame(height: 420)
                .background(c.secondary, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(c.line).allowsHitTesting(false))
                .accessibilityIdentifier("logs.content")
        }
        .fileExporter(isPresented: $showExporter, document: LogExportDocument(text: exportText), contentType: .plainText,
                      defaultFilename: state.t("ui.brand.name") + "-" + state.t("ui.187")) { result in
            if case .failure = result { exportFailed = true }
        }
        .onDisappear { feedbackTask?.cancel(); copied = nil }
    }

    private var followToggle: some View {
        Toggle(state.t("ui.logs.autoScroll"), isOn: $followLatest).toggleStyle(.checkbox)
    }
    private var refreshButton: some View {
        TacticalButton(title: state.t("ui.262"), symbol: "arrow.clockwise", loading: state.refreshing,
                       disabledReason: tasks.busy ? state.t("ui.016") : nil) { state.refresh() }
            .help(state.t("ui.263"))
            .accessibilityIdentifier("refresh")
    }
    private var diagnosticButton: some View {
        TacticalButton(title: state.t(copied == .diagnostic ? "ui.setup.diagnosticCopied" : "ui.setup.copyDiagnostic"),
                       symbol: "list.clipboard") {
            copy(state.firstRunDiagnosticReport(), kind: .diagnostic)
        }
    }
    private func copyButton(_ rows: [SessionLogLine]) -> some View {
        TacticalButton(title: state.t(copied == .logs ? "ui.logs.copied" : "ui.081"), symbol: "doc.on.doc",
                       disabledReason: rows.isEmpty ? state.t("ui.197") : nil) {
            copy(textTarget.view?.selectedPlainText ?? rawText(rows), kind: .logs)
        }
    }
    private func exportButton(_ rows: [SessionLogLine]) -> some View {
        TacticalButton(title: state.t("ui.logs.export"), symbol: "square.and.arrow.up",
                       disabledReason: rows.isEmpty ? state.t("ui.197") : nil) {
            exportText = state.t("ui.logs.exportHeader") + "\n" + rawText(rows)
            exportFailed = false
            showExporter = true
        }
    }
    private var filters: some View {
        Picker(state.t("ui.182"), selection: $level) {
            Text(state.t("ui.010")).tag("ALL")
            Text(state.t("ui.364")).tag("UNCLASSIFIED")
            ForEach(["INFO", "SUCCESS", "WARNING", "ERROR", "DEBUG"], id: \.self) { Text($0).tag($0) }
        }.frame(maxWidth: 175)
    }
    private var searchField: some View {
        TextField(state.t("ui.298"), text: $search).textFieldStyle(.roundedBorder)
            .accessibilityLabel(state.t("ui.297"))
    }
    private func rawText(_ rows: [SessionLogLine]) -> String {
        state.credentials.redactor.text(rows.map(\.plainText).joined(separator: "\n"))
    }
    private func copy(_ text: String, kind: CopyKind) {
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(state.credentials.redactor.text(text), forType: .string) else { return }
        feedbackTask?.cancel()
        copied = kind
        feedbackTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = nil }
        }
    }
}

// SwiftUI owns log data and filtering; only AppKit owns the text selection.
private final class SessionLogTextTarget {
    weak var view: NativeSessionLogTextView?
}

// The separator is painted under the blank line already in the text model.
// It has no characters to leak into selection, copying or export.
private final class SessionLogLayoutManager: NSLayoutManager {
    static let separator = NSAttributedString.Key("hd2.log.separator")

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, glyphsToShow.length > 0 else { return }
        let visible = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        storage.enumerateAttribute(Self.separator, in: visible) { value, characters, _ in
            guard let color = value as? NSColor else { return }
            for character in characters.location..<NSMaxRange(characters) {
                let glyph = glyphIndexForCharacter(at: character)
                guard NSLocationInRange(glyph, glyphsToShow), glyph < numberOfGlyphs else { continue }
                let fragment = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                let inset: CGFloat = 5
                guard fragment.width > 2 * inset else { continue }
                let y = (origin.y + fragment.midY).rounded(.down) + 0.5
                let line = NSBezierPath()
                line.move(to: NSPoint(x: origin.x + fragment.minX + inset, y: y))
                line.line(to: NSPoint(x: origin.x + fragment.maxX - inset, y: y))
                line.lineWidth = 1
                color.setStroke()
                line.stroke()
            }
        }
    }
}

private final class NativeSessionLogTextView: NSTextView {
    static func structured(frame: NSRect) -> NativeSessionLogTextView {
        let storage = NSTextStorage()
        let layout = SessionLogLayoutManager()
        let container = NSTextContainer(containerSize: NSSize(width: frame.width, height: .greatestFiniteMagnitude))
        container.widthTracksTextView = true
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        return NativeSessionLogTextView(frame: frame, textContainer: container)
    }

    var didFinishMouseSelection: (() -> Void)?
    var onPlainCopy: ((String) -> Void)?
    var copyTitle = ""
    var selectAllTitle = ""
    private(set) var selectingWithMouse = false

    var hasSelection: Bool { selectedRanges.contains { $0.rangeValue.length > 0 } }

    var selectedPlainText: String? {
        let text = string as NSString
        let parts = selectedRanges.map(\.rangeValue).filter {
            $0.length > 0 && $0.location <= text.length && $0.length <= text.length - $0.location
        }.map { text.substring(with: $0) }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    override func mouseDown(with event: NSEvent) {
        selectingWithMouse = true
        defer {
            selectingWithMouse = false
            didFinishMouseSelection?()
        }
        super.mouseDown(with: event)
    }

    override func copy(_ sender: Any?) {
        if let selectedPlainText { onPlainCopy?(selectedPlainText) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        let copyItem = menu.addItem(withTitle: copyTitle, action: #selector(copy(_:)), keyEquivalent: "")
        copyItem.target = self
        let selectAllItem = menu.addItem(withTitle: selectAllTitle, action: #selector(selectAll(_:)), keyEquivalent: "")
        selectAllItem.target = self
        return menu
    }
}

private struct SessionLogTextView: NSViewRepresentable {
    let rows: [SessionLogLine]
    let followLatest: Bool
    let scheme: ColorScheme
    let target: SessionLogTextTarget
    let filterKey: String
    let emptyText: String
    let unclassifiedTitle: String
    let copyTitle: String
    let selectAllTitle: String
    let onCopy: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let text = NativeSessionLogTextView.structured(frame: .zero)
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        text.drawsBackground = false
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.minSize = .zero
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.textContainerInset = NSSize(width: 10, height: 10)
        text.textContainer?.widthTracksTextView = true
        text.delegate = context.coordinator
        text.setAccessibilityIdentifier("logs.text")
        scroll.documentView = text
        target.view = text
        text.didFinishMouseSelection = { [weak coordinator = context.coordinator] in coordinator?.applyPending() }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let text = scroll.documentView as? NativeSessionLogTextView else { return }
        text.onPlainCopy = onCopy
        text.copyTitle = copyTitle
        text.selectAllTitle = selectAllTitle
        context.coordinator.update(self, scroll: scroll, text: text)
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        private weak var scroll: NSScrollView?
        private weak var text: NativeSessionLogTextView?
        private var pending: SessionLogTextView?
        private var rendered: [SessionLogLine] = []
        private var lastScheme: ColorScheme?
        private var lastEmptyText: String?
        private var lastUnclassifiedTitle: String?
        private var followEnabled = false
        private var followArmed = true
        private var lastObservedY: CGFloat?
        private var scrollObserver: NSObjectProtocol?
        private var lastFilterKey: String?
        private var updating = false

        func update(_ view: SessionLogTextView, scroll: NSScrollView, text: NativeSessionLogTextView) {
            if self.scroll !== scroll {
                if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
                let clip = scroll.contentView
                clip.postsBoundsChangedNotifications = true
                lastObservedY = clip.bounds.minY
                scrollObserver = NotificationCenter.default.addObserver(
                    forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
                ) { [weak self, weak clip] _ in
                    // This notification is delivered on the main queue.
                    MainActor.assumeIsolated {
                        guard let clip else { return }
                        self?.scrollBoundsChanged(clip)
                    }
                }
                self.scroll = scroll
            }
            self.text = text
            pending = view
            applyPending()
        }

        deinit {
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        }

        private func scrollBoundsChanged(_ clip: NSClipView) {
            let y = clip.bounds.minY
            defer { lastObservedY = y }
            guard !updating, let previousY = lastObservedY, abs(y - previousY) > 0.75 else { return }
            trackManualScroll(fromTop: y - clip.documentRect.minY,
                              fromBottom: clip.documentRect.maxY - clip.bounds.maxY)
        }

        // Keep newest-first order. Browsing the interior pauses follow.
        // Reaching either edge re-arms the next arrival without a forced jump now.
        func trackManualScroll(fromTop: CGFloat, fromBottom: CGFloat) {
            guard followEnabled else { return }
            followArmed = fromTop <= 3 || fromBottom <= 3
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !updating, text?.hasSelection != true else { return }
            // Leave AppKit's current key or mouse selection transaction first.
            DispatchQueue.main.async { [weak self] in self?.applyPending() }
        }

        func applyPending() {
            guard !updating, let view = pending, let scroll, let text,
                  !text.selectingWithMouse, let storage = text.textStorage else { return }
            let deliberateFilterChange = lastFilterKey.map { $0 != view.filterKey } ?? false
            // Background refreshes must never replace a selected range. A filter
            // typed or chosen by the user intentionally replaces the result set.
            guard !text.hasSelection || deliberateFilterChange else { return }
            pending = nil
            updating = true
            lastFilterKey = view.filterKey
            if deliberateFilterChange && text.hasSelection { text.setSelectedRange(NSRange(location: 0, length: 0)) }
            defer { updating = false }

            let rowsChanged = rendered != view.rows
            let changed = rowsChanged || lastScheme != view.scheme || lastEmptyText != view.emptyText
                || lastUnclassifiedTitle != view.unclassifiedTitle
            let justEnabled = view.followLatest && !followEnabled
            if justEnabled || deliberateFilterChange { followArmed = true }
            let followNow = lastScheme == nil || (view.followLatest && (justEnabled || deliberateFilterChange
                || (rowsChanged && followArmed)))
            followEnabled = view.followLatest
            guard changed else {
                if followNow { move(scroll, to: .zero) }
                return
            }
            let clip = scroll.contentView
            let oldOrigin = clip.bounds.origin
            let colors = TacticalColors(scheme: view.scheme)
            let previous = rendered
            let firstRetained = previous.first.flatMap { view.rows.firstIndex(of: $0) }
            var retainedCount = 0
            if let firstRetained {
                for (old, new) in zip(previous, view.rows.dropFirst(firstRetained)) {
                    guard old == new else { break }
                    retainedCount += 1
                }
            }
            let canPatch = retainedCount > 0 && lastScheme == view.scheme && lastUnclassifiedTitle == view.unclassifiedTitle
            // Anchor to the visible character rather than a raw pixel offset.
            // This keeps a wrapped/multiline row still while new rows prepend.
            let anchor = canPatch && !followNow ? visibleAnchor(text, oldOrigin: oldOrigin) : nil
            var added = 0
            storage.beginEditing()
            if canPatch, let firstRetained {
                let kept = previous.prefix(retainedCount).reduce(0) {
                    $0 + ($1.displayedText(unclassified: view.unclassifiedTitle) as NSString).length
                }
                let suffix = attributed(view.rows.suffix(from: firstRetained + retainedCount), colors: colors, unclassified: view.unclassifiedTitle)
                let prefix = attributed(view.rows.prefix(firstRetained), colors: colors, unclassified: view.unclassifiedTitle)
                storage.replaceCharacters(in: NSRange(location: kept, length: storage.length - kept), with: suffix)
                storage.insert(prefix, at: 0)
                added = prefix.length
            } else if view.rows.isEmpty {
                storage.setAttributedString(NSAttributedString(string: view.emptyText, attributes: [.foregroundColor: NSColor(colors.muted)]))
            } else {
                storage.setAttributedString(attributed(view.rows[...], colors: colors, unclassified: view.unclassifiedTitle))
            }
            storage.endEditing()
            rendered = view.rows
            lastScheme = view.scheme
            lastEmptyText = view.emptyText
            lastUnclassifiedTitle = view.unclassifiedTitle
            if followNow {
                move(scroll, to: .zero)
            } else if let anchor, let y = lineY(text, character: anchor.character + added) {
                move(scroll, to: NSPoint(x: oldOrigin.x, y: y + anchor.offset))
            } else {
                move(scroll, to: oldOrigin)
            }
        }

        private func attributed(_ rows: ArraySlice<SessionLogLine>, colors: TacticalColors, unclassified: String) -> NSAttributedString {
            let result = NSMutableAttributedString(string: "")
            let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
            for row in rows {
                let severity: Color
                switch row.level {
                case "ERROR": severity = colors.error
                case "WARNING": severity = colors.warning
                case "SUCCESS": severity = colors.success
                default: severity = colors.muted
                }
                let header = row.displayHeader(unclassified: unclassified)
                result.append(NSAttributedString(string: header.time, attributes: [
                    .font: font, .foregroundColor: NSColor(colors.muted)
                ]))
                result.append(NSAttributedString(string: header.source, attributes: [
                    .font: font, .foregroundColor: NSColor(colors.accent)
                ]))
                result.append(NSAttributedString(string: header.severity + "\n", attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor(severity)
                ]))
                result.append(NSAttributedString(string: row.message + "\n", attributes: [
                    .font: font, .foregroundColor: NSColor(colors.text)
                ]))
                result.append(NSAttributedString(string: "\n", attributes: [
                    .font: font, SessionLogLayoutManager.separator: NSColor(colors.line).withAlphaComponent(0.56)
                ]))
            }
            return result
        }

        private func visibleAnchor(_ text: NSTextView, oldOrigin: NSPoint) -> (character: Int, offset: CGFloat)? {
            guard let layout = text.layoutManager, let container = text.textContainer,
                  layout.numberOfGlyphs > 0 else { return nil }
            let point = NSPoint(x: 0, y: max(0, oldOrigin.y - text.textContainerOrigin.y))
            let glyph = layout.glyphIndex(for: point, in: container)
            guard glyph < layout.numberOfGlyphs else { return nil }
            let character = layout.characterIndexForGlyph(at: glyph)
            guard let y = lineY(text, character: character) else { return nil }
            return (character, oldOrigin.y - y)
        }

        private func lineY(_ text: NSTextView, character: Int) -> CGFloat? {
            guard let layout = text.layoutManager, let container = text.textContainer,
                  character < (text.string as NSString).length else { return nil }
            layout.ensureLayout(for: container)
            let glyph = layout.glyphIndexForCharacter(at: character)
            guard glyph < layout.numberOfGlyphs else { return nil }
            return layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + text.textContainerOrigin.y
        }

        private func move(_ scroll: NSScrollView, to point: NSPoint) {
            let clip = scroll.contentView
            clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: point, size: clip.bounds.size)).origin)
            scroll.reflectScrolledClipView(clip)
            lastObservedY = clip.bounds.minY
        }
    }
}

import SwiftUI
import AppKit
import CoreText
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

private extension SessionLogSeverity {
    var titleKey: String {
        switch self {
        case .debug: return "ui.logs.level.debug"
        case .info: return "ui.logs.level.info"
        case .success: return "ui.logs.level.success"
        case .warning: return "ui.logs.level.warning"
        case .error: return "ui.logs.level.error"
        case .unclassified: return "ui.logs.level.unclassified"
        }
    }
}

private struct SessionLogLine: Equatable {
    let time: String
    let source: String
    let message: String
    let level: SessionLogSeverity

    var header: String { "\(time) [\(source)] [\(level.rawValue)]" }
    var plainText: String { "\(header) \(message)" }

    func displayTime(in zone: TimeZone = .autoupdatingCurrent) -> String {
        LogTimestamp.display(time, timeZone: zone)
    }

    // Keep the readable level in native text selection and accessibility,
    // while drawing the level's outline and trailing alignment without text.
    func displayHeader(titles: [SessionLogSeverity: String]) -> (time: String, source: String, severity: String) {
        (displayTime() + "   ", "[" + source + "]", titles[level] ?? level.rawValue)
    }
    func displayedText(titles: [SessionLogSeverity: String]) -> String {
        let fields = displayHeader(titles: titles)
        return fields.time + fields.source + "\t" + fields.severity + "\n" + message + "\n\n"
    }

    static func filtered(_ rows: [Self], level: SessionLogSeverity?, search: String,
                         titles: [SessionLogSeverity: String]) -> [Self] {
        rows.reversed().filter { row in
            (level == nil || row.level == level)
                && (search.isEmpty || row.plainText.localizedCaseInsensitiveContains(search)
                    || titles[row.level]?.localizedCaseInsensitiveContains(search) == true)
        }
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
    // Only log rows, their redaction scope and the controls below drive this page.
    private let state: AppState
    private let bridgeEntries: JSONValue?
    private let language: String
    private let refreshing: Bool
    @ObservedObject private var credentials: SessionCredentialManager
    @ObservedObject private var tasks: TaskManager
    @State private var search = ""
    @State private var level: SessionLogSeverity?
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
        bridgeEntries = state.results["get_logs"]?["entries"]
        language = state.languageCode
        refreshing = state.refreshing
        _credentials = ObservedObject(wrappedValue: state.credentials)
        _tasks = ObservedObject(wrappedValue: state.tasks)
    }

    private func t(_ key: String) -> String { NativeStrings.text(key, language: language) }

    private var chronologicalLines: [SessionLogLine] {
        let redactor = credentials.redactor
        let swift = state.logs.session.map { row in
            SessionLogLine(time: row.at, source: row.source, message: redactor.text(row.message), level: row.severity)
        }
        func line(_ row: [String: JSONValue], runtime: Bool) -> SessionLogLine {
            let severity = SessionLogSeverity(explicit: row["level"]?.text)
            let message = row["message"]?.text ?? ""
            let status = runtime ? row["status"]?.text ?? "" : ""
            return SessionLogLine(time: redactor.text(row["at"]?.text ?? "—"),
                                  source: redactor.text(runtime ? row["source"]?.text ?? "Core" : "Core"),
                                  message: redactor.text(status.isEmpty ? message : message + " " + status),
                                  level: severity)
        }
        let bridge = (bridgeEntries?.array ?? []).map { line($0.object, runtime: false) }
        let runtime = state.logs.runtime.map { line($0, runtime: true) }
        return SessionLogLine.chronological(swift + bridge + runtime)
    }

    var body: some View {
        let all = chronologicalLines
        let titles = Dictionary(uniqueKeysWithValues: SessionLogSeverity.allCases.map { ($0, t($0.titleKey)) })
        let filtered = SessionLogLine.filtered(all, level: level, search: search, titles: titles)
        VStack(alignment: .leading, spacing: 8) {
            TacticalPageHeader(title: t("ui.306"))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { refreshButton; diagnosticButton; copyButton(filtered); exportButton(all) }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) { refreshButton; diagnosticButton }
                    HStack(spacing: 8) { copyButton(filtered); exportButton(all) }
                }
            }
            if exportFailed { TacticalWarningBanner(text: t("ui.logs.exportFailed"), isError: true) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { filters; searchField; followToggle }
                VStack(alignment: .leading, spacing: 6) { searchField; HStack { filters; followToggle } }
            }
            SessionLogTextView(rows: filtered, followLatest: followLatest, scheme: scheme,
                               target: textTarget, filterKey: (level?.rawValue ?? "ALL") + "\0" + search, emptyText: t("ui.200"),
                               titles: titles, copyTitle: t("ui.081"), selectAllTitle: t("ui.logs.selectAll"),
                               onCopy: { value in copy(value, kind: .logs) })
                .frame(minHeight: 96, maxHeight: .infinity)
                .layoutPriority(1)
                .background { TacticalPanelMaterial(cornerRadius: 5, level: .reading) }
                .accessibilityIdentifier("logs.content")
        }
        .fileExporter(isPresented: $showExporter, document: LogExportDocument(text: exportText), contentType: .plainText,
                      defaultFilename: t("ui.brand.name") + "-" + t("ui.187")) { result in
            if case .failure = result { exportFailed = true }
        }
        .onDisappear { feedbackTask?.cancel(); copied = nil }
    }

    private var followToggle: some View {
        Toggle(t("ui.logs.autoScroll"), isOn: Binding(get: { followLatest }, set: { enabled in
            guard followLatest != enabled else { return }
            followLatest = enabled
            InterfaceSound.shared.playToggle(enabled)
        })).toggleStyle(.checkbox)
    }
    private var refreshButton: some View {
        TacticalButton(title: t("ui.262"), symbol: "arrow.clockwise", loading: refreshing,
                       disabledReason: tasks.busy ? t("ui.016") : nil) { state.refresh() }
            .help(t("ui.263"))
            .accessibilityIdentifier("refresh")
    }
    private var diagnosticButton: some View {
        TacticalButton(title: t(copied == .diagnostic ? "ui.setup.diagnosticCopied" : "ui.setup.copyDiagnostic"),
                       symbol: "list.clipboard") {
            copy(state.firstRunDiagnosticReport(), kind: .diagnostic)
        }
    }
    private func copyButton(_ rows: [SessionLogLine]) -> some View {
        TacticalButton(title: t(copied == .logs ? "ui.logs.copied" : "ui.081"), symbol: "doc.on.doc",
                       disabledReason: rows.isEmpty ? t("ui.197") : nil) {
            copy(textTarget.view?.selectedPlainText ?? rawText(rows), kind: .logs)
        }
    }
    private func exportButton(_ rows: [SessionLogLine]) -> some View {
        TacticalButton(title: t("ui.logs.export"), symbol: "square.and.arrow.up",
                       disabledReason: rows.isEmpty ? t("ui.197") : nil) {
            exportText = t("ui.logs.exportHeader") + "\n" + rawText(rows)
            exportFailed = false
            showExporter = true
        }
    }
    private var filters: some View {
        Picker(t("ui.182"), selection: $level) {
            Text(t("ui.010")).tag(SessionLogSeverity?.none)
            ForEach(SessionLogSeverity.allCases, id: \.self) { severity in
                Text(t(severity.titleKey)).tag(Optional(severity))
            }
        }
        .buttonStyle(.borderless) // The shared gray surface supplies the only border.
        .tacticalMenuPicker()
        .frame(maxWidth: 175)
    }
    private var searchField: some View {
        TextField(t("ui.298"), text: $search).textFieldStyle(.roundedBorder)
            .accessibilityLabel(t("ui.297"))
    }
    private func rawText(_ rows: [SessionLogLine]) -> String {
        credentials.redactor.text(rows.map(\.plainText).joined(separator: "\n"))
    }
    private func copy(_ text: String, kind: CopyKind) {
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(credentials.redactor.text(text), forType: .string) else { return }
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
    static let badge = NSAttributedString.Key("hd2.log.badge")
    static let badgeWidth = NSAttributedString.Key("hd2.log.badgeWidth")
    static let badgeInkCenter = NSAttributedString.Key("hd2.log.badgeInkCenter")
    static let badgeSeverity = NSAttributedString.Key("hd2.log.badgeSeverity")
    static let badgeTitleWidth = NSAttributedString.Key("hd2.log.badgeTitleWidth")
    static let iconSize: CGFloat = 13
    static let iconGap: CGFloat = 5
    static let titleShift = (iconSize + iconGap) / 2
    static let badgeHeight: CGFloat = 26
    static let trailingInset: CGFloat = 15
    static let bodyGap: CGFloat = 14

    static func labelInkCenter(_ label: String, font: NSFont) -> CGFloat {
        let title = NSAttributedString(string: label, attributes: [.font: font])
        let ink = CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(title), .useGlyphPathBounds)
        return ink.isEmpty ? font.capHeight / 2 : ink.midY
    }

    // The centered tab keeps the title in the native selectable text. Paint
    // only the outline, at its uniform trailing position and the title's
    // actual ink center (TextKit's row bounds also include line leading).
    func badgeBounds(glyphs: NSRange) -> NSRect? {
        guard glyphs.length > 0, let storage = textStorage,
              let container = textContainer(forGlyphAt: glyphs.location, effectiveRange: nil) else { return nil }
        let character = characterIndexForGlyph(at: glyphs.location)
        let attributes = storage.attributes(at: character, effectiveRange: nil)
        guard let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle,
              let tab = paragraph.tabStops.first,
              let width = attributes[Self.badgeWidth] as? CGFloat,
              let inkCenter = attributes[Self.badgeInkCenter] as? CGFloat else { return nil }
        let line = lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let baseline = line.minY + location(forGlyphAt: glyphs.location).y
        let centerY = baseline - inkCenter
        let centerX = container.lineFragmentPadding + tab.location - Self.titleShift
        return NSRect(x: centerX - width / 2, y: centerY - Self.badgeHeight / 2,
                      width: width, height: Self.badgeHeight)
    }

    private func drawBadge(_ color: NSColor, glyphs: NSRange, origin: NSPoint) {
        guard let bounds = badgeBounds(glyphs: glyphs)?
                .offsetBy(dx: origin.x, dy: origin.y) else { return }
        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
        color.withAlphaComponent(0.08).setFill()
        border.fill()
        color.setStroke()
        border.lineWidth = 0.8
        border.stroke()
    }

    // Decorative artwork only: the localized severity title remains the sole
    // selectable and accessible content. Never insert icon glyphs into storage.
    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, glyphsToShow.length > 0 else { return }
        let visible = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        storage.enumerateAttribute(Self.badge, in: visible) { value, characters, _ in
            guard let color = value as? NSColor else { return }
            var complete = NSRange()
            _ = storage.attribute(Self.badge, at: characters.location, effectiveRange: &complete)
            let glyphs = glyphRange(forCharacterRange: complete, actualCharacterRange: nil)
            guard NSLocationInRange(glyphs.location, glyphsToShow),
                  let bounds = badgeBounds(glyphs: glyphs),
                  let severity = storage.attribute(Self.badgeSeverity, at: complete.location, effectiveRange: nil) as? SessionLogSeverity,
                  let titleWidth = storage.attribute(Self.badgeTitleWidth, at: complete.location, effectiveRange: nil) as? CGFloat
                  else { return }
            let size = Self.iconSize
            let x = bounds.midX - (titleWidth + size + Self.iconGap) / 2
            guard let icon = badgeIcon(for: severity, color: color) else { return }
            icon.draw(in: NSRect(x: origin.x + x, y: origin.y + bounds.midY - size / 2, width: size, height: size),
                      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    private var badgeIcons: [SessionLogSeverity: (color: NSColor, image: NSImage)] = [:]

    private func badgeIcon(for severity: SessionLogSeverity, color: NSColor) -> NSImage? {
        if let cached = badgeIcons[severity], cached.color == color { return cached.image }
        let name: String
        switch severity {
        case .debug: name = "ant"
        case .info: name = "info.circle"
        case .success: name = "checkmark.circle"
        case .warning: name = "exclamationmark.triangle"
        case .error: name = "xmark.octagon"
        case .unclassified: name = "questionmark.circle"
        }
        let config = NSImage.SymbolConfiguration(pointSize: Self.iconSize, weight: .semibold)
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config.applying(.init(paletteColors: [color]))) else { return nil }
        badgeIcons[severity] = (color, image)
        return image
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, glyphsToShow.length > 0 else { return }
        let visible = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        storage.enumerateAttribute(Self.badge, in: visible) { value, characters, _ in
            guard let color = value as? NSColor else { return }
            var completeRange = NSRange()
            _ = storage.attribute(Self.badge, at: characters.location, effectiveRange: &completeRange)
            drawBadge(color, glyphs: glyphRange(forCharacterRange: completeRange, actualCharacterRange: nil), origin: origin)
        }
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

// SwiftUI creates the representable at zero size, then AppKit can tile the
// scroller and resize its document in later layout passes. A clip notification
// alone does not prove that TextKit has received the corresponding line width.
private final class SessionLogScrollView: NSScrollView {
    var didLayoutDocument: (() -> Void)?

    override func layout() {
        super.layout()
        synchronizeDocumentWidth()
    }

    override func tile() {
        super.tile()
        synchronizeDocumentWidth()
    }

    func synchronizeDocumentWidth() {
        let width = contentView.bounds.width
        guard width > 1, let document = documentView as? NativeSessionLogTextView else { return }
        if abs(document.frame.width - width) > 0.5 {
            document.setFrameSize(NSSize(width: width, height: document.frame.height))
        }
        didLayoutDocument?()
    }
}

private struct SessionLogTextView: NSViewRepresentable {
    let rows: [SessionLogLine]
    let followLatest: Bool
    let scheme: ColorScheme
    let target: SessionLogTextTarget
    let filterKey: String
    let emptyText: String
    let titles: [SessionLogSeverity: String]
    let copyTitle: String
    let selectAllTitle: String
    let onCopy: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = SessionLogScrollView()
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
        private var lastView: SessionLogTextView?
        private var rendered: [SessionLogLine] = []
        private var lastScheme: ColorScheme?
        private var lastEmptyText: String?
        private var lastTitles: [SessionLogSeverity: String]?
        private var lastLayoutWidth: CGFloat = 0
        private var followEnabled = false
        private var followArmed = true
        private var lastObservedY: CGFloat?
        private var scrollObserver: NSObjectProtocol?
        private var lastFilterKey: String?
        private var reflowQueued = false
        private var updating = false

        func update(_ view: SessionLogTextView, scroll: NSScrollView, text: NativeSessionLogTextView) {
            if self.scroll !== scroll {
                (self.scroll as? SessionLogScrollView)?.didLayoutDocument = nil
                (scroll as? SessionLogScrollView)?.didLayoutDocument = { [weak self] in self?.queueViewportReflow() }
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
            (scroll as? SessionLogScrollView)?.synchronizeDocumentWidth()
            applyPending()
        }

        deinit {
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        }

        private func scrollBoundsChanged(_ clip: NSClipView) {
            let y = clip.bounds.minY
            defer { lastObservedY = y }
            guard !updating else { return }
            if let previousY = lastObservedY, abs(y - previousY) > 0.75 {
                trackManualScroll(fromTop: y - clip.documentRect.minY)
            }
            queueViewportReflow()
        }

        private func queueViewportReflow() {
            guard !updating, !reflowQueued, let scroll,
                  abs(layoutWidth(scroll.contentView) - lastLayoutWidth) > 0.5 else { return }
            reflowQueued = true
            // Leave the AppKit reflow transaction before changing TextKit
            // attributes or adjusting the scroll position.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.reflowQueued = false
                if self.pending == nil { self.pending = self.lastView }
                self.applyPending()
            }
        }

        // Keep newest-first order. Browsing the interior pauses follow.
        // Only returning to the newest end resumes follow, not the oldest end.
        func trackManualScroll(fromTop: CGFloat) {
            guard followEnabled else { return }
            followArmed = fromTop <= 3
        }

        private func layoutWidth(_ clip: NSClipView) -> CGFloat {
            let viewportWidth = clip.bounds.width - 2 * (text?.textContainerInset.width ?? 10)
            let textKitWidth = text?.textContainer?.containerSize.width ?? 0
            return max(0, min(viewportWidth, textKitWidth))
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !updating, text?.hasSelection != true else { return }
            // Leave AppKit's current key or mouse selection transaction first.
            DispatchQueue.main.async { [weak self] in self?.applyPending() }
        }

        func applyPending() {
            guard !updating, let view = pending, let scroll, let text,
                  !text.selectingWithMouse, let storage = text.textStorage else { return }
            let width = layoutWidth(scroll.contentView)
            guard width > 1 || view.rows.isEmpty else { return }
            let deliberateFilterChange = lastFilterKey.map { $0 != view.filterKey } ?? false
            // Background refreshes must never replace a selected range. A filter
            // typed or chosen by the user intentionally replaces the result set.
            guard !text.hasSelection || deliberateFilterChange else { return }
            pending = nil
            lastView = view
            updating = true
            lastFilterKey = view.filterKey
            if deliberateFilterChange && text.hasSelection { text.setSelectedRange(NSRange(location: 0, length: 0)) }
            defer { updating = false }

            let layoutChanged = abs(width - lastLayoutWidth) > 0.5
            let rowsChanged = rendered != view.rows
            let changed = rowsChanged || lastScheme != view.scheme || lastEmptyText != view.emptyText
                || lastTitles != view.titles || layoutChanged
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
            let canPatch = retainedCount > 0 && lastScheme == view.scheme && lastTitles == view.titles && !layoutChanged
            // Anchor to the visible character rather than a raw pixel offset.
            // This keeps a wrapped/multiline row still while new rows prepend.
            let anchor = (canPatch || !rowsChanged) && !followNow ? visibleAnchor(text, oldOrigin: oldOrigin) : nil
            var added = 0
            storage.beginEditing()
            if canPatch, let firstRetained {
                // TextKit already knows the UTF-16 length of the retained text.
                // For a rolling buffer measure only the shorter side of the trim.
                let suffix = view.rows.dropFirst(firstRetained + retainedCount)
                if retainedCount < previous.count || !suffix.isEmpty {
                    func length(_ lines: ArraySlice<SessionLogLine>) -> Int {
                        lines.reduce(0) { $0 + ($1.displayedText(titles: view.titles) as NSString).length }
                    }
                    let removed = previous.dropFirst(retainedCount)
                    let kept = removed.count < retainedCount
                        ? storage.length - length(removed) : length(previous.prefix(retainedCount))
                    let range = NSRange(location: kept, length: storage.length - kept)
                    storage.replaceCharacters(in: range, with: attributed(suffix, colors: colors,
                        scheme: view.scheme, titles: view.titles, width: width))
                }
                if firstRetained > 0 {
                    let prefix = attributed(view.rows.prefix(firstRetained), colors: colors,
                                            scheme: view.scheme, titles: view.titles, width: width)
                    storage.insert(prefix, at: 0)
                    added = prefix.length
                }
            } else if view.rows.isEmpty {
                storage.setAttributedString(NSAttributedString(string: view.emptyText, attributes: [.foregroundColor: NSColor(colors.muted)]))
            } else {
                storage.setAttributedString(attributed(view.rows[...], colors: colors, scheme: view.scheme, titles: view.titles, width: width))
            }
            storage.endEditing()
            rendered = view.rows
            lastScheme = view.scheme
            lastEmptyText = view.emptyText
            lastTitles = view.titles
            lastLayoutWidth = width
            if followNow {
                move(scroll, to: .zero)
            } else if let anchor, let y = lineY(text, character: anchor.character + added) {
                move(scroll, to: NSPoint(x: oldOrigin.x, y: y + anchor.offset))
            } else {
                move(scroll, to: oldOrigin)
            }
        }

        private func attributed(_ rows: ArraySlice<SessionLogLine>, colors: TacticalColors, scheme: ColorScheme,
                                titles: [SessionLogSeverity: String], width: CGFloat) -> NSAttributedString {
            let result = NSMutableAttributedString(string: "")
            guard !rows.isEmpty else { return result }
            let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
            let badgeFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
            let labelMetrics = Dictionary(uniqueKeysWithValues: SessionLogSeverity.allCases.map { level in
                let title = titles[level] ?? level.rawValue
                return (level, (width: (title as NSString).size(withAttributes: [.font: badgeFont]).width,
                                inkCenter: SessionLogLayoutManager.labelInkCenter(title, font: badgeFont)))
            })
            let widest = labelMetrics.values.map(\.width).max() ?? 0
            let metrics = SessionLogLayoutManager.self
            let badgeWidth = max(102, ceil(widest + metrics.iconSize + metrics.iconGap) + 18)
            let headerStyle = NSMutableParagraphStyle()
            headerStyle.tabStops = [NSTextTab(textAlignment: .center,
                location: max(badgeWidth / 2 + metrics.titleShift,
                              width - metrics.trailingInset - badgeWidth / 2 + metrics.titleShift), options: [:])]
            headerStyle.minimumLineHeight = metrics.badgeHeight + 4
            headerStyle.lineBreakMode = .byCharWrapping
            let bodyStyle = NSMutableParagraphStyle()
            bodyStyle.lineSpacing = 2
            bodyStyle.lineBreakMode = .byWordWrapping
            bodyStyle.tailIndent = -min(metrics.trailingInset + badgeWidth + metrics.bodyGap, width / 2)
            for row in rows {
                let color = Self.badgeColor(row.level, scheme: scheme)
                let header = row.displayHeader(titles: titles)
                result.append(NSAttributedString(string: header.time, attributes: [
                    .font: font, .foregroundColor: NSColor(colors.muted), .paragraphStyle: headerStyle
                ]))
                result.append(NSAttributedString(string: header.source + "\t", attributes: [
                    .font: font, .foregroundColor: NSColor(colors.accent), .paragraphStyle: headerStyle
                ]))
                result.append(NSAttributedString(string: header.severity, attributes: [
                    .font: badgeFont, .foregroundColor: color, .paragraphStyle: headerStyle,
                    SessionLogLayoutManager.badge: color, SessionLogLayoutManager.badgeWidth: badgeWidth,
                    SessionLogLayoutManager.badgeInkCenter: labelMetrics[row.level]?.inkCenter ?? badgeFont.capHeight / 2,
                    SessionLogLayoutManager.badgeSeverity: row.level,
                    SessionLogLayoutManager.badgeTitleWidth: labelMetrics[row.level]?.width ?? 0
                ]))
                result.append(NSAttributedString(string: "\n", attributes: [.font: font, .paragraphStyle: headerStyle]))
                result.append(NSAttributedString(string: row.message + "\n", attributes: [
                    .font: font, .foregroundColor: NSColor(colors.text), .paragraphStyle: bodyStyle
                ]))
                result.append(NSAttributedString(string: "\n", attributes: [
                    .font: font, SessionLogLayoutManager.separator: NSColor(colors.line).withAlphaComponent(0.56)
                ]))
            }
            return result
        }

        private static func badgeColor(_ level: SessionLogSeverity, scheme: ColorScheme) -> NSColor {
            let rgb: UInt32
            switch (level, scheme == .dark) {
            case (.debug, true), (.unclassified, true): rgb = 0x9299A3
            case (.info, true): rgb = 0x5299DB
            case (.success, true): rgb = 0x35B87F
            case (.warning, true): rgb = 0xE5B93D
            case (.error, true): rgb = 0xE15B5B
            case (.debug, false), (.unclassified, false): rgb = 0x56606D
            case (.info, false): rgb = 0x155F9B
            case (.success, false): rgb = 0x127548
            case (.warning, false): rgb = 0x805E00
            case (.error, false): rgb = 0xAD3535
            }
            return NSColor(srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                           blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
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

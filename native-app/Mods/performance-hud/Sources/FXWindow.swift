import AppKit
import ApplicationServices

struct FXPanelValue: Codable, Equatable {
    let game: Int?
    let screen: Int?
    let state: Generation
    init?(_ text: String) {
        if let r = text.wholeMatch(
            of:
                /(?:帧生成已开启：游戏绘制 |Frame generation is on: the game draws )(\d+) FPS(?:，屏幕显示 |, the screen shows )(\d+)[。.]/
        ),
            let a = Int(r.1), let b = Int(r.2), (1...2000).contains(a), (0...2000).contains(b)
        {
            game = a
            screen = b
            state = .on
        } else if text.hasPrefix("帧生成未工作：") || text.hasPrefix("Frame generation is off") || text == "VR 中帧生成已关闭。" {
            game = text.firstMatch(of: /(?:游戏绘制 |the game draws )(\d+) FPS/).flatMap { Int($0.1) }
            screen = nil
            state =
                ["无法启动", "不受支持", "不支持", "not supported", "could not start"].contains(where: text.contains)
                ? .failure : .idle
        } else {
            return nil
        }
    }
}

@MainActor final class FXWindow {
    let app: NSRunningApplication
    let pid: pid_t
    private var id: CGWindowID
    private let automaticID: Bool
    let log: FXLog
    private let ax: AXUIElement
    private var settings: AXUIElement?
    private var toggle: AXUIElement?
    private(set) var globalFG: Bool?
    private(set) var full = false
    private var valueNode: AXUIElement?
    private var displayGroup: AXUIElement?
    private var wasReadable = false
    func resetLookup() {
        stopObservation()
        valueNode = nil
        waitUntil = 0
        globalFG = nil
        // Keep the verified settings window across Spaces. Never activate it.
    }
    private var waitUntil: TimeInterval = 0
    convenience init?(_ session: Session) {
        guard let candidate = session.worker() else { return nil }
        self.init(observing: candidate, window: session.windowID, log: session.log, binding: session.binding)
    }
    init(observing candidate: NSRunningApplication, window: CGWindowID, log url: URL, binding: LogBinding) {
        app = candidate
        pid = candidate.processIdentifier
        id = window
        automaticID = id == 0
        ax = AXUIElementCreateApplication(candidate.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.12)
        log = FXLog(url.path, binding: binding)
    }

    // Observe a single FX settings label while visible in a fullscreen Space.
    // A notification is a hint for an earlier read. Only a changed value or an
    // actual new FX event may advance the expiry time in Freshness.
    private static weak var listening: FXWindow?
    private var observer: AXObserver?
    private var observedNode: AXUIElement?
    private(set) var needsPanelRead = false

    func stopObservation() {
        if let observer, let observedNode {
            AXObserverRemoveNotification(observer, observedNode, kAXValueChangedNotification as CFString)
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        Self.listening = nil
        observer = nil
        observedNode = nil
        needsPanelRead = false
    }

    private func observeLabel() {
        guard full, let node = valueNode else {
            stopObservation()
            return
        }
        if let observedNode, CFEqual(observedNode, node) { return }
        stopObservation()
        observedNode = node  // Do not repeatedly register an unsupported notification.
        var candidate: AXObserver?
        let status = AXObserverCreate(
            pid,
            { _, element, _, _ in
                MainActor.assumeIsolated {
                    guard let owner = FXWindow.listening, let expected = owner.observedNode,
                        CFEqual(element, expected)
                    else { return }
                    owner.needsPanelRead = true
                }
            }, &candidate)
        guard status == .success, let candidate,
            AXObserverAddNotification(candidate, node, kAXValueChangedNotification as CFString, nil) == .success
        else { return }
        observer = candidate
        Self.listening = self
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(candidate), .commonModes)
    }

    private func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil
    }
    private func parse(_ e: AXUIElement) -> FXPanelValue? {
        (get(e, "AXValue") as? String).flatMap(FXPanelValue.init)
    }
    private func findText(_ e: AXUIElement, _ depth: Int, _ remaining: inout Int) -> FXPanelValue? {
        guard depth < 14, remaining > 0 else { return nil }
        remaining -= 1
        let role = get(e, "AXRole") as? String
        if role == "AXStaticText" {
            if let value = parse(e) {
                valueNode = e
                return value
            }
        } else if let children = get(e, "AXChildren") as? [AXUIElement] {
            if toggle == nil, children.count >= 3, children.count <= 40 {
                for (i, child) in children.enumerated() where i + 2 < children.count {
                    guard let title = get(child, "AXValue") as? String,
                        ["帧生成", "Frame generation"].contains(title),
                        get(children[i + 2], "AXRole") as? String == "AXCheckBox"
                    else { continue }
                    toggle = children[i + 2]
                    displayGroup = e
                }
            }
            for child in children where remaining > 0 {
                if let value = findText(child, depth + 1, &remaining) { return value }
            }
        }
        return nil
    }
    private func locate(in window: AXUIElement) -> FXPanelValue? {
        guard let title = get(window, "AXTitle") as? String, ["设置", "Settings"].contains(title) else { return nil }
        settings = window
        var budget = 148
        return findText(window, 0, &budget)
    }
    func panel() -> FXPanelValue? {
        needsPanelRead = false
        defer { observeLabel() }
        guard AXIsProcessTrusted(), !app.isTerminated else {
            globalFG = nil
            valueNode = nil
            toggle = nil
            displayGroup = nil
            settings = nil
            return nil
        }
        defer {
            if let toggle, let value = get(toggle, "AXValue") as? NSNumber {
                globalFG = value.boolValue
            } else {
                toggle = nil
                globalFG = nil
            }
        }
        if let cached = valueNode, let v = parse(cached) {
            wasReadable = true
            return v
        }
        valueNode = nil
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= waitUntil else { return nil }
        waitUntil = now + (wasReadable ? 0.35 : 2)
        wasReadable = false
        // SwiftUI may replace just the label after a transition. Rebind locally first.
        if let group = displayGroup {
            var budget = 38
            if let v = findText(group, 0, &budget) {
                wasReadable = true
                return v
            }
        }
        if let saved = settings, let v = locate(in: saved) {
            wasReadable = true
            return v
        }
        guard let list = get(ax, "AXWindows") as? [AXUIElement] else { return nil }
        for candidate in list.prefix(8) {
            if let settings, CFEqual(candidate, settings) { continue }
            if let v = locate(in: candidate) {
                wasReadable = true
                return v
            }
        }
        return nil
    }
    private func focusBounds(_ focus: AXUIElement) -> CGRect? {
        guard let position = get(focus, kAXPositionAttribute), let size = get(focus, kAXSizeAttribute),
            CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
            AXValueGetValue(size as! AXValue, .cgSize, &extent)
        else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    func visibleFrame() -> CGRect? {
        guard !app.isTerminated, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            return nil
        }
        var bounds: CGRect?
        full = false
        if AXIsProcessTrusted() {
            guard let focus = get(ax, "AXFocusedWindow"), CFGetTypeID(focus) == AXUIElementGetTypeID(),
                let title = get(focus as! AXUIElement, "AXTitle") as? String,
                title.hasPrefix("FX Steam Launcher"),
                let focused = focusBounds(focus as! AXUIElement)
            else { return nil }
            bounds = focused
            full = (get(focus as! AXUIElement, "AXFullScreen") as? Bool) ?? false
        }
        // Bind once, then inspect only this window. Re-identify after a Space
        // transition only if the launcher explicitly requested automatic selection.
        let options: CGWindowListOption =
            id == 0
            ? [.optionOnScreenOnly, .excludeDesktopElements]
            : [.optionIncludingWindow, .excludeDesktopElements]
        guard let rows = CGWindowListCopyWindowInfo(options, id) as? [[String: Any]] else { return nil }
        let matches = rows.compactMap { w -> (CGWindowID, CGRect)? in
            guard w[kCGWindowOwnerPID as String] as? pid_t == pid,
                let number = w[kCGWindowNumber as String] as? CGWindowID, number > 0,
                id == 0 || id == number, w[kCGWindowLayer as String] as? Int == 0,
                w[kCGWindowIsOnscreen as String] as? Bool == true,
                let raw = w[kCGWindowBounds as String] as? [String: Any],
                let rect = CGRect(dictionaryRepresentation: raw as CFDictionary),
                rect.width >= 560, rect.height >= 330
            else { return nil }
            if let bounds {
                guard bounds.insetBy(dx: -2, dy: -2).contains(rect),
                    rect.insetBy(dx: -2, dy: -2).contains(bounds)
                else { return nil }
            } else {
                guard (w[kCGWindowName as String] as? String)?.hasPrefix("FX Steam Launcher") == true else {
                    return nil
                }
            }
            return (number, rect)
        }
        guard matches.count == 1, let match = matches.first else {
            if automaticID { id = 0 }
            return nil
        }
        id = match.0
        return Layout.content(match.1, full: full)
    }
}

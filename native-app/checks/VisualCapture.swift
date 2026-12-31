// Real-window reader for capture_visual.py. Limit interaction to navigation,
// dismissing first-run help, window size and log search of the isolated child.
import AppKit
import ApplicationServices

func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data((reason + "\n").utf8))
    exit(2)
}
let args = CommandLine.arguments
if args.dropFirst() == ["--access"] {
    guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else { fail("Screen or AX access is unavailable") }
    exit(0)
}
guard args.count == 5, let pid = Int32(args[1]), let app = NSRunningApplication(processIdentifier: pid),
      app.executableURL?.path == args[2], !app.isTerminated,
      app.bundleIdentifier == "com.lsjop.helldivers2fx.native.phase1",
      AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else { fail("Unknown application instance") }
let operation = args[3], page = args[4]
func value(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(item, key as CFString, &result) == .success else { return nil }
    return result
}
func frame(_ item: AXUIElement) -> CGRect {
    var point = CGPoint.zero, size = CGSize.zero
    if let ref = value(item, "AXPosition"), CFGetTypeID(ref) == AXValueGetTypeID() {
        AXValueGetValue(ref as! AXValue, .cgPoint, &point)
    }
    if let ref = value(item, "AXSize"), CFGetTypeID(ref) == AXValueGetTypeID() {
        AXValueGetValue(ref as! AXValue, .cgSize, &size)
    }
    return CGRect(origin: point, size: size)
}
let root = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(root, 3)
guard let windows = value(root, "AXWindows") as? [AXUIElement], windows.count == 1 else { fail("Need a single window") }
let window = windows[0]
if operation == "resize" {
    var size = CGSize(width: 1180, height: 850)
    guard AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!) == .success
    else { fail("Resize failed") }
    exit(0)
}
let bounds = frame(window)
guard bounds.size == CGSize(width: 1180, height: 850) else { fail("Unexpected window geometry \(bounds.size)") }
let nav = ["dashboard", "performance", "mods", "logs", "settings"].map { "nav." + $0 }
let ids = Set(nav + ["settings.theme.superEarth", "settings.theme.annihilation", "settings.interfaceSounds",
                     "settings.visualEffects", "settings.interfaceAudio", "settings.soundPreview",
                     "sidebar.version", "page.title", "settings.language", "settings.appearance",
                     "mods.cover.ping", "mods.cover.session", "mods.sort", "mods.platform",
                     "mods.category", "mods.filter", "mods.import", "guide.skip", "news.close",
                     "mods.toolbar", "mods.tab", "mods.sites", "mods.scan", "mods.more", "mods.environment",
                     "mods.dropArea"])
var elements: [String: AXUIElement] = [:], fields: [AXUIElement] = [], visited = 0
func walk(_ item: AXUIElement, depth: Int) {
    guard depth < 34, visited < 1800 else { return }
    visited += 1
    let role = value(item, "AXRole") as? String
    if role == "AXTextField" && operation == "logs" { fields.append(item) }
    guard !["AXTextArea", "AXTextField", "AXSecureTextField", "AXWebArea", "AXMenuBar"].contains(role) else { return }
    if let id = value(item, "AXIdentifier") as? String, ids.contains(id) { elements[id] = item }
    for child in value(item, "AXChildren") as? [AXUIElement] ?? [] { walk(child, depth: depth + 1) }
}
walk(window, depth: 0)
switch operation {
case "ordinary":
    let overlays = ["guide.skip", "news.close"].filter { elements[$0] != nil }
    guard overlays.count <= 1 else { fail("Ambiguous startup overlay") }
    if let id = overlays.first, let button = elements[id] {
        guard value(button, "AXRole") as? String == "AXButton",
              AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
        else { fail("Could not dismiss \(id)") }
        print(id)
    }
case "navigate":
    guard nav.contains("nav." + page), let button = elements["nav." + page],
          value(button, "AXRole") as? String == "AXButton",
          AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else { fail("Missing page \(page)") }
case "mod-tab":
    let names = ["installed": "已安装", "local": "本地导入"]
    guard let name = names[page], let group = elements["mods.tab"],
          value(group, "AXRole") as? String == "AXRadioGroup",
          let buttons = value(group, "AXChildren") as? [AXUIElement], buttons.count == 3 else { fail("Missing MOD tabs") }
    let hits = buttons.filter { button in
        value(button, "AXRole") as? String == "AXRadioButton" &&
            ["AXTitle", "AXDescription", "AXValue"].contains { value(button, $0) as? String == name }
    }
    guard hits.count == 1, AXUIElementPerformAction(hits[0], kAXPressAction as CFString) == .success
    else { fail("Missing MOD tab \(page)") }
case "logs":
    guard let title = elements["page.title"],
          ["AXTitle", "AXDescription", "AXValue"].contains(where: { value(title, $0) as? String == "运行日志" }),
          fields.count == 1,
          AXUIElementSetAttributeValue(fields[0], kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success,
          AXUIElementSetAttributeValue(fields[0], kAXValueAttribute as CFString, "Host FX" as CFString) == .success
    else { fail("Could not filter session-specific log entries") }
    AXUIElementPerformAction(fields[0], kAXConfirmAction as CFString)
    AXUIElementSetAttributeValue(fields[0], kAXFocusedAttribute as CFString, kCFBooleanFalse)
case "inspect":
    guard elements["guide.skip"] == nil, elements["news.close"] == nil
    else { fail("Startup overlay still visible") }
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    let ids = list.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
    guard ids.count == 1, let wid = ids[0][kCGWindowNumber as String] as? Int else { fail("Window not visible") }
    let rects = elements.mapValues { item in
        let rect = frame(item)
        return [rect.minX - bounds.minX, rect.minY - bounds.minY, rect.width, rect.height]
    }
    let data: [String: Any] = ["window": wid, "frames": rects,
        "headings": ["nav.dashboard", "page.title"].map { id in
            guard let item = elements[id] else { return "" }
            return (value(item, "AXTitle") ?? value(item, "AXDescription") ?? value(item, "AXValue")) as? String ?? ""
        }]
    print(String(decoding: try JSONSerialization.data(withJSONObject: data), as: UTF8.self))
default: fail("Unexpected operation")
}

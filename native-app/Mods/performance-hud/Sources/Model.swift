import Foundation

enum Mode: String, Codable, CaseIterable {
    case minimal, standard, detailed
    var next: Self {
        switch self {
        case .minimal: return .standard
        case .standard: return .detailed
        case .detailed: return .minimal
        }
    }
}
enum Zone: String, Codable, CaseIterable { case ship, mission }

struct Options: Codable, Equatable {
    var zone = Zone.ship
    var mode = Mode.minimal
    var visible = true, textOnly = false, cpu = true, gpu = true, memory = true
    var resolution = false, source = false, graphics = false
    var opacity: Double?, x: Double?, y: Double?
    var font = 14.0, scale = 1.0
    var alpha: Double { textOnly ? 0 : opacity ?? (mode == .detailed ? 0.40 : mode == .standard ? 0.30 : 0.25) }
    var valid: Bool {
        (10...22).contains(font) && (0.65...1.65).contains(scale)
            && [opacity, x, y].allSatisfy { (0...1).contains($0 ?? 0) }
    }
    static func read(_ url: URL) throws -> Self {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY)
        if fd < 0 && errno == ENOENT { return Self() }
        guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(),
            info.st_nlink == 1, (1...8192).contains(info.st_size),
            let data = try file.read(upToCount: 8193), data.count == info.st_size
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return try Card.decode(data, allowLegacy: true)
    }
    mutating func change(_ arg: String) throws {
        if let mode = Mode(rawValue: arg) {
            self.mode = mode
            return
        }
        switch arg {
        case "show", "hide": visible = arg == "show"
        case "toggle": visible.toggle()
        case "reset": self = Self()
        default:
            let pair = arg.split(separator: "=", maxSplits: 1).map(String.init)
            guard pair.count == 2 else { throw CocoaError(.validationMissingMandatoryProperty) }
            let key = pair[0]
            let value = pair[1]
            if key == "zone", let zone = Zone(rawValue: value) {
                self.zone = zone
            } else if let kp = [
                "cpu": \Self.cpu, "gpu": \.gpu, "memory": \.memory, "resolution": \.resolution,
                "graphics": \.graphics, "source": \.source, "textOnly": \.textOnly,
            ][key], let b = Bool(value) {
                self[keyPath: kp] = b
            } else if let kp = ["x": \Self.x, "y": \.y, "opacity": \.opacity][key],
                value == "auto" || Double(value) != nil
            {
                self[keyPath: kp] = Double(value)
            } else if let n = Double(value), key == "font" || key == "scale" {
                if key == "font" { font = n } else { scale = n }
            } else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        guard valid else { throw CocoaError(.fileReadCorruptFile) }
    }
    func save(_ url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard valid,
            ManagedPath.url(url.deletingLastPathComponent())?.path == url.deletingLastPathComponent().path
        else { throw CocoaError(.fileWriteNoPermission) }
        var info = stat()
        if lstat(url.path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1, info.st_uid == getuid()
            else { throw CocoaError(.fileWriteNoPermission) }
        } else if errno != ENOENT {
            throw CocoaError(.fileWriteNoPermission)
        }
        try encoder.encode(Card(options: self)).write(to: url, options: .atomic)
    }
}

// App-side card bridge. Only typed data enters the store. No paths or commands.
struct Card: Codable, Equatable {
    var schemaVersion = 1
    var modID = "fx.performance.hud"
    var options: Options
    static func decode(_ data: Data, allowLegacy: Bool = false) throws -> Options {
        let bad = CocoaError(.fileReadCorruptFile)
        guard data.count <= 8192, let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw bad
        }
        let keys: Set<String> = [
            "mode", "visible", "textOnly", "cpu", "gpu", "memory", "resolution", "source", "graphics", "opacity",
            "x", "y", "font", "scale", "zone",
        ]
        let raw: [String: Any]
        if allowLegacy && object["schemaVersion"] == nil && object["mode"] != nil {
            var legacy = object
            if legacy["zone"] == nil { legacy["zone"] = "ship" }
            raw = legacy
        } else {
            guard Set(object.keys) == ["schemaVersion", "modID", "options"],
                let body = object["options"] as? [String: Any]
            else { throw bad }
            let card = try JSONDecoder().decode(Self.self, from: data)
            guard card.schemaVersion == 1, card.modID == Self(options: Options()).modID else { throw bad }
            raw = body
        }
        guard Set(raw.keys).isSubset(of: keys) else { throw bad }
        let value = try JSONDecoder().decode(Options.self, from: JSONSerialization.data(withJSONObject: raw))
        guard value.valid else { throw bad }
        return value
    }
}

enum Generation: String, Codable {
    case globalOff = "全局关"
    case on = "开启"
    case idle = "未工作"
    case starting = "初始化"
    case failure = "异常"
    case unknown = "未知"
}
struct Reading: Codable, Equatable {
    var game: Int?, screen: Int?
    var state = Generation.unknown
    var source = "等待新值"
    var configured: Bool?
    var target: String {
        switch state {
        case .globalOff: return "目标 —×"
        case .unknown: return configured == true ? "全局 2×" : "目标 —×"
        default: return "目标 2×"
        }
    }
    var pair: String { "提交 " + (game.map(String.init) ?? "—") + " → " + (screen.map(String.init) ?? "—") + " FPS" }
    var status: String { "MetalFX " + state.rawValue + " · " + target }
}

// Initial and reappearing AX text is only a baseline. A stable display can be stale.
// New events and changes are whole pairs. Never combine two measurement windows.
struct Freshness {
    private var previous: FXPanelValue?
    private var last = Reading()
    private(set) var stamp = -Double.infinity
    private var barrier = -Double.infinity
    private var changeTime = -Double.infinity
    private var global: Bool?
    private(set) var sequence = 0
    mutating func suspend(_ t: Double) {
        self = Self()
        barrier = t
    }
    func age(_ now: Double) -> Double? { stamp.isFinite ? now - stamp : nil }

    // An observation can expire even if a subsequent lookup returned the same text.
    // Read errors do not invalidate the other source. Never join fields across them.
    mutating func read(at time: Double, panel: FXPanelValue?, obs: Observation, setting: Bool? = nil) -> Reading {
        guard time.isFinite, time >= barrier, time >= stamp else { return Reading() }
        let changed = global != setting
        if changed {
            changeTime = time
            global = setting
        }
        if let t = obs.eventTime, t > barrier, t > stamp, t <= time, time - t < 3, let on = obs.fg {
            last = Reading(
                game: obs.game, screen: obs.screen, state: on ? .on : obs.failure ? .failure : .idle,
                source: "FX 事件")
            stamp = t
            sequence += 1
        }
        if let value = panel {
            if let previous, previous != value {
                last = Reading(game: value.game, screen: value.screen, state: value.state, source: "FX 面板")
                stamp = time
                sequence += 1
            }
            previous = value
        } else if time - stamp >= 3 {
            previous = nil
        }
        if time - stamp < 3 { return last }
        if setting == false && panel == nil { return Reading(state: .globalOff, source: "全局设置") }
        if time - changeTime < 3 && setting == true && panel == nil {
            return Reading(state: .starting, source: "全局设置")
        }
        return Reading(source: stamp.isFinite ? "未获新值" : "等待读数", configured: setting)
    }
}

struct Layout {
    var rect: CGRect, design: CGSize, gap: Double
    // Current verified target uses 16:9. FX scales the guest to fit.
    static func content(_ r: CGRect, full: Bool) -> CGRect {
        let title = full ? 0 : min(28, max(0, r.height - r.width * 9 / 16))
        let h = r.height - title
        let width = min(r.width, h * 16 / 9)
        let height = width * 9 / 16
        return CGRect(x: r.midX - width / 2, y: r.minY + title + (h - height) / 2, width: width, height: height)
    }
    static func fit(_ r: CGRect, _ o: Options) -> Layout? {
        guard r.width >= 600, r.height >= 330 else { return nil }
        let detail = o.mode == .detailed
        let second = o.mode == .standard && (o.cpu || o.gpu || o.memory)
        let side = detail ? 146.0 : 188.0
        let mission = o.zone == .mission
        let height = detail ? (o.source || o.resolution || o.graphics ? 158.0 : 139.0) : second ? 46.0 : 25.0
        let unit = min(1.05, max(0.76, r.width / 1816)) * o.scale * o.font / 14
        let reserve = mission ? 0.324 : 0.115
        let wingBudget = (mission ? 0.556 : 0.57) - reserve
        let scale = min(
            max(unit, 0.73), (detail ? 0.34 : wingBudget) * r.width / (side * 2),
            r.height * (detail ? 0.22 : 0.068) / height)
        guard scale >= 0.73 else { return nil }
        let gap = detail ? 0 : ceil(r.width * reserve / scale)
        let w = ceil((2 * side + gap) * scale)
        let h = ceil(height * scale)
        let anchor = detail && mission ? 0.32 : 0.5
        let center = r.minX + (o.x ?? anchor) * r.width
        let top = o.y.map { r.minY + $0 * r.height } ?? (detail ? r.minY + r.height * 0.124 : r.minY + 6)
        // Only two conservative bands. A clear middle slot protects the ship shortcut.
        let preferred = CGRect(x: round(center - w / 2), y: round(top), width: w, height: h)
        let safe = r.insetBy(dx: r.width * 0.215, dy: 2)
        let band = CGRect(x: safe.minX, y: r.minY + 2, width: safe.width, height: r.height * 0.073)
        let compass = mission ? 0.30 : 0.10
        let protect = CGRect(
            x: r.midX - r.width * compass / 2, y: r.minY, width: r.width * compass, height: r.height * 0.11)
        let lower = CGRect(x: safe.minX, y: r.minY + r.height * 0.12, width: safe.width, height: r.height * 0.245)
        func allowed(_ p: CGRect) -> Bool {
            if lower.contains(p) {
                if !mission { return true }
                // Reserve the central aiming/marker corridor and both edge HUDs.
                return p.maxX <= r.minX + 0.42 * r.width || p.minX >= r.minX + 0.58 * r.width
            }
            if !band.contains(p) || detail { return false }
            let wing = side * scale + 1
            return !protect.intersects(CGRect(x: p.minX, y: p.minY, width: wing, height: p.height))
                && !protect.intersects(CGRect(x: p.maxX - wing, y: p.minY, width: wing, height: p.height))
        }
        let fallback = CGRect(
            x: round(r.minX + anchor * r.width - w / 2), y: round(r.minY + (detail ? r.height * 0.124 : 6)),
            width: w, height: h)
        guard let fit = [preferred, fallback].first(where: allowed) else { return nil }
        return Layout(rect: fit, design: CGSize(width: 2 * side + gap, height: height), gap: gap)
    }
}

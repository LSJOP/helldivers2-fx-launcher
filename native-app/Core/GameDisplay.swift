import Foundation

struct GameSize: Codable, Hashable, Sendable, Comparable {
    let width: Int
    let height: Int
    var key: String { "\(width)x\(height)" }
    var label: String { "\(width)×\(height)" }
    var valid: Bool { (640...16384).contains(width) && (360...16384).contains(height) }
    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.width, lhs.height) < (rhs.width, rhs.height)
    }
    init(_ width: Int, _ height: Int) { self.width = width; self.height = height }
    init?(_ key: String) {
        let fields = key.split(separator: "x")
        guard fields.count == 2, let w = Int(fields[0]), let h = Int(fields[1]) else { return nil }
        self.init(w, h)
        guard valid, self.key == key else { return nil }
    }
    // A GameStats session's res can describe the Guest desktop. Read only
    // the single visible game layer from a focused FX presentation sample.
    static func visibleLayer(in sample: Substring) -> Self? {
        guard sample.utf8.count <= 2048,
              sample.hasPrefix("[steamac-vm] display pacing: perf sample; "),
              let marker = sample.range(of: " game-visible=true game-layers=["),
              let end = sample[marker.upperBound...].range(of: "]; ") else { return nil }
        let row = sample[marker.upperBound..<end.lowerBound]
        let parts = row.split(separator: " ")
        guard parts.count == 6, parts[0].hasPrefix("ObjectIdentifier(0x"), parts[0].hasSuffix(")"),
              UInt64(parts[0].dropFirst("ObjectIdentifier(0x".count).dropLast(), radix: 16) != nil,
              parts[2] == "hidden=false", parts[3] == "sync=false" || parts[3] == "sync=true",
              parts[4] == "drawables=2" || parts[4] == "drawables=3",
              parts[5] == "timeout=true" || parts[5] == "timeout=false",
              !row.contains(","), !sample[end.upperBound...].contains("game-layers=") else { return nil }
        return Self(String(parts[1]))
    }

    func fits(_ screen: Self) -> Bool {
        valid && screen.valid && width <= screen.width && height <= screen.height &&
            abs(Double(width) / Double(height) - Double(screen.width) / Double(screen.height)) < 0.015
    }
}

enum RenderScale: String, Codable, Sendable { case native, ultraQuality, unknown }
enum DisplayPlan: String, CaseIterable, Sendable {
    case smooth, balanced, quality
    var size: GameSize {
        switch self {
        case .smooth: return .init(1920, 1080)
        case .balanced: return .init(2560, 1440)
        case .quality: return .init(3840, 2160)
        }
    }
    var change: DisplayChange {
        .init(width: size.width, height: size.height, scale: .native, spatial: false, generation: self != .quality)
    }
}

/// Nil means preserve. Do not materialize an inherited default or rewrite
/// other game settings when editing one row.
struct DisplayChange: Codable, Equatable, Sendable {
    var width: Int?
    var height: Int?
    var scale: RenderScale?
    var spatial: Bool?
    var generation: Bool?
    var restore: Bool?
    var revision: String?
    var size: GameSize? {
        guard let width, let height else { return nil }
        return GameSize(width, height)
    }
    var plan: DisplayPlan? {
        DisplayPlan.allCases.first {
            size == $0.size && scale == .native && spatial == false && generation == $0.change.generation
        }
    }
    func overlay(_ edit: Self) -> Self {
        if edit.restore == true { return edit }
        return .init(width: edit.width ?? width, height: edit.height ?? height, scale: edit.scale ?? scale,
                     spatial: edit.spatial ?? spatial, generation: edit.generation ?? generation,
                     revision: edit.revision ?? revision)
    }
    var guestEdit: Bool { width != nil || scale != nil || spatial != nil || restore == true }
    var valid: Bool {
        if let revision, revision.utf8.count != 64 || revision.range(of: "^[a-f0-9]{64}$", options: .regularExpression) == nil { return false }
        if restore == true { return revision != nil && width == nil && height == nil && scale == nil && spatial == nil }
        return ((width == nil && height == nil) || size?.valid == true) &&
            scale != .unknown && !(spatial == true && generation == true)
    }
    func payload(machine: String, generation enabled: Bool) throws -> String {
        guard valid, machine.utf8.count == 32, machine.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil,
              generation == nil || generation == enabled, !(enabled && spatial == true) else {
            throw CoreError("GRAPHICS_PROFILE_CONFLICT")
        }
        var request = try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder().encode(self))
        request["machine"] = .string(machine)
        request["generation"] = .bool(enabled)
        return try JSONEncoder().encode(request).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "+", with: "-")
    }
}

struct GameDisplayReading: Codable, Equatable, Sendable {
    let width, height: Int
    let scale: RenderScale
    let spatial: Bool?
    let revision: String
    let modes: [String]
    let canRestore: Bool
    var selection: DisplayChange { .init(width: width, height: height, scale: scale, spatial: spatial) }

    static func checked(_ value: JSONValue?, against edit: DisplayChange? = nil) throws -> Self {
        guard let value, let result = try? JSONDecoder().decode(Self.self, from: JSONEncoder().encode(value)),
              GameSize(result.width, result.height).valid, result.modes.count <= 512,
              result.modes.allSatisfy({ GameSize($0) != nil }),
              result.revision.utf8.count == 64, result.revision.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil,
              edit?.size == nil || edit?.size == result.selection.size,
              edit?.scale == nil || edit?.scale == result.scale,
              edit?.spatial == nil || edit?.spatial == result.spatial,
              edit?.generation != true || result.spatial == false else { throw CoreError("GRAPHICS_PROFILE_CONFLICT") }
        return result
    }
}

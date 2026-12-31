import Foundation

/// Display taxonomy only. Neither platform, package type, compatibility nor
/// install path can be inferred from a cover or changed by a display category.
enum ModFunction: String, CaseIterable, Sendable {
    case network, time, hud, weapon, armor, character, audio, visual, framework, data, utility, other

    static func resolve(id: String, category: String, explicit: String? = nil) -> Self {
        if let explicit, !explicit.isEmpty { return Self(rawValue: explicit) ?? .other }
        switch id {
        case "ping": return .network
        case "session": return .time
        case "reminder": return .utility
        case "hub": return .data
        default: return Self(rawValue: category) ?? .other
        }
    }

    // Swift's Hasher is intentionally randomized between processes.
    static func variant(_ id: String) -> UInt32 {
        id.utf8.reduce(2_166_136_261) { ($0 ^ UInt32($1)) &* 16_777_619 }
    }
}

extension ModListing {
    var function: ModFunction {
        .resolve(id: id, category: category, explicit: functionalCategory)
    }
}

extension ModOffer {
    var function: ModFunction {
        listing?.function ?? .resolve(id: id, category: entry.category)
    }
    var categoryKey: String {
        if entry.category == "text", listing?.functionalCategory == nil { return "text" }
        return function.rawValue
    }
    var displayVersion: String? {
        guard let value = ModVersion.label(entry.version) else { return nil }
        return value.first?.isNumber == true ? "v" + value : value
    }
}

extension ModVersion {
    /// Display normalization never rewrites package pins, receipts or verification keys.
    static func label(_ input: String?) -> String? {
        guard var text = input?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
              text.count <= 48, text.contains(where: \.isNumber),
              !text.unicodeScalars.contains(where: {
                  $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0)
              }), !text.contains(where: { "<>:/\\".contains($0) }) else { return nil }
        if text.prefix(1).lowercased() == "v", text.dropFirst().first?.isNumber == true { text.removeFirst() }
        return text
    }
}

/// Conservative mappings from the author's description and the official
/// category. Titles alone (often just character names) aren't enough.
enum GameBananaDescription {
    static func function(_ category: String?, text: String) -> ModFunction? {
        switch category?.lowercased() {
        case "network", "network tools": return .network
        case "timers", "time tracking": return .time
        case "hud", "hud mods", "user interface": return .hud
        case "weapon skins", "weapon models": return .weapon
        case "armor", "armors", "helmets", "capes": return .armor
        case "characters", "player models", "character skins": return .character
        case "sound effects", "sounds", "audio": return .audio
        case "visual effects", "graphics", "textures": return .visual
        case "frameworks", "libraries": return .framework
        case "data", "data providers": return .data
        case "tools", "utilities": return .utility
        default: break
        }
        let lower = text.lowercased()
        let patterns: [(ModFunction, [String])] = [
            (.network, ["ping overlay", "network latency"]),
            (.time, ["session timer", "playtime counter"]),
            (.armor, ["armor", "armour", "helmet", "cape"]),
            (.character, ["character skin", "character model", "player model", "outfit"]),
            (.weapon, ["weapon skin", "weapon camo", "weapon texture", "gun skin"]),
            (.audio, ["sound effect", "sound replacement", "voice pack"]),
            (.hud, ["hud", "heads-up display", "crosshair"]),
            (.visual, ["reshade preset", "visual effects", "lighting overhaul"])
        ]
        let words = " " + lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" })
            .joined(separator: " ") + " "
        let matched = patterns.filter { _, terms in terms.contains { words.contains(" " + $0 + " ") } }
        return matched.count == 1 ? matched[0].0 : nil
    }

    static func describe(short: String, firstLine: String, category: ModFunction?) -> ModListing.Summary? {
        let detail = firstLine.split(separator: ".", maxSplits: 1).first.map(String.init) ?? ""
        let lower = detail.lowercased()
        if lower.hasPrefix("replace "), category == .armor || category == .character {
            let split = detail.range(of: " to ", options: .caseInsensitive)
            let subject = detail[..<(split?.lowerBound ?? detail.endIndex)]
            let parts = subject.matches(of: #/\b[A-Z]{1,4}-?[0-9]{1,5}(?:-[0-9]{1,3})?\b/#)
                .prefix(8).map { String($0.output) }
            if !parts.isEmpty {
                let equipment = parts.joined(separator: "、")
                let type = category == .character ? "角色" : "护甲"
                var translated = "替换 \(equipment) 的\(type)外观。"
                if let split {
                    var name = detail[split.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                    if name.lowercased().hasSuffix(" outfit") { name.removeLast(" outfit".count) }
                    if let from = name.range(of: " from ", options: .caseInsensitive) {
                        name = "《" + name[from.upperBound...] + "》中的 " + name[..<from.lowerBound]
                    }
                    name = name.replacingOccurrences(of: "(Female)", with: "（女性版）")
                    if !name.isEmpty, name.count <= 70 {
                        translated = "将 \(equipment) 的\(type)外观替换为 \(name)。"
                    }
                }
                return .init(en: firstLine, zhCN: translated)
            }
        }
        if lower.hasPrefix("cape - "), category == .armor {
            let name = String(detail.dropFirst(7)).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { return .init(en: detail, zhCN: "替换「\(name)」披风的外观。") }
        }
        if short.lowercased() == "custom helmet", category == .armor {
            return .init(en: short, zhCN: "自定义头盔外观。")
        }
        let value = short.isEmpty ? firstLine : short
        return value.isEmpty ? nil : .init(en: value, zhCN: "")
    }
}

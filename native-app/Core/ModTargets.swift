import Foundation

/// Human labels are advisory. Only a measured Stingray type/id pair can
/// establish that two patches actually touch the same resource.
struct ModReplacement: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case armor, helmet, cape, weapon, backpack, vehicle, character, audio, other
    }
    let kind: Kind
    var name: String?
    var zhCN: String?
    var model: String?
    var resourceKeys: [String]?

    static func validKey(_ value: String) -> Bool {
        value.utf8.count == 33 && value.wholeMatch(of: #/[0-9a-f]{16}\/[0-9a-f]{16}/#) != nil
    }

    var valid: Bool {
        let labels = [name, zhCN, model].compactMap { $0 }
        return !labels.isEmpty && labels.allSatisfy { text in
            text.utf8.count <= 160 && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                !text.unicodeScalars.contains { $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0) }
        } && (resourceKeys?.count ?? 0) <= 512 && resourceKeys?.allSatisfy(Self.validKey) != false
    }

    var terms: [String] { [model, name, zhCN].compactMap { $0 } }
    func title(_ language: String) -> String {
        let label = language.hasPrefix("zh") ? (zhCN ?? name) : (name ?? zhCN)
        return [model, model == label ? nil : label].compactMap { $0 }.joined(separator: " · ")
    }

    func sameEquipment(_ other: Self) -> Bool {
        guard kind == other.kind || kind == .other || other.kind == .other else { return false }
        if let model, let rhs = other.model { return model.caseInsensitiveCompare(rhs) == .orderedSame }
        guard kind == other.kind, kind != .other else { return false }
        return (name != nil && name?.lowercased() == other.name?.lowercased()) ||
            (zhCN != nil && zhCN == other.zhCN)
    }

    /// Conservative, anchored author statements. No title search, no
    /// equipment lookup from hashes alone and no parsing of the *new* skin.
    static func stated(in source: String) -> [Self] {
        let text = String(source.prefix(360)).trimmingCharacters(in: .whitespacesAndNewlines)
        let kinds: [String: Kind] = ["armor": .armor, "armour": .armor, "helmet": .helmet, "cape": .cape,
            "weapon": .weapon, "backpack": .backpack, "vehicle": .vehicle, "character": .character, "audio": .audio]
        if let line = text.wholeMatch(of: #/(?i)(armor|armour|helmet|cape|weapon|backpack|vehicle|character|audio)\s*[-:]\s*([\p{L}\d][\p{L}\d '\-]{2,64})/#),
           let kind = kinds[line.1.lowercased()] {
            return [Self(kind: kind, name: String(line.2))]
        }
        guard let prefix = text.prefixMatch(of: #/(?i)replaces?\s+/#) else { return [] }
        var target = String(text[prefix.range.upperBound...])
        if let end = target.firstMatch(of: #/(?i)\s+(?:to|with|into)\s+|[.;\n]/#) {
            target = String(target[..<end.range.lowerBound])
        }
        let segments = target.split(whereSeparator: { " ,/".contains($0) })
        var kind: Kind = .other, models = [String]()
        for part in segments {
            if let type = kinds[part.lowercased()] {
                guard kind == .other || type == kind else { return [] }
                kind = type
            } else if ["or", "and", "&"].contains(part.lowercased()) { continue }
            else if part.wholeMatch(of: #/[A-Z]{1,5}-?[0-9]{1,5}(?:-[0-9A-Z]{1,5})?/#) != nil {
                models.append(String(part))
            } else { return [] }
        }
        return models.prefix(12).map { .init(kind: kind, model: $0) }
    }
}

extension ModListing {
    var replacements: [ModReplacement] {
        if let replacementTargets, !replacementTargets.isEmpty { return replacementTargets }
        return ModReplacement.stated(in: originalDescription ?? "")
    }

    var declaredKeys: Set<String> {
        Set(resourceKeys ?? []).union((replacementTargets ?? []).flatMap { $0.resourceKeys ?? [] })
    }

    var identityValid: Bool {
        (replacementTargets?.count ?? 0) <= 32 && replacementTargets?.allSatisfy(\.valid) != false &&
            (resourceKeys?.count ?? 0) <= 4096 && resourceKeys?.allSatisfy(ModReplacement.validKey) != false &&
            contentSHA256.map(ModDirectory.validSHA) != false &&
            (fileSHA256?.count ?? 0) <= 512 && fileSHA256?.allSatisfy(ModDirectory.validSHA) != false &&
            manifestGUID.map { UUID(uuidString: $0) != nil } != false
    }
}

/// Built once per catalog snapshot. Sharing just one texture or a bank is
/// insufficient to label an unrecognized patch with another author's model.
struct ModTargetIndex: Sendable {
    private let entries: [ModReplacement]

    init(_ offers: [ModOffer] = []) {
        var byKey = [String: ModReplacement]()
        var ambiguous = Set<String>()
        var candidates = [ModReplacement]()
        for offer in offers {
            for item in offer.listing?.replacementTargets ?? [] {
                guard let keys = item.resourceKeys, !keys.isEmpty else { continue }
                for key in keys {
                    if let prior = byKey[key], !prior.sameEquipment(item) { ambiguous.insert(key) }
                    else { byKey[key] = item }
                }
                candidates.append(item)
            }
        }
        entries = candidates.filter { ambiguous.isDisjoint(with: $0.resourceKeys ?? []) }
    }

    func matches(_ keys: Set<String>) -> [ModReplacement] {
        entries.filter { $0.resourceKeys.map { keys.isSuperset(of: $0) } == true }
    }
}

struct ModScope: Sendable {
    struct Relationship: Sendable {
        enum Level { case exact, possible, unknown, inactive }
        let level: Level
        let id, name: String
        let common: Set<String>
        let equipment: [ModReplacement]
        let installed: Bool
    }

    let id, name: String
    let keys: Set<String>
    let measured: Bool
    let targets: [ModReplacement]

    init(id: String, name: String, actual: Set<String>?, listing: ModListing?, index: ModTargetIndex = .init()) {
        self.id = id
        self.name = name
        measured = actual?.isEmpty == false
        keys = actual ?? listing?.declaredKeys ?? []
        var found = listing?.replacements.filter {
            guard let refs = $0.resourceKeys, !refs.isEmpty, let actual else { return true }
            return actual.isSuperset(of: refs)
        } ?? []
        if let actual, !actual.isEmpty {
            for item in index.matches(actual) where !found.contains(where: { $0.sameEquipment(item) }) {
                found.append(item)
            }
        }
        targets = found
    }

    func overlaps(_ other: Self, installed: Bool, enabled: Bool = true) -> Relationship? {
        guard id != other.id else { return nil }
        let shared = keys.intersection(other.keys)
        let equipment = targets.filter { target in other.targets.contains { target.sameEquipment($0) } }
        let level: Relationship.Level
        if !shared.isEmpty && measured && other.measured { level = .exact }
        else if !shared.isEmpty || !equipment.isEmpty { level = .possible }
        else if !measured || !other.measured { level = .unknown }
        else { return nil }
        if !enabled && level == .unknown { return nil }
        return Relationship(level: enabled ? level : .inactive, id: other.id, name: other.name,
                            common: shared, equipment: equipment, installed: installed)
    }
}

import Foundation

/// Shared with the independent recorder and the NAS profile. Suffixes are
/// classification hints. Only reviewed exact FQDNs in the bundle can be probed.
struct GameServiceCatalog: Decodable, Sendable {
    struct Candidate: Decodable, Sendable {
        let group: String
        let pattern: String
    }

    struct Service: Decodable, Sendable, Identifiable {
        let id: String
        let group: String
        let host: String
        let category: String
        let probe: String
        let port: Int?
        let allowProbe: Bool
        let verification: String
        let source: String
        let checked: String
    }

    let schema: Int
    let candidates: [Candidate]
    let items: [Service]

    static let bundled: Self? = {
        guard let url = Bundle.main.url(forResource: "game-network-v1", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return validated(data)
    }()

    static func validated(_ data: Data) -> Self? {
        guard data.count <= 65_536, let profile = try? JSONDecoder().decode(Self.self, from: data),
              profile.schema == 1, !profile.items.isEmpty, profile.items.count <= 32,
              Set(profile.items.map(\.id)).count == profile.items.count,
              Set(profile.items.map(\.host)).count == profile.items.count,
              !profile.candidates.isEmpty,
              profile.candidates.allSatisfy({ entry in
                  let suffix = String(entry.pattern.dropFirst(2))
                  return ["*.", "+."].contains(String(entry.pattern.prefix(2))) &&
                      Self.canonical(suffix) == suffix && suffix != "azure.com"
              }) else { return nil }
        for item in profile.items {
            guard Self.canonical(item.host) == item.host, !item.source.isEmpty else { return nil }
            if item.group == "store" {
                guard item.host == "store.steampowered.com", item.probe == "head",
                      item.port == 443, item.verification == "published" else { return nil }
            } else {
                guard profile.group(for: item.host) == item.group else { return nil }
                switch item.probe {
                case "tls": guard item.port == 443 && ["game", "playfab", "notify"].contains(item.group) else { return nil }
                case "dns": guard item.port == nil && item.group != "legacy" else { return nil }
                case "passive": guard !item.allowProbe && item.port == nil else { return nil }
                default: return nil
                }
            }
        }
        return profile
    }

    static func canonical(_ name: String) -> String? {
        var value = name.lowercased()
        if value.hasSuffix(".") { value.removeLast() }
        let labels = value.split(separator: ".", omittingEmptySubsequences: false)
        guard value.utf8.count <= 253, labels.count > 1, labels.last?.contains(where: \.isLetter) == true,
              labels.allSatisfy({ label in
                  (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-" &&
                  label.utf8.allSatisfy { $0 == 45 || (48...57).contains($0) || (97...122).contains($0) }
              }) else { return nil }
        return value
    }

    func group(for name: String) -> String? {
        guard let domain = Self.canonical(name) else { return nil }
        return candidates.first { item in
            let suffix = String(item.pattern.dropFirst(2))
            return (item.pattern.hasPrefix("+.") && domain == suffix) || domain.hasSuffix("." + suffix)
        }?.group
    }
}

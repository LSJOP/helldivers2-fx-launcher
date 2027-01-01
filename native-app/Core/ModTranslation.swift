import Foundation
#if canImport(Translation)
import Translation
#endif

/// Only author descriptions enter the on-device translator. Paths, account
/// data, local packages and the user's library are never input.
actor ModTranslation {
    static let shared = ModTranslation()
    private let file: URL
    private var records: [String: String]?

    init(file: URL = ModLocalStore.file("translations.json", cache: true)) { self.file = file }

    static func key(_ source: String, language: String) -> String {
        CoreHash.sha256(Data(("v1|" + language + "|" + source).utf8))
    }

    /// Discard a translation that loses an author, model number or proper
    /// name. The original author text remains available in all cases.
    static func preserves(_ result: String, input: String, terms: [String]) -> Bool {
        guard !result.isEmpty, result.utf8.count <= 4096,
              result.unicodeScalars.contains(where: { (0x3400...0x9fff).contains($0.value) }),
              !result.unicodeScalars.contains(where: { $0.properties.isBidiControl }) else { return false }
        let literal = input.matches(of: #/\b(?:[A-Z]{1,6}-?\d+(?:-[A-Z0-9]+)*|[A-Z]{2,}|[A-Z][a-z]+(?: [A-Z][a-z]+)+)\b/#)
            .map { String($0.output) }
        return (terms + literal).allSatisfy { $0.isEmpty || !input.contains($0) || result.contains($0) }
    }

    func text(for item: ModListing, language: String, translate: Bool) async -> String? {
        guard language.hasPrefix("zh"), item.summary.zhCN.isEmpty else { return nil }
        let input = item.originalDescription ?? item.summary.en
        guard !input.isEmpty, input.utf8.count <= 1024 else { return nil }
        let key = Self.key(input, language: language)
        let terms = [item.name, item.author] + item.replacements.flatMap(\.terms)
        if records == nil {
            records = (try? ModLocalStore.read(file, limit: 2 << 20, as: [String: String].self)) ?? [:]
        }
        if let result = records?[key], Self.preserves(result, input: input, terms: terms) { return result }
        guard translate, !Task.isCancelled else { return nil }
        #if canImport(Translation) && compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let from = Locale.Language(identifier: "en")
            let to = Locale.Language(identifier: language == "zh-TW" ? "zh-Hant" : "zh-Hans")
            guard await LanguageAvailability().status(from: from, to: to) == .installed,
                  !Task.isCancelled else { return nil }
            let session = TranslationSession(installedSource: from, target: to)
            guard let result = try? await session.translate(input).targetText,
                  !Task.isCancelled, Self.preserves(result, input: input, terms: terms) else { return nil }
            if let old = records?.keys.first, (records?.count ?? 0) >= 300 { records?[old] = nil }
            records?[key] = result
            if let records { try? ModLocalStore.save(records, to: file) }
            return result
        }
        #endif
        return nil
    }
}

import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case dashboard, performance, mods, logs, settings
    static let navigationPages = allCases
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .performance: return "speedometer"
        case .mods: return "shippingbox"
        case .logs: return "doc.text"
        case .settings: return "gearshape"
        }
    }
    func title(_ zh: Bool) -> String { title(zh ? "zh-CN" : "en") }
    func title(_ language: String) -> String {
        switch self {
        case .dashboard: return NativeStrings.text("ui.092", language: language)
        case .performance: return NativeStrings.text("ui.134", language: language)
        case .mods: return NativeStrings.text("ui.mod.title", language: language)
        case .logs: return NativeStrings.text("ui.187", language: language)
        case .settings: return NativeStrings.text("ui.308", language: language)
        }
    }
}

enum Appearance: String, CaseIterable {
    case system, light, dark
    var scheme: ColorScheme? { self == .system ? nil : self == .dark ? .dark : .light }
    func title(_ zh: Bool) -> String { title(zh ? "zh-CN" : "en") }
    func title(_ language: String) -> String {
        switch self {
        case .system: return NativeStrings.text("ui.328", language: language)
        case .light: return NativeStrings.text("ui.183", language: language)
        case .dark: return NativeStrings.text("ui.091", language: language)
        }
    }
}


struct NativeOperation: Identifiable {
    let method: String
    var id: String { method }
}

@MainActor enum NativeLocalization {
    // Fixture mode must never use the production credential store or persisted FX selection.
    static var artworkPreviewRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("--artwork-fixture-preview")
        #else
        return false
        #endif
    }
    static var artworkPreviewAllowed: Bool {
        #if DEBUG
        return artworkPreviewRequested && (Bundle.main.bundleIdentifier ?? "").hasPrefix("com.lsjop.helldivers2fx.native.ui-review.")
            && Bundle.main.object(forInfoDictionaryKey: "HD2UpdateServiceEnabled") as? String == "NO"
        #else
        return false
        #endif
    }
    static var isolatedUXSmoke: Bool {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        let isolatedInteractiveReview = args.contains("--ui-review-interactive")
            && (Bundle.main.bundleIdentifier ?? "").hasPrefix("com.lsjop.helldivers2fx.native.readme.")
            && Bundle.main.object(forInfoDictionaryKey: "HD2UpdateServiceEnabled") as? String == "NO"
        return isolatedInteractiveReview || artworkPreviewRequested || args.contains("--takeover-smoke") || args.contains("--ux-refinement-smoke") || args.contains("--readme-screenshots")
        #else
        return false
        #endif
    }
    /// The opt-in acceptance process may persist only visual tuning in its
    /// throwaway bundle domain; no production defaults are opened.
    static var isolatedBetaUITuningPersistence: Bool {
        #if DEBUG
        return isolatedUXSmoke
            && ProcessInfo.processInfo.arguments.contains("--beta-ui-interactive")
            && (Bundle.main.bundleIdentifier ?? "").hasPrefix("com.lsjop.helldivers2fx.native.readme.beta-final-")
            && Bundle.main.object(forInfoDictionaryKey: "HD2UpdateServiceEnabled") as? String == "NO"
            && UserDefaults.standard.bool(forKey: "NativeCredentialAutoLoadDisabled")
            && (UserDefaults.standard.string(forKey: "NativeRememberedRuntimeRoot") ?? "").isEmpty
        #else
        return false
        #endif
    }
    /// Render the official MetalFX control in a throwaway no-credential DEBUG capture.
    static var isolatedMetalFXReview: Bool {
        #if DEBUG
        return isolatedUXSmoke
            && ProcessInfo.processInfo.arguments.contains("--metalfx-ui-review")
            && (Bundle.main.bundleIdentifier ?? "").hasPrefix("com.lsjop.helldivers2fx.native.readme.metalfx-")
            && Bundle.main.object(forInfoDictionaryKey: "HD2UpdateServiceEnabled") as? String == "NO"
            && UserDefaults.standard.bool(forKey: "NativeCredentialAutoLoadDisabled")
            && (UserDefaults.standard.string(forKey: "NativeRememberedRuntimeRoot") ?? "").isEmpty
        #else
        return false
        #endif
    }
    static let languages: [(String, String)] = [("zh-CN","简体中文"),("en","English"),("ja","日本語"),("ko","한국어"),("ru","Русский"),("es","Español"),("de","Deutsch"),("fr","Français"),("pt-BR","Português (Brasil)"),("zh-TW","繁體中文")]
    static let systemLanguage = "system"

    static var savedLanguage: String {
        guard let saved = UserDefaults.standard.string(forKey: "NativeLanguage"),
              languages.contains(where: { $0.0 == saved }) else { return systemLanguage }
        return saved
    }

    static func saveLanguage(_ choice: String) {
        guard !isolatedUXSmoke else { return }
        let defaults = UserDefaults.standard
        defaults.set(choice, forKey: "NativeLanguage")
        if choice == systemLanguage {
            // Older builds wrote an app-local AppleLanguages override. Remove
            // it from this app only when following the system is selected.
            defaults.removeObject(forKey: "AppleLanguages")
        }
    }

    static func preferredLanguage(_ choice: String) -> String {
        if languages.contains(where: { $0.0 == choice }) { return choice }
        let system = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String]
        return matchSystemLanguages(system ?? Locale.preferredLanguages)
    }

    static func matchSystemLanguages(_ preferences: [String]) -> String {
        for preferred in preferences {
            let parts = preferred.lowercased().split { $0 == "-" || $0 == "_" }
            guard let base = parts.first else { continue }
            switch base {
            case "zh", "yue":
                if parts.contains("hans") { return "zh-CN" }
                if parts.contains("hant") || parts.dropFirst().contains(where: { ["hk", "mo", "tw"].contains($0) }) || base == "yue" {
                    return "zh-TW"
                }
                return "zh-CN"
            case "pt": return "pt-BR"
            default:
                if let supported = languages.first(where: { $0.0 == base }) { return supported.0 }
            }
        }
        return "en"
    }

    static var initialLanguage: String {
        if isolatedUXSmoke && !ProcessInfo.processInfo.arguments.contains("--readme-screenshots") { return "en" }
        return preferredLanguage(savedLanguage)
    }
}

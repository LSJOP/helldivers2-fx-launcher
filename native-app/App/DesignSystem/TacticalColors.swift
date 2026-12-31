import SwiftUI
import AppKit

enum InterfaceTheme: String, CaseIterable, Identifiable {
    case superEarth
    case annihilation
    var id: String { rawValue }
    var titleKey: String { self == .superEarth ? "ui.theme.superEarth" : "ui.theme.annihilation" }
    var hero: String { self == .superEarth ? "HelldiverHero" : "Beta9RedHero" }
    var sidebarArtwork: String { self == .superEarth ? "SidebarSoldiers" : "Beta9RedSidebar" }
    var footer: String { self == .superEarth ? "SuperEarthCityCinematic" : "Beta9RedFooter" }

    @MainActor var previewImage: NSImage? {
        LocalThemeArtwork.image(self == .superEarth ? "super_earth.png" : "annihilation.png")
    }

    @MainActor var artworkAvailable: Bool {
        self == .superEarth || [hero, sidebarArtwork, footer].allSatisfy { NSImage(named: NSImage.Name($0)) != nil }
    }
}

/// The isolated acceptance App uses the same reviewed art as distribution.
/// Keep the optional unpublished overlay exclusive to Debug review copies.
@MainActor
enum LocalThemeArtwork {
    private static let images: [String: NSImage] = {
        let channel = Bundle.main.object(forInfoDictionaryKey: "HD2UpdateChannel") as? String
        let stable = Bundle.main.bundleIdentifier == LauncherDistribution.stableID && channel == "stable"
        let product = stable || (LauncherDistribution.isBeta && channel == "beta")
        guard let resources = Bundle.main.resourceURL else { return [:] }
        #if DEBUG
        let review = Bundle.main.bundleIdentifier?.hasPrefix("com.lsjop.helldivers2fx.native.readme.") == true &&
            Bundle.main.object(forInfoDictionaryKey: "HD2UpdateServiceEnabled") as? String == "NO"
        guard product || review else { return [:] }
        // An explicitly staged private pack is confined to isolated review copies.
        let privateArt = resources.appendingPathComponent("HD2LocalThemeArtworkV2", isDirectory: true)
        if review, FileManager.default.fileExists(atPath: privateArt.path),
           let images = decode(privateArt, privateMarks: true) { return images }
        #else
        guard product else { return [:] }
        #endif
        return decode(resources.appendingPathComponent("BetaThemeArtworkV1", isDirectory: true),
                      privateMarks: false) ?? [:]
    }()

    private static func decode(_ directory: URL, privateMarks: Bool) -> [String: NSImage]? {
        let names = ["hero_battle.png", "sidebar_battle.png", "footer_battle.png", "hud_grid.svg",
                     "super_earth.png", "annihilation.png"]
        var decoded: [String: NSImage] = [:]
        // Preserve the all-or-nothing fallback without pinning every theme's
        // image representations when only the sidebar badge is visible.
        for name in names {
            let file = directory.appendingPathComponent(name)
            guard autoreleasepool(invoking: { NSImage(contentsOf: file)?.isValid == true }) else { return nil }
            decoded[name] = NSImage(byReferencing: file)
        }
        #if DEBUG
        if privateMarks {
            for name in ["super_earth_emblem.png", "fx_badge.png"] {
                guard let image = NSImage(contentsOf: directory.appendingPathComponent(name)), image.isValid else { return nil }
                decoded[name] = image
            }
            return decoded
        }
        #endif
        // These catalog source files are byte-identical to the options in the
        // reviewed overlay, verified during the Beta build. Keep one copy.
        guard let emblem = NSImage(named: NSImage.Name("SidebarSuperEarthEmblem")), emblem.isValid,
              let badge = NSImage(named: NSImage.Name("SidebarFXBadge")), badge.isValid
        else { return nil }
        decoded["super_earth_emblem.png"] = emblem
        decoded["fx_badge.png"] = badge
        return decoded
    }

    static func image(_ filename: String) -> NSImage? { images[filename] }

    static var active: Bool { image("hero_battle.png") != nil }
}

private struct InterfaceThemeKey: EnvironmentKey {
    static let defaultValue = InterfaceTheme.superEarth
}

extension EnvironmentValues {
    var interfaceTheme: InterfaceTheme {
        get { self[InterfaceThemeKey.self] }
        set { self[InterfaceThemeKey.self] = newValue }
    }
}


// Terminal UI 2.1 colors plus explicit GUI/light-mode additions. See design spec.
struct TacticalColors {
    let scheme: ColorScheme
    var theme: InterfaceTheme = .superEarth
    private var red: Bool { theme == .annihilation }
    var hud: Color { red ? adaptive(0xE4554A, 0xB13C38) : adaptive(0xD6AD39, 0x916D19) }
    private func adaptive(_ dark: UInt32, _ light: UInt32) -> Color {
        let hex = scheme == .dark ? dark : light
        return Color(red: Double((hex >> 16) & 255) / 255,
                     green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    var background: Color { red ? adaptive(0x151214, 0xEEE6E5) : adaptive(0x111316, 0xE8E9E4) }
    var secondary: Color { red ? adaptive(0x201A1D, 0xE6D8D8) : adaptive(0x181C21, 0xDADDD5) }
    var panel: Color { red ? adaptive(0x242123, 0xFAF3F3) : adaptive(0x22272E, 0xF6F7F2) }
    var dashboardCard: Color { red ? adaptive(0x242123, 0xFAF3F3) : adaptive(0x232323, 0xF6F7F2) }
    var panelHighlight: Color { red ? adaptive(0x3A292A, 0xFFF7F2) : adaptive(0x38342A, 0xFFFCF0) }
    var panelShade: Color { red ? adaptive(0x252125, 0xF0E5E7) : adaptive(0x232830, 0xEBEFE9) }
    var panelOutline: Color { red ? adaptive(0x876060, 0xA57C79) : adaptive(0x858070, 0x8F8270) }
    var panelShadow: Color { .black.opacity(scheme == .dark ? 0.19 : 0.10) }
    var sidebar: Color { red ? adaptive(0x1E1517, 0x1E1517) : adaptive(0x1A1A1A, 0x1A1A1A) }
    var sidebarHighlight: Color { red ? adaptive(0x2A1E21, 0x2A1E21) : adaptive(0x252523, 0x252523) }
    var sidebarShadow: Color { red ? adaptive(0x150F11, 0x150F11) : adaptive(0x131313, 0x131313) }
    var sidebarGoldEnd: Color { red ? adaptive(0xB33932, 0xB33932) : adaptive(0xB88B19, 0xB88B19) }
    var yellow: Color { red ? adaptive(0xBD322A, 0xB12D26) : adaptive(0xFFD500, 0xFFD500) }
    var accent: Color { red ? adaptive(0xFF786D, 0x9C2A25) : adaptive(0xFFD500, 0x695600) }
    var ink: Color { red ? adaptive(0xFFFFFF, 0xFFFFFF) : adaptive(0x101114, 0x101114) }
    var text: Color { adaptive(0xE8EBEF, 0x20252A) }
    var muted: Color { adaptive(0xA0A7B0, 0x596168) }
    var line: Color { red ? adaptive(0x55464A, 0xC9B6B8) : adaptive(0x414750, 0xB9BEB5) }
    var success: Color { adaptive(0x2EC27E, 0x237247) }
    var warning: Color { adaptive(0xFFD500, 0x795C00) }
    var error: Color { adaptive(0xFF5C5C, 0xAF2929) }
    var elevated: Color { red ? adaptive(0x33292D, 0xFFF9F9) : adaptive(0x2B3138, 0xFFFFFF) }
    var hover: Color { red ? adaptive(0x433338, 0xF0E1E1) : adaptive(0x2F353D, 0xEBEEE5) }
    var pressed: Color { red ? adaptive(0x271E21, 0xEADADB) : adaptive(0x262B31, 0xDFE3D6) }
    var selected: Color { red ? adaptive(0x3A2528, 0xF9E7E7) : adaptive(0x292B2A, 0xF8F5E9) }
    var selectedHover: Color { red ? adaptive(0x4A2C31, 0xFAE0E0) : adaptive(0x32342F, 0xFAF2D9) }
    var disabled: Color { red ? adaptive(0x403539, 0xE8DDDD) : adaptive(0x3A3F46, 0xE3E5DE) }
    var unknown: Color { adaptive(0x8B919A, 0x686F76) }
    var primaryHover: Color { red ? adaptive(0xBF3027, 0xB92F26) : adaptive(0xFFE053, 0xF8E28B) }
    var primaryPressed: Color { red ? adaptive(0x9E2822, 0x96302A) : adaptive(0xDDB800, 0xE2C648) }
}

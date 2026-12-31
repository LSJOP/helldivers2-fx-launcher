import Foundation
import Metal
import MetalFX

/// The minimum only gates discovery of supported features. Vendor signature,
/// disk binding, layer pins and renderer evidence are checked separately.
enum FXSupport {
    static let minimum = "1.14.0"

    static func accepts(_ text: String?) -> Bool {
        guard let text, let value = FXSemanticVersion(text), let floor = FXSemanticVersion(minimum) else { return false }
        return value >= floor
    }

    static var spatialSupported: Bool {
        guard let device = MTLCreateSystemDefaultDevice() else { return false }
        return MTLFXSpatialScalerDescriptor.supportsDevice(device)
    }

    static var deviceSupported: Bool {
        if #available(macOS 26.0, *), let device = MTLCreateSystemDefaultDevice() {
            return MTLFXFrameInterpolatorDescriptor.supportsDevice(device)
        }
        return false
    }
}

/// FX reads a JSON Data profile before falling back to its global preference.
/// Keep every other field intact. The live switch belongs to the running FX
/// process, which has no public cross-process settings reload in 1.14.
enum FXGameProfile {
    static let key = "profile.553850"
    static let setting = "frameGeneration"
    enum Failure: Error { case malformed, changed, write }

    private static func profile(_ value: Any?) throws -> [String: Any] {
        guard let value else { return [:] }
        guard let data = value as? Data, data.count <= 64 * 1024,
              let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.malformed }
        if let flag = fields[setting], !(flag is NSNull), CFGetTypeID(flag as CFTypeRef) != CFBooleanGetTypeID() {
            throw Failure.malformed
        }
        return fields
    }

    static func enabled(profile raw: Any?, global: Any?) throws -> Bool {
        if let local = try profile(raw)[setting] as? Bool { return local }
        guard let global else { return false }
        guard CFGetTypeID(global as CFTypeRef) == CFBooleanGetTypeID(), let flag = global as? Bool else {
            throw Failure.malformed
        }
        return flag
    }

    static func editing(_ raw: Any?, enabled: Bool) throws -> Data {
        var fields = try profile(raw)
        fields[setting] = enabled
        return try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
    }

    static func read(domain: String) throws -> Bool {
        let prefs = try snapshot(domain)
        return try enabled(profile: prefs[key], global: prefs[setting])
    }

    private static func snapshot(_ domain: String) throws -> [String: Any] {
        guard CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
            throw Failure.write
        }
        return CFPreferencesCopyMultiple([key, setting] as CFArray, domain as CFString,
                                         kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Any] ?? [:]
    }

    struct State: Codable, Equatable, Sendable {
        let enabled: Bool
        let inherited: Bool
        let revision: String
    }

    private static func state(_ prefs: [String: Any]) throws -> State {
        let fields = try profile(prefs[key])
        var bytes = prefs[key] as? Data ?? Data()
        bytes.append((prefs[setting] as? Bool).map { $0 ? 1 : 0 } ?? 2)
        return State(enabled: try enabled(profile: prefs[key], global: prefs[setting]),
                     inherited: !(fields[setting] is Bool), revision: CoreHash.sha256(bytes))
    }

    static func state(domain: String) throws -> State { try state(snapshot(domain)) }

    static func set(_ requested: Bool, domain: String, expected: String? = nil,
                    inherit: Bool = false, verifyIdle: () throws -> Void) throws {
        try verifyIdle()
        let prefs = try snapshot(domain)
        let current = try state(prefs)
        guard expected == nil || expected == current.revision else { throw Failure.changed }
        let encoded: Data?
        if inherit {
            var fields = try profile(prefs[key])
            fields.removeValue(forKey: setting)
            encoded = fields.isEmpty ? nil : try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
            guard try enabled(profile: encoded, global: prefs[setting]) == requested else { throw Failure.changed }
        } else {
            guard requested != current.enabled else { return }
            encoded = try editing(prefs[key], enabled: requested)
        }
        try verifyIdle()
        guard NSDictionary(dictionary: try snapshot(domain)).isEqual(to: prefs) else { throw Failure.changed }
        func save(_ value: Data?) {
            CFPreferencesSetValue(key as CFString, value as CFData?, domain as CFString,
                                  kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
        save(encoded)
        do {
            guard try snapshot(domain)[key] as? Data == encoded else { throw Failure.changed }
            try verifyIdle()
        } catch {
            if CFPreferencesCopyValue(key as CFString, domain as CFString,
                                      kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data == encoded {
                save(prefs[key] as? Data)
                _ = try snapshot(domain)
            }
            throw error
        }
    }
}

struct FXSemanticVersion: Comparable {
    let core: [Int]
    let prerelease: [String]

    init?(_ text: String) {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = raw.hasPrefix("v") ? String(raw.dropFirst()) : raw
        let withoutBuild = version.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false)
        guard !withoutBuild.isEmpty,
              withoutBuild.count == 1 || Self.validIdentifiers(withoutBuild[1], forbidLeadingZeros: false) else { return nil }
        let parts = withoutBuild[0].split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        let numbers = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(numbers.count),
              numbers.allSatisfy({ Self.isNumeric(String($0)) && ($0.count == 1 || $0.first != "0") }) else { return nil }
        let parsed = numbers.compactMap { Int($0) }
        guard parsed.count == numbers.count,
              parts.count == 1 || Self.validIdentifiers(parts[1], forbidLeadingZeros: true) else { return nil }
        core = parsed + Array(repeating: 0, count: 3 - parsed.count)
        prerelease = parts.count == 2 ? parts[1].split(separator: ".").map(String.init) : []
    }

    private static func isNumeric(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { (48...57).contains($0) }
    }

    private static func validIdentifiers(_ text: Substring, forbidLeadingZeros: Bool) -> Bool {
        text.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { component in
            !component.isEmpty && component.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
            } && (!forbidLeadingZeros || !isNumeric(String(component)) || component.count == 1 || component.first != "0")
        } && !text.isEmpty
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.core != rhs.core { return lhs.core.lexicographicallyPrecedes(rhs.core) }
        if lhs.prerelease.isEmpty != rhs.prerelease.isEmpty { return !lhs.prerelease.isEmpty }
        for (a, b) in zip(lhs.prerelease, rhs.prerelease) where a != b {
            let aNumeric = isNumeric(a), bNumeric = isNumeric(b)
            if aNumeric != bNumeric { return aNumeric }
            if aNumeric && a.count != b.count { return a.count < b.count }
            return a < b
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }
}

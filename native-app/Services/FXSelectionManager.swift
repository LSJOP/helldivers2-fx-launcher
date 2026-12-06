import Foundation

/// Remembered Host metadata is used for display and selection, never as Guest
/// identity, launch authorization, or proof of a configured environment.
struct FXSelectionManager {
    private static let candidatesKey = "NativeRememberedFXCandidatesV1"
    private static let environmentKey = "NativeFXEnvironmentHistoryV1"

    struct EnvironmentHistory: Codable, Equatable {
        let fxPath: String
        let fxVersion: String
        let diskPath: String
        let imageIdentity: String
        let tool: String
        let mode: String
        let checkedAt: Date
    }

    private let defaults: UserDefaults?
    private(set) var environmentHistory: [EnvironmentHistory]
    func lastEnvironment(for path: String, imageIdentity: String? = nil) -> EnvironmentHistory? {
        environmentHistory.first { $0.fxPath == path && (imageIdentity == nil || $0.imageIdentity == imageIdentity) }
    }
    mutating func rememberEnvironment(_ record: EnvironmentHistory) {
        environmentHistory.removeAll {
            $0.fxPath == record.fxPath && $0.imageIdentity == record.imageIdentity
        }
        environmentHistory.insert(record, at: 0)
        saveEnvironmentHistory()
    }
    mutating func forgetEnvironment(for path: String, imageIdentity: String) {
        environmentHistory.removeAll { $0.fxPath == path && $0.imageIdentity == imageIdentity }
        saveEnvironmentHistory()
    }
    private func saveEnvironmentHistory() {
        if let data = try? JSONEncoder().encode(environmentHistory) {
            defaults?.set(data, forKey: Self.environmentKey)
        }
    }
    private(set) var selectedPath: String?
    private(set) var automatic: Bool
    private(set) var candidates: [[String: JSONValue]]
    private(set) var scanned = false

    var selected: [String: JSONValue]? {
        candidates.first { $0["path"]?.text == selectedPath && $0["unavailable"]?.boolean != true }
    }
    var scanPaths: [JSONValue] {
        var paths = selectedPath.map { [$0] } ?? []
        paths.append(contentsOf: candidates.compactMap { $0["path"]?.text }.filter { $0 != selectedPath })
        return paths.map(JSONValue.string)
    }
    func launchParameters(runtimeRoot: String) -> [String: JSONValue] {
        ["runtime_root": .string(runtimeRoot), "fx_path": .string(selectedPath ?? "")]
    }

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        selectedPath = defaults?.string(forKey: "NativeDefaultFXPath")
        automatic = defaults?.bool(forKey: "NativeDefaultFXAutomatic") ?? false
        let stored = defaults?.data(forKey: Self.candidatesKey)
        environmentHistory = defaults?.data(forKey: Self.environmentKey).flatMap {
            try? JSONDecoder().decode([EnvironmentHistory].self, from: $0)
        } ?? []
        candidates = stored.flatMap { try? JSONDecoder().decode([[String: JSONValue]].self, from: $0) } ?? []
    }

    @discardableResult
    mutating func reconcile(_ rows: [[String: JSONValue]], incomplete: Bool) -> Bool {
        let oldPath = selectedPath
        let oldScanned = scanned
        var paths: [String] = []
        var fresh: [String: [String: JSONValue]] = [:]
        for row in rows where row["identity_valid"]?.boolean == true && row["structure"]?.text == "metadata_valid" {
            guard let path = row["path"]?.text, !path.isEmpty, fresh[path] == nil else { continue }
            paths.append(path)
            fresh[path] = row
        }
        let merged = candidates.compactMap { row -> [String: JSONValue]? in
            guard let path = row["path"]?.text else { return nil }
            if let updated = fresh.removeValue(forKey: path) { return updated }
            // Partial scope cannot prove absence. A completed scan preserves
            // missing paths as unavailable rather than losing the selection.
            if incomplete { return row }
            var unavailable = row
            unavailable["unavailable"] = .bool(true)
            return unavailable
        } + paths.compactMap { fresh[$0] }
        let changed = candidates != merged
        if changed {
            candidates = merged
            if let encoded = try? JSONEncoder().encode(merged) {
                defaults?.set(encoded, forKey: Self.candidatesKey)
            }
        }
        scanned = true
        if selectedPath == nil, paths.count == 1 {
            select(paths[0], automatic: true)
        }
        return changed || oldPath != selectedPath || !oldScanned
    }

    mutating func select(_ path: String?, automatic: Bool = false) {
        guard path == nil || candidates.contains(where: {
            $0["path"]?.text == path && $0["unavailable"]?.boolean != true
        }) else { return }
        selectedPath = path; self.automatic = automatic
        if let path { defaults?.set(path, forKey: "NativeDefaultFXPath") }
        else { defaults?.removeObject(forKey: "NativeDefaultFXPath") }
        defaults?.set(automatic, forKey: "NativeDefaultFXAutomatic")
    }
}

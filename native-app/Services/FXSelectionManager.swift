import Foundation

/// Remembered Host metadata is used for display and selection, never as Guest
/// identity, launch authorization, or proof of a configured environment.
struct FXSelectionManager {
    private static let candidatesKey = "NativeRememberedFXCandidatesV1"
    private static let environmentKey = "NativeFXEnvironmentHistoryV1"
    private static let associationsKey = "NativeFXImageAssociationsV1"

    enum EnvironmentStatus: String, Codable, Equatable {
        case configured, notConfigured, incomplete
    }

    struct EnvironmentHistory: Codable, Equatable {
        var fxPath: String
        let fxVersion: String
        var diskPath: String
        let imageIdentity: String
        let tool: String
        let mode: String
        let checkedAt: Date
        var instanceIdentity: String? = nil
        var diskFileIdentity: String? = nil
        var diskStamp: String? = nil
        var profileID: String? = nil
        var profileRevision: Int? = nil
        var guestIdentity: String? = nil
        var mutationGeneration: String? = nil
        var result: EnvironmentStatus? = nil
    }

    private struct ImageAssociation: Codable, Equatable {
        let imageIdentity: String
        let diskPath: String
        let diskStamp: String
        let instanceIdentity: String
    }

    private let defaults: UserDefaults?
    private(set) var environmentHistory: [EnvironmentHistory]
    private var imageAssociations: [String: ImageAssociation]
    // Never persist observations as fresh evidence after the process restarts.
    private var diskMetadata: [String: String] = [:]
    private var observedImages: [String: String] = [:]

    private static let stableHistoryImportKey = "HD2BetaImportedVerifiedImageHistoryV2"
    private let stableHistoryData: Data?
    static let stableEnvironmentHistoryKey = environmentKey

    private var stableHistoryFallback: [EnvironmentHistory] {
        guard let data = stableHistoryData, data.count <= 512 * 1024,
              let decoded = try? JSONDecoder().decode([EnvironmentHistory].self, from: data) else { return [] }
        return Array(decoded.prefix(128))
    }

    private static func stableHistoryID(_ record: EnvironmentHistory) -> String {
        [record.imageIdentity, record.tool, record.mode, record.profileID ?? ""].joined(separator: "|")
    }

    var knownDiskPaths: [String] {
        Array(Set(imageAssociations.values.map(\.diskPath) + stableHistoryFallback.map(\.diskPath))).sorted()
    }

    /// Never import an unproven, older or replaced Guest. A current Beta
    /// selection and its own receipts take precedence; no secrets, host keys,
    /// private update records or pending transactions are read or written.
    @discardableResult
    mutating func inheritVerifiedStableHistory(currentGeneration: (String) -> String?) -> Bool {
        let candidates = stableHistoryFallback
        guard !candidates.isEmpty else { return false }
        var consumed = Set(defaults?.stringArray(forKey: Self.stableHistoryImportKey) ?? [])
        let initial = consumed
        var imported = false
        for record in candidates.reversed() {
            let idKey = Self.stableHistoryID(record)
            guard !consumed.contains(idKey) else { continue }
            guard record.result == .configured, let stamp = record.diskStamp,
                  diskMetadata[record.diskPath] == stamp,
                  let id = record.instanceIdentity, instanceIdentity(for: record.fxPath) == id,
                  let preferred = self.candidates.first(where: { $0["path"]?.text == record.fxPath })?["preferred_disk_path"]?.text,
                  preferred == record.diskPath, let file = record.diskFileIdentity,
                  let token = record.mutationGeneration, currentGeneration(file) == token else { continue }
            consumed.insert(idKey)
            if !environmentHistory.contains(where: { Self.stableHistoryID($0) == idKey }) {
                rememberEnvironment(record)
                imported = true
            }
        }
        // Do not consume an import which could not inspect a temporarily
        // disconnected disk. It remains eligible on a later scan.
        if consumed != initial { defaults?.set(consumed.sorted(), forKey: Self.stableHistoryImportKey) }
        return imported
    }

    func instanceIdentity(for path: String) -> String? {
        candidates.first { $0["path"]?.text == path && $0["unavailable"]?.boolean != true }?["file_identity"]?.text
    }

    @discardableResult
    mutating func observeDiskMetadata(_ observations: [String: JSONValue]) -> Bool {
        var changed = false
        for (path, stamp) in observations {
            if diskMetadata[path] != stamp.text { diskMetadata[path] = stamp.text; changed = true }
        }
        return changed
    }

    @discardableResult
    mutating func observeEnvironmentImage(for path: String, binding: [String: JSONValue]) -> Bool {
        guard let disk = binding["disk"]?.text, let stamp = binding["disk_stamp"]?.text,
              let image = binding["ssh_image_identity"]?.text, !disk.isEmpty, !stamp.isEmpty, !image.isEmpty,
              let instance = instanceIdentity(for: path) else { return false }
        // An actual image binding supersedes the saved association. A failed
        // or missing observation never overwrites history with a guessed path.
        let next = ImageAssociation(imageIdentity: image, diskPath: disk,
                                    diskStamp: stamp, instanceIdentity: instance)
        let changed = imageAssociations[path] != next || diskMetadata[disk] != stamp ||
            observedImages[path] != image
        observedImages[path] = image
        imageAssociations[path] = next
        diskMetadata[disk] = stamp
        if changed { saveAssociations() }
        var movedHistory = false
        for index in environmentHistory.indices where environmentHistory[index].imageIdentity == image &&
            environmentHistory[index].diskStamp == stamp && environmentHistory[index].diskPath != disk {
            environmentHistory[index].diskPath = disk
            movedHistory = true
        }
        if movedHistory { saveEnvironmentHistory() }
        return changed || movedHistory
    }

    func associatedImage(for path: String) -> String? {
        guard let association = imageAssociations[path],
              instanceIdentity(for: path) == association.instanceIdentity,
              diskMetadata[association.diskPath] == association.diskStamp else { return nil }
        // A host preference changing while FX is stopped is evidence that an
        // earlier disk might no longer be the selected disk. A separately
        // observed live association keeps priority over that default.
        if observedImages[path] != association.imageIdentity,
           let disk = candidates.first(where: { $0["path"]?.text == path })?["preferred_disk_path"]?.text,
           disk != association.diskPath { return nil }
        return association.imageIdentity
    }

    func lastEnvironment(for path: String, imageIdentity: String? = nil, tool: String? = nil,
                         mode: String? = nil, profileID: String? = nil) -> EnvironmentHistory? {
        guard let imageIdentity, !imageIdentity.isEmpty else { return nil }
        let matches = environmentHistory.filter {
            $0.imageIdentity == imageIdentity && (tool == nil || $0.tool == tool) &&
            (mode == nil || $0.mode == mode) && (profileID == nil || $0.profileID == profileID)
        }
        // Caller supplies a positively matched image. For a missing/unknown
        // image never fall back to the last row at the same app path.
        return matches.first { $0.fxPath == path } ?? matches.first
    }

    func configuredEnvironment(for path: String, imageIdentity: String? = nil, tool: String? = nil,
                               mode: String? = nil, profileID: String? = nil,
                               currentGeneration: (String) -> String?) -> EnvironmentHistory? {
        guard let record = lastEnvironment(for: path, imageIdentity: imageIdentity ?? associatedImage(for: path),
                                           tool: tool, mode: mode, profileID: profileID),
              record.result == .configured,
              let file = record.diskFileIdentity, let generation = record.mutationGeneration,
              currentGeneration(file) == generation else { return nil }
        return record
    }

    func environmentStatus(for path: String, imageIdentity: String? = nil, tool: String? = nil,
                           mode: String? = nil, profileID: String? = nil,
                           currentGeneration: (String) -> String?) -> EnvironmentStatus {
        guard let record = lastEnvironment(for: path, imageIdentity: imageIdentity ?? associatedImage(for: path),
                                           tool: tool, mode: mode, profileID: profileID) else { return .notConfigured }
        if record.result == .incomplete { return .incomplete }
        guard record.result == .configured, let file = record.diskFileIdentity,
              let generation = record.mutationGeneration, currentGeneration(file) == generation else {
            return .notConfigured
        }
        return .configured
    }

    mutating func rememberEnvironment(_ initial: EnvironmentHistory) {
        var record = initial
        record.instanceIdentity = instanceIdentity(for: record.fxPath)
        if let fx = record.instanceIdentity, let stamp = record.diskStamp {
            imageAssociations[record.fxPath] = ImageAssociation(imageIdentity: record.imageIdentity,
                diskPath: record.diskPath, diskStamp: stamp, instanceIdentity: fx)
            diskMetadata[record.diskPath] = stamp
            saveAssociations()
        }
        environmentHistory.removeAll {
            $0.fxPath == record.fxPath && $0.imageIdentity == record.imageIdentity &&
            $0.tool == record.tool && $0.mode == record.mode && $0.profileID == record.profileID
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

    private func saveAssociations() {
        if let data = try? JSONEncoder().encode(imageAssociations) {
            defaults?.set(data, forKey: Self.associationsKey)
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

    init(defaults: UserDefaults? = .standard, stableHistoryData: Data? = nil) {
        self.defaults = defaults
        self.stableHistoryData = stableHistoryData
        selectedPath = defaults?.string(forKey: "NativeDefaultFXPath")
        automatic = defaults?.bool(forKey: "NativeDefaultFXAutomatic") ?? false
        let stored = defaults?.data(forKey: Self.candidatesKey)
        environmentHistory = defaults?.data(forKey: Self.environmentKey).flatMap {
            try? JSONDecoder().decode([EnvironmentHistory].self, from: $0)
        } ?? []
        imageAssociations = defaults?.data(forKey: Self.associationsKey).flatMap {
            try? JSONDecoder().decode([String: ImageAssociation].self, from: $0)
        } ?? [:]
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
        // Only a complete scan can establish that the previous path is gone.
        // A unique bundle file identity is stable across same-volume renames,
        // but differs for clones or replacement copies even of the same build.
        let observed = Dictionary(grouping: fresh.values, by: { $0["file_identity"]?.text ?? "" })
        let remembered = Dictionary(grouping: candidates, by: { $0["file_identity"]?.text ?? "" })
        var movedSelection: String?
        var movedHistory = false
        var movedAssociations = false
        let merged = candidates.compactMap { row -> [String: JSONValue]? in
            guard let path = row["path"]?.text else { return nil }
            if let updated = fresh.removeValue(forKey: path) { return updated }
            if incomplete { return row }
            if let id = row["file_identity"]?.text, !id.isEmpty, remembered[id]?.count == 1,
               let matches = observed[id], matches.count == 1,
               let moved = matches[0]["path"]?.text, !candidates.contains(where: { $0["path"]?.text == moved }),
               let replacement = fresh.removeValue(forKey: moved) {
                if path == selectedPath { movedSelection = moved }
                if let association = imageAssociations[path], association.instanceIdentity == id {
                    imageAssociations[path] = nil
                    imageAssociations[moved] = association
                    observedImages[moved] = observedImages.removeValue(forKey: path)
                    movedAssociations = true
                }
                for index in environmentHistory.indices where environmentHistory[index].fxPath == path &&
                    environmentHistory[index].instanceIdentity == id {
                    environmentHistory[index].fxPath = moved
                    movedHistory = true
                }
                return replacement
            }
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
        if movedAssociations { saveAssociations() }
        if movedHistory { saveEnvironmentHistory() }
        scanned = true
        if let movedSelection { select(movedSelection, automatic: automatic) }
        else if selectedPath == nil, paths.count == 1 { select(paths[0], automatic: true) }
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

import Foundation

/// Remembered Host metadata is used for display and selection, never as Guest
/// identity, launch authorization, or proof of a configured environment.
struct FXSelectionManager {
    private static let candidatesKey = "NativeRememberedFXCandidatesV1"
    private static let environmentKey = "NativeFXEnvironmentHistoryV1"
    private static let associationsKey = "NativeFXImageAssociationsV1"

    enum EnvironmentStatus: String, Codable, Equatable {
        case configured, notConfigured, incomplete, unverified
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
    private var inspectedDiskPaths: Set<String> = []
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
        // Old versions appended or imported rows in different orders. Use the
        // newest evidence for each exact route, including a later failure.
        var examined = Set<String>()
        for original in candidates.sorted(by: { $0.checkedAt > $1.checkedAt }) {
            let idKey = Self.stableHistoryID(original)
            guard !consumed.contains(idKey), examined.insert(idKey).inserted else { continue }
            guard original.result == .configured, let stamp = original.diskStamp,
                  let id = original.instanceIdentity, let currentFXPath = verifiedStableFXPath(original.fxPath, identity: id),
                  let preferred = preferredDisk(for: currentFXPath), diskMetadata[preferred] == stamp,
                  preferred == original.diskPath || (inspectedDiskPaths.contains(original.diskPath) &&
                                                       diskMetadata[original.diskPath] != stamp),
                  let file = original.diskFileIdentity, let token = original.mutationGeneration,
                  currentGeneration(file) == token else { continue }
            consumed.insert(idKey)
            if !environmentHistory.contains(where: { Self.stableHistoryID($0) == idKey }) {
                var record = original
                record.fxPath = currentFXPath
                record.diskPath = preferred
                let existingImage = imageAssociations[record.fxPath]?.imageIdentity
                rememberEnvironment(record, updateAssociation: existingImage == nil || existingImage == record.imageIdentity)
                imported = true
            }
        }
        // Do not consume an import which could not inspect a temporarily
        // disconnected disk. It remains eligible on a later scan.
        if consumed != initial { defaults?.set(consumed.sorted(), forKey: Self.stableHistoryImportKey) }
        return imported
    }

    private func verifiedStableFXPath(_ oldPath: String, identity: String) -> String? {
        guard !identity.isEmpty else { return nil }
        if instanceIdentity(for: oldPath) == identity { return oldPath }
        // A same-volume rename preserves the verified FX file identity. Only
        // a complete scan may infer a move, and never from an occupied path
        // or an ambiguous identity. The caller separately proves the disk
        // stamp and shared Guest write generation.
        guard scanComplete,
              !candidates.contains(where: { $0["path"]?.text == oldPath && $0["unavailable"]?.boolean != true })
        else { return nil }
        let matches = candidates.filter {
            $0["file_identity"]?.text == identity && $0["unavailable"]?.boolean != true
        }
        guard matches.count == 1 else { return nil }
        return matches[0]["path"]?.text
    }

    func instanceIdentity(for path: String) -> String? {
        candidates.first { $0["path"]?.text == path && $0["unavailable"]?.boolean != true }?["file_identity"]?.text
    }

    func inspectedStamp(for path: String) -> String? { diskMetadata[path] }

    /// For a last-synced MOD label only. Never use a saved association as
    /// proof of the current disk or as input to a Guest request.
    func modDisplayStamp(for path: String, disk: String?) -> String? {
        guard selectedPath == path else { return nil }
        let selected = disk ?? preferredDisk(for: path)
        if let selected, let observed = diskMetadata[selected] { return observed }
        guard let known = imageAssociations[path],
              instanceIdentity(for: path) == known.instanceIdentity,
              selected == nil || known.diskPath == selected else { return nil }
        if let observed = diskMetadata[known.diskPath] { return observed }
        return known.diskStamp
    }

    /// Display only. FX can use its default disk without a diskImage preference.
    /// A saved association alone cannot identify that disk after a restart.
    func stoppedDefaultDiskStamp(for path: String) -> String? {
        guard selectedPath == path, preferredDisk(for: path) == nil,
              observedImages[path] == nil, associatedImage(for: path) != nil else { return nil }
        return imageAssociations[path]?.diskStamp
    }

    private func preferredDisk(for path: String) -> String? {
        candidates.first { $0["path"]?.text == path && $0["unavailable"]?.boolean != true }?["preferred_disk_path"]?.text
    }

    @discardableResult
    mutating func observeDiskMetadata(_ observations: [String: JSONValue]) -> Bool {
        var changed = false
        for (path, stamp) in observations {
            if inspectedDiskPaths.insert(path).inserted { changed = true }
            if diskMetadata[path] != stamp.text { diskMetadata[path] = stamp.text; changed = true }
        }

        // A bounded scan can reconnect an exact, same-volume file move when
        // the selected native FX preference follows it. Both old and new paths
        // must have been observed in this pass. Never migrate by file name,
        // GPT GUID, path similarity or an unseen/unmounted prior location.
        var relocated = false
        for (path, association) in imageAssociations {
            guard instanceIdentity(for: path) == association.instanceIdentity,
                  let destination = preferredDisk(for: path), destination != association.diskPath,
                  let old = observations[association.diskPath], old.text != association.diskStamp,
                  observations[destination]?.text == association.diskStamp else { continue }
            imageAssociations[path] = ImageAssociation(imageIdentity: association.imageIdentity,
                diskPath: destination, diskStamp: association.diskStamp, instanceIdentity: association.instanceIdentity)
            relocated = true
        }
        if relocated {
            saveAssociations()
            var movedRecords = false
            for index in environmentHistory.indices {
                let record = environmentHistory[index]
                guard let association = imageAssociations[record.fxPath], association.diskPath != record.diskPath,
                      association.imageIdentity == record.imageIdentity, association.diskStamp == record.diskStamp,
                      observations[association.diskPath]?.text == association.diskStamp else { continue }
                environmentHistory[index].diskPath = association.diskPath
                movedRecords = true
            }
            if movedRecords { saveEnvironmentHistory() }
        }
        return changed || relocated
    }

    @discardableResult
    mutating func invalidateObservedEnvironmentImage(for path: String) -> Bool {
        observedImages.removeValue(forKey: path) != nil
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
        let liveImage = binding["fx_running"]?.boolean == true ? image : nil
        let changed = imageAssociations[path] != next || diskMetadata[disk] != stamp ||
            observedImages[path] != liveImage
        observedImages[path] = liveImage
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
           let disk = preferredDisk(for: path), disk != association.diskPath { return nil }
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
        return matches.max { left, right in
            if left.checkedAt != right.checkedAt { return left.checkedAt < right.checkedAt }
            return left.fxPath != path && right.fxPath == path
        }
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
        // Shallow Host discovery deliberately does not inspect saved disk paths.
        // Missing or stale evidence is different from a verified, unconfigured image.
        guard let image = imageIdentity ?? associatedImage(for: path), !image.isEmpty else { return .unverified }
        guard let record = lastEnvironment(for: path, imageIdentity: image, tool: tool, mode: mode,
                                           profileID: profileID) else { return .notConfigured }
        guard let file = record.diskFileIdentity, let generation = record.mutationGeneration,
              currentGeneration(file) == generation else { return .unverified }
        if record.result == .incomplete { return .incomplete }
        guard record.result == .configured else { return .notConfigured }
        return .configured
    }

    mutating func rememberEnvironment(_ initial: EnvironmentHistory, updateAssociation: Bool = true) {
        var record = initial
        record.instanceIdentity = instanceIdentity(for: record.fxPath)
        if updateAssociation, let fx = record.instanceIdentity, let stamp = record.diskStamp {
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
    private var scanComplete = false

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
    mutating func reconcile(_ rows: [[String: JSONValue]], incomplete: Bool,
                            covered: (String) -> Bool = { _ in true }) -> Bool {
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
            if let updated = fresh.removeValue(forKey: path) {
                // A positive replacement (or loss of file identity) invalidates
                // a previous live observation even on a partial scan.
                if updated["file_identity"]?.text != row["file_identity"]?.text {
                    observedImages.removeValue(forKey: path)
                }
                return updated
            }
            if incomplete || !covered(path) { return row }
            // A complete scan no longer sees this installation at the observed
            // path. Keep its historical image/receipt, not live process proof.
            observedImages.removeValue(forKey: path)
            if let id = row["file_identity"]?.text, !id.isEmpty, remembered[id]?.count == 1,
               let matches = observed[id], matches.count == 1,
               let moved = matches[0]["path"]?.text, !candidates.contains(where: { $0["path"]?.text == moved }),
               let replacement = fresh.removeValue(forKey: moved) {
                if path == selectedPath { movedSelection = moved }
                if let association = imageAssociations[path], association.instanceIdentity == id {
                    imageAssociations[path] = nil
                    imageAssociations[moved] = association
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
        scanComplete = !incomplete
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

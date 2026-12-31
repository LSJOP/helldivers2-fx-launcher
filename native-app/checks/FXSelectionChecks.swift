import Foundation

@main struct FXSelectionChecks {
    static func main() throws {
        var checks = 0
        func check(_ ok: Bool, _ name: String) throws {
            guard ok else { throw NSError(domain: name, code: 1) }
            checks += 1
        }
        func row(_ path: String, _ version: String = "1.9.8") -> [String: JSONValue] {
            ["path": .string(path), "version": .string(version), "identity_valid": .bool(true), "structure": .string("metadata_valid"), "launch": .string("unverified")]
        }
        let suite = "hd2-fx-selection-fixture-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var manager = FXSelectionManager(defaults: defaults)
        manager.reconcile([], incomplete: false)
        try check(manager.selected == nil, "zero candidates")
        manager.reconcile([row("/fixture/A.app")], incomplete: false)
        try check(manager.selectedPath == "/fixture/A.app" && manager.automatic, "single candidate automatically selected")
        try check(manager.selected?["launch"]?.text == "unverified", "structure never proves launch")
        manager = FXSelectionManager(defaults: defaults)
        try check(manager.selectedPath == "/fixture/A.app" && manager.automatic && manager.selected != nil, "restored before scanning")
        manager.reconcile([row("/fixture/A.app"), row("/fixture/B.app", "99.0")], incomplete: false)
        try check(manager.selectedPath == "/fixture/A.app", "multiple preserves existing default regardless of version")
        manager.select("/fixture/B.app")
        manager.reconcile([row("/fixture/A.app", "999.0"), row("/fixture/B.app")], incomplete: false)
        try check(manager.selectedPath == "/fixture/B.app" && !manager.automatic, "manual choice is never overwritten")
        manager.reconcile([row("/fixture/B.app", "2.0")], incomplete: false)
        try check(manager.selected?["version"]?.text == "2.0" && !manager.automatic, "version update refreshes evidence while retaining manual default")
        manager.reconcile([row("/fixture/A.app")], incomplete: false)
        try check(manager.selectedPath == "/fixture/B.app" && manager.selected == nil, "missing choice remains remembered")
        try check(manager.candidates.first(where: { $0["path"]?.text == "/fixture/B.app" })?["unavailable"]?.boolean == true,
                  "missing row is unavailable, not removed")
        manager = FXSelectionManager(defaults: defaults)
        try check(manager.selectedPath == "/fixture/B.app" && manager.selected == nil, "unavailable choice survives restart")
        manager.reconcile([row("/fixture/B.app", "2.0")], incomplete: false)
        try check(manager.selected != nil && !manager.automatic, "returning installation restores availability without changing choice")
        try check(!manager.reconcile([row("/fixture/B.app", "2.0")], incomplete: false), "identical scan does not change published selection")
        manager.reconcile([row("/fixture/C.app"), row("/fixture/D.app")], incomplete: true)
        try check(manager.selectedPath == "/fixture/B.app" && manager.selected != nil, "partial scope preserves prior availability")
        let external = "/Volumes/fixture/remembered.app"
        var scoped = FXSelectionManager(defaults: nil)
        scoped.reconcile([row(external), row("/Applications/local.app")], incomplete: true)
        scoped.select(external)
        scoped.reconcile([], incomplete: false, covered: { $0.hasPrefix("/Applications/") })
        try check(scoped.selected?["path"]?.text == external, "shallow scan preserves remembered external selection")
        try check(scoped.candidates.first(where: { $0["path"]?.text == "/Applications/local.app" })?["unavailable"]?.boolean == true,
                  "shallow scan still invalidates a missing local app")
        let previous = manager.candidates.compactMap { $0["path"]?.text }
        manager.reconcile([row("/fixture/D.app"), row("/fixture/C.app")], incomplete: true)
        try check(manager.candidates.compactMap { $0["path"]?.text } == previous, "scan order does not reorder remembered rows")
        manager.select("/fixture/D.app")
        try check(manager.selectedPath == "/fixture/D.app" && manager.selected?["version"]?.text == "1.9.8", "same-version instances remain distinct by path")
        manager.reconcile([["path": .string("/fake.app"), "structure": .string("metadata_valid")]], incomplete: false)
        try check(manager.selected == nil && !manager.scanPaths.contains(.string("/fake.app")), "unverified identity cannot become a remembered discovery")
        manager.reconcile([row("/fixture/D.app")], incomplete: false)
        try check(manager.selected != nil, "fresh identity evidence restores availability")
        manager.reconcile([row("/fixture/194.app", "1.9.4"), row("/fixture/198.app", "1.9.8")], incomplete: false)
        manager.select("/fixture/194.app")
        let captured = manager.launchParameters(runtimeRoot: "/fixture/resources")
        try check(captured["fx_path"]?.text == "/fixture/194.app" && captured["runtime_root"]?.text == "/fixture/resources", "1.9.4 uses selected app separately from resources")
        manager.select("/fixture/198.app")
        try check(manager.launchParameters(runtimeRoot: "/fixture/resources")["fx_path"]?.text == "/fixture/198.app", "switch to 1.9.8 never reuses old app path")
        try check(captured["fx_path"]?.text == "/fixture/194.app", "in-flight launch context is an immutable selection snapshot")
        func identified(_ path: String, _ identity: String) -> [String: JSONValue] {
            row(path, "1.10.1").merging(["file_identity": .string(identity)]) { _, new in new }
        }
        let path = "/fixture/198.app", renamed = "/fixture/Other Name.app"
        do {
            let id = suite + ".mod-display"
            let local = UserDefaults(suiteName: id)!
            defer { local.removePersistentDomain(forName: id) }
            var selection = FXSelectionManager(defaults: local)
            var source = identified(path, "fx-file-1")
            let original = "/fixture/mods.img"
            source["preferred_disk_path"] = .string(original)
            selection.reconcile([source], incomplete: false)
            selection.observeEnvironmentImage(for: path, binding: ["disk": .string(original),
                "disk_stamp": .string("A"), "ssh_image_identity": .string("first"), "fx_running": .bool(true)])
            selection = FXSelectionManager(defaults: local)
            try check(selection.modDisplayStamp(for: path, disk: nil) == "A", "offline MODs survive relaunch")
            try check(selection.inspectedStamp(for: original) == nil && selection.associatedImage(for: path) == nil,
                      "a saved MOD scope never authorizes a live target")
            try check(selection.modDisplayStamp(for: path, disk: "/fixture/second.img") == nil, "no image crossover")
            selection.observeDiskMetadata([original: .string("B")])
            try check(selection.modDisplayStamp(for: path, disk: original) == "B", "physical replacement takes priority")
        }
        do {
            var offline = FXSelectionManager(defaults: nil)
            let app = identified(path, "fx-file-1")
            offline.reconcile([app], incomplete: false)
            try check(offline.stoppedDefaultDiskStamp(for: path) == nil, "no implicit disk before binding")
            let disk = "/fixture/default.img"
            var binding: [String: JSONValue] = ["disk": .string(disk), "disk_stamp": .string("stamp-1"),
                "ssh_image_identity": .string("implicit"), "fx_running": .bool(false)]
            offline.observeEnvironmentImage(for: path, binding: binding)
            try check(offline.stoppedDefaultDiskStamp(for: path) == "stamp-1", "show the verified offline choice without a preference")
            try check(offline.launchParameters(runtimeRoot: path)["expected_disk_stamp"] == nil, "display evidence does not bind a launch")
            var preferred = app
            preferred["preferred_disk_path"] = .string("/fixture/user.img")
            offline.reconcile([preferred], incomplete: false)
            try check(offline.stoppedDefaultDiskStamp(for: path) == nil, "an explicit preference wins")
            offline.reconcile([app], incomplete: false)
            offline.observeDiskMetadata([disk: .string("stamp-2")])
            try check(offline.stoppedDefaultDiskStamp(for: path) == nil, "replacing the disk invalidates the preview")
            binding["fx_running"] = .bool(true)
            offline.observeEnvironmentImage(for: path, binding: binding)
            try check(offline.stoppedDefaultDiskStamp(for: path) == nil, "a live observation cannot act as a stopped default")
            offline.invalidateObservedEnvironmentImage(for: path)
            offline.reconcile([identified(path, "fx-file-2")], incomplete: false)
            try check(offline.stoppedDefaultDiskStamp(for: path) == nil, "a replaced app never inherits the old preview")
        }
        manager.reconcile([identified(path, "fx-file-1")], incomplete: false)
        func completed(_ image: String, mode: String = "dx11", tool: String = "fixture-tool",
                       result: FXSelectionManager.EnvironmentStatus = .configured) -> FXSelectionManager.EnvironmentHistory {
            .init(fxPath: path, fxVersion: "1.10.1", diskPath: "/fixture/\(image).img",
                  imageIdentity: image, tool: tool, mode: mode, checkedAt: Date(), instanceIdentity: "fx-file-1",
                  diskFileIdentity: "file-\(image)", diskStamp: "stamp-\(image)", profileID: "fx-1.10",
                  profileRevision: 1, guestIdentity: "guest-\(image)", mutationGeneration: "generation-1", result: result)
        }
        let generation: (String) -> String? = { _ in "generation-1" }
        let first = completed("image-A")
        let second = completed("image-B")
        manager.rememberEnvironment(first)
        manager.rememberEnvironment(second)
        manager.rememberEnvironment(completed("image-A", mode: "dx12", tool: "other-proton", result: .incomplete))
        manager = FXSelectionManager(defaults: defaults)
        try check(manager.lastEnvironment(for: path) == nil, "no path-only fallback for unknown image")
        try check(manager.associatedImage(for: path) == nil, "persisted disk metadata alone is not current")
        try check(manager.environmentStatus(for: path, currentGeneration: generation) == .unverified,
                  "shallow scan never asserts that a saved disk is unconfigured")
        try check(manager.environmentStatus(for: path, imageIdentity: "fresh", currentGeneration: generation) == .notConfigured,
                  "verified disk without a matching record is unconfigured")
        try check(manager.environmentStatus(for: path, imageIdentity: "image-A", mode: "dx11",
                                            currentGeneration: { _ in "changed" }) == .unverified,
                  "an invalidated configuration needs fresh proof")
        try check(manager.environmentStatus(for: path, imageIdentity: "image-A", mode: "dx11",
                                            currentGeneration: generation) == .configured,
                  "a current matching record remains configured")
        try check(manager.lastEnvironment(for: path, imageIdentity: "image-A", mode: "dx11") == first,
                  "independent image and mode history persists")
        try check(manager.lastEnvironment(for: path, imageIdentity: "unverified-clone") == nil,
                  "new clone has no completed history")
        try check(manager.environmentStatus(for: path, imageIdentity: "image-A", tool: "other-proton", mode: "dx12",
                                            currentGeneration: generation) == .incomplete,
                  "incomplete is tracked for the exact tool and mode")
        try check(manager.configuredEnvironment(for: path, imageIdentity: "image-A", mode: "dx11",
                                                currentGeneration: { _ in "changed" }) == nil,
                  "new Guest write generation cannot reuse stale environment")
        try check(manager.configuredEnvironment(for: path, imageIdentity: "image-A", mode: "dx11",
                                                profileID: "unrelated-profile", currentGeneration: generation) == nil,
                  "no cross-profile reuse without matching or explicit migration")
        manager.observeDiskMetadata([first.diskPath: .string(first.diskStamp!)])
        try check(manager.configuredEnvironment(for: path, mode: "dx11", currentGeneration: generation) == first,
                  "confirmed metadata enables cold launch history across app restart")
        var changedPreference = identified(path, "fx-file-1")
        changedPreference["preferred_disk_path"] = .string(second.diskPath)
        manager.reconcile([changedPreference], incomplete: false)
        try check(manager.associatedImage(for: path) == nil,
                  "explicit preferred disk change never displays the old image as current")
        manager.reconcile([identified(path, "fx-file-1")], incomplete: false)
        manager.observeDiskMetadata([first.diskPath: .string("replacement-file-stamp")])
        try check(manager.configuredEnvironment(for: path, mode: "dx11", currentGeneration: generation) == nil,
                  "disk replacement at the same path cannot inherit configured status")
        manager.observeDiskMetadata([first.diskPath: .string(first.diskStamp!)])
        manager.reconcile([identified(renamed, "fx-file-1")], incomplete: false)
        try check(manager.selectedPath == renamed && manager.associatedImage(for: renamed) == "image-A" &&
                  manager.configuredEnvironment(for: renamed, mode: "dx11", currentGeneration: generation)?.fxPath == renamed,
                  "unique bundle move follows selection and carries the exact association")
        let movedDisk = "/fixture/renamed-image-A.img"
        manager.observeEnvironmentImage(for: renamed, binding: [
            "disk": .string(movedDisk), "disk_stamp": .string(first.diskStamp!),
            "ssh_image_identity": .string(first.imageIdentity)
        ])
        try check(manager.configuredEnvironment(for: renamed, mode: "dx11", currentGeneration: generation)?.diskPath == movedDisk,
                  "authenticated same-volume image move updates disk path without changing its configuration")
        manager.reconcile([identified(renamed, "fx-file-replacement")], incomplete: false)
        try check(manager.associatedImage(for: renamed) == nil,
                  "replacement installation at the same path cannot inherit blindly")
        manager.reconcile([], incomplete: false)
        try check(manager.lastEnvironment(for: renamed, imageIdentity: "image-A", mode: "dx11") != nil &&
                  manager.associatedImage(for: renamed) == nil,
                  "host unavailability does not remove per-image history")
        var moveOnly = FXSelectionManager(defaults: nil)
        moveOnly.reconcile([identified(path, "fx-file-1")], incomplete: false)
        moveOnly.rememberEnvironment(first)
        var movedPreference = identified(path, "fx-file-1")
        movedPreference["preferred_disk_path"] = .string(movedDisk)
        moveOnly.reconcile([movedPreference], incomplete: false)
        moveOnly.observeDiskMetadata([movedDisk: .string("clone-birth-and-inode"), first.diskPath: .null])
        try check(moveOnly.associatedImage(for: path) == nil,
                  "cloned preferred disk never inherits verified history")
        moveOnly.observeDiskMetadata([movedDisk: .string(first.diskStamp!)])
        try check(moveOnly.associatedImage(for: path) == nil,
                  "partial metadata pass does not prove a move")
        moveOnly.observeDiskMetadata([movedDisk: .string(first.diskStamp!), first.diskPath: .null])
        try check(moveOnly.associatedImage(for: path) == "image-A" &&
                  moveOnly.configuredEnvironment(for: path, currentGeneration: generation)?.diskPath == movedDisk,
                  "read-only metadata scan proves a same-volume image move without Guest")

        func differingPreference(_ location: String, _ identity: String = "fx-file-1") -> [String: JSONValue] {
            identified(location, identity).merging(["preferred_disk_path": .string(second.diskPath)]) { _, new in new }
        }
        func watchedOriginal() -> FXSelectionManager {
            var watched = FXSelectionManager(defaults: nil)
            watched.reconcile([differingPreference(path)], incomplete: false)
            watched.rememberEnvironment(first)
            watched.observeEnvironmentImage(for: path, binding: [
                "disk": .string(first.diskPath), "disk_stamp": .string(first.diskStamp!),
                "ssh_image_identity": .string(first.imageIdentity), "fx_running": .bool(true)
            ])
            return watched
        }
        var detached = watchedOriginal()
        detached.reconcile([], incomplete: true)
        try check(detached.associatedImage(for: path) == first.imageIdentity,
                  "partial scan cannot revoke a live association by omission")
        detached.reconcile([], incomplete: false)
        detached.reconcile([differingPreference(path)], incomplete: false)
        try check(detached.associatedImage(for: path) == nil &&
                  detached.lastEnvironment(for: path, imageIdentity: first.imageIdentity) == first,
                  "returning installation preserves history without reviving prior live image proof")
        var swapped = watchedOriginal()
        swapped.reconcile([differingPreference(path, "replacement-file")], incomplete: true)
        swapped.reconcile([differingPreference(path)], incomplete: false)
        try check(swapped.associatedImage(for: path) == nil,
                  "positive replacement revokes live proof even in a partial scan")
        var relocatedFX = watchedOriginal()
        relocatedFX.reconcile([differingPreference(renamed)], incomplete: false)
        try check(relocatedFX.selectedPath == renamed && relocatedFX.associatedImage(for: renamed) == nil &&
                  relocatedFX.lastEnvironment(for: renamed, imageIdentity: first.imageIdentity)?.fxPath == renamed,
                  "same-instance rename follows history but does not move live process proof")

        var newest = completed("image-A")
        newest = .init(fxPath: newest.fxPath, fxVersion: newest.fxVersion, diskPath: newest.diskPath,
                       imageIdentity: newest.imageIdentity, tool: newest.tool, mode: newest.mode,
                       checkedAt: first.checkedAt.addingTimeInterval(60), instanceIdentity: newest.instanceIdentity,
                       diskFileIdentity: newest.diskFileIdentity, diskStamp: newest.diskStamp, profileID: newest.profileID,
                       profileRevision: newest.profileRevision, guestIdentity: newest.guestIdentity,
                       mutationGeneration: newest.mutationGeneration, result: newest.result)
        let stable = try JSONEncoder().encode([newest, first])
        var imported = FXSelectionManager(defaults: nil, stableHistoryData: stable)
        var preferredOriginal = identified(path, "fx-file-1")
        preferredOriginal["preferred_disk_path"] = .string(first.diskPath)
        imported.reconcile([preferredOriginal], incomplete: false)
        imported.observeDiskMetadata([first.diskPath: .string(first.diskStamp!)])
        try check(imported.inheritVerifiedStableHistory(currentGeneration: generation) &&
                  imported.configuredEnvironment(for: path, currentGeneration: generation)?.checkedAt == newest.checkedAt,
                  "Stable import uses newest qualified receipt, regardless of source order")
        let renamedDonor = identified(renamed, "fx-file-1").merging(
            ["preferred_disk_path": .string(movedDisk)]) { _, new in new }
        var importedAfterMove = FXSelectionManager(defaults: nil, stableHistoryData: stable)
        importedAfterMove.reconcile([renamedDonor], incomplete: true)
        importedAfterMove.observeDiskMetadata([first.diskPath: .null, movedDisk: .string(first.diskStamp!)])
        try check(!importedAfterMove.inheritVerifiedStableHistory(currentGeneration: generation),
                  "partial scan cannot prove missing original FX path for Stable import")
        importedAfterMove.reconcile([renamedDonor], incomplete: false)
        try check(!importedAfterMove.inheritVerifiedStableHistory(currentGeneration: { _ in "stale" }),
                  "renaming the Stable donor cannot bypass the Guest generation proof")
        try check(importedAfterMove.inheritVerifiedStableHistory(currentGeneration: generation) &&
                  importedAfterMove.configuredEnvironment(for: renamed, currentGeneration: generation)?.fxPath == renamed &&
                  importedAfterMove.configuredEnvironment(for: renamed, currentGeneration: generation)?.diskPath == movedDisk,
                  "Stable import follows a uniquely identified same-volume FX and disk rename")
        var ambiguousDonor = FXSelectionManager(defaults: nil, stableHistoryData: stable)
        let secondDonor = identified("/fixture/Duplicate.app", "fx-file-1")
        ambiguousDonor.reconcile([renamedDonor, secondDonor], incomplete: false)
        ambiguousDonor.observeDiskMetadata([first.diskPath: .null, movedDisk: .string(first.diskStamp!)])
        try check(!ambiguousDonor.inheritVerifiedStableHistory(currentGeneration: generation),
                  "ambiguous destination app identity does not import Stable history")
        var replacedDonor = FXSelectionManager(defaults: nil, stableHistoryData: stable)
        replacedDonor.reconcile([renamedDonor, identified(path, "unrelated-replacement")], incomplete: false)
        replacedDonor.observeDiskMetadata([first.diskPath: .null, movedDisk: .string(first.diskStamp!)])
        try check(!replacedDonor.inheritVerifiedStableHistory(currentGeneration: generation),
                  "replacement still present at the original FX path cannot authorize rename import")
        var existingBeta = FXSelectionManager(defaults: nil, stableHistoryData: stable)
        existingBeta.reconcile([preferredOriginal], incomplete: false)
        existingBeta.rememberEnvironment(second)
        existingBeta.observeEnvironmentImage(for: path, binding: [
            "disk": .string(second.diskPath), "disk_stamp": .string(second.diskStamp!),
            "ssh_image_identity": .string(second.imageIdentity), "fx_running": .bool(true)
        ])
        existingBeta.observeDiskMetadata([first.diskPath: .string(first.diskStamp!)])
        try check(existingBeta.inheritVerifiedStableHistory(currentGeneration: generation) &&
                  existingBeta.associatedImage(for: path) == second.imageIdentity &&
                  existingBeta.configuredEnvironment(for: path, imageIdentity: first.imageIdentity,
                                                     currentGeneration: generation) != nil,
                  "import adds verified Stable history without replacing a live Beta disk association")

        newest.result = .incomplete
        var failedLatest = FXSelectionManager(defaults: nil, stableHistoryData: try JSONEncoder().encode([first, newest]))
        failedLatest.reconcile([preferredOriginal], incomplete: false)
        failedLatest.observeDiskMetadata([first.diskPath: .string(first.diskStamp!)])
        try check(!failedLatest.inheritVerifiedStableHistory(currentGeneration: generation),
                  "a newer incomplete Stable route blocks import of an older configured result")
        var legacy = newest
        legacy.result = .configured
        legacy.mutationGeneration = nil
        var legacyOnly = FXSelectionManager(defaults: nil, stableHistoryData: try JSONEncoder().encode([legacy]))
        legacyOnly.reconcile([preferredOriginal], incomplete: false)
        legacyOnly.observeDiskMetadata([first.diskPath: .string(first.diskStamp!)])
        try check(!legacyOnly.inheritVerifiedStableHistory(currentGeneration: generation),
                  "legacy path-and-stamp history without matching write generation is not trusted")
        print("PASS: \(checks) FX selection checks; no processes or game started")
    }
}

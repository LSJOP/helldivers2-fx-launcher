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
        func completed(_ path: String, _ image: String) -> FXSelectionManager.EnvironmentHistory {
            .init(fxPath: path, fxVersion: "1.10.1", diskPath: "/fixture/\(image).img",
                  imageIdentity: image, tool: "fixture-tool", mode: "dx11", checkedAt: Date())
        }
        let first = completed("/fixture/198.app", "image-A")
        let second = completed("/fixture/198.app", "image-B")
        manager.rememberEnvironment(first)
        manager.rememberEnvironment(second)
        manager = FXSelectionManager(defaults: defaults)
        try check(manager.lastEnvironment(for: second.fxPath) == second, "latest image association persists")
        try check(manager.lastEnvironment(for: first.fxPath, imageIdentity: "image-A") == first, "independent image history persists")
        try check(manager.lastEnvironment(for: first.fxPath, imageIdentity: "unverified-clone") == nil, "new clone has no completed history")
        manager.reconcile([], incomplete: false)
        try check(manager.lastEnvironment(for: second.fxPath) == second, "Host discovery never changes environment history")
        print("PASS: \(checks) FX selection checks; no processes or game started")
    }
}

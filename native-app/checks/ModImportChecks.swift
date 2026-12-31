import Foundation
#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif

/// Runs only with temporary fixtures or explicitly supplied, read-only author archives.
@main struct ModImportChecks {
    static func main() async throws {
        let input = CommandLine.arguments.dropFirst()
        let catalog = try ModCatalog.load(from: URL(fileURLWithPath: "Resources/mod-catalog.json"))
        do {
            let env = ProcessInfo.processInfo.environment
            if env["MOD_FIXTURE_BATCH"] == "1" {
                try await batch(Array(input).map { URL(fileURLWithPath: $0) }, catalog: catalog)
                return
            }
            let omit = env["MOD_FIXTURE_SKIP"] ?? ""
            let staged: ModImport
            if let key = env["MOD_FIXTURE_BUNDLED"], let folder = input.first {
                staged = try ModImporter.bundled(key, catalog: catalog, resources: URL(fileURLWithPath: folder))
            } else {
                staged = try ModImporter.analyze(input.map { URL(fileURLWithPath: $0) },
                                                 catalog: catalog, excluding: Set(omit.split(separator: ",").map(String.init)))
            }
            defer { withExtendedLifetime(staged.scratch) {} }
            if let receipt = env["MOD_FIXTURE_PREVIEW"] {
                let inventory = try JSONDecoder().decode(ModInventory.self, from: Data(contentsOf: URL(fileURLWithPath: receipt)))
                if let issue = staged.previewIssue(in: inventory, catalog: catalog) { throw issue }
                if let expected = env["MOD_FIXTURE_MISSING"] {
                    let wanted = catalog.missing(for: staged.packages, installed: Set(inventory.items.map(\.id)))
                    precondition(wanted.sorted().joined(separator: ",") == expected)
                }
                if let expected = env["MOD_FIXTURE_RESUME"] {
                    let ids = staged.reactivating(in: inventory, catalog: catalog).map(\.id)
                    precondition(ids.sorted().joined(separator: ",") == expected)
                    precondition(!staged.replacesFiles(in: inventory))
                }
            }
            if let path = ProcessInfo.processInfo.environment["MOD_FIXTURE_PAYLOAD"] {
                try FileManager.default.copyItem(at: staged.payload, to: URL(fileURLWithPath: path))
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            FileHandle.standardOutput.write(try encoder.encode(staged.packages))
        } catch let error as ModFailure {
            print(error.code.rawValue, error.detail)
            exit(2)
        }
    }

    /// The test driver feeds disposable Guest receipts through stdin. No
    /// connection, game or user profile is opened by this executable.
    @MainActor private static func batch(_ inputs: [URL], catalog: ModCatalog) async throws {
        let env = ProcessInfo.processInfo.environment
        let service = ModGuestService()
        var batch = try await service.analyzeBatch(inputs, catalog: catalog, adding: nil, staged: nil)
        func send(_ object: [String: Any]) throws {
            var bytes = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            bytes.append(10)
            try FileHandle.standardOutput.write(contentsOf: bytes)
        }
        func receipt() throws -> ModInventory {
            guard let line = readLine() else { throw ModFailure(.disconnected) }
            if line.hasPrefix("error=") {
                throw ModFailure(ModFailure.Code(rawValue: String(line.dropFirst(6))) ?? .invalid)
            }
            return try JSONDecoder().decode(ModInventory.self, from: Data(line.utf8))
        }
        let selected = batch.selected.count
        batch.select(enabled: false)
        precondition(batch.selected.isEmpty)
        batch.select(enabled: true)
        precondition(batch.selected.count == selected)
        if let value = env["MOD_FIXTURE_VARIANT"], let choice = Int(value) {
            for row in batch.rows where row.choices.count > 1 { batch.pick(row.id, index: choice) }
        }
        let execute = env["MOD_FIXTURE_QUEUE"] == "1"
        var current = try execute ? receipt() : nil
        let plan = batch.assess(current, catalog: catalog)
        let rows = batch.rows.map { row -> [String: Any] in
            ["source": row.source, "invalid": row.invalid?.code.rawValue ?? "", "selected": row.selected,
             "review": row.needsReview, "options": row.choices.map(\.name), "name": row.choice?.package.name ?? "",
             "id": row.choice?.package.id ?? "", "files": row.choice?.package.files.map(\.key) ?? [],
             "digest": row.choice?.digest ?? "", "duplicate": plan.duplicates[row.id] ?? "",
             "conflict": plan.conflicts[row.id]?.code.rawValue ?? "",
             "overlap": (plan.overlaps[row.id] ?? []).sorted()]
        }
        try send(["rows": rows, "queue": plan.queue.count, "dependencies": plan.dependencies.map(\.id)])
        guard execute else { return }
        for pass in 0..<(env["MOD_FIXTURE_RETRY"] == "1" ? 2 : 1) {
            var count = 0
            let cancelAt = Int(env["MOD_FIXTURE_STOP"] ?? "")
            let (updated, result) = try await batch.install(in: current!, catalog: catalog,
                cancelled: { pass == 0 && count == cancelAt }, progress: { _, _, _, _, _ in },
                apply: { choice, inventory, approve in
                    count += 1
                    let bytes = try JSONEncoder().encode(choice.package)
                    try send(["install": try JSONSerialization.jsonObject(with: bytes),
                              "payload": choice.payload.payload.path, "token": inventory.token, "approve": approve])
                    let next = try receipt()
                    current = next
                    return next
                })
            try send(["pass": pass, "success": result.successful, "failed": result.failed,
                      "skipped": result.skipped, "cancelled": result.cancelled])
            batch = updated
        }
    }
}

import Foundation
#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif

/// Runs only with temporary fixtures or explicitly supplied, read-only author archives.
@main struct ModImportChecks {
    static func main() throws {
        let input = CommandLine.arguments.dropFirst()
        let catalog = try ModCatalog.load(from: URL(fileURLWithPath: "Resources/mod-catalog.json"))
        do {
            let env = ProcessInfo.processInfo.environment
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
}

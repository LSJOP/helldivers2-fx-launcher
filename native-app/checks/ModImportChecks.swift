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
            let omit = ProcessInfo.processInfo.environment["MOD_FIXTURE_SKIP"] ?? ""
            let staged = try ModImporter.analyze(input.map { URL(fileURLWithPath: $0) },
                                                 catalog: catalog, excluding: Set(omit.split(separator: ",").map(String.init)))
            defer { withExtendedLifetime(staged.scratch) {} }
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

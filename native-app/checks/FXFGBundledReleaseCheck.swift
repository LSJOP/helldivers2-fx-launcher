import Foundation

/// Build-time verifier. CI separately compares the returned source and byte
/// digest against the launcher checkout before accepting the nested inventory.
@main struct FXFGBundledReleaseCheck {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 4 else { throw FXFGComponent.Failure.manifest }
        let bundle = try FXFGComponent.verifyBundle(at: URL(fileURLWithPath: args[1]))
        let binding = try JSONDecoder().decode(FXFGComponent.Binding.self,
                                               from: FileHandle.standardInput.readDataToEndOfFile())
        guard binding.matches(bundle, version: args[2], build: args[3]),
              bundle.release.fxVersion == "1.12.1",
              let official = bundle.release.plainHost, official.fxVersion == "1.14.0",
              let inventory = bundle.release.inventory,
              [inventory, official.layerSHA256, official.officialWMTRSHA256].allSatisfy({
                  $0.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil
              }), official.officialWMTRSHA256 != bundle.release.officialWMTRSHA256 else {
            throw FXFGComponent.Failure.integrity
        }
        let m = bundle.manifest
        let result: [String: Any] = ["version": m.version, "sourceCommit": m.sourceCommit,
            "manifestSHA256": bundle.manifestSHA256, "appVersion": bundle.release.appVersion,
            "appBuild": bundle.release.appBuild, "payloads": m.files.map(\.path).sorted()]
        FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: result, options: .sortedKeys))
    }
}

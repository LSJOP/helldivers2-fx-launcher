import Foundation

/// Build-time verifier. CI separately compares the returned source and byte
/// digest against the launcher checkout before accepting the nested inventory.
@main struct FXFGBundledReleaseCheck {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw FXFGComponent.Failure.manifest }
        let bundle = try FXFGComponent.verifyBundle(at: URL(fileURLWithPath: CommandLine.arguments[1]))
        let m = bundle.manifest
        let result: [String: Any] = ["version": m.version, "sourceCommit": m.sourceCommit,
            "manifestSHA256": bundle.manifestSHA256, "appVersion": bundle.release.appVersion,
            "appBuild": bundle.release.appBuild, "payloads": m.files.map(\.path).sorted()]
        FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: result, options: .sortedKeys))
    }
}

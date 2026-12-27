import Foundation

/// Called by the release packaging gate, never linked into the App.
/// Inputs cannot change the trust key or expected channel, release or extent.
@main
enum FXFGBundledReleaseCheck {
    struct Approval: Encodable {
        let version, sourceCommit, receiptSHA256, appVersion, appBuild: String
        let payloads: [String]
        let releaseIntent: String?
    }

    static func main() {
        do {
            guard CommandLine.arguments.count == 2,
                  let key = FXFGComponent.productionPublicKey, key.count == 32
                  else { throw FXFGComponent.Failure.trust }
            let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            let bundle = try FXFGComponent.verifyBundledReceipt(at: directory, trust: .init(key: key, channel: "beta"))
            let manifest = bundle.manifest
            guard manifest.version == "0.1.0-beta.1", manifest.renderExtent == .beta1080p,
                  manifest.sourceCommit == FXFGComponent.tailSource, manifest.fxVersion == "1.12.1",
                  manifest.releaseIntent == "hd2fxnative-beta.10-experimental"
                  else { throw FXFGComponent.Failure.incompatible }
            let lock = try JSONDecoder().decode(FXFGComponent.ReleaseLock.self,
                from: Data(contentsOf: bundle.payload.appendingPathComponent("Compatible/release.json")))
            let approval = Approval(version: manifest.version, sourceCommit: manifest.sourceCommit,
                                    receiptSHA256: bundle.receiptSHA256, appVersion: lock.appVersion,
                                    appBuild: lock.appBuild, payloads: manifest.files.map(\.path).sorted(),
                                    releaseIntent: manifest.releaseIntent)
            FileHandle.standardOutput.write(try JSONEncoder().encode(approval))
        } catch {
            FileHandle.standardError.write(Data("FXFG production trust or signed bundle validation failed.\n".utf8))
            exit(1)
        }
    }
}

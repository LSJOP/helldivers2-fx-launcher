// Beta-only publisher verification. The existing Stable verifier stays unchanged.
import Foundation
import CryptoKit

@main struct VerifyBeta {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 5, NativeReleaseService.validBetaPublicKey(args[1]),
              let bytes = Data(base64Encoded: args[1]) else { throw NativeUpdateFailure.unconfigured }
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: bytes)
        let manifest = try Data(contentsOf: URL(fileURLWithPath: args[2]))
        let encoded = try String(contentsOfFile: args[3], encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let signature = Data(base64Encoded: encoded), key.isValidSignature(signature, for: manifest)
        else { throw NativeUpdateFailure.signature }
        let update = try JSONDecoder().decode(NativeUpdateManifest.self, from: manifest)
        guard update.schema == 3, let components = update.components, update.channel == "beta", update.bundleID == NativeReleaseService.betaBundleID,
              NativeReleaseService.isBetaVersion(update.version),
              update.archive == "HELLDIVERS2-FX-Launcher-v\(update.version)-arm64-update.zip"
        else { throw NativeUpdateFailure.integrity }
        try components.validate(version: update.version, build: update.build, channel: update.channel)
        if args[4] == "--manifest-only" { return }
        let archive = URL(fileURLWithPath: args[4])
        guard archive.lastPathComponent == update.archive,
              update.sourceCommit?.range(of: "^[a-f0-9]{40}$", options: .regularExpression) != nil,
              update.platform == "macOS", update.architecture == "arm64",
              try Int64(NativeReleaseService.verifyArchive(update, publicKey: bytes, archive: archive)) == components.targetBytes
        else { throw NativeUpdateFailure.integrity }
        let parent = archive.deletingLastPathComponent()
        for item in [components.core] + components.modules.map(\.artifact) {
            let local = parent.appendingPathComponent(item.url.lastPathComponent)
            let current = item.url.path.split(separator: "/").dropLast().last == "v" + update.version
            if current {
                guard try ComponentUpdate.fileDigest(local, length: item.length) == item.sha256,
                      try Int64(UpdateZIPPreflight.validate(local, expectedRoot: NativeReleaseService.betaRoot)) == item.expandedBytes
                else { throw NativeUpdateFailure.integrity }
            }
        }
    }
}

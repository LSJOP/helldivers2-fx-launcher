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

    // Exercise the actual production-key store with an archived signed receipt.
    // No Guest process or live application support directory is touched.
    static func checkMigration(from previous: URL, bundle: URL, key: Data, m: FXFGComponent.Manifest) throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let root = parent.appendingPathComponent("beta")
        let store = try FXFGComponent.Store(root: root, trust: .init(key: key, channel: "beta"), bundled: bundle)
        defer { try? fm.removeItem(at: parent) }
        let old = try Data(contentsOf: previous)
        let previousReceipt = try JSONDecoder().decode(FXFGComponent.SignedFeed.self, from: old)
        let previousFeed = try FXFGComponent.verifiedFeed(previousReceipt.bytes, signature: previousReceipt.signature,
            publicKey: key, channel: "beta", minimumRevision: 0, now: .distantPast)
        guard let previousVersion = previousFeed.component?.version, previousVersion != m.version else {
            throw FXFGComponent.Failure.incompatible
        }
        let receipts = root.appendingPathComponent("receipts")
        try fm.createDirectory(at: receipts, withIntermediateDirectories: false)
        try old.write(to: receipts.appendingPathComponent(previousVersion + ".json"))
        try old.write(to: root.appendingPathComponent("catalog.json"))
        let selector = root.appendingPathComponent("selection.json")
        let selection = try JSONEncoder().encode(FXFGComponent.Selection(current: previousVersion, previous: nil))
        try selection.write(to: selector)
        let host = FXFGComponent.Host(fxVersion: m.fxVersion, fxBuild: m.fxBuild, fxGitCommit: m.fxGitCommit,
            officialWMTRSHA256: m.officialWMTRSHA256, macOS: m.minimumMacOS, architecture: m.architecture,
            protonMode: m.protonMode, graphicsMode: m.graphicsMode, wmtrABI: m.wmtrABI, metalFXSupported: true)
        guard let pair = m.guestRuntime, try store.selected(host: host)?.1.sourceCommit == m.sourceCommit
            else { throw FXFGComponent.Failure.integrity }
        let files = m.files.filter { FXFGComponent.requiredGuestFiles.contains($0.path) }.reduce(into: [String:String]()) {
            $0[String($1.path.dropFirst(6))] = $1.sha256
        }
        func proof(_ hashes: [String:String]) -> FXFGComponent.GuestBootPreparation {
            .init(fxPath: "/fixture", diskIdentity: "test", baseTool: pair.baseTool, version: m.version,
                  deploymentSHA256: pair.deploymentManifestSHA256, deployedFiles: hashes)
        }
        try store.retireLegacySelection(host: host, guest: proof([:]))
        guard try Data(contentsOf: selector) == selection else { throw FXFGComponent.Failure.integrity }
        let lease = FXFGComponent.Lease(token: UUID().uuidString, version: previousVersion, fxPath: "/fixture", diskIdentity: "test",
                                       controlPath: root.path, supervisorPID: getpid(), created: Date())
        let leases = root.appendingPathComponent("leases.json")
        try JSONEncoder().encode([lease]).write(to: leases)
        try store.retireLegacySelection(host: host, guest: proof(files))
        guard try Data(contentsOf: selector) == selection else { throw FXFGComponent.Failure.busy }
        try fm.removeItem(at: leases)
        try store.retireLegacySelection(host: host, guest: proof(files))
        try store.retireLegacySelection(host: host, guest: proof(files))
        let archive = root.appendingPathComponent("rollback-" + FXFGComponent.digest(selection) + ".json")
        guard !fm.fileExists(atPath: selector.path), try Data(contentsOf: archive) == selection,
              try store.selected(host: host)?.1.sourceCommit == m.sourceCommit else { throw FXFGComponent.Failure.integrity }
    }

    static func main() {
        do {
            guard [2, 3].contains(CommandLine.arguments.count),
                  let key = FXFGComponent.productionPublicKey, key.count == 32
                  else { throw FXFGComponent.Failure.trust }
            let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            let bundle = try FXFGComponent.verifyBundledReceipt(at: directory, trust: .init(key: key, channel: "beta"))
            let manifest = bundle.manifest
            guard manifest.version == "0.1.0-beta.2", manifest.renderExtent == .beta1080p,
                  manifest.sourceCommit == FXFGComponent.tailSource, manifest.fxVersion == "1.12.1",
                  manifest.releaseIntent == "hd2fxnative-beta.11-experimental"
                  else { throw FXFGComponent.Failure.incompatible }
            let lock = try JSONDecoder().decode(FXFGComponent.ReleaseLock.self,
                from: Data(contentsOf: bundle.payload.appendingPathComponent("Compatible/release.json")))
            if CommandLine.arguments.count == 3 {
                try checkMigration(from: URL(fileURLWithPath: CommandLine.arguments[2]), bundle: directory, key: key, m: manifest)
            }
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

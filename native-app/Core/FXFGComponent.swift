import Foundation
import CryptoKit
import Darwin

/// FXFG is independently versioned. No Proton-FX Latest lookup or App bundle writes.
/// Trust is supplied by the separately reviewed component delivery, never by its feed.
enum FXFGComponent {
    enum Failure: Error { case trust, manifest, expired, replay, revoked, incompatible, integrity, busy }
    struct Acceptance: Codable, Sendable {
        let realGame, p0Fixed: Bool
        let fiveMinutes: Bool? // Legacy receipts only; do not set this for a two-minute run.
        let targetWindow, basicQuality, dynamicControl, safeFallback, officialRestore, launcherIndependent: Bool
        var stabilitySeconds: Int? = nil // Whole observed continuous seconds, rounded down.
        var passed: Bool {
            let stable = stabilitySeconds.map { $0 >= 120 } ?? (fiveMinutes == true)
            return realGame && p0Fixed && stable && targetWindow && basicQuality && dynamicControl && safeFallback && officialRestore && launcherIndependent
        }
    }
    struct File: Codable, Sendable { let path, sha256: String; let bytes: Int64 }
    struct RenderExtent: Codable, Equatable, Sendable {
        let width, height: Int
        static let beta1080p = Self(width: 1920, height: 1080)
    }
    /// This receipt describes the exact Guest counterpart of the signed Host
    /// release. It does not attest that any currently running VM loaded it.
    struct GuestRuntime: Codable, Sendable {
        let schema, windowProtocol, wineMetalSlots: Int
        let componentVersion, baseTool, wineMetalPESHA256, wineMetalELFSHA256: String
        let deploymentManifestSHA256, productionWindowEvidenceSHA256: String
    }
    struct Manifest: Codable, Sendable {
        let schema: Int
        let version, channel, sourceCommit, fxVersion, fxBuild, fxGitCommit, officialWMTRSHA256: String
        let wmtrABI: Int
        let minimumMacOS, architecture, protonMode, graphicsMode: String
        let controlSchema: Int
        let acceptance: Acceptance
        let files: [File]
        var payloadBaseURL: URL? = nil
        var renderExtent: RenderExtent? = nil
        var guestRuntime: GuestRuntime? = nil
        var releaseIntent: String? = nil
    }
    struct Feed: Codable, Sendable {
        let schema, revision: Int
        let channel: String
        let expires: Date
        let revoked: [String]
        let component: Manifest?
    }
    /// Emitted by the authenticated Guest installation path, not by catalog
    /// verification or the UI. Preparing the Host cannot substitute for this.
    struct GuestBootPreparation: Equatable, Sendable, Codable {
        let fxPath, diskIdentity, baseTool, version, deploymentSHA256: String
        let deployedFiles: [String: String]

        func matches(_ manifest: Manifest, fxPath: String, diskIdentity: String) -> Bool {
            guard self.fxPath == fxPath, self.diskIdentity == diskIdentity,
                  let guest = manifest.guestRuntime,
                  guest.baseTool == baseTool, guest.componentVersion == version,
                  guest.deploymentManifestSHA256 == deploymentSHA256 else { return false }
            let entries = manifest.files.filter { requiredGuestFiles.contains($0.path) }
            let expected = entries.reduce(into: [String: String]()) {
                $0[String($1.path.dropFirst("Guest/".count))] = $1.sha256
            }
            return entries.count == requiredGuestFiles.count && expected == deployedFiles
        }
    }

    struct Host: Codable, Sendable {
        let fxVersion, fxBuild, fxGitCommit, officialWMTRSHA256, macOS, architecture, protonMode, graphicsMode: String
        let wmtrABI: Int
        let metalFXSupported: Bool
    }
    struct Selection: Codable, Sendable { let current: String; let previous: String? }
    static func dataRoot(applicationSupport: URL, bundleID: String, channel: String) throws -> URL {
        guard ["beta", "stable"].contains(channel), !bundleID.isEmpty,
              !bundleID.contains("/"), !bundleID.contains("\\") else { throw Failure.manifest }
        return applicationSupport.appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("FXFG", isDirectory: true).appendingPathComponent(channel, isDirectory: true)
    }
    // Pinned out of band from the owner's verified FXFG recovery and the
    // separately protected FXFG signer. Never accept a root from a payload.
    #if FXFG_INTERNAL_ACCEPTANCE
    // Generated only in the isolated checkout. No runtime key overrides.
    static let productionPublicKey: Data? = CandidateIdentity.key
    #else
    static let productionPublicKey: Data? = {
        guard let publicKey = Data(base64Encoded: "k5FO0Y+VSucRiCEJ40/hdpy7IdbDnsLvyudjyaj78XY="), publicKey.count == 32,
              digest(publicKey) == "52513d198add47a845e4a6301085146d6e687a4498671b51a82a563a47bfb7da" else { return nil }
        return publicKey
    }()
    #endif
    /// A UI preference can select the component for the next launch, but may
    /// not skip the authenticated window's initial OFF baseline.
    static let qualityKey = "NativeBetaMetalFXQuality"
    static func initializeBoundControl(at directory: URL, quality: Bool = false) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        try Data((quality ? "1\n" : "0\n").utf8)
            .write(to: directory.appendingPathComponent("quality"), options: .withoutOverwriting)
        try Data("0\n".utf8).write(to: directory.appendingPathComponent("enabled"), options: .withoutOverwriting)
    }
    static func safeVersion(_ value: String) -> Bool {
        value.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9]+([.-][A-Za-z0-9]+)*)?$"#, options: .regularExpression) != nil
    }
    static func safePath(_ value: String) -> Bool {
        !value.isEmpty && !value.hasPrefix("/") && !value.contains("\\") && !value.contains(":")
        && value.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static let guestDeploymentManifest = "Guest/compatibility.json"
    static let requiredGuestFiles: Set<String> = [
        "Guest/x86_64-windows/d3d11.dll",
        "Guest/x86_64-unix/winepulse.so",
        "Guest/x86_64-windows/fxfg_window_v1.dll",
        "Guest/x86_64-unix/fxfg_window_v1.so",
    ]
    /// Relative paths are policy, not instructions supplied by a release.
    /// The signed receipt binds the files handed to the Guest installer, not a
    /// proposed target directory and not evidence that they have been loaded.
    struct GuestDeployment: Codable, Sendable, Equatable {
        let schema, windowProtocol, wineMetalSlots: Int
        let componentVersion, baseTool, wineMetalPESHA256, wineMetalELFSHA256: String
        let files: [String: String]
    }
    static func decodeGuestDeployment(_ bytes: Data, manifest: Manifest) throws -> GuestDeployment {
        try requireProductionGuest(manifest)
        guard let guest = manifest.guestRuntime,
              (1...16_384).contains(bytes.count), digest(bytes) == guest.deploymentManifestSHA256 else {
            throw Failure.integrity
        }
        let receipt = try JSONDecoder().decode(GuestDeployment.self, from: bytes)
        let entries = manifest.files.filter { requiredGuestFiles.contains($0.path) }
        let expected = entries.reduce(into: [String: String]()) {
            $0[String($1.path.dropFirst("Guest/".count))] = $1.sha256
        }
        guard entries.count == requiredGuestFiles.count, receipt.files == expected,
              receipt.schema == guest.schema, receipt.windowProtocol == guest.windowProtocol,
              receipt.wineMetalSlots == guest.wineMetalSlots,
              receipt.componentVersion == guest.componentVersion, receipt.baseTool == guest.baseTool,
              receipt.wineMetalPESHA256 == guest.wineMetalPESHA256,
              receipt.wineMetalELFSHA256 == guest.wineMetalELFSHA256 else { throw Failure.incompatible }
        return receipt
    }

    static func requireProductionGuest(_ manifest: Manifest) throws {
        guard let guest = manifest.guestRuntime, guest.schema == 1,
              guest.windowProtocol == 1, guest.wineMetalSlots == 147,
              guest.componentVersion == manifest.version, guest.baseTool == manifest.protonMode,
              guest.baseTool.range(of: #"^[a-z0-9][a-z0-9.-]{0,95}$"#, options: .regularExpression) != nil,
              [guest.wineMetalPESHA256, guest.wineMetalELFSHA256, guest.deploymentManifestSHA256,
               guest.productionWindowEvidenceSHA256].allSatisfy({
                   $0.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil
               }),
              manifest.files.contains(where: {
                  $0.path == guestDeploymentManifest && $0.sha256 == guest.deploymentManifestSHA256
              }),
              requiredGuestFiles.isSubset(of: Set(manifest.files.map(\.path))),
              !manifest.files.contains(where: {
                  $0.path.lowercased().hasPrefix("guest/") &&
                    ["winemetal.dll", "winemetal.so"].contains($0.path.lowercased().split(separator: "/").last ?? "")
              }) else { throw Failure.incompatible }
    }
    // The verified component owns the worker profile. Never infer it from the FX version alone.
    // Only these fixed relative paths may enter the Guest transport.
    static let compatibleInputs = [
        "Compatible/installer.tar.gz",
        "Compatible/renderer/x86_64-unix/winemetal.so",
        "Compatible/renderer/x86_64-windows/winemetal.dll",
        "Compatible/renderer/x86_64-windows/d3d10core.dll",
        "Compatible/renderer/x86_64-windows/d3d11.dll",
        "Compatible/renderer/x86_64-windows/dxgi.dll"
    ]
    #if FXFG_INTERNAL_ACCEPTANCE
    static let tailSource = "576e13fa6d348b135d2394432a4163eeb1976be0"
    #else
    static let tailSource = "8be977780a71d6d64866a0d44eda73a19f3de820"
    #endif
    private static let beta10Source = "fa2c5d4b7e10d06ff1c4a19ed46f55e9a79e829e"
    private static let releaseLockSHA256 = "ff37af5389140c7e31b5f3877011907d87003eca3843d41c4d82f98d2bd25926"
    private static let beta10LockSHA256 = "eb842a3980d0e11207dbec3258a5a80ff819a8653880d7122820edc9dd782405"
    struct ReleaseLock: Decodable {
        let profile, coreSource, environmentCommit, componentVersion, compatibleVersion: String
        let appVersion, appBuild, fxVersion, fxBuild, fxGitCommit, officialWMTRSHA256, intent: String
        let pins: [String: String]
    }
    static func workerProfile(_ manifest: Manifest) -> [String] {
        guard manifest.fxVersion == "1.12.1", manifest.sourceCommit == tailSource else { return [] }
        return ["PROTON_FX_BETA10=tail1121"] +
            (manifest.version == "0.1.0-beta.2" ? ["PROTON_FX_FXFG_BOOTSTRAP=1"] : [])
    }

    static func requireCompatibleBeta(_ manifest: Manifest) throws {
        let current = manifest.version == "0.1.0-beta.2"
        if current || manifest.version == "0.1.0-beta.1" {
            if current && manifest.fxVersion != "1.12.1" { throw Failure.incompatible }
            if manifest.fxVersion == "1.12.1" {
                #if FXFG_INTERNAL_ACCEPTANCE
                guard !current else { throw Failure.incompatible }
                let source = tailSource
                let profile = ("Guest/dispatch.pyz", "08b6446cc9508cdb1956d0190f284b3dc56c03fcb14bb70624d160fc57c697a3")
                #else
                let source = current ? tailSource : beta10Source
                let profile = ("Compatible/release.json", current ? releaseLockSHA256 : beta10LockSHA256)
                #endif
                let pins = [
                    profile.0: profile.1,
                    "libwmtr_host.dylib": current ? "5708d16a1ba3c80af4f4dfb3bcc2a22ace38ad96c096b1b0a797f4a872196ebb" : "1278830153fa55a23876631eac7c8467af26ba4b87f3e73c83638f92f52ad43f",
                    "FXFGInputs.metallib": "f4baec3fb34f497f820096ffa56847de213f1e6e491657c62e61b90f5111dbfb"
                ]
                let guest = current ? "38f824aa5da6aa0992ab72e138117db48461ce8ee8038e74696662f27e5760d5" :
                    "97dc4a2f9bd665e806a42b3ce3ca3c3f1bbdb7c8f9a5e09e67196a68005d066a"
                guard manifest.sourceCommit == source, manifest.fxBuild == "1.12.1", manifest.fxGitCommit == "b131bc3aa9",
                      manifest.channel == "beta", manifest.protonMode == "proton-fx-compatible-reclaim",
                      manifest.officialWMTRSHA256 == "ed1ccbd00ba4b16e0ad6cb4b73e635aa61e2cd6cbf459136f514d9e3b00adb19",
                      manifest.guestRuntime?.deploymentManifestSHA256 == guest,
                      pins.allSatisfy({ path, pin in manifest.files.contains { $0.path == path && $0.sha256 == pin } })
                else { throw Failure.incompatible }
                return
            }
            #if FXFG_INTERNAL_ACCEPTANCE
            if manifest.fxVersion == "1.11.0" {
                let pins = [
                    "Guest/dispatch.pyz": "08b6446cc9508cdb1956d0190f284b3dc56c03fcb14bb70624d160fc57c697a3",
                    "libwmtr_host.dylib": "30fe4beff094ad22dc01c1989f0747183715e63ad6a9cb436cc98fe7238282d8",
                    "FXFGInputs.metallib": "09056be707892289614c93bd2db6c39b39e0e14c18318319dcfd3fc5b9ab78b9"
                ]
                guard manifest.fxBuild == "1.11.0", manifest.fxGitCommit == "6a18f3d36c",
                      manifest.channel == "beta", manifest.protonMode == "proton-fx-compatible-reclaim",
                      manifest.officialWMTRSHA256 == "cb5482c80d2af55a937c68ab9223c100102eef3997c21265bf7afe499bf4e3ee",
                      manifest.guestRuntime?.deploymentManifestSHA256 == "97dc4a2f9bd665e806a42b3ce3ca3c3f1bbdb7c8f9a5e09e67196a68005d066a",
                      pins.allSatisfy({ path, pin in manifest.files.contains { $0.path == path && $0.sha256 == pin } })
                else { throw Failure.incompatible }
                return
            }
            #endif
            guard let pair = manifest.guestRuntime, manifest.channel == "beta",
                  manifest.protonMode == "proton-fx-compatible-reclaim",
                  manifest.fxVersion == "1.10.1", manifest.fxBuild == "1.10.1", manifest.fxGitCommit == "62e3371f3a",
                  manifest.officialWMTRSHA256 == "aed321f587d985333e8d783c1baa5e4db2e77ee3a00ee9b251f130e05d4f9933",
                  pair.deploymentManifestSHA256 == "97dc4a2f9bd665e806a42b3ce3ca3c3f1bbdb7c8f9a5e09e67196a68005d066a",
                  manifest.files.contains(where: { $0.path == "Guest/dispatch.pyz" && $0.sha256 == "f93e3538b147248ab9f1d2f7b31e562cc05016d65a26311b23de63fb7dc2ad6e" })
            else { throw FXFGComponent.Failure.incompatible }
        }
    }
    private static func eligible(_ manifest: Manifest) -> Bool {
        #if FXFG_INTERNAL_ACCEPTANCE
        return manifest.sourceCommit == CandidateIdentity.source && manifest.version == "0.1.0-beta.1"
            && manifest.guestRuntime?.productionWindowEvidenceSHA256 == String(repeating: "0", count: 64)
            && !manifest.acceptance.passed && manifest.payloadBaseURL == nil && manifest.releaseIntent == nil
        #else
        guard let intent = manifest.releaseIntent else { return manifest.acceptance.passed }
        // A signed experimental release still has to pass the exact host, Guest
        // and dispatch inventory in requireCompatibleBeta and the owner trust check.
        let current = intent == "hd2fxnative-beta.11-experimental"
        if current || intent == "hd2fxnative-beta.10-experimental" {
            return manifest.version == (current ? "0.1.0-beta.2" : "0.1.0-beta.1") && manifest.channel == "beta"
                && manifest.sourceCommit == (current ? tailSource : beta10Source) && manifest.fxVersion == "1.12.1"
                && manifest.payloadBaseURL == nil && manifest.acceptance.realGame
                && manifest.acceptance.targetWindow && manifest.acceptance.dynamicControl
                && manifest.guestRuntime.map { $0.productionWindowEvidenceSHA256 != String(repeating: "0", count: 64) } == true
                && (try? requireCompatibleBeta(manifest)) != nil
        }
        // Retain the exact embedded Beta.8 observation.
        // No alternate trust identity, remote payload, or future policy.
        return intent == "hd2fxnative-beta.8-experimental" && manifest.channel == "beta" && manifest.version == "0.1.0-beta.1"
            && manifest.fxVersion == "1.10.1" && manifest.fxBuild == "1.10.1"
            && manifest.payloadBaseURL == nil && manifest.acceptance.realGame && manifest.acceptance.targetWindow
            && manifest.guestRuntime.map { $0.productionWindowEvidenceSHA256 != String(repeating: "0", count: 64) } == true
            && manifest.files.contains { $0.path == "libwmtr_host.dylib" && $0.sha256 == "30fe4beff094ad22dc01c1989f0747183715e63ad6a9cb436cc98fe7238282d8" }
        #endif
    }
    static func verifiedFeed(_ bytes: Data, signature: Data, publicKey: Data, channel: String,
                             minimumRevision: Int, now: Date = Date()) throws -> Feed {
        guard bytes.count <= 2 * 1024 * 1024,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey),
              key.isValidSignature(signature, for: bytes) else { throw Failure.trust }
        #if FXFG_INTERNAL_ACCEPTANCE
        guard publicKey == CandidateIdentity.key, digest(bytes) == CandidateIdentity.feed else { throw Failure.trust }
        #endif
        let feed = try JSONDecoder().decode(Feed.self, from: bytes)
        guard feed.schema == 1, feed.channel == channel, ["beta", "stable"].contains(channel) else { throw Failure.manifest }
        guard feed.expires > now else { throw Failure.expired }
        guard feed.revision >= minimumRevision else { throw Failure.replay }
        if let m = feed.component {
            guard m.schema == 1, m.channel == channel, safeVersion(m.version), eligible(m),
                  m.controlSchema == 1, m.architecture == "arm64", !m.fxVersion.isEmpty, !m.fxBuild.isEmpty,
                  m.fxGitCommit.range(of: "^[a-f0-9]{10}$", options: .regularExpression) != nil,
                  m.officialWMTRSHA256.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil,
                  m.sourceCommit.range(of: "^[a-f0-9]{40}$", options: .regularExpression) != nil, !m.files.isEmpty, m.files.count <= 128,
                  Set(m.files.map(\.path)).count == m.files.count,
                  m.files.allSatisfy({ safePath($0.path) && $0.bytes > 0 && $0.bytes <= 256 * 1024 * 1024
                      && $0.sha256.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil }),
                  Set(["libwmtr_host.dylib", "FXFGInputs.metallib"]).isSubset(of: Set(m.files.map(\.path))) else {
                throw Failure.manifest
            }
            // This is a signed contract, never a resolution override. The Host
            // must independently verify the live drawable and fail closed.
            if let productionPublicKey, publicKey == productionPublicKey {
                guard m.renderExtent == .beta1080p, m.wmtrABI == 1, m.graphicsMode == "dx11-dxmt",
                      !m.protonMode.isEmpty,
                      m.minimumMacOS.range(of: #"^[0-9]+\.[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil,
                      m.minimumMacOS.compare("26.0", options: .numeric) != .orderedAscending
                      else { throw Failure.incompatible }
                try requireProductionGuest(m)
                try requireCompatibleBeta(m)
            }
        }
        return feed
    }
    static func compatible(_ m: Manifest, host: Host) -> Bool {
        eligible(m) && host.metalFXSupported && m.fxVersion == host.fxVersion && m.fxBuild == host.fxBuild
        && m.fxGitCommit == host.fxGitCommit && m.officialWMTRSHA256 == host.officialWMTRSHA256 && m.wmtrABI == host.wmtrABI
        && m.architecture == host.architecture && m.protonMode == host.protonMode && m.graphicsMode == host.graphicsMode
        && host.macOS.compare(m.minimumMacOS, options: .numeric) != .orderedAscending
    }
    static func verifyTree(_ directory: URL, manifest: Manifest) throws {
        guard directory.resolvingSymlinksInPath().standardizedFileURL.path == directory.standardizedFileURL.path else { throw Failure.integrity }
        let fm = FileManager.default
        let expected = Set(manifest.files.map(\.path))
        guard let tree = fm.enumerator(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey]) else { throw Failure.integrity }
        var actual = Set<String>()
        for case let file as URL in tree {
            let values = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard values.isSymbolicLink != true else { throw Failure.integrity }
            if values.isRegularFile == true {
                let base = directory.resolvingSymlinksInPath().standardizedFileURL.path
                let candidate = file.resolvingSymlinksInPath().standardizedFileURL.path
                guard candidate.hasPrefix(base + "/") else { throw Failure.integrity }
                actual.insert(String(candidate.dropFirst(base.count + 1)))
            }
        }
        guard actual == expected else { throw Failure.integrity }
        for file in manifest.files {
            let url = directory.appendingPathComponent(file.path)
            let attributes = try fm.attributesOfItem(atPath: url.path)
            guard (attributes[.referenceCount] as? NSNumber)?.intValue == 1, (attributes[.size] as? NSNumber)?.int64Value == file.bytes else { throw Failure.integrity }
            guard digest(try Data(contentsOf: url, options: .mappedIfSafe)) == file.sha256 else { throw Failure.integrity }
        }
        #if !FXFG_INTERNAL_ACCEPTANCE
        if manifest.fxVersion == "1.12.1" && ["0.1.0-beta.1", "0.1.0-beta.2"].contains(manifest.version) {
            let current = manifest.version == "0.1.0-beta.2"
            let bytes = try Data(contentsOf: directory.appendingPathComponent("Compatible/release.json"))
            guard digest(bytes) == (current ? releaseLockSHA256 : beta10LockSHA256) else { throw Failure.integrity }
            let lock = try JSONDecoder().decode(ReleaseLock.self, from: bytes)
            guard lock.profile == "tail1121", lock.intent == manifest.releaseIntent,
                  lock.compatibleVersion == (current ? "0.3.3-beta.2" : "0.3.3-beta.1"),
                  lock.appVersion == (current ? "1.6.1-beta.11" : "1.6.1-beta.10"),
                  lock.appBuild == (current ? "2026122801" : "2026122701"),
                  lock.componentVersion == manifest.version, lock.fxVersion == manifest.fxVersion,
                  lock.fxBuild == manifest.fxBuild, lock.fxGitCommit == manifest.fxGitCommit,
                  lock.officialWMTRSHA256 == manifest.officialWMTRSHA256,
                  Set(compatibleInputs).isSubset(of: Set(lock.pins.keys)),
                  lock.pins.allSatisfy({ path, pin in manifest.files.contains { $0.path == path && $0.sha256 == pin } })
            else { throw Failure.integrity }
        }
        #endif
        if manifest.guestRuntime != nil {
            guard let file = manifest.files.first(where: { $0.path == guestDeploymentManifest }),
                  (1...16_384).contains(file.bytes) else { throw Failure.integrity }
            _ = try decodeGuestDeployment(Data(contentsOf: directory.appendingPathComponent(guestDeploymentManifest)),
                                          manifest: manifest)
        }
    }


}


extension FXFGComponent {
    struct Trust: Sendable { let key: Data; let channel: String; var minimumRevision: Int = 0 }
    struct SignedFeed: Codable, Sendable { let bytes, signature: Data }
    struct VerifiedBundle {
        let signed: SignedFeed
        let manifest: Manifest
        let payload: URL
        let receiptSHA256: String
    }
    /// Runtime and packaging use the same trust, exact receipt and immutable tree.
    /// The bundle supplies bytes, never its own trusted key.
    static func verifyBundledReceipt(at directory: URL, trust: Trust, now: Date = Date()) throws -> VerifiedBundle {
        let fm = FileManager.default
        let directory = directory.standardizedFileURL
        let receipt = directory.appendingPathComponent("receipt.json")
        let payload = directory.appendingPathComponent("payload", isDirectory: true)
        guard directory.resolvingSymlinksInPath().path == directory.path,
              try Set(fm.contentsOfDirectory(atPath: directory.path)) == ["receipt.json", "payload"],
              receipt.resolvingSymlinksInPath().path == receipt.path,
              payload.resolvingSymlinksInPath().path == payload.path else { throw Failure.integrity }
        let attributes = try fm.attributesOfItem(atPath: receipt.path)
        let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              (1...(2 * 1024 * 1024)).contains(size),
              try fm.attributesOfItem(atPath: payload.path)[.type] as? FileAttributeType == .typeDirectory
              else { throw Failure.integrity }
        let raw = try Data(contentsOf: receipt)
        guard raw.count == size else { throw Failure.integrity }
        let signed = try JSONDecoder().decode(SignedFeed.self, from: raw)
        let feed = try verifiedFeed(signed.bytes, signature: signed.signature, publicKey: trust.key,
                                     channel: trust.channel, minimumRevision: 0, now: now)
        guard let manifest = feed.component else { throw Failure.incompatible }
        guard !feed.revoked.contains(manifest.version) else { throw Failure.revoked }
        try verifyTree(payload, manifest: manifest)
        return .init(signed: signed, manifest: manifest, payload: payload, receiptSHA256: digest(raw))
    }
    // Keep launch secrets only in this process. A new reservation supersedes
    // the previous one for the same FX/disk, never another running instance.
    final class SessionKeys: @unchecked Sendable {
        private struct Scope: Hashable { let fx, disk: String }
        private let lock = NSLock()
        private var values: [Scope: (token: String, digest: String, key: String)] = [:]
        func bind(_ key: String, to lease: Lease, digest: String) {
            lock.withLock {
                values[Scope(fx: lease.fxPath, disk: lease.diskIdentity)] = (lease.token, digest, key)
            }
        }
        func key(for lease: Lease, digest: String) -> String? {
            lock.withLock {
                guard let entry = values[Scope(fx: lease.fxPath, disk: lease.diskIdentity)],
                      entry.token == lease.token, entry.digest == digest else { return nil }
                return entry.key
            }
        }
    }
    struct Lease: Codable, Sendable, Equatable {
        let token, version, fxPath, diskIdentity, controlPath: String
        var supervisorPID: Int32?
        var workerPID: Int32? = nil
        var workerStart: String? = nil
        var supervisorStart: String? = nil
        var libraryPath: String? = nil
        var protonMode: String? = nil
        let created: Date
    }
    struct RuntimeStatus: Decodable, Sendable {
        let schema, worker_pid: Int
        let worker_nonce: String
        let updated_at: Double
        let requested, supported, targetAdmitted: Bool
        let active: Int
        let vendorABI, vendorSlots: Int?
        let ringObserved, imagePresented: Bool
        let imageCount: UInt64
        var dispatchReady: Bool { vendorABI == 1 && vendorSlots == 147 }
        var generationPresented: Bool {
            dispatchReady && ringObserved && imagePresented && imageCount > 0 && supported &&
                requested && targetAdmitted && active == 1 && state == "image_approximation_generation"
        }
        let compareMode: Int?
        var quality: Bool? {
            switch compareMode {
            case 0: false
            case 1: true
            default: nil
            }
        }
        let state: String
        enum CodingKeys: String, CodingKey {
            case schema, worker_pid, worker_nonce, updated_at, requested, supported, active, state
            case vendorABI = "vendor_dispatch_abi", vendorSlots = "vendor_dispatch_slots"
            case ringObserved = "wmtr_ring_observed", imagePresented = "image_presented_in_interval"
            case imageCount = "image_generated_presentations"
            case targetAdmitted = "target_admitted"
            case compareMode = "compare_mode"
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = try c.decode(Int.self, forKey: .schema); worker_pid = try c.decode(Int.self, forKey: .worker_pid)
            worker_nonce = try c.decode(String.self, forKey: .worker_nonce)
            updated_at = try c.decode(Double.self, forKey: .updated_at)
            requested = try c.decode(Bool.self, forKey: .requested); supported = try c.decode(Bool.self, forKey: .supported)
            vendorABI = try c.decodeIfPresent(Int.self, forKey: .vendorABI)
            vendorSlots = try c.decodeIfPresent(Int.self, forKey: .vendorSlots)
            ringObserved = try c.decodeIfPresent(Bool.self, forKey: .ringObserved) ?? false
            imagePresented = try c.decodeIfPresent(Bool.self, forKey: .imagePresented) ?? false
            imageCount = try c.decodeIfPresent(UInt64.self, forKey: .imageCount) ?? 0
            compareMode = try c.decodeIfPresent(Int.self, forKey: .compareMode)
            targetAdmitted = try c.decodeIfPresent(Bool.self, forKey: .targetAdmitted) ?? false
            if let value = try? c.decode(Bool.self, forKey: .active) { active = value ? 1 : 0 }
            else { active = try c.decode(Int.self, forKey: .active) }
            state = try c.decode(String.self, forKey: .state)
        }
    }
    /// One cross-process transaction lock; never held during network I/O.
    final class Store: @unchecked Sendable {
        let root: URL
        let trust: Trust
        let bundled: URL?
        private let fm = FileManager.default
        init(root: URL, trust: Trust, bundled: URL? = nil) throws {
            guard ["beta", "stable"].contains(trust.channel), root.lastPathComponent == trust.channel else { throw Failure.trust }
            self.root = root.standardizedFileURL; self.trust = trust; self.bundled = bundled
            try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try safeDirectory(root)
            try locked { try recover(); try reclaimTransfers() }
        }
        private func safeDirectory(_ url: URL) throws {
            guard url.resolvingSymlinksInPath().standardizedFileURL.path == url.standardizedFileURL.path else { throw Failure.integrity }
            let a = try fm.attributesOfItem(atPath: url.path)
            guard a[.type] as? FileAttributeType == .typeDirectory,
                  (a[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
                  ((a[.posixPermissions] as? NSNumber)?.intValue ?? 0) & 0o022 == 0 else { throw Failure.integrity }
        }
        private func locked<T>(witness: Bool = false, _ body: () throws -> T) throws -> T {
            try safeDirectory(root)
            let fd = open(root.appendingPathComponent("transaction.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw Failure.busy }
            defer { close(fd) }
            // A concurrent dashboard refresh must not end the one-launch reader.
            // Retry only contention, before entering the transaction or reading proof.
            let deadline = ProcessInfo.processInfo.systemUptime + (witness ? 0.2 : 0)
            while flock(fd, LOCK_EX | LOCK_NB) != 0 {
                guard witness, errno == EWOULDBLOCK,
                      ProcessInfo.processInfo.systemUptime < deadline else { throw Failure.busy }
                Thread.sleep(forTimeInterval: 0.005)
            }
            defer { flock(fd, LOCK_UN) }
            return try body()
        }
        private func read<T: Decodable>(_ type: T.Type, _ url: URL) throws -> T {
            let a = try fm.attributesOfItem(atPath: url.path)
            guard a[.type] as? FileAttributeType == .typeRegular,
                  (a[.size] as? NSNumber)?.intValue ?? Int.max <= 2 * 1024 * 1024 else { throw Failure.integrity }
            return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
        }
        private func write<T: Encodable>(_ value: T, _ url: URL) throws {
            let temporary = url.deletingLastPathComponent().appendingPathComponent(".write-" + UUID().uuidString)
            defer { try? fm.removeItem(at: temporary) }
            try JSONEncoder().encode(value).write(to: temporary, options: .withoutOverwriting)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
            let handle = try FileHandle(forWritingTo: temporary)
            do { try handle.synchronize(); try handle.close() }
            catch { try? handle.close(); throw error }
            // No throwing operation after rename: callers can unambiguously
            // distinguish an uncommitted failure from a committed selection.
            guard Darwin.rename(temporary.path, url.path) == 0 else { throw Failure.integrity }
        }
        private func decode(_ signed: SignedFeed, floor: Int = 0, now: Date = Date()) throws -> Feed {
            try verifiedFeed(signed.bytes, signature: signed.signature, publicKey: trust.key,
                             channel: trust.channel, minimumRevision: floor, now: now)
        }
        private var catalogURL: URL { root.appendingPathComponent("catalog.json") }
        private var selectionURL: URL { root.appendingPathComponent("selection.json") }
        private func catalog() throws -> Feed { try decode(read(SignedFeed.self, catalogURL), floor: trust.minimumRevision) }
        private struct Transfer: Codable { let pid: Int32; let name: String }
        private func reclaimTransfers() throws {
            for file in try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                where file.lastPathComponent.hasPrefix(".download-") && file.pathExtension == "json" {
                let name = file.deletingPathExtension().lastPathComponent
                guard UUID(uuidString: String(name.dropFirst(10))) != nil,
                      let record = try? read(Transfer.self, file), record.name == name, record.pid > 1 else { continue }
                if kill(record.pid, 0) == 0 || errno == EPERM { continue }
                let directory = root.appendingPathComponent(name)
                if fm.fileExists(atPath: directory.path) { try safeDirectory(directory); try fm.removeItem(at: directory) }
                try fm.removeItem(at: file)
            }
        }
        private func recover() throws {
            let journal = root.appendingPathComponent("transaction.json")
            guard fm.fileExists(atPath: journal.path) else { return }
            let signed = try read(SignedFeed.self, journal)
            guard let m = try decode(signed, now: .distantPast).component else { throw Failure.trust }
            let selection = try? read(Selection.self, selectionURL)
            let protected = try leases().contains { $0.version == m.version && live($0) }
            if selection?.current != m.version && !protected {
                let dir = try directory(m.version)
                if fm.fileExists(atPath: dir.path) {
                    try verifyTree(dir, manifest: m); try fm.removeItem(at: dir)
                }
                try? fm.removeItem(at: root.appendingPathComponent("receipts").appendingPathComponent(m.version + ".json"))
            }
            try fm.removeItem(at: journal)
        }
        @discardableResult
        func accept(_ signed: SignedFeed) throws -> Feed {
            try locked {
                let previous: SignedFeed?
                do { previous = try read(SignedFeed.self, catalogURL) }
                catch CocoaError.fileReadNoSuchFile { previous = nil }
                // An expired previous index still supplies a signed anti-rollback floor.
                let floor: Int
                if let previous {
                    guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: trust.key),
                          key.isValidSignature(previous.signature, for: previous.bytes) else { throw Failure.trust }
                    floor = try JSONDecoder().decode(Feed.self, from: previous.bytes).revision
                } else { floor = 0 }
                let incoming = try decode(signed, floor: max(floor, trust.minimumRevision))
                if let previous, incoming.revision == floor {
                    guard previous.bytes == signed.bytes else { throw Failure.replay }
                }
                try write(signed, catalogURL)
                return incoming
            }
        }
        private func directory(_ version: String) throws -> URL {
            guard safeVersion(version) else { throw Failure.manifest }
            return root.appendingPathComponent("versions").appendingPathComponent(version)
        }
        private func validated(_ version: String, host: Host) throws -> (URL, Manifest) {
            let current = try catalog()
            guard !current.revoked.contains(version) else { throw Failure.revoked }
            let receipt = try read(SignedFeed.self, root.appendingPathComponent("receipts").appendingPathComponent(version + ".json"))
            let feed = try decode(receipt)
            guard let m = feed.component, m.version == version, compatible(m, host: host) else { throw Failure.incompatible }
            let dir = try directory(version); try verifyTree(dir, manifest: m)
            return (dir, m)
        }
        private func bundledUnlocked(host: Host, seedCatalog: Bool) throws -> (URL, Manifest)? {
            guard let bundled, fm.fileExists(atPath: bundled.appendingPathComponent("receipt.json").path) else { return nil }
            let verified = try verifyBundledReceipt(at: bundled, trust: trust)
            let m = verified.manifest
            #if !FXFG_INTERNAL_ACCEPTANCE
            // Older receipts remain verifiable for rollback and catalog migration only.
            if trust.key == productionPublicKey && (m.version != "0.1.0-beta.2" || m.sourceCommit != tailSource) {
                throw Failure.incompatible
            }
            #endif
            guard compatible(m, host: host) else { return nil }
            if fm.fileExists(atPath: catalogURL.path) {
                let prior = try read(SignedFeed.self, catalogURL)
                let previous = try decode(prior, floor: trust.minimumRevision, now: .distantPast)
                guard !previous.revoked.contains(m.version) else { return nil }
                if trust.key == productionPublicKey {
                    let next = try decode(verified.signed, floor: max(previous.revision, trust.minimumRevision))
                    guard next.revision > previous.revision || prior.bytes == verified.signed.bytes else { throw Failure.replay }
                    if prior.bytes != verified.signed.bytes {
                        guard seedCatalog else { return nil }
                        try write(verified.signed, catalogURL)
                    }
                } else { _ = try catalog() }
            } else {
                guard seedCatalog, try decode(verified.signed).revision >= trust.minimumRevision else { return nil }
                try write(verified.signed, catalogURL)
            }
            return (verified.payload, m)
        }
        private func selectedUnlocked(host: Host) throws -> (URL, Manifest)? {
            if trust.key == productionPublicKey {
                return try bundledUnlocked(host: host, seedCatalog: true)
            }
            let selection = try? read(Selection.self, selectionURL)
            for version in [selection?.current, selection?.previous].compactMap({ $0 }) {
                if let result = try? validated(version, host: host) {
                    if version != selection?.current { try write(Selection(current: version, previous: nil), selectionURL) }
                    return result
                }
            }
            return try bundledUnlocked(host: host, seedCatalog: true)
        }
        // After Guest confirmation retire only the old selector. Preserve its
        // authenticated payload in place for rollback. No active image is moved.
        func retireLegacySelection(host: Host, guest: GuestBootPreparation) throws {
            try locked {
                guard fm.fileExists(atPath: selectionURL.path) else { return }
                guard let (_, m) = try bundledUnlocked(host: host, seedCatalog: false),
                      !guest.fxPath.isEmpty, !guest.diskIdentity.isEmpty,
                      guest.matches(m, fxPath: guest.fxPath, diskIdentity: guest.diskIdentity),
                      !(try leases()).contains(where: live) else { return }
                let selection = try read(Selection.self, selectionURL)
                guard safeVersion(selection.current) else { throw Failure.integrity }
                let receipts = root.appendingPathComponent("receipts")
                try safeDirectory(receipts)
                let receipt = receipts.appendingPathComponent(selection.current + ".json")
                let old = try decode(read(SignedFeed.self, receipt), now: .distantPast)
                guard old.component?.version == selection.current else { throw Failure.trust }
                let archive = root.appendingPathComponent("rollback-" + digest(try Data(contentsOf: selectionURL)) + ".json")
                if fm.fileExists(atPath: archive.path) {
                    let saved = try read(Selection.self, archive)
                    guard saved.current == selection.current, saved.previous == selection.previous else { throw Failure.integrity }
                    try fm.removeItem(at: selectionURL)
                } else {
                    try fm.moveItem(at: selectionURL, to: archive)
                }
            }
        }
        func selected(host: Host) throws -> (URL, Manifest)? { try locked { try selectedUnlocked(host: host) } }
        func reserveSelected(host: Host, fxPath: String, diskIdentity: String, control: URL,
                             guest: GuestBootPreparation? = nil) throws -> (URL, Manifest, Lease)? {
            try locked {
                let production = productionPublicKey == trust.key
                // A ready, correctly signed Host is never permission to replace
                // the vendor WMTR if Guest preparation failed or is missing.
                if production && guest == nil { return nil }
                guard let (dir, m) = try selectedUnlocked(host: host) else { return nil }
                if production && guest?.matches(m, fxPath: fxPath, diskIdentity: diskIdentity) != true { return nil }
                var lease = Lease(token: UUID().uuidString, version: m.version, fxPath: fxPath,
                                  diskIdentity: diskIdentity, controlPath: control.path, supervisorPID: nil, created: Date())
                lease.libraryPath = dir.appendingPathComponent("libwmtr_host.dylib").path
                lease.protonMode = m.protonMode
                var all = try leases().filter(live); all.append(lease)
                try write(all, root.appendingPathComponent("leases.json")); return (dir, m, lease)
            }
        }
        func compatibleVersion(_ version: String, libraryPath: String, host: Host) throws -> Bool {
            try locked {
                if trust.key != productionPublicKey, let installed = try? validated(version, host: host),
                   installed.0.appendingPathComponent("libwmtr_host.dylib").path == libraryPath { return true }
                guard let bundled = try bundledUnlocked(host: host, seedCatalog: false),
                      bundled.1.version == version else { return false }
                return bundled.0.appendingPathComponent("libwmtr_host.dylib").path == libraryPath
            }
        }
        #if FXFG_LEGACY_FIXTURES
        // Historical cache/rollback fixtures inject bytes, never a network provider.
        func installedVersion() throws -> String? {
            try locked {
                guard let selected = try? read(Selection.self, selectionURL),
                      !(try catalog()).revoked.contains(selected.current) else { return nil }
                let signed = try read(SignedFeed.self, root.appendingPathComponent("receipts").appendingPathComponent(selected.current + ".json"))
                guard let m = try decode(signed).component, m.version == selected.current else { throw Failure.integrity }
                try verifyTree(directory(m.version), manifest: m); return m.version
            }
        }
        // The immutable canonical component endpoint must answer directly.
        // Signed hashes do not authorize even a transient request elsewhere.
        final class NoRedirect: NSObject, URLSessionTaskDelegate {
            func urlSession(_ session: URLSession, task: URLSessionTask,
                            willPerformHTTPRedirection response: HTTPURLResponse,
                            newRequest request: URLRequest) async -> URLRequest? { nil }
        }
        static func trustedDownloadURL(_ url: URL) -> Bool {
            url.scheme == "https" && url.user == nil && url.password == nil &&
                (url.port == nil || url.port == 443) && url.fragment == nil &&
                ["github.com", "raw.githubusercontent.com", "objects.githubusercontent.com"].contains(url.host ?? "")
        }
        typealias Fetch = @Sendable (URL, Int64) async throws -> Data
        private func requireCurrent(_ signed: SignedFeed) throws {
            let current = try read(SignedFeed.self, catalogURL)
            guard current.bytes == signed.bytes else { throw Failure.replay }
            _ = try decode(current, floor: trust.minimumRevision)
        }
        /// Download a complete immutable package before touching selection. All payload
        /// bytes are authorized by the signed inventory; no ZIP/external extractor is run.
        func downloadAndInstall(_ signed: SignedFeed, host: Host, fetch: Fetch,
                                beforeActivation: @Sendable () throws -> Void = {}) async throws {
            let feed = try decode(signed)
            guard let m = feed.component, compatible(m, host: host), !feed.revoked.contains(m.version),
                  let base = m.payloadBaseURL, base.scheme == "https",
                  m.files.reduce(Int64(0), { $0 + $1.bytes }) <= 512 * 1024 * 1024 else { throw Failure.incompatible }
            let reused = try locked { () -> Bool in
                try recover()
                try requireCurrent(signed)
                let destination = try directory(m.version)
                guard fm.fileExists(atPath: destination.path) else { return false }
                let receipt = root.appendingPathComponent("receipts").appendingPathComponent(m.version + ".json")
                let prior = try decode(read(SignedFeed.self, receipt), now: .distantPast).component
                let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
                guard let prior, try encoder.encode(prior) == encoder.encode(m) else { throw Failure.integrity }
                try verifyTree(destination, manifest: m)
                let old = try? read(Selection.self, selectionURL)
                try write(signed, receipt)
                try write(Selection(current: m.version, previous: old?.current == m.version ? old?.previous : old?.current), selectionURL)
                return true
            }
            if reused { return }
            let staging = root.appendingPathComponent(".download-" + UUID().uuidString)
            let transfer = staging.appendingPathExtension("json")
            try locked {
                try write(Transfer(pid: getpid(), name: staging.lastPathComponent), transfer)
                try fm.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            }
            defer { try? fm.removeItem(at: staging); try? fm.removeItem(at: transfer) }
            for file in m.files {
                let data = try await fetch(base.appendingPathComponent(file.path), file.bytes)
                guard data.count == file.bytes, digest(data) == file.sha256 else { throw Failure.integrity }
                let target = staging.appendingPathComponent(file.path)
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: target, options: .atomic)
            }
            try verifyTree(staging, manifest: m)
            try Task.checkCancellation()
            try locked {
                try recover()
                try requireCurrent(signed)
                let versions = root.appendingPathComponent("versions"), receipts = root.appendingPathComponent("receipts")
                for dir in [versions, receipts] {
                    try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); try safeDirectory(dir)
                }
                let destination = try directory(m.version)
                guard !fm.fileExists(atPath: destination.path) else { throw Failure.busy }
                let old = try? read(Selection.self, selectionURL)
                // Moving a same-volume staging tree is atomic; pointer is the commit point.
                try write(signed, root.appendingPathComponent("transaction.json"))
                try fm.moveItem(at: staging, to: destination)
                do {
                    try write(signed, receipts.appendingPathComponent(m.version + ".json"))
                    try beforeActivation() // isolated interruption fixture, no production hook
                    try write(Selection(current: m.version, previous: old?.current), selectionURL)
                    try? fm.removeItem(at: root.appendingPathComponent("transaction.json"))
                } catch {
                    try? fm.removeItem(at: destination)
                    try? fm.removeItem(at: receipts.appendingPathComponent(m.version + ".json"))
                    try? fm.removeItem(at: root.appendingPathComponent("transaction.json"))
                    throw error
                }
            }
        }
        #endif

        private func leases() throws -> [Lease] {
            let path = root.appendingPathComponent("leases.json")
            guard fm.fileExists(atPath: path.path) else { return [] }
            return try read([Lease].self, path)
        }
        private func live(_ lease: Lease) -> Bool {
            if let worker = lease.workerPID, kill(worker, 0) == 0 || errno == EPERM { return true }
            if let pid = lease.supervisorPID { return kill(pid, 0) == 0 || errno == EPERM }
            // Pending launch: never remove its version during process creation.
            return true // Unknown launch outcome is protected until a verified reattachment/idle reconciliation.
        }
        func reserve(version: String, fxPath: String, diskIdentity: String, control: URL) throws -> Lease {
            try locked {
                _ = try directory(version)
                let lease = Lease(token: UUID().uuidString, version: version, fxPath: fxPath,
                                  diskIdentity: diskIdentity, controlPath: control.path, supervisorPID: nil, created: Date())
                var all = try leases().filter(live); all.append(lease)
                try write(all, root.appendingPathComponent("leases.json")); return lease
            }
        }
        func attach(_ token: String, pid: Int32, lifetime: String? = nil, worker: Int32? = nil, workerLifetime: String? = nil) throws {
            try locked {
                guard pid > 1, kill(pid, 0) == 0 else { throw Failure.busy }
                var all = try leases(); guard let i = all.firstIndex(where: { $0.token == token }) else { throw Failure.busy }
                all[i].supervisorPID = pid; all[i].supervisorStart = lifetime; all[i].workerPID = worker ?? pid; all[i].workerStart = workerLifetime; try write(all, root.appendingPathComponent("leases.json"))
            }
        }
        func active(fxPath: String, diskIdentity: String, witness: Bool = false) throws -> Lease? {
            try locked(witness: witness) {
                let matching = try leases().filter { live($0) && $0.fxPath == fxPath && $0.diskIdentity == diskIdentity }
                guard matching.count <= 1 else { throw Failure.busy }; return matching.first
            }
        }
        /// Caller has just proved this exact FX/image idle under its launch lock.
        func retireIdle(fxPath: String, diskIdentity: String) throws {
            try locked {
                let all = try leases().filter { $0.fxPath != fxPath || $0.diskIdentity != diskIdentity }
                try write(all, root.appendingPathComponent("leases.json"))
            }
        }
        func cleanup() throws {
            try locked {
                try reclaimTransfers()
                let all = try leases().filter(live)
                try write(all, root.appendingPathComponent("leases.json"))
                guard let selection = try? read(Selection.self, selectionURL) else { return }
                let keep = Set(([selection.current, selection.previous].compactMap { $0 }) + all.map(\.version))
                let receipts = root.appendingPathComponent("receipts")
                guard fm.fileExists(atPath: receipts.path) else { return }; try safeDirectory(receipts)
                for file in try fm.contentsOfDirectory(at: receipts, includingPropertiesForKeys: nil) where file.pathExtension == "json" {
                    let version = file.deletingPathExtension().lastPathComponent
                    guard safeVersion(version), !keep.contains(version),
                          let signed = try? read(SignedFeed.self, file), (try? decode(signed, now: .distantPast)) != nil else { continue }
                    let dir = try directory(version)
                    try safeDirectory(dir) // only authenticated managed directories; bundle is never here
                    guard let m = try decode(signed, now: .distantPast).component else { continue }
                    try verifyTree(dir, manifest: m)
                    try fm.removeItem(at: dir); try fm.removeItem(at: file)
                }
            }
        }
        func isRevoked(_ version: String) throws -> Bool { try catalog().revoked.contains(version) }
        // Steam may be ready before WMTR publishes the first atomic snapshot.
        // Only absence is transient. Never retry a rejected or malformed status.
        func awaitFirstStatus(_ lease: Lease, retry: () throws -> Bool) throws {
            while true {
                do { _ = try status(lease); return }
                catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                    guard try retry() else { throw error }
                }
            }
        }
        func status(_ lease: Lease) throws -> RuntimeStatus {
            let dir = URL(fileURLWithPath: lease.controlPath, isDirectory: true); try safeDirectory(dir)
            let status = try read(RuntimeStatus.self, dir.appendingPathComponent("status.json"))
            guard status.schema == 1, status.worker_pid > 1, status.worker_pid <= Int(Int32.max),
                  UUID(uuidString: status.worker_nonce) != nil,
                  abs(Date().timeIntervalSince1970-status.updated_at) < 3 else { throw Failure.busy }
            return status
        }
        private struct Witness: Decodable {
            let schema, pid, start, xid, hwnd, sequence: Int
            let boot, sha256, tag: String
        }
        private struct LiveProof: Decodable {
            let pid, start: Int
            let proof: Witness
        }
        enum Refusal: String, Error {
            case late, empty, malformed, schema, boot, deployment, process, window, host, stale, batch, hwnd, foreground, tag, extent
        }
        private struct Snapshot: Decodable {
            struct Layer: Decodable {
                let layer, hwnd, drawable_width, drawable_height: Int
                let visible, foreground: Bool
                let session_attach_tag: String
            }
            struct Batch: Decodable {
                let sequence, loss: Int
                let layers: [Layer]
            }
            let wmtr_session_receipts: Batch
            let worker_nonce: String
            let worker_pid, schema: Int
            let supported: Bool
            let updated_at: Double
        }
        private struct Claim: Encodable {
            let schema = 1
            let worker_pid, layer, receipt_sequence: Int
            let worker_nonce, session_attach_tag: String
        }
        func admitGuestWitness(_ bytes: Data, lease: Lease, status: RuntimeStatus,
                               boot: String, digest: String) throws {
            try locked(witness: true) {
                guard try leases().contains(lease), let pid = lease.workerPID, pid > 1,
                      Int(pid) == status.worker_pid, kill(pid, 0) == 0,
                      let supervisor = lease.supervisorPID, supervisor > 1, kill(supervisor, 0) == 0
                else { throw Failure.busy }
                let dir = URL(fileURLWithPath: lease.controlPath, isDirectory: true)
                try safeDirectory(dir)
                let target = dir.appendingPathComponent("target.json")
                func refuse(_ reason: Refusal) throws -> Never {
                    _ = Darwin.unlink(target.path)
                    throw reason
                }
                guard let snap = try? read(Snapshot.self, dir.appendingPathComponent("status.json")),
                      snap.worker_nonce == status.worker_nonce, snap.worker_pid == status.worker_pid,
                      UUID(uuidString: snap.worker_nonce) != nil,
                      snap.schema == 1, snap.supported, status.supported else { try refuse(.host) }
                let batch = snap.wmtr_session_receipts
                let now = Date().timeIntervalSince1970
                guard abs(now - snap.updated_at) < 1, abs(now - status.updated_at) < 3 else { try refuse(.stale) }
                guard !bytes.isEmpty else { try refuse(.late) }
                guard bytes != Data("{}".utf8) else { try refuse(.empty) }
                guard bytes.count <= 2048, let live = try? JSONDecoder().decode(LiveProof.self, from: bytes)
                else { try refuse(.malformed) }
                let w = live.proof
                guard w.schema == 1 else { try refuse(.schema) }
                guard w.boot == boot, UUID(uuidString: boot) != nil else { try refuse(.boot) }
                guard w.sha256 == digest else { try refuse(.deployment) }
                guard w.pid > 1, w.start > 0, live.pid == w.pid, live.start == w.start else { try refuse(.process) }
                guard w.xid > 0, w.hwnd > 0, w.sequence > 0 else { try refuse(.window) }
                guard batch.sequence > 1, batch.loss == 0, batch.layers.count == 1,
                      let layer = batch.layers.first, layer.layer > 0 else { try refuse(.batch) }
                guard layer.hwnd == w.hwnd else { try refuse(.hwnd) }
                guard layer.visible, layer.foreground else { try refuse(.foreground) }
                guard w.tag.utf8.count == 64, w.tag.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
                      layer.session_attach_tag == w.tag else { try refuse(.tag) }
                guard layer.drawable_width == 1920, layer.drawable_height == 1080 else { try refuse(.extent) }
                try write(Claim(worker_pid: snap.worker_pid, layer: layer.layer, receipt_sequence: batch.sequence,
                                worker_nonce: snap.worker_nonce, session_attach_tag: w.tag), target)
            }
        }
        // The App records intent separately from the worker's enable bit. A fresh
        // foreground witness is always required before a deferred ON can commit.
        func wantsAdmission(_ lease: Lease, nonce: String) throws -> Bool {
            let dir = URL(fileURLWithPath: lease.controlPath, isDirectory: true)
            try safeDirectory(dir)
            return try read(String.self, dir.appendingPathComponent("intent.json")) == nonce
        }
        func stopWitness(_ lease: Lease, nonce: String) throws {
            try locked(witness: true) {
                // EOF can coincide with stale worker status. OFF only: the lease
                // and worker nonce must still match, but freshness is not required.
                guard try leases().contains(lease) else { throw Failure.busy }
                let dir = URL(fileURLWithPath: lease.controlPath, isDirectory: true)
                try safeDirectory(dir)
                let s = try read(RuntimeStatus.self, dir.appendingPathComponent("status.json"))
                guard s.worker_nonce == nonce, s.worker_pid == lease.workerPID.map(Int.init) else { throw Failure.busy }
                try Data("0\n".utf8).write(to: dir.appendingPathComponent("enabled"), options: .atomic)
                _ = Darwin.unlink(dir.appendingPathComponent("target.json").path)
            }
        }
        enum Origin { case direct, deferred, monitor, bootstrap }
        func control(_ lease: Lease, observed: RuntimeStatus, enabled: Bool,
                     origin: Origin = .direct, quality: Bool? = nil) throws -> RuntimeStatus {
            try locked {
                guard let liveLease = try leases().first(where: { $0.token == lease.token }),
                      liveLease.version == lease.version, liveLease.controlPath == lease.controlPath,
                      liveLease.fxPath == lease.fxPath, liveLease.diskIdentity == lease.diskIdentity,
                      liveLease.libraryPath == lease.libraryPath, liveLease.protonMode == lease.protonMode,
                      liveLease.supervisorPID == lease.supervisorPID, liveLease.supervisorStart == lease.supervisorStart,
                      liveLease.workerPID == lease.workerPID, liveLease.workerStart == lease.workerStart else { throw Failure.busy }
                if enabled, try catalog().revoked.contains(liveLease.version) { throw Failure.revoked }
                let status = try self.status(liveLease)
                guard status.worker_pid == observed.worker_pid, status.worker_nonce == observed.worker_nonce,
                      let worker = liveLease.workerPID, worker == Int32(status.worker_pid), kill(worker, 0) == 0,
                      let supervisor = liveLease.supervisorPID, kill(supervisor, 0) == 0 else { throw Failure.busy }
                let intent = URL(fileURLWithPath: liveLease.controlPath).appendingPathComponent("intent.json")
                // The host snapshots quality only on an OFF -> ON transition.
                // Never change a live pipeline or let the monitor override the user's choice.
                if enabled, let quality {
                    guard origin == .direct || origin == .deferred,
                          status.targetAdmitted || origin == .deferred,
                          status.quality != nil, !status.requested || status.quality == quality else { throw Failure.busy }
                    try Data((quality ? "1\n" : "0\n").utf8)
                        .write(to: intent.deletingLastPathComponent().appendingPathComponent("quality"), options: .atomic)
                }
                if origin == .bootstrap {
                    guard enabled, !status.targetAdmitted else { throw Failure.busy }
                    if !fm.fileExists(atPath: intent.path) { try write(status.worker_nonce, intent) }
                    return status
                } else if origin == .monitor {
                    // Re-read under the same lock as OFF. Never overwrite the user's choice.
                    if enabled { guard try wantsAdmission(liveLease, nonce: status.worker_nonce) else { throw Failure.busy } }
                } else if enabled && origin == .deferred && !status.targetAdmitted {
                    try write(status.worker_nonce, intent)
                    return status
                }
                guard !enabled || status.targetAdmitted else { throw Failure.busy }
                if origin != .monitor { try write(enabled ? status.worker_nonce : "", intent) }
                // The Core caller proves the executable, ancestry and mapped component.
                // Compare that exact incarnation again under the lease/revocation lock.
                let dir = URL(fileURLWithPath: liveLease.controlPath, isDirectory: true)
                try Data((enabled ? "1\n" : "0\n").utf8)
                    .write(to: dir.appendingPathComponent("enabled"), options: .atomic)
                return status
            }
        }
    }
}

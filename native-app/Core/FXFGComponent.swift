import Foundation
import CryptoKit
import Darwin
import Security

/// A single in-bundle version of Proton-FX. The launcher's signed distribution
/// supplies the inventory. Guest state and previous installs are not sources.
enum FXFGComponent {
    static let bundledVersion = "0.1.0-beta.5"

    /// FX owns its live setting and presenter on the new host. A saved Beta.15
    /// preference is meaningful only for the old, qualified renderer.
    enum Backend: Equatable, Sendable {
        case unavailable, legacy, official

        static func select(version: String?, beta: Bool) -> Self {
            guard beta else { return .unavailable }
            switch version {
            case "1.12.1": return .legacy
            case "1.14.0": return .official
            default: return .unavailable
            }
        }

        func requestsLegacy(_ saved: Bool) -> Bool { self == .legacy && saved }
    }

    enum Failure: Error { case manifest, incompatible, integrity, busy }
    struct File: Codable, Sendable { let path, sha256: String; let bytes: Int64 }
    struct RenderExtent: Codable, Equatable, Sendable {
        let width, height: Int
        static let beta1080p = Self(width: 1920, height: 1080)
    }
    /// This receipt describes the exact Guest counterpart of the bundled Host
    /// release. It does not attest that any currently running VM loaded it.
    struct GuestRuntime: Codable, Sendable {
        let schema, windowProtocol, wineMetalSlots: Int
        let componentVersion, baseTool, wineMetalPESHA256, wineMetalELFSHA256: String
        let deploymentManifestSHA256: String

        // The VT kernels changed on the host only. The Guest still installs the
        // exact Compatible beta.2 receipt, even when the host lease is newer.
        var matchesBundledGuest: Bool {
            componentVersion == "0.1.0-beta.2" &&
            deploymentManifestSHA256 == "38f824aa5da6aa0992ab72e138117db48461ce8ee8038e74696662f27e5760d5"
        }
    }
    struct Manifest: Codable, Sendable {
        let schema: Int
        let version, channel, sourceCommit, fxVersion, fxBuild, fxGitCommit, officialWMTRSHA256: String
        let wmtrABI: Int
        let minimumMacOS, architecture, protonMode, graphicsMode: String
        let controlSchema: Int
        let files: [File]
        var renderExtent: RenderExtent? = nil
        var guestRuntime: GuestRuntime? = nil
    }
    struct GuestBootPreparation: Equatable, Sendable, Codable {
        let fxPath, diskIdentity, baseTool, version, deploymentSHA256: String
        let deployedFiles: [String: String]

        func matches(_ manifest: Manifest, fxPath: String, diskIdentity: String) -> Bool {
            guard self.fxPath == fxPath, self.diskIdentity == diskIdentity,
                  version == manifest.version, version == bundledVersion,
                  let guest = manifest.guestRuntime, guest.matchesBundledGuest, guest.baseTool == baseTool,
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
    static func dataRoot(applicationSupport: URL, bundleID: String, channel: String) throws -> URL {
        guard ["beta", "stable"].contains(channel), !bundleID.isEmpty,
              !bundleID.contains("/"), !bundleID.contains("\\") else { throw Failure.manifest }
        return applicationSupport.appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("FXFG", isDirectory: true).appendingPathComponent(channel, isDirectory: true)
    }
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
    /// The bundled inventory binds the files handed to the Guest installer, not a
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
              manifest.version == bundledVersion, guest.matchesBundledGuest, guest.baseTool == manifest.protonMode,
              guest.baseTool.range(of: #"^[a-z0-9][a-z0-9.-]{0,95}$"#, options: .regularExpression) != nil,
              [guest.wineMetalPESHA256, guest.wineMetalELFSHA256, guest.deploymentManifestSHA256].allSatisfy({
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

    struct PlainHost: Decodable, Sendable {
        let fxVersion, fxBuild, fxGitCommit, officialWMTRSHA256, layerSHA256: String

        func matches(_ host: Host, layer: String) -> Bool {
            fxVersion == "1.14.0" && fxVersion == host.fxVersion && fxBuild == host.fxBuild
            && fxGitCommit == host.fxGitCommit && officialWMTRSHA256 == host.officialWMTRSHA256
            && layerSHA256 == layer && host.architecture == "arm64" && host.graphicsMode == "dx11-dxmt"
            && host.protonMode == "proton-fx-compatible-reclaim"
        }
    }

    struct ReleaseLock: Decodable, Sendable {
        let plainHost: PlainHost?
        let inventory: String?
        let schema: Int
        let profile, componentVersion, compatibleVersion: String
        let appVersion, appBuild, fxVersion, fxBuild, fxGitCommit, officialWMTRSHA256: String
        let pins: [String: String]
    }

    struct VerifiedBundle: Sendable {
        let manifest: Manifest
        let payload: URL
        let manifestSHA256: String
        let release: ReleaseLock
    }

    /// Only this small binding comes from the app resources, outside the
    /// payload. There is no endpoint, catalogue, key or trust override.
    struct Binding: Decodable, Sendable {
        struct Source: Decodable, Sendable { let repository, commit: String }
        // The signed launcher names both the exact consumer and the build
        // recorded inside the immutable upstream package.
        struct Launcher: Decodable, Sendable {
            let version, build, payloadVersion, payloadBuild: String
        }
        let schema: Int
        let availability, manifestSHA256: String
        let reviewedSource: Source
        let launcherBinding: Launcher
        func matches(_ bundle: VerifiedBundle, version: String, build: String) -> Bool {
            schema == 1 && availability == "ready" &&
            reviewedSource.repository == "https://github.com/LSJOP/Proton-FX" &&
            reviewedSource.commit == bundle.manifest.sourceCommit &&
            manifestSHA256 == bundle.manifestSHA256 &&
            version == launcherBinding.version && build == launcherBinding.build &&
            bundle.release.appVersion == launcherBinding.payloadVersion &&
            bundle.release.appBuild == launcherBinding.payloadBuild
        }
    }

    // Check the platform seal of the running application once, only when using
    // its embedded tool. The signed Beta updater separately authenticates ZIPs.
    private static let appBinding: Binding? = {
        let app = Bundle.main
        guard app.bundleIdentifier == "com.lsjop.helldivers2fx.native.phase1.beta",
              app.object(forInfoDictionaryKey: "HD2UpdateChannel") as? String == "beta",
              let file = app.url(forResource: "metalfx-component-status-v1", withExtension: "json"),
              let bytes = try? regular(file, limit: 65536),
              let binding = try? JSONDecoder().decode(Binding.self, from: bytes),
              binding.availability == "ready" else { return nil }
        var running: SecCode?
        var installed: SecStaticCode?
        guard SecCodeCopySelf([], &running) == errSecSuccess, let running,
              SecCodeCopyStaticCode(running, [], &installed) == errSecSuccess, let installed,
              SecStaticCodeCheckValidity(installed, [], nil) == errSecSuccess else { return nil }
        return binding
    }()

    private static func regular(_ url: URL, limit: Int) throws -> Data {
        let a = try FileManager.default.attributesOfItem(atPath: url.path)
        guard url.standardizedFileURL.path == url.resolvingSymlinksInPath().path,
              a[.type] as? FileAttributeType == .typeRegular, (a[.referenceCount] as? NSNumber)?.intValue == 1,
              let count = (a[.size] as? NSNumber)?.intValue, (1...limit).contains(count) else { throw Failure.integrity }
        let data = try Data(contentsOf: url)
        guard data.count == count else { throw Failure.integrity }
        return data
    }

    static let workerProfile = ["PROTON_FX_BETA10=tail1121", "PROTON_FX_FXFG_BOOTSTRAP=1"]

    static func verifyBundle(at directory: URL) throws -> VerifiedBundle {
        guard directory.standardizedFileURL.path == directory.resolvingSymlinksInPath().path,
              Set(try FileManager.default.contentsOfDirectory(atPath: directory.path)) == ["manifest.json", "payload"]
              else { throw Failure.integrity }
        let raw = try regular(directory.appendingPathComponent("manifest.json"), limit: 256 * 1024)
        let m = try JSONDecoder().decode(Manifest.self, from: raw)
        guard (1...128).contains(m.files.count) else { throw Failure.manifest }
        let expected = Set(m.files.map(\.path))
        guard m.schema == 1, m.channel == "beta", safeVersion(m.version),
              m.controlSchema == 1, m.architecture == "arm64", m.renderExtent == .beta1080p,
              m.fxVersion == "1.12.1", m.fxBuild == m.fxVersion, m.fxGitCommit == "b131bc3aa9",
              m.sourceCommit.range(of: "^[0-9a-f]{40}$", options: .regularExpression) != nil,
              m.officialWMTRSHA256.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
              m.wmtrABI == 1, m.protonMode == "proton-fx-compatible-reclaim", m.graphicsMode == "dx11-dxmt",
              m.minimumMacOS.range(of: #"^[0-9]+\.[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil,
              m.minimumMacOS.compare("26.0", options: .numeric) != .orderedAscending,
              expected.count == m.files.count,
              m.files.allSatisfy({ safePath($0.path) && (1...268435456).contains($0.bytes)
                   && $0.sha256.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil }),
              Set(["libwmtr_host.dylib", "FXFGInputs.metallib", "Guest/dispatch.pyz", "Compatible/release.json"])
                  .isSubset(of: expected) else { throw Failure.manifest }
        let directory = directory.appendingPathComponent("payload")
        let manifest = m
        guard directory.resolvingSymlinksInPath().standardizedFileURL.path == directory.standardizedFileURL.path else { throw Failure.integrity }
        let fm = FileManager.default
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
            } else if try file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory != true { throw Failure.integrity }
        }
        guard actual == expected else { throw Failure.integrity }
        for file in manifest.files {
            let url = directory.appendingPathComponent(file.path)
            let attributes = try fm.attributesOfItem(atPath: url.path)
            guard (attributes[.referenceCount] as? NSNumber)?.intValue == 1, (attributes[.size] as? NSNumber)?.int64Value == file.bytes else { throw Failure.integrity }
            guard digest(try Data(contentsOf: url, options: .mappedIfSafe)) == file.sha256 else { throw Failure.integrity }
        }
        let releaseBytes = try regular(directory.appendingPathComponent("Compatible/release.json"), limit: 16384)
        let lock = try JSONDecoder().decode(ReleaseLock.self, from: releaseBytes)
        let pinned = m.files.filter { ($0.path.hasPrefix("Guest/") || $0.path.hasPrefix("Compatible/") ||
            ["libwmtr_host.dylib", "FXFGInputs.metallib"].contains($0.path)) && $0.path != "Compatible/release.json" }
        guard lock.schema == 1, lock.profile == "tail1121", lock.compatibleVersion == "0.3.3-beta.2",
              m.version == bundledVersion, lock.componentVersion == m.version,
              lock.fxVersion == m.fxVersion, lock.fxBuild == m.fxBuild,
              lock.fxGitCommit == m.fxGitCommit, lock.officialWMTRSHA256 == m.officialWMTRSHA256,
              Set(compatibleInputs).isSubset(of: Set(lock.pins.keys)), pinned.count == lock.pins.count,
              pinned.allSatisfy({ lock.pins[$0.path] == $0.sha256 }) else { throw Failure.integrity }
        _ = try decodeGuestDeployment(regular(directory.appendingPathComponent(guestDeploymentManifest), limit: 16384), manifest: m)
        return VerifiedBundle(manifest: m, payload: directory, manifestSHA256: digest(raw), release: lock)
    }

    static func installedBundle() throws -> VerifiedBundle? {
        guard let resources = Bundle.main.resourceURL, let binding = appBinding else { return nil }
        let bundle = try verifyBundle(at: resources.appendingPathComponent("FXFG"))
        guard let version = Bundle.main.object(forInfoDictionaryKey: "HD2BetaReleaseVersion") as? String,
              let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              binding.matches(bundle, version: version, build: build) else { throw Failure.integrity }
        return bundle
    }
    static func compatible(_ m: Manifest, host: Host) -> Bool {
        host.metalFXSupported && m.fxVersion == host.fxVersion && m.fxBuild == host.fxBuild
        && m.fxGitCommit == host.fxGitCommit && m.officialWMTRSHA256 == host.officialWMTRSHA256 && m.wmtrABI == host.wmtrABI
        && m.architecture == host.architecture && m.protonMode == host.protonMode && m.graphicsMode == host.graphicsMode
        && host.macOS.compare(m.minimumMacOS, options: .numeric) != .orderedAscending
    }
}


extension FXFGComponent {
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
            // The shipped Objective-C host boxes a logical expression as an integer.
            if let flag = try? c.decode(Bool.self, forKey: .imagePresented) {
                imagePresented = flag
            } else {
                let bit = try c.decodeIfPresent(Int.self, forKey: .imagePresented) ?? 0
                guard bit == 0 || bit == 1 else {
                    throw DecodingError.dataCorruptedError(forKey: .imagePresented, in: c,
                                                           debugDescription: "Invalid presentation flag")
                }
                imagePresented = bit == 1
            }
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
        private let fm = FileManager.default
        init(root: URL) throws {
            guard root.lastPathComponent == "beta" else { throw Failure.manifest }
            self.root = root.standardizedFileURL
            try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try safeDirectory(root)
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

        func selected(host: Host) throws -> (URL, Manifest)? {
            guard let bundle = try installedBundle(), compatible(bundle.manifest, host: host) else { return nil }
            return (bundle.payload, bundle.manifest)
        }
        func reserveSelected(host: Host, fxPath: String, diskIdentity: String, control: URL,
                             guest: GuestBootPreparation) throws -> (URL, Lease)? {
            guard let (dir, m) = try selected(host: host),
                  guest.matches(m, fxPath: fxPath, diskIdentity: diskIdentity) else { return nil }
            return try locked {
                var lease = Lease(token: UUID().uuidString, version: m.version, fxPath: fxPath,
                                  diskIdentity: diskIdentity, controlPath: control.path, supervisorPID: nil, created: Date())
                lease.libraryPath = dir.appendingPathComponent("libwmtr_host.dylib").path
                lease.protonMode = m.protonMode
                var all = try leases().filter(live); all.append(lease)
                try write(all, root.appendingPathComponent("leases.json")); return (dir, lease)
            }
        }

        func compatibleVersion(_ version: String, libraryPath: String, host: Host) throws -> Bool {
            guard let (dir, manifest) = try selected(host: host) else { return false }
            return manifest.version == version && dir.appendingPathComponent("libwmtr_host.dylib").path == libraryPath
        }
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
                // Compare that exact incarnation again under the lease lock.
                let dir = URL(fileURLWithPath: liveLease.controlPath, isDirectory: true)
                try Data((enabled ? "1\n" : "0\n").utf8)
                    .write(to: dir.appendingPathComponent("enabled"), options: .atomic)
                return status
            }
        }
    }
}

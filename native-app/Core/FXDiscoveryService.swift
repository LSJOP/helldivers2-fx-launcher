import Foundation
import Darwin

/// App-bundled launch resources. The modified gvproxy build is redistributed under
/// Apache-2.0 with its license and provenance recorded in THIRD_PARTY_NOTICES.md.
enum LaunchResources {
    static let gvproxySHA256 = "27136dd87a6e8c35c2607077a6303082e577751a9e31ebcaa1bd81c93cc58444"
    static let wrapperSHA256 = "80dca2b7d0b04dae44f46b4b6dc9e2735434fdeaa241925f8061613498911d3d"
    static let fxPublisherRequirement = "anchor apple generic and identifier \"es.fxgam.steamac\" and certificate leaf[subject.OU] = \"V25VKGTW55\""

    static var directory: URL? {
        if let override = ProcessInfo.processInfo.environment["HD2FX_LAUNCH_RESOURCES"], !override.isEmpty {
            let url = URL(fileURLWithPath: override, isDirectory: true)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        guard let resources = Bundle.main.resourceURL else { return nil }
        let url = resources.appendingPathComponent("launch", isDirectory: true)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    static var gvproxyBinary: URL? { directory?.appendingPathComponent("gvproxy-eim") }
    static var wrapper: URL? { directory?.appendingPathComponent("gvproxy-eim-wrapper") }

    struct State: Sendable {
        let state: String
        let actual: String?
        let expected: String
        let path: String?
    }

    static func gvproxyState() -> State {
        guard let binary = gvproxyBinary else { return State(state: "missing", actual: nil, expected: gvproxySHA256, path: nil) }
        let (digest, fileState) = CoreHash.digestFile(binary.deletingLastPathComponent(), relative: "gvproxy-eim", limit: 64 * 1024 * 1024)
        guard let digest else { return State(state: fileState, actual: nil, expected: gvproxySHA256, path: binary.path) }
        guard digest != gvproxySHA256 || FileManager.default.isExecutableFile(atPath: binary.path) else { return State(state: "not_executable", actual: digest, expected: gvproxySHA256, path: binary.path) }
        return State(state: digest == gvproxySHA256 ? "ready" : "hash_mismatch", actual: digest, expected: gvproxySHA256, path: binary.path)
    }

    static func wrapperState() -> State {
        guard let wrapper else { return State(state: "missing", actual: nil, expected: wrapperSHA256, path: nil) }
        let (digest, fileState) = CoreHash.digestFile(wrapper.deletingLastPathComponent(), relative: "gvproxy-eim-wrapper", limit: 64 * 1024)
        guard let digest else { return State(state: fileState, actual: nil, expected: wrapperSHA256, path: wrapper.path) }
        guard digest != wrapperSHA256 || FileManager.default.isExecutableFile(atPath: wrapper.path) else { return State(state: "not_executable", actual: digest, expected: wrapperSHA256, path: wrapper.path) }
        return State(state: digest == wrapperSHA256 ? "ready" : "hash_mismatch", actual: digest, expected: wrapperSHA256, path: wrapper.path)
    }

    static func report() -> [String: JSONValue] {
        let binary = gvproxyState(), wrapper = wrapperState()
        func row(_ name: String, _ value: State, kind: String) -> JSONValue {
            .object(["file": .string(name), "kind": .string(kind), "actual_sha256": value.actual.map { .string($0) } ?? .null,
                     "expected_sha256": .string(value.expected), "state": .string(value.state),
                     "actual_path": value.path.map { .string($0) } ?? .null])
        }
        let rows = [row("gvproxy-eim", binary, kind: "binary"), row("gvproxy-eim-wrapper", wrapper, kind: "wrapper")]
        return ["bundled": .bool(true), "resource_files": .array(rows),
                "archive_files_match": .bool(binary.state == "ready" && wrapper.state == "ready"),
                "legacy_replaced_native": .array([.string("launcher-20261026/steam-cdp.mjs"), .string("tools/check_node.cjs")]),
                "scope": .string("app_bundle_resources_only")]
    }

    static func verifiedForLaunch() throws -> (binary: URL, wrapper: URL) {
        let binary = gvproxyState(), wrapper = wrapperState()
        guard binary.state == "ready" else { throw CoreError("GVPROXY_UNAVAILABLE", ["state": .string(binary.state)]) }
        guard wrapper.state == "ready", let wrapperURL = wrapper.path.map({ URL(fileURLWithPath: $0) }) else {
            throw CoreError("GVPROXY_UNAVAILABLE", ["state": .string(wrapper.state)])
        }
        guard let binaryURL = binary.path.map({ URL(fileURLWithPath: $0) }) else { throw CoreError("GVPROXY_UNAVAILABLE") }
        return (binaryURL, wrapperURL)
    }
}

/// Bounded, metadata-only FX discovery. A candidate is never a launch or gameplay claim.
enum FXDiscoveryService {
    static let officialBundleIdentifier = "es.fxgam.steamac"
    static let localTestBundleIdentifier = "es.fxgam.steamtc"

    static func launchAllowed(_ evidence: [String: JSONValue]) -> Bool {
        ["verified", "local_copy"].contains(evidence["state"]?.text ?? "")
    }

    struct Identity: Sendable {
        let path: String
        let name: String
        let version: String
        let bundleIdentifier: String
        let executable: URL
        let valid: Bool
    }

    static func applicationsDirectories() -> [URL] {
        [URL(fileURLWithPath: "/Applications", isDirectory: true),
         CoreFS.home().appendingPathComponent("Applications", isDirectory: true)]
    }

    static func identity(of raw: String) -> Identity? {
        guard !raw.isEmpty, raw.count <= 4096, !raw.contains("\0") else { return nil }
        let app = URL(fileURLWithPath: raw).standardizedFileURL
        guard app.path.hasPrefix("/"), app.pathExtension.lowercased() == "app" else { return nil }
        if FileManager.default.isSymbolicLink(atPath: app.path) { return nil }
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        let macos = contents.appendingPathComponent("MacOS", isDirectory: true)
        if FileManager.default.isSymbolicLink(atPath: contents.path) || FileManager.default.isSymbolicLink(atPath: macos.path) { return nil }
        let infoURL = contents.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: infoURL, options: .mappedIfSafe), data.count <= CoreLimits.maxSmallFile,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        let entry = plist["CFBundleExecutable"] as? String ?? "steamac-vm"
        guard !entry.isEmpty, !entry.contains("/"), !entry.contains("\0"), entry != ".", entry != ".." else { return nil }
        let executable = macos.appendingPathComponent(entry)
        guard CoreFS.isRegularExecutable(executable) else { return nil }
        let bundleIdentifier = plist["CFBundleIdentifier"] as? String
        let version = (plist["CFBundleShortVersionString"] as? String) ?? "unknown"
        let valid = [officialBundleIdentifier, localTestBundleIdentifier].contains(bundleIdentifier ?? "")
        return Identity(path: app.path, name: app.lastPathComponent,
                        version: valid ? version : "unknown",
                        bundleIdentifier: bundleIdentifier ?? "unknown",
                        executable: executable, valid: valid)
    }

    /// Uses filesystem metadata only. Neither a path, an inode alone nor a
    /// shared GPT GUID identifies a copy. Volume UUID + inode + birth time
    /// survives a same-volume rename, but not cloning/replacing the object.
    private static func fileMetadata(at path: String, kind: mode_t) -> String? {
        guard path.hasPrefix("/"), path.count <= 4096, !path.contains("\0"),
              kind == S_IFDIR || !path.hasSuffix("/") else { return nil }
        // A trailing slash can make even lstat follow the final symlink.
        var item = path
        while item.count > 1, item.hasSuffix("/") { item.removeLast() }
        var info = stat()
        guard lstat(item, &info) == 0, info.st_mode & S_IFMT == kind else { return nil }
        let birth = info.st_birthtimespec
        guard birth.tv_nsec >= 0, birth.tv_nsec < 1_000_000_000 else { return nil }
        // Match Foundation's Date representation exactly. Combining the
        // nanoseconds with a Unix-epoch value first loses bits and would
        // invalidate existing image bindings across this update.
        let reference = Double(birth.tv_sec) - Date.timeIntervalBetween1970AndReferenceDate
        let time = Date(timeIntervalSinceReferenceDate: reference + Double(birth.tv_nsec) / 1_000_000_000)
            .timeIntervalSince1970
        guard time.isFinite, time > 0, time < 100_000_000_000,
              let values = try? URL(fileURLWithPath: item, isDirectory: kind == S_IFDIR)
                .resourceValues(forKeys: [.volumeUUIDStringKey]),
              let volume = values.volumeUUIDString, !volume.isEmpty else { return nil }
        // Reject replacement while reading volume identity. lstat does not
        // open the object or fetch xattrs (unlike attributesOfItem).
        var current = stat()
        guard lstat(item, &current) == 0, current.st_mode & S_IFMT == kind,
              current.st_dev == info.st_dev, current.st_ino == info.st_ino,
              current.st_birthtimespec.tv_sec == birth.tv_sec,
              current.st_birthtimespec.tv_nsec == birth.tv_nsec else { return nil }
        return "\(volume.lowercased()):\(info.st_ino):\(time.bitPattern)"
    }

    static func bundleFileIdentity(at path: String) -> String? {
        fileMetadata(at: path, kind: S_IFDIR)
    }

    static func diskMetadata(at path: String) -> String? {
        fileMetadata(at: path, kind: S_IFREG)
    }

    static func candidate(_ identity: Identity) -> [String: JSONValue] {
        let parent = URL(fileURLWithPath: identity.path).deletingLastPathComponent().path
        let location = parent == "/Applications" ? "/Applications" : parent.hasPrefix(CoreFS.home().path) ? "~/Applications" : parent
        var row: [String: JSONValue] = ["path": .string(identity.path), "name": .string(identity.name),
                "version": .string(identity.version),
                "bundle_identifier": .string(identity.bundleIdentifier),
                "structure": .string(identity.valid ? "metadata_valid" : "unverified"),
                "identity_valid": .bool(identity.valid),
                "local_test_copy": .bool(identity.bundleIdentifier == localTestBundleIdentifier),
                "location": .string(location),
                "launch": .string("unverified"), "eac": .string("unverified"),
                "multiplayer": .string("unverified")]
        if let file = bundleFileIdentity(at: identity.path) { row["file_identity"] = .string(file) }
        if let selected = UserDefaults.standard.persistentDomain(forName: identity.bundleIdentifier)?["diskImage"] as? String,
           !selected.isEmpty, selected.count <= 4096, !selected.contains("\0") {
            let path = (selected as NSString).expandingTildeInPath
            if path.hasPrefix("/") { row["preferred_disk_path"] = .string(URL(fileURLWithPath: path).resolvingSymlinksInPath().path) }
        }
        return row
    }

    static func scan(selectedPaths: [String], runtimeRoot: String?, directories: [URL]? = nil,
                     preferSelected: Bool = false, knownDiskPaths: [String] = []) -> [String: JSONValue] {
        if preferSelected, let path = selectedPaths.first, let selected = identity(of: path), selected.valid {
            return ["candidates": .array([.object(candidate(selected))]),
                    "scan_incomplete": .bool(true), "issues": .array([]),
                    "scope": .string("remembered_application_metadata_only"),
                    "compatibility": .string("unverified"),
                    "runtime_selection": .string("not_required_bundled_resources")]
        }
        var candidates: [[String: JSONValue]] = []
        var seenPaths = Set<String>()
        var seenInstances = Set<String>()
        func add(_ identity: Identity) {
            guard seenPaths.insert(identity.path).inserted else { return }
            let row = candidate(identity)
            if let file = row["file_identity"]?.text, !seenInstances.insert(file).inserted { return }
            candidates.append(row)
        }
        var incomplete = false
        var issues: [JSONValue] = []
        // Reuse shallow scan rules for previously approved install locations.
        // An absent external volume is not evidence that a remembered app vanished.
        let rememberedDirectories = selectedPaths.prefix(CoreLimits.maxScanEntries).compactMap { path -> URL? in
            guard path.hasPrefix("/Volumes/"), path.count <= 4096, !path.contains("\0") else { return nil }
            let directory = URL(fileURLWithPath: path).deletingLastPathComponent().standardizedFileURL
            return directory.path.hasPrefix("/Volumes/") ? directory : nil
        }
        var scannedDirectories = Set<String>()
        for directory in directories ?? (applicationsDirectories() + rememberedDirectories) {
            guard scannedDirectories.insert(directory.path).inserted else { continue }
            do {
                let entries = try FileManager.default.contentsOfDirectory(atPath: directory.path)
                if entries.count > CoreLimits.maxScanEntries { incomplete = true }
                for name in entries.prefix(CoreLimits.maxScanEntries) where name.lowercased().hasSuffix(".app") {
                    let app = directory.appendingPathComponent(name)
                    guard let identity = identity(of: app.path), identity.valid else { continue }
                    add(identity)
                }
            } catch let error as NSError where error.code == NSFileReadNoSuchFileError {
                continue
            } catch {
                incomplete = true
                issues.append(.string("DIRECTORY_UNAVAILABLE"))
            }
        }
        var hints = selectedPaths
        if let runtimeRoot, !runtimeRoot.isEmpty {
            hints.append(runtimeRoot + "/performance-stutter-20261027/FX HUD隔离诊断.app")
        }
        for hint in hints {
            guard let identity = identity(of: hint), identity.valid else { continue }
            add(identity)
        }
        var disks: [String: JSONValue] = [:]
        let preferredDisks = candidates.compactMap { $0["preferred_disk_path"]?.text }
        // Old and new paths are scanned together so exact same-volume moves
        // can be proven without opening an image, hashing or connecting Guest.
        let diskPaths = knownDiskPaths + preferredDisks
        for path in diskPaths where disks.count < CoreLimits.maxScanEntries && disks[path] == nil {
            disks[path] = diskMetadata(at: path).map(JSONValue.string) ?? .null
        }
        return ["candidates": .array(candidates.map { .object($0) }), "known_disk_metadata": .object(disks),
                "scan_incomplete": .bool(incomplete),
                "issues": .array(issues),
                "scope": .string("shallow_known_application_directories_metadata_only"),
                "compatibility": .string("unverified"),
                "runtime_selection": .string("not_required_bundled_resources")]
    }

    /// Exact target inspection: selected bundle metadata + bundled launch resources.
    static func launchTarget(fxPath: String?) -> [String: JSONValue] {
        let resources = LaunchResources.report()
        guard let fxPath, let identity = identity(of: fxPath) else {
            var result = resources
            result["target_root"] = .string("")
            result["target_kind"] = .string("none")
            result["fx_executable_present"] = .bool(false)
            result["fx_path"] = .string("")
            result["fx_version"] = .string("unknown")
            result["scope"] = .string("selected_target_file_metadata_only")
            result["guest"] = .string("unverified")
            result["eac"] = .string("unverified")
            result["multiplayer"] = .string("unverified")
            result["launch"] = .string("unverified")
            return result
        }
        var result = resources
        result["target_root"] = .string(identity.path)
        result["target_kind"] = .string("fx_app_bundle")
        result["fx_executable_present"] = .bool(identity.valid)
        result["fx_path"] = .string(identity.path)
        result["fx_version"] = .string(identity.version)
        result["scope"] = .string("selected_target_file_metadata_only")
        result["guest"] = .string("unverified")
        result["eac"] = .string("unverified")
        result["multiplayer"] = .string("unverified")
        result["launch"] = .string("unverified")
        return result
    }

    /// Publisher identity and intact local bundle seals are distinct evidence.
    static func integrity(app: URL, context: CoreContext? = nil) -> [String: JSONValue] {
        guard let identity = identity(of: app.path), identity.valid,
              !FileManager.default.isSymbolicLink(atPath: identity.executable.path),
              let digest = try? CoreHash.sha256File(identity.executable) else {
            return ["fx_path": .string(app.path), "actual_sha256": .null,
                    "state": .string("missing"), "trust": .string("unverified")]
        }
        let signature = (try? CoreProcess.run("/usr/bin/codesign",
                                             ["--verify", "--deep", "--strict", "-R=" + LaunchResources.fxPublisherRequirement, app.path],
                                             timeout: 20, context: context))?.status == 0
        let localSeal = !signature && (try? CoreProcess.run("/usr/bin/codesign",
            ["--verify", "--deep", "--strict", "-R=identifier \"" + identity.bundleIdentifier + "\"", app.path],
            timeout: 20, context: context))?.status == 0
        let executable = identity.executable
        let fresh = try? CoreHash.sha256File(executable)
        var result: [String: JSONValue] = ["fx_path": .string(app.path),
                                           "actual_path": .string(executable.path),
                                           "actual_sha256": .string(digest),
                                           "trust": .string("unverified"),
                                           "publisher_signature": .bool(signature),
                                           "state": .string("unverified")]
        if signature && fresh == digest {
            result["state"] = .string("verified")
            result["trust"] = .string("fx_publisher_signature")
        } else if localSeal && fresh == digest {
            result["state"] = .string("local_copy")
            result["trust"] = .string("local_bundle_seal")
        } else if !signature {
            result["state"] = .string("signature_invalid")
        }
        return result
    }
}

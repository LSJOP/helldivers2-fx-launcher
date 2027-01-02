import Foundation

/// All filesystem, archive and SSH work is isolated from the SwiftUI actor.
/// A request can reuse a verified connection. It cannot start FX or prompt
/// for credentials, alter Steam mappings, or execute a package installer.
actor ModGuestService {
    nonisolated let history: ModHistory
    let downloads: ModArchiveCache
    init(history: ModHistory = ModHistory(), downloads: ModArchiveCache = .init()) {
        self.history = history
        self.downloads = downloads
    }

    enum Phase: Sendable { case checking, downloading, transferring, applying }

    func catalog() throws -> ModCatalog { try ModCatalog.load() }

    func bundled(_ id: String, catalog: ModCatalog) throws -> ModImport {
        try ModImporter.bundled(id, catalog: catalog)
    }

    func execute(_ action: ModRequest, target: [String: JSONValue], payload: ModImport?,
                 expectedBoot: String? = nil, expectedGeneration: String? = nil,
                 progress: @escaping @Sendable (Phase) -> Void) async throws -> (inventory: ModInventory, reviewedGeneration: String?) {
        let context = CoreContext(timeout: 420)
        defer { withExtendedLifetime(payload?.scratch) {} }
        return try await withTaskCancellationHandler {
            do {
                return try perform(action, target: target, payload: payload, expectedBoot: expectedBoot, expectedGeneration: expectedGeneration,
                                   context: context, progress: progress)
            } catch let error as CoreError {
                throw ErrorState(error.code, method: "mods")
            }
        } onCancel: { context.cancel() }
    }

    private func perform(_ action: ModRequest, target: [String: JSONValue], payload: ModImport?, expectedBoot: String?,
                         expectedGeneration: String?, context: CoreContext,
                         progress: @escaping @Sendable (Phase) -> Void) throws -> (inventory: ModInventory, reviewedGeneration: String?) {
        try context.check()
        guard let fx = target["fx_path"]?.text, let selected = target["expected_fx_file"]?.text,
              let disk = target["expected_disk_path"]?.text, let file = target["expected_disk_file"]?.text,
              let diskStamp = target["expected_disk_stamp"]?.text, action.operation == .scan || action.token.count == 64,
              (action.operation == .install) == (payload != nil) else { throw ModFailure(.target) }
        context.actionExpectedFXFile = selected
        context.actionExpectedDiskPath = disk
        context.actionExpectedDiskFile = file
        context.actionExpectedDiskStamp = diskStamp
        try LaunchService.checkPrivateBoot(disk, identity: file, environment: ProcessInfo.processInfo.environment)
        let lock = try CoreFileLock.acquire(LaunchService.lockURL)
        defer { lock.release() }
        let lease = try GuestMutationCoordinator.acquire(forDiskFileIdentity: file)
        defer { lease.release() }
        if let expectedGeneration, try lease.generation() != expectedGeneration { throw CoreError("CONFIG_CHANGED") }
        let app = try LaunchService.selectedFX(path: fx, expected: selected)
        try GraphicsModeService.capability(app, context: context)
        var params = target
        params["strict_action_disk"] = .bool(true)
        let binding = try NativeCoreService.credentialTarget(params, context: context)
        guard binding["fx_running"]?.boolean == true, let boot = binding["guest_boot"]?.text,
              expectedBoot == nil || boot == expectedBoot,
              UUID(uuidString: boot)?.uuidString.lowercased() == boot, binding["ssh_master"]?.integer != nil,
              let image = binding["ssh_image_identity"]?.text, let account = binding["ssh_user"]?.text,
              binding["disk_file_identity"]?.text == file, binding["disk_guid"] != nil else {
            throw ModFailure(.disconnected)
        }
        context.verifiedSSHImage = image
        context.verifiedSSHDiskFile = file
        context.verifiedSSHSettings = binding["effective_ssh"]?.object
        let bound = try SteamOSNetworkService.bind(params, context: context, allowDXMT: true, emit: { _, _, _ in })
        guard bound.session.boot == boot, bound.transport.settings.username == account else { throw ModFailure(.target) }
        let host = CoreHash.sha256(Data(["mods-v1", "553850", app.path, image, account].joined(separator: "|").utf8))
        func verify() throws {
            try context.check()
            try LaunchService.enforceFXActionInstance(app, expected: selected)
            let observed = try GraphicsModeService.observedDisk(app, rows: LaunchService.processTable(context: context),
                                                                context: context, requireSignedLayer: true)
            try LaunchService.enforceFXActionDisk(observed, expectedFile: file, expectedPath: disk, expectedStamp: diskStamp)
            try bound.verify(context)
        }
        var request = action
        if let payload {
            request.packages = payload.packages
            request.transfer = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
            request.size = payload.size
            request.sha = try CoreHash.sha256File(payload.payload, limit: 1 << 30)
        }
        let source = try Self.source(request, fx: LaunchService.fxVersion(app))
        func run(_ phase: String) throws -> Reply {
            try verify()
            let command = "/usr/bin/python3 -I -B - \(boot) \(host) \(phase) <<'HD2FX_MOD_WORKER'\n"
                + source + "\nHD2FX_MOD_WORKER\n"
            let result = try bound.transport.run(command, timeout: 180, context: context)
            try verify()
            guard let reply = try? JSONDecoder().decode(Reply.self, from: Data(result.stdout.utf8)) else {
                throw ModFailure(.disconnected)
            }
            if let error = reply.error {
                let parts = error.split(separator: ":", maxSplits: 1)
                let code = parts.first.flatMap { ModFailure.Code(rawValue: String($0)) } ?? .unsafe
                throw ModFailure(code, parts.count == 2 ? String(parts[1]) : "")
            }
            guard result.status == 0, reply.boot == boot else { throw ModFailure(.target) }
            return reply
        }
        if request.operation != .scan {
            try verify()
            try lease.markMutation()
        }
        if let payload {
            let reserve = try run("reserve")
            guard let path = reserve.result?.upload,
                  path == "/home/\(account)/.local/state/HD2FXLauncher/mods-v1/inbox-\(request.transfer)/payload"
            else { throw ModFailure(.target) }
            progress(.transferring)
            try bound.transport.upload(payload.payload, to: path, context: context)
        }
        if request.operation != .scan { progress(.applying) }
        guard var response = try run("execute").result?.inventory else { throw ModFailure(.damaged) }
        response.fxVersion = FXDiscoveryService.identity(of: app.path)?.version
        // Capture the generation under the same lease as the Guest receipt.
        // A later writer must invalidate, never confirm, this transaction.
        return (response, expectedGeneration == nil ? nil : try lease.generation())
    }

    /// Both workers ship as signed text. Reuse the existing guarded atomic
    /// primitives without dispatching any graphics action. Request bytes can
    /// only enter a JSON decoder, never a shell word or a Python expression.
    static func source(_ request: ModRequest, bundle: Bundle = .main, fx: String? = nil) throws -> String {
        func resource(_ name: String, _ ext: String) throws -> Data {
            guard let file = bundle.url(forResource: name, withExtension: ext) else { throw ModFailure(.catalog) }
            return try Data(contentsOf: file)
        }
        let graphics = try String(decoding: resource("graphics-mode-guest", "txt"), as: UTF8.self)
        let mods = try String(decoding: resource("mod-guest", "txt"), as: UTF8.self)
        let catalog = try FXReleaseIndex.guestCatalog(resource("mod-catalog", "json"), packages: request.packages,
                                                      build: request.expectedBuild, fx: fx).base64EncodedString()
        let input = try JSONEncoder().encode(request).base64EncodedString()
        guard !graphics.contains("HD2FX_MOD_WORKER"), !mods.contains("HD2FX_MOD_WORKER"),
              input.count <= 512 * 1024 else { throw ModFailure(.large) }
        return """
        __name__ = 'hd2fx_files'
        \(graphics)
        __name__ = '__main__'
        CATALOG = json.loads(base64.b64decode('\(catalog)'))
        REQUEST = json.loads(base64.b64decode('\(input)'))
        \(mods)
        """
    }

    private struct Reply: Decodable {
        struct Result: Decodable {
            let upload: String?
            let inventory: ModInventory?
            enum CodingKeys: CodingKey { case upload }
            init(from decoder: Decoder) throws {
                let data = try decoder.container(keyedBy: CodingKeys.self)
                upload = try data.decodeIfPresent(String.self, forKey: .upload)
                inventory = upload == nil ? try ModInventory(from: decoder) : nil
            }
        }
        let boot, error: String?
        let result: Result?
    }
}

extension ModGuestService {
    func selectedDownload(_ url: URL, offer: ModOffer) throws -> URL {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isSymbolicLink != true, !offer.entry.hostHUD else { throw ModFailure(.unsafe) }
        if values.isDirectory != true {
            if let pin = offer.listing?.sha256,
               try CoreHash.sha256File(url, limit: 256 << 20) != pin { throw ModFailure(.version) }
            return url
        }
        guard let listing = offer.listing, let pin = listing.sha256, ModDirectory.validSHA(pin) else {
            throw ModFailure(.version)
        }
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]
        let files = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys),
                                                                options: [.skipsHiddenFiles])
        var recent: [(URL, Date)] = []
        for file in files where ModArchive.containerSuffix(file.path) != nil {
            guard let attrs = try? file.resourceValues(forKeys: keys), attrs.isRegularFile == true,
                  attrs.isSymbolicLink != true, let size = attrs.fileSize, (1...(256 << 20)).contains(size),
                  listing.fileSize == nil || listing.fileSize == size else { continue }
            recent.append((file, attrs.contentModificationDate ?? .distantPast))
        }
        for (file, _) in recent.sorted(by: { $0.1 > $1.1 }).prefix(12) {
            try Task.checkCancellation()
            if (try? CoreHash.sha256File(file, limit: 256 << 20)) == pin { return file }
        }
        throw ModFailure(.missing, listing.name)
    }
}

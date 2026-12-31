import AppKit
import IOKit.graphics
import Observation

/// Settings are bound to the same FX file and physical image as GraphicsPreference.
/// Reads never start a VM. Only an explicit launch consumes a pending edit.
@MainActor @Observable
final class DisplaySettings {
    struct Undo: Codable {
        let previous: FXGameProfile.State
        let writtenRevision: String
    }
    struct Entry: Codable {
        var reading: GameDisplayReading?
        var pending: DisplayChange?
        var expectedProfile: String?
        var undo: Undo?
        var restoreGuest: Bool?
        var restoring = false
        var failed = false
        var saved = false

        var canUndoGuest: Bool { reading?.canRestore == true && restoreGuest != false }
        func selected(_ actual: Bool?) -> DisplayChange {
            var value = reading?.selection ?? DisplayChange()
            value.generation = actual
            return pending.map { value.overlay($0) } ?? value
        }
    }

    private let key = "NativeGameDisplayV1"
    private let defaults: UserDefaults?
    private var entries: [String: Entry]
    @ObservationIgnored private var rollbackBinding: [String: JSONValue]?
    private(set) var applying: String?
    private(set) var profile: FXGameProfile.State?
    private(set) var error: ErrorState?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        let data = defaults?.data(forKey: key) ?? Data()
        entries = data.count <= 512 * 1024 ? (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:] : [:]
    }

    func refresh(selected: Bool) {
        let latest = selected ? try? FXGameProfile.state(domain: NativeCoreService.generationDomain) : nil
        if latest != profile { profile = latest }
        if !selected { error = nil }
    }

    func entry(_ scope: String?) -> Entry { scope.flatMap { entries[$0] } ?? Entry() }

    private func save(_ entry: Entry, at scope: String) {
        entries[scope] = entry
        if let data = try? JSONEncoder().encode(entries) { defaults?.set(data, forKey: key) }
    }

    func stage(_ edit: DisplayChange?, scope: String) {
        guard applying == nil else { return }
        error = nil
        var row = entry(scope)
        if let edit {
            let current = row.selected(profile?.enabled)
            let undo = edit.restore == true
            var change = undo || row.restoring ? edit : (row.pending ?? DisplayChange()).overlay(edit)
            change.revision = row.pending?.revision ?? row.reading?.revision
            if undo {
                change.restore = row.canUndoGuest ? true : nil
                change.generation = row.undo?.previous.enabled ?? profile?.enabled
                guard change.restore == true || row.undo != nil else { return }
            }
            let combined = current.overlay(change)
            guard change.valid, undo || (combined.spatial != true ||
                (combined.scale == .native && combined.generation == false &&
                 [DisplayPlan.smooth.size, DisplayPlan.balanced.size].contains(combined.size))) else {
                error = ErrorState("GRAPHICS_PROFILE_CONFLICT")
                return
            }
            row.expectedProfile = undo ? row.undo?.writtenRevision ?? profile?.revision : row.expectedProfile ?? profile?.revision
            row.pending = change
            row.restoring = undo
        } else {
            row.pending = nil
            row.expectedProfile = nil
            row.restoring = false
        }
        row.failed = false
        save(row, at: scope)
    }

    /// Mark as consumed before the first possible mutation. An interrupted
    /// transaction needs a fresh explicit edit, never an automatic retry.
    func begin(_ scope: String, core: NativeCoreService, binding: [String: JSONValue],
               running: Bool?) async throws -> JSONValue? {
        var row = entry(scope)
        guard var edit = row.pending else { return nil }
        let original = try FXGameProfile.state(domain: NativeCoreService.generationDomain)
        let enabled = edit.generation ?? original.enabled
        guard original.revision == row.expectedProfile, edit.valid else {
            row.pending = nil
            row.expectedProfile = nil
            row.failed = true
            save(row, at: scope)
            throw ErrorState("GRAPHICS_PROFILE_CONFLICT")
        }
        guard enabled == original.enabled || running == false else { throw ErrorState("FX_ALREADY_RUNNING") }
        let inherit = row.restoring && row.undo?.previous.inherited == true
        applying = scope
        rollbackBinding = binding.filter { ["fx_path", "expected_fx_file"].contains($0.key) }
        row.pending = nil
        row.expectedProfile = nil
        row.failed = true
        row.saved = false
        row.undo = nil
        save(row, at: scope)
        if enabled != original.enabled || inherit {
            var params = binding
            params["generation_enabled"] = .bool(enabled)
            params["generation_inherit"] = .bool(inherit)
            params["expected_revision"] = .string(original.revision)
            let reply = try await core.request("set_game_generation", timeout: 45, params: params)
            guard let revision = reply.result["revision"]?.text, reply.result["enabled"]?.boolean == enabled else {
                throw ErrorState("GRAPHICS_PROFILE_CONFLICT")
            }
            row.undo = Undo(previous: original, writtenRevision: revision)
            save(row, at: scope)
            refresh(selected: true)
        }
        edit.generation = enabled
        return try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(edit))
    }

    func finish(_ scope: String, result: [String: JSONValue]) {
        var row = entry(scope)
        guard let reading = try? GameDisplayReading.checked(result["display"]) else {
            if applying == scope { fail() }
            else if row.pending == nil { row.reading = nil; row.saved = false; save(row, at: scope) }
            return
        }
        if applying == scope {
            if row.restoring { row.undo = nil }
            row.restoreGuest = result["display_changed"]?.boolean == true
            rollbackBinding = nil
            row.saved = true
            row.restoring = false
            applying = nil
        } else if row.reading?.revision != reading.revision {
            row.saved = false
        }
        row.failed = false
        row.reading = reading
        error = nil
        save(row, at: scope)
    }

    func recover(core: NativeCoreService) async {
        guard let scope = applying else { return }
        defer { fail() }
        var row = entry(scope)
        guard let undo = row.undo, var params = rollbackBinding else { return }
        params["generation_enabled"] = .bool(undo.previous.enabled)
        params["generation_inherit"] = .bool(undo.previous.inherited)
        params["expected_revision"] = .string(undo.writtenRevision)
        // The Core refuses a concurrent edit or a live FX. Keep the undo
        // receipt for an explicit restore after FX exits in that case.
        if (try? await core.request("set_game_generation", timeout: 45, params: params)) != nil {
            row.undo = nil
            save(row, at: scope)
            refresh(selected: true)
        }
    }

    private func fail() {
        guard let scope = applying else { return }
        var row = entry(scope)
        row.failed = true
        row.restoring = false
        row.reading = nil
        rollbackBinding = nil
        save(row, at: scope)
        applying = nil
    }
}

/// AppKit reports the backing buffer independently of the native panel mode.
/// Unavailable panel dimensions stay unknown on virtual and mirrored displays.
struct DisplayCapabilities: Equatable {
    var panel: GameSize?
    var output: GameSize?
    var scale: Double = 1
    var hz: Double?
    var modes: [GameSize] = []
    var interpolation = false
    var spatial = false

    @MainActor static func current(_ screen: NSScreen?) -> Self {
        guard let screen,
              let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
              let active = CGDisplayCopyDisplayMode(id),
              let available = CGDisplayCopyAllDisplayModes(id, nil) as? [CGDisplayMode] else { return Self() }
        let output = GameSize(active.pixelWidth, active.pixelHeight)
        let native = available.filter { $0.ioFlags & UInt32(kDisplayModeNativeFlag) != 0 }
            .map { GameSize($0.pixelWidth, $0.pixelHeight) }.filter(\.valid)
        let panel = Set(native).count == 1 ? native.first : nil
        let limit = min(panel ?? output, output)
        let modes = available.flatMap { [GameSize($0.pixelWidth, $0.pixelHeight), GameSize($0.width, $0.height)] }
        let candidates = Set(modes + [output] + DisplayPlan.allCases.map(\.size)).filter { $0.fits(limit) }
        return Self(panel: panel, output: output, scale: screen.backingScaleFactor,
                    hz: active.refreshRate > 0 ? active.refreshRate : nil,
                    modes: candidates.sorted(), interpolation: FXSupport.deviceSupported, spatial: FXSupport.spatialSupported)
    }

    func choices(_ reading: GameDisplayReading?) -> [GameSize] {
        guard let reading else { return modes }
        guard let output else { return [] }
        return reading.modes.compactMap(GameSize.init).filter { $0.fits(min(panel ?? output, output)) }.sorted()
    }

    func canUpscale(_ change: DisplayChange, modes: [GameSize]) -> Bool {
        spatial && change.generation == false && change.scale == .native &&
            [DisplayPlan.smooth.size, DisplayPlan.balanced.size].contains(change.size) &&
            modes.contains(DisplayPlan.quality.size)
    }
}

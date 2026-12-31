import AVFoundation
import Foundation

/// Only explicit interaction handlers and confirmed terminal events submit
/// cues. No observers on view refreshes, connectivity or background work.
@MainActor
final class InterfaceSound {
    enum Theme: String, CaseIterable, Sendable {
        case command, hologram, mechanical

        var titleKey: String {
            switch self {
            case .command: "ui.sound.theme.command"
            case .hologram: "ui.sound.theme.hologram"
            case .mechanical: "ui.sound.theme.mechanical"
            }
        }
    }

    enum Cue: String, CaseIterable, Sendable {
        case startup, sidebar, card, click
        case toggleOn = "toggle_on"
        case toggleOff = "toggle_off"
        case launch, success, failure, update
    }

    static let shared = makePlayer()

    private static func makePlayer() -> InterfaceSound {
        let player = Player()
        var playback: Task<Void, Never>?
        var gain: Task<Void, Never>?
        return InterfaceSound(
            playCue: { theme, cue, volume in
                gain?.cancel()
                playback?.cancel()
                playback = Task { @MainActor in await player.play(theme, cue, volume: volume) }
            },
            stopPlayback: {
                gain?.cancel()
                playback?.cancel()
                playback = Task { @MainActor in await player.stop() }
            },
            updatePlaybackVolume: { volume in
                gain?.cancel()
                gain = Task { @MainActor in await player.setVolume(volume) }
            }
        )
    }

    private let playCue: (Theme, Cue, Double) -> Void
    private let stopPlayback: () -> Void
    private let updatePlaybackVolume: (Double) -> Void
    private let time: () -> TimeInterval
    private var theme = Theme.command
    private var enabled = true
    private var volume = 0.25
    private var gameMuted = false
    private var startupConsumed = false
    private var updateConsumed = false
    private var recentResults: [UUID] = []
    private var lastClick = -Double.infinity
    private var preview: Task<Void, Never>?
    var previewChanged: ((Bool) -> Void)?

    init(
        playCue: @escaping (Theme, Cue, Double) -> Void,
        stopPlayback: @escaping () -> Void,
        updatePlaybackVolume: @escaping (Double) -> Void,
        time: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.playCue = playCue
        self.stopPlayback = stopPlayback
        self.updatePlaybackVolume = updatePlaybackVolume
        self.time = time
    }

    func configure(enabled: Bool, volume: Double, theme: Theme) {
        let clamped = volume.isFinite ? min(1, max(0, volume)) : 0.25
        let changedTheme = self.theme != theme
        guard changedTheme || self.enabled != enabled || self.volume != clamped else { return }
        let wasAudible = audible
        self.enabled = enabled
        self.volume = clamped
        self.theme = theme
        if wasAudible && (!audible || changedTheme) {
            silence()
        } else if audible {
            updatePlaybackVolume(clamped)
        }
    }

    func selectTheme(_ choice: Theme) {
        guard choice != theme else { return }
        configure(enabled: enabled, volume: volume, theme: choice)
        emit(.card)
    }

    /// Keep silent across loss of game evidence and until verified exit.
    func setGameMuted(_ muted: Bool) {
        guard gameMuted != muted else { return }
        gameMuted = muted
        if muted { silence() }
    }

    func skipStartup() { startupConsumed = true }

    func playToggle(_ value: Bool) {
        play(value ? .toggleOn : .toggleOff)
    }

    func play(_ cue: Cue) {
        switch cue {
        case .startup:
            guard !startupConsumed else { return }
            startupConsumed = true
        case .update:
            guard !updateConsumed else { return }
            updateConsumed = true
        case .success, .failure:
            return // Terminal cues require a unique user operation.
        case .click:
            let now = time()
            guard now - lastClick >= 0.09 else { return }
            lastClick = now
        default: break
        }
        emit(cue)
    }

    func finish(taskID: UUID, succeeded: Bool) {
        guard !recentResults.contains(taskID) else { return }
        recentResults.append(taskID)
        if recentResults.count > 128 { recentResults.removeFirst() }
        // Remember even muted results to avoid replay after a game exits.
        emit(succeeded ? .success : .failure)
    }

    func togglePreview() {
        if preview != nil { stopPreview(); return }
        guard audible else { return }
        playCue(theme, .sidebar, volume)
        preview = Task { [weak self] in
            do {
                for (delay, cue) in [(260, Cue.toggleOn), (360, .success)] {
                    try await Task.sleep(for: .milliseconds(delay))
                    guard let self, self.audible, !Task.isCancelled else { return }
                    self.playCue(self.theme, cue, self.volume)
                }
                try await Task.sleep(for: .milliseconds(550))
                guard !Task.isCancelled else { return }
                self?.preview = nil
                self?.previewChanged?(false)
            } catch { /* Stop, mute or another interaction owns the new state. */ }
        }
        previewChanged?(true)
    }

    func stopPreview() {
        guard preview != nil else { return }
        silence()
    }

    private var audible: Bool { enabled && volume > 0 && !gameMuted }

    private func silence() {
        if let preview {
            preview.cancel()
            self.preview = nil
            previewChanged?(false)
        }
        stopPlayback()
    }

    private func emit(_ cue: Cue) {
        guard audible else { return }
        stopPreview()
        playCue(theme, cue, volume)
    }

    /// The helper waits one second after readiness, writes its final phase
    /// and moves the transaction to history. Hold the original directory,
    /// then read its receipt once. A missed receipt is deliberately silent.
    struct ConfirmedUpdate: Sendable {
        let version: String?
        let build: String?
    }

    nonisolated static func confirmedUpdateReceipt(in directory: URL, app: URL, build: String) async -> ConfirmedUpdate? {
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var workspace = stat()
        guard fstat(fd, &workspace) == 0, workspace.st_uid == getuid(), workspace.st_mode & 0o777 == 0o700 else {
            return nil
        }
        do { try await Task.sleep(for: .milliseconds(1600)) } catch { return nil }
        let file = openat(fd, "state.json", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return nil }
        let input = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        var receipt = stat(), installed = stat()
        guard fstat(file, &receipt) == 0, receipt.st_mode & S_IFMT == S_IFREG,
              receipt.st_uid == getuid(), receipt.st_size > 0, receipt.st_size <= 16_384,
              let bytes = try? input.read(upToCount: 16_384), bytes.count == receipt.st_size,
              let state = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              state["phase"] as? String == "confirmed", state["newBuild"] as? String == build,
              state["target"] as? String == app.path, let new = state["new"] as? [String: NSNumber],
              lstat(app.path, &installed) == 0, installed.st_mode & S_IFMT == S_IFDIR else { return nil }
        guard new["device"]?.int32Value == installed.st_dev, new["inode"]?.uint64Value == installed.st_ino else { return nil }
        return ConfirmedUpdate(version: state["oldVersion"] as? String, build: state["oldBuild"] as? String)
    }

    /// AVAudioPlayer creation, preparation and hardware release can all block.
    /// Serialize them away from SwiftUI. Canceled loads never start playback.
    private actor Player {
        private var theme: Theme?
        private var clips: [Cue: AVAudioPlayer] = [:]
        private var current: AVAudioPlayer?

        func play(_ choice: Theme, _ cue: Cue, volume: Double) {
            guard !Task.isCancelled else { return }
            current?.stop()
            current = nil
            if choice != theme {
                clips.removeAll()
                theme = choice
            }
            let clip: AVAudioPlayer
            if let cached = clips[cue] {
                clip = cached
            } else {
                guard let url = Bundle.main.url(forResource: cue.rawValue, withExtension: "wav",
                                                subdirectory: "InterfaceSounds/" + choice.rawValue),
                      let next = try? AVAudioPlayer(contentsOf: url), !Task.isCancelled else { return }
                clip = next
                clips[cue] = clip
            }
            clip.currentTime = 0
            clip.volume = Float(volume)
            guard clip.prepareToPlay(), !Task.isCancelled else {
                clip.stop()
                return
            }
            if clip.play() { current = clip }
        }

        func stop() {
            guard !Task.isCancelled else { return }
            current?.stop()
            current = nil
            clips.removeAll()
        }

        func setVolume(_ volume: Double) {
            guard !Task.isCancelled else { return }
            current?.volume = Float(volume)
        }
    }
}

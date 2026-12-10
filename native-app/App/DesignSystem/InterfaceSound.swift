import AVFoundation
import Foundation

/// Presentation-only audio. Callers submit explicit user interactions and
/// observed results; this service never subscribes to background task events.
@MainActor
final class InterfaceSound {
    enum Cue: String, CaseIterable {
        case startup = "ui_startup"
        case click = "ui_click"
        case navigation = "ui_navigation"
        case select = "ui_select"
        case themeSwitch = "ui_theme_switch"
        case gameLaunch = "ui_game_launch"
        case success = "ui_success"
        case failure = "ui_failure"
    }

    static let shared: InterfaceSound = {
        let output = Player()
        return InterfaceSound(
            playCue: { output.play($0, volume: $1) },
            stopPlayback: { output.stop() },
            updatePlaybackVolume: { output.setVolume($0) }
        )
    }()

    private let playCue: (Cue, Double) -> Void
    private let stopPlayback: () -> Void
    private let updatePlaybackVolume: (Double) -> Void
    private var enabled = true
    private var volume = 0.25
    private var gameMuted = false
    private var startupConsumed = false
    private var recentResults: [UUID] = []

    init(
        playCue: @escaping (Cue, Double) -> Void,
        stopPlayback: @escaping () -> Void,
        updatePlaybackVolume: @escaping (Double) -> Void
    ) {
        self.playCue = playCue
        self.stopPlayback = stopPlayback
        self.updatePlaybackVolume = updatePlaybackVolume
    }

    func configure(enabled: Bool, volume: Double) {
        let clamped = volume.isFinite ? min(1, max(0, volume)) : 0.25
        guard self.enabled != enabled || self.volume != clamped else { return }
        let wasAudible = audible
        self.enabled = enabled
        self.volume = clamped
        if wasAudible && !audible {
            stopPlayback()
        } else if audible {
            updatePlaybackVolume(clamped)
        }
    }

    /// Keep muted on loss of game evidence. Clear only after confirmed exit
    /// (or a terminal failed launch that did not start a game).
    func setGameMuted(_ muted: Bool) {
        guard gameMuted != muted else { return }
        gameMuted = muted
        if muted { stopPlayback() }
    }

    func play(_ cue: Cue) {
        // A disabled startup is still a consumed process launch.
        if cue == .startup {
            guard !startupConsumed else { return }
            startupConsumed = true
        }
        // Result cues must use the operation-ID-aware path.
        guard cue != .success, cue != .failure else { return }
        emit(cue)
    }

    func finish(taskID: UUID, succeeded: Bool) {
        guard !recentResults.contains(taskID) else { return }
        recentResults.append(taskID)
        if recentResults.count > 128 { recentResults.removeFirst() }
        // Remember even silent results so a game exit does not replay them.
        emit(succeeded ? .success : .failure)
    }

    private var audible: Bool { enabled && volume > 0 && !gameMuted }

    private func emit(_ cue: Cue) {
        if audible { playCue(cue, volume) }
    }

    @MainActor
    private final class Player {
        private var player: AVAudioPlayer?

        func play(_ cue: Cue, volume: Double) {
            let bundle = Bundle.main
            guard let url = bundle.url(forResource: cue.rawValue, withExtension: "wav", subdirectory: "Beta9InterfaceSounds")
                ?? bundle.url(forResource: cue.rawValue, withExtension: "wav"),
                  let next = try? AVAudioPlayer(contentsOf: url) else { return }
            stop()
            next.volume = Float(volume)
            if next.play() { player = next }
        }

        func stop() {
            player?.stop()
            player = nil
        }

        func setVolume(_ volume: Double) {
            player?.volume = Float(volume)
        }
    }
}

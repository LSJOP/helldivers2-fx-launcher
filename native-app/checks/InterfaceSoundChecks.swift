import AVFoundation
import CryptoKit
import Foundation

@main
struct InterfaceSoundChecks {
    @MainActor
    static func main() {
        var cues: [InterfaceSound.Cue] = []
        var stops = 0
        var lastVolume: Double?
        let engine = InterfaceSound(
            playCue: { cue, volume in cues.append(cue); lastVolume = volume },
            stopPlayback: { stops += 1 },
            updatePlaybackVolume: { lastVolume = $0 }
        )

        engine.play(.startup)
        engine.play(.startup)
        precondition(cues == [.startup], "startup plays at most once")
        precondition(lastVolume == 0.25, "initial volume is 25%")

        engine.configure(enabled: true, volume: 0.5)
        precondition(lastVolume == 0.5, "volume applies immediately")

        engine.play(.gameLaunch)
        precondition(cues == [.startup, .gameLaunch], "launch click is not a task-success cue")
        engine.setGameMuted(true)
        engine.setGameMuted(true)
        precondition(stops == 1, "entering in-game mute stops playback once")
        let completedDuringGame = UUID()
        engine.finish(taskID: completedDuringGame, succeeded: true)
        engine.play(.click)
        precondition(cues == [.startup, .gameLaunch], "game mute covers all cues")

        engine.setGameMuted(false)
        engine.finish(taskID: completedDuringGame, succeeded: true)
        precondition(cues == [.startup, .gameLaunch], "muted results do not replay on confirmed exit")
        let completed = UUID()
        engine.finish(taskID: completed, succeeded: true)
        engine.finish(taskID: completed, succeeded: false)
        engine.finish(taskID: UUID(), succeeded: false)
        precondition(cues.suffix(2) == [.success, .failure], "terminal notifications are deduped by ID")

        engine.configure(enabled: false, volume: 0.8)
        engine.play(.navigation)
        precondition(stops == 2 && cues.last == .failure, "disabled stops current playback and prevents new cues")
        engine.configure(enabled: true, volume: 8)
        engine.play(.themeSwitch)
        precondition(cues.last == .themeSwitch && lastVolume == 1, "volume clamps and re-enable preserves regular cues")
        engine.configure(enabled: true, volume: -1)
        engine.play(.select)
        precondition(stops == 3 && cues.last == .themeSwitch, "zero volume stops playback and avoids loading new clips")
        engine.configure(enabled: true, volume: .nan)
        engine.play(.select)
        precondition(cues.last == .select && lastVolume == 0.25, "invalid preferences restore sane volume")

        var startupWhileDisabled = 0
        let quiet = InterfaceSound(
            playCue: { _, _ in startupWhileDisabled += 1 }, stopPlayback: {}, updatePlaybackVolume: { _ in }
        )
        quiet.configure(enabled: false, volume: 0.25)
        quiet.play(.startup)
        quiet.configure(enabled: true, volume: 0.25)
        quiet.play(.startup)
        precondition(startupWhileDisabled == 0, "startup cannot replay when opening a window after enabling sounds")
        print("Interface sound policy checks passed")
        if let directory = CommandLine.arguments.dropFirst().first {
            try! checkResources(URL(fileURLWithPath: directory, isDirectory: true))
            print("8 bundled interface WAVs passed Apple decoder and SHA-256 checks")
        }
    }
    private static func checkResources(_ directory: URL) throws {
        let expected: [InterfaceSound.Cue: (milliseconds: Int, sha256: String)] = [
            .startup: (680, "352d3a0caf7c20080054981cb8a152139dee8a2d52fcdb48aa319555ab751411"),
            .click: (105, "51d478de28d38c884a24a39e839c52a74f5a553958a2cc79c659b0a39afc0baf"),
            .navigation: (150, "4b88b96fee33a8371833343206677446d8c5c28a4ff90b8754ac5ff2ccf82ac1"),
            .select: (190, "b0cd31223648dedc38a0f43f4abd00b65eedfbaea99b39d632b899aa820f162f"),
            .themeSwitch: (360, "3722b77789820ca0763481e34e0f951212c733d7fdc16a4a2f8ee3715b14ef65"),
            .gameLaunch: (740, "6c78b1936945b227c6986c924163939a127f4f53a3450353d73f68962df7e5af"),
            .success: (370, "d85f39d1087959897607d3da69fd3ede62453a552d120d7657c315523a4c5ada"),
            .failure: (430, "b79e6f18bb96c329b26d223c780f13cefc2030504cec73b91acd2455d194c6bf"),
        ]
        let names = Set(InterfaceSound.Cue.allCases.map { $0.rawValue + ".wav" })
        let contents = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        precondition(Set(contents) == names, "only the 8 approved WAVs are bundled")
        for (cue, official) in expected {
            let url = directory.appendingPathComponent(cue.rawValue).appendingPathExtension("wav")
            let digest = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
            precondition(digest == official.sha256, "unexpected bytes for \(cue.rawValue)")
            let file = try AVAudioFile(forReading: url)
            let format = file.fileFormat.streamDescription.pointee
            precondition(format.mFormatID == kAudioFormatLinearPCM && format.mBitsPerChannel == 16)
            precondition(file.fileFormat.sampleRate == 48_000 && file.fileFormat.channelCount == 1)
            precondition(file.length == AVAudioFramePosition(official.milliseconds * 48))
        }
    }
}

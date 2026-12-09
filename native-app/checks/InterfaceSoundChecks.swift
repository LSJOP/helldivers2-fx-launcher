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
            .startup: (680, "f35ea8dab0e7d788293379a2540393407e1dc807967557256a24870d2366107b"),
            .click: (105, "6e44d59563caa34886d33450ca3d176f645d6fa93b704bdd20919935e15628f4"),
            .navigation: (170, "c48c775931e1192d2c521914c4035a452d485b3c0c0ef9d8e098825ecfc78ee7"),
            .select: (215, "12aa4190cab9a06df04b90de74bc30ceb04eaa3622894c19ab09880c28cf43f4"),
            .themeSwitch: (370, "dd41565dd5b97150f86787d1eca67327296bc3cbaee4d425835494fb9bd45620"),
            .gameLaunch: (760, "f6b9e529b559eabedfb574f8d8f18a236dfec843d4c5240d665d32781c21ad29"),
            .success: (340, "24188a16e4b92d13687e81f0073f7ad79a0233a6641f4a23c05a4e700dad7b7b"),
            .failure: (380, "f2fe27b24925ab783d664577706df0ff4df95aba61a902ee6c3ff8f070687c15"),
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

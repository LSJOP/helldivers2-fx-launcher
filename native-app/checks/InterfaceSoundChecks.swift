import AVFoundation
import CryptoKit
import Foundation

@main
struct InterfaceSoundChecks {
    @MainActor
    static func main() async throws {
        typealias Cue = InterfaceSound.Cue
        var cues: [Cue] = []
        var themes: [InterfaceSound.Theme] = []
        var stops = 0
        var previewing = false
        var volume = 0.0
        var now = 100.0
        let engine = InterfaceSound(
            playCue: { themes.append($0); cues.append($1); volume = $2 },
            stopPlayback: { stops += 1 },
            updatePlaybackVolume: { volume = $0 },
            time: { now }
        )
        engine.previewChanged = { previewing = $0 }
        engine.play(.startup)
        engine.play(.startup)
        precondition(cues == [.startup] && themes == [.command] && volume == 0.25)
        engine.play(.click)
        engine.play(.click)
        now += 0.1
        engine.play(.click)
        precondition(cues == [.startup, .click, .click], "click bursts do not stack")
        engine.play(.launch)
        engine.setGameMuted(true)
        engine.setGameMuted(true)
        precondition(stops == 1)
        let completedDuringGame = UUID()
        engine.finish(taskID: completedDuringGame, succeeded: true)
        engine.togglePreview()
        engine.play(.sidebar)
        engine.playToggle(true)
        engine.setGameMuted(false)
        engine.finish(taskID: completedDuringGame, succeeded: true)
        precondition(cues.last == .launch && !previewing, "no cues or deferred replay while muted")
        let id = UUID()
        engine.finish(taskID: id, succeeded: true)
        engine.finish(taskID: id, succeeded: false)
        engine.finish(taskID: UUID(), succeeded: false)
        engine.play(.success)
        engine.play(.failure)
        precondition(cues.suffix(2) == [.success, .failure], "deduplicate terminal events")

        engine.togglePreview()
        precondition(previewing && cues.last == .sidebar)
        engine.configure(enabled: true, volume: 0.6, theme: .command)
        precondition(volume == 0.6 && previewing)
        engine.selectTheme(.hologram)
        engine.selectTheme(.hologram)
        precondition(!previewing && stops == 2 && cues.suffix(2) == [.sidebar, .card] && themes.last == .hologram)
        engine.togglePreview()
        engine.togglePreview()
        precondition(stops == 3 && !previewing)
        engine.togglePreview()
        engine.configure(enabled: false, volume: 0.6, theme: .hologram)
        engine.selectTheme(.mechanical)
        engine.playToggle(true)
        precondition(stops == 4 && !previewing && themes.last == .hologram)
        engine.configure(enabled: true, volume: 8, theme: .mechanical)
        engine.playToggle(false)
        precondition(themes.last == .mechanical && cues.last == .toggleOff && volume == 1)
        engine.togglePreview()
        engine.configure(enabled: true, volume: -1, theme: .mechanical)
        engine.play(.card)
        precondition(stops == 5 && !previewing && cues.last == .sidebar)
        engine.configure(enabled: true, volume: .nan, theme: .mechanical)
        engine.togglePreview()
        precondition(volume == 0.25)
        engine.setGameMuted(true)
        engine.setGameMuted(false)
        let played = cues.count
        try await Task.sleep(for: .milliseconds(400))
        precondition(cues.count == played && !previewing && stops == 6)
        engine.togglePreview()
        try await Task.sleep(for: .milliseconds(1350))
        precondition(!previewing && cues.suffix(3) == [.sidebar, .toggleOn, .success])
        engine.play(.update)
        engine.play(.update)
        precondition(cues.suffix(2) == [.success, .update])
        let quiet = InterfaceSound(
            playCue: { _, _, _ in preconditionFailure("startup must not replay") },
            stopPlayback: {}, updatePlaybackVolume: { _ in }
        )
        quiet.configure(enabled: false, volume: 0.25, theme: .command)
        quiet.play(.startup)
        quiet.configure(enabled: true, volume: 0.25, theme: .command)
        quiet.play(.startup)
        try await checkUpdate()
        print("Interface sound policy, preview cancellation and update receipt checks passed")
        if let directory = CommandLine.arguments.dropFirst().first {
            try checkResources(URL(fileURLWithPath: directory, isDirectory: true))
            print("30 unique WAV files passed Apple decoding, duration and format checks")
        }
    }

    static func checkUpdate() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }
        var info = stat()
        precondition(lstat(dir.path, &info) == 0)
        let receipt: [String: Any] = ["phase": "confirmed", "newBuild": "1", "target": dir.path,
                                      "oldBuild": "12", "oldVersion": "1.7.0",
                                      "new": ["device": NSNumber(value: info.st_dev), "inode": NSNumber(value: info.st_ino)]]
        try JSONSerialization.data(withJSONObject: receipt).write(to: dir.appendingPathComponent("state.json"))
        async let matched = InterfaceSound.confirmedUpdateReceipt(in: dir, app: dir, build: "1")
        async let rollback = InterfaceSound.confirmedUpdateReceipt(in: dir, app: dir, build: "2")
        let (valid, invalid) = await (matched, rollback)
        precondition(valid?.version == "1.7.0" && valid?.build == "12" && invalid == nil, "only a confirmed new build has a completion cue")
    }

    private static func checkResources(_ directory: URL) throws {
        let ranges: [InterfaceSound.Cue: ClosedRange<Int64>] = [
            .startup: 1200...1800, .sidebar: 100...200, .card: 100...250, .click: 80...150,
            .toggleOn: 150...300, .toggleOff: 150...300, .launch: 1000...1800,
            .success: 300...500, .failure: 300...600, .update: 500...800
        ]
        let names = Set(InterfaceSound.Cue.allCases.map { $0.rawValue + ".wav" })
        let themes = Set(InterfaceSound.Theme.allCases.map(\.rawValue))
        let folders = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        precondition(Set(folders) == themes && themes.count == 3 && names.count == 10)
        var unique = Set<SHA256.Digest>()
        for theme in themes {
            let folder = directory.appendingPathComponent(theme)
            let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            precondition(Set(files) == names)
            for cue in InterfaceSound.Cue.allCases {
                let url = folder.appendingPathComponent(cue.rawValue).appendingPathExtension("wav")
                let data = try Data(contentsOf: url)
                precondition(unique.insert(SHA256.hash(data: data)).inserted, "duplicate \(theme)/\(cue.rawValue)")
                let file = try AVAudioFile(forReading: url)
                let format = file.fileFormat.streamDescription.pointee
                precondition(format.mFormatID == kAudioFormatLinearPCM && format.mBitsPerChannel == 16)
                precondition(file.fileFormat.sampleRate == 48_000 && file.fileFormat.channelCount == 1)
                let range = ranges[cue]!
                precondition((range.lowerBound * 48...range.upperBound * 48).contains(file.length))
                precondition(data.count == 44 + 2 * file.length && data.dropFirst(44).contains(where: { $0 != 0 }))
                let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
                try file.read(into: buffer)
                precondition(Int64(buffer.frameLength) == file.length)
            }
        }
    }
}

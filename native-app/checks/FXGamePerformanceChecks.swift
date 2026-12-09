import Foundation

@main struct FXGamePerformanceChecks {
    static let stamp = "2026-12-09T22:10:00Z"
    static func store(_ rows: String) -> Data {
        Data("""
        {"install":"private","asked":[1],"games":[{"appid":1234,"sessions":[]},
        {"appid":553850,"sessions":[\(rows)]}]}
        """.utf8)
    }

    static func row(_ stamp: String = stamp, app: Int = 553850, version: Int = 2,
                    renderer: String = "dxmt", proton: String = "11.0-100") -> String {
        """
        {"ended":"\(stamp)","state":"local","report":{"v":\(version),"appid":\(app),
        "end":"exit","launched":true,"gfx":"\(renderer)","proton":"\(proton)",
        "res":"1816x1022","sid":"must-not-escape","run_s":80,"play_s":66,"first_window_s":8,
        "fps":{"avg":92.75,"p50":94,"low1":66,"hitches_per_min":2},
        "mem":{"game_mib":3811,"guest_mib":6182,"host_mib":19230}}}
        """
    }

    static let line = "[steamac-vm] game frames: 30 s 93.4 FPS avg, p50 94.1, 1% low 67.1, hitches>50ms 2, long>150ms 1, longest 183 ms"
    static func main() throws {
        let iso = ISO8601DateFormatter()
        let end = iso.date(from:stamp)!
        let range = end.addingTimeInterval(-5)...end.addingTimeInterval(5)
        let match = FXGamePerformance.session(in: store(row()), ended: range, renderer: .dxmt)
        precondition(match?.fps?.average == 92.75, "Must read exact freshly ended AppID 553850 FPS")
        precondition(match?.fps?.median == 94 && match?.fps?.low1 == 66)
        precondition(match?.peakMemory?.fxWorkerFootprintMiB == 19230)
        precondition(match?.peakMemory?.guestUsedMiB == 6182 && match?.peakMemory?.steamScopeAnonMiB == 3811)
        precondition(match?.runSeconds == 80 && match?.playSeconds == 66 && match?.focusedSurface == "1816x1022")
        let projection = String(decoding: try JSONEncoder().encode(match), as: UTF8.self)
        precondition(!projection.contains("must-not-escape") && !projection.contains("private"))
        precondition(FXGamePerformance.session(in: store(row() + "," + row()), ended: range, renderer: .dxmt) == nil, "Ambiguous local ledger must not be guessed")
        precondition(FXGamePerformance.session(in: store(row("2026-12-09T22:00:00Z")), ended: range, renderer: .dxmt) == nil)
        precondition(FXGamePerformance.session(in: store(row(app: 42)), ended: range, renderer: .dxmt) == nil)
        precondition(FXGamePerformance.session(in: store(row(version: 3)), ended: range, renderer: .dxmt) == nil)
        precondition(FXGamePerformance.session(in: store(row(renderer: "vulkan")), ended: range, renderer: .dxmt) == nil)
        let unsafe = FXGamePerformance.session(in: store(row(proton: "/Volumes/private")), ended: range, renderer: .dxmt)
        precondition(unsafe?.protonVersion == nil)
        let partial = Data(("noise\n"+line+"\n"+line+"\n"+line+"\n"+line).utf8)
        let windows = FXGamePerformance.completeBridgeWindows(partial)
        precondition(windows.count == 2, "Exclude earliest overlapping aggregate and unfinished final line")
        precondition(windows.allSatisfy { $0.average == 93.4 && $0.hitchesOver50ms == 2 && $0.longestMs == 183 })
        precondition(FXGamePerformance.completeBridgeWindows(Data((line+"\n[steamac-vm] booting FX\n"+line+"\n"+line+"\n").utf8)).isEmpty)
        precondition(FXGamePerformance.completeBridgeWindows(Data((line+"\n"+line.replacingOccurrences(of:"30 s",with:"29 s")+"\n").utf8)).isEmpty)
        precondition(FXGamePerformance.completeBridgeWindows(Data(("steam overlay: "+line+"\n"+line+"\n").utf8)).isEmpty)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = dir.appendingPathComponent("fx.log")
        try Data("previous run\n".utf8).write(to: log)
        let anchor = try FXGamePerformance.captureLog(log)
        let writer = try FileHandle(forWritingTo: log)
        try writer.seekToEnd()
        try writer.write(contentsOf: partial)
        try writer.close()
        let appended = try FXGamePerformance.logAppend(log, since: anchor)
        precondition(FXGamePerformance.completeBridgeWindows(appended) == windows)
        try Data("rotated\n".utf8).write(to: log, options: .atomic)
        do { _ = try FXGamePerformance.logAppend(log, since: anchor); preconditionFailure("Must reject replacement/rotation") }
        catch {}
        let link = dir.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: log)
        do { _ = try FXGamePerformance.captureLog(link); preconditionFailure("Must reject symlink") }
        catch {}
        let fifo = dir.appendingPathComponent("not-a-log")
        precondition(mkfifo(fifo.path, 0o600) == 0)
        do { _ = try FXGamePerformance.captureLog(fifo); preconditionFailure("Must never wait on or read a FIFO") }
        catch {}
        print("FXGamePerformance: privacy projection, strict match, window continuity, restricted log reads passed")
    }
}

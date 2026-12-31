#if HD2_SHARED_CORE
@testable import LauncherFixtureCore
#endif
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

    static func completedSessionChecks(home: URL, ended: Date) throws {
        let log = FXGamePerformance.logURL(in: home)
        let ledger = FXGamePerformance.storeURL(in: home)
        for url in [log, ledger] {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        let past = "old unrelated rows\n"
        try Data(past.utf8).write(to: log)
        var info = stat()
        precondition(lstat(log.path, &info) == 0)
        let session = "4DA89C80-5B06-4EE6-8A30-D170A77A298E"
        let boot = "CA2D6446-AD23-40D3-8C02-F3CD56271304"
        func dispatch(_ version: String, renderer: String = "dxmt", duration: TimeInterval = 80) -> FXGamePerformance.Attempt {
            FXGamePerformance.Attempt(
            fxPath: "/Applications/FX.app", fxVersion: version, diskIdentity: "16777231:31",
            supervisor: "284|Wed Dec 9", guestBoot: boot, renderer: renderer, tool: renderer == "dxmt" ? GuestService.protonFX : ProtonJERelease.version,
            started: ended.addingTimeInterval(-duration - 4).timeIntervalSince1970,
            logDevice: String(info.st_dev), logInode: String(info.st_ino), logOffset: String(info.st_size)
            )!
        }
        let attempt = dispatch("1.14.1")
        var display = attempt
        let clientPID = boot.lowercased() + ":1234:56"
        display.observeDisplay(["renderer": .string("dxmt_confirmed"), "renderer_process": .string(clientPID),
                                "clientWidth": .number(1920), "clientHeight": .number(1080),
                                "spatialRequested": .bool(true)], process: clientPID)
        precondition(display.spatialOutput(surface: "3840x2160") == nil)
        display.observeRenderer(dxmt: clientPID, vkd3d: nil, live: [clientPID])
        precondition(display.spatialOutput(surface: "1920x1080") == nil)
        precondition(display.spatialOutput(surface: "3840x2160") == true)
        display.observeRenderer(dxmt: nil, vkd3d: clientPID, live: [clientPID])
        precondition(display.spatialOutput(surface: "3840x2160") == nil)
        // The balanced preset has no scaler. A 4K surface alone is
        // insufficient, even when a DXMT client has been attributed.
        var balanced = attempt
        balanced.observeRenderer(dxmt: clientPID, vkd3d: nil, live: [clientPID])
        var sample: [String: JSONValue] = [
            "renderer": .string("dxmt_confirmed"), "renderer_process": .string(clientPID),
            "clientWidth": .number(2560), "clientHeight": .number(1440)
        ]
        balanced.observeDisplay(sample, process: clientPID)
        precondition(balanced.spatialOutput(surface: "3840x2160") == nil)
        sample["spatialRequested"] = .bool(false)
        balanced.observeDisplay(sample, process: clientPID)
        precondition(balanced.spatialOutput(surface: "2560x1440") == false)
        precondition(balanced.spatialOutput(surface: "3840x2160") == nil)
        sample["spatialRequested"] = .bool(true)
        balanced.observeDisplay(sample, process: clientPID)
        precondition(balanced.spatialOutput(surface: nil) == nil)
        precondition(balanced.spatialOutput(surface: "3840x2160") == true)
        precondition(attempt.matches(fxPath: "/Applications/FX.app", diskIdentity: "16777231:31", supervisor: "284|Wed Dec 9", guestBoot: boot))
        precondition(!attempt.matches(fxPath: "/Applications/FX.app", diskIdentity: "16777231:32", supervisor: "284|Wed Dec 9", guestBoot: boot))
        precondition(!attempt.matches(fxPath: "/Applications/FX.app", diskIdentity: "16777231:31", supervisor: "284|Wed Dec 9", guestBoot: nil))

        let range = ended.addingTimeInterval(-4)...ended.addingTimeInterval(6)
        let start = "[steamac-vm] game stats: 553850 started (first focus)\n"
        let end = "[steamac-vm] game stats: 553850 ended (exit): ran 80 s, played 66 s, window yes, 92.8 FPS avg, 1% low 66.0, host peak 19230 MiB"
        let body = past + start + line + "\n" + line + "\n"
        let approvedRow = row().replacingOccurrences(of: "\"sid\":\"must-not-escape\"",
            with: "\"sid\":\"\(session)\",\"launcher\":\"1.14.1\"")
        try store(approvedRow).write(to: ledger, options: .atomic)
        func record() throws -> FXGamePerformance.Record? {
            try FXGamePerformance.completedRecord(for: attempt, ended: range, home: home)
        }
        func checkNoRecord() throws {
            let result = try record()
            precondition(result == nil)
        }
        try Data((body + end).utf8).write(to: log)
        try checkNoRecord() // unfinished line
        try Data((body + end + "\n").utf8).write(to: log)
        let valid = try record()
        precondition(valid?.average == 92.75 && valid?.low1 == 66 && valid?.renderer == .dxmt)
        let focus = "[steamac-vm] input: guest focus game(553850)\n"
        let steam = "[steamac-vm] input: guest focus steam\n"
        let on = "[steamac-vm] frame generation: on, game 60 FPS, screen 119 FPS, limit 60 FPS\n"
        let off = "[steamac-vm] frame generation: off, the game is too fast, game 84 FPS, screen 83 FPS, limit 60 FPS\n"
        let events = focus + start + steam + focus + on + steam
        let official = dispatch("1.14.0")
        try store(approvedRow.replacingOccurrences(of: "1.14.1", with: "1.14.0")).write(to: ledger)
        func snapshot(_ events: String) throws -> FXGamePerformance.Record? {
            try Data((past + events + end + "\n").utf8).write(to: log)
            return try FXGamePerformance.completedRecord(for: official, ended: range, home: home)
        }
        let measured = try snapshot(events)
        precondition(measured?.generation == .init(enabled: true, game: 60, screen: 119, limit: 60))
        precondition(FXGamePerformance.Record.restore(from: measured?.encoded()) == measured)
        let layer = "[steamac-vm] display pacing: perf sample; host mode=3840x2160 guest-layer={3632x2044} game-visible=true game-layers=[ObjectIdentifier(0x12) 1920x1080 hidden=false sync=false drawables=2 timeout=true]; scanout perf shown is estimated, not DXMT game presentation timing\n"
        let upscaled = layer.replacingOccurrences(of: "1920x1080", with: "3840x2160")
        func layerSnapshot(_ sample: String, confirmed: Bool = true) throws -> FXGamePerformance.Record? {
            var attempt = official
            if confirmed { attempt.observeRenderer(dxmt: clientPID, vkd3d: nil, live: [clientPID]) }
            attempt.observeDisplay(["renderer": .string("dxmt_confirmed"), "renderer_process": .string(clientPID),
                                    "clientWidth": .number(1920), "clientHeight": .number(1080),
                                    "spatialRequested": .bool(true)], process: clientPID)
            try Data((past + focus + start + sample + end + "\n").utf8).write(to: log)
            return try FXGamePerformance.completedRecord(for: attempt, ended: range, home: home)
        }
        let empty = "[steamac-vm] display pacing: perf sample; game-visible=true game-layers=[]; idle\n"
        let nativeLayer = try layerSnapshot(empty + layer + layer)
        precondition(nativeLayer?.gameLayer == "1920x1080" && nativeLayer?.focusedSurface == "1816x1022")
        precondition(nativeLayer?.spatialOutput == nil)
        let scaledLayer = try layerSnapshot(upscaled)
        precondition(scaledLayer?.gameLayer == "3840x2160" && scaledLayer?.spatialOutput == true)
        precondition(FXGamePerformance.Record.restore(from: scaledLayer?.encoded()) == scaledLayer)
        for events in ["", steam + layer, layer + upscaled,
                       layer.replacingOccurrences(of: "hidden=false", with: "hidden=true"),
                       layer.replacingOccurrences(of: "1920x1080", with: "0x0"),
                       layer.replacingOccurrences(of: "]; ", with: ", ObjectIdentifier(0x13) 3840x2160 hidden=false]; ")] {
            let ambiguous = try layerSnapshot(events)
            precondition(ambiguous != nil && ambiguous?.gameLayer == nil && ambiguous?.spatialOutput == nil)
        }
        let unverified = try layerSnapshot(layer, confirmed: false)
        precondition(unverified?.gameLayer == nil)
        let reset = try snapshot(events + focus + off)
        precondition(reset?.generation == .init(enabled: false, game: 84, screen: 83, limit: 60, fallback: .tooFast))
        for (why, reason) in [("off, the game is too slow", "tooSlow"), ("off, picture format not supported", "format"),
                              ("off, MetalFX failed", "initialization"), ("off in VR", "vr")] {
            let line = "[steamac-vm] frame generation: \(why), game 10 FPS, screen 20 FPS, limit 60 FPS"
            precondition(FXGamePerformance.OfficialSample.parse(line[...])?.fallback?.rawValue == reason)
        }
        precondition(measured?.environment != nil && reset?.environment == measured?.environment)
        let partial = try snapshot(focus + start + on + on.replacingOccurrences(of: "119", with: "68"))
        precondition(partial?.generation?.screen == 68)
        let reboot = try snapshot(events + "[steamac-vm] ---- FX Steam Launcher started ----\n")
        precondition(reboot == nil)
        do {
            let focusOnly = approvedRow.replacingOccurrences(of: "1.14.1", with: "1.14.0")
                .replacingOccurrences(of: "\"gfx\":\"dxmt\"", with: "\"vm\":{\"wmtr\":true}")
            let question = "[steamac-vm] game stats: asking whether to share\n"
            let consent = question + "[steamac-vm] game stats: the user chose to share\n" +
                "[steamac-vm] game stats: sharing on\n[steamac-vm] game stats: session 4DA89C80 of 553850 sent\n"
            func replay(_ attempt: FXGamePerformance.Attempt, _ row: String, _ suffix: String) throws -> FXGamePerformance.Record? {
                try store(row).write(to: ledger)
                try Data((past + events + end + "\n" + suffix).utf8).write(to: log)
                return try FXGamePerformance.completedRecord(for: attempt, ended: range, home: home)
            }
            let game = boot.lowercased() + ":6603:6623"
            var bound = official
            let missing = try replay(bound, focusOnly, question)
            precondition(missing == nil && FXGamePerformance.session(in: store(focusOnly), ended: range, renderer: .dxmt) == nil)
            for invalid in ["unverified", UUID().uuidString + ":6603:6623", boot.lowercased() + ":0:6623", game] {
                bound.observeRenderer(dxmt: invalid, vkd3d: nil, live: invalid == game ? [] : [invalid])
                let unconfirmed = try replay(bound, focusOnly, "")
                precondition(unconfirmed == nil)
            }
            bound.observeRenderer(dxmt: game, vkd3d: nil, live: [game])
            for suffix in ["", question, consent, question + "[steamac-vm] game stats: the user chose not to share\n"] {
                let restored = try replay(bound, focusOnly, suffix)
                precondition(restored == measured)
            }
            // A focus-first DX11 title can finish in FX 21 s after process
            // exit, with the row becoming readable another 17 s later.
            let last = ended.addingTimeInterval(-21.3)
            let exit = ended.addingTimeInterval(-16)
            func window(_ now: Date) -> ClosedRange<Date>? {
                FXGamePerformance.completionWindow(lastSeen: last, confirmedEnd: exit, now: now)
            }
            precondition(window(exit)?.contains(ended) == false && window(last) == nil)
            let late = window(ended.addingTimeInterval(17))!
            precondition(late.lowerBound == ended.addingTimeInterval(-22) && late.upperBound == ended.addingTimeInterval(8))
            precondition(!late.contains(ended.addingTimeInterval(9)) && window(ended.addingTimeInterval(45)) == late)
            precondition(FXGamePerformance.completionWindow(lastSeen: last, confirmedEnd: last.addingTimeInterval(31),
                                                           now: ended.addingTimeInterval(30)) == nil)
            let restored = try FXGamePerformance.completedRecord(for: bound, ended: late, home: home)
            precondition(restored == measured)
            // Replay the long Steam tail after a confirmed title exit. An
            // unrelated short run starting after the last sighting is invalid.
            let sighting = ended.addingTimeInterval(-86)
            let stopped = sighting.addingTimeInterval(12)
            let checked = stopped.addingTimeInterval(90)
            let unseen = FXGamePerformance.completionWindow(lastSeen: sighting, confirmedEnd: stopped,
                                                            now: checked, attempt: official)!
            precondition(!unseen.contains(ended))
            let delayed = FXGamePerformance.completionWindow(lastSeen: sighting, confirmedEnd: stopped,
                                                             now: checked, attempt: bound)!
            precondition(delayed.contains(ended))
            let tooShort = try FXGamePerformance.completedRecord(for: bound, ended: delayed, home: home)
            precondition(tooShort == nil)
            var longRun = dispatch("1.14.0", duration: 252)
            longRun.observeRenderer(dxmt: game, vkd3d: nil, live: [game])
            let longRow = focusOnly.replacingOccurrences(of: "\"run_s\":80", with: "\"run_s\":252")
            let extendedLog = (past + events + end.replacingOccurrences(of: "ran 80 s", with: "ran 252 s") + "\n")
            try Data(extendedLog.utf8).write(to: log)
            try store(longRow).write(to: ledger)
            let observed = try FXGamePerformance.completedRecord(for: longRun, ended: delayed, home: home)
            precondition(observed?.runSeconds == 252 && observed?.generation == measured?.generation)
            let weak = try FXGamePerformance.completedRecord(for: official, ended: delayed, home: home)
            precondition(weak == nil)
            precondition(FXGamePerformance.session(in: store(longRow), ended: delayed, renderer: .dxmt) == nil)
            try store(longRow + "," + longRow).write(to: ledger)
            let duplicate = try FXGamePerformance.completedRecord(for: longRun, ended: delayed, home: home)
            precondition(duplicate == nil)
            let capped = FXGamePerformance.completionWindow(lastSeen: sighting, confirmedEnd: stopped,
                                                            now: stopped.addingTimeInterval(200), attempt: longRun)!
            precondition(capped.upperBound == sighting.addingTimeInterval(120))
            precondition(FXGamePerformance.completionRetryDelays.reduce(0, +) >= 120)
            for suffix in [consent + start, question + end + "\n", question + "[steamac-vm] game stats: 42 started\n",
                           "[steamac-vm] game stats: cannot save file\n", "[steamac-vm] game stats: unknown event\n"] {
                let ambiguous = try replay(bound, focusOnly, suffix)
                precondition(ambiguous == nil)
            }
            for different in [focusOnly.replacingOccurrences(of: "\"wmtr\":true", with: "\"wmtr\":false"),
                              focusOnly.replacingOccurrences(of: "\"wmtr\":true", with: "\"other\":true"),
                              focusOnly.replacingOccurrences(of: "\"vm\":", with: "\"gfx\":\"vulkan\",\"vm\":"),
                              focusOnly.replacingOccurrences(of: "1.14.0", with: "1.12.1")] {
                let conflict = try replay(bound, different, question)
                precondition(conflict == nil)
            }
            let another = boot.lowercased() + ":6604:6680"
            var changed = bound
            changed.observeRenderer(dxmt: another, vkd3d: nil, live: [another])
            let replaced = try replay(changed, focusOnly, "")
            precondition(replaced == nil)
            bound.observeRenderer(dxmt: nil, vkd3d: game, live: [game])
            let contradicted = try replay(bound, focusOnly, "")
            precondition(contradicted == nil)
            var dx12 = dispatch("1.14.0", renderer: "vulkan")
            dx12.observeRenderer(dxmt: nil, vkd3d: game, live: [game])
            let dx12Record = try replay(dx12, focusOnly.replacingOccurrences(of: "\"wmtr\":true", with: "\"wmtr\":false"), question)
            precondition(dx12Record?.renderer == .vulkan && dx12Record?.generation == measured?.generation)
            let wrongHost = try replay(dx12, focusOnly, question)
            precondition(wrongHost == nil)
            try store(approvedRow.replacingOccurrences(of: "1.14.1", with: "1.14.0")).write(to: ledger)
        }
        for invalid in [start + on, focus + on + start, focus + start + steam + on,
                        start + focus.replacingOccurrences(of: "553850", with: "42") + on,
                        focus + start + on.replacingOccurrences(of: "119", with: "0"),
                        focus + start + on + on.replacingOccurrences(of: "119", with: "10001"),
                        focus + start + on.replacingOccurrences(of: "screen", with: "shown"),
                        focus + start + on.replacingOccurrences(of: "on,", with: "unknown,")] {
            let scoped = try snapshot(invalid)
            precondition(scoped != nil && scoped?.generation == nil)
        }
        var badSample = measured!
        badSample.generation = .init(enabled: false, game: -1, screen: 83, limit: 60)
        precondition(FXGamePerformance.Record.restore(from: badSample.encoded()) == nil)
        try store(approvedRow).write(to: ledger)
        try Data((body + end + "\n").utf8).write(to: log)
        precondition(valid?.runSeconds == 80 && valid?.focusedSurface == "1816x1022" && valid?.protonVersion == "11.0-100")
        precondition(valid?.longFrameCount == 1 && valid?.longFrameWindowSeconds == 30)
        precondition(valid?.hitchCountOver50ms == 2 && valid?.longestFrameMs == 183)
        // Only the attributed windows after the first aggregate are counted;
        // the longest frame is measured, not inferred from average FPS.
        let additional = line.replacingOccurrences(of: "hitches>50ms 2", with: "hitches>50ms 7")
            .replacingOccurrences(of: "longest 183 ms", with: "longest 712 ms")
        try Data((body + additional + "\n" + end + "\n").utf8).write(to: log)
        let two = try record()
        precondition(two?.hitchCountOver50ms == 9 && two?.longestFrameMs == 712 && two?.longFrameWindowSeconds == 60)
        try Data((past + start + line + "\n" + end + "\n").utf8).write(to: log)
        let one = try record()
        precondition(one != nil && one?.hitchCountOver50ms == nil && one?.longestFrameMs == nil)

        let persisted = valid!.encoded()!
        precondition(FXGamePerformance.Record.restore(from: persisted) == valid)
        let persistedText = String(decoding: persisted, as: UTF8.self)
        precondition(!persistedText.contains(session) && !persistedText.contains("private") && !persistedText.contains("16777231"))
        var older = try JSONSerialization.jsonObject(with: persisted) as! [String: Any]
        older.removeValue(forKey: "hitchCountOver50ms")
        older.removeValue(forKey: "longestFrameMs")
        let restoredOlder = FXGamePerformance.Record.restore(from: try JSONSerialization.data(withJSONObject: older))
        precondition(restoredOlder?.average == valid?.average && restoredOlder?.longFrameCount == 1
                     && restoredOlder?.hitchCountOver50ms == nil && restoredOlder?.longestFrameMs == nil)
        older["hitchCountOver50ms"] = 8
        let brokenOlder = try JSONSerialization.data(withJSONObject: older)
        precondition(FXGamePerformance.Record.restore(from: brokenOlder) == nil)
        let tampered = persistedText.replacingOccurrences(of: "\"longFrameWindowSeconds\":30", with: "\"longFrameWindowSeconds\":81")
        precondition(FXGamePerformance.Record.restore(from: Data(tampered.utf8)) == nil)
        precondition(FXGamePerformance.Record.restore(from: Data("partial".utf8)) == nil)

        try Data((body + start + end + "\n").utf8).write(to: log)
        try checkNoRecord() // second matching session
        try Data((body + "[steamac-vm] booting another FX\n" + end + "\n").utf8).write(to: log)
        try checkNoRecord()
        try Data((past + "[steamac-vm] game stats: 42 started\n" + start + end + "\n").utf8).write(to: log)
        try checkNoRecord()
        try Data((body + end + "\n").utf8).write(to: log)
        try store(approvedRow + "," + approvedRow).write(to: ledger, options: .atomic)
        try checkNoRecord()
        try store(approvedRow.replacingOccurrences(of: "\"launcher\":\"1.14.1\"", with: "\"launcher\":\"1.14.2\"")).write(to: ledger)
        try checkNoRecord()
        try store(approvedRow.replacingOccurrences(of: "\"avg\":92.75", with: "\"avg\":11.0")).write(to: ledger)
        try checkNoRecord()
        try store(approvedRow.replacingOccurrences(of: "\"end\":\"exit\"", with: "\"end\":\"shutdown\"")).write(to: ledger)
        try Data((body + end.replacingOccurrences(of: "(exit)", with: "(shutdown)") + "\n").utf8).write(to: log)
        let shutdown = try record()
        precondition(shutdown == valid, "A verified shutdown record is usable without claiming a normal exit")

        try Data((body + end + "\n").utf8).write(to: log, options: .atomic)
        do { _ = try record(); preconditionFailure("Must reject a rotated FX log") }
        catch FXGamePerformance.ReadError.discontinuity {}
    }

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
        let excessiveHitches = line.replacingOccurrences(of: "hitches>50ms 2", with: "hitches>50ms 9223372036854775807")
        precondition(FXGamePerformance.completeBridgeWindows(Data((line+"\n"+excessiveHitches+"\n").utf8)).isEmpty)

        let lengthySummary = line.replacingOccurrences(of: "hitches>50ms 2", with: "hitches>50ms 0")
            .replacingOccurrences(of: "longest 183 ms", with: "longest 1846 ms")
        let validLong = FXGamePerformance.completeBridgeWindows(Data((line+"\n"+lengthySummary+"\n").utf8))
        precondition(validLong.count == 1 && validLong.first?.hitchesOver50ms == 0
                     && validLong.first?.longFrames150To2000ms == 1 && validLong.first?.longestMs == 1846,
                     "FX's separate cadence and long-frame counters can legitimately diverge")
        let midnight = iso.date(from: "2026-12-09T16:00:00Z")!
        let slice = midnight.addingTimeInterval(-1)...midnight.addingTimeInterval(4)
        let transition =
            """
            not FX: [steamac-vm] game frames: long frame 1999 ms ending at 00:00:00.002
            [steamac-vm] game frames: long frame 220 ms ending at 23:59:57.100
            [steamac-vm] game frames: long frame 1846 ms ending at 23:59:59.200
            [steamac-vm] game frames: long frame 1000 ms ending at 00:00:00.200 (2 more since the last one logged)
            [steamac-vm] game frames: long frame 2000 ms ending at 00:00:02.000
            [steamac-vm] game frames: long frame 310 ms ending at 00:00:08.000
            [steamac-vm] game frames: long frame 200 ms ending at 00:00:03.500
            """
        let transitionRows = FXGamePerformance.transitionLongFrames(Data(transition.utf8), within: slice, fixedUTCOffsetSeconds: 28_800)
        precondition(transitionRows?.map { $0.durationMs } == [1846, 1000, 2000], "bounded midnight interval, no unfinished row")
        precondition(transitionRows?.map { $0.roundedOverOneSecond } == [true, false, true])
        precondition(transitionRows?.map { $0.approximateStartBeforeSlice } == [true, false, false])
        precondition(transitionRows?.map { $0.omittedSincePreviousLog } == [0, 2, 0])
        precondition(abs((transitionRows?[1].ended.timeIntervalSince(midnight) ?? 100) - 0.2) < 0.001)
        let change = transition + "\n[steamac-vm] game stats: 553850 ended (exit)\n"
        precondition(FXGamePerformance.transitionLongFrames(Data(change.utf8), within: slice, fixedUTCOffsetSeconds: 28_800) == nil)
        let malformed = Data("[steamac-vm] game frames: long frame 250 ms ending at 25:01:00.200\n".utf8)
        precondition(FXGamePerformance.transitionLongFrames(malformed, within: slice, fixedUTCOffsetSeconds: 28_800) == nil)
        precondition(FXGamePerformance.transitionLongFrames(Data(transition.utf8),
            within: midnight...midnight.addingTimeInterval(181), fixedUTCOffsetSeconds: 28_800) == nil)
        precondition(FXGamePerformance.transitionLongFrames(Data(transition.utf8), within: slice, fixedUTCOffsetSeconds: 1) == nil)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try completedSessionChecks(home: dir, ended: end)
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
        print("FXGamePerformance: bounded exit attribution, latest-record persistence projection, strict matches and restricted log reads passed")
    }
}

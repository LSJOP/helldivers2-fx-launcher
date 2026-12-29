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
        func dispatch(_ version: String, renderer: String = "dxmt") -> FXGamePerformance.Attempt {
            FXGamePerformance.Attempt(
            fxPath: "/Applications/FX.app", fxVersion: version, diskIdentity: "16777231:31",
            supervisor: "284|Wed Dec 9", guestBoot: boot, renderer: renderer, tool: "steamac-dxmt-hd2fx-je",
            started: ended.addingTimeInterval(-84).timeIntervalSince1970,
            logDevice: String(info.st_dev), logInode: String(info.st_ino), logOffset: String(info.st_size)
            )!
        }
        let attempt = dispatch("1.10.1")
        precondition(attempt.matches(fxPath: "/Applications/FX.app", diskIdentity: "16777231:31", supervisor: "284|Wed Dec 9", guestBoot: boot))
        precondition(!attempt.matches(fxPath: "/Applications/FX.app", diskIdentity: "16777231:32", supervisor: "284|Wed Dec 9", guestBoot: boot))
        precondition(!attempt.matches(fxPath: "/Applications/FX.app", diskIdentity: "16777231:31", supervisor: "284|Wed Dec 9", guestBoot: nil))

        let range = ended.addingTimeInterval(-4)...ended.addingTimeInterval(6)
        let start = "[steamac-vm] game stats: 553850 started (first focus)\n"
        let end = "[steamac-vm] game stats: 553850 ended (exit): ran 80 s, played 66 s, window yes, 92.8 FPS avg, 1% low 66.0, host peak 19230 MiB"
        let body = past + start + line + "\n" + line + "\n"
        let approvedRow = row().replacingOccurrences(of: "\"sid\":\"must-not-escape\"",
            with: "\"sid\":\"\(session)\",\"launcher\":\"1.10.1\"")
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
        frameGenerationChecks(record: valid)
        let focus = "[steamac-vm] input: guest focus game(553850)\n"
        let steam = "[steamac-vm] input: guest focus steam\n"
        let on = "[steamac-vm] frame generation: on, game 60 FPS, screen 119 FPS, limit 60 FPS\n"
        let off = "[steamac-vm] frame generation: off, the game is too fast, game 84 FPS, screen 83 FPS, limit 60 FPS\n"
        let events = focus + start + steam + focus + on + steam
        try Data((past + events + end + "\n").utf8).write(to: log)
        let legacy = try record()
        precondition(legacy != nil && legacy?.generation == nil)
        let official = dispatch("1.14.0")
        try store(approvedRow.replacingOccurrences(of: "1.10.1", with: "1.14.0")).write(to: ledger)
        func snapshot(_ events: String) throws -> FXGamePerformance.Record? {
            try Data((past + events + end + "\n").utf8).write(to: log)
            return try FXGamePerformance.completedRecord(for: official, ended: range, home: home)
        }
        let measured = try snapshot(events)
        precondition(measured?.generation == .init(enabled: true, game: 60, screen: 119, limit: 60))
        precondition(FXGamePerformance.Record.restore(from: measured?.encoded()) == measured)
        let reset = try snapshot(events + focus + off)
        precondition(reset?.generation == .init(enabled: false, game: 84, screen: 83, limit: 60))
        let partial = try snapshot(focus + start + on + on.replacingOccurrences(of: "119", with: "68"))
        precondition(partial?.generation?.screen == 68)
        let reboot = try snapshot(events + "[steamac-vm] ---- FX Steam Launcher started ----\n")
        precondition(reboot == nil)
        do {
            let focusOnly = approvedRow.replacingOccurrences(of: "1.10.1", with: "1.14.0")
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
            try store(approvedRow.replacingOccurrences(of: "1.10.1", with: "1.14.0")).write(to: ledger)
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
        try store(approvedRow.replacingOccurrences(of: "\"launcher\":\"1.10.1\"", with: "\"launcher\":\"1.10.2\"")).write(to: ledger)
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

    static func frameGenerationChecks(record: FXGamePerformance.Record?) {
        typealias FG = FXGamePerformance.FrameGeneration
        let suite = "FXGamePerformanceChecks." + UUID().uuidString
        let first = UserDefaults(suiteName: suite)!
        defer { first.removePersistentDomain(forName: suite) }
        precondition(!FG.requested(defaults: first, isBeta: true))
        FG.setRequested(true, defaults: first, isBeta: false)
        precondition(!FG.requested(defaults: first, isBeta: true))
        FG.setRequested(true, defaults: first, isBeta: true)
        precondition(!FG.quality(defaults: first, isBeta: true))
        FG.setQuality(true, defaults: first, isBeta: false)
        precondition(!FG.quality(defaults: first, isBeta: true))
        FG.setQuality(true, defaults: first, isBeta: true)
        let reopened = UserDefaults(suiteName: suite)!
        precondition(FG.quality(defaults: reopened, isBeta: true))
        precondition(!FG.quality(defaults: reopened, isBeta: false))
        precondition(FG.requested(defaults: reopened, isBeta: true))
        precondition(!FG.requested(defaults: reopened, isBeta: false))
        FG.setRequested(false, defaults: reopened, isBeta: true)
        precondition(!FG.requested(defaults: first, isBeta: true))

        precondition(FG.quality(defaults: first, isBeta: true))
        FG.setQuality(false, defaults: reopened, isBeta: true)
        precondition(!FG.quality(defaults: first, isBeta: true))
        precondition(FG.shouldRefreshStatus(visible: true, active: false, dashboard: true, detail: "frameRate"))
        precondition(!FG.shouldRefreshStatus(visible: false, active: false, dashboard: true, detail: "frameRate"))
        precondition(!FG.shouldRefreshStatus(visible: true, active: false, dashboard: false, detail: "frameRate"))
        precondition(!FG.shouldRefreshStatus(visible: true, active: false, dashboard: true, detail: "graphics"))
        precondition(FG.shouldRefreshStatus(visible: true, active: true, dashboard: true, detail: nil))
        // JE+DX11, JE+DX12 and FX+Vulkan all queue the checked handoff.
        for (fx, dxmt) in [(false, true), (false, false), (true, false)] {
            precondition(FG.route(protonFX: fx, dxmt: dxmt, compatible: true, admitted: false) == .switchOnLaunch)
        }
        precondition(FG.route(protonFX: true, dxmt: true, compatible: false, admitted: true) == .switchOnLaunch)
        precondition(FG.route(protonFX: true, dxmt: true, compatible: true, admitted: false) == .verifyOnLaunch)
        precondition(FG.route(protonFX: true, dxmt: true, compatible: true, admitted: true) == .live)
        precondition(FG.launchState(stage: "DownloadingProtonFX", activation: nil) == .deploying)
        precondition(FG.launchState(stage: "PreparingDXMT", activation: .deploying) == .switching)
        precondition(FG.launchState(stage: "LaunchingGame", activation: .deploying) == .initializing)
        precondition(FG.launchState(stage: "LaunchingGame", activation: .waitingForGame) == .waitingForGame)
        func displayed(_ current: FG.State?, _ activation: FG.State? = nil,
                       pending: Bool = false, version: String? = FG.bundledVersion) -> FG.State {
            FG.requestedState(runtime: current, verifiedVersion: version, activation: activation,
                              pending: pending, needsLaunch: true)
        }
        precondition(displayed(.running, version: nil) == .waitingForComponent)
        precondition(displayed(.running, pending: true) == .running)
        precondition(displayed(.fallback, pending: true) == .fallback)
        precondition(displayed(.unsupported, pending: true) == .unsupported)
        precondition(displayed(.prefixFailed) == .prefixFailed)
        precondition(displayed(.off) == .nextLaunch)
        precondition(displayed(nil, .waitingForGame) == .waitingForGame)
        precondition(displayed(nil, .waitingForGame, pending: true) == .nextLaunch)
        var session = FG.ControlSession()
        session.observe("first", established: false)
        precondition(!session.canRequest("first", playing: true))
        session.observe("first", established: true)
        session.observe("first", established: false)
        precondition(session.canRequest("first", playing: true))
        precondition(!session.canRequest("first", playing: false))
        precondition(!session.canRequest(nil, playing: true))
        session.observe("replacement", established: false)
        precondition(!session.canRequest("first", playing: true))
        precondition(!session.canRequest("replacement", playing: true))
        session.observe("replacement", established: true)
        session.observe(nil, established: false)
        precondition(!session.canRequest("replacement", playing: true))
        for mask in 0..<64 {
            let status = FG.generation(active: mask & 1 != 0, requested: mask & 2 != 0,
                                       supported: mask & 4 != 0, admitted: mask & 8 != 0,
                                       presented: mask & 16 != 0, qualityMatches: mask & 32 != 0,
                                       version: FG.bundledVersion)
            precondition((status == .running) == (mask == 63), "Only a complete, current presentation qualifies")
        }
        precondition(FG.generation(active: true, requested: true, supported: true, admitted: true,
                                   presented: true, qualityMatches: true, version: "0.0.0") == .componentFailed)
        precondition(FG.activation("preparing_components") == .deploying)
        precondition(FG.activation("initializing_host") == .initializing)
        precondition(FG.activation("host_status") == .hostFailed)
        precondition(FG.activation("prefix_dependency") == .prefixFailed)
        precondition(FG.activation("guest_pair") == .componentFailed)
        precondition(FG.activation("guest_not_armed") == .sessionFailed)
        precondition(FG.activation("monitor_rejected") == .sessionFailed)
        precondition(FG.activation("monitor_started") == .waitingForGame)
        precondition(FG.state(requested: false, acceptedRuntime: .running) == .off)
        precondition(FG.state(requested: true, acceptedRuntime: nil) == .waitingForComponent)
        for runtime: FG.State in [.waitingForGame, .running, .fallback, .unsupported] {
            precondition(FG.state(requested: true, acceptedRuntime: runtime) == .waitingForComponent,
                         "Uncertified runtime must never be presented as active")
        }
        precondition(FG.state(requested: true, acceptedRuntime: .running, verifiedVersion: "0.0.0") == .waitingForComponent)
        do {
            precondition(FG.state(requested: true, acceptedRuntime: .running, verifiedVersion: FG.bundledVersion) == .running)
            precondition(FG.state(requested: false, acceptedRuntime: .running, verifiedVersion: FG.bundledVersion) == .off)
        }
        if let record {
            let verified = FG.CompletedDisplayRates(sessionRecordID: record.id, minimum: nil,
                maximum: nil, original: 60, generated: nil, final: nil)
            precondition(verified.matches(record))
            precondition(!verified.matches(nil))
            let unrelated = FG.CompletedDisplayRates(sessionRecordID: "unrelated", minimum: nil,
                maximum: nil, original: 60, generated: 60, final: 120)
            precondition(!unrelated.matches(record))
            let invalid = FG.CompletedDisplayRates(sessionRecordID: record.id, minimum: 99,
                maximum: 20, original: nil, generated: nil, final: nil)
            precondition(!invalid.matches(record))
        }
    }

    static func componentChecks() throws {
        typealias C = FXFGComponent
        precondition(!C.safePath("../escape") && !C.safePath("/root") && !C.safePath("a//b"))
        precondition(C.safePath("resources/FXFGInputs.metallib"))
        precondition(C.safeVersion("1.2.3-beta.1") && !C.safeVersion("../../x"))
    }

    static func main() throws {
        try componentChecks()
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

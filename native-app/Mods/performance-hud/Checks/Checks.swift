import Darwin
import Foundation

@main struct Checks {
    static func main() async throws {
        // Isolated inputs. This program has no game, worker or telemetry provider.
        let a = FXPanelValue("帧生成已开启：游戏绘制 60 FPS，屏幕显示 116。")!
        let b = FXPanelValue("帧生成已开启：游戏绘制 60 FPS，屏幕显示 119。")!
        var obs = Observation()
        obs.ingest("[steamac-vm] input: guest focus game(553850)", at: nil)
        obs.ingest("[steamac-vm] game stats: 553850 started", at: nil)
        var source = Freshness()
        source.suspend(1)
        precondition(source.read(at: 1.1, panel: a, obs: obs, setting: true).screen == nil)
        let v = source.read(at: 2, panel: b, obs: obs, setting: true)
        let reader1 = v
        let reader2 = v
        precondition(reader1 == reader2 && reader2.screen == 119 && source.sequence == 1)
        precondition(source.read(at: 2.1, panel: nil, obs: obs, setting: nil).screen == 119)
        precondition(source.read(at: 2.4, panel: b, obs: obs, setting: true).screen == 119)
        precondition(source.read(at: 5, panel: b, obs: obs, setting: true).screen == nil && source.sequence == 1)
        source.suspend(6)
        obs.ingest("[steamac-vm] frame generation: on, game 60 FPS, screen 110 FPS, limit 60 FPS", at: 6.2)
        precondition(source.read(at: 6.5, panel: nil, obs: obs, setting: false).screen == 110)
        precondition(
            source.read(at: 6.6, panel: nil, obs: obs, setting: false).screen == 110 && source.sequence == 1)
        precondition(source.read(at: 9.3, panel: nil, obs: obs, setting: false).state == .globalOff)
        source.suspend(10)
        precondition(source.read(at: 10.2, panel: b, obs: obs).screen == nil)
        obs.eventTime = 22
        precondition(source.read(at: 11, panel: b, obs: obs).screen == nil)
        print(
            "PASS fixture: transitions, stale and repeated values, event priority, future and previous-generation rejection, two independent readers"
        )
        for width in [1280.0, 1816, 1920] {
            let viewport = CGRect(x: -1200, y: 0, width: width, height: width * 9 / 16)
            for mode in Mode.allCases {
                for z in Zone.allCases {
                    var o = Options()
                    o.zone = z
                    o.mode = mode
                    guard let result = Layout.fit(viewport, o) else {
                        print("Unexpected hidden panel", width, mode, z)
                        exit(1)
                    }
                    precondition(viewport.contains(result.rect))
                    if mode != .detailed {
                        precondition(abs(result.rect.midX - viewport.midX) <= 1 && result.rect.minY == 6)
                        precondition(
                            result.gap * result.rect.width / result.design.width >= width
                                * (z == .mission ? 0.30 : 0.10))
                    } else if z == .mission {
                        precondition(result.rect.maxX < viewport.midX - width * 0.08)
                    }
                    o.x = 0.92
                    o.y = 0.96
                    precondition(Layout.fit(viewport, o)?.rect == result.rect)
                }
            }
        }
        print(
            "PASS fixture: 18 viewport / zone / mode combinations, centered safe gap, unsafe custom coordinates rejected"
        )
        let base = ManagedPath.url(URL(fileURLWithPath: CommandLine.arguments[1]))!
        let legacy = base.appendingPathComponent("old.json")
        let o = try Options.read(legacy)
        precondition(o.zone == .ship && o.font == 15 && !o.gpu)
        let url = base.appendingPathComponent("lifecycle")
        let past = """
            [steamac-vm] input: guest focus game(553850)
            [steamac-vm] game stats: 553850 started
            [steamac-vm] frame generation: on, game 30 FPS, screen 57 FPS, limit 30 FPS

            """
        try Data(past.utf8).write(to: url)
        var info = stat()
        precondition(lstat(url.path, &info) == 0)
        let id = "\(info.st_dev):\(info.st_ino):\(info.st_size)"
        let binding = LogBinding(id)!
        #if HUD_STANDALONE
        precondition(!Standalone.validPublisher(getpid()))
        let isolated = Standalone.startPoint(url)
        precondition(isolated?.inode == binding.inode && isolated?.offset == binding.offset &&
                     isolated?.device == binding.device)
        let alias = url.appendingPathExtension("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: url)
        precondition(Standalone.startPoint(alias) == nil)
        #endif
        for invalid in ["1:2:", "0:0:0", "1:-1:2", "1:2:-4", "0:1:18446744073709551615", "1:2:3:4"] {
            precondition(LogBinding(invalid) == nil)
        }
        let log = FXLog(url.path, binding: binding)
        let history = try await log.read()
        precondition(!history.started && !history.focused && history.screen == nil)
        let stream = try FileHandle(forWritingTo: url)
        try stream.seekToEnd()
        let updates = """
            [steamac-vm] input: guest focus game(553850)
            [steamac-vm] game stats: 553850 started
            [steamac-vm] frame generation: on, game 61 FPS, screen 118 FPS, limit 61 FPS

            """
        try stream.write(contentsOf: Data(updates.utf8))
        try stream.close()
        let late = FXLog(url.path, binding: binding)
        let lateStart = try await late.read()
        precondition(lateStart.started && lateStart.focused && lateStart.screen == nil)
        await late.close()
        let active = try await log.read()
        precondition(active.started && !active.ended && active.focused && active.screen == 118)
        let out = try FileHandle(forWritingTo: url)
        try out.seekToEnd()
        try out.write(
            contentsOf: Data(
                "[steamac-vm] game stats: 553850 ended (exit)\n[steamac-vm] game stats: 553850 started\n".utf8))
        try out.close()
        let end = try await log.read()
        precondition(end.ended)
        try Data(updates.utf8).write(to: url, options: .atomic)
        do {
            _ = try await log.read()
            preconditionFailure("wrong log inode accepted")
        } catch {}
        await log.close()
        await log.close()
        print(
            "PASS fixture: legacy settings, history exclusion, delayed game start, lifecycle replacement, inode replacement, duplicate close"
        )
    }
}

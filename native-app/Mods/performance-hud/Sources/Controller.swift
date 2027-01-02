import AppKit
import Carbon.HIToolbox

@MainActor final class Controller {
    static weak var shared: Controller?
    let fx: FXWindow, config: URL, graphics: String
    var lastFull: Bool?, lastHost = -Double.infinity, statistics: HostSample?
    var hotkeys: [EventHotKeyRef] = []
    var controlsActive = false
    let window = HUDPanel(), host = HostStats()
    var options: Options
    var fresh = Freshness(), generation: Int?, lastRect: CGRect?, lastSample = -Double.infinity
    var changed = true, stop = false, menuGuard = false
    var handler: EventHandlerRef?, watcher: DispatchSourceFileSystemObject?, monitor: Any?
    var clock: Double { ProcessInfo.processInfo.systemUptime }
    var resumeTime = 0.0
    init(_ fx: FXWindow, _ url: URL, _ o: Options, _ verified: Bool) {
        self.fx = fx
        config = url
        options = o
        graphics = verified ? "DX11 / DXMT" : "路径未知"
    }
    func hide(_ reason: String) {
        if window.isVisible { window.orderOut(nil) }
        fx.stopObservation()
        fresh.suspend(clock)
        resumeTime = clock
        lastRect = nil
        lastSample = -.infinity
        lastFull = nil
        lastHost = -.infinity
        statistics = nil
        stopMenuHints()
    }
    func key(_ code: UInt32) {
        guard fx.app.isActive, settingsAreBound else { return }
        var next = options
        switch code {
        case 1:
            next.visible = menuGuard || !next.visible
            menuGuard = false
        case 2: next.mode = options.mode.next
        case 3: next.zone = options.zone == .mission ? .ship : .mission
        default: return
        }
        do {
            try next.save(config)
            apply(next)
        } catch { hide("write-failed") }
    }
    func apply(_ o: Options) {
        if !options.visible && o.visible { menuGuard = false }
        options = o
        changed = true
        if !o.visible { hide("hidden") }
    }
    func stopMenuHints() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
    func listenWhileVisible() {
        guard monitor == nil else { return }
        // Escape / map / chat only. Never subscribe while another application is in front.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
            MainActor.assumeIsolated {
                guard let self, self.window.isVisible, self.fx.app.isActive,
                    !e.isARepeat, [53, 48, 36].contains(e.keyCode)
                else { return }
                self.menuGuard = true
                self.hide("menu-precaution")
            }
        }
    }
    func bindKeys(_ enabled: Bool) {
        guard enabled != controlsActive else { return }
        controlsActive = enabled
        if !enabled {
            for ref in hotkeys { UnregisterEventHotKey(ref) }
            hotkeys.removeAll()
            stopMenuHints()
            return
        }
        guard handler != nil else { return }
        for (n, key) in [kVK_ANSI_H, kVK_ANSI_J, kVK_ANSI_K].enumerated() {
            let id = EventHotKeyID(signature: 0x4658_4844, id: UInt32(n + 1))
            var ref: EventHotKeyRef?
            let rc = RegisterEventHotKey(
                UInt32(key), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
            if rc == noErr, let ref { hotkeys.append(ref) } else { print("hotkey-unavailable-\(n+1)") }
        }
    }
    func installControls() {
        Self.shared = self
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let ok = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                var key = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &key)
                guard status == noErr, key.signature == 0x4658_4844 else { return OSStatus(eventNotHandledErr) }
                let action = key.id
                MainActor.assumeIsolated { Controller.shared?.key(action) }
                return noErr
            }, 1, &type, nil, &handler)
        if ok != noErr { print("hotkey-handler-unavailable") }
        let dir = config.deletingLastPathComponent()
        let fd = open(dir.path, O_EVTONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW_ANY)
        guard fd >= 0 else {
            stop = true
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !self.settingsAreBound {
                    self.stop = true
                    self.hide("settings-changed")
                    return
                }
                self.readSignals()
            }
        }
        source.setCancelHandler { close(fd) }
        watcher = source
        source.resume()
        readSignals()
    }

    private var settingsAreBound: Bool {
        let dir = config.deletingLastPathComponent()
        guard let watcher, ManagedPath.url(dir)?.path == dir.path else { return false }
        var handle = stat()
        var current = stat()
        return fstat(watcher.handle, &handle) == 0 && lstat(dir.path, &current) == 0
            && handle.st_dev == current.st_dev && handle.st_ino == current.st_ino
    }

    private func readSignals() {
        let dir = config.deletingLastPathComponent()
        let stopFile = dir.appendingPathComponent("stop")
        if FileManager.default.fileExists(atPath: stopFile.path) {
            stop = true
            hide("stop")
            unlink(stopFile.path)
            return
        }
        if let next = try? Options.read(config), next != options { apply(next) }
        let resume = dir.appendingPathComponent("show")
        if unlink(resume.path) == 0 { menuGuard = false }
    }

    func release() async {
        hide("closed")
        bindKeys(false)
        if let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
        watcher?.cancel()
        watcher = nil
        window.close()
        await fx.log.close()
        await host.reset()
        Self.shared = nil
    }
    func run(timeout: TimeInterval) async {
        installControls()
        var reason = "worker-ended"
        let waitUntil = clock + timeout
        let parent = getppid()
        while !fx.app.isTerminated && !stop && getppid() == parent && parent > 1 {
            guard var obs = try? await fx.log.read() else {
                reason = "log-unavailable"
                break
            }
            if obs.ended {
                reason = "game-ended"
                break
            }
            if !obs.started {
                // The game process can appear before the first focus event.
                guard clock < waitUntil else {
                    reason = "no-game"
                    break
                }
                try? await Task.sleep(for: .milliseconds(770))
                continue
            }
            if generation != obs.generation {
                generation = obs.generation
                hide("refocus")
            }
            bindKeys(obs.focused && fx.app.isActive)
            guard options.visible, !menuGuard, obs.focused, fx.app.isActive,
                let rect = fx.visibleFrame(), let layout = Layout.fit(rect, options)
            else {
                if lastRect != nil {
                    hide("background")
                    await host.reset()
                }
                try? await Task.sleep(for: .milliseconds(770))
                continue
            }
            if rect != lastRect || fx.full != lastFull || clock - lastSample > 2.4 {
                if lastRect != nil { window.orderOut(nil) }
                fresh.suspend(clock)
                fx.resetLookup()
                resumeTime = clock
                await host.reset()
                statistics = nil
                lastHost = -.infinity
                changed = true
                lastRect = rect
                lastFull = fx.full
            }
            // Check the existing label more often across Spaces to avoid missing a change.
            // Neither the graphics counters nor the host sensors are polled a second time.
            if changed || fx.needsPanelRead || clock - lastSample >= (fx.full ? 0.59 : 0.94)
                || (obs.eventTime ?? 0) > lastSample
            {
                changed = false
                lastSample = clock
                let panel = fx.panel()
                let reading = fresh.read(at: clock, panel: panel, obs: obs, setting: fx.globalFG)
                let o = options
                let hostNeeded = o.mode == .detailed || (o.mode == .standard && (o.cpu || o.gpu || o.memory))
                if hostNeeded && clock - lastHost >= 0.93 {
                    statistics = await host.sample()
                    lastHost = clock
                } else if !hostNeeded {
                    statistics = nil
                    lastHost = -.infinity
                }
                guard options == o, !menuGuard, fx.app.isActive, !stop, clock - lastSample < 1 else {
                    hide("stale-context")
                    continue
                }
                if (obs.windowTime ?? 0) < resumeTime { obs.windowTime = nil }
                if (obs.layerTime ?? 0) < resumeTime { obs.layerTime = nil }
                window.plate.data = Display(o, reading, statistics, obs, clock, graphics)
                window.follow(layout)
                listenWhileVisible()
            }
            // Clear expired numbers even between two sensor ticks.
            if let age = fresh.age(clock), age >= 3, window.plate.data.reading.game != nil {
                window.plate.data.reading = Reading(source: "未获新值", configured: fx.globalFG)
            }
            try? await Task.sleep(for: .milliseconds(320))
        }
        await release()
        print(stop ? "requested" : reason)
        NSApp.terminate(nil)
    }
}

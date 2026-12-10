import AppKit
import Combine
import Darwin

enum HostMemoryLevel: String {
    case unknown, normal, warning, critical

    init(pressure: Int32?) {
        switch pressure {
        case 1: self = .normal
        case 2: self = .warning
        case 4: self = .critical
        default: self = .unknown
        }
    }
}

struct HostMemoryReading {
    let physical: UInt64
    let used: UInt64
    let compressed: UInt64
    let swapUsed: UInt64?
    let pressure: HostMemoryLevel
    let activity: Counters

    struct Counters {
        let time: TimeInterval
        let swapIn: UInt64
        let swapOut: UInt64
        let compressions: UInt64
        let decompressions: UInt64

        func rates(since previous: Self, pageSize: UInt64, maximumAge: TimeInterval) -> Rates? {
            let elapsed = time - previous.time
            guard elapsed >= HostMemorySampling.minimumInterval, elapsed <= maximumAge, swapIn >= previous.swapIn,
                  swapOut >= previous.swapOut, compressions >= previous.compressions,
                  decompressions >= previous.decompressions else { return nil }
            let factor = Double(pageSize) / 1_048_576 / elapsed
            return Rates(duration: elapsed, swapIn: Double(swapIn - previous.swapIn) * factor,
                         swapOut: Double(swapOut - previous.swapOut) * factor,
                         compressed: Double(compressions - previous.compressions) * factor,
                         decompressed: Double(decompressions - previous.decompressions) * factor)
        }
    }

    struct Rates {
        let duration: TimeInterval
        let swapIn: Double
        let swapOut: Double
        let compressed: Double
        let decompressed: Double
    }

    var diagnostic: String {
        "used=\(used) compressed=\(compressed) swap=\(swapUsed.map(String.init) ?? "unknown") pressure=\(pressure.rawValue)"
    }
}

struct HostMemoryActivity {
    private(set) var level = HostMemoryLevel.unknown
    private var smoothed: Double?
    private var highDuration = 0.0
    private var idleDuration = 0.0
    private var highSamples = 0

    mutating func consume(_ rates: HostMemoryReading.Rates) {
        let throughput = rates.swapIn + rates.swapOut
        let weight = 1 - exp(-rates.duration / 10)
        let mean = smoothed.map { $0 + weight * (throughput - $0) } ?? throughput
        smoothed = mean
        // A high interval needs consecutive evidence. A one-off reclaim or page-in
        // burst can be active without showing sustained high load.
        if throughput >= 8 {
            highDuration += rates.duration
            highSamples += 1
        } else {
            highDuration = 0
            highSamples = 0
        }
        idleDuration = throughput < 0.05 ? idleDuration + rates.duration : 0
        if highDuration >= 15, highSamples >= 2, mean >= 6 {
            level = .critical
        } else if throughput >= 0.05 || (level == .critical && idleDuration < 10) {
            level = .warning
        } else if level == .unknown || idleDuration >= 10 {
            level = .normal
        }
    }
}

/// Time-weighted activity with sustained entry and a slower recovery.
struct HostMemoryBurden {
    private(set) var level = HostMemoryLevel.unknown
    private var smoothedRate: Double?
    private var highIntervals = 0
    private var severeIntervals = 0
    private var recovery = 0.0

    mutating func consume(rate: Double, warning: Double, severe: Double, duration: TimeInterval,
                          pressure: HostMemoryLevel) {
        let weight = 1 - exp(-duration / 15)
        let average = smoothedRate.map { $0 + weight * (rate - $0) } ?? rate
        smoothedRate = average
        highIntervals = rate >= warning ? min(highIntervals + 1, 3) : 0
        severeIntervals = rate >= severe && pressure == .critical ? min(severeIntervals + 1, 3) : 0
        recovery = rate < (level == .critical ? severe * 0.65 : warning * 0.65) ||
            (level == .critical && pressure != .critical) ? recovery + duration : 0
        if severeIntervals >= 3, average >= severe {
            level = .critical
        } else if level == .critical && recovery < 15 {
            return
        } else if highIntervals >= 3, average >= warning {
            level = .warning
        } else if level == .unknown || recovery >= 15 {
            level = .normal
        }
    }
}

enum HostMemoryProbe {
    static let physical = ProcessInfo.processInfo.physicalMemory
    static let pageSize = UInt64(vm_kernel_page_size)

    private static func readKernelPressure() -> HostMemoryLevel {
        var pressure: Int32 = 0
        var pressureSize = MemoryLayout<Int32>.size
        let available = sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &pressureSize, nil, 0) == 0
        return HostMemoryLevel(pressure: available ? pressure : nil)
    }

    static func read(pressureEvent: HostMemoryLevel? = nil,
                     readPressure: () -> HostMemoryLevel = readKernelPressure) -> HostMemoryReading? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, pageSize > 0, physical > 0 else { return nil }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        let hasSwap = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0
        let anonymous = UInt64(stats.internal_page_count)
        let purgeable = min(anonymous, UInt64(stats.purgeable_count))
        let compressed = UInt64(stats.compressor_page_count) * pageSize
        let used = (anonymous - purgeable + UInt64(stats.wire_count)) * pageSize + compressed
        return HostMemoryReading(physical: physical, used: min(physical, used), compressed: compressed,
                                 swapUsed: hasSwap ? swap.xsu_used : nil,
                                 pressure: pressureEvent ?? readPressure(),
                                 activity: .init(time: ProcessInfo.processInfo.systemUptime, swapIn: stats.swapins,
                                                 swapOut: stats.swapouts, compressions: stats.compressions,
                                                 decompressions: stats.decompressions))
    }
}

/// Coalesces bursts from main-window notifications, the recurring timer and
/// the pressure source. A pressure notification updates its authoritative
/// level immediately, but it does not advance the cached counters' timestamp.
struct HostMemorySampling {
    static let minimumInterval: TimeInterval = 0.5
    private var latest: HostMemoryReading?

    mutating func sample(automatic: Bool, now: TimeInterval, pressureEvent: HostMemoryLevel? = nil,
                         read: (HostMemoryLevel?) -> HostMemoryReading?) -> HostMemoryReading? {
        if automatic, let prior = latest {
            let age = now - prior.activity.time
            if age >= 0, age < Self.minimumInterval {
                guard let pressureEvent, pressureEvent != prior.pressure else { return prior }
                let updated = HostMemoryReading(physical: prior.physical, used: prior.used,
                                                compressed: prior.compressed, swapUsed: prior.swapUsed,
                                                pressure: pressureEvent, activity: prior.activity)
                latest = updated
                return updated
            }
        }
        // Explicit sampling (for user actions) and an expired or invalid cache
        // always read the counters. Never preserve a stale sample on failure.
        latest = read(pressureEvent)
        return latest
    }

    mutating func invalidate() { latest = nil }

    static func interval(foreground: Bool, dashboard: Bool, gameplay: Bool) -> Int {
        guard foreground else { return 60 }
        return dashboard && !gameplay ? 5 : 30
    }
}

@MainActor
final class HostMemoryMonitor: ObservableObject {
    struct Display: Equatable {
        var physical: Int?
        var used: Int?
        var compressed: Int?
        var swap: Int?
        var pressure = HostMemoryLevel.unknown
        var activity = HostMemoryLevel.unknown
        var compressionBurden = HostMemoryLevel.unknown
        var swapBurden = HostMemoryLevel.unknown
        private var exactFraction: Double?

        var fraction: Double? {
            exactFraction
        }

        init() {}
        init(_ reading: HostMemoryReading, activity: HostMemoryLevel,
             compressionBurden: HostMemoryLevel = .unknown, swapBurden: HostMemoryLevel = .unknown) {
            func centiGiB(_ bytes: UInt64) -> Int { Int((Double(bytes) / 1_073_741_824 * 100).rounded()) }
            physical = centiGiB(reading.physical)
            used = centiGiB(reading.used)
            compressed = centiGiB(reading.compressed)
            swap = reading.swapUsed.map(centiGiB)
            pressure = reading.pressure
            self.activity = activity
            self.compressionBurden = compressionBurden
            self.swapBurden = reading.swapUsed == nil ? .unknown : swapBurden
            if reading.physical > 0 { exactFraction = min(1000, (1000 * Double(reading.used) / Double(reading.physical)).rounded()) / 1000 }
        }
    }

    struct UsageSample {
        let at: Date
        let used: Double
        let series: Int
    }

    @Published private(set) var display = Display()
    private(set) var usageHistory: [UsageSample] = []
    private var lastUsageUptime: TimeInterval?
    private var usageSeries = 0
    private var timer: DispatchSourceTimer?
    private var pressureSource: DispatchSourceMemoryPressure?
    private var notifications: [AnyCancellable] = []
    private var wake: AnyCancellable?
    private var dashboard = false
    private var gameplayActive = false
    private var interval = 60
    private var sampling = HostMemorySampling()
    private var previous: HostMemoryReading.Counters?
    private var activity = HostMemoryActivity()
    private var compressionBurden = HostMemoryBurden()
    private var swapBurden = HostMemoryBurden()
    private(set) var rates: HostMemoryReading.Rates?

    func start(dashboard: Bool) {
        self.dashboard = dashboard
        guard timer == nil else { updateSchedule(); return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        self.timer = timer
        timer.setEventHandler { [weak self] in self?.sample(automatic: true) }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        pressureSource = source
        source.setEventHandler { [weak self] in
            guard let self, let event = self.pressureSource?.data else { return }
            self.sample(automatic: true, pressureEvent: event.contains(.critical) ? .critical : event.contains(.warning) ? .warning : .normal)
        }
        source.resume()
        let events = [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                      NSApplication.didHideNotification, NSApplication.didUnhideNotification,
                      NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
                      NSWindow.didBecomeMainNotification, NSWindow.willCloseNotification]
        notifications = events.map { name in
            NotificationCenter.default.publisher(for: name).sink { [weak self] _ in
                Task { @MainActor in self?.updateSchedule() }
            }
        }
        wake = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification).sink { [weak self] _ in
            Task { @MainActor in
                self?.resetActivity()
                self?.sampling.invalidate()
                self?.lastUsageUptime = nil
                self?.usageSeries += 1
                self?.sample(automatic: true)
            }
        }
        updateSchedule(force: true)
        timer.resume()
    }

    func showDashboard(_ dashboard: Bool) {
        guard self.dashboard != dashboard else { return }
        self.dashboard = dashboard
        updateSchedule(force: dashboard && !gameplayActive)
    }

    /// Suspend the five-second dashboard cadence while gameplay owns the
    /// session. Pressure notifications and explicit user snapshots stay live.
    func setGameplayActive(_ active: Bool) {
        guard gameplayActive != active else { return }
        gameplayActive = active
        // Entering gameplay just reschedules. Exiting publishes one fresh
        // (or sub-half-second coalesced) reading and restores normal cadence.
        updateSchedule(force: !active)
    }

    func stop() {
        timer?.cancel()
        timer = nil
        pressureSource?.cancel()
        pressureSource = nil
        notifications.removeAll()
        wake = nil
        sampling.invalidate()
        resetActivity()
        lastUsageUptime = nil
        usageSeries += 1
    }

    private func updateSchedule(force: Bool = false) {
        guard let timer else { return }
        let foreground = NSApp.isActive && !NSApp.isHidden &&
            NSApp.windows.contains { $0.isVisible && !$0.isMiniaturized && $0.canBecomeMain }
        let next = HostMemorySampling.interval(foreground: foreground, dashboard: dashboard, gameplay: gameplayActive)
        guard force || interval != next else { return }
        interval = next
        timer.schedule(deadline: .now() + .seconds(next), repeating: .seconds(next), leeway: .milliseconds(next == 5 ? 150 : 750))
        if !gameplayActive { sample(automatic: true) }
    }

    private func resetActivity() {
        previous = nil
        rates = nil
        activity = HostMemoryActivity()
        compressionBurden = HostMemoryBurden()
        swapBurden = HostMemoryBurden()
    }

    @discardableResult
    func refresh() -> HostMemoryReading? {
        sample(automatic: false)
    }

    @discardableResult
    private func sample(automatic: Bool, pressureEvent: HostMemoryLevel? = nil) -> HostMemoryReading? {
        let now = ProcessInfo.processInfo.systemUptime
        guard let reading = sampling.sample(automatic: automatic, now: now, pressureEvent: pressureEvent, read: {
            HostMemoryProbe.read(pressureEvent: $0)
        }) else {
            resetActivity()
            lastUsageUptime = nil
            usageSeries += 1
            if display != Display() { display = Display() }
            return nil
        }
        if let old = previous {
            let elapsed = reading.activity.time - old.time
            if elapsed < 0 {
                resetActivity()
                lastUsageUptime = nil
                usageSeries += 1
                previous = reading.activity
            } else if elapsed >= HostMemorySampling.minimumInterval {
                rates = reading.activity.rates(since: old, pageSize: HostMemoryProbe.pageSize, maximumAge: 125)
                if let rates {
                    activity.consume(rates)
                    let occupancy = Double(reading.compressed) / Double(reading.physical)
                    compressionBurden.consume(rate: rates.compressed + rates.decompressed,
                                              warning: occupancy >= 0.2 ? 8 : 16, severe: 48,
                                              duration: rates.duration, pressure: reading.pressure)
                    swapBurden.consume(rate: rates.swapOut + rates.swapIn,
                                       warning: rates.swapOut >= 1 ? 1 : 8, severe: 12,
                                       duration: rates.duration, pressure: reading.pressure)
                } else { resetActivity() }
                previous = reading.activity
            }
        } else {
            previous = reading.activity
        }
        let updated = Display(reading, activity: activity.level,
                              compressionBurden: compressionBurden.level, swapBurden: swapBurden.level)
        let recorded = recordUsage(reading)
        if updated != display { display = updated }
        else if recorded && dashboard { objectWillChange.send() }
        return reading
    }

    private func recordUsage(_ reading: HostMemoryReading) -> Bool {
        let uptime = reading.activity.time
        if let lastUsageUptime, uptime - lastUsageUptime < 4.5 { return false }
        let now = Date()
        if let last = usageHistory.last {
            if now <= last.at { usageHistory.removeAll(keepingCapacity: true) }
            else if now.timeIntervalSince(last.at) > 75 { usageSeries += 1 }
        }
        lastUsageUptime = uptime
        usageHistory.append(.init(at: now, used: Double(reading.used) / 1_073_741_824, series: usageSeries))
        if usageHistory.count > 64 { usageHistory.removeFirst() }
        return true
    }

}

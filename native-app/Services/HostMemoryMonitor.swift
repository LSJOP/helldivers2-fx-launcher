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
            guard elapsed >= 0.5, elapsed <= maximumAge, swapIn >= previous.swapIn,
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

enum HostMemoryProbe {
    static let physical = ProcessInfo.processInfo.physicalMemory
    static let pageSize = UInt64(vm_kernel_page_size)

    static func read(pressureEvent: HostMemoryLevel? = nil) -> HostMemoryReading? {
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
        var pressure: Int32 = 0
        var pressureSize = MemoryLayout<Int32>.size
        let hasPressure = sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &pressureSize, nil, 0) == 0
        let anonymous = UInt64(stats.internal_page_count)
        let purgeable = min(anonymous, UInt64(stats.purgeable_count))
        let compressed = UInt64(stats.compressor_page_count) * pageSize
        let used = (anonymous - purgeable + UInt64(stats.wire_count)) * pageSize + compressed
        return HostMemoryReading(physical: physical, used: min(physical, used), compressed: compressed,
                                 swapUsed: hasSwap ? swap.xsu_used : nil,
                                 pressure: pressureEvent ?? HostMemoryLevel(pressure: hasPressure ? pressure : nil),
                                 activity: .init(time: ProcessInfo.processInfo.systemUptime, swapIn: stats.swapins,
                                                 swapOut: stats.swapouts, compressions: stats.compressions,
                                                 decompressions: stats.decompressions))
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

        var fraction: Double? {
            guard let used, let physical, physical > 0 else { return nil }
            return min(1, Double(used) / Double(physical))
        }

        init() {}
        init(_ reading: HostMemoryReading, activity: HostMemoryLevel) {
            func centiGiB(_ bytes: UInt64) -> Int { Int((Double(bytes) / 1_073_741_824 * 100).rounded()) }
            physical = centiGiB(reading.physical)
            used = centiGiB(reading.used)
            compressed = centiGiB(reading.compressed)
            swap = reading.swapUsed.map(centiGiB)
            pressure = reading.pressure
            self.activity = activity
        }
    }

    @Published private(set) var display = Display()
    private var timer: DispatchSourceTimer?
    private var pressureSource: DispatchSourceMemoryPressure?
    private var notifications: [AnyCancellable] = []
    private var wake: AnyCancellable?
    private var dashboard = false
    private var interval = 60
    private var previous: HostMemoryReading.Counters?
    private var activity = HostMemoryActivity()
    private(set) var rates: HostMemoryReading.Rates?

    func start(dashboard: Bool) {
        self.dashboard = dashboard
        guard timer == nil else { updateSchedule(); return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        self.timer = timer
        timer.setEventHandler { [weak self] in self?.refresh() }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        pressureSource = source
        source.setEventHandler { [weak self] in
            guard let self, let event = self.pressureSource?.data else { return }
            self.refresh(pressureEvent: event.contains(.critical) ? .critical : event.contains(.warning) ? .warning : .normal)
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
                self?.refresh()
            }
        }
        updateSchedule(force: true)
        timer.resume()
    }

    func showDashboard(_ dashboard: Bool) {
        guard self.dashboard != dashboard else { return }
        self.dashboard = dashboard
        updateSchedule(force: dashboard)
    }

    func stop() {
        timer?.cancel()
        timer = nil
        pressureSource?.cancel()
        pressureSource = nil
        notifications.removeAll()
        wake = nil
        resetActivity()
    }

    private func updateSchedule(force: Bool = false) {
        guard let timer else { return }
        let foreground = NSApp.isActive && !NSApp.isHidden &&
            NSApp.windows.contains { $0.isVisible && !$0.isMiniaturized && $0.canBecomeMain }
        let next = foreground ? (dashboard ? 5 : 30) : 60
        guard force || interval != next else { return }
        interval = next
        timer.schedule(deadline: .now() + .seconds(next), repeating: .seconds(next), leeway: .milliseconds(next == 5 ? 150 : 750))
        refresh()
    }

    private func resetActivity() {
        previous = nil
        rates = nil
        activity = HostMemoryActivity()
    }

    @discardableResult
    func refresh(pressureEvent: HostMemoryLevel? = nil) -> HostMemoryReading? {
        guard let reading = HostMemoryProbe.read(pressureEvent: pressureEvent) else {
            resetActivity()
            if display != Display() { display = Display() }
            return nil
        }
        if let old = previous {
            let elapsed = reading.activity.time - old.time
            if elapsed >= 0.5 {
                rates = reading.activity.rates(since: old, pageSize: HostMemoryProbe.pageSize, maximumAge: 125)
                if let rates { activity.consume(rates) } else { resetActivity() }
                previous = reading.activity
            }
        } else {
            previous = reading.activity
        }
        let updated = Display(reading, activity: activity.level)
        if updated != display { display = updated }
        return reading
    }
}

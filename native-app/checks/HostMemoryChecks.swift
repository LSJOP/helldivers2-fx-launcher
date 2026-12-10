import Foundation

@main
struct HostMemoryChecks {
    static func main() {
        typealias Counters = HostMemoryReading.Counters
        let start = Counters(time: 100, swapIn: 100, swapOut: 100, compressions: 100, decompressions: 100)
        let end = Counters(time: 105, swapIn: 740, swapOut: 420, compressions: 260, decompressions: 180)
        let diff = end.rates(since: start, pageSize: 16_384, maximumAge: 125)
        precondition(diff?.swapIn == 2 && diff?.swapOut == 1)
        precondition(diff?.compressed == 0.5 && diff?.decompressed == 0.25)
        precondition(start.rates(since: end, pageSize: 16_384, maximumAge: 125) == nil)
        let reset = Counters(time: 110, swapIn: 1, swapOut: 1, compressions: 1, decompressions: 1)
        precondition(reset.rates(since: end, pageSize: 16_384, maximumAge: 125) == nil)
        let wake = Counters(time: 240, swapIn: 740, swapOut: 420, compressions: 260, decompressions: 180)
        precondition(wake.rates(since: end, pageSize: 16_384, maximumAge: 125) == nil)

        var activity = HostMemoryActivity()
        let burst = HostMemoryReading.Rates(duration: 5, swapIn: 0, swapOut: 32, compressed: 0, decompressed: 0)
        let idle = HostMemoryReading.Rates(duration: 5, swapIn: 0, swapOut: 0, compressed: 0, decompressed: 0)
        precondition(activity.level == .unknown)
        activity.consume(burst)
        precondition(activity.level == .warning)
        activity.consume(burst)
        precondition(activity.level == .warning)
        activity.consume(burst)
        precondition(activity.level == .critical)
        activity.consume(idle)
        precondition(activity.level == .warning)
        activity.consume(idle)
        precondition(activity.level == .normal)

        var burden = HostMemoryBurden()
        burden.consume(rate: 24, warning: 8, severe: 20, duration: 5, pressure: .normal)
        precondition(burden.level == .normal)
        for _ in 0..<3 {
            burden.consume(rate: 24, warning: 8, severe: 20, duration: 5, pressure: .warning)
        }
        precondition(burden.level == .warning)
        for _ in 0..<3 {
            burden.consume(rate: 24, warning: 8, severe: 20, duration: 5, pressure: .critical)
        }
        precondition(burden.level == .critical)
        burden.consume(rate: 0, warning: 8, severe: 20, duration: 5, pressure: .normal)
        precondition(burden.level == .critical)
        burden.consume(rate: 0, warning: 8, severe: 20, duration: 15, pressure: .normal)
        precondition(burden.level == .normal)

        if let reading = HostMemoryProbe.read() {
            precondition(reading.physical > 0 && reading.used <= reading.physical)
            precondition(reading.used >= reading.compressed)
        } else {
            preconditionFailure("Native host VM statistics unavailable")
        }
        var pressureReads = 0
        let readPressure: () -> HostMemoryLevel = {
            pressureReads += 1
            return .warning
        }
        let notification = HostMemoryProbe.read(pressureEvent: .critical, readPressure: readPressure)
        precondition(notification?.pressure == .critical && pressureReads == 0,
                     "a pressure notification must not make a duplicate kernel pressure query")
        let poll = HostMemoryProbe.read(readPressure: readPressure)
        precondition(poll?.pressure == .warning && pressureReads == 1,
                     "a poll must query the kernel pressure exactly once")
        automaticSamplingChecks()
        precondition(HostMemorySampling.interval(foreground: true, dashboard: true, gameplay: false) == 5)
        precondition(HostMemorySampling.interval(foreground: true, dashboard: false, gameplay: false) == 30)
        precondition(HostMemorySampling.interval(foreground: true, dashboard: true, gameplay: true) == 30)
        precondition(HostMemorySampling.interval(foreground: true, dashboard: false, gameplay: true) == 30)
        precondition(HostMemorySampling.interval(foreground: false, dashboard: true, gameplay: true) == 60)
        precondition(HostMemorySampling.interval(foreground: false, dashboard: true, gameplay: false) == 60)
        print("Host memory counter, reset, pressure and activity checks PASS")
        print("Pressure fallback calls: notification=0, timer/poll=1")
    }

    private static func automaticSamplingChecks() {
        var sampler = HostMemorySampling()
        var time = 20.0
        var fullReads = 0
        var pollPressureReads = 0
        var available = true
        func probe(_ pressureEvent: HostMemoryLevel?) -> HostMemoryReading? {
            fullReads += 1
            if pressureEvent == nil { pollPressureReads += 1 }
            guard available else { return nil }
            return HostMemoryReading(physical: 4096, used: 2048, compressed: 256,
                                     swapUsed: 128, pressure: pressureEvent ?? .normal,
                                     activity: .init(time: time, swapIn: UInt64(fullReads),
                                                     swapOut: 2, compressions: 3, decompressions: 4))
        }
        let first = sampler.sample(automatic: true, now: time, read: probe)
        precondition(first?.pressure == .normal && fullReads == 1)
        time = 20.12
        let critical = sampler.sample(automatic: true, now: time, pressureEvent: .critical, read: probe)
        precondition(critical?.pressure == .critical && critical?.activity.time == first?.activity.time)
        precondition(critical?.activity.swapIn == first?.activity.swapIn && fullReads == 1)
        time = 20.3
        let visibilityChange = sampler.sample(automatic: true, now: time, read: probe)
        precondition(visibilityChange?.pressure == .critical && fullReads == 1 && pollPressureReads == 1,
                     "clustered timer, visibility and pressure events should share one VM and swap probe")
        time = 20.49
        let explicit = sampler.sample(automatic: false, now: time, read: probe)
        precondition(explicit?.pressure == .normal && explicit?.activity.time == time && fullReads == 2,
                     "an explicit before/after sample must never reuse counters")
        time = 21.04
        let nextTimer = sampler.sample(automatic: true, now: time, read: probe)
        precondition(nextTimer?.activity.time == time && fullReads == 3,
                     "a later timer must query fresh counters and pressure")

        sampler.invalidate()
        time = 21.1
        let afterWake = sampler.sample(automatic: true, now: time, pressureEvent: .warning, read: probe)
        precondition(afterWake?.activity.time == time && afterWake?.pressure == .warning && fullReads == 4)
        precondition(pollPressureReads == 3, "a fresh pressure event still avoids the pressure syscall")

        available = false
        precondition(sampler.sample(automatic: false, now: time, read: probe) == nil && fullReads == 5)
        available = true
        time = 21.2
        precondition(sampler.sample(automatic: true, now: time, read: probe)?.activity.time == time && fullReads == 6,
                     "a failed explicit sample shall evict prior readings")
        time = 20.9
        precondition(sampler.sample(automatic: true, now: time, read: probe)?.activity.time == time && fullReads == 7,
                     "a backwards clock cannot reuse stale readings")
        print("Clustered automatic VM/swap probes: 3 triggers → 1 fresh sample; explicit refresh remains uncached")
    }
}

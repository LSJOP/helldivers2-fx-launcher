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
        print("Host memory counter, reset, pressure and activity checks PASS")
        print("Pressure fallback calls: notification=0, timer/poll=1")
    }
}

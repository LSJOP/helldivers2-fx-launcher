import Darwin
import Foundation
import IOKit

/// Host-wide metrics, except for the two fields prefixed with hud.
/// Missing values are unknown. No app-level CPU, GPU or renderer inference.
struct HostSample: Codable, Sendable {
    let cpu: Double?
    let gpu: Double?
    let memoryGiB: Double?
    let totalGiB: Double?
    let swapGiB: Double?
    let hudCPU: Double?
    let hudMiB: Double?
}

/// A single instance per HUD process. Call about once per second while visible.
/// No polling, networking, or privileged code is started by this object.
actor HostStats {
    private static let giB = 1_073_741_824.0
    private static let miB = 1_048_576.0
    private let physical = ProcessInfo.processInfo.physicalMemory

    private struct Ticks {
        let busy: UInt64
        let idle: UInt64
        init(_ ticks: (UInt32, UInt32, UInt32, UInt32)) {
            // HOST_CPU_LOAD_INFO order is user, system, idle, nice.
            busy = UInt64(ticks.0) + UInt64(ticks.1) + UInt64(ticks.3)
            idle = UInt64(ticks.2)
        }
        func load(since previous: Self) -> Double? {
            guard busy >= previous.busy, idle >= previous.idle else { return nil }
            let active = busy - previous.busy
            let total = active + (idle - previous.idle)
            return total == 0 ? nil : 100 * Double(active) / Double(total)
        }
    }

    private struct Baseline {
        let time: UInt64
        let process: UInt64
        let host: Ticks?
    }
    private var previous: Baseline?

    func reset() { previous = nil }

    func sample() -> HostSample {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let now = Baseline(
            time: clock_gettime_nsec_np(CLOCK_MONOTONIC),
            process: clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID),
            host: Self.hostTicks(host))
        var cpu: Double?
        var hudCPU: Double?
        if let old = previous, now.time > old.time,
            (100_000_000...3_500_000_000).contains(now.time - old.time)
        {
            if let start = old.host { cpu = now.host?.load(since: start) }
            if now.process >= old.process, old.process > 0 {
                hudCPU = 100 * Double(now.process - old.process) / Double(now.time - old.time)
            }
        }
        previous = now
        let total = physical > 0 ? Double(physical) / Self.giB : nil
        return HostSample(
            cpu: cpu, gpu: Self.deviceLoad(),
            memoryGiB: Self.memory(host, total: physical),
            totalGiB: total, swapGiB: Self.swap(),
            hudCPU: hudCPU, hudMiB: Self.footprint())
    }

    private static func hostTicks(_ host: host_t) -> Ticks? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let length = count
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(length)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, count == length else { return nil }
        return Ticks(info.cpu_ticks)
    }

    // Keep V1.0 nonFreeNonInactive semantics. This estimates unified memory in use
    // on this Apple Silicon Mac. It is not the Activity Monitor Memory Used metric.
    private static func memory(_ host: host_t, total: UInt64) -> Double? {
        var info = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let length = count
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(length)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        let pageSize = sysconf(_SC_PAGESIZE)
        guard total > 0, pageSize > 0, result == KERN_SUCCESS, count >= 3 else { return nil }
        let excluded = (UInt64(info.free_count) + UInt64(info.inactive_count)) * UInt64(pageSize)
        guard total >= excluded else { return nil }
        return Double(total - excluded) / giB
    }

    private static func swap() -> Double? {
        var info = xsw_usage()
        var length = MemoryLayout.size(ofValue: info)
        guard sysctlbyname("vm.swapusage", &info, &length, nil, 0) == 0,
            length == MemoryLayout.size(ofValue: info), info.xsu_used <= info.xsu_total
        else { return nil }
        return Double(info.xsu_used) / giB
    }

    private static func footprint() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let length = count
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(length)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS, info.phys_footprint > 0 else { return nil }
        return Double(info.phys_footprint) / miB
    }

    // Driver property, not a stable Metal API. Require exactly one accelerator.
    // Never substitute renderer/tiler percentages, or sum their overlapping time.
    private static func deviceLoad() -> Double? {
        var iter: io_iterator_t = 0
        guard let match = IOServiceMatching("IOAccelerator"),
            IOServiceGetMatchingServices(kIOMainPortDefault, match, &iter) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iter) }
        let device = IOIteratorNext(iter)
        guard device != 0 else { return nil }
        defer { IOObjectRelease(device) }
        let other = IOIteratorNext(iter)
        if other != 0 {
            IOObjectRelease(other)
            return nil
        }
        guard IOIteratorIsValid(iter) != 0,
            let stats = IORegistryEntryCreateCFProperty(
                device, "PerformanceStatistics" as CFString,
                kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
            let n = stats["Device Utilization %"] as? NSNumber,
            CFGetTypeID(n) == CFNumberGetTypeID(), (0...100).contains(n.doubleValue)
        else { return nil }
        return n.doubleValue
    }
}

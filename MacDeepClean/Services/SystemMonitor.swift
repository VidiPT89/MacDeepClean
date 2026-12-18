import Darwin
import Foundation
import IOKit.ps
import Observation

/// Live readings of the Mac, all from public APIs. The app shows them; it never claims to "fix" them.
@MainActor @Observable
final class SystemMonitor {
    enum MemoryPressure { case normal, elevated, high }

    private(set) var diskTotal: Int64 = 0
    private(set) var diskFree: Int64 = 0
    private(set) var memoryTotal: Int64 = Int64(ProcessInfo.processInfo.physicalMemory)
    private(set) var memoryUsed: Int64 = 0
    private(set) var memoryPressure: MemoryPressure = .normal
    /// 0...1 across all cores. Nil until two samples exist.
    private(set) var cpuLoad: Double?
    /// 0...1, or nil on a Mac without a battery.
    private(set) var batteryLevel: Double?
    private(set) var batteryCharging = false

    struct Sample: Identifiable {
        let id: Int
        let cpu: Double
        let memory: Double
    }

    /// The last two minutes, oldest first, for the charts.
    private(set) var history: [Sample] = []
    static let historyLength = 60
    private(set) var thermalState: ProcessInfo.ThermalState = .nominal
    private(set) var lowPowerMode = false
    private(set) var startedAt: Date?

    let coreCount = ProcessInfo.processInfo.activeProcessorCount
    let systemVersion: String = {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let parts = [version.majorVersion, version.minorVersion] + (version.patchVersion > 0 ? [version.patchVersion] : [])
        return parts.map(String.init).joined(separator: ".")
    }()
    let computerName = Host.current().localizedName ?? ""

    private var previousTicks: (busy: UInt64, total: UInt64)?
    private var timer: Timer?
    private var samples = 0

    var diskUsed: Int64 { max(0, diskTotal - diskFree) }
    var diskUsedFraction: Double { diskTotal > 0 ? Double(diskUsed) / Double(diskTotal) : 0 }
    var memoryUsedFraction: Double { memoryTotal > 0 ? Double(memoryUsed) / Double(memoryTotal) : 0 }

    func start() {
        guard timer == nil else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
    }

    func sample() {
        samples += 1
        // Disk space changes slowly: read it on the first sample and then every ten seconds.
        if samples % 5 == 1 { readDisk() }
        readMemory()
        readCPU()
        if samples % 5 == 1 {
            readBattery()
            thermalState = ProcessInfo.processInfo.thermalState
            lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        if startedAt == nil { startedAt = Self.bootTime() }
        if let cpuLoad {
            history.append(Sample(id: samples, cpu: cpuLoad, memory: memoryUsedFraction))
            if history.count > Self.historyLength { history.removeFirst(history.count - Self.historyLength) }
        }
    }

    func readDisk() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard let values = try? home.resourceValues(forKeys: [.volumeTotalCapacityKey,
                                                              .volumeAvailableCapacityForImportantUsageKey]) else { return }
        diskTotal = Int64(values.volumeTotalCapacity ?? 0)
        diskFree = values.volumeAvailableCapacityForImportantUsage ?? 0
    }

    private func readMemory() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            let page = Int64(getpagesize())
            memoryUsed = (Int64(stats.active_count) + Int64(stats.wire_count) + Int64(stats.compressor_page_count)) * page
        }
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            memoryPressure = level >= 4 ? .high : (level >= 2 ? .elevated : .normal)
        }
    }

    private func readCPU() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let user = UInt64(info.cpu_ticks.0), system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)
        let busy = user + system + nice
        let total = busy + idle
        // The first reading is only a baseline: load is the difference between two samples.
        if let previous = previousTicks, total > previous.total, busy >= previous.busy {
            cpuLoad = Double(busy - previous.busy) / Double(total - previous.total)
        }
        previousTicks = (busy, total)
    }

    private static func bootTime() -> Date? {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0, time.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec))
    }

    private func readBattery() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Double,
                  let maximum = description[kIOPSMaxCapacityKey] as? Double, maximum > 0 else { continue }
            batteryLevel = current / maximum
            batteryCharging = (description[kIOPSIsChargingKey] as? Bool) ?? false
            return
        }
        batteryLevel = nil
    }
}

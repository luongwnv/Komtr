import Foundation
import Darwin

enum MemoryPressure: Int {
    case normal = 1, warning = 2, critical = 4
    var title: String { tr(rawTitle) }

    var rawTitle: String {
        switch self {
        case .normal: "Normal"
        case .warning: "Elevated"
        case .critical: "Critical"
        }
    }
}

struct MemorySnapshot {
    var total: Double = 0
    var app: Double = 0
    var wired: Double = 0
    var compressed: Double = 0
    var cached: Double = 0
    var free: Double = 0
    var swapUsed: Double = 0
    var swapTotal: Double = 0
    var pageIns: UInt64 = 0
    var pageOuts: UInt64 = 0
    var swapIns: UInt64 = 0
    var swapOuts: UInt64 = 0
    var compressions: UInt64 = 0
    var pressure: MemoryPressure = .normal
    var pressureLevel: Double = 0

    var used: Double { app + wired + compressed }
    var usedFraction: Double { total > 0 ? used / total : 0 }
}

enum MemorySampler {
    static let total = Double(ProcessInfo.processInfo.physicalMemory)

    static func sample() -> MemorySnapshot {
        var snap = MemorySnapshot(total: total)
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            let page = Double(vm_kernel_page_size)
            snap.app = Double(Int64(stats.internal_page_count) - Int64(stats.purgeable_count)) * page
            snap.wired = Double(stats.wire_count) * page
            snap.compressed = Double(stats.compressor_page_count) * page
            snap.cached = Double(stats.external_page_count + stats.purgeable_count) * page
            snap.free = max(0, total - snap.app - snap.wired - snap.compressed - snap.cached)
            snap.pageIns = stats.pageins
            snap.pageOuts = stats.pageouts
            snap.swapIns = stats.swapins
            snap.swapOuts = stats.swapouts
            snap.compressions = stats.compressions
        }
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 {
            snap.swapUsed = Double(swap.xsu_used)
            snap.swapTotal = Double(swap.xsu_total)
        }
        if let level = Sys.sysctlInt("kern.memorystatus_vm_pressure_level") {
            snap.pressure = MemoryPressure(rawValue: level) ?? .normal
        }
        if let lvl = Sys.sysctlInt("kern.memorystatus_level") {
            snap.pressureLevel = 1 - Double(lvl) / 100
        }
        return snap
    }
}

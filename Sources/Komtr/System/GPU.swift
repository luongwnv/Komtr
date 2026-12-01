import Foundation
import IOKit

struct GPUSnapshot {
    var name: String = ""
    var cores: Int = 0
    var device: Double = 0
    var renderer: Double = 0
    var tiler: Double = 0
    var memoryInUse: Double = 0
    var available: Bool = false
}

enum GPUSampler {
    static func sample() -> GPUSnapshot {
        var snap = GPUSnapshot()
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iter) == KERN_SUCCESS else { return snap }
        defer { IOObjectRelease(iter) }
        var service = IOIteratorNext(iter)
        while service != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any] {
                if let perf = dict["PerformanceStatistics"] as? [String: Any] {
                    snap.available = true
                    snap.device = max(snap.device, Double((perf["Device Utilization %"] as? NSNumber)?.intValue ?? 0) / 100)
                    snap.renderer = max(snap.renderer, Double((perf["Renderer Utilization %"] as? NSNumber)?.intValue ?? 0) / 100)
                    snap.tiler = max(snap.tiler, Double((perf["Tiler Utilization %"] as? NSNumber)?.intValue ?? 0) / 100)
                    snap.memoryInUse += Double((perf["In use system memory"] as? NSNumber)?.int64Value ?? 0)
                }
                if let model = dict["model"] as? String { snap.name = model }
                if let cores = dict["gpu-core-count"] as? NSNumber { snap.cores = cores.intValue }
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iter)
        }
        return snap
    }
}

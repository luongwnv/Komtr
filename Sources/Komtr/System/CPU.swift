import Foundation
import IOKit

enum CoreKind: String { case performance = "P", efficiency = "E" }

struct CPUSnapshot {
    var total: Double = 0
    var user: Double = 0
    var system: Double = 0
    var perCore: [Double] = []
    var kinds: [CoreKind] = []
}

final class CPUSampler {
    private var previous: [[UInt32]] = []
    let kinds: [CoreKind]

    init() {
        kinds = CPUSampler.readKinds()
    }

    private static func readKinds() -> [CoreKind] {
        var result: [(Int, CoreKind)] = []
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        if cpus != 0 {
            var iter: io_iterator_t = 0
            if IORegistryEntryGetChildIterator(cpus, kIODeviceTreePlane, &iter) == KERN_SUCCESS {
                var child = IOIteratorNext(iter)
                while child != 0 {
                    var props: Unmanaged<CFMutableDictionary>?
                    if IORegistryEntryCreateCFProperties(child, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                       let dict = props?.takeRetainedValue() as? [String: Any] {
                        let id = (dict["logical-cpu-id"] as? Int) ?? result.count
                        var kind = CoreKind.performance
                        if let data = dict["cluster-type"] as? Data, let first = data.first, first == UInt8(ascii: "E") {
                            kind = .efficiency
                        }
                        result.append((id, kind))
                    }
                    IOObjectRelease(child)
                    child = IOIteratorNext(iter)
                }
                IOObjectRelease(iter)
            }
            IOObjectRelease(cpus)
        }
        return result.sorted { $0.0 < $1.0 }.map(\.1)
    }

    func sample() -> CPUSnapshot {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return CPUSnapshot() }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        var current: [[UInt32]] = []
        for i in 0..<Int(count) {
            let base = i * Int(CPU_STATE_MAX)
            current.append([
                UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]),
                UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]),
                UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]),
                UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]),
            ])
        }
        defer { previous = current }
        guard previous.count == current.count else {
            return CPUSnapshot(perCore: Array(repeating: 0, count: current.count), kinds: kinds)
        }
        var snap = CPUSnapshot(kinds: kinds)
        var tu: Double = 0, ts: Double = 0, tt: Double = 0
        for i in 0..<current.count {
            let u = Double(current[i][0] &- previous[i][0])
            let s = Double(current[i][1] &- previous[i][1])
            let idle = Double(current[i][2] &- previous[i][2])
            let n = Double(current[i][3] &- previous[i][3])
            let total = u + s + idle + n
            snap.perCore.append(total > 0 ? (u + s + n) / total : 0)
            tu += u + n; ts += s; tt += total
        }
        if tt > 0 {
            snap.user = tu / tt
            snap.system = ts / tt
            snap.total = snap.user + snap.system
        }
        return snap
    }
}

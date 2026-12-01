import Foundation
import IOKit

struct VolumeInfo: Identifiable, Hashable {
    var id: String { path }
    var name: String
    var path: String
    var total: Double
    var available: Double
    var format: String
    var isInternal: Bool
    var isRemovable: Bool
    var isRoot: Bool
    var used: Double { max(0, total - available) }
    var usedFraction: Double { total > 0 ? used / total : 0 }
}

struct DiskSnapshot {
    var volumes: [VolumeInfo] = []
    var readRate: Double = 0
    var writeRate: Double = 0
    var totalRead: Double = 0
    var totalWritten: Double = 0
    var root: VolumeInfo? { volumes.first(where: \.isRoot) ?? volumes.first }
}

final class DiskSampler {
    private var lastRead: UInt64 = 0
    private var lastWrite: UInt64 = 0
    private var lastTime: Date?
    private var volumeCache: [VolumeInfo] = []
    private var volumeStamp = Date.distantPast

    func sample() -> DiskSnapshot {
        var snap = DiskSnapshot()
        if Date().timeIntervalSince(volumeStamp) > 5 {
            volumeCache = Self.volumes()
            volumeStamp = Date()
        }
        snap.volumes = volumeCache
        let (r, w) = Self.ioTotals()
        let now = Date()
        if let lastTime, r >= lastRead, w >= lastWrite {
            let dt = now.timeIntervalSince(lastTime)
            if dt > 0 {
                snap.readRate = Double(r - lastRead) / dt
                snap.writeRate = Double(w - lastWrite) / dt
            }
        }
        lastRead = r; lastWrite = w; lastTime = now
        snap.totalRead = Double(r)
        snap.totalWritten = Double(w)
        return snap
    }

    static func volumes() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                      .volumeAvailableCapacityKey, .volumeIsInternalKey, .volumeIsRemovableKey,
                                      .volumeLocalizedFormatDescriptionKey, .volumeIsBrowsableKey, .volumeIsRootFileSystemKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        var result: [VolumeInfo] = []
        for url in urls {
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if v.volumeIsBrowsable == false { continue }
            let total = Double(v.volumeTotalCapacity ?? 0)
            if total <= 0 { continue }
            let avail = Double(v.volumeAvailableCapacityForImportantUsage ?? Int64(v.volumeAvailableCapacity ?? 0))
            result.append(VolumeInfo(name: v.volumeName ?? url.lastPathComponent,
                                     path: url.path,
                                     total: total,
                                     available: avail,
                                     format: v.volumeLocalizedFormatDescription ?? "",
                                     isInternal: v.volumeIsInternal ?? false,
                                     isRemovable: v.volumeIsRemovable ?? false,
                                     isRoot: url.path == "/"))
        }
        return result.sorted { ($0.isRoot ? 0 : 1, $0.name) < ($1.isRoot ? 0 : 1, $1.name) }
    }

    static func ioTotals() -> (UInt64, UInt64) {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iter) == KERN_SUCCESS else { return (0, 0) }
        defer { IOObjectRelease(iter) }
        var read: UInt64 = 0, write: UInt64 = 0
        var service = IOIteratorNext(iter)
        while service != 0 {
            if let stats = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] {
                read += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                write += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iter)
        }
        return (read, write)
    }
}

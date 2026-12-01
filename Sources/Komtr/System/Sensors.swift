import Foundation
import IOKit

struct SensorReading: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var celsius: Double
    var group: String
}

final class SensorSampler {
    private typealias ClientCreate = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias SetMatching = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias CopyServices = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias CopyProperty = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private typealias CopyEvent = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias GetFloat = @convention(c) (AnyObject, Int32) -> Double

    private var client: AnyObject?
    private var copyServices: CopyServices?
    private var copyProperty: CopyProperty?
    private var copyEvent: CopyEvent?
    private var getFloat: GetFloat?

    init() {
        guard let h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW),
              let a = dlsym(h, "IOHIDEventSystemClientCreate"),
              let b = dlsym(h, "IOHIDEventSystemClientSetMatching"),
              let c = dlsym(h, "IOHIDEventSystemClientCopyServices"),
              let d = dlsym(h, "IOHIDServiceClientCopyProperty"),
              let e = dlsym(h, "IOHIDServiceClientCopyEvent"),
              let f = dlsym(h, "IOHIDEventGetFloatValue") else { return }
        let create = unsafeBitCast(a, to: ClientCreate.self)
        let setMatching = unsafeBitCast(b, to: SetMatching.self)
        copyServices = unsafeBitCast(c, to: CopyServices.self)
        copyProperty = unsafeBitCast(d, to: CopyProperty.self)
        copyEvent = unsafeBitCast(e, to: CopyEvent.self)
        getFloat = unsafeBitCast(f, to: GetFloat.self)
        guard let cl = create(kCFAllocatorDefault)?.takeRetainedValue() else { return }
        let matching = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary
        _ = setMatching(cl, matching)
        client = cl
    }

    func sample() -> [SensorReading] {
        guard let client, let copyServices, let copyProperty, let copyEvent, let getFloat,
              let services = copyServices(client)?.takeRetainedValue() as? [AnyObject] else { return [] }
        var readings: [String: [Double]] = [:]
        for service in services {
            guard let name = copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String,
                  let event = copyEvent(service, 15, 0, 0)?.takeRetainedValue() else { continue }
            let value = getFloat(event, 15 << 16)
            guard value > 0, value < 130 else { continue }
            readings[Self.pretty(name), default: []].append(value)
        }
        return readings.map { name, values in
            SensorReading(name: name, celsius: values.reduce(0, +) / Double(values.count), group: Self.group(name))
        }
        .sorted { ($0.group, $0.name) < ($1.group, $1.name) }
    }

    static func group(_ raw: String) -> String {
        let n = raw.lowercased()
        if n.contains("die") || n.contains("cpu") || n.contains("soc") || (n.contains("pmu") && n.contains("device")) { return "Processor" }
        if n.contains("gpu") { return "Graphics" }
        if n.contains("battery") || n.contains("gas gauge") { return "Battery" }
        if n.contains("nand") || n.contains("ssd") { return "Storage" }
        return "Other"
    }

    static func pretty(_ raw: String) -> String {
        raw.replacingOccurrences(of: "PMU2 ", with: "PMU ")
           .replacingOccurrences(of: "tdie", with: "Die ")
           .replacingOccurrences(of: "tdev", with: "Device ")
           .replacingOccurrences(of: "tcal", with: "Calibration")
           .trimmingCharacters(in: .whitespaces)
    }

    static func processorTemp(_ readings: [SensorReading]) -> Double? {
        let cpu = readings.filter { $0.group == "Processor" }
        if let hottest = cpu.map(\.celsius).max() { return hottest }
        return readings.map(\.celsius).max()
    }
}

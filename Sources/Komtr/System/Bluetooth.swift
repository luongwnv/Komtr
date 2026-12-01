import Foundation
import IOKit

struct BTDevice: Identifiable, Hashable {
    var id: String { address }
    var name: String
    var address: String
    var kind: String
    var battery: Int?
    var left: Int?
    var right: Int?
    var caseLevel: Int?

    var icon: String {
        let k = kind.lowercased(), n = name.lowercased()
        if k.contains("trackpad") || n.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if k.contains("keyboard") || n.contains("keyboard") { return "keyboard" }
        if k.contains("mouse") || n.contains("mouse") { return "magicmouse" }
        if n.contains("airpods") { return "airpods" }
        if k.contains("headphone") || k.contains("headset") { return "headphones" }
        if k.contains("speaker") { return "hifispeaker" }
        if k.contains("gamepad") || k.contains("controller") { return "gamecontroller" }
        if k.contains("phone") { return "iphone" }
        return "dot.radiowaves.left.and.right"
    }

    var lowest: Int? { [battery, left, right].compactMap { $0 }.min() }
}

final class BluetoothReader {
    private var profiled: [String: BTDevice] = [:]
    private var profiledAt = Date.distantPast
    private var profiling = false
    private let lock = NSLock()

    func read() -> [BTDevice] {
        if Date().timeIntervalSince(profiledAt) > 30 && !profiling { refreshProfile() }
        var devices: [String: BTDevice] = [:]
        lock.lock(); for (k, v) in profiled { devices[k] = v }; lock.unlock()
        for d in Self.hidBatteries() {
            if var existing = devices[d.address] {
                existing.battery = d.battery
                devices[d.address] = existing
            } else {
                devices[d.address] = d
            }
        }
        return devices.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func refreshProfile() {
        profiling = true
        DispatchQueue.global(qos: .utility).async { [self] in
            let r = Sys.run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"], timeout: 20)
            var found: [String: BTDevice] = [:]
            if let data = r.out.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let ctrl = (json["SPBluetoothDataType"] as? [[String: Any]])?.first,
               let connected = ctrl["device_connected"] as? [[String: Any]] {
                for entry in connected {
                    for (name, value) in entry {
                        guard let info = value as? [String: Any] else { continue }
                        let addr = Self.normalize(info["device_address"] as? String ?? name)
                        found[addr] = BTDevice(name: name.trimmingCharacters(in: .whitespaces), address: addr,
                                               kind: info["device_minorType"] as? String ?? "",
                                               battery: Self.percent(info["device_batteryLevelMain"]),
                                               left: Self.percent(info["device_batteryLevelLeft"]),
                                               right: Self.percent(info["device_batteryLevelRight"]),
                                               caseLevel: Self.percent(info["device_batteryLevelCase"]))
                    }
                }
            }
            lock.lock(); profiled = found; lock.unlock()
            profiledAt = Date()
            profiling = false
        }
    }

    private static func percent(_ v: Any?) -> Int? {
        guard let s = v as? String else { return (v as? NSNumber)?.intValue }
        return Int(s.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces))
    }

    static func normalize(_ address: String) -> String {
        address.uppercased().replacingOccurrences(of: "-", with: ":")
    }

    static func hidBatteries() -> [BTDevice] {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &iter) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iter) }
        var out: [BTDevice] = []
        var service = IOIteratorNext(iter)
        while service != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let d = props?.takeRetainedValue() as? [String: Any],
               let pct = (d["BatteryPercent"] as? NSNumber)?.intValue {
                let name = ((d["Product"] as? String) ?? "Device").trimmingCharacters(in: .whitespaces)
                let addr = normalize((d["DeviceAddress"] as? String) ?? (d["SerialNumber"] as? String) ?? name)
                out.append(BTDevice(name: name, address: addr, kind: name, battery: pct))
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iter)
        }
        return out
    }
}

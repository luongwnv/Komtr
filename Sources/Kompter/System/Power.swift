import Foundation
import IOKit
import IOKit.ps

struct BatteryInfo {
    var installed = false
    var percent: Double = 0
    var isCharging = false
    var externalConnected = false
    var fullyCharged = false
    var cycleCount = 0
    var designCapacity = 0
    var maxCapacity = 0
    var currentCapacity = 0
    var temperature: Double = 0
    var voltage: Double = 0
    var amperage: Double = 0
    var timeRemaining: Int?
    var adapterWatts: Int?
    var adapterName: String?
    var systemPowerIn: Double?
    var health: Double { designCapacity > 0 ? Double(maxCapacity) / Double(designCapacity) : 0 }
    var batteryWatts: Double { voltage * amperage / 1_000_000 }
}

struct PowerSnapshot {
    var battery = BatteryInfo()
    var cpuWatts: Double?
    var gpuWatts: Double?
    var aneWatts: Double?
    var dramWatts: Double?
    var socWatts: Double? {
        guard cpuWatts != nil || gpuWatts != nil else { return nil }
        return (cpuWatts ?? 0) + (gpuWatts ?? 0) + (aneWatts ?? 0) + (dramWatts ?? 0)
    }
    var thermal: ProcessInfo.ThermalState = .nominal
}

enum BatterySampler {
    static func sample() -> BatteryInfo {
        var info = BatteryInfo()
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return adapterOnly(info) }
        defer { IOObjectRelease(service) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let d = props?.takeRetainedValue() as? [String: Any] else { return adapterOnly(info) }
        func int(_ k: String) -> Int { (d[k] as? NSNumber)?.intValue ?? 0 }
        info.installed = (d["BatteryInstalled"] as? Bool) ?? false
        info.externalConnected = (d["ExternalConnected"] as? Bool) ?? false
        info.isCharging = (d["IsCharging"] as? Bool) ?? false
        info.fullyCharged = (d["FullyCharged"] as? Bool) ?? false
        info.cycleCount = int("CycleCount")
        info.designCapacity = int("DesignCapacity")
        info.maxCapacity = int("AppleRawMaxCapacity") > 0 ? int("AppleRawMaxCapacity") : int("MaxCapacity")
        info.currentCapacity = int("AppleRawCurrentCapacity") > 0 ? int("AppleRawCurrentCapacity") : int("CurrentCapacity")
        let pct = int("CurrentCapacity"), maxPct = int("MaxCapacity")
        info.percent = maxPct > 0 ? Double(pct) / Double(maxPct) : 0
        info.temperature = Double(int("Temperature")) / 100
        info.voltage = Double(int("Voltage"))
        info.amperage = Double(Int16(truncatingIfNeeded: int("Amperage")))
        let t = info.isCharging ? int("AvgTimeToFull") : int("AvgTimeToEmpty")
        if t > 0 && t < 65535 { info.timeRemaining = t }
        if let adapter = d["AdapterDetails"] as? [String: Any] {
            info.adapterWatts = (adapter["Watts"] as? NSNumber)?.intValue
            info.adapterName = adapter["Name"] as? String
        }
        if let telemetry = d["PowerTelemetryData"] as? [String: Any],
           let p = (telemetry["SystemPowerIn"] as? NSNumber)?.doubleValue, p > 0 {
            info.systemPowerIn = p / 1000
        }
        return info.installed ? info : adapterOnly(info)
    }

    private static func adapterOnly(_ base: BatteryInfo) -> BatteryInfo {
        var info = base
        info.installed = false
        if let details = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] {
            info.externalConnected = true
            info.adapterWatts = (details[kIOPSPowerAdapterWattsKey] as? NSNumber)?.intValue
        }
        return info
    }
}

final class EnergySampler {
    private typealias CopyChannels = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFDictionary>?
    private typealias CreateSub = @convention(c) (UnsafeRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?) -> OpaquePointer?
    private typealias CreateSamples = @convention(c) (OpaquePointer, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias CreateDelta = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias GetString = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias GetInt = @convention(c) (CFDictionary, Int32) -> Int64

    private var createSamples: CreateSamples?
    private var createDelta: CreateDelta?
    private var channelName: GetString?
    private var unitLabel: GetString?
    private var intValue: GetInt?
    private var subscription: OpaquePointer?
    private var subbed: CFMutableDictionary?
    private var previous: CFDictionary?
    private var previousTime = Date()

    init() {
        guard let h = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return }
        guard let c1 = dlsym(h, "IOReportCopyChannelsInGroup"),
              let c2 = dlsym(h, "IOReportCreateSubscription"),
              let c3 = dlsym(h, "IOReportCreateSamples"),
              let c4 = dlsym(h, "IOReportCreateSamplesDelta"),
              let c5 = dlsym(h, "IOReportChannelGetChannelName"),
              let c6 = dlsym(h, "IOReportChannelGetUnitLabel"),
              let c7 = dlsym(h, "IOReportSimpleGetIntegerValue") else { return }
        let copyChannels = unsafeBitCast(c1, to: CopyChannels.self)
        let createSub = unsafeBitCast(c2, to: CreateSub.self)
        createSamples = unsafeBitCast(c3, to: CreateSamples.self)
        createDelta = unsafeBitCast(c4, to: CreateDelta.self)
        channelName = unsafeBitCast(c5, to: GetString.self)
        unitLabel = unsafeBitCast(c6, to: GetString.self)
        intValue = unsafeBitCast(c7, to: GetInt.self)
        guard let channels = copyChannels("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue(),
              let mutable = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, channels) else { return }
        var sub: Unmanaged<CFMutableDictionary>?
        subscription = createSub(nil, mutable, &sub, 0, nil)
        subbed = sub?.takeRetainedValue()
    }

    func sample() -> (cpu: Double, gpu: Double, ane: Double, dram: Double)? {
        guard let subscription, let subbed, let createSamples, let createDelta, let channelName, let unitLabel, let intValue,
              let current = createSamples(subscription, subbed, nil)?.takeRetainedValue() else { return nil }
        let now = Date()
        defer { previous = current; previousTime = now }
        guard let previous else { return nil }
        let dt = now.timeIntervalSince(previousTime)
        guard dt > 0, let delta = createDelta(previous, current, nil)?.takeRetainedValue() as? [String: Any],
              let items = delta["IOReportChannels"] as? [CFDictionary] else { return nil }
        var cpu = 0.0, gpu = 0.0, ane = 0.0, dram = 0.0
        for item in items {
            guard let name = channelName(item)?.takeUnretainedValue() as String? else { continue }
            let unit = (unitLabel(item)?.takeUnretainedValue() as String?) ?? "mJ"
            let raw = Double(intValue(item, 0))
            let scale: Double = unit.hasPrefix("n") ? 1e-9 : unit.hasPrefix("u") ? 1e-6 : 1e-3
            let watts = raw * scale / dt
            if name.hasSuffix("CPU Energy") { cpu += watts }
            else if name == "GPU Energy" || name == "GPU" { gpu += watts }
            else if name.hasPrefix("ANE") { ane += watts }
            else if name.hasPrefix("DRAM") { dram += watts }
        }
        return (cpu, gpu, ane, dram)
    }
}

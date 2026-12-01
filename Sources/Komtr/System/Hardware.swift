import Foundation
import IOKit
import AppKit

struct DisplayInfo: Identifiable, Hashable {
    var id: String { name + resolution }
    var name: String
    var resolution: String
    var isMain: Bool
    var refresh: String
}

struct HardwareInfo {
    var computerName = Host.current().localizedName ?? "This Mac"
    var modelName = ""
    var modelIdentifier = Sys.sysctlString("hw.model") ?? ""
    var chip = Sys.sysctlString("machdep.cpu.brand_string") ?? ""
    var performanceCores = Sys.sysctlInt("hw.perflevel0.physicalcpu") ?? 0
    var efficiencyCores = Sys.sysctlInt("hw.perflevel1.physicalcpu") ?? 0
    var logicalCores = ProcessInfo.processInfo.processorCount
    var gpuCores = 0
    var memory = Double(ProcessInfo.processInfo.physicalMemory)
    var serial = ""
    var osVersion = ProcessInfo.processInfo.operatingSystemVersionString
    var osName = "macOS"
    var kernel = Sys.sysctlString("kern.osrelease") ?? ""
    var architecture: String = {
        #if arch(arm64)
        return "Apple silicon"
        #else
        return "Intel"
        #endif
    }()
    var displays: [DisplayInfo] = []

    static func load() -> HardwareInfo {
        var h = HardwareInfo()
        let platform = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        if platform != 0 {
            if let s = IORegistryEntryCreateCFProperty(platform, "IOPlatformSerialNumber" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
                h.serial = s
            }
            IOObjectRelease(platform)
        }
        let v = ProcessInfo.processInfo.operatingSystemVersion
        h.osVersion = "\(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
        h.osName = Self.marketingName(v.majorVersion)
        h.gpuCores = GPUSampler.sample().cores
        let r = Sys.run("/usr/sbin/system_profiler", ["SPHardwareDataType", "SPDisplaysDataType", "-json"], timeout: 20)
        if let data = r.out.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let hw = (json["SPHardwareDataType"] as? [[String: Any]])?.first {
                h.modelName = (hw["machine_name"] as? String) ?? ""
                if let chip = hw["chip_type"] as? String { h.chip = chip }
            }
            if let gpus = json["SPDisplaysDataType"] as? [[String: Any]] {
                for gpu in gpus {
                    if let cores = gpu["sppci_cores"] as? String, let n = Int(cores) { h.gpuCores = n }
                    for d in (gpu["spdisplays_ndrvs"] as? [[String: Any]]) ?? [] {
                        var name = (d["_name"] as? String) ?? "Display"
                        if name.hasPrefix("spdisplays_") {
                            let read = { NSScreen.screens.first?.localizedName }
                            name = (Thread.isMainThread ? read() : DispatchQueue.main.sync(execute: read)) ?? ""
                            if name.isEmpty { name = "Main display" }
                        }
                        let res = (d["_spdisplays_resolution"] as? String) ?? (d["_spdisplays_pixels"] as? String) ?? ""
                        let main = (d["spdisplays_main"] as? String) == "spdisplays_yes"
                        let parts = res.components(separatedBy: " @ ")
                        h.displays.append(DisplayInfo(name: name, resolution: parts.first ?? res, isMain: main, refresh: parts.count > 1 ? parts[1] : ""))
                    }
                }
            }
        }
        if h.modelName.isEmpty { h.modelName = h.modelIdentifier }
        return h
    }

    static func marketingName(_ major: Int) -> String {
        switch major {
        case 26: "macOS Tahoe"
        case 15: "macOS Sequoia"
        case 14: "macOS Sonoma"
        case 13: "macOS Ventura"
        default: "macOS"
        }
    }
}

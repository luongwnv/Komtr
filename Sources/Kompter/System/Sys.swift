import Foundation
import Darwin

enum Sys {
    static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(info.denom))
    }()

    static func machToNanos(_ t: UInt64) -> UInt64 {
        t &* timebase.numer / timebase.denom
    }

    static func sysctlInt(_ name: String) -> Int? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        if size == 4 { return Int(Int32(truncatingIfNeeded: value)) }
        return Int(value)
    }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(cString: buf)
    }

    static var bootTime: Date {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        sysctl(&mib, 2, &tv, &size, nil, 0)
        return Date(timeIntervalSince1970: TimeInterval(tv.tv_sec) + TimeInterval(tv.tv_usec) / 1e6)
    }

    static var loadAverage: [Double] {
        var l = [Double](repeating: 0, count: 3)
        getloadavg(&l, 3)
        return l
    }

    @discardableResult
    static func run(_ path: String, _ args: [String], env: [String: String] = [:], timeout: TimeInterval = 60) -> (status: Int32, out: String, err: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + (environment["PATH"] ?? "")
        for (k, v) in env { environment[k] = v }
        p.environment = environment
        let outPipe = Pipe(), errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, "", error.localizedDescription) }
        var outData = Data(), errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async { outData = outPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        group.enter()
        DispatchQueue.global().async { errData = errPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        if group.wait(timeout: .now() + timeout) == .timedOut { p.terminate() }
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: outData, as: UTF8.self), String(decoding: errData, as: UTF8.self))
    }

    static func which(_ tool: String) -> String? {
        for dir in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin", NSHomeDirectory() + "/.local/bin", NSHomeDirectory() + "/.cargo/bin"] {
            let path = dir + "/" + tool
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }
}

enum Fmt {
    static func bytesParts(_ value: Double, decimals: Int? = nil) -> (String, String) {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var v = max(0, value)
        var i = 0
        while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
        let d = decimals ?? (i == 0 ? 0 : (v >= 100 ? 0 : (v >= 10 ? 1 : 2)))
        return (String(format: "%.\(d)f", v), units[i])
    }

    static func bytes(_ value: Double, decimals: Int? = nil) -> String {
        let (n, u) = bytesParts(value, decimals: decimals)
        return "\(n) \(u)"
    }

    static func bytes(_ value: UInt64) -> String { bytes(Double(value)) }
    static func bytes(_ value: Int64) -> String { bytes(Double(value)) }

    static func compactSize(_ value: Double) -> String {
        let (n, u) = bytesParts(value)
        return "\(n) \(u.prefix(1))"
    }

    static func rateParts(_ bytesPerSec: Double, bits: Bool = false) -> (String, String) {
        if bits {
            let units = ["b/s", "Kb/s", "Mb/s", "Gb/s"]
            var v = bytesPerSec * 8
            var i = 0
            while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
            return (String(format: v >= 100 || i == 0 ? "%.0f" : "%.1f", v), units[i])
        }
        let (n, u) = bytesParts(bytesPerSec)
        return (n, u + "/s")
    }

    static func rate(_ bytesPerSec: Double, bits: Bool = false) -> String {
        let (n, u) = rateParts(bytesPerSec, bits: bits)
        return "\(n) \(u)"
    }

    static func percent(_ v: Double, decimals: Int = 0) -> String {
        String(format: "%.\(decimals)f%%", v * 100)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60, sec = s % 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m \(sec)s" }
        return "\(sec)s"
    }

    static func ago(_ date: Date?) -> String {
        guard let date else { return "Never" }
        let s = Date().timeIntervalSince(date)
        if s < 60 { return "Just now" }
        if s < 3600 { return "\(Int(s / 60))m ago" }
        if s < 86400 { return "\(Int(s / 3600))h ago" }
        let days = Int(s / 86400)
        if days == 1 { return "Yesterday" }
        if days < 14 { return "\(days) days ago" }
        if days < 60 { return "\(days / 7) weeks ago" }
        if days < 730 { return "\(days / 30) months ago" }
        return "\(days / 365) years ago"
    }

    static func cpuTime(_ nanos: UInt64) -> String {
        let s = Double(nanos) / 1e9
        if s < 60 { return String(format: "%.1fs", s) }
        return duration(s)
    }

    static func number(_ v: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }

    static func temp(_ c: Double) -> String { String(format: "%.0f°", c) }
}

struct History {
    private(set) var values: [Double]
    let capacity: Int

    init(capacity: Int = 90) {
        self.capacity = capacity
        values = []
    }

    mutating func push(_ v: Double) {
        values.append(v)
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }

    var last: Double { values.last ?? 0 }
    var max: Double { values.max() ?? 0 }
    var average: Double { values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count) }

    func padded() -> [Double] {
        if values.count >= capacity { return values }
        return Array(repeating: 0, count: capacity - values.count) + values
    }
}

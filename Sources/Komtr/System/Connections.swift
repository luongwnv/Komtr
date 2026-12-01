import Foundation

struct Connection: Identifiable, Hashable {
    var id: String { "\(pid)-\(proto)-\(local)-\(remote)-\(fd)" }
    var pid: Int32
    var command: String
    var proto: String
    var local: String
    var remote: String
    var state: String
    var fd: String

    var isListening: Bool { state == "LISTEN" || (proto == "UDP" && remote.isEmpty) }
    var localPort: String { String(local.split(separator: ":").last ?? "") }
    var remoteHost: String {
        guard let idx = remote.lastIndex(of: ":") else { return remote }
        return String(remote[..<idx]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    }
}

struct ProcNetRate: Identifiable {
    var id: Int32 { pid }
    var pid: Int32
    var name: String
    var inRate: Double
    var outRate: Double
    var totalIn: UInt64
    var totalOut: UInt64
}

enum ConnectionReader {
    static func read() -> [Connection] {
        let r = Sys.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-iUDP", "-F", "pcfPnT"], timeout: 8)
        var out: [Connection] = []
        var pid: Int32 = 0, cmd = ""
        var cur: Connection?
        func flush() {
            if let c = cur { out.append(c) }
            cur = nil
        }
        for line in r.out.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())
            switch tag {
            case "p": flush(); pid = Int32(value) ?? 0
            case "c": cmd = value
            case "f": flush(); cur = Connection(pid: pid, command: cmd, proto: "", local: "", remote: "", state: "", fd: value)
            case "P": cur?.proto = value
            case "n":
                let parts = value.components(separatedBy: "->")
                cur?.local = parts.first ?? ""
                cur?.remote = parts.count > 1 ? parts[1] : ""
            case "T":
                if value.hasPrefix("ST=") { cur?.state = String(value.dropFirst(3)) }
            default: break
            }
        }
        flush()
        var seen = Set<String>()
        return out.filter { seen.insert($0.id).inserted }
    }
}

final class NetTopReader {
    private var previous: [Int32: (UInt64, UInt64)] = [:]
    private var lastTime: Date?

    func sample() -> [ProcNetRate] {
        let r = Sys.run("/usr/bin/nettop", ["-P", "-L", "1", "-x", "-J", "bytes_in,bytes_out"], timeout: 6)
        let now = Date()
        let dt = lastTime.map { now.timeIntervalSince($0) } ?? 0
        var next: [Int32: (UInt64, UInt64)] = [:]
        var result: [ProcNetRate] = []
        for line in r.out.split(separator: "\n").dropFirst() {
            let cols = line.split(separator: ",", omittingEmptySubsequences: false)
            guard cols.count >= 3 else { continue }
            let ident = String(cols[0])
            guard let dot = ident.lastIndex(of: "."), let pid = Int32(ident[ident.index(after: dot)...]) else { continue }
            let name = String(ident[..<dot])
            let bin = UInt64(cols[1]) ?? 0, bout = UInt64(cols[2]) ?? 0
            var inRate = 0.0, outRate = 0.0
            if dt > 0, let p = previous[pid], bin >= p.0, bout >= p.1 {
                inRate = Double(bin - p.0) / dt
                outRate = Double(bout - p.1) / dt
            }
            next[pid] = (bin, bout)
            result.append(ProcNetRate(pid: pid, name: name, inRate: inRate, outRate: outRate, totalIn: bin, totalOut: bout))
        }
        previous = next
        lastTime = now
        return result
    }
}

struct PowerAssertion: Identifiable, Hashable {
    var id: String { "\(pid)-\(type)-\(name)" }
    var pid: Int32
    var process: String
    var type: String
    var name: String
    var duration: String

    var keepsSystemAwake: Bool {
        ["PreventUserIdleSystemSleep", "PreventSystemSleep", "NoIdleSleepAssertion", "PreventDiskIdle"].contains(type)
    }
    var keepsDisplayAwake: Bool {
        ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"].contains(type)
    }
}

enum AssertionReader {
    static func read() -> [PowerAssertion] {
        let r = Sys.run("/usr/bin/pmset", ["-g", "assertions"], timeout: 5)
        var out: [PowerAssertion] = []
        let regex = try? NSRegularExpression(pattern: #"pid (\d+)\((.+?)\): \[0x[0-9a-f]+\] (\d+:\d+:\d+) (\w+) named: \"(.*?)\""#)
        for line in r.out.split(separator: "\n") {
            let s = String(line)
            guard let m = regex?.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges == 6 else { continue }
            func g(_ i: Int) -> String { Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
            out.append(PowerAssertion(pid: Int32(g(1)) ?? 0, process: g(2), type: g(4), name: g(5), duration: g(3)))
        }
        return out.filter { $0.keepsSystemAwake || $0.keepsDisplayAwake }
    }
}

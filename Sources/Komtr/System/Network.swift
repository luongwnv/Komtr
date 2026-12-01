import Foundation
import Darwin
import SystemConfiguration
import Network

struct InterfaceInfo: Identifiable, Hashable {
    var id: String { bsdName }
    var bsdName: String
    var displayName: String
    var kind: String
    var isUp: Bool
    var ipv4: [String]
    var ipv6: [String]
    var mac: String?
    var inBytes: UInt64
    var outBytes: UInt64
    var inRate: Double
    var outRate: Double
    var mtu: Int
    var speed: UInt64

    var isActive: Bool { isUp && !(ipv4.isEmpty && ipv6.isEmpty) }
    var isLoopback: Bool { bsdName.hasPrefix("lo") }
}

struct NetSnapshot {
    var interfaces: [InterfaceInfo] = []
    var inRate: Double = 0
    var outRate: Double = 0
    var totalIn: UInt64 = 0
    var totalOut: UInt64 = 0
    var latency: Double?
    var primary: InterfaceInfo? {
        interfaces.first { $0.isActive && !$0.isLoopback && !$0.ipv4.isEmpty && ($0.kind == "Wi-Fi" || $0.kind == "Ethernet") }
            ?? interfaces.first { $0.isActive && !$0.isLoopback }
    }
}

final class NetSampler {
    private var last: [String: (UInt64, UInt64)] = [:]
    private var lastTime: Date?
    private var names: [String: (String, String)] = [:]
    private var namesStamp = Date.distantPast
    private(set) var latency: Double?
    private var latencyStamp = Date.distantPast
    private var probing = false

    func sample() -> NetSnapshot {
        if Date().timeIntervalSince(namesStamp) > 30 {
            names = Self.displayNames()
            namesStamp = Date()
        }
        let counters = Self.counters()
        let addrs = Self.addresses()
        let now = Date()
        let dt = lastTime.map { now.timeIntervalSince($0) } ?? 0
        var snap = NetSnapshot()
        for c in counters {
            var inRate = 0.0, outRate = 0.0
            if dt > 0, let prev = last[c.name], c.ibytes >= prev.0, c.obytes >= prev.1 {
                inRate = Double(c.ibytes - prev.0) / dt
                outRate = Double(c.obytes - prev.1) / dt
            }
            let a = addrs[c.name]
            let named = names[c.name]
            let info = InterfaceInfo(bsdName: c.name,
                                     displayName: named?.0 ?? Self.fallbackName(c.name),
                                     kind: named?.1 ?? Self.fallbackKind(c.name),
                                     isUp: c.up,
                                     ipv4: a?.v4 ?? [],
                                     ipv6: a?.v6 ?? [],
                                     mac: a?.mac,
                                     inBytes: c.ibytes, outBytes: c.obytes,
                                     inRate: inRate, outRate: outRate,
                                     mtu: c.mtu, speed: c.baudrate)
            snap.interfaces.append(info)
            if !info.isLoopback {
                snap.inRate += inRate
                snap.outRate += outRate
                snap.totalIn += c.ibytes
                snap.totalOut += c.obytes
            }
        }
        last = Dictionary(uniqueKeysWithValues: counters.map { ($0.name, ($0.ibytes, $0.obytes)) })
        lastTime = now
        snap.interfaces.sort { lhs, rhs in
            if lhs.isActive != rhs.isActive { return lhs.isActive }
            if lhs.isLoopback != rhs.isLoopback { return !lhs.isLoopback }
            return lhs.bsdName < rhs.bsdName
        }
        if Date().timeIntervalSince(latencyStamp) > 10 { probeLatency() }
        snap.latency = latency
        return snap
    }

    private func probeLatency() {
        guard !probing else { return }
        probing = true
        latencyStamp = Date()
        let start = Date()
        let conn = NWConnection(host: "1.1.1.1", port: 443, using: .tcp)
        let queue = DispatchQueue(label: "latency")
        var done = false
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if !done { done = true; self?.latency = Date().timeIntervalSince(start) * 1000 }
                conn.cancel()
                self?.probing = false
            case .failed, .cancelled:
                if !done { done = true; self?.latency = nil }
                self?.probing = false
            default: break
            }
        }
        conn.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 3) { if !done { done = true; conn.cancel() } }
    }

    struct Counter { var name: String; var ibytes: UInt64; var obytes: UInt64; var up: Bool; var mtu: Int; var baudrate: UInt64 }

    static func counters() -> [Counter] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return [] }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return [] }
        var result: [Counter] = []
        var offset = 0
        buf.withUnsafeBytes { raw in
            while offset + 4 <= len {
                let msglen = raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self)
                let type = raw.loadUnaligned(fromByteOffset: offset + 3, as: UInt8.self)
                if msglen == 0 { break }
                if Int32(type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= len {
                    let m = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var nameBuf = [CChar](repeating: 0, count: Int(IF_NAMESIZE) + 1)
                    if if_indextoname(UInt32(m.ifm_index), &nameBuf) != nil {
                        let name = String(cString: nameBuf)
                        result.append(Counter(name: name,
                                              ibytes: m.ifm_data.ifi_ibytes,
                                              obytes: m.ifm_data.ifi_obytes,
                                              up: (m.ifm_flags & IFF_UP) != 0 && (m.ifm_flags & IFF_RUNNING) != 0,
                                              mtu: Int(m.ifm_data.ifi_mtu),
                                              baudrate: m.ifm_data.ifi_baudrate))
                    }
                }
                offset += Int(msglen)
            }
        }
        return result
    }

    static func addresses() -> [String: (v4: [String], v6: [String], mac: String?)] {
        var out: [String: (v4: [String], v6: [String], mac: String?)] = [:]
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let first = ifap else { return out }
        defer { freeifaddrs(ifap) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            let name = String(cString: cur.pointee.ifa_name)
            var entry = out[name] ?? ([], [], nil)
            if let sa = cur.pointee.ifa_addr {
                let family = Int32(sa.pointee.sa_family)
                if family == AF_INET || family == AF_INET6 {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let len = socklen_t(family == AF_INET ? MemoryLayout<sockaddr_in>.size : MemoryLayout<sockaddr_in6>.size)
                    if getnameinfo(sa, len, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let s = String(cString: host)
                        if family == AF_INET { entry.v4.append(s) } else { entry.v6.append(s) }
                    }
                } else if family == AF_LINK {
                    let mac = sa.withMemoryRebound(to: sockaddr_dl.self, capacity: 1) { dl -> String? in
                        let d = dl.pointee
                        guard d.sdl_alen == 6 else { return nil }
                        var data = d.sdl_data
                        let bytes = withUnsafeBytes(of: &data) { Array($0) }
                        let start = Int(d.sdl_nlen)
                        guard bytes.count >= start + 6 else { return nil }
                        return bytes[start..<start + 6].map { String(format: "%02x", $0) }.joined(separator: ":")
                    }
                    if let mac { entry.mac = mac }
                }
            }
            out[name] = entry
            p = cur.pointee.ifa_next
        }
        return out
    }

    static func displayNames() -> [String: (String, String)] {
        var out: [String: (String, String)] = [:]
        guard let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return out }
        for iface in all {
            guard let bsd = SCNetworkInterfaceGetBSDName(iface) as String? else { continue }
            let name = (SCNetworkInterfaceGetLocalizedDisplayName(iface) as String?) ?? bsd
            let type = (SCNetworkInterfaceGetInterfaceType(iface) as String?) ?? ""
            var kind = "Other"
            if type == (kSCNetworkInterfaceTypeIEEE80211 as String) { kind = "Wi-Fi" }
            else if type == (kSCNetworkInterfaceTypeEthernet as String) { kind = name.lowercased().contains("thunderbolt") ? "Thunderbolt" : "Ethernet" }
            else if type == "Bridge" { kind = "Bridge" }
            else if type == (kSCNetworkInterfaceTypeBluetooth as String) { kind = "Bluetooth" }
            else if type == (kSCNetworkInterfaceTypeWWAN as String) { kind = "Cellular" }
            out[bsd] = (name, kind)
        }
        return out
    }

    static func fallbackName(_ bsd: String) -> String {
        if bsd.hasPrefix("lo") { return "Loopback" }
        if bsd.hasPrefix("utun") { return "VPN tunnel (\(bsd))" }
        if bsd.hasPrefix("awdl") { return "AirDrop (\(bsd))" }
        if bsd.hasPrefix("llw") { return "Low latency WLAN (\(bsd))" }
        if bsd.hasPrefix("bridge") { return "Bridge (\(bsd))" }
        if bsd.hasPrefix("anpi") { return "Apple network (\(bsd))" }
        if bsd.hasPrefix("ap") { return "Access point (\(bsd))" }
        if bsd.hasPrefix("gif") || bsd.hasPrefix("stf") { return "Tunnel (\(bsd))" }
        return bsd
    }

    static func fallbackKind(_ bsd: String) -> String {
        if bsd.hasPrefix("lo") { return "Loopback" }
        if bsd.hasPrefix("utun") || bsd.hasPrefix("ipsec") { return "VPN" }
        if bsd.hasPrefix("bridge") { return "Bridge" }
        return "Other"
    }
}

import Foundation
import Darwin
import AppKit

enum ProcStatus: String {
    case running = "Running", sleeping = "Sleeping", stopped = "Stopped", zombie = "Zombie", idle = "Idle"
}

struct ProcInfo: Identifiable, Hashable {
    var id: Int32 { pid }
    var pid: Int32
    var ppid: Int32
    var uid: uid_t
    var user: String
    var name: String
    var path: String
    var appPath: String?
    var responsiblePid: Int32
    var cpu: Double = 0
    var cpuTime: UInt64 = 0
    var memory: Double = 0
    var resident: Double = 0
    var virtualSize: Double = 0
    var threads: Int = 0
    var diskRead: UInt64 = 0
    var diskWritten: UInt64 = 0
    var readRate: Double = 0
    var writeRate: Double = 0
    var wakeups: Double = 0
    var watts: Double = 0
    var started: Date
    var status: ProcStatus
    var restricted: Bool
    var isMine: Bool

    static func == (lhs: ProcInfo, rhs: ProcInfo) -> Bool {
        lhs.pid == rhs.pid && lhs.cpu == rhs.cpu && lhs.memory == rhs.memory && lhs.name == rhs.name && lhs.readRate == rhs.readRate && lhs.writeRate == rhs.writeRate
    }
    func hash(into hasher: inout Hasher) { hasher.combine(pid) }
}

struct AppGroup: Identifiable {
    var id: String
    var name: String
    var bundlePath: String?
    var processes: [ProcInfo]
    var cpu: Double { processes.reduce(0) { $0 + $1.cpu } }
    var memory: Double { processes.reduce(0) { $0 + $1.memory } }
    var watts: Double { processes.reduce(0) { $0 + $1.watts } }
    var diskRate: Double { processes.reduce(0) { $0 + $1.readRate + $1.writeRate } }
    var threads: Int { processes.reduce(0) { $0 + $1.threads } }
}

final class ProcessSampler {
    private struct Prev { var cpu: UInt64; var read: UInt64; var write: UInt64; var wakeups: UInt64; var energy: UInt64; var start: Date }
    private var previous: [Int32: Prev] = [:]
    private var lastTime: Date?
    private var userNames: [uid_t: String] = [:]
    private struct Static { var start: Date; var path: String; var name: String; var appPath: String?; var responsible: Int32 }
    private var statics: [Int32: Static] = [:]
    private let me = getuid()
    private typealias Responsible = @convention(c) (Int32) -> Int32
    private let responsible: Responsible? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(sym, to: Responsible.self)
    }()

    func sample() -> [ProcInfo] {
        let kinfos = Self.allKinfo()
        let now = Date()
        let dt = lastTime.map { now.timeIntervalSince($0) } ?? 0
        var next: [Int32: Prev] = [:]
        var result: [ProcInfo] = []
        result.reserveCapacity(kinfos.count)
        for kp in kinfos {
            let pid = kp.kp_proc.p_pid
            if pid == 0 { continue }
            let uid = kp.kp_eproc.e_ucred.cr_uid
            let started = Date(timeIntervalSince1970: TimeInterval(kp.kp_proc.p_starttime.tv_sec) + TimeInterval(kp.kp_proc.p_starttime.tv_usec) / 1e6)
            var comm = kp.kp_proc.p_comm
            let shortName = withUnsafeBytes(of: &comm) { raw in
                String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
            }
            let st: Static
            if let cached = statics[pid], cached.start == started {
                st = cached
            } else {
                let path = Self.path(pid)
                var name = shortName
                if !path.isEmpty {
                    let last = (path as NSString).lastPathComponent
                    if last.hasPrefix(shortName) || shortName.count >= 15 { name = last }
                }
                st = Static(start: started, path: path, name: name, appPath: Self.bundlePath(path), responsible: responsible?(pid) ?? pid)
                statics[pid] = st
            }
            let path = st.path, name = st.name
            let status: ProcStatus
            switch Int32(kp.kp_proc.p_stat) {
            case SZOMB: status = .zombie
            case SSTOP: status = .stopped
            case SRUN: status = .running
            case SIDL: status = .idle
            default: status = .sleeping
            }
            var info = ProcInfo(pid: pid, ppid: kp.kp_eproc.e_ppid, uid: uid, user: userName(uid), name: name, path: path,
                                appPath: st.appPath, responsiblePid: st.responsible,
                                started: started, status: status, restricted: true, isMine: uid == me)

            var ri = rusage_info_v6()
            let ok = withUnsafeMutablePointer(to: &ri) { p in
                p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
            } == 0
            if ok {
                info.restricted = false
                let cpu = Sys.machToNanos(ri.ri_user_time &+ ri.ri_system_time)
                let wake = ri.ri_pkg_idle_wkups &+ ri.ri_interrupt_wkups
                info.cpuTime = cpu
                info.memory = Double(ri.ri_phys_footprint)
                info.resident = Double(ri.ri_resident_size)
                info.diskRead = ri.ri_diskio_bytesread
                info.diskWritten = ri.ri_diskio_byteswritten
                if dt > 0, let p = previous[pid], p.start == started {
                    if cpu >= p.cpu { info.cpu = Double(cpu - p.cpu) / 1e9 / dt }
                    if info.diskRead >= p.read { info.readRate = Double(info.diskRead - p.read) / dt }
                    if info.diskWritten >= p.write { info.writeRate = Double(info.diskWritten - p.write) / dt }
                    if wake >= p.wakeups { info.wakeups = Double(wake - p.wakeups) / dt }
                    if ri.ri_energy_nj >= p.energy { info.watts = Double(ri.ri_energy_nj - p.energy) / 1e9 / dt }
                }
                next[pid] = Prev(cpu: cpu, read: info.diskRead, write: info.diskWritten, wakeups: wake, energy: ri.ri_energy_nj, start: started)
            }
            var task = proc_taskinfo()
            if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, Int32(MemoryLayout<proc_taskinfo>.size)) == Int32(MemoryLayout<proc_taskinfo>.size) {
                info.threads = Int(task.pti_threadnum)
                info.virtualSize = Double(task.pti_virtual_size)
                if info.resident == 0 { info.resident = Double(task.pti_resident_size) }
                if info.memory == 0 { info.memory = Double(task.pti_resident_size) }
            }
            result.append(info)
        }
        previous = next
        lastTime = now
        if statics.count > result.count * 2 {
            let alive = Set(result.map(\.pid))
            statics = statics.filter { alive.contains($0.key) }
        }
        return result
    }

    private func userName(_ uid: uid_t) -> String {
        if let n = userNames[uid] { return n }
        var name = "\(uid)"
        if let pw = getpwuid(uid) { name = String(cString: pw.pointee.pw_name) }
        userNames[uid] = name
        return name
    }

    static func allKinfo() -> [kinfo_proc] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0 else { return [] }
        size += size / 8
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride)
        guard sysctl(&mib, 4, &procs, &size, nil, 0) == 0 else { return [] }
        return Array(procs.prefix(size / MemoryLayout<kinfo_proc>.stride))
    }

    static func path(_ pid: Int32) -> String {
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let n = proc_pidpath(pid, &buf, UInt32(buf.count))
        return n > 0 ? String(cString: buf) : ""
    }

    static func bundlePath(_ path: String) -> String? {
        guard let r = path.range(of: ".app/") else { return nil }
        return String(path[..<r.lowerBound]) + ".app"
    }

    static func arguments(_ pid: Int32) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 4 else { return [] }
        let argc = buf.withUnsafeBytes { $0.load(as: Int32.self) }
        var i = 4
        while i < size && buf[i] != 0 { i += 1 }
        while i < size && buf[i] == 0 { i += 1 }
        var args: [String] = []
        var start = i
        while i < size && args.count < Int(argc) {
            if buf[i] == 0 {
                args.append(String(decoding: buf[start..<i], as: UTF8.self))
                start = i + 1
            }
            i += 1
        }
        return args
    }

    static func groupByApp(_ procs: [ProcInfo]) -> [AppGroup] {
        let byPid = Dictionary(procs.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        var groups: [String: AppGroup] = [:]
        for p in procs {
            var bundle = p.appPath
            if bundle == nil || bundle!.hasPrefix("/System/Library/") {
                if p.responsiblePid != p.pid, let r = byPid[p.responsiblePid], let rb = r.appPath { bundle = rb }
            }
            let key = bundle ?? "proc:\(p.name)"
            let name = bundle.map { AppMeta.shared.name(for: $0) } ?? p.name
            if groups[key] == nil { groups[key] = AppGroup(id: key, name: name, bundlePath: bundle, processes: []) }
            groups[key]!.processes.append(p)
        }
        return Array(groups.values)
    }

    static func quit(_ pid: Int32, force: Bool) -> Bool {
        if !force, let app = NSRunningApplication(processIdentifier: pid) {
            return app.terminate()
        }
        return kill(pid, force ? SIGKILL : SIGTERM) == 0
    }

    static func quitAsAdmin(_ pids: [Int32], force: Bool) -> Bool {
        let list = pids.map(String.init).joined(separator: " ")
        let script = "do shell script \"kill -\(force ? 9 : 15) \(list)\" with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&error)
        return error == nil
    }
}

final class AppMeta {
    static let shared = AppMeta()
    private var names: [String: String] = [:]
    private var icons: [String: NSImage] = [:]
    private let lock = NSLock()

    func name(for bundlePath: String) -> String {
        lock.lock(); defer { lock.unlock() }
        if let n = names[bundlePath] { return n }
        let b = Bundle(path: bundlePath)
        let n = (b?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (b?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? ((bundlePath as NSString).lastPathComponent as NSString).deletingPathExtension
        names[bundlePath] = n
        return n
    }

    func icon(for path: String?) -> NSImage {
        let key = path ?? "__exec"
        lock.lock(); defer { lock.unlock() }
        if let i = icons[key] { return i }
        let img: NSImage
        if let path, !path.isEmpty {
            img = NSWorkspace.shared.icon(forFile: path)
        } else {
            img = NSWorkspace.shared.icon(for: .unixExecutable)
        }
        img.size = NSSize(width: 32, height: 32)
        icons[key] = img
        return img
    }
}

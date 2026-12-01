import Foundation
import Darwin

struct SizeResult {
    var bytes: Int64 = 0
    var files: Int = 0
    var children: [String: Int64] = [:]
    var denied = false
}

enum FileSizer {
    static func measure(_ path: String, childLevel: Bool = false, olderThan: Date? = nil, extensions: Set<String>? = nil,
                        cancelled: () -> Bool = { false }) -> SizeResult {
        var result = SizeResult()
        guard let cPath = strdup(path) else { return result }
        defer { free(cPath) }
        var paths: [UnsafeMutablePointer<CChar>?] = [cPath, nil]
        guard let fts = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else {
            result.denied = true
            return result
        }
        defer { fts_close(fts) }
        let cutoff = olderThan?.timeIntervalSince1970
        var currentChild: String?
        var counter = 0
        while let entry = fts_read(fts) {
            counter += 1
            if counter & 0x3FF == 0 && cancelled() { break }
            let e = entry.pointee
            let level = Int(e.fts_level)
            switch Int32(e.fts_info) {
            case FTS_D:
                if level == 1 { currentChild = name(e) }
            case FTS_DNR, FTS_ERR:
                if Int32(e.fts_errno) == EPERM || Int32(e.fts_errno) == EACCES { result.denied = true }
            case FTS_F, FTS_SL, FTS_SLNONE, FTS_DEFAULT:
                guard let st = e.fts_statp?.pointee else { continue }
                if let cutoff, Double(st.st_mtimespec.tv_sec) > cutoff { continue }
                if let extensions {
                    let n = name(e).lowercased()
                    guard let dot = n.lastIndex(of: "."), extensions.contains(String(n[n.index(after: dot)...])) else { continue }
                }
                let size = Int64(st.st_blocks) * 512
                result.bytes += size
                result.files += 1
                if childLevel {
                    if level == 1 {
                        result.children[name(e), default: 0] += size
                    } else if level > 1, let c = currentChild {
                        result.children[c, default: 0] += size
                    }
                }
            default:
                break
            }
        }
        return result
    }

    private static func name(_ e: FTSENT) -> String {
        var e = e
        return withUnsafePointer(to: &e.fts_name) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(e.fts_namelen) + 1) {
                String(decoding: UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self), count: Int(e.fts_namelen)), as: UTF8.self)
            }
        }
    }

    static func children(of path: String) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: path))?.filter { $0 != ".DS_Store" }.map { (path as NSString).appendingPathComponent($0) } ?? []
    }

    static func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    static func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

    static func modified(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    static func parallelMap<T, R>(_ items: [T], _ transform: (T) -> R) -> [R] {
        var results = [R?](repeating: nil, count: items.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: items.count) { i in
            let r = transform(items[i])
            lock.lock(); results[i] = r; lock.unlock()
        }
        return results.map { $0! }
    }
}

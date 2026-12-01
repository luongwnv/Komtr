import Foundation
import AppKit
import Observation

enum StorageKind { case free, user, appData, developer, caches, apps, system, trash }
enum CleanHint { case none, safe, partial, review }

final class StorageNode: Identifiable {
    let id: String
    var name: String
    var path: String?
    var size: Int64
    var kind: StorageKind
    var hint: CleanHint
    var children: [StorageNode]
    var childrenLoaded: Bool
    var category: String
    var isDirectory: Bool

    init(id: String, name: String, path: String?, size: Int64, kind: StorageKind, hint: CleanHint = .none,
         children: [StorageNode] = [], childrenLoaded: Bool = true, category: String, isDirectory: Bool = true) {
        self.id = id; self.name = name; self.path = path; self.size = size; self.kind = kind; self.hint = hint
        self.children = children; self.childrenLoaded = childrenLoaded; self.category = category; self.isDirectory = isDirectory
    }

    var canDrill: Bool { (childrenLoaded && children.count > 1) || (!childrenLoaded && isDirectory && path != nil) }
}

@Observable
final class StorageModel {
    static let shared = StorageModel()

    var root: StorageNode?
    var trail: [StorageNode] = []
    var scanning = false
    var progress: Double = 0
    var progressText = ""
    var scannedAt: Date?
    var version = 0
    var volumeTotal: Int64 = 0
    var volumeFree: Int64 = 0

    var current: StorageNode? { trail.last ?? root }

    func scan() {
        guard !scanning else { return }
        scanning = true
        progress = 0
        progressText = tr("Reading what takes the space")
        Task.detached(priority: .userInitiated) { [self] in
            let tree = self.buildTree()
            await MainActor.run {
                self.root = tree
                self.trail = []
                self.scanning = false
                self.scannedAt = Date()
                self.version += 1
            }
        }
    }

    func drill(_ node: StorageNode) {
        guard node.canDrill else { return }
        if node.childrenLoaded {
            trail.append(node)
            version += 1
            return
        }
        guard let path = node.path else { return }
        progressText = trf("Measuring %@", node.name)
        scanning = true
        Task.detached(priority: .userInitiated) { [self] in
            let r = FileSizer.measure(path, childLevel: true)
            let kids = r.children.map { name, size -> StorageNode in
                let p = (path as NSString).appendingPathComponent(name)
                return StorageNode(id: p, name: name, path: p, size: size, kind: node.kind, hint: node.hint,
                                   childrenLoaded: false, category: node.category, isDirectory: FileSizer.isDirectory(p))
            }
            await MainActor.run {
                node.children = kids.sorted { $0.size > $1.size }
                node.childrenLoaded = true
                self.scanning = false
                if node.children.count > 1 { self.trail.append(node) }
                self.version += 1
            }
        }
    }

    func goUp(to index: Int?) {
        if let index { trail = Array(trail.prefix(index + 1)) } else { trail = [] }
        version += 1
    }

    private struct Source {
        var category: String
        var kind: StorageKind
        var hint: CleanHint
        var paths: [String]
    }

    private func buildTree() -> StorageNode {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        func h(_ rel: String) -> String { (home as NSString).appendingPathComponent(rel) }

        let vol = DiskSampler.volumes().first(where: \.isRoot)
        let total = Int64(vol?.total ?? 0)
        let free = Int64(vol?.available ?? 0)

        let standard: Set<String> = ["Applications", "Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public"]
        let toolchainNames: Set<String> = ["go", ".npm", ".cargo", ".rustup", ".gradle", ".m2", ".pyenv", ".nvm", ".bun", ".cache", ".local",
                                           ".android", ".cocoapods", ".gem", ".expo", ".vscode", ".cursor", ".docker", ".deno", ".dotnet",
                                           ".swiftpm", ".rbenv", ".sdkman", ".konan", ".pub-cache", ".flutter"]
        let chatWords = ["messages", "wechat", "xinwechat", "telegram", "whatsapp", "zalo", "discord", "slack", "signal", "teams",
                         "messenger", "line", "viber", "skype", "facebook"]

        var projects: [String] = [], toolchains: [String] = [], hidden: [String] = []
        for name in (try? fm.contentsOfDirectory(atPath: home)) ?? [] {
            let p = h(name)
            guard FileSizer.isDirectory(p) else { continue }
            if standard.contains(name) || name == ".Trash" { continue }
            if toolchainNames.contains(name) { toolchains.append(p) }
            else if name.hasPrefix(".") { hidden.append(p) }
            else { projects.append(p) }
        }
        for extra in ["/opt/homebrew", h("Library/Android")] where FileSizer.exists(extra) { toolchains.append(extra) }

        var chats: [String] = [h("Library/Messages")]
        var appData: [String] = []
        for base in ["Library/Application Support", "Library/Containers", "Library/Group Containers"] {
            for p in FileSizer.children(of: h(base)) {
                let lower = (p as NSString).lastPathComponent.lowercased()
                if chatWords.contains(where: { lower.contains($0) }) { chats.append(p) } else { appData.append(p) }
            }
        }
        let libraryCovered: Set<String> = ["Application Support", "Containers", "Group Containers", "Caches", "Developer", "Messages", "Mobile Documents"]
        let otherLibrary = FileSizer.children(of: h("Library")).filter { !libraryCovered.contains(($0 as NSString).lastPathComponent) }

        let sources: [Source] = [
            Source(category: "Projects and code", kind: .user, hint: .none, paths: projects),
            Source(category: "Documents and downloads", kind: .user, hint: .review, paths: [h("Documents"), h("Downloads"), h("Desktop")]),
            Source(category: "Photos and media", kind: .user, hint: .none, paths: [h("Pictures"), h("Movies"), h("Music")]),
            Source(category: "iCloud Drive files", kind: .user, hint: .none, paths: FileSizer.children(of: h("Library/Mobile Documents"))),
            Source(category: "Chats", kind: .user, hint: .none, paths: chats),
            Source(category: "App caches", kind: .caches, hint: .safe, paths: FileSizer.children(of: h("Library/Caches"))),
            Source(category: "App data", kind: .appData, hint: .none, paths: appData),
            Source(category: "Xcode and iOS development", kind: .developer, hint: .partial, paths: FileSizer.children(of: h("Library/Developer"))),
            Source(category: "Developer toolchains", kind: .developer, hint: .partial, paths: toolchains),
            Source(category: "Hidden folders", kind: .appData, hint: .none, paths: hidden),
            Source(category: "Other library", kind: .appData, hint: .none, paths: otherLibrary),
            Source(category: "Apps", kind: .apps, hint: .none, paths: FileSizer.children(of: "/Applications") + FileSizer.children(of: h("Applications"))),
            Source(category: "Trash", kind: .trash, hint: .review, paths: [h(".Trash")]),
        ]

        var jobs: [(Int, String)] = []
        for (i, s) in sources.enumerated() { for p in s.paths where FileSizer.exists(p) { jobs.append((i, p)) } }
        jobs.append((-1, "/Library"))
        var done = 0
        let lock = NSLock()
        let results: [SizeResult] = FileSizer.parallelMap(jobs) { job in
            let r = FileSizer.measure(job.1, childLevel: true)
            lock.lock(); done += 1; let d = done; lock.unlock()
            if d % 6 == 0 {
                DispatchQueue.main.async {
                    self.progress = Double(d) / Double(jobs.count)
                    self.progressText = trf("Measured %@ of %@ places", d, jobs.count)
                }
            }
            return r
        }

        var categories: [StorageNode] = []
        var systemLibrary: Int64 = 0
        var grouped: [Int: [StorageNode]] = [:]
        for (k, job) in jobs.enumerated() {
            let r = results[k]
            if job.0 < 0 { systemLibrary = r.bytes; continue }
            guard r.bytes > 0 else { continue }
            let s = sources[job.0]
            let path = job.1
            let isDir = FileSizer.isDirectory(path)
            var name = FileManager.default.displayName(atPath: path)
            if s.category == "App data" || s.category == "App caches" { name = CleanupModel.prettyName((path as NSString).lastPathComponent) }
            if s.category == "iCloud Drive files" { name = name.replacingOccurrences(of: "com~apple~", with: "").replacingOccurrences(of: "~", with: ".") }
            let node = StorageNode(id: path, name: name, path: path, size: r.bytes, kind: s.kind,
                                   hint: path.hasSuffix("/Downloads") ? .review : (s.category == "Documents and downloads" ? .none : s.hint),
                                   childrenLoaded: false, category: s.category, isDirectory: isDir)
            if isDir && !r.children.isEmpty {
                node.children = r.children.map { cname, csize in
                    let cp = (path as NSString).appendingPathComponent(cname)
                    return StorageNode(id: cp, name: cname, path: cp, size: csize, kind: s.kind, hint: node.hint,
                                       childrenLoaded: false, category: s.category, isDirectory: true)
                }.sorted { $0.size > $1.size }
                node.childrenLoaded = true
                if node.children.count <= 1 { node.children = []; node.childrenLoaded = !isDir }
            }
            grouped[job.0, default: []].append(node)
        }
        for (i, s) in sources.enumerated() {
            guard let kids = grouped[i], !kids.isEmpty else { continue }
            let size = kids.reduce(0) { $0 + $1.size }
            categories.append(StorageNode(id: "cat:" + s.category, name: s.category, path: nil, size: size, kind: s.kind, hint: s.hint,
                                          children: kids.sorted { $0.size > $1.size }, category: s.category))
        }
        let measured = categories.reduce(0) { $0 + $1.size }
        let used = max(0, total - free)
        let remainder = max(0, used - measured - systemLibrary)
        var systemKids: [StorageNode] = []
        if systemLibrary > 0 {
            systemKids.append(StorageNode(id: "/Library", name: "System Library", path: "/Library", size: systemLibrary, kind: .system,
                                          childrenLoaded: false, category: "System and others"))
        }
        if remainder > 0 {
            systemKids.append(StorageNode(id: "sys:rest", name: "macOS, snapshots and unreadable", path: nil, size: remainder, kind: .system,
                                          category: "System and others", isDirectory: false))
        }
        let systemSize = systemKids.reduce(0) { $0 + $1.size }
        if systemSize > 0 {
            categories.append(StorageNode(id: "cat:system", name: "System and others", path: nil, size: systemSize, kind: .system,
                                          children: systemKids, category: "System and others"))
        }
        categories.append(StorageNode(id: "free", name: "Free", path: nil, size: free, kind: .free, category: "Free", isDirectory: false))
        DispatchQueue.main.async {
            self.volumeTotal = total
            self.volumeFree = free
        }
        return StorageNode(id: "root", name: vol?.name ?? "Macintosh HD", path: "/", size: total, kind: .system,
                           children: categories.sorted { $0.size > $1.size }, category: "")
    }
}

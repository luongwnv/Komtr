import Foundation
import AppKit
import Observation

enum CleanKind: String, CaseIterable, Identifiable {
    case caches, developer, packageCaches, logs, temporary, installers, agentSessions, trash
    var id: String { rawValue }

    var title: String { tr(rawTitle) }
    var detail: String { tr(rawDetail) }
    var note: String? { rawNote.map(tr) }

    var rawTitle: String {
        switch self {
        case .caches: "Caches"
        case .developer: "Developer"
        case .packageCaches: "Package Caches"
        case .logs: "Logs"
        case .temporary: "Temporary Files"
        case .installers: "Installers"
        case .agentSessions: "Agent Sessions"
        case .trash: "Trash"
        }
    }

    var rawDetail: String {
        switch self {
        case .caches: "Apps make them again as they need them"
        case .developer: "Xcode's builds, device support and simulator caches"
        case .packageCaches: "Downloads package managers fetch again as they install"
        case .logs: "Apps' logs and crash reports"
        case .temporary: "Left by apps, unchanged for three days"
        case .installers: "Disk images and packages left in Downloads"
        case .agentSessions: "Claude Code's and Codex's sessions over a month old"
        case .trash: "Deleted for good"
        }
    }

    var icon: String {
        switch self {
        case .caches: "archivebox"
        case .developer: "hammer"
        case .packageCaches: "shippingbox"
        case .logs: "doc.text"
        case .temporary: "clock.arrow.circlepath"
        case .installers: "opticaldiscdrive"
        case .agentSessions: "sparkles"
        case .trash: "trash"
        }
    }

    var safeByDefault: Bool {
        switch self {
        case .caches, .developer, .packageCaches, .logs, .temporary: true
        case .installers, .agentSessions, .trash: false
        }
    }

    var rawNote: String? {
        switch self {
        case .developer: "Xcode builds your projects from scratch the next time."
        case .trash: "What is in the Trash is deleted for good."
        case .agentSessions: "Claude Code and Codex can no longer resume the sessions removed."
        default: nil
        }
    }
}

struct CleanItem: Identifiable, Hashable {
    var id: String
    var kind: CleanKind
    var name: String
    var path: String
    var targets: [String]
    var removeContentsOnly: Bool
    var olderThan: Date?
    var size: Int64 = 0
    var files: Int = 0
    var blockedBy: String?
    var denied = false
    var modified: Date?
}

enum CleanState: Equatable {
    case idle, scanning(String), cleaning(String), done
}

@Observable
final class CleanupModel {
    static let shared = CleanupModel()

    var items: [CleanItem] = []
    var selected: Set<String> = []
    var state: CleanState = .idle
    var lastScan: Date?
    var lastFreed: Int64?
    var needsFullDiskAccess = false
    @ObservationIgnored private var cancelFlag = false

    var totalFound: Int64 { items.reduce(0) { $0 + $1.size } }
    var totalSelected: Int64 { items.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.size } }
    var safeTotal: Int64 { items.filter { $0.kind.safeByDefault && $0.blockedBy == nil }.reduce(0) { $0 + $1.size } }
    var isBusy: Bool {
        switch state { case .scanning, .cleaning: true; default: false }
    }

    func items(of kind: CleanKind) -> [CleanItem] { items.filter { $0.kind == kind }.sorted { $0.size > $1.size } }
    func size(of kind: CleanKind) -> Int64 { items(of: kind).reduce(0) { $0 + $1.size } }

    func cancel() { cancelFlag = true }

    func scan() {
        guard !isBusy else { return }
        cancelFlag = false
        state = .scanning("Looking through caches, logs and temporary files")
        Task.detached(priority: .userInitiated) { [self] in
            let candidates = Self.candidates()
            var done = 0
            let lock = NSLock()
            let measured: [CleanItem] = FileSizer.parallelMap(candidates) { item in
                var item = item
                var total = SizeResult()
                for t in item.targets {
                    let r = FileSizer.measure(t, olderThan: item.olderThan, cancelled: { self.cancelFlag })
                    total.bytes += r.bytes
                    total.files += r.files
                    total.denied = total.denied || r.denied
                }
                item.size = total.bytes
                item.files = total.files
                item.denied = total.denied && total.bytes == 0
                lock.lock(); done += 1; let d = done; lock.unlock()
                if d % 8 == 0 {
                    DispatchQueue.main.async { self.state = .scanning(trf("Measuring %@ of %@ places", d, candidates.count)) }
                }
                return item
            }
            let kept = measured.filter { $0.size > 0 || ($0.denied && $0.kind == .trash) }
            let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier).map { $0.lowercased() })
            let final = kept.map { item -> CleanItem in
                var item = item
                if item.kind == .caches, running.contains((item.path as NSString).lastPathComponent.lowercased()) {
                    item.blockedBy = item.name
                }
                return item
            }
            await MainActor.run {
                let cancelled = self.cancelFlag
                self.items = final
                self.needsFullDiskAccess = final.contains { $0.kind == .trash && $0.denied }
                self.selected = Set(final.filter { $0.kind.safeByDefault && $0.blockedBy == nil && !$0.denied }.map(\.id))
                self.state = cancelled ? .idle : .done
                self.lastScan = Date()
                if cancelled { ToastCenter.shared.show("Scan cancelled") }
            }
        }
    }

    func clean(_ ids: Set<String>) {
        guard !isBusy else { return }
        let targets = items.filter { ids.contains($0.id) && $0.blockedBy == nil }
        guard !targets.isEmpty else { return }
        cancelFlag = false
        state = .cleaning("Cleaning")
        Task.detached(priority: .userInitiated) { [self] in
            var freed: Int64 = 0
            var failures = 0
            for (i, item) in targets.enumerated() {
                if self.cancelFlag { break }
                DispatchQueue.main.async { self.state = .cleaning(trf("Cleaning %@ (%@ of %@)", item.name, i + 1, targets.count)) }
                let (ok, fail) = Self.remove(item)
                freed += ok
                failures += fail
            }
            let freedTotal = freed, failed = failures
            await MainActor.run {
                let freed = freedTotal, failures = failed
                self.lastFreed = freed
                self.state = .done
                if failures > 0 {
                    ToastCenter.shared.show(trf("Freed %@; %@ files couldn't be removed", Fmt.bytes(freed), failures), error: true)
                } else {
                    ToastCenter.shared.show(trf("Freed %@", Fmt.bytes(freed)))
                }
                self.state = .idle
                self.scan()
            }
        }
    }

    private static func remove(_ item: CleanItem) -> (Int64, Int) {
        let fm = FileManager.default
        var freed: Int64 = 0
        var failures = 0
        for target in item.targets {
            var victims: [String] = []
            if let older = item.olderThan {
                if let en = fm.enumerator(atPath: target) {
                    while let rel = en.nextObject() as? String {
                        let full = (target as NSString).appendingPathComponent(rel)
                        if !FileSizer.isDirectory(full), let mod = FileSizer.modified(full), mod < older { victims.append(full) }
                    }
                }
            } else if item.removeContentsOnly {
                victims = FileSizer.children(of: target)
            } else {
                victims = [target]
            }
            for v in victims {
                let size = FileSizer.measure(v).bytes
                do {
                    try fm.removeItem(atPath: v)
                    freed += size
                } catch {
                    failures += 1
                }
            }
        }
        return (freed, failures)
    }

    static func candidates() -> [CleanItem] {
        let home = NSHomeDirectory()
        func p(_ rel: String) -> String { (home as NSString).appendingPathComponent(rel) }
        var out: [CleanItem] = []
        func add(_ kind: CleanKind, _ name: String, _ paths: [String], contentsOnly: Bool = true, olderThan: Date? = nil) {
            let existing = paths.filter { FileSizer.exists($0) }
            guard !existing.isEmpty else { return }
            out.append(CleanItem(id: kind.rawValue + ":" + existing[0], kind: kind, name: name, path: existing[0], targets: existing,
                                 removeContentsOnly: contentsOnly, olderThan: olderThan, modified: FileSizer.modified(existing[0])))
        }

        let packageCaches: [(String, [String])] = [
            ("npm", [p(".npm/_cacache")]),
            ("pnpm", [p("Library/pnpm/store"), p("Library/Caches/pnpm")]),
            ("Yarn", [p("Library/Caches/Yarn")]),
            ("Bun", [p(".bun/install/cache"), p("Library/Caches/bun")]),
            ("pip", [p("Library/Caches/pip")]),
            ("uv", [p(".cache/uv")]),
            ("Homebrew", [p("Library/Caches/Homebrew")]),
            ("Cargo", [p(".cargo/registry/cache"), p(".cargo/git/db")]),
            ("Go build", [p("Library/Caches/go-build")]),
            ("Gradle", [p(".gradle/caches")]),
            ("CocoaPods", [p("Library/Caches/CocoaPods")]),
            ("Swift Package Manager", [p("Library/Caches/org.swift.swiftpm")]),
            ("Deno", [p("Library/Caches/deno")]),
            ("Playwright", [p("Library/Caches/ms-playwright")]),
            ("node-gyp", [p("Library/Caches/node-gyp")]),
            ("TypeScript", [p("Library/Caches/typescript")]),
        ]
        var claimed = Set<String>()
        for (name, paths) in packageCaches {
            add(.packageCaches, name, paths)
            paths.forEach { claimed.insert($0) }
        }

        for path in FileSizer.children(of: p("Library/Caches")) where !claimed.contains(path) && FileSizer.isDirectory(path) {
            let folder = (path as NSString).lastPathComponent
            add(.caches, prettyName(folder), [path])
        }

        add(.developer, "Xcode DerivedData", [p("Library/Developer/Xcode/DerivedData")])
        add(.developer, "Xcode Device Support", [p("Library/Developer/Xcode/iOS DeviceSupport"), p("Library/Developer/Xcode/watchOS DeviceSupport"), p("Library/Developer/Xcode/tvOS DeviceSupport")])
        add(.developer, "Xcode Previews", [p("Library/Developer/Xcode/UserData/Previews")])
        add(.developer, "Simulator Caches", [p("Library/Developer/CoreSimulator/Caches")])
        add(.developer, "Xcode Archives Products", [p("Library/Developer/Xcode/Products")])

        for path in FileSizer.children(of: p("Library/Logs")) {
            add(.logs, prettyName((path as NSString).lastPathComponent), [path], contentsOnly: FileSizer.isDirectory(path))
        }

        let threeDays = Date().addingTimeInterval(-3 * 86400)
        add(.temporary, "Temporary files", [NSTemporaryDirectory()], olderThan: threeDays)

        let installerExt: Set<String> = ["dmg", "pkg", "mpkg", "iso", "xip"]
        for path in FileSizer.children(of: p("Downloads")) {
            let ext = (path as NSString).pathExtension.lowercased()
            if installerExt.contains(ext) {
                add(.installers, (path as NSString).lastPathComponent, [path], contentsOnly: false)
            }
        }

        let monthAgo = Date().addingTimeInterval(-30 * 86400)
        for path in FileSizer.children(of: p(".claude/projects")) where FileSizer.isDirectory(path) {
            let name = (path as NSString).lastPathComponent.replacingOccurrences(of: "-", with: "/")
            add(.agentSessions, "Claude Code: " + (name as NSString).lastPathComponent, [path], olderThan: monthAgo)
        }
        add(.agentSessions, "Codex sessions", [p(".codex/sessions")], olderThan: monthAgo)
        add(.agentSessions, "Codex archived sessions", [p(".codex/archived_sessions")], olderThan: monthAgo)

        add(.trash, "Trash", [p(".Trash")])
        return out
    }

    static func prettyName(_ folder: String) -> String {
        if folder.contains("."), let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: folder) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        if folder.hasPrefix("com.apple.") {
            return String(folder.dropFirst("com.apple.".count))
        }
        return folder
    }
}

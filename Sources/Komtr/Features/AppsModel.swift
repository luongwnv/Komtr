import Foundation
import AppKit
import Observation

enum AppSource: String { case appStore = "App Store", homebrew = "Homebrew", direct = "Direct", apple = "Apple" }

struct InstalledApp: Identifiable, Hashable {
    var id: String { path }
    var name: String
    var bundleID: String
    var version: String
    var path: String
    var size: Int64?
    var lastOpened: Date?
    var source: AppSource
    var arch: String
    var caskToken: String?
}

struct BrewPackage: Identifiable, Hashable {
    enum Kind: String { case formula, cask }
    var id: String { kind.rawValue + ":" + name }
    var name: String
    var displayName: String
    var kind: Kind
    var installed: [String]
    var latest: String
    var desc: String
    var homepage: String
    var outdated: Bool
    var pinned: Bool
    var onRequest: Bool
    var dependencies: [String]
    var installedAt: Date?
}

struct MiseTool: Identifiable, Hashable {
    var id: String { name + "@" + version }
    var name: String
    var version: String
    var active: Bool
    var source: String?
}

@Observable
final class AppsModel {
    static let shared = AppsModel()

    var apps: [InstalledApp] = []
    var brew: [BrewPackage] = []
    var mise: [MiseTool] = []
    var loadingApps = false
    var loadingBrew = false
    var brewAvailable = Sys.which("brew") != nil
    var miseAvailable = Sys.which("mise") != nil
    var busy: [String: String] = [:]
    var brewCheckedAt: Date?

    var updates: [BrewPackage] { brew.filter(\.outdated) }

    func loadAll() {
        if apps.isEmpty { loadApps() }
        if brew.isEmpty && brewAvailable { loadBrew() }
        if mise.isEmpty && miseAvailable { loadMise() }
    }

    func loadApps() {
        guard !loadingApps else { return }
        loadingApps = true
        Task.detached(priority: .userInitiated) { [self] in
            let found = Self.scanApps()
            await MainActor.run {
                self.apps = found.map { app in
                    var a = app
                    if let cask = self.brew.first(where: { $0.kind == .cask && $0.displayName == a.name }) { a.source = .homebrew; a.caskToken = cask.name }
                    return a
                }
                self.loadingApps = false
            }
            let sized: [(String, Int64)] = FileSizer.parallelMap(found) { ($0.path, FileSizer.measure($0.path).bytes) }
            let map = Dictionary(uniqueKeysWithValues: sized)
            await MainActor.run {
                for i in self.apps.indices { self.apps[i].size = map[self.apps[i].path] }
            }
        }
    }

    static func scanApps() -> [InstalledApp] {
        var paths: [String] = []
        for dir in ["/Applications", "/Applications/Utilities", NSHomeDirectory() + "/Applications"] {
            for p in FileSizer.children(of: dir) where p.hasSuffix(".app") { paths.append(p) }
            for sub in FileSizer.children(of: dir) where !sub.hasSuffix(".app") && FileSizer.isDirectory(sub) && dir == "/Applications" && !sub.hasSuffix("Utilities") {
                for p in FileSizer.children(of: sub) where p.hasSuffix(".app") { paths.append(p) }
            }
        }
        return paths.compactMap { path in
            guard let b = Bundle(path: path) else { return nil }
            let name = FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
            let version = (b.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? ""
            let bid = b.bundleIdentifier ?? ""
            let archs = b.executableArchitectures?.map(\.intValue) ?? []
            let arm = archs.contains(NSBundleExecutableArchitectureARM64)
            let x86 = archs.contains(NSBundleExecutableArchitectureX86_64)
            let arch = arm && x86 ? "Universal" : (arm ? "Apple silicon" : (x86 ? "Intel" : "-"))
            var source: AppSource = .direct
            if FileSizer.exists(path + "/Contents/_MASReceipt/receipt") { source = .appStore }
            else if bid.hasPrefix("com.apple.") { source = .apple }
            var last: Date?
            if let item = MDItemCreate(kCFAllocatorDefault, path as CFString),
               let d = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date { last = d }
            return InstalledApp(name: name, bundleID: bid, version: version, path: path, lastOpened: last, source: source, arch: arch)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func loadBrew(refresh: Bool = false) {
        guard !loadingBrew, let brewPath = Sys.which("brew") else { return }
        loadingBrew = true
        Task.detached(priority: .utility) { [self] in
            if refresh { Sys.run(brewPath, ["update"], timeout: 180) }
            let r = Sys.run(brewPath, ["info", "--json=v2", "--installed"], env: ["HOMEBREW_NO_AUTO_UPDATE": "1"], timeout: 120)
            var list: [BrewPackage] = []
            if let data = r.out.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                for f in (json["formulae"] as? [[String: Any]]) ?? [] {
                    let inst = (f["installed"] as? [[String: Any]]) ?? []
                    let versions = (f["versions"] as? [String: Any]) ?? [:]
                    let time = (inst.last?["time"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                    list.append(BrewPackage(name: f["name"] as? String ?? "", displayName: f["name"] as? String ?? "", kind: .formula,
                                            installed: inst.compactMap { $0["version"] as? String },
                                            latest: versions["stable"] as? String ?? "",
                                            desc: f["desc"] as? String ?? "", homepage: f["homepage"] as? String ?? "",
                                            outdated: f["outdated"] as? Bool ?? false, pinned: f["pinned"] as? Bool ?? false,
                                            onRequest: inst.contains { ($0["installed_on_request"] as? Bool) == true },
                                            dependencies: f["dependencies"] as? [String] ?? [], installedAt: time))
                }
                for c in (json["casks"] as? [[String: Any]]) ?? [] {
                    let token = c["token"] as? String ?? ""
                    var appName = (c["name"] as? [String])?.first ?? token
                    for art in (c["artifacts"] as? [[String: Any]]) ?? [] {
                        if let a = (art["app"] as? [Any])?.first as? String { appName = a.replacingOccurrences(of: ".app", with: "") }
                    }
                    list.append(BrewPackage(name: token, displayName: appName, kind: .cask,
                                            installed: [(c["installed"] as? String) ?? ""], latest: c["version"] as? String ?? "",
                                            desc: c["desc"] as? String ?? "", homepage: c["homepage"] as? String ?? "",
                                            outdated: c["outdated"] as? Bool ?? false, pinned: false, onRequest: true, dependencies: [], installedAt: nil))
                }
            }
            let finalList = list
            await MainActor.run {
                let list = finalList
                self.brew = list.sorted { $0.name < $1.name }
                self.loadingBrew = false
                self.brewCheckedAt = Date()
                for i in self.apps.indices {
                    if let cask = list.first(where: { $0.kind == .cask && $0.displayName == self.apps[i].name }) {
                        self.apps[i].source = .homebrew
                        self.apps[i].caskToken = cask.name
                    }
                }
            }
        }
    }

    func loadMise() {
        guard let mise = Sys.which("mise") else { return }
        Task.detached(priority: .utility) { [self] in
            let r = Sys.run(mise, ["ls", "--json"], timeout: 30)
            var tools: [MiseTool] = []
            if let data = r.out.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) as? [String: [[String: Any]]] {
                for (name, versions) in json {
                    for v in versions {
                        tools.append(MiseTool(name: name, version: v["version"] as? String ?? "", active: v["active"] as? Bool ?? false,
                                              source: (v["source"] as? [String: Any])?["path"] as? String))
                    }
                }
            }
            let found = tools
            await MainActor.run { self.mise = found.sorted { ($0.name, $0.version) < ($1.name, $1.version) } }
        }
    }

    func runBrew(_ args: [String], label: String, key: String, done: String) {
        guard let brewPath = Sys.which("brew") else { return }
        busy[key] = label
        Task.detached(priority: .userInitiated) { [self] in
            let r = Sys.run(brewPath, args, env: ["HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_INSTALL_CLEANUP": "1"], timeout: 1800)
            await MainActor.run {
                self.busy[key] = nil
                if r.status == 0 {
                    ToastCenter.shared.show(done)
                } else {
                    let reason = r.err.split(separator: "\n").last(where: { !$0.isEmpty }).map(String.init) ?? "brew exited with \(r.status)"
                    ToastCenter.shared.show(reason, error: true)
                }
                self.loadBrew()
                if args.contains("--cask") { self.loadApps() }
            }
        }
    }

    func runMise(_ args: [String], key: String, done: String) {
        guard let mise = Sys.which("mise") else { return }
        busy[key] = "Removing"
        Task.detached { [self] in
            let r = Sys.run(mise, args, timeout: 600)
            await MainActor.run {
                self.busy[key] = nil
                ToastCenter.shared.show(r.status == 0 ? done : trf("Couldn't change %@", key), error: r.status != 0)
                self.loadMise()
            }
        }
    }

    func moveToTrash(_ app: InstalledApp) {
        busy[app.id] = "Moving to the Trash"
        for running in NSWorkspace.shared.runningApplications where running.bundleURL?.path == app.path {
            running.terminate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            NSWorkspace.shared.recycle([URL(fileURLWithPath: app.path)]) { _, error in
                DispatchQueue.main.async {
                    self.busy[app.id] = nil
                    if let error {
                        let script = "tell application \"Finder\" to delete POSIX file \"\(app.path)\""
                        var err: NSDictionary?
                        NSAppleScript(source: script)?.executeAndReturnError(&err)
                        if err == nil {
                            ToastCenter.shared.show(trf("Moved %@ to the Trash", app.name))
                            self.apps.removeAll { $0.id == app.id }
                        } else {
                            ToastCenter.shared.show(trf("Couldn't move %@ to the Trash: %@", app.name, error.localizedDescription), error: true)
                        }
                    } else {
                        ToastCenter.shared.show(trf("Moved %@ to the Trash", app.name))
                        self.apps.removeAll { $0.id == app.id }
                    }
                }
            }
        }
    }
}

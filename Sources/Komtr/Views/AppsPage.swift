import SwiftUI

struct AppsPage: View {
    enum Tab: String { case apps, brew, mise, updates }
    enum Sort: String { case name, size, opened }

    @State private var model = AppsModel.shared
    @State private var tab: Tab = .apps
    @State private var query = ""
    @State private var sort: Sort = .name
    @State private var brewFilter = 0
    @State private var confirmApp: InstalledApp?
    @State private var confirmBrew: (BrewPackage, String)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            ScrollView {
                LazyVStack(spacing: 6) {
                    switch tab {
                    case .apps: appsList
                    case .brew: brewList(model.brew.filter(brewFilterMatch))
                    case .mise: miseList
                    case .updates: updatesList
                    }
                }
                .padding(.bottom, 20)
            }
        }
        .padding(.horizontal, 24)
        .onAppear { model.loadAll() }
        .alert(trf("Uninstall \u{201C}%@\u{201D}?", confirmApp?.name ?? ""), isPresented: Binding(get: { confirmApp != nil }, set: { if !$0 { confirmApp = nil } })) {
            Button(confirmApp?.caskToken != nil ? "Uninstall" : "Move to Trash", role: .destructive) {
                if let app = confirmApp {
                    if let token = app.caskToken {
                        model.runBrew(["uninstall", "--cask", token], label: "Uninstalling", key: app.id, done: trf("Uninstalled %@", app.name))
                    } else {
                        model.moveToTrash(app)
                    }
                }
                confirmApp = nil
            }
            Button("Cancel", role: .cancel) { confirmApp = nil }
        } message: {
            if let app = confirmApp {
                Text(app.caskToken != nil ? trf("Homebrew uninstalls the cask %@ and deletes %@. Its settings and data stay.", app.caskToken!, app.name)
                     : "It's moved to the Trash; if it's open, it quits first. Its settings and data stay. You can put it back from the Trash.")
            }
        }
        .alert(confirmBrew?.1 ?? "", isPresented: Binding(get: { confirmBrew != nil }, set: { if !$0 { confirmBrew = nil } })) {
            Button("Continue", role: .destructive) {
                if let (pkg, title) = confirmBrew { performBrew(pkg, title) }
                confirmBrew = nil
            }
            Button("Cancel", role: .cancel) { confirmBrew = nil }
        } message: {
            if let (pkg, _) = confirmBrew {
                Text(trf("Homebrew removes %@ %@.", pkg.name, pkg.installed.joined(separator: ", ")))
            }
        }
    }

    private func performBrew(_ pkg: BrewPackage, _ title: String) {
        let cask = pkg.kind == .cask ? ["--cask"] : []
        if title.hasPrefix("Uninstall") {
            model.runBrew(["uninstall"] + cask + [pkg.name], label: "Uninstalling", key: pkg.id, done: trf("Uninstalled %@", pkg.name))
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            PillPicker(selection: $tab, options: tabs)
            Spacer()
            if tab == .apps {
                PillPicker(selection: $sort, options: [(.name, "Name"), (.size, "Size"), (.opened, "Last Opened")], compact: true)
            }
            if tab == .brew {
                PillPicker(selection: $brewFilter, options: [(0, "All"), (1, "Formulae"), (2, "Casks"), (3, "Requested")], compact: true)
            }
            SearchField(text: $query, prompt: "Search apps").frame(width: 220)
            if tab == .brew || tab == .updates {
                PillButton(title: model.loadingBrew ? "Checking…" : "Check for Updates", systemName: "arrow.clockwise", disabled: model.loadingBrew) {
                    model.loadBrew(refresh: true)
                }
            }
            if tab == .updates && !model.updates.isEmpty {
                PillButton(title: "Update All", prominent: true, disabled: model.busy["all"] != nil) {
                    model.runBrew(["upgrade"], label: "Updating", key: "all", done: "Updated everything")
                }
            }
        }
    }

    private var tabs: [(Tab, String)] {
        var t: [(Tab, String)] = [(.apps, trf("Apps %@", model.apps.count))]
        if model.brewAvailable { t.append((.brew, trf("Homebrew %@", model.brew.count))) }
        if model.miseAvailable { t.append((.mise, trf("mise %@", model.mise.count))) }
        t.append((.updates, trf("Updates %@", model.updates.count)))
        return t
    }

    private func brewFilterMatch(_ p: BrewPackage) -> Bool {
        let f: Bool
        switch brewFilter {
        case 1: f = p.kind == .formula
        case 2: f = p.kind == .cask
        case 3: f = p.onRequest
        default: f = true
        }
        return f && (query.isEmpty || p.name.localizedCaseInsensitiveContains(query) || p.desc.localizedCaseInsensitiveContains(query))
    }

    @ViewBuilder
    private var appsList: some View {
        let list = model.apps.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.bundleID.localizedCaseInsensitiveContains(query) }
            .sorted { a, b in
                switch sort {
                case .name: a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
                case .size: (a.size ?? 0) > (b.size ?? 0)
                case .opened: (a.lastOpened ?? .distantPast) > (b.lastOpened ?? .distantPast)
                }
            }
        let total = model.apps.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
        HStack {
            Text(trf("%@ apps / %@ in all", list.count, Fmt.bytes(Double(total)))).font(Fonts.small).foregroundStyle(T.inkFaint)
            Spacer()
            Button("Show Updates in App Store") { NSWorkspace.shared.open(URL(string: "macappstore://showUpdatesPage")!) }
                .buttonStyle(.plain).font(Fonts.small).foregroundStyle(T.inkSoft)
        }
        .padding(.horizontal, 4)
        if model.loadingApps && model.apps.isEmpty {
            EmptyState(systemName: "square.stack.3d.up", title: "Reading what is installed")
        }
        ForEach(list) { app in appRow(app) }
    }

    private func appRow(_ app: InstalledApp) -> some View {
        HStack(spacing: 14) {
            AppIcon(path: app.path, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(app.name).font(Fonts.bodyMedium).lineLimit(1)
                    Text(app.version).font(Fonts.small).foregroundStyle(T.inkFaint)
                }
                HStack(spacing: 6) {
                    Tag(text: app.source.rawValue.uppercased(), tone: app.source == .homebrew ? .good : (app.source == .appStore ? .dark : .neutral))
                    Tag(text: app.arch.uppercased(), tone: app.arch == "Intel" ? .warn : .neutral)
                    Text(app.bundleID).font(Fonts.code).foregroundStyle(T.inkFaint).lineLimit(1)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(app.size.map { Fmt.bytes(Double($0)) } ?? "Measuring").font(Fonts.mono)
                Text("Opened " + Fmt.ago(app.lastOpened).lowercased()).font(Fonts.small).foregroundStyle(T.inkFaint)
            }
            if let b = model.busy[app.id] {
                ProgressView().controlSize(.small)
                Text(b).font(Fonts.small).foregroundStyle(T.inkSoft)
            } else {
                Menu {
                    Button("Open") { NSWorkspace.shared.open(URL(fileURLWithPath: app.path)) }
                    Button("Show in Finder") { revealInFinder(app.path) }
                    Button("Show Package Contents") { NSWorkspace.shared.open(URL(fileURLWithPath: app.path + "/Contents")) }
                    Button("Copy Bundle Identifier") { copyToPasteboard(app.bundleID) }
                    Divider()
                    Button("Uninstall…", role: .destructive) { confirmApp = app }
                        .disabled(app.source == .apple)
                } label: {
                    Image(systemName: "ellipsis").frame(width: 30, height: 30)
                        .background(Circle().fill(T.well))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 34)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(T.panel))
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(URL(fileURLWithPath: app.path)) }
            Button("Show in Finder") { revealInFinder(app.path) }
            Button("Uninstall…") { confirmApp = app }.disabled(app.source == .apple)
        }
    }

    @ViewBuilder
    private func brewList(_ list: [BrewPackage]) -> some View {
        if model.loadingBrew && model.brew.isEmpty {
            EmptyState(systemName: "mug", title: "Reading what is installed", detail: "Homebrew installs the command line tools and the apps that macOS leaves out.")
        }
        ForEach(list) { p in brewRow(p) }
    }

    private func brewRow(_ p: BrewPackage) -> some View {
        HStack(spacing: 14) {
            Image(systemName: p.kind == .cask ? "app.dashed" : "terminal")
                .font(.system(size: 15)).frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(T.well))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(p.name).font(Fonts.bodyMedium)
                    Text(p.installed.joined(separator: ", ")).font(Fonts.small).foregroundStyle(T.inkFaint)
                    Tag(text: p.kind == .cask ? "CASK" : "FORMULA")
                    if p.outdated { Tag(text: trf("UPDATE TO %@", p.latest), tone: .good) }
                    if p.pinned { Tag(text: "PINNED", tone: .dark) }
                    if !p.onRequest { Tag(text: "DEPENDENCY") }
                    if p.installed.count > 1 { Tag(text: trf("%@ VERSIONS", p.installed.count), tone: .warn) }
                }
                Text(p.desc).font(Fonts.small).foregroundStyle(T.inkSoft).lineLimit(1)
            }
            Spacer()
            if let b = model.busy[p.id] {
                ProgressView().controlSize(.small)
                Text(b).font(Fonts.small).foregroundStyle(T.inkSoft)
            } else {
                if p.outdated {
                    PillButton(title: "Update", prominent: true) {
                        model.runBrew(["upgrade"] + (p.kind == .cask ? ["--cask"] : []) + [p.name], label: "Updating", key: p.id, done: trf("Updated %@ to %@", p.name, p.latest))
                    }
                }
                Menu {
                    if !p.homepage.isEmpty { Button("Open Homepage") { NSWorkspace.shared.open(URL(string: p.homepage)!) } }
                    Button("Copy Name") { copyToPasteboard(p.name) }
                    if p.installed.count > 1 {
                        Button("Remove Old Versions") {
                            model.runBrew(["cleanup", p.name], label: "Removing old versions", key: p.id, done: trf("Removed old versions of %@", p.name))
                        }
                    }
                    Divider()
                    Button("Uninstall…", role: .destructive) { confirmBrew = (p, trf("Uninstall %@?", p.name)) }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 30, height: 30).background(Circle().fill(T.well))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 34)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(T.panel))
    }

    @ViewBuilder
    private var miseList: some View {
        let grouped = Dictionary(grouping: model.mise.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }, by: \.name)
        Text("mise installs developer tools, as Node.js and Python, in the versions each project asks for.")
            .font(Fonts.small).foregroundStyle(T.inkFaint)
        ForEach(grouped.keys.sorted(), id: \.self) { name in
            let versions = grouped[name] ?? []
            Panel(name, subtitle: trf("%@ versions", versions.count), trailing: {
                PillButton(title: "Remove Unused Versions") { model.runMise(["prune", name, "--yes"], key: name, done: trf("Removed unused versions of %@", name)) }
            }) {
                ForEach(versions) { v in
                    HStack {
                        Text(v.version).font(Fonts.mono)
                        if v.active { Tag(text: "IN USE", tone: .good) }
                        if let s = v.source { Text(s.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(Fonts.code).foregroundStyle(T.inkFaint) }
                        Spacer()
                        Button("Remove") { model.runMise(["uninstall", "\(name)@\(v.version)"], key: name, done: trf("Removed %@ %@", name, v.version)) }
                            .buttonStyle(.plain).font(Fonts.small).foregroundStyle(T.danger)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var updatesList: some View {
        if model.updates.isEmpty {
            EmptyState(systemName: "checkmark.seal", title: model.loadingBrew ? "Checking for Updates" : "Everything Is Up to Date",
                       detail: model.brewCheckedAt.map { trf("Checked %@.", Fmt.ago($0).lowercased()) } ?? "")
        }
        ForEach(model.updates.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { p in brewRow(p) }
    }
}

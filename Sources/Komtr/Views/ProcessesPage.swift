import SwiftUI

enum ProcColumn: String, CaseIterable {
    case name = "Process", cpu = "% CPU", memory = "Memory", threads = "Threads", disk = "Disk", energy = "Power", pid = "PID", user = "User"
    var width: CGFloat? {
        switch self {
        case .name: nil
        case .cpu: 70
        case .memory: 86
        case .threads: 64
        case .disk: 96
        case .energy: 70
        case .pid: 64
        case .user: 96
        }
    }
}

enum ProcMode: String { case list, tree, apps }
enum ProcFilter: String { case all, mine, apps }

struct ProcRow: Identifiable {
    var id: String
    var proc: ProcInfo?
    var group: AppGroup?
    var depth: Int
    var hasChildren: Bool
}

struct ProcessesPage: View {
    @State private var m = Monitor.shared
    @State private var router = Router.shared
    @State private var mode: ProcMode = .list
    @State private var filter: ProcFilter = .all
    @State private var sort: ProcColumn = .cpu
    @State private var ascending = false
    @State private var selection: Set<Int32> = []
    @State private var collapsed: Set<String> = []
    @State private var expandedApps: Set<String> = []
    @State private var showInspector = true
    @State private var confirm: (pids: [Int32], force: Bool)?
    @Environment(\.colorful) private var colorful

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 10) {
                toolbar
                table
                footer
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 18)
            if showInspector, let pid = selection.first, selection.count == 1, let p = m.processes.first(where: { $0.pid == pid }) {
                ProcessInspector(proc: p, onQuit: { force in confirm = ([p.pid], force) }, select: { selection = [$0] })
                    .frame(width: 330)
                    .transition(.move(edge: .trailing))
            }
        }
        .onAppear {
            if let focus = router.processFocus {
                selection = [focus]
                router.processFocus = nil
            }
        }
        .alert(confirmTitle, isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
            Button(confirm?.force == true ? "Force Quit" : "Quit", role: .destructive) { performQuit() }
            Button("Cancel", role: .cancel) { confirm = nil }
        } message: {
            Text(confirm?.force == true ? "The process ends at once, without saving. This can't be undone."
                 : "The process quits as it would on its own. Unsaved changes may be lost.")
        }
    }

    private var confirmTitle: String {
        guard let c = confirm else { return "" }
        let names = c.pids.compactMap { pid in m.processes.first { $0.pid == pid }?.name }
        let label = names.count == 1 ? "\u{201C}\(names[0])\u{201D}" : trf("%@ processes", names.count)
        return (c.force ? "Force quit " : "Quit ") + label + "?"
    }

    private func performQuit() {
        guard let c = confirm else { return }
        var failed: [Int32] = []
        for pid in c.pids where !ProcessSampler.quit(pid, force: c.force) { failed.append(pid) }
        if !failed.isEmpty {
            let others = failed.filter { pid in m.processes.first { $0.pid == pid }?.isMine == false }
            if !others.isEmpty, ProcessSampler.quitAsAdmin(others, force: c.force) {
                ToastCenter.shared.show("Quit as administrator")
            } else {
                ToastCenter.shared.show(trf("Couldn't quit %@ of %@", failed.count, c.pids.count), error: true)
            }
        } else {
            ToastCenter.shared.show(c.force ? trf("Force quit %@ processes", c.pids.count) : tr("Quit sent"))
        }
        selection.subtract(c.pids)
        confirm = nil
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            PillPicker(selection: $mode, options: [(.list, "List"), (.tree, "Tree"), (.apps, "By App")])
            PillPicker(selection: $filter, options: [(.all, "All"), (.mine, "My Processes"), (.apps, "Apps")], compact: true)
            Spacer()
            SearchField(text: $router.processQuery, prompt: "Search by name, path, PID or user").frame(width: 280)
            SquareButton(systemName: "sidebar.right", help: "Inspector", active: showInspector) {
                withAnimation(.snappy) { showInspector.toggle() }
            }
        }
    }

    private var filtered: [ProcInfo] {
        let q = router.processQuery.trimmingCharacters(in: .whitespaces)
        return m.processes.filter { p in
            switch filter {
            case .mine: if !p.isMine { return false }
            case .apps: if p.appPath == nil { return false }
            case .all: break
            }
            guard !q.isEmpty else { return true }
            return p.name.localizedCaseInsensitiveContains(q) || p.path.localizedCaseInsensitiveContains(q)
                || "\(p.pid)" == q || p.user.localizedCaseInsensitiveContains(q)
        }
    }

    private func key(_ p: ProcInfo) -> Double {
        switch sort {
        case .cpu: p.cpu
        case .memory: p.memory
        case .threads: Double(p.threads)
        case .disk: p.readRate + p.writeRate
        case .energy: p.watts
        case .pid: Double(p.pid)
        case .name, .user: 0
        }
    }

    private func sorted(_ list: [ProcInfo]) -> [ProcInfo] {
        list.sorted { a, b in
            let r: Bool
            switch sort {
            case .name: r = a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            case .user: r = a.user < b.user
            default:
                let ka = key(a), kb = key(b)
                r = ka == kb ? a.pid < b.pid : ka < kb
            }
            return ascending ? r : !r
        }
    }

    private var rows: [ProcRow] {
        let list = filtered
        switch mode {
        case .list:
            return sorted(list).map { ProcRow(id: "p\($0.pid)", proc: $0, depth: 0, hasChildren: false) }
        case .tree:
            let pids = Set(list.map(\.pid))
            var children: [Int32: [ProcInfo]] = [:]
            var roots: [ProcInfo] = []
            for p in list {
                if pids.contains(p.ppid) && p.ppid != p.pid { children[p.ppid, default: []].append(p) } else { roots.append(p) }
            }
            var out: [ProcRow] = []
            func walk(_ p: ProcInfo, _ depth: Int) {
                let kids = children[p.pid] ?? []
                out.append(ProcRow(id: "p\(p.pid)", proc: p, depth: depth, hasChildren: !kids.isEmpty))
                if !collapsed.contains("p\(p.pid)") { for k in sorted(kids) { walk(k, depth + 1) } }
            }
            for r in sorted(roots) { walk(r, 0) }
            return out
        case .apps:
            let groups = ProcessSampler.groupByApp(list).sorted { a, b in
                let r: Bool
                switch sort {
                case .name: r = a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
                case .memory: r = a.memory < b.memory
                case .energy: r = a.watts < b.watts
                case .disk: r = a.diskRate < b.diskRate
                case .threads: r = a.threads < b.threads
                default: r = a.cpu < b.cpu
                }
                return ascending ? r : !r
            }
            var out: [ProcRow] = []
            for g in groups {
                out.append(ProcRow(id: "g" + g.id, group: g, depth: 0, hasChildren: g.processes.count > 1))
                if expandedApps.contains(g.id) {
                    for p in sorted(g.processes) { out.append(ProcRow(id: "p\(p.pid)", proc: p, depth: 1, hasChildren: false)) }
                }
            }
            return out
        }
    }

    private var table: some View {
        let data = rows
        let maxCPU = max(m.processes.map(\.cpu).max() ?? 1, 0.01)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(ProcColumn.allCases, id: \.self) { col in
                    Button {
                        if sort == col { ascending.toggle() } else { sort = col; ascending = col == .name || col == .user }
                    } label: {
                        HStack(spacing: 4) {
                            if col != .name { Spacer(minLength: 0) }
                            MonoLabel(col.rawValue, color: sort == col ? T.ink : T.inkFaint)
                            if sort == col {
                                Image(systemName: ascending ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .bold))
                            }
                            if col == .name { Spacer(minLength: 0) }
                        }
                        .frame(width: col.width)
                        .frame(maxWidth: col.width == nil ? .infinity : nil)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 6)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .overlay(alignment: .bottom) { Rectangle().fill(T.line).frame(height: 1) }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(data) { row in
                            rowView(row, maxCPU: maxCPU).id(row.id)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onAppear {
                    if let pid = selection.first { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { proxy.scrollTo("p\(pid)", anchor: .center) } }
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: T.radius, style: .continuous).fill(T.panel))
        .clipShape(RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }

    @ViewBuilder
    private func rowView(_ row: ProcRow, maxCPU: Double) -> some View {
        if let g = row.group {
            let expanded = expandedApps.contains(g.id)
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold)).foregroundStyle(T.inkFaint).frame(width: 12)
                        .opacity(row.hasChildren ? 1 : 0)
                    AppIcon(path: g.bundlePath ?? g.processes.first?.path, size: 18)
                    Text(g.name).font(Fonts.bodyMedium).lineLimit(1)
                    Text("\(g.processes.count)").font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity).padding(.horizontal, 6)
                num(String(format: "%.1f", g.cpu * 100), .cpu, bar: g.cpu / maxCPU)
                num(Fmt.mem(g.memory), .memory)
                num("\(g.threads)", .threads)
                num(g.diskRate > 0 ? Fmt.rate(g.diskRate) : "-", .disk)
                num(String(format: "%.2f", g.watts), .energy)
                num("", .pid)
                num("", .user)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .hoverRow()
            .contentShape(Rectangle())
            .onTapGesture {
                if expanded { expandedApps.remove(g.id) } else { expandedApps.insert(g.id) }
            }
            .contextMenu {
                let pids = g.processes.map(\.pid)
                Button(trf("Quit %@", g.name)) { confirm = (pids, false) }
                Button(trf("Force Quit %@", g.name)) { confirm = (pids, true) }
                if let b = g.bundlePath { Button("Show in Finder") { revealInFinder(b) } }
            }
        } else if let p = row.proc {
            let selected = selection.contains(p.pid)
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    Color.clear.frame(width: CGFloat(row.depth) * 16)
                    Image(systemName: collapsed.contains(row.id) ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9, weight: .bold)).foregroundStyle(T.inkFaint).frame(width: 12)
                        .opacity(row.hasChildren ? 1 : 0)
                        .onTapGesture {
                            if collapsed.contains(row.id) { collapsed.remove(row.id) } else { collapsed.insert(row.id) }
                        }
                    AppIcon(path: p.appPath ?? p.path, size: 18)
                    Text(p.name).font(Fonts.body).lineLimit(1).foregroundStyle(p.status == .zombie ? T.inkFaint : T.ink)
                    if p.restricted { Image(systemName: "lock.fill").font(.system(size: 8)).foregroundStyle(T.inkFaint).help("Belongs to another user") }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity).padding(.horizontal, 6)
                num(p.restricted ? "-" : String(format: "%.1f", p.cpu * 100), .cpu, bar: p.cpu / maxCPU)
                num(Fmt.mem(p.memory), .memory)
                num(p.threads > 0 ? "\(p.threads)" : "-", .threads)
                num(p.readRate + p.writeRate > 0 ? Fmt.rate(p.readRate + p.writeRate) : "-", .disk)
                num(p.restricted ? "-" : String(format: "%.2f", p.watts), .energy)
                num("\(p.pid)", .pid)
                num(p.user, .user)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .hoverRow(selected: selected)
            .overlay(alignment: .leading) {
                if selected { Capsule().fill(Measure.cpu.accentTint(colorful)).frame(width: 3, height: 16).padding(.leading, 2) }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if NSEvent.modifierFlags.contains(.command) {
                    if selected { selection.remove(p.pid) } else { selection.insert(p.pid) }
                } else {
                    selection = [p.pid]
                }
            }
            .contextMenu { processMenu(p) }
        }
    }

    @ViewBuilder
    private func processMenu(_ p: ProcInfo) -> some View {
        let targets = selection.contains(p.pid) && selection.count > 1 ? Array(selection) : [p.pid]
        Button(targets.count > 1 ? trf("Quit %@ Processes", targets.count) : "Quit") { confirm = (targets, false) }
        Button(targets.count > 1 ? trf("Force Quit %@ Processes", targets.count) : "Force Quit") { confirm = (targets, true) }
        Divider()
        if !p.path.isEmpty { Button("Show in Finder") { revealInFinder(p.appPath ?? p.path) } }
        Button("Copy PID") { copyToPasteboard("\(p.pid)") }
        if !p.path.isEmpty { Button("Copy Path") { copyToPasteboard(p.path) } }
        Button("Copy Command") { copyToPasteboard(ProcessSampler.arguments(p.pid).joined(separator: " ")) }
        Divider()
        Button(trf("Show Only \u{201C}%@\u{201D}", p.name)) { router.processQuery = p.name }
    }

    private func num(_ text: String, _ col: ProcColumn, bar: Double? = nil) -> some View {
        ZStack(alignment: .trailing) {
            if let bar, bar > 0.005 {
                Capsule().fill(Measure.cpu.accentTint(colorful).opacity(0.18))
                    .frame(width: max(4, (col.width ?? 60) * bar), height: 18)
            }
            Text(text).font(Fonts.mono).foregroundStyle(text == "-" ? T.inkFaint : T.ink).lineLimit(1).padding(.trailing, 2)
        }
        .frame(width: col.width, alignment: .trailing)
        .padding(.horizontal, 6)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(trf("%@ of %@ processes / %@ threads", filtered.count, m.processes.count, Fmt.number(m.threadCount)))
                .font(Fonts.mono).foregroundStyle(T.inkFaint)
            Spacer()
            if !selection.isEmpty {
                Text(trf("%@ selected", selection.count)).font(Fonts.small).foregroundStyle(T.inkSoft)
                PillButton(title: "Quit", systemName: "xmark") { confirm = (Array(selection), false) }
                PillButton(title: "Force Quit", systemName: "bolt.fill", prominent: true, destructive: true) { confirm = (Array(selection), true) }
            }
        }
    }
}

struct ProcessInspector: View {
    var proc: ProcInfo
    var onQuit: (Bool) -> Void
    var select: (Int32) -> Void
    @State private var m = Monitor.shared
    @State private var args: [String] = []
    @State private var ports: [Connection] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    AppIcon(path: proc.appPath ?? proc.path, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(proc.name).font(.system(size: 17, weight: .semibold)).lineLimit(2)
                        Text(trf("PID %@ / %@", proc.pid, proc.status.rawValue)).font(Fonts.mono).foregroundStyle(T.inkFaint)
                    }
                }
                HStack(spacing: 8) {
                    PillButton(title: "Quit", systemName: "xmark") { onQuit(false) }
                    PillButton(title: "Force Quit", prominent: true, destructive: true) { onQuit(true) }
                }
                if proc.restricted {
                    Text("This process belongs to another user. macOS lets the app estimate its CPU and memory only.")
                        .font(Fonts.small).foregroundStyle(T.inkSoft)
                        .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(T.well))
                }
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 14) {
                    GridRow {
                        StatCell(label: "CPU", value: String(format: "%.1f", proc.cpu * 100), unit: "%", size: 20)
                        StatCell(label: "Memory", value: Fmt.memParts(proc.memory).0, unit: Fmt.memParts(proc.memory).1, size: 20)
                    }
                    GridRow {
                        StatCell(label: "Threads", value: "\(proc.threads)", size: 20)
                        StatCell(label: "Power", value: String(format: "%.2f", proc.watts), unit: "W", size: 20)
                    }
                }
                section("Details") {
                    KeyValueRow(key: "User", value: proc.user)
                    if let parent = m.processes.first(where: { $0.pid == proc.ppid }) {
                        HStack {
                            Text("Parent").font(Fonts.small).foregroundStyle(T.inkSoft)
                            Spacer()
                            Button("\(parent.name) (\(parent.pid))") { select(parent.pid) }
                                .buttonStyle(.plain).font(Fonts.mono).underline()
                        }
                        .padding(.vertical, 7)
                    }
                    KeyValueRow(key: "Started", value: proc.started.formatted(date: .abbreviated, time: .shortened))
                    KeyValueRow(key: "Running for", value: Fmt.duration(Date().timeIntervalSince(proc.started)))
                    KeyValueRow(key: "CPU time", value: Fmt.cpuTime(proc.cpuTime))
                    KeyValueRow(key: "Resident memory", value: Fmt.mem(proc.resident))
                    KeyValueRow(key: "Virtual memory", value: Fmt.mem(proc.virtualSize))
                    KeyValueRow(key: "Disk read", value: Fmt.bytes(Double(proc.diskRead)))
                    KeyValueRow(key: "Disk written", value: Fmt.bytes(Double(proc.diskWritten)))
                    KeyValueRow(key: "Wakeups", value: String(format: "%.0f /s", proc.wakeups))
                }
                if !proc.path.isEmpty {
                    section("Run from") {
                        Text(proc.path).font(Fonts.monoSmall).foregroundStyle(T.inkSoft).textSelection(.enabled)
                        HStack {
                            PillButton(title: "Show in Finder", systemName: "folder") { revealInFinder(proc.appPath ?? proc.path) }
                            PillButton(title: "Copy", systemName: "doc.on.doc") { copyToPasteboard(proc.path) }
                        }
                    }
                }
                if args.count > 1 {
                    section("Command") {
                        Text(args.joined(separator: " ")).font(Fonts.monoSmall).foregroundStyle(T.inkSoft)
                            .lineLimit(8).textSelection(.enabled)
                    }
                }
                if !ports.isEmpty {
                    section("Ports and connections") {
                        ForEach(ports.prefix(12)) { c in
                            HStack {
                                Tag(text: c.proto)
                                Text(c.isListening ? c.local : c.remote).font(Fonts.monoSmall).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(c.state.isEmpty ? "-" : c.state).font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                            }
                        }
                    }
                }
                let kids = m.processes.filter { $0.ppid == proc.pid }
                if !kids.isEmpty {
                    section("Children") {
                        ForEach(kids.prefix(20)) { k in
                            Button { select(k.pid) } label: {
                                HStack {
                                    AppIcon(path: k.appPath ?? k.path, size: 14)
                                    Text(k.name).font(Fonts.small).lineLimit(1)
                                    Spacer()
                                    Text("\(k.pid)").font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(18)
        }
        .background(T.panel)
        .overlay(alignment: .leading) { Rectangle().fill(T.line).frame(width: 1) }
        .task(id: proc.pid) {
            let pid = proc.pid
            args = await Task.detached { ProcessSampler.arguments(pid) }.value
            ports = await Task.detached { ConnectionReader.read().filter { $0.pid == pid } }.value
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            MonoLabel(tr(title))
            content()
        }
    }
}

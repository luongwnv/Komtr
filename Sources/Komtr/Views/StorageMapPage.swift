import SwiftUI

struct MapCell: Identifiable {
    var id: String
    var node: StorageNode
    var poly: Polygon
    var shape: Polygon
    var level: Int
    var categoryName: String
}

enum MapLayout {
    static func display(_ children: [StorageNode], parent: StorageNode, maxCount: Int, minShare: Double) -> [StorageNode] {
        let total = max(Double(children.reduce(0) { $0 + $1.size }), 1)
        var shown: [StorageNode] = []
        var rest: Int64 = 0
        var restCount = 0
        for c in children.sorted(by: { $0.size > $1.size }) {
            if shown.count < maxCount && Double(c.size) / total >= minShare { shown.append(c) } else { rest += c.size; restCount += 1 }
        }
        if rest > 0 {
            if restCount == 1, let only = children.first(where: { c in !shown.contains { $0 === c } }) {
                shown.append(only)
            } else {
                shown.append(StorageNode(id: parent.id + ":rest", name: "\(restCount) more", path: nil, size: rest, kind: parent.kind,
                                         hint: parent.hint, category: parent.category, isDirectory: false))
            }
        }
        return shown
    }

    static func usable(_ shape: Polygon) -> Bool {
        let a = Geometry.area(shape)
        let b = Geometry.bounds(shape)
        let longest = max(b.width, b.height)
        return a > 260 && min(b.width, b.height) > 12 && a / max(1, longest * longest) > 0.12
    }

    static func compute(node: StorageNode, size: CGSize, nested: Bool) -> [MapCell] {
        guard size.width > 40, size.height > 40 else { return [] }
        let rect: Polygon = [CGPoint(x: 0, y: 0), CGPoint(x: size.width, y: 0), CGPoint(x: size.width, y: size.height), CGPoint(x: 0, y: size.height)]
        let top = display(node.children, parent: node, maxCount: nested ? 18 : 30, minShare: nested ? 0.003 : 0.006)
        let polys = VoronoiTreemap.layout(weights: top.map { Double(max($0.size, 1)) }, in: rect)
        var cells: [MapCell] = []
        for (i, child) in top.enumerated() where i < polys.count {
            let poly = polys[i]
            let canNest = nested && child.kind != .free && child.children.count > 1 && Geometry.area(poly) > 9000
            if canNest, let region = Geometry.inset(poly, by: 3) {
                let kids = display(child.children, parent: child, maxCount: 8, minShare: 0.06)
                let sub = VoronoiTreemap.layout(weights: kids.map { Double(max($0.size, 1)) }, in: region, iterations: 120, seed: i + 3)
                for (k, kid) in kids.enumerated() where k < sub.count {
                    if let shape = Geometry.inset(sub[k], by: 3), MapLayout.usable(shape) {
                        cells.append(MapCell(id: kid.id, node: kid, poly: sub[k], shape: shape, level: 1, categoryName: child.name))
                    }
                }
            } else if let shape = Geometry.inset(poly, by: 4), MapLayout.usable(shape) {
                cells.append(MapCell(id: child.id, node: child, poly: poly, shape: shape, level: 0, categoryName: child.category))
            }
        }
        return cells
    }
}

struct StorageMapPage: View {
    @State private var model = StorageModel.shared
    @State private var cleanup = CleanupModel.shared
    @State private var cells: [MapCell] = []
    @State private var hover: MapCell?
    @State private var mapSize: CGSize = .zero
    @State private var confirmClean = false
    @State private var trashTarget: StorageNode?
    @State private var router = Router.shared

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            summary
                .frame(width: 380)
            mapArea
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
        .onAppear {
            if model.root == nil && !model.scanning { model.scan() }
            if cleanup.lastScan == nil && !cleanup.isBusy { cleanup.scan() }
        }
        .alert(trf("Clean %@?", Fmt.bytes(Double(selectedSafe))), isPresented: $confirmClean) {
            Button("Clean", role: .destructive) { cleanup.clean(cleanup.selected.intersection(Set(safeItems.map(\.id)))) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The files are deleted, not moved to the Trash. Apps make their caches again as they need them.")
        }
        .alert(trf("Move \u{201C}%@\u{201D} to the Trash?", trashTarget?.name ?? ""), isPresented: Binding(get: { trashTarget != nil }, set: { if !$0 { trashTarget = nil } })) {
            Button("Move to Trash", role: .destructive) {
                if let p = trashTarget?.path {
                    NSWorkspace.shared.recycle([URL(fileURLWithPath: p)]) { _, error in
                        DispatchQueue.main.async {
                            ToastCenter.shared.show(error == nil ? "Moved to the Trash" : "Couldn't move it to the Trash", error: error != nil)
                            if error == nil { model.scan() }
                        }
                    }
                }
                trashTarget = nil
            }
            Button("Cancel", role: .cancel) { trashTarget = nil }
        } message: {
            Text("You can put it back from the Trash.")
        }
    }

    private var safeItems: [CleanItem] {
        cleanup.items.filter { $0.kind.safeByDefault && $0.blockedBy == nil && !$0.denied }.sorted { $0.size > $1.size }
    }

    private var selectedSafe: Int64 {
        safeItems.filter { cleanup.selected.contains($0.id) }.reduce(0) { $0 + $1.size }
    }

    private var summary: some View {
        let free = model.volumeFree > 0 ? model.volumeFree : Int64(Monitor.shared.disk.root?.available ?? 0)
        let after = free + selectedSafe
        let parts = Fmt.bytesParts(Double(after), decimals: 0)
        let safeTotal = safeItems.reduce(0) { $0 + $1.size }
        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(parts.0).font(.system(size: 64, weight: .light)).monospacedDigit()
                        Text(String(parts.1.prefix(1))).font(.system(size: 22, weight: .light)).foregroundStyle(T.inkSoft)
                    }
                    Text(trf("Free after cleaning the selection (now %@)", Fmt.compactSize(Double(free))))
                        .font(Fonts.body).foregroundStyle(T.inkSoft).padding(.top, 14)
                }
                if cleanup.lastScan != nil {
                    Text(trf("%@ can be cleaned, and %@ of it is safe to delete.", Fmt.compactSize(Double(cleanup.totalFound)), Fmt.compactSize(Double(safeTotal))))
                        .font(.system(size: 18, weight: .regular))
                }
                if let root = model.root {
                    Text(story(root)).font(Fonts.body).foregroundStyle(T.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 0) {
                    HStack {
                        Circle().fill(T.ink).frame(width: 9, height: 9)
                        Text("Safe to clean").font(Fonts.bodyMedium)
                        Spacer()
                        Text(trf("%@ selected / %@", Fmt.compactSize(Double(selectedSafe)), Fmt.compactSize(Double(safeTotal)))).font(Fonts.mono)
                        Button("Select all") { safeItems.forEach { cleanup.selected.insert($0.id) } }
                            .buttonStyle(.plain).font(Fonts.small).underline()
                    }
                    .padding(.vertical, 10)
                    .overlay(alignment: .bottom) { Rectangle().fill(T.line).frame(height: 1) }
                    if cleanup.isBusy && cleanup.items.isEmpty {
                        HStack { ProgressView().controlSize(.small); Text("Looking through caches and logs").font(Fonts.small).foregroundStyle(T.inkSoft); Spacer() }
                            .padding(.vertical, 12)
                    }
                    ForEach(safeItems.prefix(9)) { item in
                        let on = cleanup.selected.contains(item.id)
                        Button {
                            if on { cleanup.selected.remove(item.id) } else { cleanup.selected.insert(item.id) }
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 4).fill(on ? T.selected : T.raised)
                                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(on ? Color.clear : T.inkFaint, lineWidth: 1))
                                    if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(T.inverse) }
                                }
                                .frame(width: 16, height: 16).padding(.top, 1)
                                Text(item.name).font(Fonts.body).multilineTextAlignment(.leading)
                                Spacer()
                                Text(Fmt.compactSize(Double(item.size))).font(Fonts.mono)
                            }
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                            .overlay(alignment: .bottom) { Rectangle().fill(T.lineSoft).frame(height: 1) }
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: 10) {
                    PillButton(title: trf("Clean %@ items", safeItems.filter { cleanup.selected.contains($0.id) }.count), prominent: true,
                               disabled: selectedSafe == 0 || cleanup.isBusy) { confirmClean = true }
                    PillButton(title: "Review in Cleanup") { router.page = .cleanup }
                }
            }
            .padding(.trailing, 26)
            .padding(.top, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func story(_ root: StorageNode) -> String {
        let cats = root.children.filter { $0.kind != .free && $0.kind != .system }.sorted { $0.size > $1.size }.prefix(3)
        guard !cats.isEmpty else { return "" }
        let pieces = cats.enumerated().map { i, c -> String in
            let tops = c.children.prefix(2).map(\.name)
            let name = tr(c.name).lowercased()
            if i == 0 && !tops.isEmpty {
                return trf("%@ (%@, mainly %@)", name, Fmt.compactSize(Double(c.size)), tops.joined(separator: tr(" and ")))
            }
            return trf("%@ (%@)", name, Fmt.compactSize(Double(c.size)))
        }
        let list = pieces.count > 1 ? pieces.dropLast().joined(separator: tr(", ")) + tr(" and ") + pieces.last! : pieces[0]
        return trf("Most of the space went to %@.", list)
    }

    private var mapArea: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Button(model.root?.name ?? "Macintosh HD") { model.goUp(to: nil) }
                    .buttonStyle(.plain).font(Fonts.bodyMedium).foregroundStyle(model.trail.isEmpty ? T.ink : T.inkSoft)
                ForEach(Array(model.trail.enumerated()), id: \.offset) { i, n in
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(T.inkFaint)
                    Button(n.name) { model.goUp(to: i) }
                        .buttonStyle(.plain).font(Fonts.bodyMedium).foregroundStyle(i == model.trail.count - 1 ? T.ink : T.inkSoft)
                }
                Spacer()
                if model.scanning {
                    ProgressView(value: model.progress).frame(width: 90).controlSize(.small)
                    Text(model.progressText).font(Fonts.small).foregroundStyle(T.inkSoft).lineLimit(1)
                } else if let at = model.scannedAt {
                    Text(trf("Scanned %@", Fmt.ago(at).lowercased())).font(Fonts.small).foregroundStyle(T.inkFaint)
                }
                PillButton(title: "Rescan", systemName: "arrow.clockwise", disabled: model.scanning) { model.scan() }
            }
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 22, style: .continuous).fill(T.mapCanvas)
                    if model.root == nil {
                        VStack(spacing: 12) {
                            ProgressView(value: model.progress).frame(width: 220)
                            Text(model.progressText).font(Fonts.body).foregroundStyle(T.inkSoft)
                            Text("Measuring every folder can take a minute on a full disk.").font(Fonts.small).foregroundStyle(T.inkFaint)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    BlobCanvas(cells: cells, hover: hover)
                        .padding(14)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let p):
                                let local = CGPoint(x: p.x - 14, y: p.y - 14)
                                hover = cells.first { Geometry.contains($0.poly, local) }
                            case .ended: hover = nil
                            }
                        }
                        .onTapGesture { if let h = hover { open(h.node) } }
                        .contextMenu { if let h = hover { contextMenu(h.node) } }
                    if let h = hover { hoverCard(h).padding(16) }
                }
                .onAppear { mapSize = CGSize(width: geo.size.width - 28, height: geo.size.height - 28) }
                .onChange(of: geo.size) { _, s in mapSize = CGSize(width: s.width - 28, height: s.height - 28) }
            }
        }
        .task(id: "\(model.version)-\(Int(mapSize.width / 8))-\(Int(mapSize.height / 8))") {
            guard let node = model.current, mapSize.width > 50 else { return }
            let nested = model.trail.isEmpty
            let size = mapSize
            let result = await Task.detached(priority: .userInitiated) { MapLayout.compute(node: node, size: size, nested: nested) }.value
            withAnimation(.easeInOut(duration: 0.35)) { cells = result }
        }
    }

    private func open(_ node: StorageNode) {
        if node.kind == .free { return }
        if node.canDrill { model.drill(node) }
        else if let p = node.path { revealInFinder(p) }
    }

    @ViewBuilder
    private func contextMenu(_ node: StorageNode) -> some View {
        if node.canDrill { Button("Open") { model.drill(node) } }
        if let p = node.path {
            Button("Show in Finder") { revealInFinder(p) }
            Button("Copy Path") { copyToPasteboard(p) }
            if p.hasPrefix(NSHomeDirectory() + "/") && node.kind != .system {
                Divider()
                Button("Move to Trash…") { trashTarget = node }
            }
        }
        if node.hint == .safe || node.kind == .caches { Button("Review in Cleanup") { router.page = .cleanup } }
    }

    private func hoverCard(_ c: MapCell) -> some View {
        let total = Double(model.root?.size ?? 1)
        return VStack(alignment: .leading, spacing: 4) {
            Text(tr(c.categoryName.isEmpty ? c.node.category : c.categoryName)).font(Fonts.label).foregroundStyle(T.inkFaint).textCase(.uppercase)
            Text(tr(c.node.name)).font(Fonts.bodyMedium)
            Text(trf("%@ / %@ of the disk", Fmt.bytes(Double(c.node.size)), Fmt.percent(Double(c.node.size) / total, decimals: 1))).font(Fonts.mono)
            if let p = c.node.path { Text(p.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(Fonts.code).foregroundStyle(T.inkFaint).lineLimit(1).truncationMode(.middle) }
            if c.node.canDrill { Text("Click to look inside").font(Fonts.small).foregroundStyle(T.inkSoft) }
        }
        .padding(12)
        .frame(maxWidth: 300, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.raised).shadow(color: .black.opacity(0.12), radius: 10, y: 4))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .allowsHitTesting(false)
    }
}

struct BlobCanvas: View {
    var cells: [MapCell]
    var hover: MapCell?

    var body: some View {
        Canvas { ctx, _ in
            for cell in cells {
                let path = Geometry.roundedPath(cell.shape, radius: 22)
                let (fill, ink) = colors(cell.node)
                if cell.node.kind == .free {
                    var poly: Polygon? = cell.shape
                    var step = 0
                    while let p = poly, Geometry.area(p) > 300, step < 40 {
                        ctx.stroke(Geometry.roundedPath(p, radius: 22), with: .color(T.mapMid.opacity(0.55)), lineWidth: 0.8)
                        poly = Geometry.inset(p, by: 7)
                        step += 1
                    }
                } else {
                    ctx.fill(path, with: .color(fill))
                    if cell.node.kind == .trash {
                        ctx.stroke(path, with: .color(T.mapDark), lineWidth: 2.4)
                    }
                }
                if hover?.id == cell.id {
                    ctx.stroke(path, with: .color(T.accent), lineWidth: 3)
                }
                drawLabel(ctx: ctx, cell: cell, ink: ink)
            }
        }
    }

    private func colors(_ n: StorageNode) -> (Color, Color) {
        switch n.kind {
        case .user: (T.mapDark, T.mapInkOnDark)
        case .apps, .appData, .developer: (T.mapMid, T.mapInkOnDark)
        case .caches: (T.mapLight, T.mapInkOnLight)
        case .system: (T.mapPale, T.mapInkOnLight)
        case .trash: (T.mapPale, T.mapInkOnLight)
        case .free: (.clear, T.mapInkOnLight)
        }
    }

    private func drawLabel(ctx: GraphicsContext, cell: MapCell, ink: Color) {
        let area = Geometry.area(cell.shape)
        guard let c = Geometry.centroid(cell.shape) else { return }
        let b = Geometry.bounds(cell.shape)
        let width = min(b.width * 0.78, 180)
        let size = Fmt.compactSize(Double(cell.node.size))
        let icon: String? = {
            switch cell.node.hint {
            case .safe: "circle.fill"
            case .partial: "circle.lefthalf.filled"
            case .review: "circle"
            case .none: nil
            }
        }()
        if cell.node.kind == .free {
            ctx.draw(Text(tr("Free")).font(.system(size: 15)).foregroundColor(T.mapInkOnLight), at: CGPoint(x: c.x, y: c.y - 9))
            ctx.draw(Text(size).font(.system(size: 15)).foregroundColor(T.mapInkOnLight), at: CGPoint(x: c.x, y: c.y + 10))
            return
        }
        if area > 9000 && b.width > 70 && b.height > 50 {
            let big = area > 40000
            var name = Text(tr(cell.node.name)).font(.system(size: big ? 15 : 12.5, weight: .regular))
            if let icon { name = Text(Image(systemName: icon)).font(.system(size: 9)) + Text("  ") + name }
            let resolvedName = ctx.resolve(name.foregroundColor(ink))
            let sz = resolvedName.measure(in: CGSize(width: width, height: 60))
            let sizeText = ctx.resolve(Text(size).font(.system(size: big ? 15 : 12)).foregroundColor(ink.opacity(0.85)))
            let total = sz.height + 16
            ctx.draw(resolvedName, in: CGRect(x: c.x - sz.width / 2, y: c.y - total / 2, width: sz.width, height: sz.height))
            ctx.draw(sizeText, at: CGPoint(x: c.x, y: c.y - total / 2 + sz.height + 9))
        } else if area > 2600 && b.width > 46 {
            var t = Text(size).font(.system(size: 11))
            if let icon { t = Text(Image(systemName: icon)).font(.system(size: 8)) + Text(" ") + t }
            ctx.draw(t.foregroundColor(ink), at: c)
        } else if area > 500, let icon {
            ctx.draw(Text(Image(systemName: icon)).font(.system(size: 8)).foregroundColor(ink), at: c)
        }
    }
}

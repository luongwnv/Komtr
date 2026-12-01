import SwiftUI

struct CleanupPage: View {
    @State private var model = CleanupModel.shared
    @State private var expanded: Set<CleanKind> = []
    @State private var confirm = false
    @Environment(\.colorful) private var colorful

    private let shades: [Color] = [T.primary, Color(hex: 0x4CCB6E), Color(hex: 0x3E8BF0), Color(hex: 0xF0873E),
                                   Color(hex: 0x8E6CF2), Color(hex: 0xE66AA6), Color(hex: 0xC9A227), Color(hex: 0x7A7A82)]

    var body: some View {
        PageScroll {
            hero
            if model.needsFullDiskAccess { fdaBanner }
            if model.items.isEmpty && !model.isBusy {
                Panel {
                    EmptyState(systemName: "sparkles", title: model.lastScan == nil ? "Scan to see what can be cleaned." : "Nothing to clean",
                               detail: model.lastScan == nil ? "Komtr looks through caches, logs, temporary files, developer builds and old installers." : "Caches, logs and temporary files take no room worth freeing.")
                }
            }
            ForEach(Array(CleanKind.allCases.enumerated()), id: \.element) { idx, kind in
                let list = model.items(of: kind)
                if !list.isEmpty { categoryPanel(kind, list, color: colorful ? shades[idx % shades.count] : T.primary) }
            }
        }
        .onAppear { if model.lastScan == nil && !model.isBusy { model.scan() } }
        .alert(trf("Clean %@?", Fmt.bytes(model.totalSelected)), isPresented: $confirm) {
            Button("Clean", role: .destructive) { model.clean(model.selected) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }

    private var confirmMessage: String {
        var lines = ["The files are deleted, not moved to the Trash. Apps make their caches again as they need them."]
        let kinds = Set(model.items.filter { model.selected.contains($0.id) }.map(\.kind))
        for k in CleanKind.allCases where kinds.contains(k) { if let n = k.note { lines.append(n) } }
        return lines.joined(separator: "\n\n")
    }

    private var hero: some View {
        let found = Fmt.bytesParts(Double(model.totalFound))
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel("Found to clean", color: T.inkSoft)
                    BigValue(main: found.0, tail: " " + found.1, size: 72)
                    Text(trf("%@ chosen of %@", Fmt.bytes(Double(model.totalSelected)), Fmt.bytes(Double(model.totalFound)))
                         + (model.lastScan.map { " / scanned " + Fmt.ago($0).lowercased() } ?? ""))
                        .font(Fonts.mono).foregroundStyle(T.inkFaint)
                }
                Spacer()
                HStack(spacing: 8) {
                    switch model.state {
                    case .scanning(let s), .cleaning(let s):
                        ProgressView().controlSize(.small)
                        Text(tr(s)).font(Fonts.small).foregroundStyle(T.inkSoft).lineLimit(1).frame(maxWidth: 280, alignment: .trailing)
                        PillButton(title: "Cancel") { model.cancel() }
                    default:
                        PillButton(title: "Scan Again", systemName: "arrow.clockwise") { model.scan() }
                        PillButton(title: "Clean \(Fmt.bytes(Double(model.totalSelected)))", systemName: "sparkles", prominent: true,
                                   disabled: model.totalSelected == 0) { confirm = true }
                    }
                }
            }
            if model.totalFound > 0 {
                StackBar(segments: CleanKind.allCases.enumerated().map { i, k in
                    StackSegment(label: k.title, value: Double(model.size(of: k)), color: colorful ? shades[i % shades.count] : T.primary.opacity(1 - Double(i) * 0.1),
                                 hatched: !k.safeByDefault)
                }, total: Double(model.totalFound), height: 30)
                HStack(spacing: 16) {
                    ForEach(Array(CleanKind.allCases.enumerated()), id: \.element) { i, k in
                        let s = model.size(of: k)
                        if s > 0 { LegendDot(color: colorful ? shades[i % shades.count] : T.primary.opacity(1 - Double(i) * 0.1), text: k.title, value: Fmt.bytes(Double(s))) }
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private var fdaBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield").font(.system(size: 20, weight: .light))
            VStack(alignment: .leading, spacing: 2) {
                Text("Needs Full Disk Access").font(Fonts.bodyMedium)
                Text("macOS keeps the Trash from apps until you allow them Full Disk Access. In System Settings, turn on Komtr under Full Disk Access.")
                    .font(Fonts.small).foregroundStyle(T.inkSoft)
            }
            Spacer()
            PillButton(title: "Open System Settings", prominent: true) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: T.radius, style: .continuous).fill(T.warn.opacity(0.14)))
    }

    private func categoryPanel(_ kind: CleanKind, _ list: [CleanItem], color: Color) -> some View {
        let total = list.reduce(0) { $0 + $1.size }
        let selectable = list.filter { $0.blockedBy == nil && !$0.denied }
        let selCount = selectable.filter { model.selected.contains($0.id) }.count
        let isOpen = expanded.contains(kind)
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                checkbox(state: selCount == 0 ? 0 : (selCount == selectable.count ? 2 : 1)) {
                    if selCount == selectable.count { selectable.forEach { model.selected.remove($0.id) } }
                    else { selectable.forEach { model.selected.insert($0.id) } }
                }
                Image(systemName: kind.icon).font(.system(size: 15)).frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.opacity(0.12)))
                    .foregroundStyle(color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title).font(Fonts.bodyMedium)
                    Text(kind.detail).font(Fonts.small).foregroundStyle(T.inkFaint)
                }
                Spacer()
                Tag(text: trf("%@ ITEMS", list.count))
                Text(Fmt.bytes(Double(total))).font(Fonts.number(17)).frame(minWidth: 80, alignment: .trailing)
                Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(T.inkFaint)
            }
            .padding(16)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.snappy(duration: 0.2)) { if isOpen { expanded.remove(kind) } else { expanded.insert(kind) } } }
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(list) { item in itemRow(item, total: total, color: color) }
                }
                .padding(.horizontal, 12).padding(.bottom, 12)
            }
        }
        .background(RoundedRectangle(cornerRadius: T.radius, style: .continuous).fill(T.panel))
    }

    private func itemRow(_ item: CleanItem, total: Int64, color: Color) -> some View {
        let disabled = item.blockedBy != nil || item.denied
        return HStack(spacing: 12) {
            checkbox(state: model.selected.contains(item.id) ? 2 : 0) {
                if model.selected.contains(item.id) { model.selected.remove(item.id) } else { model.selected.insert(item.id) }
            }
            .disabled(disabled)
            .opacity(disabled ? 0.4 : 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(Fonts.body).lineLimit(1)
                Text(item.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(Fonts.monoSmall).foregroundStyle(T.inkFaint).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let b = item.blockedBy { Tag(text: trf("QUIT %@ TO CLEAN", b.uppercased()), tone: .warn) }
            if item.denied { Tag(text: "NEEDS FULL DISK ACCESS", tone: .warn) }
            if let m = item.modified { Text(Fmt.ago(m)).font(Fonts.monoSmall).foregroundStyle(T.inkFaint).frame(width: 90, alignment: .trailing) }
            GeometryReader { geo in
                Capsule().fill(T.inkGhost.opacity(0.5)).overlay(alignment: .leading) {
                    Capsule().fill(color).frame(width: max(2, geo.size.width * CGFloat(item.size) / CGFloat(max(total, 1))))
                }
            }
            .frame(width: 80, height: 4)
            Text(Fmt.bytes(Double(item.size))).font(Fonts.mono).frame(width: 76, alignment: .trailing)
        }
        .padding(.horizontal, 10).frame(height: 44).hoverRow()
        .contextMenu {
            Button("Show in Finder") { revealInFinder(item.path) }
            Button("Copy Path") { copyToPasteboard(item.path) }
        }
    }

    private func checkbox(state: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(state > 0 ? T.selected : T.raised)
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(state > 0 ? Color.clear : T.inkGhost, lineWidth: 1.2))
                if state == 2 { Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(T.inverse) }
                if state == 1 { Capsule().fill(T.inverse).frame(width: 8, height: 2) }
            }
            .frame(width: 18, height: 18)
        }
        .buttonStyle(.plain)
    }
}

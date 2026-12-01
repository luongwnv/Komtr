import SwiftUI

struct MemoryPage: View {
    @State private var m = Monitor.shared
    @Environment(\.colorful) private var colorful

    private let palette: [Color] = [Color(hex: 0x2F6FD6), Color(hex: 0xEFA15A), Color(hex: 0x2FA58C), Color(hex: 0x8B6CF2),
                                    Color(hex: 0xE66AA6), Color(hex: 0x4CCB6E), Color(hex: 0xC9A227), Color(hex: 0x7A7A82)]

    var body: some View {
        let mem = m.memory
        let tint = Measure.memory.tint(colorful)
        let usedParts = Fmt.bytesParts(mem.used, decimals: 1)
        PageScroll {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel("Memory in use", color: T.inkSoft)
                    BigValue(main: usedParts.0, tail: " / \(Fmt.bytes(mem.total, decimals: 0))", size: 72)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Tag(text: mem.pressure.title.uppercased() + " PRESSURE", tone: mem.pressure == .normal ? .good : (mem.pressure == .warning ? .warn : .bad))
                    Text("\(Fmt.percent(mem.usedFraction)) of unified memory").font(Fonts.mono).foregroundStyle(T.inkFaint)
                }
            }
            .padding(.vertical, 6)

            Panel("Memory by type") {
                StackBar(segments: [
                    StackSegment(label: "App", value: mem.app, color: tint),
                    StackSegment(label: "Wired", value: mem.wired, color: T.ink.opacity(0.7)),
                    StackSegment(label: "Compressed", value: mem.compressed, color: T.inkFaint),
                    StackSegment(label: "Cached files", value: mem.cached, color: tint, hatched: true),
                    StackSegment(label: "Free", value: mem.free, color: T.inkGhost, hatched: true),
                ], total: mem.total, height: 34)
                HStack(spacing: 0) {
                    cell("App", mem.app, tint)
                    cell("Wired", mem.wired, T.ink.opacity(0.7))
                    cell("Compressed", mem.compressed, T.inkFaint)
                    cell("Cached files", mem.cached, tint.opacity(0.4))
                    cell("Free", mem.free, T.inkGhost)
                }
            }

            HStack(alignment: .top, spacing: 14) {
                byApp
                VStack(spacing: 14) {
                    Panel("Pressure over time") {
                        DotColumns(values: m.memHistory.values, maxValue: 1, color: tint, dot: 5)
                            .frame(height: 120)
                    }
                    Panel("Virtual memory") {
                        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 14) {
                            GridRow {
                                StatCell(label: "Swap used", value: Fmt.bytesParts(mem.swapUsed).0, unit: Fmt.bytesParts(mem.swapUsed).1, size: 18)
                                StatCell(label: "Swap size", value: Fmt.bytesParts(mem.swapTotal).0, unit: Fmt.bytesParts(mem.swapTotal).1, size: 18)
                            }
                            GridRow {
                                StatCell(label: "Page-ins", value: Fmt.number(Int(mem.pageIns)), size: 18)
                                StatCell(label: "Swap-outs", value: Fmt.number(Int(mem.swapOuts)), size: 18)
                            }
                            GridRow {
                                StatCell(label: "Compressions", value: Fmt.number(Int(mem.compressions)), size: 18)
                                StatCell(label: "Page-outs", value: Fmt.number(Int(mem.pageOuts)), size: 18)
                            }
                        }
                    }
                }
                .frame(width: 360)
            }
        }
    }

    private func cell(_ label: String, _ value: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
                Text(label).font(Fonts.small).foregroundStyle(T.inkSoft)
            }
            ValueUnit(value: Fmt.bytesParts(value).0, unit: Fmt.bytesParts(value).1, size: 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var byApp: some View {
        let groups = m.appGroups.sorted { $0.memory > $1.memory }
        let top = Array(groups.prefix(7))
        let rest = groups.dropFirst(7).reduce(0) { $0 + $1.memory }
        let total = m.memory.total
        var items = top.enumerated().map { i, g in HexCloud.Item(id: g.id, value: g.memory, color: palette[i % palette.count]) }
        items.append(HexCloud.Item(id: "rest", value: rest, color: T.inkFaint.opacity(0.6)))
        return Panel("Memory by app", subtitle: "Each cell is about \(Fmt.bytes(total / 260))") {
            HexCloud(items: items, total: total, cellSize: 14)
                .frame(height: 230)
            VStack(spacing: 0) {
                ForEach(Array(top.enumerated()), id: \.offset) { i, g in
                    HStack(spacing: 10) {
                        Circle().fill(palette[i % palette.count]).frame(width: 8, height: 8)
                        AppIcon(path: g.bundlePath ?? g.processes.first?.path, size: 18)
                        Text(g.name).font(Fonts.body).lineLimit(1)
                        Tag(text: Fmt.percent(g.memory / total))
                        Spacer()
                        Text(Fmt.bytes(g.memory)).font(Fonts.mono)
                    }
                    .padding(.vertical, 7)
                    .padding(.horizontal, 10)
                    .background(i % 2 == 0 ? T.well.opacity(0.6) : Color.clear)
                }
                HStack(spacing: 10) {
                    Circle().fill(T.inkFaint.opacity(0.6)).frame(width: 8, height: 8)
                    Text("\(max(0, groups.count - 7)) other apps and services").font(Fonts.body).foregroundStyle(T.inkSoft)
                    Spacer()
                    Text(Fmt.bytes(rest)).font(Fonts.mono)
                }
                .padding(.vertical, 7)
                .padding(.horizontal, 10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}

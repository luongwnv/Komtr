import SwiftUI

struct ChartTooltip: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .foregroundStyle(T.inverse)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(T.selected))
            .fixedSize()
    }
}

struct BarHistory: View {
    var values: [Double]
    var maxValue: Double? = nil
    var color: Color = T.primary
    var dimColor: Color? = nil
    var barWidth: CGFloat = 2
    var minBar: CGFloat = 2
    var format: (Double) -> String = { Fmt.percent($0) }
    var colorFor: ((Int, Double) -> Color)? = nil
    @State private var hoverIndex: Int?

    var body: some View {
        GeometryReader { geo in
            let n = max(values.count, 1)
            let step = geo.size.width / CGFloat(n)
            let top = max(maxValue ?? (values.max() ?? 1), 0.0001)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    for (i, v) in values.enumerated() {
                        let h = max(minBar, CGFloat(v / top).clamped(0, 1) * (size.height - 26))
                        let x = CGFloat(i) * step + (step - barWidth) / 2
                        let rect = CGRect(x: x, y: size.height - h, width: barWidth, height: h)
                        var c = colorFor?(i, v) ?? color
                        if let hoverIndex, hoverIndex != i { c = dimColor ?? c.opacity(0.55) }
                        if hoverIndex == i {
                            let halo = CGRect(x: x - 3, y: size.height - h - 3, width: barWidth + 6, height: h + 3)
                            ctx.fill(Path(roundedRect: halo, cornerRadius: (barWidth + 6) / 2), with: .color(T.inkGhost))
                        }
                        ctx.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(c))
                    }
                }
                if let hoverIndex, hoverIndex < values.count {
                    let v = values[hoverIndex]
                    let h = max(minBar, CGFloat(v / top).clamped(0, 1) * (geo.size.height - 26))
                    ChartTooltip(text: format(v))
                        .position(x: (CGFloat(hoverIndex) + 0.5) * step, y: geo.size.height - h - 16)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hoverIndex = Int(p.x / step).clamped(0, n - 1)
                case .ended: hoverIndex = nil
                }
            }
        }
    }
}

struct MirrorBars: View {
    var up: [Double]
    var down: [Double]
    var upColor: Color = T.primary
    var downColor: Color = T.inkFaint
    var barWidth: CGFloat = 2
    var format: (Double) -> String = { Fmt.rate($0) }
    @State private var hoverIndex: Int?

    var body: some View {
        GeometryReader { geo in
            let n = max(up.count, 1)
            let step = geo.size.width / CGFloat(n)
            let top = max(up.max() ?? 0, down.max() ?? 0, 1)
            let mid = geo.size.height / 2
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    ctx.fill(Path(CGRect(x: 0, y: mid - 0.5, width: size.width, height: 1)), with: .color(T.line))
                    for i in 0..<n {
                        let x = CGFloat(i) * step + (step - barWidth) / 2
                        let dim = hoverIndex != nil && hoverIndex != i
                        if i < up.count {
                            let h = max(1, CGFloat((up[i] / top).squareRoot()) * (mid - 4))
                            ctx.fill(Path(roundedRect: CGRect(x: x, y: mid - 2 - h, width: barWidth, height: h), cornerRadius: barWidth / 2),
                                     with: .color(upColor.opacity(dim ? 0.45 : 1)))
                        }
                        if i < down.count {
                            let h = max(1, CGFloat((down[i] / top).squareRoot()) * (mid - 4))
                            ctx.fill(Path(roundedRect: CGRect(x: x, y: mid + 2, width: barWidth, height: h), cornerRadius: barWidth / 2),
                                     with: .color(downColor.opacity(dim ? 0.45 : 1)))
                        }
                    }
                }
                if let i = hoverIndex, i < up.count, i < down.count {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("↓ " + format(up[i]))
                        Text("↑ " + format(down[i]))
                    }
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(T.inverse)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(T.selected))
                    .fixedSize()
                    .position(x: ((CGFloat(i) + 0.5) * step).clamped(60, geo.size.width - 60), y: 22)
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hoverIndex = Int(p.x / step).clamped(0, n - 1)
                case .ended: hoverIndex = nil
                }
            }
        }
    }
}

struct AreaChart: View {
    var values: [Double]
    var maxValue: Double? = nil
    var color: Color = T.primary
    var fillOpacity: Double = 0.14
    var showGrid = true
    var format: (Double) -> String = { Fmt.percent($0) }
    @State private var hoverIndex: Int?

    private func points(_ size: CGSize) -> [CGPoint] {
        let top = max(maxValue ?? (values.max() ?? 1), 0.0001)
        let n = max(values.count - 1, 1)
        return values.enumerated().map { i, v in
            CGPoint(x: size.width * CGFloat(i) / CGFloat(n), y: size.height - 4 - CGFloat(v / top).clamped(0, 1) * (size.height - 8))
        }
    }

    var body: some View {
        GeometryReader { geo in
            let pts = points(geo.size)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    if showGrid {
                        for f in [0.25, 0.5, 0.75] {
                            var p = Path()
                            p.move(to: CGPoint(x: 0, y: size.height * f))
                            p.addLine(to: CGPoint(x: size.width, y: size.height * f))
                            ctx.stroke(p, with: .color(T.lineSoft), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                        }
                    }
                    guard pts.count > 1 else { return }
                    let line = smoothPath(pts)
                    var area = line
                    area.addLine(to: CGPoint(x: pts.last!.x, y: size.height))
                    area.addLine(to: CGPoint(x: pts.first!.x, y: size.height))
                    area.closeSubpath()
                    ctx.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(fillOpacity * 1.6), color.opacity(0.0)]),
                                                         startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                    ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                }
                if let i = hoverIndex, i < pts.count {
                    Path { p in
                        p.move(to: CGPoint(x: pts[i].x, y: 0)); p.addLine(to: CGPoint(x: pts[i].x, y: geo.size.height))
                    }
                    .stroke(T.inkFaint, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    Circle().fill(T.raised).overlay(Circle().stroke(color, lineWidth: 2)).frame(width: 9, height: 9).position(pts[i])
                    ChartTooltip(text: format(values[i]))
                        .position(x: pts[i].x.clamped(40, geo.size.width - 40), y: max(12, pts[i].y - 18))
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    let n = max(values.count - 1, 1)
                    hoverIndex = Int((p.x / geo.size.width * CGFloat(n)).rounded()).clamped(0, values.count - 1)
                case .ended: hoverIndex = nil
                }
            }
        }
    }
}

func smoothPath(_ pts: [CGPoint]) -> Path {
    var path = Path()
    guard let first = pts.first else { return path }
    path.move(to: first)
    for i in 1..<pts.count {
        let p0 = pts[max(i - 2, 0)], p1 = pts[i - 1], p2 = pts[i], p3 = pts[min(i + 1, pts.count - 1)]
        let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
        let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
        path.addCurve(to: p2, control1: c1, control2: c2)
    }
    return path
}

struct Sparkline: View {
    var values: [Double]
    var maxValue: Double? = nil
    var color: Color = T.primary
    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1 else { return }
            let top = max(maxValue ?? (values.max() ?? 1), 0.0001)
            let pts = values.enumerated().map { i, v in
                CGPoint(x: size.width * CGFloat(i) / CGFloat(values.count - 1), y: size.height - 1 - CGFloat(v / top).clamped(0, 1) * (size.height - 2))
            }
            ctx.stroke(smoothPath(pts), with: .color(color), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
        }
    }
}

struct DotMatrix: View {
    var rows: [[Double]]
    var color: Color = T.primary
    var cell: CGFloat? = nil
    var gap: CGFloat = 3

    var body: some View {
        Canvas { ctx, size in
            guard let cols = rows.map(\.count).max(), cols > 0, !rows.isEmpty else { return }
            let w = cell ?? min((size.width - gap * CGFloat(cols - 1)) / CGFloat(cols), (size.height - gap * CGFloat(rows.count - 1)) / CGFloat(rows.count))
            for (r, row) in rows.enumerated() {
                for (c, v) in row.enumerated() {
                    let rect = CGRect(x: CGFloat(c) * (w + gap), y: CGFloat(r) * (w + gap), width: w, height: w)
                    let level = v.clamped(0, 1)
                    let fill: Color = level < 0.04 ? T.inkGhost.opacity(0.55) : color.opacity(0.18 + 0.82 * level)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: w * 0.22), with: .color(fill))
                }
            }
        }
    }
}

struct GaugeSegment {
    var fraction: Double
    var color: Color
}

struct SemiGauge: View {
    var segments: [GaugeSegment]
    var lineWidth: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width / 2, geo.size.height) - lineWidth / 2
            let center = CGPoint(x: geo.size.width / 2, y: r + lineWidth / 2)
            Canvas { ctx, _ in
                let track = arc(center: center, r: r, from: 0, to: 1)
                ctx.stroke(track, with: .color(T.inkGhost.opacity(0.6)), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                var start = 0.0
                let gap = 0.012
                for s in segments where s.fraction > 0.002 {
                    let end = min(1, start + s.fraction)
                    let path = arc(center: center, r: r, from: start + (start > 0 ? gap : 0), to: max(start + gap, end - gap * 0.5))
                    ctx.stroke(path, with: .color(s.color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    start = end
                }
            }
        }
    }

    private func arc(center: CGPoint, r: CGFloat, from: Double, to: Double) -> Path {
        var p = Path()
        p.addArc(center: center, radius: r, startAngle: .degrees(180 + 180 * from), endAngle: .degrees(180 + 180 * to), clockwise: false)
        return p
    }
}

struct TickRing: View {
    var fraction: Double
    var color: Color = T.primary
    var ticks: Int = 72
    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let rOuter = min(size.width, size.height) / 2
            let rInner = rOuter - 10
            let on = Int(Double(ticks) * fraction.clamped(0, 1))
            for i in 0..<ticks {
                let a: CGFloat = CGFloat(i) / CGFloat(ticks) * 2 * .pi - .pi / 2
                let ca: CGFloat = cos(a), sa: CGFloat = sin(a)
                var p = Path()
                p.move(to: CGPoint(x: c.x + ca * rInner, y: c.y + sa * rInner))
                p.addLine(to: CGPoint(x: c.x + ca * rOuter, y: c.y + sa * rOuter))
                ctx.stroke(p, with: .color(i < on ? color : T.inkGhost), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            let ring = Path(ellipseIn: CGRect(x: c.x - rInner + 8, y: c.y - rInner + 8, width: (rInner - 8) * 2, height: (rInner - 8) * 2))
            ctx.stroke(ring, with: .color(T.lineSoft), lineWidth: 1)
        }
    }
}

struct HexCloud: View {
    struct Item: Identifiable { var id: String; var value: Double; var color: Color }
    var items: [Item]
    var total: Double
    var cellSize: CGFloat = 13

    var body: some View {
        Canvas { ctx, size in
            let r = cellSize / 2
            let w = sqrt(3) * r
            let h = 1.5 * r
            let cols = Int(size.width / w)
            let rowsN = Int((size.height - r) / h)
            var cells: [CGPoint] = []
            for row in 0..<rowsN {
                for col in 0..<cols {
                    let x = CGFloat(col) * w + (row % 2 == 1 ? w / 2 : 0) + w / 2
                    if x + w / 2 > size.width { continue }
                    cells.append(CGPoint(x: x, y: CGFloat(row) * h + r))
                }
            }
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let byDistance = cells.sorted { hypot($0.x - center.x, ($0.y - center.y) * 1.25) < hypot($1.x - center.x, ($1.y - center.y) * 1.25) }
            let budget = Int(Double(cells.count) * 0.82)
            var assigned: [CGPoint: Color] = [:]
            let used = Array(byDistance.prefix(budget))
            let ordered = used.sorted { atan2($0.y - center.y, $0.x - center.x) < atan2($1.y - center.y, $1.x - center.x) }
            var idx = 0
            for item in items {
                let count = Int((item.value / max(total, 1) * Double(budget)).rounded())
                for _ in 0..<count where idx < ordered.count {
                    assigned[ordered[idx]] = item.color
                    idx += 1
                }
            }
            for p in cells {
                let hex = hexPath(center: p, r: r - 1.2)
                ctx.fill(hex, with: .color(assigned[p] ?? T.inkGhost.opacity(0.35)))
            }
        }
    }

    private func hexPath(center: CGPoint, r: CGFloat) -> Path {
        var p = Path()
        for i in 0..<6 {
            let a = CGFloat(i) * .pi / 3 + .pi / 6
            let pt = CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

extension CGPoint: @retroactive Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(x); hasher.combine(y) }
}

struct DotColumns: View {
    var values: [Double]
    var maxValue: Double? = nil
    var color: Color = T.primary
    var dot: CGFloat = 5
    var body: some View {
        Canvas { ctx, size in
            let gap: CGFloat = 2
            let cols = Int(size.width / (dot + gap))
            let rows = Int(size.height / (dot + gap))
            let data = Array(values.suffix(cols))
            let top = max(maxValue ?? (data.max() ?? 1), 0.0001)
            let offset = cols - data.count
            for c in 0..<cols {
                let v = c >= offset ? data[c - offset] : 0
                let filled = Int((v / top).clamped(0, 1) * Double(rows))
                for r in 0..<rows {
                    let rect = CGRect(x: CGFloat(c) * (dot + gap), y: size.height - CGFloat(r + 1) * (dot + gap), width: dot, height: dot)
                    let on = r < filled
                    ctx.fill(Path(ellipseIn: rect), with: .color(on ? color : T.inkGhost.opacity(0.35)))
                }
            }
        }
    }
}

struct CoreBars: View {
    var values: [Double]
    var kinds: [CoreKind]
    var color: Color = T.primary

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                VStack(spacing: 6) {
                    GeometryReader { geo in
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(T.inkGhost.opacity(0.45))
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(color.opacity(i < kinds.count && kinds[i] == .efficiency ? 0.6 : 1))
                                .frame(height: max(3, geo.size.height * v))
                        }
                    }
                    Text(i < kinds.count ? kinds[i].rawValue : "\(i)")
                        .font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                }
                .help(trf("Core %@: %@", i + 1, Fmt.percent(v)))
            }
        }
    }
}

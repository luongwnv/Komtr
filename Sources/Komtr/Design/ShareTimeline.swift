import SwiftUI

struct TimelineZone: Identifiable {
    var id: String { label }
    var label: String
    var share: Double
    var values: [Double]
    var color: Color
    var labelColor: Color
    var emphasized = false
}

struct ShareTimeline: View {
    var zones: [TimelineZone]
    var axis: [String]
    var barSpacing: CGFloat = 13
    var format: (Double) -> String = { Fmt.percent($0) }
    @State private var hover: (zone: Int, bar: Int)?

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geo in
                let widths = zoneWidths(geo.size.width)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(Array(zones.enumerated()), id: \.offset) { zi, zone in
                        zoneView(zone, index: zi, width: widths[zi], height: geo.size.height)
                    }
                }
            }
            band.frame(height: 30)
            HStack {
                ForEach(Array(axis.enumerated()), id: \.offset) { i, a in
                    Text(a).font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                    if i < axis.count - 1 { Spacer() }
                }
            }
        }
    }

    private func zoneWidths(_ total: CGFloat) -> [CGFloat] {
        let minW: CGFloat = 70
        let sum = max(zones.reduce(0) { $0 + $1.share }, 0.0001)
        var w = zones.map { max(minW, total * CGFloat($0.share / sum)) }
        let over = w.reduce(0, +) - total
        if over > 0, let maxIdx = w.indices.max(by: { w[$0] < w[$1] }) { w[maxIdx] -= over }
        return w
    }

    @ViewBuilder
    private func zoneView(_ zone: TimelineZone, index zi: Int, width: CGFloat, height: CGFloat) -> some View {
        let count = max(3, Int(width / barSpacing))
        let bars = resample(zone.values, to: count)
        let top = max(bars.max() ?? 0, 0.0001)
        ZStack(alignment: .topLeading) {
            Rectangle().fill(zone.labelColor.opacity(0.9)).frame(width: 1.2).frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 1) {
                Text(tr(zone.label)).font(Fonts.small).foregroundStyle(zone.labelColor)
                Text(Fmt.percent(zone.share)).font(Fonts.small).foregroundStyle(zone.labelColor.opacity(0.85))
            }
            .padding(.leading, 9)
            Canvas { ctx, size in
                let step = size.width / CGFloat(count)
                for (i, v) in bars.enumerated() {
                    let norm = CGFloat(v / top).clamped(0, 1)
                    let h = max(14, (0.35 + 0.65 * norm) * (size.height - 52))
                    let x = CGFloat(i) * step + step / 2
                    let isHover = hover?.zone == zi && hover?.bar == i
                    let rect = CGRect(x: x - 0.8, y: size.height - h, width: 1.6, height: h)
                    if isHover {
                        ctx.fill(Path(roundedRect: rect.insetBy(dx: -3, dy: -3), cornerRadius: 4), with: .color(T.inkGhost))
                    }
                    ctx.fill(Path(rect), with: .color(zone.color.opacity(hover == nil || isHover ? 1 : 0.6)))
                }
            }
            .padding(.leading, 6)
            if let hover, hover.zone == zi, hover.bar < bars.count {
                let step = (width - 6) / CGFloat(count)
                ChartTooltip(text: format(bars[hover.bar]))
                    .position(x: 6 + (CGFloat(hover.bar) + 0.5) * step, y: 52)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let p):
                let step = (width - 6) / CGFloat(count)
                hover = (zi, Int((p.x - 6) / step).clamped(0, count - 1))
            case .ended: hover = nil
            }
        }
    }

    private var band: some View {
        GeometryReader { geo in
            let widths = zoneWidths(geo.size.width)
            ZStack(alignment: .leading) {
                WaveBand().fill(T.panel)
                HStack(spacing: 0) {
                    ForEach(Array(zones.enumerated()), id: \.offset) { i, z in
                        Rectangle().fill(z.emphasized ? z.color : Color.clear).frame(width: widths[i])
                    }
                }
            }
        }
    }

    private func resample(_ values: [Double], to n: Int) -> [Double] {
        guard !values.isEmpty else { return Array(repeating: 0, count: n) }
        if values.count == n { return values }
        return (0..<n).map { i in
            let a = Int(Double(i) / Double(n) * Double(values.count))
            let b = max(a + 1, Int(Double(i + 1) / Double(n) * Double(values.count)))
            let slice = values[min(a, values.count - 1)..<min(b, values.count)]
            return slice.isEmpty ? values[min(a, values.count - 1)] : slice.reduce(0, +) / Double(slice.count)
        }
    }
}

struct WaveBand: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.height * 0.35))
        p.addCurve(to: CGPoint(x: rect.width * 0.5, y: rect.height * 0.2),
                   control1: CGPoint(x: rect.width * 0.18, y: rect.height * 0.0),
                   control2: CGPoint(x: rect.width * 0.32, y: rect.height * 0.4))
        p.addCurve(to: CGPoint(x: rect.width, y: rect.height * 0.3),
                   control1: CGPoint(x: rect.width * 0.7, y: rect.height * 0.0),
                   control2: CGPoint(x: rect.width * 0.85, y: rect.height * 0.45))
        p.addLine(to: CGPoint(x: rect.width, y: rect.height))
        p.addLine(to: CGPoint(x: 0, y: rect.height))
        p.closeSubpath()
        return p
    }
}

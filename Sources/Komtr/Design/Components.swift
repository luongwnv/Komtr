import SwiftUI
import AppKit

struct MonoLabel: View {
    var text: String
    var color: Color = T.inkFaint
    init(_ text: String, color: Color = T.inkFaint) { self.text = text; self.color = color }
    var body: some View {
        Text(tr(text).uppercased())
            .font(Fonts.label)
            .tracking(0.4)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

struct Panel<Content: View, Trailing: View>: View {
    var title: String?
    var subtitle: String?
    var padding: CGFloat = 18
    var fill: Color = T.panel
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    init(_ title: String? = nil, subtitle: String? = nil, padding: CGFloat = 18, fill: Color = T.panel,
         @ViewBuilder trailing: @escaping () -> Trailing, @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self.subtitle = subtitle; self.padding = padding; self.fill = fill
        self.trailing = trailing; self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if title != nil || subtitle != nil || Trailing.self != EmptyView.self {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let title { MonoLabel(title, color: T.inkSoft) }
                        if let subtitle {
                            Text(tr(subtitle)).font(Fonts.small).foregroundStyle(T.inkFaint).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 8)
                    trailing()
                }
            }
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: T.radius, style: .continuous).fill(fill))
    }
}

extension Panel where Trailing == EmptyView {
    init(_ title: String? = nil, subtitle: String? = nil, padding: CGFloat = 18, fill: Color = T.panel,
         @ViewBuilder content: @escaping () -> Content) {
        self.init(title, subtitle: subtitle, padding: padding, fill: fill, trailing: { EmptyView() }, content: content)
    }
}

struct SquareButton: View {
    var systemName: String
    var help: String = ""
    var size: CGFloat = 30
    var active: Bool = false
    var bare: Bool = false
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * (bare ? 0.5 : 0.4), weight: .regular))
                .foregroundStyle(active ? T.inverse : (bare ? (hover ? T.ink : T.inkSoft) : T.ink))
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                        .fill(active ? T.selected : (bare ? (hover ? T.inkGhost.opacity(0.45) : Color.clear) : (hover ? T.raised.opacity(0.7) : T.raised)))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

struct PillButton: View {
    var title: String
    var systemName: String?
    var prominent: Bool = false
    var destructive: Bool = false
    var disabled: Bool = false
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemName { Image(systemName: systemName).font(.system(size: 11, weight: .semibold)) }
                Text(tr(title)).font(Fonts.smallMedium)
            }
            .padding(.horizontal, 14)
            .frame(height: 30)
            .foregroundStyle(prominent ? T.inverse : (destructive ? T.danger : T.ink))
            .background(
                Capsule().fill(prominent ? (destructive ? T.danger : T.selected) : T.raised)
                    .opacity(hover && !disabled ? 0.85 : 1)
            )
            .overlay(Capsule().stroke(prominent ? Color.clear : T.line, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .onHover { hover = $0 }
    }
}

struct PillPicker<V: Hashable>: View {
    @Binding var selection: V
    var options: [(V, String)]
    var compact = false
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                let on = opt.0 == selection
                Button { withAnimation(.snappy(duration: 0.25)) { selection = opt.0 } } label: {
                    Text(tr(opt.1))
                        .font(.system(size: compact ? 12.5 : 13.5, weight: on ? .medium : .regular))
                        .padding(.horizontal, compact ? 14 : 18)
                        .frame(height: compact ? 28 : 32)
                        .foregroundStyle(on ? T.ink : T.inkSoft)
                        .background {
                            if on {
                                Capsule().fill(T.pillOn)
                                    .shadow(color: .black.opacity(0.10), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "pill", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(T.well))
    }
}

struct CircleButton: View {
    var systemName: String
    var help: String = ""
    var size: CGFloat = 34
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(T.ink)
                .frame(width: size, height: size)
                .background(Circle().fill(hover ? T.inkGhost.opacity(0.8) : T.well))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

struct MetricTile: View {
    var label: String
    var value: String
    var unit: String
    var segments: [TickSegment]
    var caption: String
    var size: CGFloat = 34

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MonoLabel(label)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(.system(size: size, weight: .light)).monospacedDigit()
                    .foregroundStyle(T.ink)
                Text(tr(unit)).font(Fonts.unit).foregroundStyle(T.inkFaint)
            }
            .lineLimit(1)
            SegmentedTicks(segments: segments, ticks: 30, height: 20)
            Text(tr(caption)).font(Fonts.small).foregroundStyle(T.inkFaint).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TickSegment {
    var fraction: Double
    var color: Color
}

struct SegmentedTicks: View {
    var segments: [TickSegment]
    var ticks: Int = 30
    var height: CGFloat = 20

    var body: some View {
        Canvas { ctx, size in
            let gap: CGFloat = 3
            let w = max(1, (size.width - gap * CGFloat(ticks - 1)) / CGFloat(ticks))
            var colors: [Color] = []
            var acc = 0.0
            for seg in segments {
                let start = Int((acc * Double(ticks)).rounded())
                acc += max(0, seg.fraction)
                let end = min(ticks, Int((acc * Double(ticks)).rounded()))
                if end > start { colors += Array(repeating: seg.color, count: end - start) }
            }
            for i in 0..<ticks {
                let rect = CGRect(x: CGFloat(i) * (w + gap), y: 0, width: w, height: size.height)
                let c = i < colors.count ? colors[i] : T.inkGhost.opacity(0.55)
                ctx.fill(Path(roundedRect: rect, cornerRadius: min(w / 2, 2)), with: .color(c))
            }
        }
        .frame(height: height)
    }
}

struct BigValue: View {
    var main: String
    var tail: String = ""
    var size: CGFloat = 64

    var body: some View {
        (Text(main).foregroundStyle(T.ink) + Text(tail).foregroundStyle(T.inkFaint))
            .font(Fonts.hero(size))
            .monospacedDigit()
            .tracking(-size * 0.025)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            
    }
}

struct ValueUnit: View {
    var value: String
    var unit: String
    var size: CGFloat = 24
    var color: Color = T.primary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.system(size: size, weight: .light)).monospacedDigit().foregroundStyle(color)
                
            Text(tr(unit)).font(.system(size: max(11, size * 0.42), weight: .regular)).foregroundStyle(T.inkFaint)
        }
        .lineLimit(1)
    }
}

struct Tag: View {
    enum Tone { case neutral, good, warn, bad, dark }
    var text: String
    var tone: Tone = .neutral

    var body: some View {
        Text(tr(text))
            .font(Fonts.monoSmall)
            .padding(.horizontal, 6)
            .frame(height: 18)
            .foregroundStyle(fg)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(bg))
    }

    private var fg: Color {
        switch tone {
        case .neutral: T.inkSoft
        case .good: T.accentDeep
        case .warn: Color(hex: 0xB56F00)
        case .bad: T.danger
        case .dark: T.inverse
        }
    }

    private var bg: Color {
        switch tone {
        case .neutral: T.well
        case .good: T.accent.opacity(0.16)
        case .warn: T.warn.opacity(0.2)
        case .bad: T.danger.opacity(0.14)
        case .dark: T.selected
        }
    }
}

struct LegendDot: View {
    var color: Color
    var text: String
    var value: String? = nil
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(tr(text)).font(Fonts.small).foregroundStyle(T.inkSoft)
            if let value { Text(value).font(Fonts.mono).foregroundStyle(T.ink) }
        }
    }
}

struct StatCell: View {
    var label: String
    var value: String
    var unit: String = ""
    var note: String? = nil
    var noteTone: Tag.Tone? = nil
    var size: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr(label)).font(Fonts.small).foregroundStyle(T.inkSoft).lineLimit(1)
                Spacer(minLength: 4)
                if let note, let noteTone { Tag(text: note, tone: noteTone) }
            }
            ValueUnit(value: value, unit: unit, size: size)
            if let note, noteTone == nil {
                Text(tr(note)).font(Fonts.monoSmall).foregroundStyle(T.inkFaint).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct KeyValueRow: View {
    var key: String
    var value: String
    var mono = true
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(tr(key)).font(Fonts.small).foregroundStyle(T.inkSoft)
            Spacer(minLength: 12)
            Text(value).font(mono ? Fonts.mono : Fonts.small).foregroundStyle(T.ink).lineLimit(1).truncationMode(.middle)
                .textSelection(.enabled)
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Rectangle().fill(T.lineSoft).frame(height: 1) }
    }
}

struct TickMeter: View {
    var fraction: Double
    var ticks: Int = 64
    var color: Color = T.primary
    var height: CGFloat = 22

    var body: some View {
        Canvas { ctx, size in
            let gap: CGFloat = 3
            let w = max(1, (size.width - gap * CGFloat(ticks - 1)) / CGFloat(ticks))
            let on = Int((fraction.clamped(0, 1) * Double(ticks)).rounded())
            for i in 0..<ticks {
                let rect = CGRect(x: CGFloat(i) * (w + gap), y: 0, width: w, height: size.height)
                let path = Path(roundedRect: rect, cornerRadius: min(w / 2, 2))
                ctx.fill(path, with: .color(i < on ? color : T.inkGhost.opacity(0.55)))
            }
        }
        .frame(height: height)
    }
}

struct HatchPattern: View {
    var color: Color
    var spacing: CGFloat = 5
    var lineWidth: CGFloat = 1.6

    var body: some View {
        Canvas { ctx, size in
            var path = Path()
            var x: CGFloat = -size.height
            while x < size.width {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += spacing
            }
            ctx.stroke(path, with: .color(color), lineWidth: lineWidth)
        }
    }
}

struct StackSegment: Identifiable {
    var id: String { label }
    var label: String
    var value: Double
    var color: Color
    var hatched = false
}

struct StackBar: View {
    var segments: [StackSegment]
    var total: Double
    var height: CGFloat = 26

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 3
            let visible = segments.filter { $0.value > 0 }
            let usable = geo.size.width - gap * CGFloat(max(0, visible.count - 1))
            HStack(spacing: gap) {
                ForEach(visible) { s in
                    let w = max(3, usable * CGFloat(s.value / max(total, 1)))
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(s.color.opacity(s.hatched ? 0.22 : 1))
                        if s.hatched {
                            HatchPattern(color: s.color).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                    .frame(width: w)
                    .help(s.label)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: height)
    }
}

struct SearchField: View {
    @Binding var text: String
    var prompt: String = "Search"
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(T.inkFaint)
            TextField(tr(prompt), text: $text)
                .textFieldStyle(.plain)
                .font(Fonts.small)
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(T.inkFaint)
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(T.raised))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(focused ? T.inkGhost : Color.clear, lineWidth: 1))
    }
}

struct EmptyState: View {
    var systemName: String
    var title: String
    var detail: String = ""
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemName).font(.system(size: 26, weight: .light)).foregroundStyle(T.inkFaint)
            Text(tr(title)).font(Fonts.bodyMedium).foregroundStyle(T.ink)
            if !detail.isEmpty {
                Text(tr(detail)).font(Fonts.small).foregroundStyle(T.inkSoft).multilineTextAlignment(.center).frame(maxWidth: 360)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 160)
    }
}

struct AppIcon: View {
    var path: String?
    var size: CGFloat = 20
    var body: some View {
        Image(nsImage: AppMeta.shared.icon(for: path))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var isError = false
}

@Observable
final class ToastCenter {
    static let shared = ToastCenter()
    var current: Toast?
    func show(_ text: String, error: Bool = false) {
        let t = Toast(text: tr(text), isError: error)
        current = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak self] in
            if self?.current?.id == t.id { self?.current = nil }
        }
    }
}

struct ToastView: View {
    var toast: Toast
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(toast.isError ? T.danger : T.accent).frame(width: 7, height: 7)
            Text(toast.text).font(Fonts.smallMedium).foregroundStyle(T.inverse)
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
        .background(Capsule().fill(T.selected))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }
}

struct HoverRow: ViewModifier {
    var selected: Bool
    @State private var hover = false
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? T.raised : (hover ? T.raised.opacity(0.55) : Color.clear)))
            .onHover { hover = $0 }
    }
}

extension View {
    func hoverRow(selected: Bool = false) -> some View { modifier(HoverRow(selected: selected)) }
}

extension Comparable {
    func clamped(_ lo: Self, _ hi: Self) -> Self { min(max(self, lo), hi) }
}

struct FlowGrid<Content: View>: View {
    var minWidth: CGFloat
    var spacing: CGFloat = 14
    @ViewBuilder var content: () -> Content
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minWidth), spacing: spacing, alignment: .top)], alignment: .leading, spacing: spacing) {
            content()
        }
    }
}

func revealInFinder(_ path: String) {
    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
}

func copyToPasteboard(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
    ToastCenter.shared.show("Copied")
}

struct FixedColumnWidth: LayoutValueKey {
    static let defaultValue: CGFloat? = nil
}

extension View {
    func columnWidth(_ w: CGFloat) -> some View { layoutValue(key: FixedColumnWidth.self, value: w) }
}

struct EqualHeightRow: Layout {
    var spacing: CGFloat = 14

    private func widths(_ total: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        let fixed = subviews.map { $0[FixedColumnWidth.self] }
        let fixedSum = fixed.compactMap { $0 }.reduce(0, +)
        let flexCount = CGFloat(fixed.filter { $0 == nil }.count)
        let free = max(0, total - fixedSum - spacing * CGFloat(max(0, subviews.count - 1)))
        return fixed.map { $0 ?? (flexCount > 0 ? free / flexCount : 0) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 900
        let ws = widths(width, subviews)
        let height = zip(subviews, ws).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ws = widths(bounds.width, subviews)
        var x = bounds.minX
        for (s, w) in zip(subviews, ws) {
            s.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: w, height: bounds.height))
            x += w + spacing
        }
    }
}

struct DropdownPicker<V: Hashable>: View {
    @Binding var selection: V
    var options: [(V, String)]
    var width: CGFloat = 200
    @State private var open = false
    @State private var hover = false

    private var currentLabel: String { options.first { $0.0 == selection }?.1 ?? "" }

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 8) {
                Text(currentLabel).font(.system(size: 12.5, weight: .medium)).foregroundStyle(T.ink).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(T.inkSoft)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .padding(.horizontal, 14)
            .frame(width: width, height: 34)
            .background(Capsule().fill(hover || open ? T.inkGhost.opacity(0.6) : T.well))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.snappy(duration: 0.2), value: open)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                        let on = opt.0 == selection
                        Button {
                            selection = opt.0
                            open = false
                        } label: {
                            HStack(spacing: 10) {
                                Text(opt.1).font(.system(size: 13, weight: on ? .medium : .regular)).foregroundStyle(T.ink)
                                Spacer(minLength: 8)
                                if on {
                                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(T.accent)
                                }
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hoverRow(selected: on)
                    }
                }
                .padding(6)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: width + 20)
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)
            .background(T.panel)
        }
    }
}

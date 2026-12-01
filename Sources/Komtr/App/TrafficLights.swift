import SwiftUI

struct LightPalette {
    var top: Color
    var bottom: Color
    var rim: Color
    var glyph: Color

    static let yellow = LightPalette(top: Color(hex: 0xFFC84F), bottom: Color(hex: 0xF4A52A), rim: Color(hex: 0xDB911C), glyph: Color(hex: 0x8F5C0E))
    static let green = LightPalette(top: Color(hex: 0x4BC768), bottom: Color(hex: 0x2FA54F), rim: Color(hex: 0x248E43), glyph: Color(hex: 0x175A2C))
    static let red = LightPalette(top: Color(hex: 0xFF6461), bottom: Color(hex: 0xE84444), rim: Color(hex: 0xC93535), glyph: Color(hex: 0x7C1717))
    static let idle = LightPalette(top: Color(hex: 0xD9D9DD), bottom: Color(hex: 0xC6C6CB), rim: Color(hex: 0xB4B4BA), glyph: Color(hex: 0x8A8A90))
}

struct SquishButtonStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : (hover ? 1.06 : 1))
            .animation(.spring(response: 0.25, dampingFraction: 0.55), value: configuration.isPressed)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: hover)
            .onHover { hover = $0 }
    }
}

struct Glossy<S: Shape>: View {
    var shape: S
    var palette: LightPalette

    var body: some View {
        ZStack {
            shape.fill(LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom))
            shape.fill(LinearGradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0)], startPoint: .top, endPoint: .center))
                .blendMode(.softLight)
            shape.stroke(palette.rim, lineWidth: 1)
            shape.stroke(Color.white.opacity(0.35), lineWidth: 1).blur(radius: 0.6).mask(
                LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .center).clipShape(shape)
            )
        }
        .shadow(color: .black.opacity(0.22), radius: 2.5, x: 0, y: 1.5)
    }
}

struct BeanShape: Shape {
    var center: CGPoint
    var radius: CGFloat
    var thickness: CGFloat
    var from: Double
    var to: Double

    func path(in rect: CGRect) -> Path {
        var arc = Path()
        let steps = 40
        for i in 0...steps {
            let t = from + (to - from) * Double(i) / Double(steps)
            let swell = 1 + 0.08 * sin(Double(i) / Double(steps) * .pi)
            let a = CGFloat(t * .pi / 180)
            let r = radius * CGFloat(swell)
            let p = CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
            if i == 0 { arc.move(to: p) } else { arc.addLine(to: p) }
        }
        return arc.strokedPath(StrokeStyle(lineWidth: thickness, lineCap: .round, lineJoin: .round))
    }
}

struct TrafficLights: View {
    var diameter: CGFloat = 30
    var active: Bool = true
    var onClose: () -> Void
    var onMinimize: () -> Void
    var onZoom: (_ fullScreen: Bool) -> Void

    static func overhang(_ d: CGFloat) -> CGFloat { d * 0.36 }
    private var d: CGFloat { diameter }
    private var o: CGFloat { Self.overhang(d) }
    private var greenCenter: CGPoint { CGPoint(x: o + d * 0.86, y: o + d * 0.85) }
    private var redDiameter: CGFloat { d * 0.5 }
    private var redCenter: CGPoint { CGPoint(x: greenCenter.x + d * 0.92, y: greenCenter.y) }
    private var bean: BeanShape {
        BeanShape(center: greenCenter, radius: d * 0.94, thickness: d * 0.36, from: 197, to: 253)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: onMinimize) {
                ZStack {
                    Glossy(shape: bean, palette: active ? .yellow : .idle)
                    minus
                }
                .frame(width: o + d * 2, height: o + d * 2, alignment: .topLeading)
                .contentShape(bean)
            }
            .buttonStyle(SquishButtonStyle())
            .help("Minimize")

            Button(action: onClose) {
                ZStack {
                    Glossy(shape: Circle(), palette: active ? .red : .idle)
                    cross.frame(width: d * 0.3, height: d * 0.3)
                }
                .frame(width: d, height: d)
                .contentShape(Circle())
            }
            .buttonStyle(SquishButtonStyle())
            .help("Close")
            .position(greenCenter)

            Button { onZoom(NSEvent.modifierFlags.contains(.option)) } label: {
                ZStack {
                    Glossy(shape: Circle(), palette: active ? .green : .idle)
                    zoomGlyph.frame(width: redDiameter * 0.44, height: redDiameter * 0.44)
                }
                .frame(width: redDiameter, height: redDiameter)
                .contentShape(Circle())
            }
            .buttonStyle(SquishButtonStyle())
            .help("Zoom (Option for full screen)")
            .position(redCenter)
        }
        .frame(width: redCenter.x + redDiameter, height: o + d * 2, alignment: .topLeading)
    }

    private var minus: some View {
        let a: CGFloat = 225 * .pi / 180
        let r = d * 0.94 * 1.08
        let p = CGPoint(x: greenCenter.x + cos(a) * r, y: greenCenter.y + sin(a) * r)
        return Capsule()
            .fill(active ? LightPalette.yellow.glyph : LightPalette.idle.glyph)
            .frame(width: d * 0.34, height: d * 0.1)
            .rotationEffect(.degrees(-22))
            .position(p)
    }

    private var zoomGlyph: some View {
        Canvas { ctx, size in
            let gap = max(1, size.width * 0.16)
            var a = Path()
            a.move(to: CGPoint(x: 0, y: 0))
            a.addLine(to: CGPoint(x: size.width - gap, y: 0))
            a.addLine(to: CGPoint(x: 0, y: size.height - gap))
            a.closeSubpath()
            var b = Path()
            b.move(to: CGPoint(x: size.width, y: size.height))
            b.addLine(to: CGPoint(x: gap, y: size.height))
            b.addLine(to: CGPoint(x: size.width, y: gap))
            b.closeSubpath()
            let c = active ? LightPalette.green.glyph : LightPalette.idle.glyph
            ctx.fill(a, with: .color(c))
            ctx.fill(b, with: .color(c))
        }
        .clipShape(RoundedRectangle(cornerRadius: d * 0.05))
    }

    private var cross: some View {
        Canvas { ctx, size in
            var p = Path()
            p.move(to: .zero); p.addLine(to: CGPoint(x: size.width, y: size.height))
            p.move(to: CGPoint(x: size.width, y: 0)); p.addLine(to: CGPoint(x: 0, y: size.height))
            ctx.stroke(p, with: .color(active ? LightPalette.red.glyph : LightPalette.idle.glyph),
                       style: StrokeStyle(lineWidth: max(1.6, size.width * 0.26), lineCap: .round))
        }
    }
}

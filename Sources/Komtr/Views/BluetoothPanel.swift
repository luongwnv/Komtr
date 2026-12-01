import SwiftUI

struct BatteryGlyph: View {
    var level: Int
    var body: some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous).stroke(T.inkSoft, lineWidth: 1.2)
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(level <= 20 ? T.danger : T.accent)
                    .frame(width: max(2, 19 * CGFloat(level) / 100))
                    .padding(2.2)
            }
            .frame(width: 25, height: 12)
            RoundedRectangle(cornerRadius: 1).fill(T.inkSoft).frame(width: 1.6, height: 4.5)
        }
    }
}

struct BluetoothRow: View {
    var device: BTDevice
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: device.icon).font(.system(size: 14)).foregroundStyle(T.inkSoft).frame(width: 22)
            Text(device.name).font(Fonts.body).foregroundStyle(T.inkSoft).lineLimit(1)
            Spacer(minLength: 8)
            if let l = device.left, let r = device.right {
                Text("L \(l)%  R \(r)%" + (device.caseLevel.map { "  Case \($0)%" } ?? "")).font(Fonts.mono).foregroundStyle(T.ink)
                BatteryGlyph(level: min(l, r))
            } else if let b = device.battery {
                Text("\(b)%").font(Fonts.mono).foregroundStyle(T.ink)
                BatteryGlyph(level: b)
            } else {
                Text("Connected").font(Fonts.small).foregroundStyle(T.inkFaint)
            }
        }
        .frame(minHeight: 30)
    }
}

struct BluetoothPanel: View {
    @State private var m = Monitor.shared
    var body: some View {
        Panel("Bluetooth", subtitle: m.bluetooth.isEmpty ? "No device connected" : trf("%@ connected", m.bluetooth.count)) {
            VStack(spacing: 4) {
                ForEach(m.bluetooth) { BluetoothRow(device: $0) }
            }
        }
    }
}

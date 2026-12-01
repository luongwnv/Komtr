import SwiftUI
import UniformTypeIdentifiers

struct MachineBadge: View {
    @State private var m = Monitor.shared
    @State private var hw: HardwareInfo?
    static let icon: NSImage = {
        let model = Sys.sysctlString("hw.model") ?? ""
        if let type = UTType(tag: model, tagClass: UTTagClass(rawValue: "com.apple.device-model-code"), conformingTo: nil) {
            return NSWorkspace.shared.icon(for: type)
        }
        return NSImage(named: NSImage.computerName) ?? NSImage()
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(nsImage: Self.icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 64, height: 50)
                .padding(.vertical, -4)
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 2) {
                GridRow {
                    Text(Host.current().localizedName ?? "This Mac").lineLimit(1)
                    Text(hw?.modelName ?? "Mac")
                }
                .font(.system(size: 14, weight: .semibold))
                GridRow {
                    Text(tr("Uptime: ") + Self.uptime(m.uptime)).monospacedDigit()
                    Text(hw?.chip ?? (Sys.sysctlString("machdep.cpu.brand_string") ?? ""))
                }
                .font(.system(size: 12))
                .foregroundStyle(T.inkSoft)
            }
            .padding(.top, 4)
        }
        .task { hw = await Task.detached { HardwareCache.shared.info }.value }
    }

    static func uptime(_ s: TimeInterval) -> String {
        let total = Int(s) / 60
        let d = total / 1440, h = (total % 1440) / 60, m = total % 60
        var parts: [String] = []
        if d > 0 { parts.append(trf(d == 1 ? "%@ day" : "%@ days", d)) }
        if h > 0 { parts.append(trf(h == 1 ? "%@ hr" : "%@ hrs", h)) }
        parts.append(trf("%@ min", m))
        return parts.joined(separator: ", ")
    }
}

import AppKit
import SwiftUI

final class StatusBarController: NSObject {
    private var items: [Measure: NSStatusItem] = [:]
    private let popover = NSPopover()
    private let openWindow: (Page?) -> Void
    private var timer: Timer?
    private var lastKeys: [Measure: String] = [:]

    init(openWindow: @escaping (Page?) -> Void) {
        self.openWindow = openWindow
        super.init()
        popover.behavior = .transient
        popover.animates = true
        rebuild()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 0.5
    }

    func rebuild() {
        let wanted = AppSettings.shared.menuBarMeasures
        for (m, item) in items where !wanted.contains(m) {
            NSStatusBar.system.removeStatusItem(item)
            items[m] = nil
        }
        lastKeys = [:]
        for m in wanted.reversed() where items[m] == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.target = self
            item.button?.action = #selector(toggle(_:))
            item.button?.identifier = NSUserInterfaceItemIdentifier(m.rawValue)
            items[m] = item
        }
        refresh()
    }

    private func refresh() {
        let s = AppSettings.shared
        for (m, item) in items {
            guard let button = item.button else { continue }
            let key = "\(value(m).0)|\(s.menuBarShowNames)|\(s.menuBarStyle.rawValue)|\(s.menuBarStyle == .value ? 0 : Monitor.shared.tick)"
            if lastKeys[m] == key { continue }
            lastKeys[m] = key
            let image = render(m, showName: s.menuBarShowNames, style: s.menuBarStyle)
            button.image = image
            button.imagePosition = .imageOnly
        }
    }

    private func value(_ m: Measure) -> (String, Double) {
        let mon = Monitor.shared
        switch m {
        case .cpu: return (String(format: "%.0f%%", mon.cpu.total * 100), mon.cpu.total)
        case .memory: return (String(format: "%.0f%%", mon.memory.usedFraction * 100), mon.memory.usedFraction)
        case .disk:
            let r = mon.disk.root
            return (r.map { Fmt.compactSize($0.available) } ?? "-", r?.usedFraction ?? 0)
        case .network:
            return ("↓" + Fmt.compactSize(mon.net.inRate) + " ↑" + Fmt.compactSize(mon.net.outRate), min(1, (mon.net.inRate + mon.net.outRate) / 10_000_000))
        case .gpu: return (String(format: "%.0f%%", mon.gpu.device * 100), mon.gpu.device)
        case .power: return (String(format: "%.1fW", mon.power.socWatts ?? 0), min(1, (mon.power.socWatts ?? 0) / 40))
        case .temperature: return (mon.cpuTemp.map { String(format: "%.0f°", $0) } ?? "-", min(1, (mon.cpuTemp ?? 0) / 100))
        }
    }

    private func history(_ m: Measure) -> [Double] {
        let mon = Monitor.shared
        let v: [Double]
        switch m {
        case .cpu: v = mon.cpuHistory.values
        case .memory: v = mon.memHistory.values
        case .disk: v = zip(mon.readHistory.values, mon.writeHistory.values).map { $0 + $1 }
        case .network: v = zip(mon.inHistory.values, mon.outHistory.values).map { $0 + $1 }
        case .gpu: v = mon.gpuHistory.values
        case .power: v = mon.powerHistory.values
        case .temperature: v = mon.tempHistory.values
        }
        return Array(v.suffix(16))
    }

    private func render(_ m: Measure, showName: Bool, style: MenuBarStyle) -> NSImage {
        let (text, fraction) = value(m)
        let font = NSFont.monospacedDigitSystemFont(ofSize: showName ? 10 : 12, weight: .medium)
        let nameFont = NSFont.monospacedSystemFont(ofSize: 7.5, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let textSize = (text as NSString).size(withAttributes: attrs)
        let showText = style != .graph
        let showGraph = style != .value
        let graphW: CGFloat = showGraph ? 26 : 0
        let width = ceil((showText ? textSize.width : 0) + graphW + (showText && showGraph ? 4 : 0)) + 2
        let height: CGFloat = 18
        let image = NSImage(size: NSSize(width: max(width, 18), height: height), flipped: false) { _ in
            var x: CGFloat = 1
            if showGraph {
                let values = self.history(m)
                let top: Double = {
                    switch m {
                    case .cpu, .memory, .gpu: return 1
                    case .temperature: return 100
                    default: return max(values.max() ?? 1, 0.0001)
                    }
                }()
                let barW: CGFloat = 1.2
                let step = graphW / 16
                for (i, v) in values.enumerated() {
                    let h = max(1, CGFloat(v / top) * (height - 4))
                    NSColor.black.setFill()
                    NSBezierPath(rect: NSRect(x: x + CGFloat(i) * step, y: 2, width: barW, height: h)).fill()
                }
                x += graphW + 4
            }
            if showText {
                if showName {
                    (m.short as NSString).draw(at: NSPoint(x: x, y: 9.5), withAttributes: [.font: nameFont, .foregroundColor: NSColor.black])
                    (text as NSString).draw(at: NSPoint(x: x, y: -1), withAttributes: attrs)
                } else {
                    (text as NSString).draw(at: NSPoint(x: x, y: (height - textSize.height) / 2), withAttributes: attrs)
                }
            }
            _ = fraction
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        let page: Page = {
            switch Measure(rawValue: sender.identifier?.rawValue ?? "") {
            case .cpu: .cpu
            case .memory: .memory
            case .disk: .disk
            case .network: .network
            case .gpu: .gpu
            case .power, .temperature: .power
            case nil: .overview
            }
        }()
        let host = NSHostingController(rootView: MenuPopover(open: { [weak self] p in
            self?.popover.performClose(nil)
            self?.openWindow(p)
        }, focus: page))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.contentSize = host.view.fittingSize
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct MenuPopover: View {
    var open: (Page?) -> Void
    var focus: Page
    @State private var m = Monitor.shared
    @State private var settings = AppSettings.shared

    var body: some View {
        let mem = m.memory
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                LogoMark().frame(width: 20, height: 20)
                Text("Komtr").font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("Up " + Fmt.duration(m.uptime)).font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
            }
            Grid(horizontalSpacing: 20, verticalSpacing: 18) {
                GridRow {
                    MetricTile(label: "CPU", value: "\(Int(m.cpu.total * 100))", unit: "%",
                               segments: [TickSegment(fraction: m.cpu.user, color: T.primary), TickSegment(fraction: m.cpu.system, color: T.primary.opacity(0.4))],
                               caption: trf("Load %@ on %@ cores", String(format: "%.2f", m.loadAverage[0]), m.cpu.perCore.count), size: 26)
                    MetricTile(label: "Memory", value: String(format: "%.0f", mem.used / Fmt.gib), unit: trf("of %@", String(format: "%.0f GB", mem.total / Fmt.gib)),
                               segments: [TickSegment(fraction: mem.app / mem.total, color: T.primary),
                                          TickSegment(fraction: mem.wired / mem.total, color: T.primary.opacity(0.6)),
                                          TickSegment(fraction: mem.compressed / mem.total, color: T.primary.opacity(0.3))],
                               caption: mem.pressure == .normal ? "Low memory pressure" : mem.pressure.title + " pressure", size: 26)
                }
                GridRow {
                    MetricTile(label: "GPU", value: "\(Int(m.gpu.device * 100))", unit: "%",
                               segments: [TickSegment(fraction: m.gpu.device, color: T.primary)],
                               caption: String(format: "%.1f W chip", m.power.socWatts ?? 0), size: 26)
                    MetricTile(label: "Network", value: settings.rateParts(m.net.inRate).0, unit: settings.rateParts(m.net.inRate).1,
                               segments: [TickSegment(fraction: min(1, m.net.inRate / 20_000_000), color: T.primary)],
                               caption: "Up " + settings.rate(m.net.outRate), size: 26)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                MonoLabel("Using the most CPU")
                ForEach(m.appGroups.sorted { $0.cpu > $1.cpu }.prefix(4)) { g in
                    HStack(spacing: 8) {
                        AppIcon(path: g.bundlePath ?? g.processes.first?.path, size: 16)
                        Text(g.name).font(Fonts.small).lineLimit(1)
                        Spacer()
                        Text(String(format: "%.1f%%", g.cpu * 100)).font(Fonts.mono)
                    }
                }
            }
            if !m.bluetooth.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    MonoLabel("Bluetooth")
                    ForEach(m.bluetooth) { BluetoothRow(device: $0) }
                }
            }
            HStack {
                PillButton(title: "Open Komtr", prominent: true) { open(focus) }
                Spacer()
                PillButton(title: "Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(18)
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
        .background(T.canvas)
        .environment(\.colorful, settings.colorful)
    }
}

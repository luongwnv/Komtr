import SwiftUI

struct OverviewPage: View {
    @State private var m = Monitor.shared
    @State private var router = Router.shared
    @Environment(\.colorful) private var colorful

    var body: some View {
        PageScroll {
            hero
            tiles
            EqualHeightRow {
                memoryCard
                networkCard
            }
            EqualHeightRow {
                diskCard
                gpuCard
                powerCard
            }
            EqualHeightRow {
                TopAppsPanel(title: "Using the Most CPU", metric: .cpu)
                TopAppsPanel(title: "Using the Most Memory", metric: .memory)
                BluetoothPanel()
            }
        }
    }

    private var hero: some View {
        let total = m.cpu.total
        let whole = Int(total * 100)
        let frac = Int((total * 1000).truncatingRemainder(dividingBy: 10))
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel("Processor load", color: T.inkSoft)
                    BigValue(main: "\(whole)", tail: ".\(frac)%", size: 76)
                }
                Spacer()
                HStack(spacing: 10) {
                    heroChip(icon: "square.stack", text: trf("%@ processes", m.processes.count))
                    heroChip(icon: "thermometer.medium", text: m.cpuTemp.map(Fmt.temp) ?? "--")
                    heroChip(icon: "gauge.with.dots.needle.33percent", text: String(format: "%.2f", m.loadAverage.first ?? 0))
                }
            }
            ShareTimeline(
                zones: [
                    TimelineZone(label: "User", share: m.cpu.user, values: m.userHistory.padded(), color: T.primary, labelColor: T.primary),
                    TimelineZone(label: "System", share: m.cpu.system, values: m.systemHistory.padded(), color: Measure.cpu.accentTint(true), labelColor: T.accentDeep, emphasized: true),
                    TimelineZone(label: "Idle", share: max(0, 1 - m.cpu.total), values: m.cpuHistory.padded().map { 1 - $0 }, color: T.inkFaint, labelColor: T.inkFaint),
                ],
                axis: timeAxis(seconds: Double(m.cpuHistory.capacity) * AppSettings.shared.interval)
            )
            .frame(height: 250)
        }
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    private func shades(_ m: Measure) -> (Color, Color, Color) {
        let base = colorful ? m.hue : T.primary
        return (base, base.opacity(0.62), base.opacity(0.32))
    }

    private var tiles: some View {
        let mem = m.memory
        let c = shades(.cpu), r = shades(.memory), g = shades(.gpu), d = shades(.disk), p = shades(.power)
        let usedGB = mem.used / Fmt.gib, totalGB = mem.total / Fmt.gib
        let root = m.disk.root
        let watts = m.power.socWatts ?? 0
        let ane = m.power.aneWatts ?? 0
        return Panel(padding: 22) {
            HStack(alignment: .top, spacing: 0) {
                MetricTile(label: "CPU", value: "\(Int(m.cpu.total * 100))", unit: "%",
                           segments: [TickSegment(fraction: m.cpu.user, color: c.0), TickSegment(fraction: m.cpu.system, color: c.2)],
                           caption: trf("Load %@ on %@ cores", String(format: "%.2f", m.loadAverage[0]), m.cpu.perCore.count))
                tileDivider
                MetricTile(label: "Memory", value: String(format: "%.0f", usedGB), unit: trf("of %@", String(format: "%.0f GB", totalGB)),
                           segments: [TickSegment(fraction: mem.app / mem.total, color: r.0),
                                      TickSegment(fraction: mem.wired / mem.total, color: r.1),
                                      TickSegment(fraction: mem.compressed / mem.total, color: r.2)],
                           caption: mem.pressure == .normal ? "Low memory pressure" : trf("%@ memory pressure", mem.pressure.title))
                tileDivider
                MetricTile(label: "GPU", value: "\(Int(m.gpu.device * 100))", unit: "%",
                           segments: [TickSegment(fraction: m.gpu.renderer, color: g.0), TickSegment(fraction: max(0, m.gpu.device - m.gpu.renderer), color: g.2)],
                           caption: ane > 0.05 ? trf("Neural Engine %@ W", String(format: "%.1f", ane)) : "Neural Engine idle")
                tileDivider
                MetricTile(label: "Disk", value: root.map { String(format: "%.0f", $0.available / 1e9) } ?? "-", unit: "GB free",
                           segments: [TickSegment(fraction: root?.usedFraction ?? 0, color: d.1)],
                           caption: trf("Read %@ / write %@", Fmt.rate(m.disk.readRate), Fmt.rate(m.disk.writeRate)))
                tileDivider
                MetricTile(label: "Power", value: String(format: "%.1f", watts), unit: "W",
                           segments: [TickSegment(fraction: (m.power.cpuWatts ?? 0) / 40, color: p.0),
                                      TickSegment(fraction: (m.power.gpuWatts ?? 0) / 40, color: p.1),
                                      TickSegment(fraction: ((m.power.aneWatts ?? 0) + (m.power.dramWatts ?? 0)) / 40, color: p.2)],
                           caption: m.cpuTemp.map { trf("Hottest sensor %@C", Fmt.temp($0)) } ?? thermalTitle(m.power.thermal))
            }
        }
    }

    private var tileDivider: some View {
        Rectangle().fill(T.lineSoft).frame(width: 1).padding(.horizontal, 22).frame(maxHeight: .infinity)
    }

    private func heroChip(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 11))
            Text(tr(text)).font(Fonts.mono)
        }
        .foregroundStyle(T.inkSoft)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(T.raised))
    }

    private var memoryCard: some View {
        let mem = m.memory
        let tint = Measure.memory.accentTint(colorful)
        return Panel("Memory", trailing: { cardActions(.memory) }) {
            ZStack {
                SemiGauge(segments: [
                    GaugeSegment(fraction: mem.app / mem.total, color: T.primary),
                    GaugeSegment(fraction: mem.wired / mem.total, color: tint),
                    GaugeSegment(fraction: mem.compressed / mem.total, color: T.inkFaint),
                ], lineWidth: 18)
                .frame(height: 150)
                VStack(spacing: 2) {
                    Text(Fmt.percent(mem.usedFraction)).font(.system(size: 30, weight: .semibold)).monospacedDigit()
                    Text(trf("%@ pressure", mem.pressure.title)).font(Fonts.small).foregroundStyle(T.inkFaint)
                }
                .padding(.top, 60)
            }
            .frame(maxWidth: 340)
            .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                LegendDot(color: T.primary, text: "App", value: Fmt.mem(mem.app))
                LegendDot(color: tint, text: "Wired", value: Fmt.mem(mem.wired))
                LegendDot(color: T.inkFaint, text: "Compressed", value: Fmt.mem(mem.compressed))
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var networkCard: some View {
        let s = AppSettings.shared
        let down = s.rateParts(m.net.inRate), up = s.rateParts(m.net.outRate)
        return Panel("Network", subtitle: m.net.primary.map { "\($0.displayName) / \($0.ipv4.first ?? "No address")" } ?? "Not connected",
                     trailing: { cardActions(.network) }) {
            HStack(spacing: 28) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Download").font(Fonts.small).foregroundStyle(T.inkSoft)
                    ValueUnit(value: down.0, unit: down.1, size: 28)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Upload").font(Fonts.small).foregroundStyle(T.inkSoft)
                    ValueUnit(value: up.0, unit: up.1, size: 28, color: T.inkSoft)
                }
                Spacer()
                if let l = m.net.latency {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Latency").font(Fonts.small).foregroundStyle(T.inkSoft)
                        ValueUnit(value: String(format: "%.0f", l), unit: "ms", size: 20)
                    }
                }
            }
            MirrorBars(up: m.inHistory.padded(), down: m.outHistory.padded(),
                       upColor: Measure.network.tint(colorful), downColor: T.inkFaint, format: { s.rate($0) })
                .frame(minHeight: 110, maxHeight: .infinity)
        }
    }

    private var diskCard: some View {
        Panel("Disk", trailing: { cardActions(.disk) }) {
            if let root = m.disk.root {
                ValueUnit(value: Fmt.bytesParts(root.available).0, unit: Fmt.bytesParts(root.available).1 + " free", size: 28)
                TickMeter(fraction: root.usedFraction, ticks: 48, color: Measure.disk.tint(colorful), height: 24)
                HStack {
                    Text(trf("%@ used", Fmt.bytes(root.used))).font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                    Spacer()
                    Text("of \(Fmt.bytes(root.total))").font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                }
            }
            HStack {
                StatCell(label: "Read", value: Fmt.rateParts(m.disk.readRate).0, unit: Fmt.rateParts(m.disk.readRate).1, size: 18)
                StatCell(label: "Write", value: Fmt.rateParts(m.disk.writeRate).0, unit: Fmt.rateParts(m.disk.writeRate).1, size: 18)
            }
        }
    }

    private var gpuCard: some View {
        Panel("Graphics", subtitle: trf("%@ / %@ cores", m.gpu.name, m.gpu.cores), trailing: { cardActions(.gpu) }) {
            ValueUnit(value: "\(Int(m.gpu.device * 100))", unit: "% in use", size: 28)
            BarHistory(values: m.gpuHistory.padded(), maxValue: 1, color: Measure.gpu.tint(colorful), barWidth: 2)
                .frame(minHeight: 70, maxHeight: .infinity)
        }
    }

    private var powerCard: some View {
        Panel("Power & Thermal", trailing: { cardActions(.power) }) {
            ValueUnit(value: String(format: "%.1f", m.power.socWatts ?? m.power.battery.systemPowerIn ?? 0), unit: "W chip", size: 28)
            HStack(spacing: 14) {
                StatCell(label: "CPU", value: String(format: "%.1f", m.power.cpuWatts ?? 0), unit: "W", size: 16)
                StatCell(label: "GPU", value: String(format: "%.1f", m.power.gpuWatts ?? 0), unit: "W", size: 16)
                StatCell(label: "Hottest", value: m.cpuTemp.map { String(format: "%.0f", $0) } ?? "--", unit: "°C", size: 16)
            }
            Spacer(minLength: 0)
            HStack {
                Text("Thermal state").font(Fonts.small).foregroundStyle(T.inkSoft)
                Spacer()
                Tag(text: thermalTitle(m.power.thermal), tone: m.power.thermal == .nominal ? .good : (m.power.thermal == .fair ? .warn : .bad))
            }
        }
    }

    private func cardActions(_ page: Page) -> some View {
        SquareButton(systemName: "arrow.up.right", help: "Open \(page.title)") { router.page = page }
    }
}

func thermalTitle(_ s: ProcessInfo.ThermalState) -> String { tr(rawThermalTitle(s)) }

func rawThermalTitle(_ s: ProcessInfo.ThermalState) -> String {
    switch s {
    case .nominal: "Nominal"
    case .fair: "Slightly warm"
    case .serious: "Slowed to cool"
    case .critical: "Throttled hard"
    @unknown default: "Unknown"
    }
}

func timeAxis(seconds: Double) -> [String] {
    let steps = 4
    return (0...steps).map { i in
        let s = seconds * Double(steps - i) / Double(steps)
        if s == 0 { return tr("now") }
        return s >= 60 ? String(format: "-%.0fm", s / 60) : String(format: "-%.0fs", s)
    }
}

enum TopMetric { case cpu, memory, disk, energy }

struct TopAppsPanel: View {
    var title: String
    var metric: TopMetric
    var limit = 6
    @State private var m = Monitor.shared
    @State private var router = Router.shared
    @Environment(\.colorful) private var colorful

    var body: some View {
        let groups = m.appGroups.sorted { value($0) > value($1) }.prefix(limit)
        let top = max(groups.first.map(value) ?? 1, 0.0001)
        Panel(title, trailing: {
            SquareButton(systemName: "list.bullet", help: "Show Processes") { router.page = .processes }
        }) {
            VStack(spacing: 4) {
                ForEach(Array(groups), id: \.id) { g in
                    HStack(spacing: 10) {
                        AppIcon(path: g.bundlePath ?? g.processes.first?.path, size: 22)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(g.name).font(Fonts.body).lineLimit(1)
                                if g.processes.count > 1 {
                                    Text("\(g.processes.count)").font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                                }
                                Spacer()
                                Text(label(g)).font(Fonts.mono).foregroundStyle(T.ink)
                            }
                            GeometryReader { geo in
                                Capsule().fill(T.inkGhost.opacity(0.5))
                                    .overlay(alignment: .leading) {
                                        Capsule().fill(tint).frame(width: max(3, geo.size.width * value(g) / top))
                                    }
                            }
                            .frame(height: 4)
                        }
                    }
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if let pid = g.processes.max(by: { $0.memory < $1.memory })?.pid { router.showProcess(pid) }
                    }
                }
            }
        }
    }

    private var tint: Color {
        switch metric {
        case .cpu: Measure.cpu.accentTint(colorful)
        case .memory: Measure.memory.tint(colorful)
        case .disk: Measure.disk.tint(colorful)
        case .energy: Measure.power.tint(colorful)
        }
    }

    private func value(_ g: AppGroup) -> Double {
        switch metric {
        case .cpu: g.cpu
        case .memory: g.memory
        case .disk: g.diskRate
        case .energy: g.watts
        }
    }

    private func label(_ g: AppGroup) -> String {
        switch metric {
        case .cpu: String(format: "%.1f%%", g.cpu * 100)
        case .memory: Fmt.mem(g.memory)
        case .disk: Fmt.rate(g.diskRate)
        case .energy: String(format: "%.2f W", g.watts)
        }
    }
}

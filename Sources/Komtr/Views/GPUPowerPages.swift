import SwiftUI

struct GPUPage: View {
    @State private var m = Monitor.shared
    @State private var hw: HardwareInfo?
    @Environment(\.colorful) private var colorful

    var body: some View {
        let tint = Measure.gpu.tint(colorful)
        PageScroll {
            if !m.gpu.available {
                EmptyState(systemName: "cube.transparent", title: "No GPU to Show", detail: "This computer reports no graphics processor's use.")
            } else {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        MonoLabel("Graphics in use", color: T.inkSoft)
                        BigValue(main: "\(Int(m.gpu.device * 100))", tail: "%", size: 72)
                        Text(trf("%@ / %@ GPU cores", m.gpu.name, m.gpu.cores)).font(Fonts.mono).foregroundStyle(T.inkFaint)
                    }
                    Spacer()
                    ZStack {
                        TickRing(fraction: m.gpu.device, color: tint)
                        VStack(spacing: 0) {
                            Text(Fmt.percent(m.gpu.renderer)).font(Fonts.number(20))
                            Text("Renderer").font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                        }
                    }
                    .frame(width: 130, height: 130)
                }
                Panel("Utilization over time") {
                    BarHistory(values: m.gpuHistory.padded(), maxValue: 1, color: tint, barWidth: 3)
                        .frame(height: 180)
                }
                EqualHeightRow {
                    Panel("Engines") {
                        VStack(spacing: 14) {
                            engine("Device", m.gpu.device, tint)
                            engine("Renderer", m.gpu.renderer, tint)
                            engine("Tiler", m.gpu.tiler, tint)
                        }
                    }
                    Panel("Memory and power") {
                        HStack {
                            StatCell(label: "Memory allocated", value: Fmt.memParts(m.gpu.memoryInUse).0, unit: Fmt.memParts(m.gpu.memoryInUse).1)
                            StatCell(label: "GPU power", value: String(format: "%.2f", m.power.gpuWatts ?? 0), unit: "W")
                        }
                        Text("Apple silicon shares unified memory between the CPU and the GPU.")
                            .font(Fonts.small).foregroundStyle(T.inkFaint)
                    }
                }
                if let hw, !hw.displays.isEmpty {
                    Panel("Displays", subtitle: trf("%@ connected", hw.displays.count)) {
                        HStack(spacing: 12) {
                            ForEach(hw.displays) { d in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Image(systemName: "display")
                                        Text(d.name).font(Fonts.bodyMedium)
                                        if d.isMain { Tag(text: "MAIN", tone: .dark) }
                                    }
                                    Text(d.resolution).font(Fonts.mono).foregroundStyle(T.inkSoft)
                                    if !d.refresh.isEmpty { Text(d.refresh).font(Fonts.monoSmall).foregroundStyle(T.inkFaint) }
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.raised))
                            }
                        }
                    }
                }
            }
        }
        .task { hw = await Task.detached { HardwareCache.shared.info }.value }
    }

    private func engine(_ name: String, _ v: Double, _ tint: Color) -> some View {
        HStack(spacing: 12) {
            Text(tr(name)).font(Fonts.small).foregroundStyle(T.inkSoft).frame(width: 70, alignment: .leading)
            TickMeter(fraction: v, ticks: 40, color: tint, height: 14)
            Text(Fmt.percent(v)).font(Fonts.mono).frame(width: 44, alignment: .trailing)
        }
    }
}

final class HardwareCache {
    static let shared = HardwareCache()
    lazy var info: HardwareInfo = HardwareInfo.load()
}

struct PowerPage: View {
    @State private var m = Monitor.shared
    @State private var assertions: [PowerAssertion] = []
    @Environment(\.colorful) private var colorful

    var body: some View {
        let p = m.power
        let tint = Measure.power.tint(colorful)
        PageScroll {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel("Chip power draw", color: T.inkSoft)
                    BigValue(main: String(format: "%.1f", p.socWatts ?? 0), tail: " W", size: 72)
                    Text("CPU, GPU, Neural Engine and memory, measured by the chip").font(Fonts.mono).foregroundStyle(T.inkFaint)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Tag(text: thermalTitle(p.thermal).uppercased(), tone: p.thermal == .nominal ? .good : .warn)
                    if let t = m.cpuTemp { Text(trf("Hottest sensor %@C", Fmt.temp(t))).font(Fonts.mono).foregroundStyle(T.inkFaint) }
                }
            }
            .padding(.vertical, 6)

            Panel("Power by component") {
                let total = max(p.socWatts ?? 0, 0.01)
                StackBar(segments: [
                    StackSegment(label: "CPU", value: p.cpuWatts ?? 0, color: T.primary),
                    StackSegment(label: "GPU", value: p.gpuWatts ?? 0, color: tint),
                    StackSegment(label: "Neural Engine", value: p.aneWatts ?? 0, color: T.inkFaint),
                    StackSegment(label: "Memory", value: p.dramWatts ?? 0, color: tint, hatched: true),
                ], total: total, height: 30)
                HStack {
                    StatCell(label: "CPU", value: String(format: "%.2f", p.cpuWatts ?? 0), unit: "W", size: 20)
                    StatCell(label: "GPU", value: String(format: "%.2f", p.gpuWatts ?? 0), unit: "W", size: 20)
                    StatCell(label: "Neural Engine", value: String(format: "%.2f", p.aneWatts ?? 0), unit: "W", size: 20)
                    StatCell(label: "Memory", value: String(format: "%.2f", p.dramWatts ?? 0), unit: "W", size: 20)
                }
                AreaChart(values: m.powerHistory.padded(), color: tint, format: { String(format: "%.2f W", $0) })
                    .frame(height: 140)
            }

            EqualHeightRow {
                batteryPanel
                Panel("Keeping awake", subtitle: assertions.isEmpty ? "Nothing keeps the Mac from sleeping." : trf("%@ processes", Set(assertions.map(\.pid)).count)) {
                    VStack(spacing: 2) {
                        ForEach(assertions) { a in
                            HStack(spacing: 10) {
                                AppIcon(path: ProcessSampler.bundlePath(ProcessSampler.path(a.pid)) ?? ProcessSampler.path(a.pid), size: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(a.process).font(Fonts.body)
                                    Text(a.name).font(Fonts.monoSmall).foregroundStyle(T.inkFaint).lineLimit(1)
                                }
                                Spacer()
                                Tag(text: a.keepsDisplayAwake ? "DISPLAY" : "SYSTEM", tone: a.keepsDisplayAwake ? .warn : .neutral)
                                Text(a.duration).font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                            }
                            .padding(.horizontal, 8).frame(minHeight: 38).hoverRow()
                        }
                    }
                }
            }

            BluetoothPanel()
            EqualHeightRow {
                TopAppsPanel(title: "Energy by App", metric: .energy, limit: 8)
                TemperaturePanel(limit: 12)
            }
        }
        .task {
            while !Task.isCancelled {
                assertions = await Task.detached { AssertionReader.read() }.value
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    @ViewBuilder
    private var batteryPanel: some View {
        let b = m.power.battery
        if b.installed {
            Panel("Battery", subtitle: b.isCharging ? "Charging" : (b.externalConnected ? "On power adapter" : "On battery")) {
                HStack(alignment: .bottom) {
                    BigValue(main: "\(Int(b.percent * 100))", tail: "%", size: 48)
                    Spacer()
                    if let t = b.timeRemaining {
                        VStack(alignment: .trailing) {
                            Text(b.isCharging ? "Until full" : "Remaining").font(Fonts.small).foregroundStyle(T.inkSoft)
                            Text(Fmt.duration(Double(t) * 60)).font(Fonts.number(18))
                        }
                    }
                }
                TickMeter(fraction: b.percent, ticks: 50, color: b.percent < 0.2 ? T.danger : Measure.power.accentTint(colorful), height: 18)
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 12) {
                    GridRow {
                        StatCell(label: "Health", value: "\(Int(b.health * 100))", unit: "%", size: 18)
                        StatCell(label: "Cycles", value: "\(b.cycleCount)", size: 18)
                    }
                    GridRow {
                        StatCell(label: "Capacity", value: "\(b.maxCapacity)", unit: "mAh", note: trf("design %@ mAh", b.designCapacity), size: 18)
                        StatCell(label: "Temperature", value: String(format: "%.1f", b.temperature), unit: "°C", size: 18)
                    }
                    GridRow {
                        StatCell(label: "Battery flow", value: String(format: "%.1f", b.batteryWatts), unit: "W", size: 18)
                        StatCell(label: "Adapter", value: b.adapterWatts.map { "\($0)" } ?? "-", unit: "W", size: 18)
                    }
                }
            }
        } else {
            Panel("Power source", subtitle: "This Mac has no battery") {
                HStack(spacing: 14) {
                    Image(systemName: "powerplug").font(.system(size: 28, weight: .light))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Power adapter").font(Fonts.bodyMedium)
                        Text(b.adapterWatts.map { trf("Rated %@ W", $0) } ?? "Plugged in").font(Fonts.mono).foregroundStyle(T.inkFaint)
                    }
                }
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 12) {
                    GridRow {
                        StatCell(label: "Chip now", value: String(format: "%.1f", m.power.socWatts ?? 0), unit: "W", size: 18)
                        StatCell(label: "Peak, last minutes", value: String(format: "%.1f", m.powerHistory.max), unit: "W", size: 18)
                    }
                    GridRow {
                        StatCell(label: "Average", value: String(format: "%.1f", m.powerHistory.average), unit: "W", size: 18)
                        StatCell(label: "Thermal", value: thermalTitle(m.power.thermal), size: 18)
                    }
                }
            }
        }
    }
}

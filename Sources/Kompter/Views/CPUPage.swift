import SwiftUI

struct CPUPage: View {
    @State private var m = Monitor.shared
    @Environment(\.colorful) private var colorful
    private let hw = HardwareInfo()

    var body: some View {
        let tint = Measure.cpu.accentTint(colorful)
        PageScroll {
            HStack(alignment: .bottom, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel("Processor load", color: T.inkSoft)
                    BigValue(main: "\(Int(m.cpu.total * 100))", tail: "%", size: 72)
                    Text("\(hw.chip) / \(hw.performanceCores) performance + \(hw.efficiencyCores) efficiency cores")
                        .font(Fonts.mono).foregroundStyle(T.inkFaint)
                }
                Spacer()
                HStack(spacing: 0) {
                    statBlock("User", Fmt.percent(m.cpu.user), T.ink)
                    statBlock("System", Fmt.percent(m.cpu.system), tint)
                    statBlock("Idle", Fmt.percent(max(0, 1 - m.cpu.total)), T.inkFaint)
                }
            }
            .padding(.vertical, 6)

            Panel("Load over time", subtitle: "User and system share of all cores") {
                ZStack {
                    AreaChart(values: m.cpuHistory.padded(), maxValue: 1, color: T.ink, fillOpacity: 0.08)
                    AreaChart(values: m.systemHistory.padded(), maxValue: 1, color: tint, fillOpacity: 0.12, showGrid: false)
                        .allowsHitTesting(false)
                }
                .frame(height: 180)
                HStack(spacing: 16) {
                    LegendDot(color: T.ink, text: "Total")
                    LegendDot(color: tint, text: "System")
                    Spacer()
                    ForEach(timeAxis(seconds: Double(m.cpuHistory.capacity) * AppSettings.shared.interval), id: \.self) {
                        Text($0).font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                    }
                }
            }

            HStack(alignment: .top, spacing: 14) {
                Panel("Cores", subtitle: "E = efficiency, P = performance") {
                    CoreBars(values: m.cpu.perCore, kinds: m.cpu.kinds, color: tint)
                        .frame(height: 150)
                }
                Panel("Core heatmap", subtitle: "Each row is a core, newest on the right") {
                    DotMatrix(rows: m.coreHistory.map { $0.padded() }, color: tint, gap: 3)
                        .frame(height: 150)
                }
            }

            HStack(alignment: .top, spacing: 14) {
                Panel("Load average") {
                    HStack {
                        StatCell(label: "1 minute", value: String(format: "%.2f", m.loadAverage[0]), size: 22)
                        StatCell(label: "5 minutes", value: String(format: "%.2f", m.loadAverage[1]), size: 22)
                        StatCell(label: "15 minutes", value: String(format: "%.2f", m.loadAverage[2]), size: 22)
                    }
                    Divider().overlay(T.lineSoft)
                    HStack {
                        StatCell(label: "Processes", value: "\(m.processes.count)", size: 22)
                        StatCell(label: "Threads", value: Fmt.number(m.threadCount), size: 22)
                        StatCell(label: "Uptime", value: Fmt.duration(m.uptime), size: 22)
                    }
                }
                TemperaturePanel()
            }

            TopAppsPanel(title: "CPU by App", metric: .cpu, limit: 10)
        }
    }

    private func statBlock(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Rectangle().fill(color).frame(width: 2, height: 12)
                Text(label).font(Fonts.small).foregroundStyle(T.inkSoft)
            }
            Text(value).font(Fonts.number(22))
        }
        .padding(.horizontal, 16)
        .overlay(alignment: .leading) { Rectangle().fill(T.line).frame(width: 1) }
    }
}

struct TemperaturePanel: View {
    @State private var m = Monitor.shared
    @Environment(\.colorful) private var colorful
    var limit = 8

    var body: some View {
        Panel("Temperatures", subtitle: "Hottest \(m.cpuTemp.map(Fmt.temp) ?? "--")", trailing: {
            Tag(text: thermalTitle(m.power.thermal), tone: m.power.thermal == .nominal ? .good : .warn)
        }) {
            if m.sensors.isEmpty {
                EmptyState(systemName: "thermometer", title: "Measuring", detail: "Reading the sensors of this Mac.")
            } else {
                let sensors = Array(m.sensors.sorted { $0.celsius > $1.celsius }.prefix(limit))
                VStack(spacing: 7) {
                    ForEach(sensors) { s in
                        HStack(spacing: 10) {
                            Text(s.name).font(Fonts.small).foregroundStyle(T.inkSoft).frame(width: 150, alignment: .leading).lineLimit(1)
                            TickMeter(fraction: s.celsius / 110, ticks: 30, color: heat(s.celsius), height: 12)
                            Text(Fmt.temp(s.celsius)).font(Fonts.mono).frame(width: 36, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }

    private func heat(_ c: Double) -> Color {
        if !colorful { return c > 85 ? T.danger : T.ink }
        if c > 85 { return T.danger }
        if c > 65 { return T.warn }
        return Measure.temperature.hue.opacity(0.8)
    }
}

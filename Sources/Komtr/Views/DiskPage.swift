import SwiftUI

struct DiskPage: View {
    @State private var m = Monitor.shared
    @State private var router = Router.shared
    @Environment(\.colorful) private var colorful

    var body: some View {
        let tint = Measure.disk.tint(colorful)
        PageScroll {
            if let root = m.disk.root {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        MonoLabel(trf("Free on %@", root.name), color: T.inkSoft)
                        BigValue(main: Fmt.bytesParts(root.available).0, tail: " " + Fmt.bytesParts(root.available).1, size: 72)
                        Text(trf("%@ used of %@ / %@", Fmt.bytes(root.used), Fmt.bytes(root.total), root.format))
                            .font(Fonts.mono).foregroundStyle(T.inkFaint)
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        PillButton(title: "Storage Map", systemName: "circle.hexagongrid") { router.page = .storage }
                        PillButton(title: "Cleanup", systemName: "sparkles", prominent: true) { router.page = .cleanup }
                    }
                }
                .padding(.vertical, 6)
                TickMeter(fraction: root.usedFraction, ticks: 120, color: tint, height: 30)
            }

            Panel("Disk activity", subtitle: "Reading above, writing below") {
                HStack(spacing: 32) {
                    stat("Reading", m.disk.readRate, T.primary)
                    stat("Writing", m.disk.writeRate, T.inkFaint)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("Since startup").font(Fonts.small).foregroundStyle(T.inkSoft)
                        Text(trf("%@ read / %@ written", Fmt.bytes(m.disk.totalRead), Fmt.bytes(m.disk.totalWritten)))
                            .font(Fonts.mono).foregroundStyle(T.ink)
                    }
                }
                MirrorBars(up: m.readHistory.padded(), down: m.writeHistory.padded(), upColor: tint, downColor: T.inkFaint)
                    .frame(height: 160)
            }

            EqualHeightRow {
                Panel("Volumes", subtitle: trf("%@ mounted", m.disk.volumes.count)) {
                    VStack(spacing: 12) {
                        ForEach(m.disk.volumes) { v in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 10) {
                                    Image(systemName: v.isInternal ? "internaldrive" : "externaldrive")
                                        .font(.system(size: 15)).frame(width: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(v.name).font(Fonts.bodyMedium)
                                        Text("\(v.path) / \(v.format)").font(Fonts.monoSmall).foregroundStyle(T.inkFaint).lineLimit(1)
                                    }
                                    Spacer()
                                    Text(trf("%@ free", Fmt.bytes(v.available))).font(Fonts.mono)
                                    Menu {
                                        Button("Show in Finder") { revealInFinder(v.path) }
                                        Button("Copy Path") { copyToPasteboard(v.path) }
                                    } label: { Image(systemName: "ellipsis") }
                                        .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 24)
                                }
                                TickMeter(fraction: v.usedFraction, ticks: 60, color: tint, height: 12)
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.raised))
                        }
                    }
                }
                TopProcessesPanel(title: "Reading and Writing the Most", value: { $0.readRate + $0.writeRate },
                                  label: { "\(Fmt.rate($0.readRate)) / \(Fmt.rate($0.writeRate))" })
            }
        }
    }

    private func stat(_ label: String, _ rate: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Rectangle().fill(color).frame(width: 2, height: 12)
                Text(tr(label)).font(Fonts.small).foregroundStyle(T.inkSoft)
            }
            ValueUnit(value: Fmt.rateParts(rate).0, unit: Fmt.rateParts(rate).1, size: 26)
        }
    }
}

struct TopProcessesPanel: View {
    var title: String
    var value: (ProcInfo) -> Double
    var label: (ProcInfo) -> String
    var limit = 8
    @State private var m = Monitor.shared
    @State private var router = Router.shared

    var body: some View {
        let procs = m.processes.filter { value($0) > 0 }.sorted { value($0) > value($1) }.prefix(limit)
        Panel(title) {
            if procs.isEmpty {
                EmptyState(systemName: "moon.zzz", title: "Nothing right now", detail: "No process is busy here at the moment.")
            } else {
                VStack(spacing: 2) {
                    ForEach(Array(procs)) { p in
                        HStack(spacing: 10) {
                            AppIcon(path: p.appPath ?? p.path, size: 20)
                            Text(p.name).font(Fonts.body).lineLimit(1)
                            Text("\(p.pid)").font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                            Spacer()
                            Text(label(p)).font(Fonts.mono)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 32)
                        .hoverRow()
                        .contentShape(Rectangle())
                        .onTapGesture { router.showProcess(p.pid) }
                    }
                }
            }
        }
    }
}

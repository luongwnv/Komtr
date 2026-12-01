import SwiftUI

@Observable
final class NetworkDetail {
    var connections: [Connection] = []
    var rates: [ProcNetRate] = []
    var loading = true
    @ObservationIgnored private let reader = NetTopReader()
    @ObservationIgnored private var task: Task<Void, Never>?

    func start() {
        task?.cancel()
        task = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let conns = ConnectionReader.read()
                let rates = self.reader.sample()
                await MainActor.run {
                    self.connections = conns
                    self.rates = rates
                    self.loading = false
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func stop() { task?.cancel() }
}

struct NetworkPage: View {
    @State private var m = Monitor.shared
    @State private var detail = NetworkDetail()
    @State private var router = Router.shared
    @State private var showOther = false
    @State private var connFilter = 0
    @State private var query = ""
    @Environment(\.colorful) private var colorful
    private let s = AppSettings.shared

    var body: some View {
        let tint = Measure.network.tint(colorful)
        let down = s.rateParts(m.net.inRate), up = s.rateParts(m.net.outRate)
        PageScroll {
            HStack(alignment: .bottom, spacing: 40) {
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel("Download", color: T.inkSoft)
                    BigValue(main: down.0, tail: " " + down.1, size: 64)
                }
                VStack(alignment: .leading, spacing: 6) {
                    MonoLabel("Upload", color: T.inkSoft)
                    BigValue(main: up.0, tail: " " + up.1, size: 64)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    if let l = m.net.latency { Tag(text: String(format: "LATENCY %.0f MS", l), tone: l < 80 ? .good : .warn) }
                    Text(trf("%@ received / %@ sent", Fmt.bytes(Double(m.net.totalIn)), Fmt.bytes(Double(m.net.totalOut))))
                        .font(Fonts.mono).foregroundStyle(T.inkFaint)
                }
            }
            .padding(.vertical, 6)

            Panel("Network activity", subtitle: "Received above, sent below") {
                MirrorBars(up: m.inHistory.padded(), down: m.outHistory.padded(), upColor: tint, downColor: T.inkFaint, format: { s.rate($0) })
                    .frame(height: 170)
            }

            EqualHeightRow {
                interfaces
                Panel("Using the most network") {
                    let rows = detail.rates.filter { $0.inRate + $0.outRate > 0 }.sorted { $0.inRate + $0.outRate > $1.inRate + $1.outRate }.prefix(9)
                    if rows.isEmpty {
                        EmptyState(systemName: "wifi", title: detail.loading ? "Measuring" : "Nothing right now",
                                   detail: detail.loading ? "" : "No process sends or receives right now.")
                    } else {
                        VStack(spacing: 2) {
                            ForEach(Array(rows)) { r in
                                HStack(spacing: 10) {
                                    AppIcon(path: ProcessSampler.bundlePath(ProcessSampler.path(r.pid)) ?? ProcessSampler.path(r.pid), size: 20)
                                    Text(r.name).font(Fonts.body).lineLimit(1)
                                    Spacer()
                                    Text("↓ " + s.rate(r.inRate)).font(Fonts.mono)
                                    Text("↑ " + s.rate(r.outRate)).font(Fonts.mono).foregroundStyle(T.inkSoft)
                                }
                                .padding(.horizontal, 8).frame(height: 32).hoverRow()
                                .contentShape(Rectangle())
                                .onTapGesture { router.showProcess(r.pid) }
                            }
                        }
                    }
                }
            }

            connections
        }
        .onAppear { detail.start() }
        .onDisappear { detail.stop() }
    }

    private var interfaces: some View {
        let active = m.net.interfaces.filter { $0.isActive && !$0.isLoopback && !$0.bsdName.hasPrefix("utun") && !$0.bsdName.hasPrefix("awdl") && !$0.bsdName.hasPrefix("llw") && !$0.bsdName.hasPrefix("anpi") }
        let other = m.net.interfaces.filter { !active.contains($0) }
        return Panel("Interfaces", subtitle: trf("%@ active", active.count)) {
            VStack(spacing: 10) {
                ForEach(active) { i in interfaceCard(i) }
                Button { withAnimation { showOther.toggle() } } label: {
                    HStack {
                        Text(showOther ? "Hide other interfaces" : trf("Other interfaces (%@)", other.count)).font(Fonts.small)
                        Image(systemName: showOther ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(T.inkSoft)
                }
                .buttonStyle(.plain)
                if showOther {
                    ForEach(other) { i in
                        HStack {
                            Text(i.displayName).font(Fonts.small)
                            Spacer()
                            Text(i.isUp ? "Up" : "Down").font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                            Text(Fmt.bytes(Double(i.inBytes + i.outBytes))).font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                        }
                    }
                }
            }
        }
    }

    private func interfaceCard(_ i: InterfaceInfo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: i.kind == "Wi-Fi" ? "wifi" : (i.kind == "Ethernet" ? "cable.connector" : "network"))
                    .font(.system(size: 14)).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(i.displayName).font(Fonts.bodyMedium)
                    Text(i.bsdName).font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                }
                Spacer()
                Tag(text: "CONNECTED", tone: .good)
            }
            HStack(spacing: 18) {
                StatCell(label: "Download", value: s.rateParts(i.inRate).0, unit: s.rateParts(i.inRate).1, size: 16)
                StatCell(label: "Upload", value: s.rateParts(i.outRate).0, unit: s.rateParts(i.outRate).1, size: 16)
            }
            VStack(spacing: 0) {
                if let v4 = i.ipv4.first { KeyValueRow(key: "IPv4", value: v4) }
                if let v6 = i.ipv6.first(where: { !$0.hasPrefix("fe80") }) ?? i.ipv6.first { KeyValueRow(key: "IPv6", value: v6) }
                if let mac = i.mac { KeyValueRow(key: "Hardware address", value: mac) }
                KeyValueRow(key: "MTU", value: "\(i.mtu)")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.raised))
        .contextMenu {
            if let v4 = i.ipv4.first { Button("Copy Address") { copyToPasteboard(v4) } }
        }
    }

    private var connections: some View {
        let all = detail.connections
        let filtered = all.filter { c in
            switch connFilter {
            case 1: return c.isListening
            case 2: return c.state == "ESTABLISHED"
            default: return true
            }
        }.filter { c in
            query.isEmpty || c.command.localizedCaseInsensitiveContains(query) || c.local.contains(query) || c.remote.contains(query) || "\(c.pid)" == query
        }
        return Panel("Connections", subtitle: trf("%@ listening / %@ established", all.filter(\.isListening).count, all.filter { $0.state == "ESTABLISHED" }.count), trailing: {
            HStack(spacing: 8) {
                PillPicker(selection: $connFilter, options: [(0, "All"), (1, "Listening"), (2, "Established")], compact: true)
                SearchField(text: $query, prompt: "Search connections").frame(width: 200)
            }
        }) {
            VStack(spacing: 0) {
                HStack {
                    MonoLabel("Process").frame(width: 190, alignment: .leading)
                    MonoLabel("Protocol").frame(width: 70, alignment: .leading)
                    MonoLabel("Local").frame(maxWidth: .infinity, alignment: .leading)
                    MonoLabel("Remote").frame(maxWidth: .infinity, alignment: .leading)
                    MonoLabel("State").frame(width: 110, alignment: .leading)
                }
                .padding(.horizontal, 10).padding(.bottom, 6)
                if filtered.isEmpty {
                    EmptyState(systemName: "point.3.connected.trianglepath.dotted", title: detail.loading ? "Reading connections" : "No Connections")
                }
                LazyVStack(spacing: 0) {
                    ForEach(filtered.prefix(400)) { c in
                        HStack {
                            HStack(spacing: 8) {
                                AppIcon(path: ProcessSampler.bundlePath(ProcessSampler.path(c.pid)) ?? ProcessSampler.path(c.pid), size: 16)
                                Text(c.command).font(Fonts.small).lineLimit(1)
                            }
                            .frame(width: 190, alignment: .leading)
                            Text(c.proto).font(Fonts.mono).frame(width: 70, alignment: .leading)
                            Text(c.local).font(Fonts.mono).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                            Text(c.remote.isEmpty ? "-" : c.remote).font(Fonts.mono).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                            Tag(text: c.state.isEmpty ? (c.isListening ? "OPEN" : "-") : c.state,
                                tone: c.state == "ESTABLISHED" ? .good : (c.isListening ? .dark : .neutral))
                                .frame(width: 110, alignment: .leading)
                        }
                        .padding(.horizontal, 10).frame(height: 30).hoverRow()
                        .contextMenu {
                            Button("Show in Processes") { router.showProcess(c.pid) }
                            if !c.remote.isEmpty { Button("Copy Remote Address") { copyToPasteboard(c.remote) } }
                            Button("Copy Local Address") { copyToPasteboard(c.local) }
                        }
                    }
                }
            }
        }
    }
}

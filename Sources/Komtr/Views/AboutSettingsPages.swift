import SwiftUI

struct AboutPage: View {
    @State private var hw: HardwareInfo?
    @State private var m = Monitor.shared

    var body: some View {
        PageScroll {
            if let hw {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        MonoLabel("About this Mac", color: T.inkSoft)
                        Text(hw.modelName).font(.system(size: 52, weight: .light))
                        Text(trf("%@ / %@ unified memory / %@ %@", hw.chip, Fmt.mem(hw.memory, decimals: 0), hw.osName, hw.osVersion))
                            .font(Fonts.mono).foregroundStyle(T.inkFaint)
                    }
                    Spacer()
                    Image(nsImage: MachineBadge.icon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 180, height: 140)
                }
                .padding(.vertical, 6)

                Panel(padding: 0) {
                    Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                        GridRow {
                            cell("Chip", hw.chip)
                            cell("CPU cores", "\(hw.performanceCores + hw.efficiencyCores)", note: "\(hw.performanceCores)P + \(hw.efficiencyCores)E")
                            cell("GPU cores", "\(hw.gpuCores)")
                            cell("Memory", Fmt.mem(hw.memory, decimals: 0))
                        }
                        GridRow {
                            cell("macOS", hw.osVersion, note: hw.osName)
                            cell("Kernel", hw.kernel)
                            cell("Uptime", Fmt.duration(m.uptime))
                            cell("Architecture", hw.architecture)
                        }
                    }
                }

                EqualHeightRow {
                    Panel("Hardware") {
                        VStack(spacing: 0) {
                            KeyValueRow(key: "Computer name", value: hw.computerName, mono: false)
                            KeyValueRow(key: "Model identifier", value: hw.modelIdentifier)
                            KeyValueRow(key: "Serial number", value: hw.serial)
                            KeyValueRow(key: "Logical processors", value: "\(hw.logicalCores)")
                            if let root = m.disk.root {
                                KeyValueRow(key: "Startup disk", value: "\(root.name) / \(Fmt.bytes(root.total))", mono: false)
                            }
                        }
                    }
                    Panel("Displays", trailing: { Tag(text: trf("%@ CONNECTED", hw.displays.count)) }) {
                        VStack(spacing: 0) {
                            ForEach(hw.displays) { d in
                                KeyValueRow(key: d.name + (d.isMain ? " (main)" : ""), value: d.resolution + (d.refresh.isEmpty ? "" : " @ " + d.refresh))
                            }
                        }
                    }
                }
                BluetoothPanel()
            } else {
                EmptyState(systemName: "desktopcomputer", title: "Reading this Mac")
            }
        }
        .task { hw = await Task.detached { HardwareCache.shared.info }.value }
    }

    private func cell(_ label: String, _ value: String, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr(label)).font(Fonts.small).foregroundStyle(T.inkSoft)
            Text(value).font(.system(size: 22, weight: .light)).lineLimit(1).minimumScaleFactor(0.6)
            Text(note ?? " ").font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .trailing) { Rectangle().fill(T.lineSoft).frame(width: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(T.lineSoft).frame(height: 1) }
    }
}

struct SettingsPage: View {
    @State private var s = AppSettings.shared
    @State private var loginItem = AppSettings.shared.openAtLogin

    var body: some View {
        PageScroll {
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 14) {
                    Panel("General") {
                        row("Update every", note: "How often Komtr measures the computer.") {
                            PillPicker(selection: $s.interval, options: [(0.5, "0.5s"), (1, "1s"), (2, "2s"), (5, "5s")], compact: true)
                        }
                        row("Appearance") {
                            PillPicker(selection: $s.appearance, options: Appearance.allCases.map { ($0, $0 == .system ? "Same as System" : $0.title) }, compact: true)
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Primary color").font(Fonts.body)
                                Text("The main color of graphs, gauges and meters.").font(Fonts.small).foregroundStyle(T.inkFaint)
                            }
                            HStack(spacing: 8) {
                                Button { s.primaryHex = 0 } label: {
                                    ZStack {
                                        Circle().fill(Color.white)
                                        Circle().trim(from: 0.25, to: 0.75).fill(Color(hex: 0x0B0B0D)).rotationEffect(.degrees(0))
                                        Circle().stroke(T.line, lineWidth: 1)
                                    }
                                    .frame(width: 22, height: 22)
                                    .overlay(Circle().stroke(T.ink, lineWidth: s.primaryHex == 0 ? 2 : 0).padding(-3))
                                }
                                .buttonStyle(.plain)
                                .help("Auto: black in light mode, white in dark mode")
                                ForEach(AppSettings.primaryPresets, id: \.1) { preset in
                                    Button { s.primaryHex = preset.1 } label: {
                                        Circle().fill(Color(hex: preset.1))
                                            .frame(width: 22, height: 22)
                                            .overlay(Circle().stroke(T.ink, lineWidth: s.primaryHex == preset.1 ? 2 : 0).padding(-3))
                                    }
                                    .buttonStyle(.plain)
                                    .help(preset.0)
                                }
                                ColorPicker("", selection: Binding(get: { T.primary }, set: { s.setPrimary($0) }), supportsOpacity: false)
                                    .labelsHidden()
                                    .help("Custom color")
                            }
                        }
                        .padding(.vertical, 4)
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Accent color").font(Fonts.body)
                            HStack(spacing: 8) {
                                ForEach(AppSettings.accentPresets, id: \.1) { preset in
                                    let on = s.accentHex == preset.1
                                    Button { s.accentHex = preset.1 } label: {
                                        Circle().fill(Color(hex: preset.1))
                                            .frame(width: 22, height: 22)
                                            .overlay(Circle().stroke(T.ink, lineWidth: on ? 2 : 0).padding(-3))
                                    }
                                    .buttonStyle(.plain)
                                    .help(preset.0)
                                }
                                ColorPicker("", selection: Binding(get: { s.accentColor }, set: { s.setAccent($0) }), supportsOpacity: false)
                                    .labelsHidden()
                                    .help("Custom color")
                            }
                        }
                        .padding(.vertical, 4)
                        row("Colorful", note: "Light the meters, graphs and gauges in each measure's color.") {
                            Toggle("", isOn: $s.colorful).toggleStyle(.switch).labelsHidden()
                        }
                        row("Language") {
                            DropdownPicker(selection: $s.language,
                                           options: AppSettings.languages.map { ($0.code, $0.code == "system" ? tr($0.name) : $0.name) },
                                           width: 190)
                        }
                        row("Network speeds in") {
                            PillPicker(selection: $s.networkInBits, options: [(false, "Bytes/s"), (true, "Bits/s")], compact: true)
                        }
                        row("Open at login", note: "Starts in the background, without opening its window.") {
                            Toggle("", isOn: $loginItem).toggleStyle(.switch).labelsHidden()
                                .onChange(of: loginItem) { _, v in s.openAtLogin = v; loginItem = s.openAtLogin }
                        }
                        row("Hide Dock icon when closed", note: "With items in the menu bar, closing the window takes Komtr out of the Dock.") {
                            Toggle("", isOn: $s.hideDockIconWhenClosed).toggleStyle(.switch).labelsHidden()
                        }
                    }
                    Panel("Permissions") {
                        row("Full Disk Access", note: "Lets Cleanup empty the Trash and Storage Map measure protected folders.") {
                            PillButton(title: "Open System Settings") {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                            }
                        }
                    }
                }
                VStack(spacing: 14) {
                    Panel("Menu Bar", subtitle: "Each measure is an item of its own.") {
                        ForEach(Measure.allCases.filter { $0 != .temperature || true }) { m in
                            let on = s.menuBarMeasures.contains(m)
                            HStack(spacing: 10) {
                                Circle().fill(m.hue).frame(width: 8, height: 8)
                                Text(m.title).font(Fonts.body)
                                Spacer()
                                if on, let idx = s.menuBarMeasures.firstIndex(of: m) {
                                    Button { move(m, -1) } label: { Image(systemName: "arrow.up") }.buttonStyle(.plain).disabled(idx == 0)
                                    Button { move(m, 1) } label: { Image(systemName: "arrow.down") }.buttonStyle(.plain).disabled(idx == s.menuBarMeasures.count - 1)
                                }
                                Toggle("", isOn: Binding(get: { on }, set: { v in
                                    if v { s.menuBarMeasures.append(m) } else { s.menuBarMeasures.removeAll { $0 == m } }
                                })).toggleStyle(.switch).labelsHidden().controlSize(.small)
                            }
                            .padding(.vertical, 3)
                        }
                        if s.menuBarMeasures.isEmpty {
                            Text("Turn on a measure to show it in the menu bar.").font(Fonts.small).foregroundStyle(T.inkFaint)
                        }
                        Divider().overlay(T.lineSoft)
                        row("Show names", note: "Name each measure above its value, as CPU or MEM.") {
                            Toggle("", isOn: $s.menuBarShowNames).toggleStyle(.switch).labelsHidden()
                        }
                        row("Style") {
                            PillPicker(selection: $s.menuBarStyle, options: MenuBarStyle.allCases.map { ($0, $0.title) }, compact: true)
                        }
                    }
                    Panel("About Komtr") {
                        HStack(spacing: 12) {
                            LogoMark().frame(width: 34, height: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Komtr 1.0").font(Fonts.bodyMedium)
                                Text("A native system monitor written in Swift.").font(Fonts.small).foregroundStyle(T.inkFaint)
                            }
                        }
                    }
                }
            }
        }
    }

    private func move(_ m: Measure, _ d: Int) {
        guard let i = s.menuBarMeasures.firstIndex(of: m) else { return }
        let j = i + d
        guard j >= 0, j < s.menuBarMeasures.count else { return }
        s.menuBarMeasures.swapAt(i, j)
    }

    private func row<C: View>(_ title: String, note: String? = nil, @ViewBuilder control: () -> C) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr(title)).font(Fonts.body)
                if let note { Text(tr(note)).font(Fonts.small).foregroundStyle(T.inkFaint).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer()
            control()
        }
        .padding(.vertical, 4)
    }
}

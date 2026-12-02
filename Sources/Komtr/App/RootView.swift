import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case overview, cpu, memory, disk, network, gpu, power, processes, apps, cleanup, storage, about, settings
    var id: String { rawValue }

    var title: String { tr(rawTitle) }

    var rawTitle: String {
        switch self {
        case .overview: "Overview"
        case .cpu: "CPU"
        case .memory: "Memory"
        case .disk: "Disk"
        case .network: "Network"
        case .gpu: "Graphics"
        case .power: "Power"
        case .processes: "Processes"
        case .apps: "Apps"
        case .cleanup: "Cleanup"
        case .storage: "Storage Map"
        case .about: "This Mac"
        case .settings: "Settings"
        }
    }

    var icon: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "network"
        case .gpu: "cube.transparent"
        case .power: "bolt"
        case .processes: "list.bullet.rectangle"
        case .apps: "square.stack.3d.up"
        case .cleanup: "sparkles"
        case .storage: "circle.hexagongrid"
        case .about: "desktopcomputer"
        case .settings: "gearshape"
        }
    }

    static let sections: [(String, [Page])] = [
        ("Monitor", [.overview, .cpu, .memory, .disk, .network, .gpu, .power]),
        ("Manage", [.processes, .apps, .cleanup, .storage]),
        ("System", [.about, .settings]),
    ]
}

@Observable
final class Router {
    static let shared = Router()
    var page: Page = .overview
    var processFocus: Int32?
    var processQuery: String = ""

    func showProcess(_ pid: Int32) {
        processFocus = pid
        page = .processes
    }
}

struct RootView: View {
    @State private var router = Router.shared
    @State private var settings = AppSettings.shared
    @State private var window = WindowState.shared
    @State private var toasts = ToastCenter.shared
    var actions: WindowActions

    private var margin: CGFloat { window.isFullScreen ? 0 : ChromeWindow.margin }
    private var corner: CGFloat { window.isFullScreen ? 0 : 24 }
    private let lightSize: CGFloat = 30

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                if settings.sidebarVisible {
                    Sidebar(router: router)
                        .frame(width: 232)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                ContentArea(router: router, showLightsSpace: !settings.sidebarVisible)
            }
            .background(T.canvas)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(T.line.opacity(0.7), lineWidth: 1))
            .padding(margin)

            TrafficLights(diameter: lightSize, active: window.isKey,
                          onClose: actions.close, onMinimize: actions.minimize, onZoom: actions.zoom)
                .offset(x: margin - TrafficLights.overhang(lightSize) + 6, y: margin - TrafficLights.overhang(lightSize) + 6)

            SquareButton(systemName: "sidebar.left", help: settings.sidebarVisible ? "Hide Sidebar" : "Show Sidebar", size: 28,
                         bare: true) {
                settings.sidebarVisible.toggle()
            }
            .offset(x: margin + 78, y: margin + 17.5)

            if let toast = toasts.current {
                ToastView(toast: toast)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 30)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Color.black.opacity(0.001))
        .id("\(settings.accentHex)-\(settings.primaryHex)-\(settings.language)")
        .environment(\.locale, L10n.locale)
        .tint(settings.accentColor)
        .scrollBounceBehavior(.basedOnSize)
        .environment(\.colorful, settings.colorful)
        .animation(.snappy(duration: 0.25), value: settings.sidebarVisible)
        .animation(.snappy(duration: 0.25), value: toasts.current)
    }
}

struct WindowActions {
    var close: () -> Void
    var minimize: () -> Void
    var zoom: (Bool) -> Void
}

struct Sidebar: View {
    @Bindable var router: Router
    @State private var monitor = Monitor.shared
    @State private var settings = AppSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
            .frame(height: 58)
            .padding(.horizontal, 14)
            .background(WindowDragArea())

            HStack(spacing: 10) {
                LogoMark().frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Komtr").font(.system(size: 15, weight: .semibold))
                    Text(Sys.computerName).font(Fonts.monoSmall).foregroundStyle(T.inkFaint).lineLimit(1)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 14)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Page.sections, id: \.0) { section in
                        MonoLabel(section.0)
                            .padding(.horizontal, 12)
                            .padding(.top, 14)
                            .padding(.bottom, 6)
                        ForEach(section.1) { page in
                            SidebarRow(page: page, selected: router.page == page, badge: badge(for: page)) {
                                router.page = page
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
            }

            Spacer(minLength: 8)
            StorageCard()
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
        }
        .background(T.sidebar)
        .overlay(alignment: .trailing) { Rectangle().fill(T.line.opacity(0.6)).frame(width: 1) }
    }

    private func badge(for page: Page) -> String? {
        switch page {
        case .cpu: Fmt.percent(monitor.cpu.total)
        case .memory: Fmt.percent(monitor.memory.usedFraction)
        case .disk: monitor.disk.root.map { Fmt.compactSize($0.available) }
        case .network: Fmt.compactSize(monitor.net.inRate + monitor.net.outRate) + "/s"
        case .gpu: Fmt.percent(monitor.gpu.device)
        case .power: monitor.power.socWatts.map { String(format: "%.1fW", $0) }
        case .processes: "\(monitor.processes.count)"
        default: nil
        }
    }
}

struct SidebarRow: View {
    var page: Page
    var selected: Bool
    var badge: String?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: page.icon)
                    .font(.system(size: 13, weight: .regular))
                    .frame(width: 18)
                    .foregroundStyle(selected ? T.ink : T.inkSoft)
                Text(page.title)
                    .font(selected ? Fonts.bodyMedium : Fonts.body)
                    .foregroundStyle(selected ? T.ink : T.inkSoft)
                Spacer(minLength: 4)
                if let badge {
                    Text(badge).font(Fonts.monoSmall).foregroundStyle(T.inkFaint).monospacedDigit()
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverRow(selected: selected)
        .shadow(color: selected ? .black.opacity(0.04) : .clear, radius: 2, y: 1)
    }
}

struct LogoMark: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let tile = Path(roundedRect: CGRect(x: 0, y: 0, width: w, height: w), cornerRadius: w * 0.24, style: .continuous)
            ctx.fill(tile, with: .color(T.raised))
            ctx.stroke(tile, with: .color(T.line), lineWidth: 1)
            let colors: [Color] = [T.ink, T.ink, T.ink, T.inkFaint, T.accent, T.inkGhost]
            let barW = w * 0.075, gap = w * 0.055
            let total = CGFloat(colors.count) * barW + CGFloat(colors.count - 1) * gap
            var x = (w - total) / 2
            for c in colors {
                ctx.fill(Path(roundedRect: CGRect(x: x, y: w * 0.3, width: barW, height: w * 0.4), cornerRadius: barW * 0.35), with: .color(c))
                x += barW + gap
            }
        }
    }
}

struct StorageCard: View {
    @State private var monitor = Monitor.shared
    @State private var router = Router.shared

    var body: some View {
        if let root = monitor.disk.root {
            Button { router.page = .storage } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        MonoLabel("Macintosh HD")
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(T.inkFaint)
                    }
                    ValueUnit(value: Fmt.bytesParts(root.available).0, unit: Fmt.bytesParts(root.available).1 + " free", size: 20)
                    TickMeter(fraction: root.usedFraction, ticks: 36, color: T.primary, height: 14)
                    Text(trf("%@ of %@ used", Fmt.bytes(root.used), Fmt.bytes(root.total)))
                        .font(Fonts.monoSmall).foregroundStyle(T.inkFaint)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(T.raised))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

struct ContentArea: View {
    @Bindable var router: Router
    var showLightsSpace: Bool
    @State private var settings = AppSettings.shared
    @State private var monitor = Monitor.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch router.page {
                case .overview: OverviewPage()
                case .cpu: CPUPage()
                case .memory: MemoryPage()
                case .disk: DiskPage()
                case .network: NetworkPage()
                case .gpu: GPUPage()
                case .power: PowerPage()
                case .processes: ProcessesPage()
                case .apps: AppsPage()
                case .cleanup: CleanupPage()
                case .storage: StorageMapPage()
                case .about: AboutPage()
                case .settings: SettingsPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(router.page)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            if showLightsSpace {
                Color.clear.frame(width: 86)
            }
            Text(router.page.title)
                .font(Fonts.title(26))
                .foregroundStyle(T.ink)
            if router.page == .overview {
                Rectangle().fill(T.line).frame(width: 1, height: 36).padding(.horizontal, 10)
                MachineBadge()
            }
            Spacer()
            CircleButton(systemName: settings.isDarkNow ? "sun.max" : "moon", help: "Switch Light or Dark") {
                settings.appearance = settings.isDarkNow ? .light : .dark
            }
            if [.overview, .cpu, .memory, .disk, .network, .gpu, .power, .processes].contains(router.page) {
                PillPicker(selection: $settings.interval, options: [(0.5, "0.5s"), (1, "1s"), (2, "2s"), (5, "5s")], compact: true)
                CircleButton(systemName: monitor.paused ? "play.fill" : "pause.fill",
                             help: monitor.paused ? "Resume Updates" : "Pause Updates") {
                    monitor.paused.toggle()
                }
            }
        }
        .padding(.leading, 28)
        .padding(.trailing, 22)
        .frame(height: 63)
        .background(WindowDragArea())
    }
}

struct PageScroll<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                content()
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
            .padding(.top, 2)
        }
        .scrollIndicators(.automatic)
        .scrollBounceBehavior(.basedOnSize)
    }
}

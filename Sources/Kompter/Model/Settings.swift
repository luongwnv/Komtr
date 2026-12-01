import Foundation
import Observation
import ServiceManagement

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum MenuBarStyle: String, CaseIterable, Identifiable {
    case value, graph, both
    var id: String { rawValue }
    var title: String {
        switch self {
        case .value: "Value"
        case .graph: "Graph"
        case .both: "Both"
        }
    }
}

@Observable
final class AppSettings {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    var interval: Double { didSet { d.set(interval, forKey: "interval"); Monitor.shared.start(interval: interval) } }
    var colorful: Bool { didSet { d.set(colorful, forKey: "colorful") } }
    var appearance: Appearance { didSet { d.set(appearance.rawValue, forKey: "appearance"); applyAppearance() } }
    var menuBarMeasures: [Measure] { didSet { d.set(menuBarMeasures.map(\.rawValue), forKey: "menuBarMeasures"); onMenuBarChange?() } }
    var menuBarShowNames: Bool { didSet { d.set(menuBarShowNames, forKey: "menuBarShowNames"); onMenuBarChange?() } }
    var menuBarStyle: MenuBarStyle { didSet { d.set(menuBarStyle.rawValue, forKey: "menuBarStyle"); onMenuBarChange?() } }
    var hideDockIconWhenClosed: Bool { didSet { d.set(hideDockIconWhenClosed, forKey: "hideDock") } }
    var networkInBits: Bool { didSet { d.set(networkInBits, forKey: "netBits") } }
    var scanWorktrees: Bool { didSet { d.set(scanWorktrees, forKey: "scanWorktrees") } }
    var sidebarVisible: Bool { didSet { d.set(sidebarVisible, forKey: "sidebar") } }

    @ObservationIgnored var onMenuBarChange: (() -> Void)?

    var openAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Login item change failed: \(error)")
            }
        }
    }

    init() {
        d.register(defaults: [
            "interval": 1.0, "colorful": false, "appearance": "system",
            "menuBarMeasures": ["cpu", "memory", "network"], "menuBarShowNames": true,
            "menuBarStyle": "value", "hideDock": true, "netBits": false, "scanWorktrees": false, "sidebar": true,
        ])
        interval = d.double(forKey: "interval")
        colorful = d.bool(forKey: "colorful")
        appearance = Appearance(rawValue: d.string(forKey: "appearance") ?? "") ?? .system
        menuBarMeasures = (d.stringArray(forKey: "menuBarMeasures") ?? []).compactMap(Measure.init(rawValue:))
        menuBarShowNames = d.bool(forKey: "menuBarShowNames")
        menuBarStyle = MenuBarStyle(rawValue: d.string(forKey: "menuBarStyle") ?? "") ?? .value
        hideDockIconWhenClosed = d.bool(forKey: "hideDock")
        networkInBits = d.bool(forKey: "netBits")
        scanWorktrees = d.bool(forKey: "scanWorktrees")
        sidebarVisible = d.bool(forKey: "sidebar")
    }

    func applyAppearance() {
        switch appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func rate(_ bytesPerSec: Double) -> String { Fmt.rate(bytesPerSec, bits: networkInBits) }
    func rateParts(_ bytesPerSec: Double) -> (String, String) { Fmt.rateParts(bytesPerSec, bits: networkInBits) }
}

import AppKit

import Foundation
import SwiftUI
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
    var accentHex: UInt32 { didSet { d.set(Int(accentHex), forKey: "accent") } }
    var primaryHex: UInt32 { didSet { d.set(Int(primaryHex), forKey: "primary") } }

    static let primaryPresets: [(String, UInt32)] = [
        ("Slate", 0x4A5568), ("Navy", 0x1F3A68), ("Blue", 0x2F6FD6), ("Plum", 0x6B3FA0),
        ("Wine", 0x8C2F4B), ("Brown", 0x7A4B2A), ("Forest", 0x2E6B45), ("Teal", 0x1F7A72),
    ]

    func setPrimary(_ color: Color) {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return }
        let hex = (UInt32(c.redComponent * 255) << 16) | (UInt32(c.greenComponent * 255) << 8) | UInt32(c.blueComponent * 255)
        primaryHex = hex == 0 ? 1 : hex
    }

    static let accentPresets: [(String, UInt32)] = [
        ("Green", 0x4CCB6E), ("Blue", 0x3E8BF0), ("Indigo", 0x5E5CE6), ("Purple", 0x8E6CF2),
        ("Pink", 0xE66AA6), ("Red", 0xEF4B4B), ("Orange", 0xF0873E), ("Yellow", 0xEDB93A),
        ("Teal", 0x2FB5A5), ("Graphite", 0x8A8A90),
    ]

    var accentColor: Color { Color(hex: accentHex) }
    var accentDeepColor: Color {
        let r = Double((accentHex >> 16) & 0xFF) / 255, g = Double((accentHex >> 8) & 0xFF) / 255, b = Double(accentHex & 0xFF) / 255
        return Color(.sRGB, red: r * 0.7, green: g * 0.7, blue: b * 0.7)
    }

    func setAccent(_ color: Color) {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return }
        accentHex = (UInt32(c.redComponent * 255) << 16) | (UInt32(c.greenComponent * 255) << 8) | UInt32(c.blueComponent * 255)
    }

    var isDarkNow: Bool {
        switch appearance {
        case .dark: true
        case .light: false
        case .system: NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
    }

    @ObservationIgnored var onMenuBarChange: (() -> Void)?
    @ObservationIgnored var onLanguageChange: (() -> Void)?

    static let languages: [(code: String, name: String)] = [
        ("system", "Same as System"), ("en", "English"), ("vi", "Tiếng Việt"), ("zh-Hans", "简体中文"), ("zh-Hant", "繁體中文"),
        ("ja", "日本語"), ("ko", "한국어"), ("es", "Español"), ("fr", "Français"), ("de", "Deutsch"),
        ("pt-BR", "Português (Brasil)"), ("ru", "Русский"),
    ]

    var language: String {
        didSet {
            d.set(language, forKey: "language")
            if language == "system" { d.removeObject(forKey: "AppleLanguages") } else { d.set([language], forKey: "AppleLanguages") }
            L10n.set(language)
            onLanguageChange?()
        }
    }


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
            "menuBarStyle": "value", "hideDock": true, "accent": 0x4CCB6E, "primary": 0, "netBits": false, "scanWorktrees": false, "sidebar": true,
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
        accentHex = UInt32(truncatingIfNeeded: d.integer(forKey: "accent"))
        primaryHex = UInt32(truncatingIfNeeded: d.integer(forKey: "primary"))
        language = d.string(forKey: "language") ?? "system"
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

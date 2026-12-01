import SwiftUI
import AppKit

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }

    static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: isDark ? darkAlpha : lightAlpha)
        })
    }
}

enum T {
    static let canvas = Color.dynamic(light: 0xEDEDEF, dark: 0x0C0C0E)
    static let sidebar = Color.dynamic(light: 0xE6E6E9, dark: 0x111114)
    static let panel = Color.dynamic(light: 0xF6F6F7, dark: 0x161619)
    static let raised = Color.dynamic(light: 0xFFFFFF, dark: 0x1E1E22)
    static let well = Color.dynamic(light: 0xE9E9EC, dark: 0x0E0E10)
    static let pillOn = Color.dynamic(light: 0xFFFFFF, dark: 0x38383F)
    static let line = Color.dynamic(light: 0xDEDEE2, dark: 0x26262B)
    static let lineSoft = Color.dynamic(light: 0xE8E8EB, dark: 0x1F1F23)
    static let ink = Color.dynamic(light: 0x0B0B0D, dark: 0xF3F3F4)
    static let inkSoft = Color.dynamic(light: 0x5E5E64, dark: 0xA3A3A9)
    static let inkFaint = Color.dynamic(light: 0x9B9BA1, dark: 0x67676E)
    static let inkGhost = Color.dynamic(light: 0xCFCFD4, dark: 0x34343A)
    static let inverse = Color.dynamic(light: 0xFFFFFF, dark: 0x0B0B0D)
    static let selected = Color.dynamic(light: 0x0B0B0D, dark: 0xF3F3F4)

    static var accent: Color { AppSettings.shared.accentColor }
    static var primary: Color { AppSettings.shared.primaryHex == 0 ? ink : Color(hex: AppSettings.shared.primaryHex) }
    static var accentDeep: Color { AppSettings.shared.accentDeepColor }
    static let warn = Color(hex: 0xF2A33A)
    static let danger = Color(hex: 0xEF4B4B)
    static let info = Color(hex: 0x3E8BF0)

    static let mapCanvas = Color.dynamic(light: 0xEEECE6, dark: 0x141413)
    static let mapDark = Color.dynamic(light: 0x2B2A28, dark: 0xE9E6DE)
    static let mapMid = Color.dynamic(light: 0x6E6C68, dark: 0x8C8983)
    static let mapLight = Color.dynamic(light: 0xD6D3CB, dark: 0x3A3936)
    static let mapPale = Color.dynamic(light: 0xE3E0D8, dark: 0x262523)
    static let mapInkOnDark = Color.dynamic(light: 0xF4F2EC, dark: 0x1A1918)
    static let mapInkOnLight = Color.dynamic(light: 0x2B2A28, dark: 0xE9E6DE)

    static let radius: CGFloat = 18
    static let radiusSmall: CGFloat = 10
}

enum Measure: String, CaseIterable, Identifiable {
    case cpu, memory, disk, network, gpu, power, temperature
    var id: String { rawValue }

    var title: String { tr(rawTitle) }

    var rawTitle: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .disk: "Disk"
        case .network: "Network"
        case .gpu: "GPU"
        case .power: "Power"
        case .temperature: "Temperature"
        }
    }

    var short: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "MEM"
        case .disk: "DISK"
        case .network: "NET"
        case .gpu: "GPU"
        case .power: "PWR"
        case .temperature: "TEMP"
        }
    }

    var hue: Color {
        switch self {
        case .cpu: T.accent
        case .memory: Color(hex: 0x3E8BF0)
        case .disk: Color(hex: 0xF0873E)
        case .network: Color(hex: 0xE66AA6)
        case .gpu: Color(hex: 0x8E6CF2)
        case .power: Color(hex: 0xEDB93A)
        case .temperature: Color(hex: 0xEF5B4F)
        }
    }
}

enum Fonts {
    static func hero(_ size: CGFloat = 64) -> Font { .system(size: size, weight: .light, design: .default) }
    static func number(_ size: CGFloat = 26) -> Font { .system(size: size, weight: .regular, design: .default).monospacedDigit() }
    static func title(_ size: CGFloat = 26) -> Font { .system(size: size, weight: .regular) }
    static let label = Font.system(size: 11, weight: .medium)
    static let mono = Font.system(size: 12, weight: .regular).monospacedDigit()
    static let monoSmall = Font.system(size: 11, weight: .regular).monospacedDigit()
    static let code = Font.system(size: 11, weight: .regular, design: .monospaced)
    static let unit = Font.system(size: 13, weight: .regular)
    static let body = Font.system(size: 13)
    static let bodyMedium = Font.system(size: 13, weight: .medium)
    static let small = Font.system(size: 12)
    static let smallMedium = Font.system(size: 12, weight: .medium)
}

struct MeasureTint: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var colorful: Bool {
        get { self[MeasureTint.self] }
        set { self[MeasureTint.self] = newValue }
    }
}

extension Measure {
    func tint(_ colorful: Bool) -> Color { colorful ? hue : T.primary }
    func accentTint(_ colorful: Bool) -> Color { colorful ? hue : T.accent }
}

import SwiftUI

/// Colors from the prototype's styles.css: the ember athlete theme and the teal creator theme with a gold badge.
struct Theme: Equatable {
    var bg: Color
    var bgDeep: Color
    var ink: Color
    var muted: Color
    var faint: Color
    var line: Color
    var accent: Color
    var accent2: Color
    var gold: Color
    var sage: Color
    var card: Color
    var card2: Color
    var btnA: Color
    var btnB: Color
    var btnC: Color
    var btnInk: Color
    var chipOn: Color
    var chipOnInk: Color
    var isCreator: Bool

    static let athlete = Theme(
        bg: Color(hex: 0x110e0c), bgDeep: Color(hex: 0x0c0a09), ink: Color(hex: 0xf6f0e8), muted: Color(hex: 0xb7a79b),
        faint: Color(hex: 0x8d7d72), line: Color(red: 1, green: 214 / 255, blue: 180 / 255).opacity(0.14),
        accent: Color(hex: 0xff6a2c), accent2: Color(hex: 0xff9354), gold: Color(hex: 0xe6c08a), sage: Color(hex: 0x9dce9a),
        card: Color(hex: 0x1c1815), card2: Color(hex: 0x261f1b), btnA: Color(hex: 0xff8a45), btnB: Color(hex: 0xef5a1c),
        btnC: Color(hex: 0xd44812), btnInk: Color(hex: 0x1a0b05), chipOn: Color(hex: 0xe6c08a), chipOnInk: Color(hex: 0x1a0b05), isCreator: false)

    static let creator = Theme(
        bg: Color(hex: 0x0a1214), bgDeep: Color(hex: 0x070d0f), ink: Color(hex: 0xeaf6f3), muted: Color(hex: 0x9db8b4),
        faint: Color(hex: 0x6f8d89), line: Color(red: 150 / 255, green: 235 / 255, blue: 220 / 255).opacity(0.15),
        accent: Color(hex: 0x2fd6b6), accent2: Color(hex: 0x6ee9cf), gold: Color(hex: 0xf2c46d), sage: Color(hex: 0x9dce9a),
        card: Color(hex: 0x111e21), card2: Color(hex: 0x182a2e), btnA: Color(hex: 0x5ff0d4), btnB: Color(hex: 0x1fc3a3),
        btnC: Color(hex: 0x14907a), btnInk: Color(hex: 0x04201b), chipOn: Color(hex: 0x2fd6b6), chipOnInk: Color(hex: 0x04201b), isCreator: true)
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme.athlete }

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: opacity)
    }

    init(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        self.init(hex: UInt32(cleaned, radix: 16) ?? 0x333333)
    }

    /// HSL avatar colors, matching hsl(hue 55% 45%) in the web build.
    static func hue(_ hue: Double) -> Color {
        let s = 0.55, l = 0.45
        let c = (1 - abs(2 * l - 1)) * s
        let h = hue.truncatingRemainder(dividingBy: 360) / 60
        let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
        let (r, g, b): (Double, Double, Double)
        switch h {
        case ..<1: (r, g, b) = (c, x, 0)
        case ..<2: (r, g, b) = (x, c, 0)
        case ..<3: (r, g, b) = (0, c, x)
        case ..<4: (r, g, b) = (0, x, c)
        case ..<5: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        let m = l - c / 2
        return Color(red: r + m, green: g + m, blue: b + m)
    }
}

enum Fonts {
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .default) }
    static func body(_ size: CGFloat = 16, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
}

import SwiftUI

/// Colors from the prototype's styles.css: the ember athlete theme and the teal creator theme with a gold badge.
/// Accent and light/dark come from Appearance settings. Ember on a dark background is the original look.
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
    var colorScheme: ColorScheme

    static let athlete = Theme.make(creator: false, accent: .ember, scheme: .dark)
    static let creator = Theme.make(creator: true, accent: .ember, scheme: .dark)

    /// The dot shown in Appearance. Independent of light or dark.
    static func swatch(_ accent: AccentColor) -> Color { Color(hex: AccentPalette.preset(accent).accent) }

    static func make(creator: Bool, accent: AccentColor, scheme: ColorScheme) -> Theme {
        let preset = AccentPalette.preset(accent)
        let dark = scheme == .dark
        let accentColor = Color(hex: preset.accent)
        let accentText = Color(hex: dark ? preset.onDark : preset.onLight)
        let inkOnButton = Color(hex: preset.ink)
        if creator {
            return Theme(
                bg: Color(hex: dark ? 0x0a1214 : 0xf2f7f6),
                bgDeep: Color(hex: dark ? 0x070d0f : 0xe3eeec),
                ink: Color(hex: dark ? 0xeaf6f3 : 0x0e1c1c),
                muted: Color(hex: dark ? 0x9db8b4 : 0x4e6a66),
                faint: Color(hex: dark ? 0x6f8d89 : 0x6e8884),
                line: dark ? Color(red: 150 / 255, green: 235 / 255, blue: 220 / 255).opacity(0.15) : Color.black.opacity(0.08),
                accent: accentColor, accent2: accentText,
                gold: Color(hex: dark ? 0xf2c46d : 0x8a5a12),
                sage: Color(hex: dark ? 0x9dce9a : 0x3d7040),
                card: Color(hex: dark ? 0x111e21 : 0xffffff),
                card2: Color(hex: dark ? 0x182a2e : 0xe7f2f0),
                btnA: Color(hex: preset.btnA), btnB: Color(hex: preset.btnB), btnC: Color(hex: preset.btnC), btnInk: inkOnButton,
                chipOn: accentColor, chipOnInk: inkOnButton,
                isCreator: true, colorScheme: scheme)
        }
        return Theme(
            bg: Color(hex: dark ? 0x110e0c : 0xf6f1eb),
            bgDeep: Color(hex: dark ? 0x0c0a09 : 0xebe3d9),
            ink: Color(hex: dark ? 0xf6f0e8 : 0x1c1410),
            muted: Color(hex: dark ? 0xb7a79b : 0x6b5c53),
            faint: Color(hex: dark ? 0x8d7d72 : 0x8a7b72),
            line: dark ? Color(red: 1, green: 214 / 255, blue: 180 / 255).opacity(0.14) : Color.black.opacity(0.08),
            accent: accentColor, accent2: accentText,
            gold: Color(hex: dark ? 0xe6c08a : 0x8a5a12),
            sage: Color(hex: dark ? 0x9dce9a : 0x3d7040),
            card: Color(hex: dark ? 0x1c1815 : 0xfffcf8),
            card2: Color(hex: dark ? 0x261f1b : 0xf3ebe3),
            btnA: Color(hex: preset.btnA), btnB: Color(hex: preset.btnB), btnC: Color(hex: preset.btnC), btnInk: inkOnButton,
            chipOn: Color(hex: dark ? 0xe6c08a : 0xc4a36a), chipOnInk: Color(hex: 0x1a0b05),
            isCreator: false, colorScheme: scheme)
    }
}

/// Button and text shades for each accent. Ember matches the original orange gradient.
private struct AccentPalette {
    var accent: UInt32
    var onDark: UInt32
    var onLight: UInt32
    var btnA: UInt32
    var btnB: UInt32
    var btnC: UInt32
    var ink: UInt32

    static func preset(_ accent: AccentColor) -> AccentPalette {
        switch accent {
        case .ember:
            return AccentPalette(accent: 0xff6a2c, onDark: 0xff9354, onLight: 0xc2410c, btnA: 0xff8a45, btnB: 0xef5a1c, btnC: 0xd44812, ink: 0x1a0b05)
        case .copper:
            return AccentPalette(accent: 0xd4784a, onDark: 0xe8a07a, onLight: 0x9a4e24, btnA: 0xe39a6a, btnB: 0xc4622d, btnC: 0xa34e22, ink: 0x1a0c06)
        case .gold:
            return AccentPalette(accent: 0xd4a017, onDark: 0xf0c36a, onLight: 0x8a6410, btnA: 0xf0c56a, btnB: 0xd4a017, btnC: 0xb8860b, ink: 0x1a1204)
        case .sage:
            return AccentPalette(accent: 0x5e9a62, onDark: 0x8fcb93, onLight: 0x2f6b34, btnA: 0x8fce96, btnB: 0x4e8a52, btnC: 0x3d7040, ink: 0x0c1a0d)
        case .teal:
            return AccentPalette(accent: 0x1aab96, onDark: 0x6ee9cf, onLight: 0x0e7568, btnA: 0x5fdec8, btnB: 0x14a08c, btnC: 0x0c7a6a, ink: 0x04201b)
        case .ocean:
            return AccentPalette(accent: 0x3b82f6, onDark: 0x93c5fd, onLight: 0x1d4ed8, btnA: 0x60a5fa, btnB: 0x2563eb, btnC: 0x1d4ed8, ink: 0xf8fafc)
        case .berry:
            return AccentPalette(accent: 0xe15a8a, onDark: 0xf9a8d4, onLight: 0xbe185d, btnA: 0xf472b6, btnB: 0xdb2777, btnC: 0xbe185d, ink: 0xfff7fb)
        case .violet:
            return AccentPalette(accent: 0x8b6cf6, onDark: 0xc4b5fd, onLight: 0x6d28d9, btnA: 0xa78bfa, btnB: 0x7c3aed, btnC: 0x6d28d9, ink: 0xf5f3ff)
        }
    }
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

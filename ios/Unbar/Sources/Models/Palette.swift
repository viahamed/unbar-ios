// Palette.swift — the two-layer colour law.
//
// Every blue/orange in the UI is one of two roles: main (the brand
// blue by default) and accent (the brand orange by default). The
// user can replace either role with a custom colour; a custom
// colour is used exactly as picked in both themes, while the
// defaults keep their light/dark variants. Text on a filled role
// colour is pure white or pure black, picked by WCAG relative
// luminance (threshold 0.179, where both give equal contrast).
// The switch thumb is always white and never follows the palette.
//
// Roles: main = VPN, UDP, System/Auto, Unbar/Built-in, Protected,
// ordinary switches and confirmations. Accent = Proxy, UDP + TCP,
// manual/Custom/Import/Network, Scan, add/share/backup/import,
// delete and warnings. Cancel/Back/Close stay neutral.
//
// The custom values live in AppSettings (persisted in the settings
// snapshot); AppSettings mirrors them here so views can observe one
// object for colour changes. The About/Splash logo artwork stays
// fixed brand and does not read the palette.

import SwiftUI
import Combine

/// One sRGB colour, components in 0...1.
struct RGBColor: Equatable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }

    init(_ r: Int, _ g: Int, _ b: Int) {
        self.init(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
    }

    /// "#RRGGBB" (the leading # is optional); nil for anything else,
    /// including the empty string that means "no custom colour".
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(Int((value >> 16) & 0xFF), Int((value >> 8) & 0xFF), Int(value & 0xFF))
    }

    var hexString: String {
        String(format: "#%02X%02X%02X",
               Int((red * 255).rounded()), Int((green * 255).rounded()),
               Int((blue * 255).rounded()))
    }

    var color: Color {
        Color(red: red, green: green, blue: blue)
    }

    var uiColor: UIColor {
        UIColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: 1)
    }

    /// WCAG relative luminance.
    var luminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// Pure black on light colours, pure white on dark ones.
    var onColor: Color {
        luminance > 0.179 ? .black : .white
    }

    var onUIColor: UIColor {
        luminance > 0.179 ? .black : .white
    }

    // MARK: HSL (the colour picker's sliders)

    /// Hue 0...360, saturation and lightness 0...1.
    var hsl: (hue: Double, saturation: Double, lightness: Double) {
        let maxC = max(red, green, blue)
        let minC = min(red, green, blue)
        let lightness = (maxC + minC) / 2
        guard maxC != minC else { return (0, 0, lightness) }
        let delta = maxC - minC
        let saturation = lightness > 0.5
            ? delta / (2 - maxC - minC)
            : delta / (maxC + minC)
        var hue: Double
        switch maxC {
        case red:
            hue = (green - blue) / delta + (green < blue ? 6 : 0)
        case green:
            hue = (blue - red) / delta + 2
        default:
            hue = (red - green) / delta + 4
        }
        return (hue * 60, saturation, lightness)
    }

    init(hue: Double, saturation: Double, lightness: Double) {
        let h = hue.truncatingRemainder(dividingBy: 360) / 360
        let s = min(max(saturation, 0), 1)
        let l = min(max(lightness, 0), 1)
        guard s > 0 else {
            self.init(red: l, green: l, blue: l)
            return
        }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        func channel(_ t0: Double) -> Double {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6 { return p + (q - p) * 6 * t }
            if t < 1.0 / 2 { return q }
            if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
            return p
        }
        self.init(red: channel(h + 1.0 / 3), green: channel(h), blue: channel(h - 1.0 / 3))
    }
}

enum PaletteRole {
    case main
    case accent
}

final class Palette: ObservableObject {
    static let shared = Palette()

    /// The user's replacements; nil = the Unbar default for the role.
    @Published var customMain: RGBColor?
    @Published var customAccent: RGBColor?
    /// High contrast theme (1.1.1, Android AppThemeMode.HIGH_CONTRAST)
    /// is active; set by ThemeManager. Custom colours are ignored
    /// there: main is the logo blue #1A5BAA (white on it) and the
    /// accent foreground role is pure black (orange is never a thin
    /// foreground on white), like Android's highContrastColors().
    @Published var highContrast = false

    private init() {}

    // The Unbar defaults, matching the BrandBlue / BrandOrange
    // colours in the asset catalog (light and dark variants).
    static let brandMainLight = RGBColor(0x1A, 0x5B, 0xAA)
    static let brandMainDark = RGBColor(0x6E, 0x9F, 0xDB)
    static let brandAccentLight = RGBColor(0xF7, 0x85, 0x3A)
    // Logo orange #F7853A in both themes (1.1.1: the dark theme used
    // the lighter #F7954A, not a logo colour).
    static let brandAccentDark = RGBColor(0xF7, 0x85, 0x3A)

    static let highContrastAccent = RGBColor(0, 0, 0)

    func rgb(_ role: PaletteRole, dark: Bool) -> RGBColor {
        if highContrast {
            return role == .main ? Self.brandMainLight : Self.highContrastAccent
        }
        switch role {
        case .main:
            return customMain ?? (dark ? Self.brandMainDark : Self.brandMainLight)
        case .accent:
            return customAccent ?? (dark ? Self.brandAccentDark : Self.brandAccentLight)
        }
    }

    func isCustom(_ role: PaletteRole) -> Bool {
        if highContrast { return false }
        return role == .main ? customMain != nil : customAccent != nil
    }

    /// A dynamic colour: the custom value exactly in both themes,
    /// otherwise the default's light/dark variant for the traits.
    private func dynamic(_ role: PaletteRole,
                         _ pick: @escaping (RGBColor) -> UIColor) -> UIColor {
        let custom = role == .main ? customMain : customAccent
        let highContrast = self.highContrast
        return UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            let rgb: RGBColor
            if highContrast {
                rgb = role == .main ? Self.brandMainLight : Self.highContrastAccent
            } else if let custom = custom {
                rgb = custom
            } else if role == .main {
                rgb = dark ? Self.brandMainDark : Self.brandMainLight
            } else {
                rgb = dark ? Self.brandAccentDark : Self.brandAccentLight
            }
            return pick(rgb)
        }
    }

    func color(_ role: PaletteRole) -> Color {
        Color(dynamic(role) { $0.uiColor })
    }

    func onColor(_ role: PaletteRole) -> Color {
        Color(dynamic(role) { $0.onUIColor })
    }

    func uiColor(_ role: PaletteRole) -> UIColor {
        dynamic(role) { $0.uiColor }
    }

    func onUIColor(_ role: PaletteRole) -> UIColor {
        dynamic(role) { $0.onUIColor }
    }

    var main: Color { color(.main) }
    var accent: Color { color(.accent) }
    var onMain: Color { onColor(.main) }
    var onAccent: Color { onColor(.accent) }
    var uiMain: UIColor { uiColor(.main) }
    var uiAccent: UIColor { uiColor(.accent) }
}

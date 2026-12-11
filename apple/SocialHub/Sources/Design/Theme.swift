// Colour tokens: the web palettes (Terracotta, Lagoon, Orchid) in light and dark.
//
// Web counterparts: frontend/src/lib/styles.css (light palettes, button shadows),
// frontend/src/lib/themes.css (dark palettes, control ink), frontend/src/lib/palettes.ts
import SwiftUI
import SocialHubKit

struct Theme: Equatable {
    var page: Color
    var surface: Color
    var surfaceStrong: Color
    var surfaceSoft: Color
    var ink: Color
    var muted: Color
    var line: Color
    var inverse: Color
    var accent: Color
    var accentSoft: Color
    var success: Color
    var navBg: Color
    var navBorder: Color
    /// `--shadow` (0 5px 18px <shadow>)
    var shadow: Color
    var isDark: Bool

    /// `--control-muted`: accent mixed 78% with ink (inactive bottom-bar items).
    var controlMuted: Color { accent.mix(with: ink, by: 0.22) }
    /// `--disabled-ink`
    var disabledInk: Color { accent.mix(with: ink, by: 0.35) }
    /// A dialog's backdrop: dark on the dark palettes (their ink is light, so an ink scrim would
    /// brighten the screen behind the dialog), ink at 35% on the light ones.
    var scrim: Color { isDark ? Color.black.opacity(0.62) : ink.opacity(0.35) }
    /// `--button-shadow`: 0 2px 2px ink at 20%.
    var buttonShadow: Color { ink.opacity(0.2) }

    static func resolve(palette: String, dark: Bool) -> Theme {
        let id = PaletteInfo.all.contains { $0.id == palette } ? palette : "terracotta"
        switch (id, dark) {
        case ("lagoon", false):
            return Theme(page: .hex(0xf2f9f8), surface: .hex(0xfdffff), surfaceStrong: .hex(0xdbecee), surfaceSoft: .hex(0xe7f2f1),
                         ink: .hex(0x173c44), muted: .hex(0x648087), line: .hex(0xd4e5e5), inverse: .hex(0xffffff),
                         accent: .hex(0x167b80), accentSoft: .hex(0xd0ece8), success: .hex(0x197b68),
                         navBg: .hex(0xf7ffff, alpha: 0xe8), navBorder: .hex(0xcce3e2), shadow: .hex(0x21454b, alpha: 0x0e), isDark: false)
        case ("orchid", false):
            return Theme(page: .hex(0xfaf5fc), surface: .hex(0xfffcff), surfaceStrong: .hex(0xe9dfef), surfaceSoft: .hex(0xf2eaf6),
                         ink: .hex(0x44334d), muted: .hex(0x8c7895), line: .hex(0xe8dbef), inverse: .hex(0xffffff),
                         accent: .hex(0x8253a3), accentSoft: .hex(0xeddbf4), success: .hex(0x607e68),
                         navBg: .hex(0xfffaff, alpha: 0xe8), navBorder: .hex(0xe7d6ef), shadow: .hex(0x5b3769, alpha: 0x0e), isDark: false)
        case ("lagoon", true):
            return Theme(page: .hex(0x0b1719), surface: .hex(0x14272b), surfaceStrong: .hex(0x203b40), surfaceSoft: .hex(0x102125),
                         ink: .hex(0xe4fcf8), muted: .hex(0xb0d3d2), line: .hex(0x628f94), inverse: .hex(0x082225),
                         accent: .hex(0x74d8cf), accentSoft: .hex(0x174b4d), success: .hex(0x9bdabb),
                         navBg: .hex(0x14272b, alpha: 0xf5), navBorder: .hex(0x628f94), shadow: .hex(0x000000, alpha: 0x55), isDark: true)
        case ("orchid", true):
            return Theme(page: .hex(0x17101f), surface: .hex(0x281d32), surfaceStrong: .hex(0x3a2948), surfaceSoft: .hex(0x211729),
                         ink: .hex(0xfaf0ff), muted: .hex(0xd4bedf), line: .hex(0x9276a5), inverse: .hex(0x241332),
                         accent: .hex(0xd8b3f5), accentSoft: .hex(0x4b2e60), success: .hex(0xbbd7b2),
                         navBg: .hex(0x281d32, alpha: 0xf5), navBorder: .hex(0x9276a5), shadow: .hex(0x000000, alpha: 0x55), isDark: true)
        case (_, true):
            return Theme(page: .hex(0x15100e), surface: .hex(0x241b17), surfaceStrong: .hex(0x35271f), surfaceSoft: .hex(0x201814),
                         ink: .hex(0xfff1e7), muted: .hex(0xd4bfb0), line: .hex(0x8c7464), inverse: .hex(0x24130a),
                         accent: .hex(0xf6b18e), accentSoft: .hex(0x4a2c20), success: .hex(0x9bd5a9),
                         navBg: .hex(0x241b17, alpha: 0xf5), navBorder: .hex(0x8c7464), shadow: .hex(0x000000, alpha: 0x55), isDark: true)
        default:
            return Theme(page: .hex(0xfcf8f1), surface: .hex(0xfffdf8), surfaceStrong: .hex(0xeee6d9), surfaceSoft: .hex(0xf3ede3),
                         ink: .hex(0x253b32), muted: .hex(0x74796e), line: .hex(0xe6ddce), inverse: .hex(0xfffdf8),
                         accent: .hex(0xae5136), accentSoft: .hex(0xf2dfd2), success: .hex(0x527d58),
                         navBg: .hex(0xfffdf2, alpha: 0xeb), navBorder: .hex(0xe4dbcb), shadow: .hex(0x483820, alpha: 0x0d), isDark: false)
        }
    }

    static let fallback = Theme.resolve(palette: "terracotta", dark: false)
}

struct PaletteInfo: Identifiable, Hashable {
    let id: String
    let swatch: Color
    /// Name and description in the UI language (web palettes.ts `nameKey`, `descriptionKey`).
    var name: String {
        switch id {
        case "lagoon": L10n.Settings.paletteLagoon
        case "orchid": L10n.Settings.paletteOrchid
        default: L10n.Settings.paletteTerracotta
        }
    }
    var description: String {
        switch id {
        case "lagoon": L10n.Settings.paletteLagoonDescription
        case "orchid": L10n.Settings.paletteOrchidDescription
        default: L10n.Settings.paletteTerracottaDescription
        }
    }
    static let all: [PaletteInfo] = [
        PaletteInfo(id: "terracotta", swatch: .hex(0xb85b3d)),
        PaletteInfo(id: "lagoon", swatch: .hex(0x167b80)),
        PaletteInfo(id: "orchid", swatch: .hex(0x8253a3)),
    ]
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.fallback
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

extension Color {
    /// 0xRRGGBB plus an optional 0–255 alpha, like the web's #rrggbbaa tokens.
    static func hex(_ value: UInt32, alpha: UInt32 = 0xff) -> Color {
        Color(.sRGB,
              red: Double((value >> 16) & 0xff) / 255,
              green: Double((value >> 8) & 0xff) / 255,
              blue: Double(value & 0xff) / 255,
              opacity: Double(alpha) / 255)
    }
}

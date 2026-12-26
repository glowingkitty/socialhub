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
    var error: Color
    var focusRing: Color
    var navShadow: Color
    /// `--shadow` (0 5px 18px <shadow>)
    var shadow: Color
    var isDark: Bool
    /// Only in the refined design (Design/Refined): the colours today's look doesn't have.
    var refined: RefinedExtras? = nil

    struct RefinedExtras: Equatable {
        /// Drawn maps: ground and roads.
        var map: Color
        var road: Color
        /// Shadow under floating things.
        var shade: Color
        /// Over the app behind a sheet; nothing is blurred.
        var scrim: Color
    }

    /// `--control-muted`: accent mixed 78% with ink (inactive bottom-bar items).
    var controlMuted: Color { refined == nil ? accent.mix(with: ink, by: 0.22) : muted }
    /// `--disabled-ink`
    var disabledInk: Color { accent.mix(with: ink, by: 0.35) }
    /// A dialog's backdrop: dark on the dark palettes (their ink is light, so an ink scrim would
    /// brighten the screen behind the dialog), ink at 35% on the light ones.
    var scrim: Color { refined?.scrim ?? (isDark ? Color.black.opacity(0.62) : ink.opacity(0.35)) }
    /// `--button-shadow`: 0 2px 2px ink at 20%.
    var buttonShadow: Color { ink.opacity(DesignTokens.buttonShadow.opacity) }

    static func resolve(palette: String, dark: Bool) -> Theme {
        RefinedDesign.isOn ? refined(palette: palette, dark: dark) : current(palette: palette, dark: dark)
    }

    /// The refined design's colours (web `[data-design="refined"]` in tokens.css).
    static func refined(palette: String, dark: Bool) -> Theme {
        let tokens = RefinedTokens.colors(palette: palette, dark: dark)
        return Theme(
            page: .rgba(tokens.page),
            surface: .rgba(tokens.surface),
            surfaceStrong: .rgba(tokens.surfaceStrong),
            surfaceSoft: .rgba(tokens.surfaceSoft),
            ink: .rgba(tokens.ink),
            muted: .rgba(tokens.muted),
            line: .rgba(tokens.line),
            inverse: .rgba(tokens.inverse),
            accent: .rgba(tokens.accent),
            accentSoft: .rgba(tokens.accentSoft),
            success: .rgba(tokens.success),
            navBg: .rgba(tokens.navBg),
            navBorder: .rgba(tokens.navBorder),
            error: .rgba(tokens.error),
            focusRing: .rgba(tokens.focusRing),
            navShadow: .rgba(tokens.shade),
            // Only floating things cast a shadow (`refinedFloat()`); cards and buttons are flat.
            shadow: .clear,
            isDark: dark,
            refined: RefinedExtras(map: .rgba(tokens.map), road: .rgba(tokens.road), shade: .rgba(tokens.shade), scrim: .rgba(tokens.scrim))
        )
    }

    private static func current(palette: String, dark: Bool) -> Theme {
        let tokens = DesignTokens.colors(palette: palette, dark: dark)
        return Theme(
            page: .rgba(tokens.page),
            surface: .rgba(tokens.surface),
            surfaceStrong: .rgba(tokens.surfaceStrong),
            surfaceSoft: .rgba(tokens.surfaceSoft),
            ink: .rgba(tokens.ink),
            muted: .rgba(tokens.muted),
            line: .rgba(tokens.line),
            inverse: .rgba(tokens.inverse),
            accent: .rgba(tokens.accent),
            accentSoft: .rgba(tokens.accentSoft),
            success: .rgba(tokens.success),
            navBg: .rgba(tokens.navBg),
            navBorder: .rgba(tokens.navBorder),
            error: .rgba(tokens.error),
            focusRing: .rgba(tokens.focusRing),
            navShadow: .rgba(tokens.navShadowInk),
            shadow: .rgba(tokens.shadowInk),
            isDark: dark
        )
    }

    static let fallback = Theme.resolve(palette: DesignTokens.defaultPalette, dark: false)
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
    static let all = DesignTokens.palettes.map {
        PaletteInfo(id: $0.id, swatch: .rgba($0.swatch))
    }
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
    static func rgba(_ value: UInt32) -> Color { hex(value >> 8, alpha: value & 0xff) }

    /// 0xRRGGBB plus an optional 0–255 alpha, like the web's #rrggbbaa tokens.
    static func hex(_ value: UInt32, alpha: UInt32 = 0xff) -> Color {
        Color(.sRGB,
              red: Double((value >> 16) & 0xff) / 255,
              green: Double((value >> 8) & 0xff) / 255,
              blue: Double(value & 0xff) / 255,
              opacity: Double(alpha) / 255)
    }
}

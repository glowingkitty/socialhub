// Generated from the design token source. Run the design token generator to update.
public enum DesignTokens {
    public struct Colors: Sendable {
        public let page: UInt32
        public let surface: UInt32
        public let surfaceStrong: UInt32
        public let surfaceSoft: UInt32
        public let ink: UInt32
        public let muted: UInt32
        public let line: UInt32
        public let inverse: UInt32
        public let accent: UInt32
        public let accentSoft: UInt32
        public let success: UInt32
        public let navBg: UInt32
        public let navBorder: UInt32
        public let error: UInt32
        public let shadowInk: UInt32
        public let navShadowInk: UInt32
        public let focusRing: UInt32
    }
    public struct Palette: Sendable {
        public let id: String
        public let name: String
        public let description: String
        public let swatch: UInt32
    }
    public struct Curve: Sendable {
        public let x1, y1, x2, y2: Double
    }
    public struct Shadow: Sendable {
        public let x, y, blur: Double
        public let color: String
        public let opacity: Double
    }

    public struct Sample: Sendable, Identifiable {
        public let id, css, type: String
    }
    public struct TokenGroup: Sendable, Identifiable {
        public var id: String { name }
        public let name: String
        public let tokens: [Sample]
    }
    public struct Rule: Sendable, Identifiable {
        public var id: String { title }
        public let title, body: String
    }

    public static let catalogGroups = [
        TokenGroup(name: "typography", tokens: [
            Sample(id: "font-family", css: "\"Lexend Deca\", system-ui, sans-serif", type: "font"),
            Sample(id: "font-small", css: "0.8rem", type: "fontSize"),
            Sample(id: "font-body", css: "1rem", type: "fontSize"),
            Sample(id: "font-title", css: "1.4rem", type: "fontSize"),
            Sample(id: "font-title-wide", css: "1.5rem", type: "fontSize"),
            Sample(id: "font-heading", css: "1.25rem", type: "fontSize"),
            Sample(id: "font-kicker", css: "0.8125rem", type: "fontSize"),
            Sample(id: "font-group-title", css: "1.375rem", type: "fontSize"),
            Sample(id: "font-nav-label", css: "0.6875rem", type: "fontSize"),
            Sample(id: "weight-regular", css: "400", type: "weight"),
            Sample(id: "weight-medium", css: "500", type: "weight"),
            Sample(id: "weight-semibold", css: "600", type: "weight"),
            Sample(id: "weight-bold", css: "700", type: "weight"),
            Sample(id: "font-group-title-compact", css: "1.0625rem", type: "fontSize")
        ]),
        TokenGroup(name: "spacing", tokens: [
            Sample(id: "space-2", css: "2px", type: "length"),
            Sample(id: "space-4", css: "4px", type: "length"),
            Sample(id: "space-8", css: "8px", type: "length"),
            Sample(id: "space-12", css: "12px", type: "length"),
            Sample(id: "space-16", css: "16px", type: "length"),
            Sample(id: "space-24", css: "24px", type: "length"),
            Sample(id: "space-32", css: "32px", type: "length"),
            Sample(id: "touch-target", css: "44px", type: "length")
        ]),
        TokenGroup(name: "radii", tokens: [
            Sample(id: "radius", css: "23px", type: "length"),
            Sample(id: "radius-input", css: "12px", type: "length"),
            Sample(id: "radius-pill", css: "999px", type: "length"),
            Sample(id: "radius-bubble", css: "1rem", type: "relativeLength"),
            Sample(id: "radius-bubble-tail", css: "0.2rem", type: "relativeLength")
        ]),
        TokenGroup(name: "elevation", tokens: [
            Sample(id: "shadow", css: "0px 5px 18px var(--shadow-ink)", type: "shadow"),
            Sample(id: "button-shadow", css: "0px 2px 2px color-mix(in srgb, var(--ink) 20%, transparent)", type: "shadow"),
            Sample(id: "button-shadow-hover", css: "0px 4px 4px color-mix(in srgb, var(--ink) 25%, transparent)", type: "shadow"),
            Sample(id: "button-shadow-pressed", css: "0px 1px 1px color-mix(in srgb, var(--ink) 22%, transparent)", type: "shadow")
        ]),
        TokenGroup(name: "motion", tokens: [
            Sample(id: "ease-in-out", css: "cubic-bezier(0.65, 0, 0.35, 1)", type: "bezier"),
            Sample(id: "ease-out", css: "cubic-bezier(0.22, 1, 0.36, 1)", type: "bezier"),
            Sample(id: "ease-press", css: "cubic-bezier(0.2, 0.8, 0.2, 1)", type: "bezier"),
            Sample(id: "duration-page", css: "360ms", type: "duration"),
            Sample(id: "duration-section", css: "300ms", type: "duration"),
            Sample(id: "duration-small", css: "220ms", type: "duration"),
            Sample(id: "duration-fade", css: "200ms", type: "duration"),
            Sample(id: "duration-chrome", css: "250ms", type: "duration"),
            Sample(id: "duration-feedback", css: "180ms", type: "duration"),
            Sample(id: "duration-press", css: "140ms", type: "duration"),
            Sample(id: "duration-active", css: "90ms", type: "duration"),
            Sample(id: "section-shift", css: "28px", type: "length"),
            Sample(id: "scale-hover", css: "1.015", type: "number"),
            Sample(id: "scale-pressed", css: "0.97", type: "number")
        ]),
        TokenGroup(name: "components", tokens: [
            Sample(id: "button-padding-inline", css: "19px", type: "length"),
            Sample(id: "button-padding-block", css: "11px", type: "length"),
            Sample(id: "button-label-size", css: "0.9rem", type: "fontSize"),
            Sample(id: "button-label-weight", css: "500", type: "weight"),
            Sample(id: "panel-padding", css: "var(--space-24)", type: "alias"),
            Sample(id: "nav-inset", css: "var(--space-4)", type: "alias"),
            Sample(id: "bubble-padding-inline", css: "0.8rem", type: "relativeLength"),
            Sample(id: "sheet-radius", css: "24px", type: "length"),
            Sample(id: "nav-shadow", css: "0px 8px 35px var(--nav-shadow-ink)", type: "shadow")
        ])
    ]
    public static let catalogRules: [Rule] = [
        Rule(title: "Wide and narrow layouts", body: "From 900 px on web, keep the section list visible beside its detail pane. A detail covers the list on narrower screens. Preserve the selected detail on a wide-screen tab switch."),
        Rule(title: "Sheets and dialogs", body: "Use a bottom sheet on narrow screens and a centred card on wide screens. Scroll the sheet as a single surface when its content exceeds the viewport. Close with the close control, Escape on web, or a supported downward swipe. Return focus to the opener."),
        Rule(title: "Scroll ownership", body: "Give the list and the detail pane independent scroll positions. Keep the underlying position when opening a sheet, menu or detail. Keep scroll affordances near the surface they control."),
        Rule(title: "Menus and navigation", body: "Anchor an action menu to its trigger, keep it in the viewport, and dismiss it when an action is chosen or focus returns to the trigger. Keep the active tab visible and label its selected state."),
        Rule(title: "Control states", body: "Give every interactive control a visible keyboard focus state. Hover previews the action, press confirms contact, and disabled controls cannot activate. Show loading in place and explain errors next to the affected control."),
        Rule(title: "Motion", body: "Use position and opacity for navigation transitions. With reduced motion, use brief opacity changes or immediate feedback without movement.")
    ]

    public static let defaultPalette = "terracotta"
    public static func colorSamples(palette: String, dark: Bool) -> [(String, UInt32)] {
        let values = colors(palette: palette, dark: dark)
        return [
            ("page", values.page),
            ("surface", values.surface),
            ("surface-strong", values.surfaceStrong),
            ("surface-soft", values.surfaceSoft),
            ("ink", values.ink),
            ("muted", values.muted),
            ("line", values.line),
            ("inverse", values.inverse),
            ("accent", values.accent),
            ("accent-soft", values.accentSoft),
            ("success", values.success),
            ("nav-bg", values.navBg),
            ("nav-border", values.navBorder),
            ("error", values.error),
            ("shadow-ink", values.shadowInk),
            ("nav-shadow-ink", values.navShadowInk),
            ("focus-ring", values.focusRing)
        ]
    }
    public static let palettes = [
        Palette(id: "terracotta", name: "Terracotta", description: "Warm cream, forest green & burnt orange", swatch: 0xb85b3dff),
        Palette(id: "lagoon", name: "Lagoon", description: "Sea glass, deep teal & a touch of coral", swatch: 0x167b80ff),
        Palette(id: "orchid", name: "Orchid", description: "Lavender, plum & soft rose", swatch: 0x8253a3ff)
    ]

    public static func colors(palette: String, dark: Bool) -> Colors {
        switch (palette, dark) {
        case ("terracotta", false): return Colors(page: 0xfcf8f1ff, surface: 0xfffdf8ff, surfaceStrong: 0xeee6d9ff, surfaceSoft: 0xf3ede3ff, ink: 0x253b32ff, muted: 0x74796eff, line: 0xe6ddceff, inverse: 0xfffdf8ff, accent: 0xae5136ff, accentSoft: 0xf2dfd2ff, success: 0x527d58ff, navBg: 0xfffdf2eb, navBorder: 0xe4dbcbff, error: 0xa52a2aff, shadowInk: 0x4838200d, navShadowInk: 0x242e2526, focusRing: 0x5080b7ff)
        case ("terracotta", true): return Colors(page: 0x15100eff, surface: 0x241b17ff, surfaceStrong: 0x35271fff, surfaceSoft: 0x201814ff, ink: 0xfff1e7ff, muted: 0xd4bfb0ff, line: 0x8c7464ff, inverse: 0x24130aff, accent: 0xf6b18eff, accentSoft: 0x4a2c20ff, success: 0x9bd5a9ff, navBg: 0x241b17f5, navBorder: 0x8c7464ff, error: 0xffb3acff, shadowInk: 0x00000055, navShadowInk: 0x242e2526, focusRing: 0x9bc7faff)
        case ("lagoon", false): return Colors(page: 0xf2f9f8ff, surface: 0xfdffffff, surfaceStrong: 0xdbeceeff, surfaceSoft: 0xe7f2f1ff, ink: 0x173c44ff, muted: 0x648087ff, line: 0xd4e5e5ff, inverse: 0xffffffff, accent: 0x167b80ff, accentSoft: 0xd0ece8ff, success: 0x197b68ff, navBg: 0xf7ffffe8, navBorder: 0xcce3e2ff, error: 0xa52a2aff, shadowInk: 0x21454b0e, navShadowInk: 0x242e2526, focusRing: 0x5080b7ff)
        case ("lagoon", true): return Colors(page: 0x0b1719ff, surface: 0x14272bff, surfaceStrong: 0x203b40ff, surfaceSoft: 0x102125ff, ink: 0xe4fcf8ff, muted: 0xb0d3d2ff, line: 0x628f94ff, inverse: 0x082225ff, accent: 0x74d8cfff, accentSoft: 0x174b4dff, success: 0x9bdabbff, navBg: 0x14272bf5, navBorder: 0x628f94ff, error: 0xffb3acff, shadowInk: 0x00000055, navShadowInk: 0x242e2526, focusRing: 0x9bc7faff)
        case ("orchid", false): return Colors(page: 0xfaf5fcff, surface: 0xfffcffff, surfaceStrong: 0xe9dfefff, surfaceSoft: 0xf2eaf6ff, ink: 0x44334dff, muted: 0x8c7895ff, line: 0xe8dbefff, inverse: 0xffffffff, accent: 0x8253a3ff, accentSoft: 0xeddbf4ff, success: 0x607e68ff, navBg: 0xfffaffe8, navBorder: 0xe7d6efff, error: 0xa52a2aff, shadowInk: 0x5b37690e, navShadowInk: 0x242e2526, focusRing: 0x5080b7ff)
        case ("orchid", true): return Colors(page: 0x17101fff, surface: 0x281d32ff, surfaceStrong: 0x3a2948ff, surfaceSoft: 0x211729ff, ink: 0xfaf0ffff, muted: 0xd4bedfff, line: 0x9276a5ff, inverse: 0x241332ff, accent: 0xd8b3f5ff, accentSoft: 0x4b2e60ff, success: 0xbbd7b2ff, navBg: 0x281d32f5, navBorder: 0x9276a5ff, error: 0xffb3acff, shadowInk: 0x00000055, navShadowInk: 0x242e2526, focusRing: 0x9bc7faff)
        default: return colors(palette: defaultPalette, dark: dark)
        }
    }

    public static let fontFamily = "Lexend Deca"
    public static let fontPostScript = "LexendDeca"
    public static let fontSmall: Double = 12.8
    public static let fontBody: Double = 16
    public static let fontTitle: Double = 22.4
    public static let fontTitleWide: Double = 24
    public static let fontHeading: Double = 20
    public static let fontKicker: Double = 13
    public static let fontGroupTitle: Double = 22
    public static let fontNavLabel: Double = 11
    public static let weightRegular: Double = 400
    public static let weightMedium: Double = 500
    public static let weightSemibold: Double = 600
    public static let weightBold: Double = 700
    public static let fontGroupTitleCompact: Double = 17
    public static let space2: Double = 2
    public static let space4: Double = 4
    public static let space8: Double = 8
    public static let space12: Double = 12
    public static let space16: Double = 16
    public static let space24: Double = 24
    public static let space32: Double = 32
    public static let touchTarget: Double = 44
    public static let radius: Double = 23
    public static let radiusInput: Double = 12
    public static let radiusPill: Double = 999
    public static let radiusBubble: Double = 16
    public static let radiusBubbleTail: Double = 3.2
    public static let shadow = Shadow(x: 0, y: 5, blur: 18, color: "shadow-ink", opacity: 1)
    public static let buttonShadow = Shadow(x: 0, y: 2, blur: 2, color: "ink", opacity: 0.2)
    public static let buttonShadowHover = Shadow(x: 0, y: 4, blur: 4, color: "ink", opacity: 0.25)
    public static let buttonShadowPressed = Shadow(x: 0, y: 1, blur: 1, color: "ink", opacity: 0.22)
    public static let easeInOut = Curve(x1: 0.65, y1: 0, x2: 0.35, y2: 1)
    public static let easeOut = Curve(x1: 0.22, y1: 1, x2: 0.36, y2: 1)
    public static let easePress = Curve(x1: 0.2, y1: 0.8, x2: 0.2, y2: 1)
    public static let durationPage: Double = 360
    public static let durationSection: Double = 300
    public static let durationSmall: Double = 220
    public static let durationFade: Double = 200
    public static let durationChrome: Double = 250
    public static let durationFeedback: Double = 180
    public static let durationPress: Double = 140
    public static let durationActive: Double = 90
    public static let sectionShift: Double = 28
    public static let scaleHover: Double = 1.015
    public static let scalePressed: Double = 0.97
    public static let buttonPaddingInline: Double = 19
    public static let buttonPaddingBlock: Double = 11
    public static let buttonLabelSize: Double = 14.4
    public static let buttonLabelWeight: Double = 500
    public static let panelPadding = space24
    public static let navInset = space4
    public static let bubblePaddingInline: Double = 12.8
    public static let sheetRadius: Double = 24
    public static let navShadow = Shadow(x: 0, y: 8, blur: 35, color: "nav-shadow-ink", opacity: 1)
}

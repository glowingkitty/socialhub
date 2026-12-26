// Text sizes, the four settings colours and the shadow of floating things. The palette's colours come
// from `\.theme` as everywhere (`Theme.refined` while the switch is on).
//
// Web counterparts: frontend/src/lib/design/tokens.json ("refined"), frontend/src/lib/refined.css
import SwiftUI
import SocialHubKit

/// Text roles. All of them grow with the system's text size.
enum RefinedText {
    static let title = Font.lexend(RefinedTokens.fontTitle, .semibold, relativeTo: .title2)
    static let groupTitle = Font.lexend(RefinedTokens.fontGroupTitle, .semibold, relativeTo: .title2)
    static let kicker = Font.lexend(RefinedTokens.fontKicker, .medium, relativeTo: .footnote)
    static let body = Font.lexend(RefinedTokens.fontBody)
    static let bodyMedium = Font.lexend(RefinedTokens.fontBody, .medium)
    static let bodyStrong = Font.lexend(RefinedTokens.fontBody, .semibold)
    static let small = Font.lexend(RefinedTokens.fontSmall, relativeTo: .footnote)
    static let smallStrong = Font.lexend(RefinedTokens.fontSmall, .semibold, relativeTo: .footnote)
    static let caption = Font.lexend(RefinedTokens.fontTag, .medium, relativeTo: .subheadline)
    static let value = Font.lexend(RefinedTokens.fontTag, relativeTo: .subheadline)
    static let choice = Font.lexend(RefinedTokens.fontButton, .medium)
    static let choiceOn = Font.lexend(RefinedTokens.fontButton, .semibold)
    static let button = Font.lexend(RefinedTokens.fontButtonLarge, .semibold)
}

/// The colour of a settings row's icon tile, the same on dark and light. A group sets it once for all
/// its rows with `.refinedHue(_:)`.
enum RefinedHue: CaseIterable {
    case you, safety, app, help
    /// Deleting and signing out.
    case danger

    func fill(_ theme: Theme) -> Color {
        switch self {
        case .you: .rgba(RefinedTokens.settingsYou)
        case .safety: .rgba(RefinedTokens.settingsSafety)
        case .app: .rgba(RefinedTokens.settingsApp)
        case .help: .rgba(RefinedTokens.settingsHelp)
        case .danger: theme.error.opacity(0.18)
        }
    }

    func ink(_ theme: Theme) -> Color {
        self == .danger ? theme.error : .rgba(RefinedTokens.settingsTileInk)
    }
}

private struct RefinedHueKey: EnvironmentKey {
    static let defaultValue = RefinedHue.safety
}

private struct RefinedFieldKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

extension EnvironmentValues {
    var refinedHue: RefinedHue {
        get { self[RefinedHueKey.self] }
        set { self[RefinedHueKey.self] = newValue }
    }

    /// The colour of cards, fields and unchosen pills inside a sheet, which follows the sheet's tint
    /// (web `--sheet-field`). Nil outside a sheet: use `theme.surface`.
    var refinedField: Color? {
        get { self[RefinedFieldKey.self] }
        set { self[RefinedFieldKey.self] = newValue }
    }
}

extension View {
    func refinedHue(_ hue: RefinedHue) -> some View { environment(\.refinedHue, hue) }

    /// The shadow of a floating button, the bar or a floating card. Nothing else casts one.
    func refinedFloat(_ shadow: DesignTokens.Shadow = RefinedTokens.floatShadow, when floating: Bool = true) -> some View {
        modifier(RefinedFloat(shadow: shadow, floating: floating))
    }

    /// The pointer's hint on a Mac. On iPhone and iPad it would only repeat the name in VoiceOver.
    @ViewBuilder func refinedTooltip(_ text: String) -> some View {
        #if os(macOS)
        help(text)
        #else
        self
        #endif
    }
}

private struct RefinedFloat: ViewModifier {
    @Environment(\.theme) private var theme
    let shadow: DesignTokens.Shadow
    let floating: Bool

    func body(content: Content) -> some View {
        content.shadow(color: floating ? theme.refined?.shade ?? theme.navShadow : .clear,
                       radius: shadow.blur / 2, x: shadow.x, y: shadow.y)
    }
}

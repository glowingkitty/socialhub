// Lexend Deca everywhere, like the web ("One typeface everywhere"). Sizes are the web's
// computed px values (1rem = 16pt) and scale with Dynamic Type relative to `.body`.
//
// Web counterparts: frontend/src/lib/styles.css (font-family, h1–h3), component CSS font sizes
import SwiftUI
import SocialHubKit

enum LexendWeight {
    case regular, medium, semibold, bold
    init(cssWeight: Double) {
        switch cssWeight {
        case ..<450: self = .regular
        case ..<550: self = .medium
        case ..<650: self = .semibold
        default: self = .bold
        }
    }

    var postScriptName: String {
        switch self {
        case .regular: "\(DesignTokens.fontPostScript)-Regular"
        case .medium: "\(DesignTokens.fontPostScript)-Medium"
        case .semibold: "\(DesignTokens.fontPostScript)-SemiBold"
        case .bold: "\(DesignTokens.fontPostScript)-Bold"
        }
    }
}

extension Font {
    static func lexend(_ size: CGFloat, _ weight: LexendWeight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight.postScriptName, size: size, relativeTo: style)
    }
    /// Fixed size (navigation labels, badges) where the web layout does not grow either.
    static func lexendFixed(_ size: CGFloat, _ weight: LexendWeight = .regular) -> Font {
        .custom(weight.postScriptName, fixedSize: size)
    }
}

/// Shared text roles measured from the rendered web app (402pt wide phone).
enum TextRole {
    /// Group kicker: 13px / 600 / muted ("Close friends nearby").
    static let kicker = Font.lexend(DesignTokens.fontKicker, LexendWeight(cssWeight: DesignTokens.weightSemibold), relativeTo: .footnote)
    /// Group title: 22px / 700 ("Berlin").
    static let groupTitle = Font.lexend(DesignTokens.fontGroupTitle, LexendWeight(cssWeight: DesignTokens.weightBold), relativeTo: .title2)
    static let body = Font.lexend(DesignTokens.fontBody, .regular)
    static let bodyMedium = Font.lexend(DesignTokens.fontBody, .medium)
    static let navLabel = Font.lexendFixed(DesignTokens.fontNavLabel, LexendWeight(cssWeight: DesignTokens.weightSemibold))
    static let navLabelActive = Font.lexendFixed(DesignTokens.fontNavLabel, LexendWeight(cssWeight: DesignTokens.weightBold))
}

// Lexend Deca everywhere, like the web ("One typeface everywhere"). Sizes are the web's
// computed px values (1rem = 16pt) and scale with Dynamic Type relative to `.body`.
//
// Web counterparts: frontend/src/lib/styles.css (font-family, h1–h3), component CSS font sizes
import SwiftUI

enum LexendWeight {
    case regular, medium, semibold, bold
    var postScriptName: String {
        switch self {
        case .regular: "LexendDeca-Regular"
        case .medium: "LexendDeca-Medium"
        case .semibold: "LexendDeca-SemiBold"
        case .bold: "LexendDeca-Bold"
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
    static let kicker = Font.lexend(13, .semibold, relativeTo: .footnote)
    /// Group title: 22px / 700 ("Berlin").
    static let groupTitle = Font.lexend(22, .bold, relativeTo: .title2)
    static let body = Font.lexend(16, .regular)
    static let bodyMedium = Font.lexend(16, .medium)
    static let navLabel = Font.lexendFixed(11, .semibold)
    static let navLabelActive = Font.lexendFixed(11, .bold)
}

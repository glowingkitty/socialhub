// Collection widths, tile grids and pointer feedback.
// Web counterpart: frontend/src/lib/components/CollectionLayout.css.
import SwiftUI
import SocialHubKit

enum CollectionLayout {
    static let maxWidth: CGFloat = 1280
    static let postsListMaxWidth: CGFloat = 720
    static let gap: CGFloat = 12
    static let gutter: CGFloat = 14
    static let splitGutter: CGFloat = 24
    static let hover = Animation.easeOut(duration: 0.18)

    static func width(in available: CGFloat, inset: CGFloat) -> CGFloat {
        min(maxWidth, max(0, available - 2 * inset))
    }

    static func columns(for width: CGFloat) -> Int {
        width >= 768 ? 3 : 2
    }

    /// Card columns for a list `width` wide: one on phones, two from 700pt, more only when two
    /// cards would each be wider than 640pt (kit CollectionLayoutRule; web CollectionLayout.css).
    static func cardColumns(for width: CGFloat) -> Int {
        CollectionLayoutRule.cardColumns(for: Double(width))
    }

    static func tracks(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: gap, alignment: .top), count: count)
    }
}

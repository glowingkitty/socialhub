// Columns, map and gaps of the refined Events and Spaces lists.
// Web counterparts: frontend/src/lib/components/CollectionLayout.css, SectionOverview.css, ItemCard.css (refined)
import Foundation

public struct RefinedListLayout: Hashable, Sendable {
    /// The list's own width, and whether it is the column beside an open item.
    public let width: CGFloat
    public let beside: Bool
    public init(width: CGFloat, beside: Bool) { self.width = width; self.beside = beside }

    /// The map's lower end fades into the page; the first heading stands on it.
    public static let fade: CGFloat = 44
    public static let overlap: CGFloat = 18

    private var medium: Bool { !beside && width >= 700 }
    private var wide: Bool { !beside && width >= 1200 }

    public var columns: Int { wide ? 3 : medium ? 2 : 1 }
    public var gap: CGFloat { medium ? 16 : 12 }
    public var gutter: CGFloat { wide ? 80 : medium ? 24 : 16 }
    public var mapHeight: CGFloat { beside ? 220 : wide ? 330 : medium ? 300 : 250 }
    public var pictureHeight: CGFloat { beside ? 130 : 168 }
}

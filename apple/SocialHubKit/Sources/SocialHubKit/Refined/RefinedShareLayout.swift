// Sizes of "Share my profile" in the refined design. The code takes the height that is left, so the page
// fits without scrolling. All values count from the top of the window.
//
// Web counterpart: frontend/src/lib/components/ShareLook.css
import Foundation

public struct RefinedShareLayout: Equatable, Sendable {
    /// Upper edge of the close button and the switch.
    public var above: Double
    /// Between the switch and the code.
    public var lead: Double
    public var gap: Double
    public var below: Double
    /// Side of the code (and of the camera).
    public var square: Double
    /// The large coloured circle behind the page: its width and its lowest point.
    public var circle: Double
    public var circleEnd: Double
    /// A phone on its side: the code stands left of everything else.
    public var beside: Bool

    public static let control = 52.0

    public init(width: Double, height: Double, safeTop: Double = 0, safeBottom: Double = 0, meeting: Bool = false, pending: Bool = false) {
        beside = width >= 560 && height <= 560
        let low = height <= 640
        var top = 16.0
        circle = 900
        circleEnd = 515
        gap = 24
        lead = 34
        if width >= 900 {
            (top, gap, lead, circle, circleEnd) = (20, 18, 14, 2100, 520)
        } else if width >= 700 {
            (top, gap, lead, circle, circleEnd) = (28, 30, min(150, max(14, height - 1030)), 1700, 770)
        }
        if low { (gap, lead) = (12, 14) }
        if beside { (top, gap, lead, circle, circleEnd) = (12, 12, 12, 2100, height * 0.6) }
        above = max(top, safeTop)
        below = max(20, safeBottom)
        let extra = (meeting ? 64 + gap : 0) + (pending ? 44 + gap : 0)
        let left = height - (above + Self.control + lead + 34 + 60 + 2 * gap + extra + below)
        if beside {
            square = min(320, max(180, height - 100))
        } else if width >= 900 {
            square = min(416, max(200, left))
        } else if width >= 700 {
            square = min(456, max(200, left))
        } else {
            square = min(width - 32, max(180, min(width - 48, left, 342)))
        }
    }
}

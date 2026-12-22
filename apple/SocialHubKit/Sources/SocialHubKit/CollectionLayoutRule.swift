// How many event and space cards sit side by side (AGENTS.md "Layouts follow the available
// width"): the list's own width decides, never the window or the orientation.
// Web counterpart: frontend/src/lib/components/CollectionLayout.css (`.collection-card-list`).
import Foundation

public enum CollectionLayoutRule {
    /// Two cards side by side from this list width: iPad portrait and landscape, Mac windows.
    public static let twoCardColumnsFrom = 700.0
    /// A third (fourth …) column only once two cards would each be wider than this.
    public static let cardMaxWidth = 640.0
    /// The gap between cards (CollectionLayout.gap, web `--collection-gap`).
    public static let gap = 12.0

    /// One column below `twoCardColumnsFrom`, then as many as keep each card at most `cardMaxWidth`.
    public static func cardColumns(for width: Double) -> Int {
        guard width >= twoCardColumnsFrom else { return 1 }
        return max(2, Int(((width + gap) / (cardMaxWidth + gap)).rounded(.up)))
    }
}

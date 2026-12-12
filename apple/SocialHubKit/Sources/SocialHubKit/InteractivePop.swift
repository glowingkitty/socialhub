// The interactive back swipe's geometry (owner, 12 Dec 2026; app Shell/InteractivePop.swift):
// shared numbers with the web (frontend/src/lib/edge-swipe-geometry.ts), tested on both sides.
import Foundation

public enum InteractivePop {
    /// Where the page behind starts (as a share of the width), like UIKit's parallax.
    public static let parallax: Double = 0.3
    /// The dimming of the page behind at the start of the swipe.
    public static let dim: Double = 0.12

    /// Back if released past half the width, or flicked towards the right fast enough (points
    /// per second), and never when flicked back towards the left.
    public static func commits(translation: Double, velocity: Double, width: Double) -> Bool {
        guard width > 0, translation > 0 else { return false }
        if velocity > 500 { return true }
        if velocity < -300 { return false }
        return translation > width * 0.5
    }

    /// The page behind: from -30% of the width to 0 as the page in front leaves.
    public static func behindOffset(drag: Double, width: Double) -> Double {
        -(width - min(max(drag, 0), width)) * parallax
    }

    /// 0 at the start, 1 with the page fully out.
    public static func progress(drag: Double, width: Double) -> Double {
        width > 0 ? min(max(drag / width, 0), 1) : 0
    }
}

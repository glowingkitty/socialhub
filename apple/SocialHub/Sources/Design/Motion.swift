// Motion tokens. Page transitions ease in and out (speed up, then slow down) and only move
// or fade; with Reduce Motion they become short crossfades, like the web under
// prefers-reduced-motion. UI tests launch with -SHReduceMotion to finish motion at once.
//
// Web counterparts: frontend/src/lib/motion.ts, frontend/src/App.tsx (AnimatedSections),
// frontend/src/lib/styles.css (button press feedback)
import SwiftUI
import SocialHubKit

enum Motion {
    static let page = animation(DesignTokens.easeInOut, milliseconds: DesignTokens.durationPage)
    static let section = animation(DesignTokens.easeInOut, milliseconds: DesignTokens.durationSection)
    static let sectionShift: CGFloat = DesignTokens.sectionShift
    static let small = animation(DesignTokens.easeInOut, milliseconds: DesignTokens.durationSmall)
    static let chrome = animation(DesignTokens.easeInOut, milliseconds: DesignTokens.durationChrome)
    static let fade = Animation.easeInOut(duration: DesignTokens.durationFade / 1000)
    static let press = animation(DesignTokens.easePress, milliseconds: DesignTokens.durationPress)
    static let chatOpening = animation(DesignTokens.easeOut, milliseconds: DesignTokens.durationSmall)
    static let easeOut = animation(DesignTokens.easeOut, milliseconds: DesignTokens.durationPage)
    /// A card that legitimately changes size (the composer expanding, an attachment row appearing)
    /// springs instead of jumping (owner, 22 Dec 2026).
    static let resize = Animation.spring(response: 0.35, dampingFraction: 0.86)

    private static func animation(_ curve: DesignTokens.Curve, milliseconds: Double) -> Animation {
        .timingCurve(curve.x1, curve.y1, curve.x2, curve.y2, duration: milliseconds / 1000)
    }

    /// True when the system or the test launch argument asks for reduced motion.
    static var forcedReduced: Bool { ProcessInfo.processInfo.arguments.contains("-SHReduceMotion") }

    static func page(reduced: Bool) -> Animation { reduced ? fade : page }
    static func section(reduced: Bool) -> Animation { reduced ? fade : section }
    static func small(reduced: Bool) -> Animation { reduced ? fade : small }
    static func chrome(reduced: Bool) -> Animation { reduced ? fade : chrome }
}

private struct ReducedMotionKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// System Reduce Motion or the UI-test override.
    var reducedMotion: Bool {
        get { self[ReducedMotionKey.self] }
        set { self[ReducedMotionKey.self] = newValue }
    }
}

/// Wraps `withAnimation` so callers pick the reduced-motion variant automatically.
@MainActor
func animate(_ reduced: Bool, _ animation: (Bool) -> Animation, _ body: () -> Void) {
    withAnimation(animation(reduced), body)
}

// Motion tokens. Page transitions ease in and out (speed up, then slow down) and only move
// or fade; with Reduce Motion they become short crossfades, like the web under
// prefers-reduced-motion. UI tests launch with -SHReduceMotion to finish motion at once.
//
// Web counterparts: frontend/src/lib/motion.ts, frontend/src/App.tsx (AnimatedSections),
// frontend/src/lib/styles.css (button press feedback)
import SwiftUI

enum Motion {
    /// cubic-bezier(0.65, 0, 0.35, 1), 360 ms: detail pages and panels sliding in/out.
    static let page = Animation.timingCurve(0.65, 0, 0.35, 1, duration: 0.36)
    /// Section switch: 300 ms, 28pt slide plus fade.
    static let section = Animation.timingCurve(0.65, 0, 0.35, 1, duration: 0.30)
    static let sectionShift: CGFloat = 28
    /// 220 ms: FAB show/hide, small reveals.
    static let small = Animation.timingCurve(0.65, 0, 0.35, 1, duration: 0.22)
    static let chrome = Animation.timingCurve(0.65, 0, 0.35, 1, duration: 0.25)
    /// Reduced-motion replacement: 200 ms crossfade.
    static let fade = Animation.easeInOut(duration: 0.2)
    /// cubic-bezier(.2,.8,.2,1) 140 ms: button press scale.
    static let press = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.14)
    /// cubic-bezier(0.22, 1, 0.36, 1): continuing a finger movement.
    static let easeOut = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.36)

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

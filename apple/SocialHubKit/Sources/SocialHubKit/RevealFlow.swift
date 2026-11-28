// Add contact: the scanner ↔ contact form transition. One progress value (0 = the scanner,
// 1 = the form) drives both views: the scanner's content lifts out and fades, the form rises and
// fades in, and the sheet's big circle travels up into the form's header circle. A drag sets the
// value directly (both ways); on release, a tap or after a scan it eases to the nearer end from
// wherever it is, so there is never a jump. Reduce Motion keeps only the fades.
//
// The layout numbers each view derives from the progress live here too, so the app only applies
// them and the kit tests check them.
//
// Web counterparts: frontend/src/lib/reveal-flow.ts, frontend/src/lib/pages/AddContactPage.css
// (".add-view[data-transitioning]" rules), frontend/src/lib/pages/AddContactPage.tsx (flowMove, flowUp)
import Foundation

public enum RevealFlow {
    /// How far (fraction of the panel height) a drag travels for the whole transition.
    public static let travel = 0.6
    /// The form's header circle sits this far above the content top (web 26.5rem).
    public static let headerCircleTop = -424.0
    /// A release faster than this (points per millisecond) decides the direction by itself.
    public static let flingVelocity = 0.45

    public static func easeOutCubic(_ t: Double) -> Double {
        let clamped = min(1, max(0, t))
        return 1 - pow(1 - clamped, 3)
    }

    public static func clamp(_ value: Double) -> Double { min(1, max(0, value)) }

    /// The progress during a drag that started at `start`; `dy` is the finger's vertical
    /// movement (down is positive) in a panel `height` points high.
    public static func dragProgress(start: Double, dy: Double, height: Double) -> Double {
        clamp(start - dy / max(1, height * travel))
    }

    /// Where a released drag settles: a fling decides, otherwise the nearer end (past 0.4 goes
    /// to the form). `velocity` in points per millisecond, down positive.
    public static func releaseTarget(progress: Double, velocity: Double, cancelled: Bool = false) -> Double {
        if cancelled { return 0 }
        return velocity < -flingVelocity || (velocity <= flingVelocity && progress > 0.4) ? 1 : 0
    }

    /// One eased run from `from` to `to`, read with any clock (seconds since its start).
    public struct Animation: Equatable, Sendable {
        public var from: Double
        public var to: Double
        /// Seconds.
        public var duration: Double

        /// A fling (`velocity` in points per millisecond) shortens the remaining time; Reduce
        /// Motion uses the 200 ms fade as its base (web `animateReveal`).
        public init(from: Double, to: Double, velocity: Double = 0, reduced: Bool = false) {
            self.from = from
            self.to = to
            let distance = abs(to - from)
            let base = reduced ? 200.0 : 380.0
            duration = distance == 0 ? 0 : max(90, base * distance / (1 + min(2, abs(velocity)))) / 1000
        }

        public func value(at elapsed: Double) -> Double {
            guard duration > 0 else { return to }
            return from + (to - from) * RevealFlow.easeOutCubic(elapsed / duration)
        }

        public func isFinished(at elapsed: Double) -> Bool { elapsed >= duration }
    }

    /// What each part of the two views shows at one progress value.
    public struct Layout: Equatable, Sendable {
        /// Scanner content (camera, texts, search) offset and opacity.
        public var scannerOffset: Double
        public var scannerOpacity: Double
        /// The sheet's circle offset and its text's opacity.
        public var circleOffset: Double
        public var sheetTextOpacity: Double
        /// The whole sheet's opacity (only Reduce Motion fades it).
        public var sheetOpacity: Double
        /// The form layer's offset and opacity.
        public var formOffset: Double
        public var formOpacity: Double
        /// The form's own header circle is hidden while the sheet's circle stands in for it.
        public var formCircleHidden: Bool
    }

    /// The layout at `progress` in a panel `height` points high whose sheet starts at `sheetTop`.
    public static func layout(progress raw: Double, height: Double, sheetTop: Double, reduced: Bool) -> Layout {
        let progress = clamp(raw)
        let lift = -height * travel
        let circleTravel = headerCircleTop - sheetTop
        return Layout(
            scannerOffset: reduced ? 0 : progress * lift,
            scannerOpacity: max(0, 1 - progress * 1.6),
            circleOffset: reduced ? 0 : progress * circleTravel,
            sheetTextOpacity: reduced ? 1 : max(0, 1 - progress * 2.5),
            sheetOpacity: reduced ? 1 - progress : 1,
            formOffset: reduced ? 0 : (1 - progress) * 0.3 * height,
            formOpacity: progress,
            formCircleHidden: !reduced
        )
    }
}

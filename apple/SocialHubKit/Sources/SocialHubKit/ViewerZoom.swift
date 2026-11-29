// The full-screen media viewer's zoom rules, shared by the post and the chat viewer (Marco, 29 Nov
// 2026: chat photos and videos behave exactly like posts). A pinch that opens a viewer hands its
// scale over (`handOff`), so the viewer starts at that zoom and the pinch carries on.
//
// Web counterparts: frontend/src/lib/components/viewer-gestures.ts (maximumZoom, double-tap 2.5,
// clamped pan), frontend/src/lib/pinch-navigation.ts (thresholds, takePinchOpen);
// tests: frontend/tests/flows/chat-pinch.spec.ts, pinch-navigation.spec.ts
import Foundation

public enum ViewerZoom {
    public static let maximum = 4.0
    public static let doubleTap = 2.5
    /// A pinch past these opens a surface / closes a viewer at fit.
    public static let openThreshold = 1.15
    public static let closeThreshold = 0.85

    public static func clamp(_ scale: Double) -> Double { min(max(1, scale), maximum) }

    /// What a finished pinch does to a viewer at `current` zoom: close it (pinched below fit) or
    /// zoom to the clamped result. Only a pinch that started at fit closes; a zoomed photo pinched
    /// far in comes back to fit and stays open, so a zoom never turns into a surprise close
    /// (Marco, 29 Nov 2026; web: viewer-gestures.ts `dismissZoom`).
    public enum Outcome: Equatable { case close, zoom(Double) }
    public static func afterPinch(current: Double, magnification: Double) -> Outcome {
        let next = current * magnification
        return current <= 1 && next <= closeThreshold ? .close : .zoom(clamp(next))
    }

    /// Double tap: in to 2.5×, or back to fit.
    public static func toggled(_ scale: Double) -> Double { scale > 1 ? 1 : doubleTap }

    /// Panning stays inside the zoomed media.
    public static func bounded(x: Double, y: Double, scale: Double, viewport: (width: Double, height: Double),
                               fitted: (width: Double, height: Double)) -> (x: Double, y: Double) {
        let maxX = max(0, (fitted.width * scale - viewport.width) / 2)
        let maxY = max(0, (fitted.height * scale - viewport.height) / 2)
        return (min(max(x, -maxX), maxX), min(max(y, -maxY), maxY))
    }

    // MARK: Pinch handoff

    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var opening: (scale: Double, at: Date)?
    }
    private static let box = Box()

    /// The pinch that is opening a viewer.
    public static func handOff(_ scale: Double, at date: Date = Date()) {
        box.lock.withLock { box.opening = (scale, date) }
    }
    /// The viewer's starting zoom: the opening pinch's (if it just happened), once.
    public static func takeOpening(now: Date = Date()) -> Double? {
        box.lock.withLock {
            defer { box.opening = nil }
            guard let opening = box.opening, now.timeIntervalSince(opening.at) < 1.5, opening.scale > 1 else { return nil }
            return clamp(opening.scale)
        }
    }
}

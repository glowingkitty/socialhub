// Interactive back swipe for full-screen pages on phones (owner, 12 Dec 2026): an edge swipe
// from the left drags the page out with the finger while the page behind it slides in, like
// UINavigationController's interactive pop. Released past half the width (or flicked), it goes
// back; otherwise it snaps back. The shell's own route stack (AppShell) stays the navigation
// history; this is only the gesture and the geometry.
//
// iOS uses UIScreenEdgePanGestureRecognizer (the recognizer the system's navigation uses), so a
// touch that starts away from the edge never sees it, taps on the back button still work, and
// scroll views, chat row swipes and swipe-to-reply wait for it to fail. macOS keeps a drag from
// the window's left edge (edge-swipe back is an allowed platform difference there).
//
// Web counterpart: frontend/src/lib/components/EdgeSwipeBack.tsx (touch devices).
import SwiftUI
import SocialHubKit
#if canImport(UIKit)
import UIKit
#endif

extension View {
    /// The edge swipe: `changed` with the finger's travel (0 or more), `ended` with the travel and
    /// the horizontal speed (points per second).
    func interactivePop(enabled: Bool, changed: @escaping (CGFloat) -> Void,
                        ended: @escaping (CGFloat, CGFloat) -> Void) -> some View {
#if os(iOS)
        // A UIKit recognizer attaches with gesture(_:) (highPriorityGesture takes only SwiftUI
        // gestures); its delegate below gives it priority over scroll views and row swipes.
        gesture(EdgePan(enabled: enabled, changed: changed, ended: ended))
#else
        gesture(DragGesture(minimumDistance: 12)
            .onChanged { value in
                if enabled, value.startLocation.x < 24 { changed(max(0, value.translation.width)) }
            }
            .onEnded { value in
                guard enabled, value.startLocation.x < 24 else { return }
                let speed = (value.predictedEndTranslation.width - value.translation.width) * 4
                ended(max(0, value.translation.width), speed)
            }, including: enabled ? .all : .subviews)
#endif
    }
}

#if os(iOS)
private struct EdgePan: UIGestureRecognizerRepresentable {
    let enabled: Bool
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIScreenEdgePanGestureRecognizer {
        let pan = UIScreenEdgePanGestureRecognizer()
        pan.edges = .left
        pan.delegate = context.coordinator
        pan.isEnabled = enabled
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIScreenEdgePanGestureRecognizer, context: Context) {
        recognizer.isEnabled = enabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIScreenEdgePanGestureRecognizer, context: Context) {
        let translation = max(0, recognizer.translation(in: recognizer.view).x)
        switch recognizer.state {
        case .began, .changed: changed(translation)
        case .ended: ended(translation, recognizer.velocity(in: recognizer.view).x)
        case .cancelled, .failed: ended(0, 0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// Scroll views, the chat list's row swipes and swipe-to-reply wait for the edge swipe to
        /// fail (it fails at once for touches away from the edge), like the system's back swipe.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && !(other is UIScreenEdgePanGestureRecognizer)
        }
    }
}
#endif

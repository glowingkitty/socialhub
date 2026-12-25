// While a text grows, the page follows it: this view, behind the row of buttons below the text,
// moves the page just far enough to stay above the keyboard. SwiftUI's own `scrollTo` does not count
// the keyboard: the row behind it was "visible" and nothing moved (Tier 1 51805555415).
// Browsers scroll the cursor into view themselves, so the web has no counterpart.
#if os(iOS)
import SwiftUI
import UIKit

struct KeepAboveKeyboard: UIViewRepresentable {
    /// Goes up with each change at the end of the text.
    var request: Int
    /// The docked keyboard's top in the window; nil without one (hardware or floating keyboard).
    var keyboardTop: CGFloat?

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.isUserInteractionEnabled = false
        view.handled = request
        return view
    }

    func updateUIView(_ view: Probe, context: Context) {
        view.keyboardTop = keyboardTop
        guard request != view.handled else { return }
        view.handled = request
        view.follow()
    }

    final class Probe: UIView {
        static let gap: CGFloat = 8
        var handled = 0
        var keyboardTop: CGFloat?
        private var pending = false

        /// After the layout that the new text causes, and once more when the field has settled.
        func follow() {
            guard !pending else { return }
            pending = true
            DispatchQueue.main.async { [weak self] in self?.moveIntoView() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.pending = false
                self?.moveIntoView()
            }
        }

        private func moveIntoView() {
            guard let window, let keyboardTop else { return }
            var parent = superview
            while let view = parent, !(view is UIScrollView) { parent = view.superview }
            guard let scroll = parent as? UIScrollView, !scroll.isTracking else { return }
            window.layoutIfNeeded()
            let hidden = convert(bounds, to: window).maxY + Self.gap - keyboardTop
            guard hidden > 0.5 else { return }
            let last = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
            let target = min(scroll.contentOffset.y + hidden, max(scroll.contentOffset.y, last))
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: target), animated: false)
        }
    }
}
#endif

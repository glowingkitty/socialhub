// Web counterparts: frontend/src/lib/use-crop-viewport.ts and crop-viewport.ts.
import SwiftUI
import SocialHubKit
#if os(iOS)
import UIKit
import UIKit.UIGestureRecognizerSubclass
#else
import AppKit
#endif

/// The input surface fills the stable stage. Its content renders the photo beneath the frame.
struct CropViewport<Content: View>: View {
    @Environment(\.reducedMotion) private var reducedMotion
    @Binding var crop: PhotoCrop
    let frame: CGRect
    var enabled = true
    @ViewBuilder let content: (PhotoCrop) -> Content
    @State private var stretch: PhotoCrop?

    var body: some View {
        content(enabled ? stretch ?? crop : crop)
            .overlay {
                if enabled, frame.width > 0, frame.height > 0 {
                    CropInputSurface(input: input).accessibilityHidden(true)
                }
            }
            .onChange(of: enabled) { _, _ in stretch = nil }
    }

    private func input(_ event: CropInput) {
        func normalized(_ p: CGPoint) -> CGPoint {
            CGPoint(x: (p.x - frame.minX) / frame.width, y: (p.y - frame.minY) / frame.height)
        }
        let settle = reducedMotion ? nil : Animation.easeOut(duration: 0.16)
        switch event {
        case let .transform(from, to, scale, elastic):
            let result = CropViewportMath.transform(crop, from: normalized(from), to: normalized(to), scale: scale)
            crop = result.crop
            stretch = elastic && !reducedMotion ? result.stretch : nil
        case let .toggle(location):
            let anchor = normalized(location)
            let extent = max(crop.width, crop.height)
            withAnimation(settle) {
                crop = CropViewportMath.transform(crop, from: anchor, to: anchor, scale: extent >= 0.99 ? 2 : extent).crop
                stretch = nil
            }
        case .end:
            withAnimation(settle) { stretch = nil }
        }
    }
}

struct CropViewportImage: View {
    let image: CGImage
    let crop: PhotoCrop
    let frame: CGRect

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.high)
            .frame(width: frame.width, height: frame.height)
            .scaleEffect(x: 1 / crop.width, y: 1 / crop.height, anchor: .topLeading)
            .offset(x: frame.minX - frame.width * crop.x / crop.width,
                    y: frame.minY - frame.height * crop.y / crop.height)
    }
}

private enum CropInput {
    case transform(CGPoint, CGPoint, Double, Bool)
    case toggle(CGPoint)
    case end
}

#if os(iOS)
private struct CropInputSurface: UIViewRepresentable {
    let input: (CropInput) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isMultipleTouchEnabled = true
        view.addGestureRecognizer(context.coordinator)
        let trackpad = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Recognizer.trackpadPinch(_:)))
        trackpad.delegate = context.coordinator
        view.addGestureRecognizer(trackpad)
        return view
    }

    func makeCoordinator() -> Recognizer { Recognizer(target: nil, action: nil) }
    func updateUIView(_ view: UIView, context: Context) { context.coordinator.input = input }

    // Track both fingers in one recognizer so pan and pinch never write competing crop states.
    final class Recognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
        var input: ((CropInput) -> Void)?
        private var trackpadAnchor: CGPoint?
        private var fingers: [UITouch] = []
        private var previous: (center: CGPoint, distance: CGFloat)?
        private var tap = false

        // iPad trackpads deliver transform events through UIKit's built-in recognizer.
        // Screen touches belong to the combined pan/pinch recognizer below.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive event: UIEvent) -> Bool {
            event.type == .transform
        }

        @objc func trackpadPinch(_ gesture: UIPinchGestureRecognizer) {
            switch gesture.state {
            case .began, .changed:
                let location = gesture.location(in: gesture.view)
                let previous = gesture.state == .began ? location : trackpadAnchor ?? location
                input?(.transform(previous, location, Double(gesture.scale), true))
                trackpadAnchor = location
                gesture.scale = 1
            case .ended, .cancelled, .failed:
                trackpadAnchor = nil
                input?(.end)
            default: break
            }
        }

        private func geometry() -> (center: CGPoint, distance: CGFloat)? {
            guard let first = fingers.first?.location(in: view) else { return nil }
            guard fingers.count == 2 else { return (first, 1) }
            let second = fingers[1].location(in: view)
            return (CGPoint(x: (first.x + second.x) / 2, y: (first.y + second.y) / 2),
                    max(1, hypot(second.x - first.x, second.y - first.y)))
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if fingers.isEmpty { tap = touches.count == 1 }
            fingers.append(contentsOf: touches.prefix(2 - fingers.count))
            if fingers.count > 1 { tap = false }
            previous = geometry()
            state = state == .possible ? .began : .changed
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard fingers.contains(where: touches.contains), let previous, let next = geometry() else { return }
            if tap, hypot(next.center.x - previous.center.x, next.center.y - previous.center.y) <= 4 { return }
            tap = false
            self.previous = next
            input?(.transform(previous.center, next.center, Double(next.distance / previous.distance), true))
            state = .changed
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            let ended = fingers.filter(touches.contains)
            fingers.removeAll(where: touches.contains)
            previous = geometry()
            guard fingers.isEmpty else { return }
            if tap, let touch = ended.first, touch.tapCount == 2 {
                input?(.toggle(touch.location(in: view)))
            }
            input?(.end)
            state = .ended
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            input?(.end)
            state = .cancelled
        }

        override func reset() {
            super.reset()
            fingers.removeAll()
            previous = nil
            tap = false
        }
    }
}
#else
private struct CropInputSurface: NSViewRepresentable {
    let input: (CropInput) -> Void
    func makeNSView(context: Context) -> InputView { InputView() }
    func updateNSView(_ view: InputView, context: Context) { view.input = input }

    final class InputView: NSView {
        var input: ((CropInput) -> Void)?
        private var previous: CGPoint?
        private var pinchAnchor: CGPoint?
        private var dragged = false

        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        private func location(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

        override func mouseDown(with event: NSEvent) {
            previous = location(event)
            dragged = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let previous else { return }
            let next = location(event)
            if !dragged, hypot(next.x - previous.x, next.y - previous.y) <= 4 { return }
            dragged = true
            self.previous = next
            input?(.transform(previous, next, 1, true))
        }

        override func mouseUp(with event: NSEvent) {
            if !dragged, event.clickCount == 2 { input?(.toggle(location(event))) }
            previous = nil
            input?(.end)
        }

        override func magnify(with event: NSEvent) {
            let location = location(event)
            if event.phase == .ended || event.phase == .cancelled {
                pinchAnchor = nil
                input?(.end)
                return
            }
            let previous = event.phase == .began ? location : pinchAnchor ?? location
            input?(.transform(previous, location, 1 + event.magnification, true))
            pinchAnchor = location
            if event.phase.isEmpty { input?(.end) }
        }

        override func smartMagnify(with event: NSEvent) { input?(.toggle(location(event))) }

        override func scrollWheel(with event: NSEvent) {
            let anchor = location(event)
            let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 16)
            input?(.transform(anchor, anchor, exp(Double(min(250, max(-250, delta))) / 400.0), false))
        }
    }
}
#endif

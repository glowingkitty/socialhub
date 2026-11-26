// Small platform seams so iOS and the native macOS build share every view: full-screen
// presentation (iOS fullScreenCover, a sized sheet on macOS where covers do not exist), the
// pasteboard, and images decoded from data. iOS behaviour is unchanged.
//
// Web counterparts: none (native platform adapters).
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension View {
    func onPinchOpen(_ action: @escaping () -> Void) -> some View {
#if os(iOS)
        gesture(ContentPinchGesture(direction: .outward, action: action))
#else
        highPriorityGesture(MagnifyGesture(minimumScaleDelta: 0.10).onEnded { value in
            if value.magnification >= 1.15 { action() }
        })
#endif
    }

    func onPinchClose(enabled: Bool, _ action: @escaping () -> Void) -> some View {
#if os(iOS)
        gesture(ContentPinchGesture(direction: .inward, action: { if enabled { action() } }))
#else
        highPriorityGesture(MagnifyGesture(minimumScaleDelta: 0.10).onEnded { value in
            if enabled && value.magnification <= 0.85 { action() }
        }, including: enabled ? .all : .subviews)
#endif
    }
}

#if os(iOS)
private struct ContentPinchGesture: UIGestureRecognizerRepresentable {
    enum Direction { case inward, outward }
    let direction: Direction
    let action: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Delegate { Delegate() }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let recognizer = UIPinchGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.cancelsTouchesInView = false
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        guard recognizer.state == .ended else { return }
        let matched = direction == .outward ? recognizer.scale >= 1.15 : recognizer.scale <= 0.85
        if matched { action() }
    }

    final class Delegate: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
#endif

extension View {
    /// iOS: `fullScreenCover(item:)`. macOS: a sheet sized like a large window (platform fallback).
    func coverPresentation<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        #if os(iOS)
        return fullScreenCover(item: item, onDismiss: onDismiss) { value in
            content(value).holdsShellControls()
        }
        #else
        return sheet(item: item, onDismiss: onDismiss) { value in
            content(value).frame(minWidth: 720, idealWidth: 1000, minHeight: 600, idealHeight: 760).holdsShellControls()
        }
        #endif
    }

    /// iOS: `fullScreenCover(isPresented:)`. macOS: a sheet sized like a large window.
    func coverPresentation<Content: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        #if os(iOS)
        return fullScreenCover(isPresented: isPresented) {
            content().holdsShellControls()
        }
        #else
        return sheet(isPresented: isPresented) {
            content().frame(minWidth: 720, idealWidth: 1000, minHeight: 600, idealHeight: 760).holdsShellControls()
        }
        #endif
    }
}

@MainActor
enum Pasteboard {
    /// Copies plain text; false where no pasteboard is available.
    @discardableResult
    static func copy(_ text: String) -> Bool {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        return true
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(text, forType: .string)
        #else
        return false
        #endif
    }
}

enum PlatformImage {
    static func hasAsset(_ name: String) -> Bool {
        #if canImport(UIKit)
        UIImage(named: name) != nil
        #elseif canImport(AppKit)
        NSImage(named: NSImage.Name(name)) != nil
        #else
        false
        #endif
    }

    static func size(ofAsset name: String) -> CGSize? {
        #if canImport(UIKit)
        UIImage(named: name)?.size
        #elseif canImport(AppKit)
        NSImage(named: NSImage.Name(name))?.size
        #else
        nil
        #endif
    }

    /// A SwiftUI image from encoded image data (JPEG/PNG/HEIC), or nil.
    static func image(_ data: Data?) -> Image? {
        guard let data else { return nil }
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return nil }
        return Image(uiImage: image)
        #elseif canImport(AppKit)
        guard let image = NSImage(data: data) else { return nil }
        return Image(nsImage: image)
        #else
        return nil
        #endif
    }
}

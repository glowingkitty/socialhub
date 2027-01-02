// Small platform seams so iOS and the native macOS build share every view: full-screen
// presentation (iOS fullScreenCover and an in-window overlay on macOS), the
// pasteboard, and images decoded from data. iOS behaviour is unchanged.
//
// Web counterparts: none (native platform adapters).
import SwiftUI
import SocialHubKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension View {
    func onPinchOpen(enabled: Bool = true, _ action: @escaping () -> Void) -> some View {
#if os(iOS)
        // The opening pinch's scale goes to the viewer it opens (ViewerZoom), so a photo or
        // video opens already zoomed and the pinch carries on (posts and chats alike).
        gesture(ContentPinchGesture(finished: { if enabled && $0 >= ViewerZoom.openThreshold { ViewerZoom.handOff(Double($0)); action() } }))
#else
        highPriorityGesture(MagnifyGesture(minimumScaleDelta: 0.10).onEnded { value in
            if enabled && value.magnification >= ViewerZoom.openThreshold { ViewerZoom.handOff(Double(value.magnification)); action() }
        }, including: enabled ? .all : .none)
#endif
    }

    func onPeoplePinch(_ changed: @escaping (CGFloat) -> Void) -> some View {
#if os(iOS)
        // The UIKit recognizer allows simultaneous recognition through its delegate.
        gesture(ContentPinchGesture(finished: changed))
#else
        simultaneousGesture(MagnifyGesture(minimumScaleDelta: 0.10).onEnded { changed($0.magnification) })
#endif
    }

    func onPinchClose(enabled: Bool, _ action: @escaping () -> Void) -> some View {
#if os(iOS)
        gesture(ContentPinchGesture(finished: { if enabled && $0 <= 0.85 { action() } }))
#else
        highPriorityGesture(MagnifyGesture(minimumScaleDelta: 0.10).onEnded { value in
            if enabled && value.magnification <= 0.85 { action() }
        }, including: enabled ? .all : .subviews)
#endif
    }

#if os(iOS)
    func onTrackedPinch(changed: @escaping (CGFloat) -> Void, finished: @escaping (CGFloat) -> Void) -> some View {
        gesture(ContentPinchGesture(changed: changed, finished: finished))
    }
#endif
}

#if os(iOS)
private struct ContentPinchGesture: UIGestureRecognizerRepresentable {
    var changed: (CGFloat) -> Void = { _ in }
    let finished: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Delegate { Delegate() }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let recognizer = UIPinchGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.cancelsTouchesInView = false
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: changed(recognizer.scale)
        case .ended: finished(recognizer.scale)
        case .cancelled, .failed: changed(1)
        default: break
        }
    }

    final class Delegate: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
#endif

extension View {
    /// iOS: `fullScreenCover(item:)`. macOS: full-size overlay in the active app window.
    func coverPresentation<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        #if os(iOS)
        return fullScreenCover(item: item, onDismiss: onDismiss) { value in
            content(value).holdsShellControls().presentationBackground(.ultraThinMaterial)
        }
        #else
        return postViewerPresentation(item: item, onDismiss: onDismiss, content: content)
        #endif
    }

    /// iOS: `fullScreenCover(isPresented:)`. macOS: full-size overlay in the active app window.
    func coverPresentation<Content: View>(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        #if os(iOS)
        return fullScreenCover(isPresented: isPresented, onDismiss: onDismiss) {
            content().holdsShellControls().presentationBackground(.ultraThinMaterial)
        }
        #else
        return postViewerPresentation(isPresented: isPresented, onDismiss: onDismiss, content: content)
        #endif
    }
}

#if os(macOS)
@MainActor
@Observable
private final class PostViewerOverlay {
    struct Entry {
        let owner: UUID
        let view: AnyView
    }

    var entry: Entry?
}

struct PostViewerOverlayHost: ViewModifier {
    @State private var presentation = PostViewerOverlay()

    func body(content: Content) -> some View {
        ZStack {
            content
                .blur(radius: presentation.entry == nil || RefinedDesign.isOn ? 0 : 7)
                .allowsHitTesting(presentation.entry == nil)
                .accessibilityHidden(presentation.entry != nil)
            if let entry = presentation.entry {
                entry.view.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityAddTraits(.isModal)
                    .zIndex(1)
            }
        }
        .environment(presentation)
    }
}

private struct WindowPostViewer<Viewer: View>: ViewModifier {
    @Environment(PostViewerOverlay.self) private var overlay
    @State private var owner = UUID()
    let presented: Bool
    var onDismiss: (() -> Void)?
    @ViewBuilder let viewer: () -> Viewer

    func body(content: Content) -> some View {
        content.onChange(of: presented, initial: true) { _, open in
            if open {
                overlay.entry = .init(owner: owner, view: AnyView(viewer()
                    .modifier(PostViewerOverlayHost()).holdsShellControls()))
            } else if overlay.entry?.owner == owner {
                overlay.entry = nil
                onDismiss?()
            }
        }
        .onDisappear {
            if overlay.entry?.owner == owner { overlay.entry = nil }
        }
    }
}
#endif

extension View {
    func postViewerPresentation<Viewer: View>(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Viewer
    ) -> some View {
        #if os(macOS)
        modifier(WindowPostViewer(presented: isPresented.wrappedValue, onDismiss: onDismiss, viewer: content))
        #else
        coverPresentation(isPresented: isPresented, onDismiss: onDismiss, content: content)
        #endif
    }

    func postViewerPresentation<Item: Identifiable, Viewer: View>(
        item: Binding<Item?>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Viewer
    ) -> some View {
        #if os(macOS)
        modifier(WindowPostViewer(presented: item.wrappedValue != nil, onDismiss: onDismiss) {
            if let selection = item.wrappedValue { content(selection) }
        })
        #else
        coverPresentation(item: item, onDismiss: onDismiss, content: content)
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

    /// JPEG data of an asset-catalog image (a fixture person's photo for the scan prefill).
    static func jpegData(ofAsset name: String) -> Data? {
        #if canImport(UIKit)
        UIImage(named: name)?.jpegData(compressionQuality: 0.85)
        #elseif canImport(AppKit)
        NSImage(named: NSImage.Name(name))?.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(ContactPhotoImaging.jpeg)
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

/// Closes every system-presented sheet and cover (their bindings reset themselves).
@MainActor
enum SystemSheets {
    /// A sheet, a full-screen page or a dialog is open over the app.
    @MainActor static var anyOpen: Bool {
        #if os(iOS)
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .contains { $0.rootViewController?.presentedViewController != nil }
        #elseif os(macOS)
        NSApp.windows.contains { $0.attachedSheet != nil }
        #else
        false
        #endif
    }

    static func dismissAll() {
        #if os(iOS)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.rootViewController?.dismiss(animated: true) }
        }
        #elseif os(macOS)
        for window in NSApp.windows {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
        }
        #endif
    }
}

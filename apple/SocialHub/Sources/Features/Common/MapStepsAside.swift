// The map in the Events and Spaces lists while a sheet lies over the page.
//
// iOS 26: with a live map in the list behind it, the scrolling part of a sheet drawn in the page took no
// taps. They reached the card under the finger instead: "Sort" in the filter opened an event, a tap on
// "Event name" gave no keyboard. Without the map every tap arrived (measured on 26 Dec 2026). So the
// live map leaves the page while it is covered, and a picture of it keeps its place.
//
// Web counterparts: none (Leaflet's markers are ordinary page elements).
import SwiftUI
import MapKit

struct MapStepsAside<Live: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    /// Before the live map returns: it is built anew and needs its place again.
    let willReturn: () -> Void
    @ViewBuilder let live: () -> Live

    #if os(iOS)
    @State private var away = false
    @State private var picture: UIImage?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if away { Color.clear } else { live() }
                if let picture {
                    Image(uiImage: picture).resizable()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: model.pageCovered, initial: true) { _, covered in
                if covered { leave(proxy.frame(in: .global)) } else if away { comeBack() }
            }
            .onChange(of: proxy.size) { picture = nil }
            .onChange(of: theme.isDark) { picture = nil }
        }
    }

    private func leave(_ frame: CGRect) {
        guard !away else { return }
        // Covered again before the new map was ready: the picture is still there.
        if picture == nil { picture = MapPicture.take(of: frame) }
        away = true
    }

    /// The picture stays over the new map until its tiles are there.
    private func comeBack() {
        willReturn()
        away = false
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            if !model.pageCovered { picture = nil }
        }
    }
    #else
    var body: some View { live() }
    #endif
}

#if os(iOS)
@MainActor private enum MapPicture {
    /// What the map at this place of the window shows, with its pins. Nil when there is none yet.
    static func take(of frame: CGRect) -> UIImage? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let map = windows.lazy.compactMap({ find(in: $0, at: frame) }).first, !map.bounds.isEmpty else { return nil }
        return UIGraphicsImageRenderer(bounds: map.bounds).image { _ in
            _ = map.drawHierarchy(in: map.bounds, afterScreenUpdates: false)
        }
    }

    private static func find(in view: UIView, at frame: CGRect) -> MKMapView? {
        if let map = view as? MKMapView, map.convert(map.bounds, to: nil).intersects(frame) { return map }
        for child in view.subviews {
            if let map = find(in: child, at: frame) { return map }
        }
        return nil
    }
}
#endif

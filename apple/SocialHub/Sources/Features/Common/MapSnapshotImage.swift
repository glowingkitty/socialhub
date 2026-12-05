// A still map of one place for list cards: an MKMapSnapshotter image (rendered off the main
// thread, cached) with the pin on top. A live `Map` per card stalled the main thread while the
// Spaces list opened and scrolled.
//
// Web counterpart: frontend/src/lib/components/GatheringCard.tsx (the card's map tile)
import SwiftUI
import MapKit
import SocialHubKit
#if canImport(UIKit)
import UIKit
private typealias SnapshotImage = UIImage
#else
import AppKit
private typealias SnapshotImage = NSImage
#endif

@MainActor
private enum SnapshotCache {
    static let images: NSCache<NSString, SnapshotImage> = {
        let cache = NSCache<NSString, SnapshotImage>()
        cache.countLimit = 120
        return cache
    }()
}

struct MapSnapshotImage: View {
    @Environment(\.theme) private var theme
    @Environment(\.displayScale) private var scale
    let point: GeoPoint
    /// Visible span in metres.
    var span: CLLocationDistance = 2_500

    @State private var shown: (key: String, image: SnapshotImage)?

    var body: some View {
        GeometryReader { proxy in
            let size = CGSize(width: proxy.size.width.rounded(), height: proxy.size.height.rounded())
            let key = "\(point.latitude),\(point.longitude),\(span),\(size.width)x\(size.height)@\(scale),\(theme.isDark)"
            ZStack {
                theme.surfaceSoft
                if let image = SnapshotCache.images.object(forKey: key as NSString) ?? (shown?.key == key ? shown?.image : nil) {
                    #if canImport(UIKit)
                    Image(uiImage: image).resizable()
                    #else
                    Image(nsImage: image).resizable()
                    #endif
                    // The pin's tip sits on the place, in the middle of the snapshot.
                    PlacePinView().offset(y: -22)
                }
            }
            .frame(width: size.width, height: size.height)
            .task(id: key) { await load(key, size: size) }
        }
        .themedMapSurface()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Map of the place")
        .accessibilityAddTraits(.isImage)
    }

    private func load(_ key: String, size: CGSize) async {
        guard size.width > 0, size.height > 0, SnapshotCache.images.object(forKey: key as NSString) == nil else { return }
        // Cards flung past are gone before a snapshot starts.
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: point.mapCoordinate, latitudinalMeters: span, longitudinalMeters: span)
        options.size = size
        #if canImport(UIKit)
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = theme.isDark ? .dark : .light
            traits.displayScale = scale
        }
        #else
        options.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
        #endif
        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return }
        SnapshotCache.images.setObject(snapshot.image, forKey: key as NSString)
        shown = (key, snapshot.image)
    }
}

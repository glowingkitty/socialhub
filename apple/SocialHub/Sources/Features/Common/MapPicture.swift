// The small maps on iPhone and iPad: a picture of the map with the app's own pins on it.
//
// iOS 26: with a live MapKit map in a scrolling list, whatever was drawn over that list lost its taps to it.
// "Sort" in the filter opened an event, and "Join event" on an opened page did nothing, because the tap had
// reached the card of the list behind it. The small maps never moved anyway: a tap opens the full map, which
// stays live. The Mac keeps the live map.
//
// Web counterpart: frontend/src/lib/components/SectionOverview.tsx (the mini map)
#if os(iOS)
import MapKit
import SocialHubKit
import SwiftUI

extension ClusterViewport {
    /// Where a place lies in the picture.
    func point(_ place: GeoPoint) -> CGPoint {
        CGPoint(x: width / 2 + (Mercator.x(place.longitude) - Mercator.x(center.longitude)) * worldSize,
                y: height / 2 + (Mercator.y(place.latitude) - Mercator.y(center.latitude)) * worldSize)
    }

    private static let equator = 40_075_016.686

    /// Metres on the ground as points in the picture.
    func length(metres: Double) -> Double {
        metres * worldSize / (Self.equator * cos(center.latitude * .pi / 180))
    }

    /// The view that shows `metres` across its shorter side.
    static func around(_ center: GeoPoint, metres: Double, size: CGSize) -> ClusterViewport {
        let world = Double(min(size.width, size.height)) / max(metres, 1) * equator * cos(center.latitude * .pi / 180)
        return MapClustering.viewport(center: center, zoom: min(log2(world / 256), MapClustering.maxClusterZoom),
                                      width: Double(size.width), height: Double(size.height))
    }
}

struct MapPicture: View {
    @Environment(\.theme) private var theme
    @Environment(\.displayScale) private var scale
    let viewport: ClusterViewport
    @State private var image: UIImage?

    private struct Key: Hashable {
        let viewport: ClusterViewport
        let dark: Bool
    }

    var body: some View {
        ZStack {
            theme.surfaceStrong
            if let image {
                Image(uiImage: image).resizable()
            }
        }
        .accessibilityHidden(true)
        .task(id: Key(viewport: viewport, dark: theme.isDark)) { await load() }
    }

    private func load() async {
        for wait in [0, 2, 6, 20] {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if Task.isCancelled { return }
            if let drawn = await MapPictures.picture(viewport, dark: theme.isDark, scale: scale) {
                if !Task.isCancelled { image = drawn }
                return
            }
        }
    }
}

@MainActor private enum MapPictures {
    private static let kept: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 24
        return cache
    }()

    static func picture(_ viewport: ClusterViewport, dark: Bool, scale: CGFloat) async -> UIImage? {
        guard viewport.width > 1, viewport.height > 1, let region = viewport.region.validForCamera else { return nil }
        let key = "\(viewport.center.latitude) \(viewport.center.longitude) \(viewport.longitudeDelta) \(viewport.width) \(viewport.height) \(dark)" as NSString // i18n-ignore: key
        if let image = kept.object(forKey: key) { return image }
        let options = MKMapSnapshotter.Options()
        options.region = region
        options.size = CGSize(width: viewport.width, height: viewport.height)
        let style = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        style.pointOfInterestFilter = .excludingAll
        style.showsTraffic = false
        options.preferredConfiguration = style
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = dark ? .dark : .light
            traits.displayScale = scale
        }
        let snapshotter = MKMapSnapshotter(options: options)
        let image: UIImage? = await withCheckedContinuation { done in
            snapshotter.start(with: .main) { snapshot, _ in done.resume(returning: snapshot?.image) }
        }
        // Without its owner the picture is never finished.
        withExtendedLifetime(snapshotter) {}
        if let image { kept.setObject(image, forKey: key) }
        return image
    }
}

private struct MapSpot: LayoutValueKey {
    static let defaultValue: (point: CGPoint, anchor: UnitPoint) = (.zero, .center)
}

/// Puts each pin with its tip on its place. Labels may reach over the map's edge.
struct MapPins: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for pin in subviews {
            let spot = pin[MapSpot.self]
            pin.place(at: CGPoint(x: bounds.minX + spot.point.x, y: bounds.minY + spot.point.y), anchor: spot.anchor, proposal: .unspecified)
        }
    }
}

extension View {
    func mapSpot(_ point: CGPoint, anchor: UnitPoint) -> some View {
        layoutValue(key: MapSpot.self, value: (point, anchor))
    }
}
#endif

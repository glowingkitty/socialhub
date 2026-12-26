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

    /// A picture at the same zoom whose top left corner lies at `x`, `y` of this one.
    func part(x: Double, y: Double, width: Double, height: Double) -> ClusterViewport {
        let place = GeoPoint(latitude: Mercator.latitude(Mercator.y(center.latitude) + (y + height / 2 - self.height / 2) / worldSize),
                             longitude: Mercator.longitude(Mercator.x(center.longitude) + (x + width / 2 - self.width / 2) / worldSize))
        return MapClustering.viewport(center: place, zoom: zoom, width: width, height: height)
    }

    func shows(_ place: GeoPoint) -> Bool {
        CGRect(x: 0, y: 0, width: width, height: height).contains(point(place))
    }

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
    /// The lower part that fades into the page: Apple's credit stands above it.
    var bottomFade: CGFloat = 0
    @State private var image: UIImage?

    private struct Key: Hashable {
        let viewport: ClusterViewport
        let bottomFade: CGFloat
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
        .task(id: Key(viewport: viewport, bottomFade: bottomFade, dark: theme.isDark)) { await load() }
    }

    private func load() async {
        for wait in [0, 2, 6, 20] {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if Task.isCancelled { return }
            if let drawn = await MapPictures.picture(viewport, bottomFade: Double(bottomFade), dark: theme.isDark, scale: scale) {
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

    /// Apple writes its credit into the lower left corner.
    private static let credit = CGSize(width: 80, height: 34)

    /// The map with Apple's credit whole and readable. In a list that corner lies under the first heading, and
    /// a very small picture comes without a credit. There the corner of a second picture of the same place,
    /// with the credit in it, is laid where it can be read.
    static func picture(_ viewport: ClusterViewport, bottomFade: Double, dark: Bool, scale: CGFloat) async -> UIImage? {
        guard bottomFade > 0 || viewport.width < 240 || viewport.height < 160 else { return await drawn(viewport, dark: dark, scale: scale) }
        let size = CGSize(width: viewport.width, height: viewport.height)
        let bottom = viewport.height - bottomFade
        // Taller than shown, so its own credit falls outside.
        let whole = viewport.part(x: 0, y: 0, width: max(viewport.width, 240), height: max(viewport.height + 60, 160))
        let corner = viewport.part(x: 0, y: bottom - 200, width: 300, height: 200)
        guard let map = await drawn(whole, dark: dark, scale: scale), let named = await drawn(corner, dark: dark, scale: scale) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            map.draw(in: CGRect(x: 0, y: 0, width: whole.width, height: whole.height))
            context.cgContext.clip(to: CGRect(x: 0, y: bottom - credit.height, width: credit.width, height: credit.height))
            named.draw(in: CGRect(x: 0, y: bottom - corner.height, width: corner.width, height: corner.height))
        }
    }

    private static func drawn(_ viewport: ClusterViewport, dark: Bool, scale: CGFloat) async -> UIImage? {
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

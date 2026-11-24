// The People map (map/list button): full-bleed MapKit map with round 48pt photo pins (3pt
// page-coloured ring, house badge for a visible home address) that merge into 56pt
// clusters (accent ring, up to three photos, count bubble at the bottom left) when they
// come within 60pt. A tap on a pin opens the person or contact; a tap on a cluster zooms in
// until it splits. The first view fits the pins around the current city (like the web
// fitBounds with the top bar and tab bar padding, at most zoom 14). +/− buttons on the left
// like the web map. The map follows the app's light/dark appearance.
//
// Web counterparts: frontend/src/lib/components/PeopleMap.tsx, PeopleMap.css,
// frontend/src/lib/people-map.ts, frontend/src/lib/map-pin.css
import SwiftUI
import MapKit
import SocialHubKit

struct PeopleMapView: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let pins: [PeopleMapPin]
    let center: GeoPoint?
    let open: (String) -> Void

    @State private var position: MapCameraPosition = .automatic
    @State private var region: MKCoordinateRegion?
    @State private var fitted: String?

    private var pinKey: String { pins.map(\.id).sorted().joined(separator: "|") }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let zoom = currentZoom(width: size.width)
            let clusters = PeopleMapClusters.clusters(pins, zoom: zoom)
            ZStack(alignment: .leading) {
                Map(position: $position) {
                    ForEach(clusters) { cluster in
                        Annotation(label(cluster), coordinate: coordinate(cluster), anchor: .center) {
                            marker(cluster, zoom: zoom, width: size.width)
                        }
                        .annotationTitles(.hidden)
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .onMapCameraChange(frequency: .onEnd) { context in
                    region = context.region
                }

                zoomControl(width: size.width)
                    .padding(.leading, 10)
            }
            .onChange(of: size, initial: true) { _, newSize in fit(size: newSize) }
            .onChange(of: pinKey) { fit(size: size) }
        }
        .ignoresSafeArea()
        .themedMapSurface()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Map of people")
        .accessibilityIdentifier("people-map")
    }

    // MARK: Markers

    private func label(_ cluster: PeopleMapClusters.Cluster) -> String {
        cluster.isCluster ? "\(cluster.pins.count) people here. Zoom in" : (cluster.pins.first?.name ?? "")
    }

    private func coordinate(_ cluster: PeopleMapClusters.Cluster) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: cluster.latitude, longitude: cluster.longitude)
    }

    @ViewBuilder
    private func marker(_ cluster: PeopleMapClusters.Cluster, zoom: Double, width: CGFloat) -> some View {
        if cluster.isCluster {
            Button {
                zoomInto(cluster, from: zoom, width: width)
            } label: {
                ClusterMarker(cluster: cluster)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(label(cluster))
            .accessibilityIdentifier("map-cluster")
        } else if let pin = cluster.pins.first {
            Button {
                open(pin.id)
            } label: {
                PinMarker(pin: pin)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(pin.name)
            .accessibilityValue(PersonPhotoState.value(id: pin.id, avatar: pin.avatar))
            .accessibilityIdentifier("map-pin-\(pin.id)")
        }
    }

    // MARK: Zoom

    private func zoomControl(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            Button { zoom(by: 1, width: width) } label: {
                Text("+").font(.lexend(20, .bold)).frame(width: 30, height: 30)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel("Zoom in")
            .accessibilityIdentifier("map-zoom-in")
            Rectangle().fill(theme.line).frame(width: 30, height: 1)
            Button { zoom(by: -1, width: width) } label: {
                Text("−").font(.lexend(20, .bold)).frame(width: 30, height: 30)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel("Zoom out")
            .accessibilityIdentifier("map-zoom-out")
        }
        .foregroundStyle(theme.ink)
        .background(theme.page)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
    }

    private func currentZoom(width: CGFloat) -> Double {
        guard let region else { return 11 }
        return PeopleMapClusters.zoom(longitudeDelta: region.span.longitudeDelta, width: Double(width))
    }

    private func zoom(by step: Double, width: CGFloat) {
        guard let region else { return }
        let factor = pow(2, -step)
        let span = MKCoordinateSpan(latitudeDelta: min(170, region.span.latitudeDelta * factor),
                                    longitudeDelta: min(360, region.span.longitudeDelta * factor))
        move(to: MKCoordinateRegion(center: region.center, span: span))
    }

    private func zoomInto(_ cluster: PeopleMapClusters.Cluster, from zoom: Double, width: CGFloat) {
        let target = min(PeopleMapClusters.expansionZoom(cluster, from: zoom), 18)
        let center = coordinate(cluster)
        move(to: Self.zoomRegion(center: center, zoom: target, width: Double(width), aspect: aspect))
    }

    /// Height / width of the map, kept from the last fit (for zoom-level regions).
    @State private var aspect: Double = 874.0 / 402.0

    private func move(to next: MKCoordinateRegion) {
        region = next
        if reduced {
            position = .region(next)
        } else {
            withAnimation(.easeInOut(duration: 0.4)) { position = .region(next) }
        }
    }

    /// A region showing `zoom` across `width` points around `center`.
    static func zoomRegion(center: CLLocationCoordinate2D, zoom: Double, width: Double, aspect: Double) -> MKCoordinateRegion {
        let longitudeDelta = PeopleMapClusters.longitudeDelta(zoom: zoom, width: width)
        let latitudeDelta = longitudeDelta * aspect * cos(center.latitude * .pi / 180)
        return MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta))
    }

    // MARK: First view

    /// Fit once per set of people: the pins around the current city, clear of the top bar
    /// (110pt) and the floating controls/tab bar (150pt), 64pt at the sides, at most zoom 14.
    private func fit(size: CGSize) {
        guard size.width > 0, size.height > 0, fitted != pinKey else { return }
        fitted = pinKey
        let width = Double(size.width), height = Double(size.height)
        aspect = height / width
        let focus = PeopleDirectory.initialPins(pins, center: center)
        let next: MKCoordinateRegion
        if focus.count > 1 {
            let lats = focus.map(\.latitude), lons = focus.map(\.longitude)
            let minLat = lats.min() ?? 0, maxLat = lats.max() ?? 0
            let minLon = lons.min() ?? 0, maxLon = lons.max() ?? 0
            let usableWidth = max(40, width - 128), usableHeight = max(40, height - 260)
            let midLat = (minLat + maxLat) / 2
            let longest = max(maxLon - minLon, PeopleMapClusters.longitudeDelta(zoom: 14, width: usableWidth))
            let fromLat = (maxLat - minLat) / max(cos(midLat * .pi / 180), 0.01) * usableWidth / usableHeight
            let lonPerPoint = max(longest, fromLat) / usableWidth
            let longitudeDelta = lonPerPoint * width
            let latitudeDelta = lonPerPoint * height * cos(midLat * .pi / 180)
            // Bottom padding is 40pt larger than the top: move the centre down by 20pt.
            let latPerPoint = latitudeDelta / height
            let centre = CLLocationCoordinate2D(latitude: midLat - 20 * latPerPoint, longitude: (minLon + maxLon) / 2)
            next = MKCoordinateRegion(center: centre, span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta))
        } else if let only = focus.first {
            next = Self.zoomRegion(center: CLLocationCoordinate2D(latitude: only.latitude, longitude: only.longitude),
                               zoom: 14, width: width, aspect: aspect)
        } else {
            let city = center ?? GeoPoint(latitude: 52.52, longitude: 13.405)
            next = Self.zoomRegion(center: CLLocationCoordinate2D(latitude: city.latitude, longitude: city.longitude),
                               zoom: 11, width: width, aspect: aspect)
        }
        region = next
        position = .region(next)
    }
}

/// 48pt round photo pin: 3pt page-coloured ring, shadow 0 2 8 #0005, house badge.
struct PinMarker: View {
    @Environment(\.theme) private var theme
    let pin: PeopleMapPin
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            MapPhoto(id: pin.id, name: pin.name, avatar: pin.avatar)
                .frame(width: 42, height: 42)
                .clipShape(Circle())
                .padding(3)
                .background(Circle().fill(theme.page))
                .shadow(color: Color.black.opacity(0.33), radius: 4, x: 0, y: 2)
            if pin.homeBadge {
                HomeBadge().offset(x: 4, y: 4)
            }
        }
        .frame(width: 48, height: 48)
    }
}

/// 56pt cluster: page fill, 3pt accent ring, up to three photos, count at the bottom left.
struct ClusterMarker: View {
    @Environment(\.theme) private var theme
    let cluster: PeopleMapClusters.Cluster

    /// Photo positions inside the ring (web nth-of-type offsets plus the 3pt border).
    private static let offsets: [CGSize] = [CGSize(width: 7, height: 9), CGSize(width: 19, height: 6), CGSize(width: 15, height: 18)]

    var body: some View {
        let shown = Array(cluster.pins.prefix(3))
        ZStack(alignment: .topLeading) {
            Circle().fill(theme.page)
            ForEach(Array(shown.enumerated()), id: \.element.id) { item in
                MapPhoto(id: item.element.id, name: item.element.name, avatar: item.element.avatar)
                    .frame(width: 26, height: 26)
                    .clipShape(Circle())
                    .padding(2)
                    .background(Circle().fill(theme.page))
                    .offset(Self.offsets[item.offset])
            }
            Circle().strokeBorder(theme.accent, lineWidth: 3)
        }
        .frame(width: 56, height: 56)
        .shadow(color: Color.black.opacity(0.33), radius: 4, x: 0, y: 2)
        .overlay(alignment: .bottomLeading) {
            Text("\(cluster.pins.count)")
                .font(.lexendFixed(12.8, .bold))
                .foregroundStyle(theme.inverse)
                .padding(.horizontal, 6)
                .frame(minWidth: 26, minHeight: 26)
                .background(Capsule().fill(theme.accent))
                .offset(x: -6, y: 6)
        }
        .overlay(alignment: .bottomTrailing) {
            if cluster.homeBadge { HomeBadge().offset(x: 6, y: 6) }
        }
    }
}

/// 22pt house badge: page-coloured circle, accent house (web HOUSE svg, 14pt).
struct HomeBadge: View {
    @Environment(\.theme) private var theme
    var body: some View {
        HouseShape()
            .fill(theme.accent)
            .frame(width: 14, height: 14)
            .frame(width: 22, height: 22)
            .background(Circle().fill(theme.page))
            .shadow(color: Color.black.opacity(0.33), radius: 2, x: 0, y: 1)
            .accessibilityLabel("Home address")
    }
}

/// "M3.5 11.2 12 4l8.5 7.2V20h-6v-5.2h-5V20h-6z" in a 24×24 box.
struct HouseShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(3.5, 11.2))
        path.addLines([p(3.5, 11.2), p(12, 4), p(20.5, 11.2), p(20.5, 20), p(14.5, 20), p(14.5, 14.8),
                       p(9.5, 14.8), p(9.5, 20), p(3.5, 20)])
        path.closeSubpath()
        return path
    }
}

/// A pin photo: a saved contact's stored photo, the fixture photo, or a contact's initials.
struct MapPhoto: View {
    let id: String
    let name: String
    let avatar: String
    var body: some View {
        PersonPhotoFill(id: id, name: name, avatar: avatar)
    }
}

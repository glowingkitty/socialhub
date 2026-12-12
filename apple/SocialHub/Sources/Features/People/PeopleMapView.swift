// The People map (map/list button): full-bleed MapKit map with round 48pt photo pins (3pt
// page-coloured ring, house badge for a visible home address, handshake badge and dashed ring
// for where you met; docs/specs/people-map.md) that merge into 56pt
// clusters (accent ring, up to three photos, count bubble at the bottom left) when they
// come within 60pt. A tap on a pin opens the person or contact; a tap on a cluster zooms in
// until it splits. The first view fits the pins around the current city (like the web
// fitBounds with the top bar and tab bar padding, at most zoom 14). +/− buttons on the left
// like the web map. The map follows the app's light/dark appearance. A tap on a where-we-met pin
// shows a card above it (name, "You met at …", date, View profile). The legend under the top bar
// (centred on wide screens) toggles Home, Current city and Where we met, remembered on this device.
//
// Web counterparts: frontend/src/lib/components/PeopleMap.tsx, PeopleMap.css,
// PeopleMapLegend.tsx, frontend/src/lib/people-map.ts, frontend/src/lib/map-pin.css
import SwiftUI
import MapKit
import SocialHubKit

struct PeopleMapView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let pins: [PeopleMapPin]
    let center: GeoPoint?
    let open: (String) -> Void

    @State private var position: MapCameraPosition = .automatic
    @State private var region: MKCoordinateRegion?
    @State private var fitted: String?
    /// The legend's switches (web `socialhub.peopleMapLayers`).
    @State private var layers = PeopleMapLayers.load(UserDefaults.standard.string(forKey: PeopleMapLayers.storageKey))
    /// The where-we-met pin whose card is open.
    @State private var metCard: PeopleMapPin?
    @State private var cityCluster: PeopleMapClusters.Cluster?

    private var validPins: [PeopleMapPin] { pins.filter { CLLocationCoordinate2DIsValid($0.point.mapCoordinate) } }
    private var shown: [PeopleMapPin] { validPins.filter(layers.allows) }
    private var pinKey: String { shown.map { "\($0.id):\($0.latitude):\($0.longitude)" }.sorted().joined(separator: "|") }

    var body: some View {
        // The outer reader keeps the safe area (for the legend under the top bar); the map fills it all.
        GeometryReader { outer in
            map(safeTop: outer.safeAreaInsets.top)
        }
    }

    private func map(safeTop: CGFloat) -> some View {
        GeometryReader { proxy in
            let size = proxy.size
            let zoom = currentZoom(width: size.width)
            let clusters = PeopleMapClusters.clusters(shown, zoom: zoom)
            ZStack(alignment: .leading) {
                Map(position: $position) {
                    ForEach(clusters) { cluster in
                        Annotation(label(cluster, zoom: zoom), coordinate: coordinate(cluster), anchor: .center) {
                            marker(cluster, zoom: zoom, width: size.width)
                                .environment(model)
                        }
                        .annotationTitles(.hidden)
                    }
                    if let cluster = cityCluster {
                        Annotation("", coordinate: coordinate(cluster), anchor: .bottom) {
                            ClusterPeopleCard(pins: cluster.pins, close: { cityCluster = nil }, open: { id in
                                cityCluster = nil
                                open(id)
                            })
                            .padding(.bottom, 32)
                        }
                        .annotationTitles(.hidden)
                    }
                    if let card = metCard, shown.contains(card) {
                        // Above its pin (anchored at the card's bottom, clear of the 48pt pin).
                        Annotation("", coordinate: CLLocationCoordinate2D(latitude: card.latitude, longitude: card.longitude), anchor: .bottom) {
                            MetCard(pin: card, close: { metCard = nil }, openProfile: {
                                metCard = nil
                                open(card.personId)
                            })
                            .padding(.bottom, 32)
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
            .overlay(alignment: size.width >= 760 ? .top : .topLeading) {
                PeopleMapLegend(kinds: PeopleMapLayers.kinds(pins), layers: $layers)
                    .padding(.top, safeTop + TopBar.height + 4)
                    .padding(.horizontal, size.width >= 760 ? 0 : 12)
            }
            .onChange(of: layers) { _, next in
                if let stored = next.stored { UserDefaults.standard.set(stored, forKey: PeopleMapLayers.storageKey) }
                else { UserDefaults.standard.removeObject(forKey: PeopleMapLayers.storageKey) }
                if let card = metCard, !next.allows(card) { metCard = nil }
                cityCluster = nil
            }
            .onChange(of: size, initial: true) { _, newSize in fit(size: newSize) }
            .onChange(of: pinKey) { cityCluster = nil; fit(size: size) }
        }
        .ignoresSafeArea()
        .themedMapSurface()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Places.mapOfPeople)
        .accessibilityIdentifier("people-map")
    }

    // MARK: Markers

    private func label(_ cluster: PeopleMapClusters.Cluster, zoom: Double) -> String {
        if cluster.isCluster {
            let action = opensPeople(cluster, zoom: zoom) ? L10n.Places.viewPeople : L10n.Places.zoomIn
            return L10n.Places.clusterPeopleAction(count: cluster.pins.count, action: action)
        }
        guard let pin = cluster.pins.first else { return "" }
        if pin.currentBadge { return L10n.Places.pinCurrentCity(name: pin.name, city: pin.place) }
        return pin.metBadge ? L10n.Places.pinWhereMetA11y(name: pin.name) : pin.name
    }

    private func opensPeople(_ cluster: PeopleMapClusters.Cluster, zoom: Double) -> Bool {
        cluster.currentBadge && PeopleMapClusters.expansionZoom(cluster, from: zoom) > PeopleMapClusters.maxZoom
    }

    private func coordinate(_ cluster: PeopleMapClusters.Cluster) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: cluster.latitude, longitude: cluster.longitude)
    }

    @ViewBuilder
    private func marker(_ cluster: PeopleMapClusters.Cluster, zoom: Double, width: CGFloat) -> some View {
        if cluster.isCluster {
            Button {
                metCard = nil
                if opensPeople(cluster, zoom: zoom) {
                    cityCluster = cluster
                } else {
                    cityCluster = nil
                    zoomInto(cluster, from: zoom, width: width)
                }
            } label: {
                ClusterMarker(cluster: cluster)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(label(cluster, zoom: zoom))
            .accessibilityIdentifier("map-cluster")
        } else if let pin = cluster.pins.first {
            Button {
                cityCluster = nil
                // Where you met shows its card first.
                if pin.metBadge { metCard = metCard == pin ? nil : pin } else { open(pin.personId) }
            } label: {
                PinMarker(pin: pin)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(label(cluster, zoom: zoom))
            .accessibilityValue(PersonPhotoState.value(id: pin.personId, avatar: pin.avatar))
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
            .accessibilityLabel(L10n.Places.zoomIn)
            .accessibilityIdentifier("map-zoom-in")
            Rectangle().fill(theme.line).frame(width: 30, height: 1)
            Button { zoom(by: -1, width: width) } label: {
                Text("−").font(.lexend(20, .bold)).frame(width: 30, height: 30)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(L10n.Places.zoomOut)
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
        guard let next = next.validForCamera else { return }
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
        let latitudeDelta = longitudeDelta * aspect * max(0.01, cos(center.latitude * .pi / 180))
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
        let city = center.flatMap { CLLocationCoordinate2DIsValid($0.mapCoordinate) ? $0 : nil }
        let focus = PeopleDirectory.initialPins(shown, center: city)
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
            let centre = CLLocationCoordinate2D(latitude: max(-90, midLat - 20 * latPerPoint), longitude: (minLon + maxLon) / 2)
            next = MKCoordinateRegion(center: centre, span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta))
        } else if let only = focus.first {
            next = Self.zoomRegion(center: CLLocationCoordinate2D(latitude: only.latitude, longitude: only.longitude),
                               zoom: 14, width: width, aspect: aspect)
        } else {
            let city = city ?? GeoPoint(latitude: 52.52, longitude: 13.405)
            next = Self.zoomRegion(center: CLLocationCoordinate2D(latitude: city.latitude, longitude: city.longitude),
                               zoom: 11, width: width, aspect: aspect)
        }
        guard let fittedRegion = next.validForCamera else { return }
        region = fittedRegion
        position = .region(fittedRegion)
    }
}

/// 48pt round photo pin: 3pt page-coloured ring, shadow 0 2 8 #0005, house badge.
struct PinMarker: View {
    @Environment(\.theme) private var theme
    let pin: PeopleMapPin
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            MapPhoto(id: pin.personId, name: pin.name, avatar: pin.avatar)
                .frame(width: 42, height: 42)
                .clipShape(Circle())
                .padding(3)
                .background(Circle().fill(theme.page))
                .overlay {
                    // Where you met: a dashed ring in the handshake colour (web `.people-map-pin.met`).
                    if pin.metBadge {
                        Circle().strokeBorder(MetBadge.color, style: StrokeStyle(lineWidth: 3, dash: [5, 3]))
                    }
                }
                .shadow(color: Color.black.opacity(0.33), radius: 4, x: 0, y: 2)
            if pin.homeBadge {
                HomeBadge().offset(x: 4, y: 4)
            } else if pin.metBadge {
                MetBadge().offset(x: 4, y: 4)
            } else if pin.currentBadge {
                CurrentCityBadge().offset(x: 4, y: 4)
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
            else if cluster.metBadge { MetBadge().offset(x: 6, y: 6) }
        }
        .overlay(alignment: .topLeading) {
            if cluster.currentBadge { CurrentCityBadge().offset(x: -6, y: -6) }
        }
        .overlay(alignment: .topTrailing) {
            // Both kinds: the handshake at the top right, the house keeps the bottom right.
            if cluster.homeBadge && cluster.metBadge { MetBadge().offset(x: 6, y: -6) }
        }
    }
}

private struct CurrentCityIcon: View {
    @Environment(\.theme) private var theme
    var body: some View {
        Path { path in
            path.addEllipse(in: CGRect(x: 5, y: 5, width: 14, height: 14))
            path.addEllipse(in: CGRect(x: 10, y: 10, width: 4, height: 4))
            for (from, to) in [
                (CGPoint(x: 12, y: 2), CGPoint(x: 12, y: 5)),
                (CGPoint(x: 12, y: 19), CGPoint(x: 12, y: 22)),
                (CGPoint(x: 2, y: 12), CGPoint(x: 5, y: 12)),
                (CGPoint(x: 19, y: 12), CGPoint(x: 22, y: 12)),
            ] {
                path.move(to: from)
                path.addLine(to: to)
            }
        }
        .stroke(theme.accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        .frame(width: 24, height: 24)
        .scaleEffect(15.0 / 24)
        .frame(width: 15, height: 15)
    }
}

private struct CurrentCityBadge: View {
    @Environment(\.theme) private var theme
    var body: some View {
        CurrentCityIcon()
            .frame(width: 22, height: 22)
            .background(Circle().fill(theme.page))
            .shadow(color: Color.black.opacity(0.33), radius: 2, x: 0, y: 1)
            .accessibilityLabel(L10n.Places.legendCurrent)
    }
}

private struct ClusterPeopleCard: View {
    @Environment(\.theme) private var theme
    let pins: [PeopleMapPin]
    let close: () -> Void
    let open: (String) -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Button(action: close) {
                Text("×").font(.lexend(20)).frame(width: 32, height: 32)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(L10n.Common.close)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(pins) { pin in
                        Button { open(pin.personId) } label: {
                            Text("\(pin.name) · \(pin.place)")
                                .font(.lexend(14, .bold))
                                .foregroundStyle(theme.inverse)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(RoundedRectangle(cornerRadius: 12).fill(theme.accent))
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }
            .frame(height: min(240, CGFloat(pins.count) * 46))
        }
        .padding(10)
        .frame(width: 260)
        .background(RoundedRectangle(cornerRadius: 16).fill(theme.surface))
        .shadow(color: Color.black.opacity(0.25), radius: 10, x: 0, y: 6)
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
            .accessibilityLabel(L10n.Places.homeAddress)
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

/// 22pt handshake badge: page-coloured circle, two hands meeting (web HANDSHAKE_ICON, 15pt stroke).
struct MetBadge: View {
    @Environment(\.theme) private var theme
    /// Web `--met-pin` (#b2541a), the same in light and dark.
    static let color = Color(red: 0xb2 / 255, green: 0x54 / 255, blue: 0x1a / 255)
    var body: some View {
        HandshakeShape()
            .stroke(Self.color, style: StrokeStyle(lineWidth: 2.2 * 15 / 24, lineCap: .round, lineJoin: .round))
            .frame(width: 15, height: 15)
            .frame(width: 22, height: 22)
            .background(Circle().fill(theme.page))
            .shadow(color: Color.black.opacity(0.33), radius: 2, x: 0, y: 1)
            .accessibilityLabel(L10n.Places.whereMet)
    }
}

/// The web HANDSHAKE_ICON paths in a 24×24 box (an original drawing: two arms, the clasped hands,
/// the thumb and two finger lines).
struct HandshakeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        // M1.5 10.5 6 7 · M22.5 10.5 18 7
        path.move(to: p(1.5, 10.5)); path.addLine(to: p(6, 7))
        path.move(to: p(22.5, 10.5)); path.addLine(to: p(18, 7))
        // M6 7v6l5.2 4.6a1.2 1.2 0 0 0 1.6 0L18 13V7
        path.move(to: p(6, 7)); path.addLine(to: p(6, 13)); path.addLine(to: p(11.2, 17.6))
        path.addQuadCurve(to: p(12.8, 17.6), control: p(12, 18.3))
        path.addLine(to: p(18, 13)); path.addLine(to: p(18, 7))
        // m8.6 10.6 3.6-2.8a1.6 1.6 0 0 1 2 0L18 10.8
        path.move(to: p(8.6, 10.6)); path.addLine(to: p(12.2, 7.8))
        path.addQuadCurve(to: p(14.2, 7.8), control: p(13.2, 7.1))
        path.addLine(to: p(18, 10.8))
        // m9.5 14.2 1.6 1.4 · M12 12.6l2 1.7
        path.move(to: p(9.5, 14.2)); path.addLine(to: p(11.1, 15.6))
        path.move(to: p(12, 12.6)); path.addLine(to: p(14, 14.3))
        return path
    }
}

/// The card above a where-we-met pin: name, "You met at …", the date, View profile
/// (web `.people-map-met-card` in a Leaflet popup).
struct MetCard: View {
    @Environment(\.theme) private var theme
    let pin: PeopleMapPin
    let close: () -> Void
    let openProfile: () -> Void
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        let name = pin.metName ?? ""
        let when = MeetingDate.detail(pin.metDate)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                Text(pin.name).font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                Spacer(minLength: 24)
                Button(action: close) {
                    Text("×").font(.lexend(20)).foregroundStyle(theme.muted).frame(width: 32, height: 32)
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(L10n.Common.close)
                .accessibilityIdentifier("met-card-close")
            }
            HStack(spacing: 6) {
                HandshakeShape()
                    .stroke(MetBadge.color, style: StrokeStyle(lineWidth: 2.2 * 16 / 24, lineCap: .round, lineJoin: .round))
                    .frame(width: 16, height: 16)
                Text(name.isEmpty ? L10n.Places.whereMet : L10n.Places.metAt(place: name))
                    .font(.lexend(15)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let when {
                Text(when).font(.lexend(13)).foregroundStyle(theme.muted)
            }
            Button(action: openProfile) {
                Text(L10n.Places.viewProfile)
                    .font(.lexend(15, .bold))
                    .foregroundStyle(theme.inverse)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.accent))
            }
            .buttonStyle(.pressable)
            .padding(.top, 6)
            .accessibilityFocused($focused)
            .accessibilityIdentifier("met-card-open")
        }
        .padding(EdgeInsets(top: 8, leading: 14, bottom: 12, trailing: 6))
        .frame(width: 260, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.line))
        .shadow(color: Color.black.opacity(0.25), radius: 10, x: 0, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Places.whereMetName(name: pin.name))
        .accessibilityIdentifier("met-card")
        .onAppear { focused = true }
    }
}

/// The legend: what the badges mean and a toggle per kind (web PeopleMapLegend.tsx). Only kinds
/// that exist get a toggle.
struct PeopleMapLegend: View {
    @Environment(\.theme) private var theme
    let kinds: PeopleMapLayers
    @Binding var layers: PeopleMapLayers

    var body: some View {
        if kinds.home || kinds.met || kinds.current {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { toggles(compact: false) }
                    .fixedSize(horizontal: true, vertical: false)
                HStack(spacing: 4) { toggles(compact: true) }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) { toggles(compact: true, includeMeeting: false) }
                    meetingToggle(compact: true)
                }
            }
            .padding(4)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.page.opacity(0.92)))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Places.mapPins)
            .accessibilityIdentifier("people-map-legend")
        }
    }

    @ViewBuilder
    private func toggles(compact: Bool, includeMeeting: Bool = true) -> some View {
        if kinds.home {
            toggle(L10n.Places.legendHome, on: layers.home, id: "map-layer-home", compact: compact) { layers.home.toggle() } icon: { HomeLegendIcon() }
        }
        if kinds.current {
            toggle(L10n.Places.legendCurrent, on: layers.current, id: "map-layer-current", compact: compact) { layers.current.toggle() } icon: { CurrentCityIcon() }
        }
        if includeMeeting { meetingToggle(compact: compact) }
    }

    @ViewBuilder
    private func meetingToggle(compact: Bool) -> some View {
        if kinds.met {
            toggle(L10n.Places.legendMet, on: layers.met, id: "map-layer-met", compact: compact) { layers.met.toggle() } icon: { MetLegendIcon() }
        }
    }

    private func toggle<Icon: View>(_ title: String, on: Bool, id: String, compact: Bool, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            HStack(spacing: compact ? 4 : 6) {
                icon()
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(theme.page))
                    .shadow(color: Color.black.opacity(0.25), radius: 1.5, x: 0, y: 1)
                    .opacity(on ? 1 : 0.5)
                Text(title).font(.lexend(compact ? 12.8 : 13.6, .semibold)).foregroundStyle(on ? theme.ink : theme.muted)
            }
            .padding(.leading, compact ? 5 : 8).padding(.trailing, compact ? 7 : 12)
            .frame(minHeight: 40)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? theme.surface : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(theme.line, style: StrokeStyle(lineWidth: 1, dash: on ? [] : [4, 3])))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityValue(on ? "Shown" : "Hidden")
        .accessibilityIdentifier(id)
    }
}

private struct HomeLegendIcon: View {
    @Environment(\.theme) private var theme
    var body: some View { HouseShape().fill(theme.accent).frame(width: 15, height: 15) }
}

private struct MetLegendIcon: View {
    var body: some View {
        HandshakeShape()
            .stroke(MetBadge.color, style: StrokeStyle(lineWidth: 2.2 * 15 / 24, lineCap: .round, lineJoin: .round))
            .frame(width: 15, height: 15)
    }
}

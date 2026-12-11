// Events/spaces on a real map (MapKit), like the web's Leaflet map:
// - `.mini`: the overview map at the top of the Events/Spaces list. Pinch zooms in place,
//   one finger scrolls the page; a tap (not on a pin) expands it to full screen like the
//   map/list button.
// - `.full`: the expanded map: every gesture, +/- on the left.
// - `.still`: one place on a detail page; a tap opens it in Maps.
// Teardrop pins with the place name beside them; nearby places merge into count bubbles
// at the current zoom (SocialHubKit `MapClustering`) and a tap on a bubble zooms in until
// it splits. The first view fits the places around the current city (paddings clear the
// top bar and the tab bar). Dark appearance gets the muted dark map.
//
// Web counterparts: frontend/src/lib/components/CommunityMap.tsx, CommunityMap.css,
// CommunityLeaflet.tsx, CommunityLeaflet.css, frontend/src/lib/map-mode.ts, map-mode.css,
// map-controls.ts, map-theme.ts, themes.css (dark map), frontend/src/lib/gathering-geo.ts
import SwiftUI
import MapKit
import SocialHubKit

struct MapPlace: Identifiable, Hashable {
    let id: String
    let title: String
    let point: GeoPoint
    /// An event whose address only attendees see: the area circle's radius around `point` (its
    /// randomly offset centre). No "open in Maps" for it (web CommunityLeaflet `event-area-circle`).
    var radiusM: Double? = nil
}

enum CommunityMapMode {
    case mini, full, still
}

struct CommunityMap: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.openURL) private var openURL

    let kind: GatheringKind
    let places: [MapPlace]
    var selectedId: String = ""
    var mode: CommunityMapMode = .mini
    /// The current city: the first view fits the places within 25 km of it.
    var center: GeoPoint?
    /// Extra height above the map's own area (the mini map runs up behind the status bar).
    var topInset: CGFloat = 0
    var onSelect: (String) -> Void = { _ in }
    var onExpand: (() -> Void)?

    /// Clustering and titles, kept until the places, the viewport or the selection change.
    private struct MarkerKey: Equatable {
        let places: [MapPlace]
        let viewport: ClusterViewport?
        let selectedId: String
    }

    @State private var cache = GatheringCache<MarkerKey, (markers: [PointCluster], titles: [String: String])>()
    @State private var position: MapCameraPosition = .automatic
    @State private var viewport: ClusterViewport?
    @State private var fitted: (places: [MapPlace], center: GeoPoint?)?
    @State private var size: CGSize = .zero

    /// Mini-map height on phones (15.5625rem); 25.625rem on wide screens.
    static let miniHeight: CGFloat = 249
    static let wideMiniHeight: CGFloat = 410

    var body: some View {
        GeometryReader { proxy in
            map
                .onAppear {
                    size = proxy.size
                    fit()
                }
                .onChange(of: proxy.size) { _, newSize in
                    size = newSize
                    fit()
                }
        }
        .overlay(alignment: .leading) {
            if mode == .full { zoomControls }
        }
        .themedMapSurface()
        .onChange(of: places) { _, _ in fit() }
        .onChange(of: center) { _, _ in fit() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(kind == .event ? L10n.Places.mapOfEvents : L10n.Places.mapOfSpaces)
        .accessibilityIdentifier(mode == .full ? "community-map-full" : (mode == .mini ? "community-map" : "place-map"))
    }

    // MARK: Map

    private var map: some View {
        let (markers, titles) = currentMarkers
        let singles = markers.filter { !$0.isCluster }
        let bubbles = markers.filter { $0.isCluster }
        return Map(position: $position, interactionModes: interactionModes) {
            ForEach(places.filter { $0.radiusM != nil }) { place in
                MapCircle(center: place.point.mapCoordinate, radius: place.radiusM ?? 0)
                    .foregroundStyle(theme.accent.opacity(0.12))
                    .stroke(theme.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
            }
            ForEach(singles) { marker in
                let name = titles[marker.memberIds[0]] ?? ""
                Annotation(name, coordinate: marker.center.mapCoordinate, anchor: PlacePinMarker.anchor) {
                    pinButton(marker, name: name)
                }
                .annotationTitles(.hidden)
            }
            ForEach(bubbles) { marker in
                Annotation(kind == .event ? L10n.Places.clusterEventsTitle(count: marker.count) : L10n.Places.clusterSpacesTitle(count: marker.count), coordinate: marker.center.mapCoordinate, anchor: .center) {
                    bubbleButton(marker)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
        .onMapCameraChange(frequency: .onEnd) { context in
            viewport = ClusterViewport(region: context.region, size: size)
        }
        .onTapGesture {
            switch mode {
            case .mini: onExpand?()
            case .still: openInMaps()
            case .full: break
            }
        }
    }

    private var interactionModes: MapInteractionModes {
        switch mode {
        case .full: return .all
        case .mini: return [.zoom]
        case .still: return []
        }
    }

    private var clusterPoints: [ClusterPoint] { places.map { ClusterPoint(id: $0.id, point: $0.point) } }

    /// Markers in and around the visible area only: hundreds of annotations off screen stall
    /// the main thread.
    private var currentMarkers: (markers: [PointCluster], titles: [String: String]) {
        cache.value(for: MarkerKey(places: places, viewport: viewport, selectedId: selectedId)) {
            let titles = Dictionary(places.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
            // Before the first fit there is no area to show markers in.
            guard let viewport else { return (places.count > 50 ? [] : places.map { PointCluster(memberIds: [$0.id], center: $0.point) }, titles) }
            let excluded: Set<String> = selectedId.isEmpty ? [] : [selectedId]
            let all = MapClustering.clusters(clusterPoints, viewport: viewport, excluded: excluded)
            return (MapClustering.visible(all, in: viewport), titles)
        }
    }

    private func pinButton(_ marker: PointCluster, name: String) -> some View {
        let id = marker.memberIds[0]
        return Button {
            if mode == .still { openInMaps() } else { onSelect(id) }
        } label: {
            PlacePinMarker(title: name, selected: id == selectedId)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(mode == .still ? L10n.Places.openInMapsTitle(title: name)
            : kind == .event ? L10n.Places.viewOnEventsMap(title: name) : L10n.Places.viewOnSpacesMap(title: name))
        .accessibilityAddTraits(id == selectedId ? .isSelected : [])
        .accessibilityIdentifier("map-pin-\(id)")
    }

    private func bubbleButton(_ marker: PointCluster) -> some View {
        Button { zoomInto(marker) } label: { ClusterBubble(count: marker.count) }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(kind == .event ? L10n.Places.clusterEvents(count: marker.count) : L10n.Places.clusterSpaces(count: marker.count))
            .accessibilityIdentifier("map-cluster")
    }

    // MARK: Camera

    private var padding: ClusterPadding {
        switch mode {
        case .full: return ClusterPadding(top: 150, left: 60, bottom: 170, right: 130)
        case .mini: return ClusterPadding(top: 84 + Double(topInset), left: 60, bottom: 30, right: 130)
        case .still: return ClusterPadding(top: 40 + Double(topInset), left: 30, bottom: 30, right: 130)
        }
    }

    /// Fit the places once per set of places (and once the map has a size).
    private func fit() {
        guard size.width > 0, size.height > 0, fitted?.places != places || fitted?.center != center else { return }
        let animated = fitted != nil && !reduced
        fitted = (places, center)
        // A single area: the whole circle in view (web fits the circle's bounds).
        if places.count == 1, let radius = places[0].radiusM {
            let region = MKCoordinateRegion(center: places[0].point.mapCoordinate,
                                            latitudinalMeters: radius * 2.6, longitudinalMeters: radius * 2.6)
            if animated { withAnimation(Motion.page) { position = .region(region) } } else { position = .region(region) }
            return
        }
        let focus = MapClustering.focus(places.map(\.point), around: center)
        let target = MapClustering.fit(focus, width: Double(size.width), height: Double(size.height), padding: padding)
        viewport = target
        if animated {
            withAnimation(Motion.page) { position = .region(target.region) }
        } else {
            position = .region(target.region)
        }
    }

    private func move(to target: ClusterViewport) {
        viewport = target
        if reduced {
            position = .region(target.region)
        } else {
            withAnimation(.easeInOut(duration: 0.4)) { position = .region(target.region) }
        }
    }

    /// A tap on a bubble zooms in until it splits (web flyTo the expansion zoom, max 18).
    private func zoomInto(_ marker: PointCluster) {
        guard let viewport else { return }
        move(to: MapClustering.expansion(of: marker, points: clusterPoints, from: viewport))
    }

    private func zoom(by step: Double) {
        guard let viewport else { return }
        let zoom = min(max(viewport.zoom.rounded() + step, 2), 19)
        move(to: MapClustering.viewport(center: viewport.center, zoom: zoom, width: viewport.width, height: viewport.height))
    }

    private func openInMaps() {
        guard let place = places.first, place.radiusM == nil else { return }
        let query = place.title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "https://maps.apple.com/?ll=\(place.point.latitude),\(place.point.longitude)&q=\(query)") {
            openURL(url)
        }
    }

    // MARK: Overlays

    /// Leaflet's +/- bar: on the left, centred in the usable area between the top bar and the tab bar.
    private var zoomControls: some View {
        VStack(spacing: 0) {
            zoomButton("+", label: L10n.Places.zoomIn, identifier: "map-zoom-in") { zoom(by: 1) }
            Rectangle().fill(theme.line).frame(width: 30, height: 1)
            zoomButton("−", label: L10n.Places.zoomOut, identifier: "map-zoom-out") { zoom(by: -1) }
        }
        .background(theme.page)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .padding(.leading, 10)
        .offset(y: 5)
    }

    private func zoomButton(_ glyph: String, label: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(glyph)
                .font(.lexendFixed(22, .bold))
                .foregroundStyle(theme.ink)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

}

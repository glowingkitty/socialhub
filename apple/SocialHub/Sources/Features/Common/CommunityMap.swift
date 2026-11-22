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

    @State private var position: MapCameraPosition = .automatic
    @State private var viewport: ClusterViewport?
    @State private var fittedKey: String?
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
        .background(theme.isDark ? Color.hex(0x1d2124) : Color.hex(0xf2efe9))
        .overlay {
            if places.isEmpty { noResults }
        }
        .overlay(alignment: .leading) {
            if mode == .full { zoomControls }
        }
        .environment(\.colorScheme, theme.isDark ? .dark : .light)
        .onChange(of: placesKey) { _, _ in fit() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(kind == .event ? "Map of events" : "Map of community spaces")
        .accessibilityIdentifier(mode == .full ? "community-map-full" : (mode == .mini ? "community-map" : "place-map"))
    }

    // MARK: Map

    private var map: some View {
        let markers = currentMarkers
        let singles = markers.filter { !$0.isCluster }
        let bubbles = markers.filter { $0.isCluster }
        return Map(position: $position, interactionModes: interactionModes) {
            ForEach(singles) { marker in
                Annotation(title(of: marker), coordinate: marker.center.mapCoordinate, anchor: PlacePinMarker.anchor) {
                    pinButton(marker)
                }
                .annotationTitles(.hidden)
            }
            ForEach(bubbles) { marker in
                Annotation("\(marker.count) \(kind == .event ? "events" : "spaces")", coordinate: marker.center.mapCoordinate, anchor: .center) {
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

    private var currentMarkers: [PointCluster] {
        guard let viewport else {
            return places.map { PointCluster(memberIds: [$0.id], center: $0.point) }
        }
        let excluded: Set<String> = selectedId.isEmpty ? [] : [selectedId]
        return MapClustering.clusters(clusterPoints, viewport: viewport, excluded: excluded)
    }

    private func title(of marker: PointCluster) -> String {
        places.first { $0.id == marker.memberIds[0] }?.title ?? ""
    }

    private func pinButton(_ marker: PointCluster) -> some View {
        let id = marker.memberIds[0]
        let name = title(of: marker)
        return Button {
            if mode == .still { openInMaps() } else { onSelect(id) }
        } label: {
            PlacePinMarker(title: name, selected: id == selectedId)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(mode == .still ? "Open \(name) in Maps" : "View \(name) on \(kind == .event ? "events" : "spaces") map")
        .accessibilityAddTraits(id == selectedId ? .isSelected : [])
        .accessibilityIdentifier("map-pin-\(id)")
    }

    private func bubbleButton(_ marker: PointCluster) -> some View {
        Button { zoomInto(marker) } label: { ClusterBubble(count: marker.count) }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel("\(marker.count) \(kind == .event ? "events" : "spaces") here. Zoom in")
            .accessibilityIdentifier("map-cluster")
    }

    // MARK: Camera

    private var placesKey: String {
        places.map(\.id).joined(separator: "|") + "@\(center?.latitude ?? 0),\(center?.longitude ?? 0)"
    }

    private var padding: ClusterPadding {
        switch mode {
        case .full: return ClusterPadding(top: 150, left: 60, bottom: 170, right: 130)
        case .mini: return ClusterPadding(top: 84 + Double(topInset), left: 60, bottom: 30, right: 130)
        case .still: return ClusterPadding(top: 40 + Double(topInset), left: 30, bottom: 30, right: 130)
        }
    }

    /// Fit the places once per set of places (and once the map has a size).
    private func fit() {
        guard size.width > 0, size.height > 0, fittedKey != placesKey else { return }
        let animated = fittedKey != nil && !reduced
        fittedKey = placesKey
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
        guard let place = places.first else { return }
        let query = place.title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "https://maps.apple.com/?ll=\(place.point.latitude),\(place.point.longitude)&q=\(query)") {
            openURL(url)
        }
    }

    // MARK: Overlays

    /// Leaflet's +/- bar: on the left, centred in the usable area between the top bar and the tab bar.
    private var zoomControls: some View {
        VStack(spacing: 0) {
            zoomButton("+", label: "Zoom in", identifier: "map-zoom-in") { zoom(by: 1) }
            Rectangle().fill(theme.line).frame(width: 30, height: 1)
            zoomButton("−", label: "Zoom out", identifier: "map-zoom-out") { zoom(by: -1) }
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

    private var noResults: some View {
        Text("No matching places")
            .font(.lexend(12.8))
            .foregroundStyle(Color.hex(0x253b32))
            .frame(maxWidth: .infinity)
            .padding(8)
            .background(Color.white.opacity(0.87))
            .allowsHitTesting(false)
    }
}

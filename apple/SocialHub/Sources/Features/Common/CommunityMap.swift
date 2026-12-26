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
    var locationName: String? = nil
    /// A saved space: its own pin, never folded into a cluster.
    var saved = false
}

enum CommunityMapMode {
    case mini, full, still
}

struct CommunityMap: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics
    @Environment(\.openURL) private var openURL

    let kind: GatheringKind
    let places: [MapPlace]
    var selectedId: String = ""
    var mode: CommunityMapMode = .mini
    /// The current city: the first view fits the places within 25 km of it.
    var center: GeoPoint?
    /// Extra height above the map's own area (the mini map runs up behind the status bar).
    var topInset: CGFloat = 0
    /// The lower part that fades into the page: the map's own credit stays above it.
    var bottomFade: CGFloat = 0
    var onSelect: (String) -> Void = { _ in }
    var onExpand: (() -> Void)?
    var onOpenCluster: ((MapLocationFilter) -> Void)?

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
            place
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

    /// iPhone and iPad: only the full map is live (MapPicture.swift).
    @ViewBuilder private var place: some View {
        #if os(iOS)
        if mode == .full { map } else { picture }
        #else
        map
        #endif
    }

    #if os(iOS)
    private var picture: some View {
        ZStack {
            if let viewport {
                let (markers, titles) = currentMarkers
                MapPicture(viewport: viewport, bottomFade: bottomFade)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if mode == .still { openInMaps() } else { onExpand?() }
                    }
                MapPins {
                    ForEach(places.filter { $0.radiusM != nil }) { place in
                        let across = viewport.length(metres: place.radiusM ?? 0) * 2
                        Circle().fill(theme.accent.opacity(0.12))
                            .overlay { Circle().strokeBorder(theme.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 5])) }
                            .frame(width: across, height: across)
                            .allowsHitTesting(false)
                            .mapSpot(viewport.point(place.point), anchor: .center)
                    }
                    // A place outside the picture would still reach in with its name.
                    ForEach(markers.filter { viewport.shows($0.center) }) { marker in
                        if marker.isCluster {
                            bubbleButton(marker)
                                .mapSpot(viewport.point(marker.center), anchor: isMaxZoom ? PlacePinMarker.anchor : .center)
                        } else {
                            pinButton(marker, name: titles[marker.memberIds[0]] ?? "")
                                .mapSpot(viewport.point(marker.center), anchor: PlacePinMarker.anchor)
                        }
                    }
                }
            }
        }
        .clipped()
    }
    #endif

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
                Annotation(kind == .event ? L10n.Places.clusterEventsTitle(count: marker.count) : L10n.Places.clusterSpacesTitle(count: marker.count), coordinate: marker.center.mapCoordinate, anchor: isMaxZoom ? PlacePinMarker.anchor : .center) {
                    bubbleButton(marker)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
        .safeAreaPadding(.bottom, mode == .full ? metrics.bottomInset : bottomFade)
        .onMapCameraChange(frequency: .onEnd) { context in
            viewport = ClusterViewport(region: context.region, size: size)
        }
        // Full-map annotation buttons own their taps. A map-wide tap is only needed in the
        // mini map and on detail pages, where the uncovered map has its own action.
        .gesture(TapGesture().onEnded {
            if mode == .still { openInMaps() }
            else { onExpand?() }
        }, including: mode == .full ? .none : .all)
    }

    private var interactionModes: MapInteractionModes {
        switch mode {
        case .full: return .all
        case .mini: return [.zoom]
        case .still: return []
        }
    }

    private var clusterPoints: [ClusterPoint] { places.filter { !$0.saved }.map { ClusterPoint(id: $0.id, point: $0.point) } }

    /// Markers in and around the visible area only: hundreds of annotations off screen stall
    /// the main thread.
    private var currentMarkers: (markers: [PointCluster], titles: [String: String]) {
        cache.value(for: MarkerKey(places: places, viewport: viewport, selectedId: selectedId)) {
            let titles = Dictionary(places.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
            // Before the first fit there is no area to show markers in.
            guard let viewport else { return (places.count > 50 ? [] : places.map { PointCluster(memberIds: [$0.id], center: $0.point) }, titles) }
            let all = MapClustering.clusters(clusterPoints, viewport: viewport)
            let pinned = places.filter(\.saved).map { PointCluster(memberIds: [$0.id], center: $0.point) }
            return (MapClustering.visible(all, in: viewport) + pinned, titles)
        }
    }

    private func pinButton(_ marker: PointCluster, name: String) -> some View {
        let id = marker.memberIds[0]
        return Button {
            if mode == .still { openInMaps() } else { onSelect(id) }
        } label: {
            PlacePinMarker(title: name, selected: id == selectedId, showsLabel: !isTiny, saved: places.contains { $0.id == id && $0.saved })
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(mode == .still ? L10n.Places.openInMapsTitle(title: name)
            : kind == .event ? L10n.Places.viewOnEventsMap(title: name) : L10n.Places.viewOnSpacesMap(title: name))
        .accessibilityAddTraits(id == selectedId ? .isSelected : [])
        .accessibilityIdentifier("map-pin-\(id)")
    }

    /// The map on a place's card: no room for a name, which stands beside it anyway.
    private var isTiny: Bool { mode == .still && size.height > 0 && size.height < 120 }

    private var isMaxZoom: Bool { (viewport?.zoom ?? 0) >= MapClustering.maxClusterZoom - 0.1 }

    private func bubbleButton(_ marker: PointCluster) -> some View {
        let title = kind == .event ? L10n.Places.clusterEventsTitle(count: marker.count) : L10n.Places.clusterSpacesTitle(count: marker.count)
        return Button {
            guard let viewport else { return }
            if let target = MapClustering.expansion(of: marker, points: clusterPoints, from: viewport) {
                move(to: target)
            } else {
                let ids = Set(marker.memberIds)
                let members = places.filter { ids.contains($0.id) }
                onOpenCluster?(MapLocationFilter(ids: marker.memberIds, names: members.map(\.locationName)))
            }
        } label: {
            if isMaxZoom { CountedPlacePin(count: marker.count) }
            else { ClusterBubble(count: marker.count) }
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(title)
        .accessibilityIdentifier("map-cluster")
    }

    // MARK: Camera

    private var padding: ClusterPadding {
        switch mode {
        case .full: return ClusterPadding(top: 150, left: 60, bottom: 170, right: 130)
        #if os(iOS)
        case .mini: return ClusterPadding(top: 84 + Double(topInset), left: 60, bottom: 30 + Double(bottomFade), right: 130)
        #else
        case .mini: return ClusterPadding(top: 84 + Double(topInset), left: 60, bottom: 30, right: 130)
        #endif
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
            #if os(iOS)
            if mode != .full {
                viewport = .around(places[0].point, metres: radius * 2.6, size: size)
                return
            }
            #endif
            let region = MKCoordinateRegion(center: places[0].point.mapCoordinate,
                                            latitudinalMeters: radius * 2.6, longitudinalMeters: radius * 2.6)
            if animated { withAnimation(Motion.page) { position = .region(region) } } else { position = .region(region) }
            return
        }
        let focus = MapClustering.focus(places.map(\.point), around: center)
        var target = MapClustering.fit(focus, width: Double(size.width), height: Double(size.height), padding: padding)
        #if os(iOS)
        // The pin stands above its place: a little lower, so its head is whole.
        if isTiny { target = target.part(x: 0, y: -14, width: target.width, height: target.height) }
        #endif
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

    private func zoom(by step: Double) {
        guard let viewport else { return }
        let zoom = min(max(viewport.zoom.rounded() + step, 2), 19)
        move(to: MapClustering.viewport(center: viewport.center, zoom: zoom, width: viewport.width, height: viewport.height))
    }

    private func openInMaps() {
        guard let place = places.first, place.radiusM == nil else { return }
        if let url = gatheringMapsURL(point: place.point, label: place.title) { openURL(url) }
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

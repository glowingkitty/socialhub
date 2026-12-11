// Posts map (the map/list button): MapKit with each visible post pinned at its stored
// precision as a round author photo. Pins closer than 60pt on screen merge into a cluster
// (page-coloured disc, accent ring, up to three photos and the count at the bottom left),
// recomputed when the camera stops. Tapping a pin opens the post; tapping a cluster zooms in,
// or opens its posts together when they share one spot. First view: the posts around the
// current city, or close up on a tapped post place with that post's pin highlighted (accent ring,
// halo, slightly larger, on top, with its "Author: excerpt" preview open above it). Each list has
// its own map (the feed's, a profile's Posts tab's): the tapped post always gets its pin there.
// Follows the app's light/dark theme.
//
// Web counterparts: frontend/src/lib/components/PeopleMap.tsx, PeopleMap.css (pins, clusters),
// frontend/src/lib/pages/PostsPage.tsx (postPins, onOpen/onOpenMany),
// frontend/src/lib/people-map.ts (initialPins), frontend/src/lib/map-theme.ts (dark map),
// frontend/src/lib/post-place.ts (postMapFocus, `.focused-post-marker`, `.focused-post-tip`)
import SwiftUI
import MapKit
import SocialHubKit

struct PostsMap: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics
    let pins: [PostPin]
    let center: GeoPoint?
    var embedded = false
    var latestID: String? = nil
    /// A tapped post place: centre there close up (web zoom 16) and highlight that post's pin.
    var focus: PostMapFocus? = nil
    let open: ([String]) -> Void

    @State private var position: MapCameraPosition = .automatic
    @State private var viewport: MapViewport?
    @State private var fittedKey: String?
    /// The focus stamp already shown (a refit for new pins must not undo a later pan).
    @State private var focusedStamp = 0

    private var validPins: [PostPin] { pins.filter { CLLocationCoordinate2DIsValid(coordinate($0.point)) } }
    private var pinKey: String { validPins.map(\.id).sorted().joined(separator: "|") }

    private var clusters: [PinCluster] {
        guard let viewport else { return [] }
        // The highlighted pin is drawn last, on top of its neighbours.
        let all = PinClustering.clusters(validPins, viewport: viewport)
        guard let id = focus?.postID else { return all }
        return all.filter { !$0.members.contains { $0.id == id } } + all.filter { $0.members.contains { $0.id == id } }
    }

    private var showsTimes: Bool {
        guard let viewport else { return false }
        let span = (viewport.east - viewport.west + 360).truncatingRemainder(dividingBy: 360)
        // Web Mercator at zoom 13, accounting for this view's point width.
        return span > 0 && viewport.width * 360 / (256 * span) >= 8_192
    }

    var body: some View {
        GeometryReader { proxy in
            Map(position: $position, interactionModes: [.pan, .zoom]) {
                ForEach(clusters) { cluster in
                    Annotation(annotationTitle(cluster), coordinate: coordinate(cluster.point), anchor: .center) {
                        marker(cluster)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
            .safeAreaPadding(.top, embedded ? 0 : metrics.topInset)
            .safeAreaPadding(.bottom, embedded ? 0 : metrics.bottomInset)
            .onMapCameraChange(frequency: .onEnd) { context in
                // The visible map rect covers the whole view (also under the bars).
                let rect = context.rect
                let topLeft = MKMapPoint(x: rect.minX, y: rect.minY).coordinate
                let bottomRight = MKMapPoint(x: rect.maxX, y: rect.maxY).coordinate
                viewport = MapViewport(north: topLeft.latitude, south: bottomRight.latitude,
                                       west: topLeft.longitude, east: bottomRight.longitude,
                                       width: Double(proxy.size.width), height: Double(proxy.size.height))
            }
            .onChange(of: proxy.size, initial: true) { _, size in fit(size: size) }
            .onChange(of: pinKey) { _, _ in fit(size: proxy.size) }
            // A new tap on a post place while the map is open: centre there again.
            .onChange(of: focus?.stamp) { _, _ in fit(size: proxy.size) }
        }
        .themedMapSurface()
        .ignoresSafeArea(edges: embedded ? [] : .all)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Posts.mapOfPosts)
        .accessibilityIdentifier("posts-map")
    }

    private func coordinate(_ point: GeoPoint) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
    }

    private func annotationTitle(_ cluster: PinCluster) -> String {
        cluster.count == 1 ? (cluster.members.first?.name ?? "") : L10n.Posts.postsHere(count: cluster.count)
    }

    // MARK: Camera

    /// First view (and after the filters change the set): fit the posts around the city.
    private func fit(size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if let focus, CLLocationCoordinate2DIsValid(coordinate(focus.point)), focus.stamp != focusedStamp {
            focusedStamp = focus.stamp
            fittedKey = pinKey
            return centre(on: focus.point, size: size)
        }
        guard fittedKey != pinKey else { return }
        fittedKey = pinKey
        let city = center.flatMap { CLLocationCoordinate2DIsValid(coordinate($0)) ? $0 : nil }
        let focus = PostPin.initial(validPins, center: city)
        let points = focus.isEmpty ? [city ?? GeoPoint(latitude: 52.52, longitude: 13.405)] : focus.map(\.point)
        guard let region = PinClustering.fit(points, padding: 1.6, minimumSpan: focus.count > 1 ? 0.03 : 0.02) else { return }
        // Keep the aspect of the screen so the projection used for clustering matches MapKit.
        let aspect = Double(size.width / size.height)
        var latitudeDelta = region.latitudeDelta
        var longitudeDelta = region.longitudeDelta
        let mercatorFactor = 1 / max(cos(region.center.latitude * Double.pi / 180), 0.1)
        if longitudeDelta / (latitudeDelta * mercatorFactor) < aspect {
            longitudeDelta = latitudeDelta * mercatorFactor * aspect
        } else {
            latitudeDelta = longitudeDelta / (mercatorFactor * aspect)
        }
        let proposed = MKCoordinateRegion(center: coordinate(region.center),
                                          span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta))
        guard let mkRegion = proposed.validForCamera else { return }
        position = .region(mkRegion)
        viewport = MapViewport(center: region.center, latitudeDelta: mkRegion.span.latitudeDelta, longitudeDelta: mkRegion.span.longitudeDelta,
                               width: Double(size.width), height: Double(size.height))
    }

    /// A tapped post place: that spot, close up (web `setView(spot, 16)`), instead of fitting all pins.
    private func centre(on point: GeoPoint, size: CGSize) {
        let aspect = Double(size.width / size.height)
        let longitudeDelta = PostMapFocus.longitudeSpan(width: Double(size.width))
        let mercatorFactor = 1 / max(cos(point.latitude * Double.pi / 180), 0.1)
        let latitudeDelta = longitudeDelta / (mercatorFactor * aspect)
        let proposed = MKCoordinateRegion(center: coordinate(point),
                                          span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta))
        guard let target = proposed.validForCamera else { return }
        position = .region(target)
        viewport = MapViewport(center: point, latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta,
                               width: Double(size.width), height: Double(size.height))
    }

    private func tap(_ cluster: PinCluster) {
        Haptics.tap()
        if cluster.count == 1 || cluster.inseparable {
            open(cluster.members.map(\.id))
            return
        }
        guard let region = PinClustering.fit(cluster.members.map(\.point), padding: 2.2, minimumSpan: 0.004) else { return }
        let proposed = MKCoordinateRegion(center: coordinate(region.center),
                                          span: MKCoordinateSpan(latitudeDelta: region.latitudeDelta, longitudeDelta: region.longitudeDelta))
        guard let target = proposed.validForCamera else { return }
        if reduced {
            position = .region(target)
        } else {
            withAnimation(.easeInOut(duration: 0.4)) { position = .region(target) }
        }
    }

    // MARK: Markers

    @ViewBuilder
    private func marker(_ cluster: PinCluster) -> some View {
        if cluster.count == 1, let pin = cluster.members.first {
            TimelineView(.periodic(from: .now, by: 60)) { _ in
                let time = showsTimes ? model.postById(pin.id).map { PostTime.label($0, now: Date(), compact: true) } : nil
                Button { tap(cluster) } label: {
                    PostPinView(avatar: pin.avatar, person: author(of: pin), latest: pin.id == latestID,
                                focused: pin.id == focus?.postID)
                        .overlay(alignment: .trailing) {
                            if let time {
                                Text(time)
                                    .font(.lexend(11, .semibold))
                                    .foregroundStyle(theme.ink)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(theme.surface, in: Capsule())
                                    .overlay(Capsule().strokeBorder(theme.line))
                                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                                    .fixedSize()
                                    .alignmentGuide(.trailing) { $0[.leading] - 3 }
                            }
                        }
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(pin.id == latestID ? L10n.Posts.a11yLatestPin(name: pin.name) : pin.name)
                .accessibilityValue(time ?? "")
                .accessibilityHint(L10n.Posts.a11yOpensPost)
                .accessibilityAddTraits(pin.id == focus?.postID ? .isSelected : [])
                .accessibilityIdentifier("map-pin-\(pin.id)")
                .overlay(alignment: .top) {
                    // The tapped post's excerpt stays open above its pin like a small preview card
                    // (web PeopleMap `.focused-post-tip`).
                    if pin.id == focus?.postID {
                        FocusedPostTip(text: pin.name)
                            .alignmentGuide(.top) { $0[.bottom] + 10 }
                    }
                }
            }
        } else {
            Button { tap(cluster) } label: {
                let pins = Array(cluster.members.prefix(3))
                PostClusterView(avatars: pins.map(\.avatar), people: pins.map(author(of:)), count: cluster.count)
            }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(L10n.Posts.postsHere(count: cluster.count))
                .accessibilityHint(cluster.inseparable ? L10n.Posts.a11yOpensPosts : L10n.Posts.a11yZoomsIn)
                .accessibilityIdentifier("map-cluster")
        }
    }

    private func author(of pin: PostPin) -> Person? {
        model.postById(pin.id).flatMap { model.person($0.authorId) }
    }
}

/// Round 48pt author photo with a 3pt page-coloured ring (`.people-map-pin`). The post whose
/// place was tapped: an accent ring with a soft 6pt halo, 15 % larger (`.focused-post-marker`).
/// "Lena: Eight seconds of colour…" above the highlighted pin: at most 220 pt wide, wrapping.
struct FocusedPostTip: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(.lexend(12.5, .semibold))
            .foregroundStyle(theme.ink)
            .lineSpacing(2)
            .lineLimit(4)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.2), radius: 7, x: 0, y: 4)
            .frame(width: 240)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("focused-post-tip")
    }
}

struct PostPinView: View {
    @Environment(\.theme) private var theme
    let avatar: String
    let person: Person?
    var latest = false
    var focused = false
    var body: some View {
        Avatar(path: avatar, size: 48, id: person?.id, name: person?.name)
            .background(Circle().fill(theme.surfaceStrong))
            .overlay(Circle().strokeBorder(latest || focused ? theme.accent : theme.page, lineWidth: 3))
            .background {
                if focused { Circle().fill(theme.accent.opacity(0.35)).padding(-6) }
            }
            .shadow(color: Color.black.opacity(0.33), radius: 4, x: 0, y: 2)
            .scaleEffect(focused ? 1.15 : 1)
    }
}

/// 56pt cluster: page disc, 3pt accent ring, up to three 30pt photos, count bottom left
/// (`.people-map-cluster`, `.people-map-count`).
struct PostClusterView: View {
    @Environment(\.theme) private var theme
    let avatars: [String]
    let people: [Person?]
    let count: Int

    private static let offsets: [CGPoint] = [CGPoint(x: 4, y: 6), CGPoint(x: 16, y: 3), CGPoint(x: 12, y: 15)]

    var body: some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(theme.page)
            ForEach(Array(avatars.enumerated()), id: \.offset) { entry in
                let person = people[entry.offset]
                Avatar(path: entry.element, size: 30, id: person?.id, name: person?.name)
                    .overlay(Circle().strokeBorder(theme.page, lineWidth: 2))
                    .offset(x: 3 + Self.offsets[min(entry.offset, 2)].x, y: 3 + Self.offsets[min(entry.offset, 2)].y)
            }
            Circle().strokeBorder(theme.accent, lineWidth: 3)
        }
        .frame(width: 56, height: 56)
        .shadow(color: Color.black.opacity(0.33), radius: 4, x: 0, y: 2)
        .overlay(alignment: .bottomLeading) {
            Text("\(count)")
                .font(.lexendFixed(12.8, .bold))
                .foregroundStyle(theme.inverse)
                .padding(.horizontal, 6)
                .frame(minWidth: 26, minHeight: 26)
                .background(Capsule().fill(theme.accent))
                .offset(x: -6, y: 6)
        }
    }
}

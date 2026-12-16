// SwiftUI/MapKit side of the shared map clustering (the maths is SocialHubKit's
// `MapClustering`): region conversions, the teardrop place pin, the count bubble and the
// name label, styled like the web's Leaflet markers in light and dark.
//
// Web counterparts: frontend/src/lib/map-pin-svg.ts, map-pin.css, map-pin.ts,
// frontend/src/lib/components/CommunityLeaflet.css (.community-pin, .community-cluster)
import SwiftUI
import MapKit
import SocialHubKit

extension ClusterViewport {
    init(region: MKCoordinateRegion, size: CGSize) {
        self.init(center: GeoPoint(latitude: region.center.latitude, longitude: region.center.longitude),
                  latitudeDelta: region.span.latitudeDelta, longitudeDelta: region.span.longitudeDelta,
                  width: Double(max(size.width, 1)), height: Double(max(size.height, 1)))
    }

    var region: MKCoordinateRegion {
        MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude),
                           span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta))
    }
}

extension GeoPoint {
    var mapCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

extension MKCoordinateRegion {
    /// Use at the MapKit boundary before passing a fitted region to the SwiftUI map.
    var validForCamera: MKCoordinateRegion? {
        guard CLLocationCoordinate2DIsValid(center),
              let span = PeopleMapClusters.cameraSpan(latitude: span.latitudeDelta, longitude: span.longitudeDelta)
        else { return nil }
        return MKCoordinateRegion(center: center,
                                  span: MKCoordinateSpan(latitudeDelta: span.latitude, longitudeDelta: span.longitude))
    }
}

/// The web's shared teardrop pin path (32×44 box, tip at 16,43):
/// `M16 43C16 43 3 27.6 3 16a13 13 0 0 1 26 0c0 11.6-13 27-13 27z`.
struct PlacePinShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 32, sy = rect.height / 44
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        path.move(to: p(16, 43))
        path.addCurve(to: p(3, 16), control1: p(16, 43), control2: p(3, 27.6))
        // Head: from the left (180°) over the top to the right (360°) in y-down coordinates.
        path.addRelativeArc(center: p(16, 16), radius: 13 * sx, startAngle: .degrees(180), delta: .degrees(180))
        path.addCurve(to: p(16, 43), control1: p(29, 27.6), control2: p(16, 43))
        path.closeSubpath()
        return path
    }
}

/// Teardrop pin in the accent colour with a white dot and white outline. A saved space: white
/// with an accent outline and a bookmark, a little larger (web `placePinSvg(true)`).
struct PlacePin: View {
    @Environment(\.theme) private var theme
    var selected = false
    var saved = false
    var body: some View {
        ZStack(alignment: .topLeading) {
            PlacePinShape().fill(saved ? Color.white : theme.accent)
            PlacePinShape().stroke(saved ? theme.accent : Color.white, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            if saved {
                Image(systemName: "bookmark.fill").font(.system(size: 14, weight: .bold))
                    .foregroundStyle(theme.accent).frame(width: 32, height: 32)
            } else {
                Circle().fill(Color.white).frame(width: 10.4, height: 10.4).offset(x: 10.8, y: 10.8)
            }
        }
        .frame(width: 32, height: 44)
        .shadow(color: .black.opacity(0.33), radius: 1.5, x: 0, y: 2)
        .scaleEffect((selected ? 1.2 : 1) * (saved ? 1.15 : 1), anchor: UnitPoint(x: 0.5, y: 43.0 / 44.0))
        .accessibilityHidden(true)
    }
}

/// Pin plus the place name beside its head (`.community-pin` / `.community-pin-label`).
/// The view's own frame is the pin, so `PlacePinMarker.anchor` puts the tip on the place.
struct PlacePinMarker: View {
    @Environment(\.theme) private var theme
    let title: String
    var selected = false
    var showsLabel = true
    var saved = false

    static let anchor = UnitPoint(x: 0.5, y: 43.0 / 44.0)

    var body: some View {
        PlacePin(selected: selected, saved: saved)
            .overlay(alignment: .topLeading) {
                if showsLabel {
                    Text(title)
                        .font(.lexendFixed(11.2, .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(selected ? theme.inverse : theme.ink)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? theme.accent : theme.page))
                        .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 1)
                        // Max 9.5rem; shorter names keep their own width.
                        .frame(width: 152, alignment: .leading)
                        .offset(x: 36, y: 5)
                        .allowsHitTesting(false)
                }
            }
    }
}

/// 44pt count bubble: accent fill, 3pt page ring, soft accent halo (`.community-cluster`).
struct ClusterBubble: View {
    @Environment(\.theme) private var theme
    let count: Int
    var body: some View {
        Text("\(count)")
            .font(.lexendFixed(15.2, .bold))
            .foregroundStyle(theme.inverse)
            .frame(width: 44, height: 44)
            .background(Circle().fill(theme.accent))
            .overlay(Circle().strokeBorder(theme.page, lineWidth: 3))
            .background(Circle().fill(theme.accent.opacity(0.28)).padding(-5))
            .shadow(color: .black.opacity(0.33), radius: 4, x: 0, y: 2)
    }
}


// Web counterpart: SectionOverview.tsx and SectionOverview.css.
struct MapLocationFilter: Equatable {
    let ids: Set<String>
    let name: String?

    init(ids: [String], names: [String?]) {
        self.ids = Set(ids)
        let first = names.first.flatMap { $0 }?.trimmingCharacters(in: .whitespacesAndNewlines)
        name = first.flatMap { value in
            !value.isEmpty && names.allSatisfy { $0?.trimmingCharacters(in: .whitespacesAndNewlines) == value } ? value : nil
        }
    }

    func eventGroups(_ events: [EventItem]) -> [ListGroup<EventItem>] {
        func start(_ item: EventItem) -> Date {
            ItemDates.date(item.startsAt) ?? ListGrouper.eventDate(item.date, time: item.time) ?? .distantFuture
        }
        return ListGrouper.flatList(events.filter { ids.contains($0.id) }, by: { a, b in
            let aStart = start(a), bStart = start(b)
            if aStart != bStart { return aStart < bStart }
            return a.title.localizedCompare(b.title) == .orderedAscending
        })
    }
}

struct MapLocationFilterChip: View {
    @Environment(\.theme) private var theme
    let filter: MapLocationFilter
    let clear: () -> Void

    var body: some View {
        Button(action: clear) {
            HStack(spacing: 8) {
                Text(filter.name.map { L10n.Places.atLocation(place: $0) } ?? L10n.Places.atThisLocation)
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
            }
            .font(.lexend(14, .medium))
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(theme.surfaceSoft, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.line))
            .shadow(color: theme.shadow, radius: 3, y: 2)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(L10n.Places.removeLocationFilter(place: filter.name ?? L10n.Places.thisLocation))
        .accessibilityIdentifier("map-location-filter")
    }
}

struct CountedPlacePin: View {
    @Environment(\.theme) private var theme
    let count: Int

    var body: some View {
        PlacePin()
            .overlay(alignment: .topTrailing) {
                Text(String(count))
                    .font(.lexend(11, .bold))
                    .foregroundStyle(theme.inverse)
                    .padding(3)
                    .background(theme.accent, in: Capsule())
            }
    }
}

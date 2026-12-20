// The one place picker (owner request, 29 Nov 2026): "Where did you meet?" in the contact form
// and "Where is this post from?" in the post composer, with the same lookups, map and choices;
// only the wording differs (`PlacePurpose`, SocialHubKit/PostPlacePick.swift `PlacePickerCopy`).
// A compact button asks for the position only when tapped ("Add where you met"; the composer
// opens the picker only when asked for a place and locates right away, `startLocating`). With a
// position: a MapKit map at your spot with the teardrop pin and the nearby named places (closest
// preselected; an event or space within 300 m comes first, SocialHubKit
// PrivateProfile.nearestGathering). Without one: the place search right away and a map at the
// fallback (home city or the last place used) where a tap sets the pin. Typing a place and
// pressing return keeps it as typed text. After a scan (`autoLocate`) it finds where you met
// right away when location is already allowed (it never asks by itself). Lookups are Apple's
// (PlaceServices.swift; allowed difference: MapKit tiles and services instead of OpenStreetMap).
//
// Web counterparts: frontend/src/lib/components/PlacePicker.tsx, PlacePicker.css,
// frontend/src/lib/components/PlaceMap.tsx, PlaceMap.css
// The place picker. For "Where did you meet?" it lists SocialHub's own events and spaces first
// ("On SocialHub", filtered locally as you type), the map's places below ("Other places").
//
// Web counterparts: frontend/src/lib/components/PlacePicker.tsx, frontend/src/lib/met-default.ts
import SwiftUI
import MapKit
import SocialHubKit

/// SocialHub's events and spaces the picker may list first (kit `MetDefault.rankEntries`).
struct MetSource {
    var events: [EventItem]
    var spaces: [SpaceItem]
    var fixtures: DemoFixtures?
}

struct PlacePicker: View {
    @Environment(\.theme) private var theme
    @Binding var value: MeetingPlace?
    /// Where the map opens without your position.
    var fallback: GeoPoint?
    /// A photo biases the map and search without selecting a place.
    var photoPosition: GeoPoint?
    /// After a scan: locate right away when location is already granted (never prompts by itself).
    var autoLocate = false
    /// Events and spaces: the closest one within 300 m is preferred over map places.
    /// Events (only from 2 h before they start until 2 h after they end) and spaces.
    var gatherings: [GatheringPlace] = []
    /// "Where did you meet?": events and spaces on SocialHub, listed above the map's places.
    var socialHub: MetSource?
    var previousPlaces: [MeetingPlace] = []
    /// What the place is for: where you met someone (add contact) or where a post is from (composer).
    var purpose: PlacePurpose = .met
    /// Look up your position as soon as the picker opens (the person just asked for a place).
    var startLocating = false
    var inSheet = false
    /// Called with your position once known (prefills the home city).
    var onLocated: (GeoPoint) -> Void = { _ in }
    /// A place was chosen (the form derives the home city from it; the composer the post location).
    var onChoose: (MeetingPlace?) -> Void = { _ in }

    enum Stage { case idle, locating, here, search }
    enum NearbyState { case none, loading, ready, failed }

    @State private var stage: Stage = .idle
    @State private var nearbyState: NearbyState = .none
    @State private var position: GeoPoint?
    @State private var nearby: [NearbyPlace] = []
    @State private var showNearby = true
    @State private var query = ""
    @State private var results: [MeetingPlace] = []
    @State private var searching = false
    @State private var camera: MapCameraPosition = .automatic
    @State private var fetcher: LocationFetcher?
    /// Location was refused or unavailable: the composer's "Find places near me" is not offered again.
    @State private var unavailable = false
    /// A lookup that finishes after the picker closed (the composer closes it on "Just the city")
    /// must not choose a place any more.
    @State private var open = PickerOpen()
    /// The pin while it is dragged (web PlaceMap: drag the pin to move the spot).
    @State private var pinDrag: CGSize = .zero
    @FocusState private var searchFocused: Bool

    /// Berlin centre: the demo's last resort.
    static let defaultCenter = GeoPoint(latitude: 52.52, longitude: 13.405)
    private static let mapSpace = "place-picker-map"

    private var copy: PlacePickerCopy { PlacePickerCopy.of(purpose) }

    var body: some View {
        Group {
            if !inSheet && (stage == .idle || (stage == .locating && value == nil)) {
                compact
            } else {
                expanded
            }
        }
        .onAppear {
            open.value = true
            if (value != nil || photoPosition != nil) && stage == .idle { stage = .search }
            if startLocating, value == nil, stage == .idle {
                locate(automatic: true)
            } else if autoLocate, value == nil, stage == .idle, LocationFetcher.isGranted {
                locate(automatic: true)
            }
        }
        .onDisappear { open.value = false }
        // A default place that arrives after the picker opened (docs/specs/met-default.md).
        .onChange(of: value) { _, place in
            if place != nil && stage == .idle { stage = .search }
        }
    }

    // MARK: Compact

    private var compact: some View {
        Button { locate() } label: {
            HStack(spacing: 11.2) {
                PlacePinView(width: 20)
                Text(stage == .locating ? L10n.Places.locating : copy.add)
                    .font(.lexend(16))
                    .foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(L10n.Places.recommended)
                    .font(.lexend(11.2, .semibold))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 8.8).padding(.vertical, 3.2)
                    .background(Capsule().fill(theme.accentSoft))
            }
            .padding(.leading, 12).padding(.trailing, 15.2)
            .frame(minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.surfaceStrong))
        }
        .buttonStyle(.pressable)
        .disabled(stage == .locating)
        .accessibilityLabel(stage == .locating ? L10n.Places.locatingA11y : copy.add)
        .accessibilityHint(L10n.Places.recommended)
        .accessibilityIdentifier("place-add")
    }

    // MARK: Expanded

    private var pin: GeoPoint? {
        if let point = value?.point { return point }
        return stage == .here ? position : nil
    }

    private var center: GeoPoint { pin ?? position ?? photoPosition ?? fallback ?? Self.defaultCenter }

    private var statusMessage: String {
        guard stage == .here else { return "" }
        switch nearbyState {
        case .loading: return L10n.Places.nearbyLoading
        case .failed: return L10n.Places.nearbyFailed
        case .ready where nearby.isEmpty: return L10n.Places.nearbyNone
        default: return ""
        }
    }

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !inSheet { Text(copy.title)
                .font(.lexend(16))
                .foregroundStyle(theme.muted)
                .padding(.horizontal, 15.2)
                .frame(height: 45, alignment: .leading)
                .accessibilityAddTraits(.isHeader) }
            map
            controls.padding(8)
        }
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.surfaceStrong))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(copy.title)
        .accessibilityIdentifier("place-picker")
    }

    private var map: some View {
        MapReader { proxy in
            Map(position: $camera, interactionModes: [.pan, .zoom]) {
                if let pin {
                    let coordinate = CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
                    Annotation(purpose == .post ? L10n.Places.postPlace : L10n.Places.meetingPlace, coordinate: coordinate, anchor: .bottom) {
                        PlacePinView()
                            .offset(pinDrag)
                            .highPriorityGesture(DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.mapSpace))
                                .onChanged { drag in pinDrag = drag.translation }
                                .onEnded { drag in
                                    pinDrag = .zero
                                    // The tip (the annotation's anchor) moved with the finger.
                                    guard let tip = proxy.convert(coordinate, to: .named(Self.mapSpace)) else { return }
                                    let drop = CGPoint(x: tip.x + drag.translation.width, y: tip.y + drag.translation.height)
                                    if let moved = proxy.convert(drop, from: .named(Self.mapSpace)) {
                                        pick(GeoPoint(latitude: moved.latitude, longitude: moved.longitude))
                                    }
                                })
                    }
                    .annotationTitles(.hidden)
                }
            }
            .coordinateSpace(.named(Self.mapSpace))
            .themedMapSurface()
            .onTapGesture { location in
                if let coordinate = proxy.convert(location, from: .local) {
                    pick(GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude))
                }
            }
        }
        .frame(height: 180)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onAppear { recentre() }
        .onChange(of: center) { _, _ in recentre() }
        .accessibilityLabel(copy.map)
        .accessibilityIdentifier("place-map")
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let value {
                VStack(alignment: .leading, spacing: 1.6) {
                    Text(value.name).font(.lexend(15.2, .semibold)).foregroundStyle(theme.ink)
                    let details = [value.address, value.city].compactMap { $0 }.filter { !$0.isEmpty }
                    if !details.isEmpty {
                        Text(details.joined(separator: " · ")).font(.lexend(12)).foregroundStyle(theme.muted)
                    }
                }
                .padding(.horizontal, 4.8).padding(.vertical, 1.6)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("place-chosen")
            }
            TextField(copy.title, text: $query, prompt: fieldPrompt(value == nil ? copy.search : L10n.Places.searchAnother, theme))
                .fieldBox(fill: theme.page)
                .focused($searchFocused)
                .submitLabel(.done)
                .autocorrectionDisabled()
                .onSubmit(submit)
                .accessibilityIdentifier("place-search")
            if stage == .search && value == nil {
                status(copy.hint)
            }
            if !statusMessage.isEmpty { status(statusMessage) }
            if !entries.isEmpty { socialHubSection }
            if !entries.isEmpty && (!mapResults.isEmpty || !mapNearby.isEmpty) {
                SectionHeader(glyph: ActionGlyph.pin, title: L10n.Places.otherPlaces)
                    .padding(.top, 4)
            }
            if !results.isEmpty {
                VStack(spacing: 5.6) {
                    ForEach(Array(mapResults.enumerated()), id: \.offset) { item in
                        placeRow(item.element, detail: [item.element.address, item.element.city].compactMap { $0 }.joined(separator: " · "), selected: false)
                    }
                }
            } else if searching {
                status(L10n.Places.searching)
            }
            if showNearby && !mapNearby.isEmpty && query.trimmingCharacters(in: .whitespaces).isEmpty {
                VStack(spacing: 5.6) {
                    ForEach(mapNearby.prefix(6)) { item in
                        placeRow(item.place, detail: "\(item.kind) · \(Self.distanceLabel(item.distance))", selected: // i18n-ignore: kind and distance are already localised
                                 isSelected(item))
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.Places.nearby)
                .accessibilityIdentifier("place-nearby")
            }
            // The composer reopened at a place chosen earlier: the nearby list on request.
            if purpose == .post && position == nil && !unavailable {
                Button { locate(again: true) } label: {
                    Text(stage == .locating ? L10n.Places.locating : copy.add)
                        .font(.lexend(14, .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 15.2)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.page))
                        .shadow(color: theme.shadow, radius: 4, x: 0, y: 2)
                }
                .buttonStyle(.pressable)
                .disabled(stage == .locating)
                .accessibilityIdentifier("place-locate")
            }
            if value != nil {
                TextLink(title: L10n.Places.remove) { change(nil) }
                    .accessibilityIdentifier("place-remove")
            }
        }
        .task(id: query) { await runSearch() }
    }

    /// SocialHub's events and spaces for the typed text, or near you without one (never a map lookup).
    private var entries: [MetEntry] {
        guard let socialHub else { return [] }
        return MetDefault.rankEntries(query: query, position: position, now: Date(), events: socialHub.events,
                                      spaces: socialHub.spaces, fixtures: socialHub.fixtures)
    }

    /// The map's search results without the ones that are a listed SocialHub space.
    private var mapResults: [MeetingPlace] { MetDefault.dropMapDuplicates(results, entries: entries) }

    private var mapNearby: [NearbyPlace] {
        nearby.filter { item in
            !entries.contains { $0.kind == .space && PrivateProfile.samePlace(item.place, $0.place) }
        }
    }

    private var socialHubSection: some View {
        VStack(alignment: .leading, spacing: 5.6) {
            SectionHeader(glyph: ActionGlyph.events, title: L10n.Places.onSocialHub)
            ForEach(Array(entries.enumerated()), id: \.offset) { item in
                let entry = item.element
                let distance = entry.distance.map { Self.distanceLabel($0) }
                placeRow(entry.place, detail: [entry.label, distance].compactMap { $0 }.joined(separator: " · "), // i18n-ignore: separator
                         selected: isSelected(entry))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Places.onSocialHub)
        .accessibilityIdentifier("place-socialhub")
    }

    private func isSelected(_ entry: MetEntry) -> Bool {
        guard let value else { return false }
        if let id = entry.place.eventId { return value.eventId == id }
        return value.eventId == nil && value.spaceId != nil && value.spaceId == entry.place.spaceId
    }

    private func status(_ text: String) -> some View {
        Text(text).font(.lexend(12.8)).foregroundStyle(theme.muted).lineSpacing(3).padding(.horizontal, 4.8)
    }

    private func placeRow(_ place: MeetingPlace, detail: String, selected: Bool) -> some View {
        Button { choose(place) } label: {
            VStack(alignment: .leading, spacing: 1.6) {
                Text(place.name).font(.lexend(14.4, .semibold))
                if !detail.isEmpty {
                    Text(detail).font(.lexend(12)).foregroundStyle(selected ? theme.inverse.opacity(0.85) : theme.muted)
                }
            }
            .foregroundStyle(selected ? theme.inverse : theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12.8).padding(.vertical, 8.8)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(selected ? theme.accent : theme.page))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("place-option")
    }

    private func isSelected(_ item: NearbyPlace) -> Bool {
        guard let value else { return false }
        return value.source == "nearby" && value.name == item.place.name && value.latitude == item.place.latitude
    }

    static func distanceLabel(_ metres: Double) -> String {
        // "5 m", "1.2 km" in the UI language (web Intl unit format).
        if metres < 1000 {
            return Measurement(value: Double(max(5, Int((metres / 5).rounded()) * 5)), unit: UnitLength.meters)
                .formatted(.measurement(width: .abbreviated, usage: .asProvided).locale(L10n.locale))
        }
        return Measurement(value: metres / 1000, unit: UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))).locale(L10n.locale))
    }

    // MARK: Actions

    private func recentre() {
        let point = center
        let region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude),
                                        latitudinalMeters: 700, longitudinalMeters: 700)
        camera = .region(region)
    }

    private func change(_ place: MeetingPlace?) {
        value = place
        onChoose(place)
    }

    private func choose(_ place: MeetingPlace) {
        showNearby = false
        change(place)
        query = ""
        results = []
        searchFocused = false
    }

    /// A tap on the map: keep the chosen place's name, move its spot.
    private func pick(_ point: GeoPoint) {
        if var current = value {
            current.latitude = point.latitude
            current.longitude = point.longitude
            // A moved pin is no longer that event or space (saving links it again if it still is one).
            current.eventId = nil
            current.spaceId = nil
            change(current)
        } else {
            change(MeetingPlace(name: L10n.Places.pinned, latitude: point.latitude, longitude: point.longitude, source: "here"))
        }
    }

    private func submit() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let first = results.first, first.name.lowercased() == text.lowercased() {
            choose(first)
        } else {
            choose(MeetingPlace(name: text, source: "typed"))
        }
    }

    private func runSearch() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 3 else {
            results = []
            searching = false
            return
        }
        searching = true
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let near = position ?? value?.point ?? photoPosition ?? fallback
        let found = (try? await PlaceLookup.search(text, near: near)) ?? []
        guard !Task.isCancelled else { return }
        results = found
        searching = false
    }

    /// `automatic`: after a scan with location already allowed, or the composer opening the
    /// picker (no haptic, no focus jump). `again`: the composer reopened with a place chosen
    /// earlier and asks for the nearby list.
    private func locate(automatic: Bool = false, again: Bool = false) {
        guard stage == .idle || again else { return }
        if !automatic { Haptics.tap() }
        stage = .locating
        let fetcher = LocationFetcher()
        self.fetcher = fetcher
        let open = self.open
        Task { @MainActor in
            let here: GeoPoint
            do {
                let location = try await fetcher.current()
                here = GeoPoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
            } catch {
                guard open.value else { return }
                // No dead end: search for the place, or set the pin on the map.
                unavailable = true
                stage = .search
                searchFocused = !automatic
                return
            }
            guard open.value else { return }
            position = here
            onLocated(here)
            stage = .here
            nearbyState = .loading
            showNearby = true
            // A nearby event (only while it is on, about to start or just ended) or space comes
            // first: that is most likely where you met (or posted from).
            let gathering = PrivateProfile.nearestGathering(to: here, in: gatherings, now: Date()).map {
                NearbyPlace(id: "gathering:\($0.place.name)", place: $0.place, kind: $0.label, distance: $0.distance)
            }
            let position = CLLocation(latitude: here.latitude, longitude: here.longitude)
            var seen: Set<String> = []
            let history: [NearbyPlace] = previousPlaces.compactMap { place in
                guard let point = place.point else { return nil }
                let distance = position.distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude))
                let id = place.name.lowercased()
                guard distance <= 1500, seen.insert(id).inserted else { return nil }
                return NearbyPlace(id: "history:\(id)", place: place, kind: L10n.Places.previouslyUsed, distance: distance)
            }.sorted { $0.distance < $1.distance }
            let preferred = history + (gathering.map { [$0] } ?? [])
            do {
                var found = try await PlaceLookup.nearby(here)
                guard open.value else { return }
                // A space that is also on the map is listed once (as the space, with the map's city).
                var preferred = preferred
                if let index = preferred.firstIndex(where: { $0.id.hasPrefix("gathering:") }) {
                    let merged = PrivateProfile.mergeGatheringVenue(preferred[index].place, into: found.map(\.place))
                    preferred[index].place = merged.place
                    if let duplicate = merged.duplicate { found.remove(at: duplicate) }
                }
                let places = preferred + found.filter { !seen.contains($0.place.name.lowercased()) }
                nearby = places
                nearbyState = .ready
                if value == nil {
                    change(places.first?.place ?? MeetingPlace(name: L10n.Places.here, latitude: here.latitude, longitude: here.longitude, source: "here"))
                }
            } catch {
                guard open.value else { return }
                nearbyState = .failed
                if let first = preferred.first {
                    nearby = preferred
                    if value == nil { change(first.place) }
                } else if value == nil {
                    change(MeetingPlace(name: L10n.Places.here, latitude: here.latitude, longitude: here.longitude, source: "here"))
                }
            }
        }
    }
}

/// Whether a picker is still on screen, shared with its lookups (which outlive a closed picker).
@MainActor
final class PickerOpen {
    var value = true
}

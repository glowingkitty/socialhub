// The one place picker (docs/specs/place-picker.md), shared by posts, chats, projects and events.
// It looks like the "@" list: a search field, then Here now, Events, Spaces, "Only the city" and
// Other places from the map search last. Nothing is preselected; one tap chooses and closes.
// Your position is used only when location was allowed before or after "Show what's near me",
// and is compared with the lists here on the device (SocialHubKit PlaceChoices). The map sits
// behind the map button (allowed difference: MapKit tiles and Apple's place lookups).
//
// Web counterparts: frontend/src/lib/components/PlaceChooser.tsx, PlaceChooser.css.
import SwiftUI
import MapKit
import SocialHubKit

enum PlaceChooserPurpose: String { case post, chat, project, event, met }

struct PlaceChooser: View {
    enum Locating { case idle, locating, ready, unavailable }

    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let purpose: PlaceChooserPurpose
    /// The rows offered (default all). Projects: [.event, .space, .place].
    var allow: Set<PlaceChoiceKind> = PlaceChoiceKind.standard
    /// "Only the city": the city the caller already knows (profile or position).
    var city: MeetingPlace?
    /// Posts: only the country, by name.
    var country: String?
    /// "Event" for the row of its own in "Add to your post"; else "Add a place".
    var heading: String?
    /// A position that needs no permission, e.g. where the post's photo was taken.
    var photoPosition: GeoPoint?
    /// Opens on the map instead of the list.
    var startMap = false
    /// One tap picks; the sheet closes right after.
    let onPick: (PlaceChoice) -> Void
    let close: () -> Void

    @State private var query = ""
    @State private var here: GeoPoint?
    @State private var locating: Locating = .idle
    @State private var nearby: [OtherPlace] = []
    @State private var found: [OtherPlace] = []
    @State private var searching: SearchState = .none
    /// The words the map search was asked for by a tap (projects).
    @State private var asked = ""
    @State private var showMap = false
    @State private var mapPin: GeoPoint?
    @State private var camera: MapCameraPosition = .automatic
    @State private var naming = false
    @State private var fetcher: LocationFetcher?
    @State private var open = PickerOpen()
    @FocusState private var searchFocused: Bool

    private enum SearchState { case none, busy, failed }
    private static let defaultCenter = GeoPoint(latitude: 52.52, longitude: 13.405)

    private var position: GeoPoint? { here ?? photoPosition }
    private var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A project's place is often private ("my kitchen"): typing alone sends nothing to the map search.
    private var searchOnTap: Bool { purpose == .project }
    private var mapWaits: Bool { searchOnTap && asked != typed }

    private struct SearchKey: Equatable { var text: String; var waits: Bool }

    private var sections: PlaceSections {
        PlaceChoices.sections(query, events: model.catalogEvents, spaces: model.catalogSpaces,
                              places: typed.count >= 2 ? found : nearby, city: city, country: country, here: position,
                              allow: allow, meId: model.state.me.id)
    }

    @ViewBuilder private var sheet: some View {
        let title = heading ?? L10n.Places.pickerTitle
        if RefinedDesign.isOn {
            RefinedSheet(title: title, tint: RefinedSheetArt.map.tint, closeIdentifier: "place-chooser-close", close: close) { inner }
        } else {
            BottomSheet(title: title, closeIdentifier: "place-chooser-close",
                        titleIdentifier: "place-chooser-title", close: close) { inner }
        }
    }

    private var inner: some View {
        VStack(alignment: .leading, spacing: 10) {
            searchBar
            if showMap { mapPanel } else { list }
        }
    }

    var body: some View {
        sheet
        .accessibilityIdentifier("place-chooser")
        .onAppear {
            open.value = true
            if startMap { showMap = true; recentre() }
            if LocationFetcher.isGranted { locate() }
        }
        .onDisappear { open.value = false }
        .task(id: SearchKey(text: typed, waits: mapWaits)) { await runSearch() }
    }

    // MARK: Search

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .medium))
                    .foregroundStyle(theme.muted).accessibilityHidden(true)
                TextField(L10n.Places.pickerSearch, text: $query, prompt: fieldPrompt(L10n.Places.pickerSearchShort, theme))
                    .font(.lexend(15.2))
                    .focused($searchFocused)
                    .submitLabel(.go)
                    .autocorrectionDisabled()
                    .onSubmit(submit)
                    .accessibilityLabel(L10n.Places.pickerSearch)
                    .accessibilityIdentifier("place-chooser-search")
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.surfaceStrong))
            if allow.contains(.map) {
                Button {
                    showMap.toggle()
                    if showMap { recentre() }
                } label: {
                    Image(systemName: showMap ? "list.bullet" : "map")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.surfaceStrong))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Places.pickerMap)
                .accessibilityValue(showMap ? L10n.Common.on : L10n.Common.off)
                .accessibilityIdentifier("place-chooser-map-button")
            }
        }
    }

    // MARK: List

    private var list: some View {
        let sections = sections
        return VStack(alignment: .leading, spacing: 6) {
            section("here", title: L10n.Places.pickerHereNow, icon: nil, rows: sections.here)
            section("events", title: L10n.Common.events, icon: .event, rows: sections.events)
            section("spaces", title: L10n.Common.spaces, icon: .space, rows: sections.spaces)
            if let city = sections.city { PlaceChooserRow(row: city) { choose($0) } }
            if let country = sections.country { PlaceChooserRow(row: country) { choose($0) } }
            if allow.contains(.place) {
                header(L10n.Places.pickerOtherPlaces, icon: .place)
                ForEach(sections.places) { row in PlaceChooserRow(row: row) { choose($0) } }
                if typed.isEmpty && locating != .ready && locating != .unavailable {
                    Button { locate() } label: {
                        Text(locating == .locating ? L10n.Places.pickerSearching : L10n.Places.pickerNearMe)
                            .font(.lexend(14.4, .medium)).foregroundStyle(theme.accent)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(.horizontal, 8)
                    }
                    .buttonStyle(.pressableFlat)
                    .disabled(locating == .locating)
                    .accessibilityIdentifier("place-chooser-near")
                }
                if mapWaits && typed.count >= 2 {
                    Button { asked = typed } label: {
                        Text(L10n.Places.pickerSearchMap(query: typed))
                            .font(.lexend(14.4, .medium)).foregroundStyle(theme.accent).lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(.horizontal, 8)
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityIdentifier("place-chooser-search-map")
                }
                if !typed.isEmpty && searching == .busy && sections.places.isEmpty { note(L10n.Places.pickerSearching) }
                if !typed.isEmpty && searching == .failed { note(L10n.Places.pickerSearchFailed) }
            }
            if let text = sections.text { PlaceChooserRow(row: text) { choose($0) } }
            if !typed.isEmpty && !sections.rows.contains(where: { $0.key != "text" }) && !(mapWaits && allow.contains(.place))
                && searching == .none { note(L10n.Places.pickerNoMatch(query: typed)) }
        }
        .accessibilityIdentifier("place-chooser-list")
    }

    @ViewBuilder
    private func section(_ key: String, title: String, icon: PlaceRow.Icon?, rows: [PlaceRow]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                header(title, icon: icon)
                ForEach(rows) { row in PlaceChooserRow(row: row) { choose($0) } }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("place-chooser-section-\(key)")
        }
    }

    private func header(_ title: String, icon: PlaceRow.Icon?) -> some View {
        HStack(spacing: 5.6) {
            if let icon { PlaceRowIcon(icon: icon, size: 11) }
            Text(title).font(.lexend(12, .semibold))
        }
        .foregroundStyle(theme.muted)
        .padding(.horizontal, 7.2).padding(.top, 6).padding(.bottom, 2)
        .accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.lexend(13.6)).foregroundStyle(theme.muted)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("place-chooser-note")
    }

    // MARK: Map

    private var mapCenter: GeoPoint {
        position ?? city?.point ?? Self.defaultCenter
    }

    private var mapPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            MapReader { proxy in
                Map(position: $camera, interactionModes: [.pan, .zoom]) {
                    if let mapPin {
                        Annotation(L10n.Places.postPlace, coordinate: CLLocationCoordinate2D(latitude: mapPin.latitude, longitude: mapPin.longitude),
                                   anchor: .bottom) { PlacePinView() }
                            .annotationTitles(.hidden)
                    }
                }
                .themedMapSurface()
                .onTapGesture { location in
                    if let coordinate = proxy.convert(location, from: .local) {
                        mapPin = GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude)
                    }
                }
            }
            .frame(height: 240)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .accessibilityLabel(L10n.Places.pickerMap)
            .accessibilityIdentifier("place-chooser-map")
            ChatDialogButton(title: L10n.Places.pickerMapDone, kind: .primary, identifier: "place-chooser-map-done") {
                if let mapPin { usePoint(mapPin) }
            }
            .disabled(mapPin == nil || naming)
        }
    }

    private func recentre() {
        let center = mapCenter
        camera = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude),
                                            latitudinalMeters: 800, longitudinalMeters: 800))
    }

    // MARK: Actions

    /// Return takes the first row; the typed words only when nothing else matches and no search
    /// is still running.
    private func submit() {
        guard let first = sections.rows.first, !(first.key == "text" && searching == .busy) else { return }
        choose(first.choice)
    }

    private func choose(_ choice: PlaceChoice) {
        Haptics.tap()
        onPick(choice)
        close()
    }

    private func usePoint(_ point: GeoPoint) {
        naming = true
        let open = self.open
        Task { @MainActor in
            let found = await PlaceLookup.city(at: point)
            guard open.value else { return }
            naming = false
            let spot = MeetingPlace(name: L10n.Places.here, latitude: point.latitude, longitude: point.longitude, source: "here")
            // "Berlin, Germany": the city and the country apart, so either can be chosen alone.
            choose(.place(PostPlacePick.withCity(spot, found: found) ?? spot))
        }
    }

    private func locate() {
        guard locating == .idle else { return }
        locating = .locating
        let fetcher = LocationFetcher()
        self.fetcher = fetcher
        let open = self.open
        let wantsPlaces = allow.contains(.place)
        Task { @MainActor in
            let point: GeoPoint
            do {
                let location = try await fetcher.current()
                point = GeoPoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
            } catch {
                if open.value { locating = .unavailable }
                return
            }
            guard open.value else { return }
            here = point
            locating = .ready
            guard wantsPlaces else { return }
            let places = (try? await PlaceLookup.nearby(point)) ?? []
            guard open.value else { return }
            nearby = places.map { OtherPlace(id: $0.id, place: $0.place, kind: $0.kind, distance: $0.distance) }
        }
    }

    private func runSearch() async {
        let text = typed
        guard allow.contains(.place), text.count >= 2, !mapWaits else {
            found = []
            searching = .none
            return
        }
        searching = .busy
        if !searchOnTap { try? await Task.sleep(for: .milliseconds(300)) }
        guard !Task.isCancelled else { return }
        let near = position
        do {
            let places = try await PlaceLookup.search(text, near: near)
            guard !Task.isCancelled else { return }
            found = places.enumerated().map { index, place in
                OtherPlace(id: "search:\(index):\(place.name)", place: place, kind: place.category,
                           distance: near.flatMap { near in place.point.map { PrivateProfile.metres(near, $0).rounded() } })
            }
            searching = .none
        } catch {
            if !Task.isCancelled { searching = .failed }
        }
    }
}

/// One row: thumbnail (picture or icon), name, detail, and "Live · Going" style badges.
struct PlaceChooserRow: View {
    @Environment(\.theme) private var theme
    let row: PlaceRow
    let onPick: (PlaceChoice) -> Void

    var body: some View {
        Button { onPick(row.choice) } label: {
            HStack(spacing: 9.6) {
                PlaceThumb(icon: row.icon, image: row.image, itemId: row.choice.mention?.id)
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name).font(.lexend(14.7, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                    if !row.detail.isEmpty {
                        Text(row.detail).font(.lexend(12.5)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                let badge = [row.live ? L10n.Places.pickerLive : nil, row.badge].compactMap { $0 }.joined(separator: " · ")
                if !badge.isEmpty {
                    Text(badge).font(.lexend(11.5, .semibold))
                        .foregroundStyle(row.live ? theme.inverse : theme.accent)
                        .padding(.horizontal, 8).padding(.vertical, 2.4)
                        .background(Capsule().fill(row.live ? theme.accent : theme.surfaceStrong))
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5.6)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityIdentifier("place-chooser-row-\(row.key)")
    }
}

/// The row's square: the event's or space's picture, else its icon on a tile.
struct PlaceThumb: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let icon: PlaceRow.Icon
    var image: String?
    var itemId: String?
    var size: CGFloat = 36

    var body: some View {
        Group {
            if let itemId, let attachment = model.itemAttachments(itemId).first {
                LocalPostImage(attachment: attachment, thumbnail: true)
            } else if let image, !image.isEmpty {
                WebPhoto(path: image, contentMode: .fill, placeholderKey: itemId ?? image)
            } else {
                PlaceRowIcon(icon: icon, size: size * 0.5)
                    .frame(width: size, height: size)
                    .background(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(theme.surfaceStrong))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Event and space marks like the "@" list; a city skyline or a pin for the rest.
struct PlaceRowIcon: View {
    @Environment(\.theme) private var theme
    let icon: PlaceRow.Icon
    var size: CGFloat = 18

    var body: some View {
        Group {
            switch icon {
            case .event: Image(systemName: "calendar")
            case .space: Image(systemName: "house")
            case .city: Image(systemName: "building.2")
            case .country: Image(systemName: "globe")
            case .place: Image(systemName: "mappin.and.ellipse")
            }
        }
        .font(.system(size: size, weight: .medium))
        .foregroundStyle(icon == .space ? theme.accent : theme.ink)
        .accessibilityHidden(true)
    }
}

/// The chosen place under the text: thumbnail, name, what it is, and an X to remove it.
struct PlaceChoiceCard: View {
    @Environment(\.theme) private var theme
    let choice: PlaceChoice
    var image: String?
    let remove: () -> Void

    var body: some View {
        let card = PlaceChoices.card(choice)
        HStack(spacing: 8.8) {
            PlaceThumb(icon: card.icon, image: image, itemId: choice.mention?.id, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(card.name).font(.lexend(14.1, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                if !card.detail.isEmpty {
                    Text(card.detail).font(.lexend(12.2)).foregroundStyle(theme.muted).lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.muted)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(L10n.Places.pickerRemove(name: card.name))
            .accessibilityIdentifier("place-choice-remove")
        }
        .padding(.leading, 6.4).padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 10.4, style: .continuous).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 10.4, style: .continuous).strokeBorder(theme.line))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("place-choice-card")
    }
}

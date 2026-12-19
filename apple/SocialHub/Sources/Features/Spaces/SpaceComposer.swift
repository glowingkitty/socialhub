// Web counterpart: frontend/src/lib/components/SpaceComposer.tsx
import SwiftUI
import SocialHubKit

struct SpaceComposer: View {
    @Environment(AppModel.self) private var model
    let space: SpaceItem?
    let close: () -> Void
    /// Creating a space for an event: its address must be confirmed on the map (a real place).
    var requirePoint = false
    var onCreated: ((SpaceItem) -> Void)? = nil
    @State private var title: String
    @State private var address: String
    @State private var city: String
    @State private var category: String
    @State private var hours: String
    @State private var description: String
    @State private var point: GeoPoint?
    @State private var interests: [OwnInterest]
    @State private var draftID = UUID().uuidString.lowercased()
    @State private var otherPlaces = ""
    @State private var found: [MeetingPlace]?
    @State private var searching = false
    @State private var saving = false
    @State private var error = ""

    init(space: SpaceItem?, close: @escaping () -> Void, requirePoint: Bool = false, onCreated: ((SpaceItem) -> Void)? = nil) {
        self.space = space
        self.close = close
        self.requirePoint = requirePoint
        self.onCreated = onCreated
        _title = State(initialValue: space?.title ?? "")
        _address = State(initialValue: space?.address ?? "")
        _city = State(initialValue: space?.city ?? "")
        _category = State(initialValue: space?.category ?? "")
        _hours = State(initialValue: space?.hours ?? "")
        _description = State(initialValue: space?.description ?? "")
        _interests = State(initialValue: (space?.interests ?? []).map { OwnInterest(key: $0, visibility: .public) })
        if let lat = space?.latitude, let lon = space?.longitude {
            _point = State(initialValue: GeoPoint(latitude: lat, longitude: lon))
        }
    }

    private var heading: String { space == nil ? L10n.Shell.addSpace : L10n.Spaces.editSpace }
    private var canSave: Bool { !trimmed(title).isEmpty && !trimmed(address).isEmpty && !saving && (!requirePoint || point != nil) }

    var body: some View {
        ItemComposerCard(label: heading, identifier: "space-composer", close: { if !saving { close() } },
                         bottomSheet: true, sheetWidth: 560) {
            ItemHeading(text: heading)
            ItemTextField(label: L10n.Shell.spaceName, identifier: "space-title", text: $title, limit: 120)
            location
            if space == nil {
                ItemTextField(label: L10n.Spaces.otherMeetingPlaces, identifier: "community-other-places",
                              text: $otherPlaces, limit: 2700, multiline: true)
                ItemHint(text: L10n.Spaces.addressPerLine)
            }
            ItemTextField(label: L10n.Shell.city, identifier: "space-city", text: $city, limit: 120)
            ItemTextField(label: L10n.Shell.category, identifier: "space-category", text: $category, limit: 80)
            ItemTextField(label: L10n.Shell.hours, identifier: "space-hours", text: $hours, limit: 200)
            ItemTextField(label: L10n.Shell.description, identifier: "space-description", text: $description, limit: 4000, multiline: true)
            VStack(alignment: .leading, spacing: 10) {
                ItemLegend(text: L10n.Shell.interestsOptional)
                InterestPickerView(value: $interests, gathering: true)
            }
            if requirePoint && point == nil { ItemHint(text: L10n.Events.spaceNeedsMapPoint) }
            if !error.isEmpty { ItemError(text: error) }
            ItemButton(title: saving ? L10n.Events.saving : space == nil ? heading : L10n.Events.saveChanges,
                       kind: .primary, identifier: "space-submit", fill: true, action: save)
                .disabled(!canSave)
        }
    }

    private var location: some View {
        VStack(alignment: .leading, spacing: 8) {
            ItemTextField(label: L10n.Shell.location, identifier: "space-location", text: Binding(get: { address }, set: {
                address = $0
                point = nil
                found = nil
            }), limit: 300)
            .onSubmit(find)
            ItemButton(title: searching ? L10n.Events.searching : L10n.Events.findOnMap,
                       kind: .outline, identifier: "space-find", action: find)
                .disabled(searching || trimmed(address).count < 3)
            if let found {
                if found.isEmpty { ItemHint(text: L10n.Events.nothingFound) }
                ForEach(Array(found.prefix(5).enumerated()), id: \.offset) { entry in
                    let place = entry.element
                    let parts = [place.name, place.address ?? "", place.city ?? ""]
                    let label = parts.enumerated().filter { index, part in
                        !part.isEmpty && !parts.prefix(index).contains(part)
                    }.map(\.element).joined(separator: ", ")
                    ItemButton(title: label, kind: .outline, identifier: "space-place-\(entry.offset)") {
                        address = label
                        if let selectedCity = place.city { city = selectedCity }
                        if let lat = place.latitude, let lon = place.longitude {
                            point = GeoPoint(latitude: lat, longitude: lon)
                        } else { point = nil }
                        self.found = nil
                    }
                }
            }
        }
    }

    private func trimmed(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func find() {
        let query = trimmed(address)
        guard !searching, query.count >= 3 else { return }
        found = nil
        searching = true
        Task {
            defer { searching = false }
            let results = (try? await PlaceLookup.search(query, near: model.hereCenter)) ?? []
            if trimmed(address) == query { found = results }
        }
    }

    private func save() {
        guard canSave else { return }
        var draft: JSONValue = ["title": .string(trimmed(title)), "address": .string(trimmed(address)),
                                "city": .string(trimmed(city)), "category": .string(trimmed(category)),
                                "description": .string(trimmed(description)), "hours": .string(trimmed(hours)),
                                "interests": .array(interests.map { .string($0.key) })]
        if let point {
            draft["lat_e6"] = .number((point.latitude * 1e6).rounded())
            draft["lon_e6"] = .number((point.longitude * 1e6).rounded())
        }
        if space == nil {
            draft["id"] = .string(draftID)
            var seen = Set<String>()
            let places = otherPlaces.split(whereSeparator: \.isNewline).map { trimmed(String($0)) }
                .filter { !$0.isEmpty && seen.insert($0).inserted }
            if !places.isEmpty { draft["meeting_places"] = .array(places.prefix(9).map { ["address": .string($0)] }) }
        }
        error = ""
        saving = true
        Task {
            defer { saving = false }
            do {
                let saved = try await model.writeSpace(draft, editing: space?.id)
                if space == nil { onCreated?(saved) }
                model.notify(space == nil ? L10n.Shell.spaceAdded : L10n.Spaces.spaceUpdated)
                close()
            } catch {
                self.error = CoreErrors.message(error)
            }
        }
    }
}

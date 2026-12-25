// The sections of an opened event: About, People and Place.
//
// Web counterpart: frontend/src/lib/components/EventOpen.tsx (`body`)
import SwiftUI
import SocialHubKit

struct EventAbout: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let event: EventItem
    let query: String
    @Binding var removal: CatalogRemovalPresentation?
    let openAnswer: () -> Void

    private var sample: Bool { model.isFiller(event: event) }

    var body: some View {
        if let interests = event.interests, !interests.isEmpty {
            OpenedBlock(icon: .tag, title: L10n.Interests.tags) {
                InterestChipsView(items: interests.map { VisibleInterest(key: $0, isPrivate: false) }, mine: model.myInterestKeys)
            }
        }
        if !event.description.isEmpty {
            OpenedBlock(icon: .text, title: L10n.Events.fieldDescription) {
                OpenedText(text: event.description, query: query, found: model.foundHosts(event.host, id: event.hostId, query: query))
            }
        }
        host
        if let parent = event.parentEventId, model.event(parent) != nil {
            ItemButton(title: L10n.Events.viewConferenceSchedule, identifier: "conference-back") { openConference(parent) }
        }
        if let source = event.listingSource {
            CommunityListingSource(source: source, website: event.externalUrl)
        } else {
            EventLinksView(event: event).frame(maxWidth: .infinity)
            GatheringRoundAction(title: L10n.Events.rsvpControl, symbol: "checkmark.circle", identifier: "event-rsvp-open", action: openAnswer)
                .frame(maxWidth: .infinity)
        }
        ImportedFooter(event: event)
        if !sample {
            EventHostActions(event: event, editElsewhere: event.body != nil)
            CatalogRemovalButton(target: CatalogRemovalTarget(kind: .event, id: event.id), identifier: "catalog-request-removal", subtle: true) {
                removal = .form(CatalogRemovalTarget(kind: .event, id: event.id))
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var host: some View {
        let own = event.hostId == model.state.me.id
        let person = event.hostId.flatMap { model.person($0) }
        if let person, !own {
            Button { animate(reduced, Motion.page(reduced:)) { model.push(.person(person.id)) } } label: { pill(person) }
                .buttonStyle(.pressableFlat)
                .accessibilityHint(L10n.Events.a11yOpensProfile)
                .accessibilityIdentifier("event-host")
        } else if let person {
            pill(person)
        } else if let name = event.host, !name.isEmpty {
            OpenedPill(icon: .users, kicker: L10n.Events.hostedBy, title: name)
        }
    }

    private func pill(_ person: Person) -> some View {
        OpenedPill(kicker: L10n.Events.hostedBy, title: person.name) {
            Avatar(path: person.avatar, size: 46, id: person.id, name: person.name)
        }
    }

    private func openConference(_ parent: String) {
        if case let .event(previous)? = model.currentRoutes.dropLast().last, previous == parent { model.pop() }
        else { model.push(.event(parent)) }
    }
}

extension AppModel {
    /// The host's names a search matched (the page doesn't show them otherwise).
    func foundHosts(_ host: String?, id: String?, query: String) -> [String] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let names = [host, id.flatMap { person($0)?.name }].compactMap { $0 }
        return Set(names).filter { SearchText.matches(query, $0) }.sorted()
    }
}

struct EventPeopleSection: View {
    @Environment(AppModel.self) private var model
    let event: EventItem
    let people: EventPeople

    var body: some View {
        OpenedBlock(icon: .calendarCheck, title: L10n.Events.statusGoing, kicker: OpenedFacts.going(event, familiar: people.familiar.count)) {
            if people.familiar.isEmpty {
                OpenedNote(text: event.rsvp != nil ? ItemCopy.noConnectionsGoing : L10n.Events.noFamiliarFaces)
            } else {
                OpenedPeople(ids: people.familiar, host: event.hostId)
            }
        }
        if !people.interested.isEmpty {
            OpenedBlock(icon: .star, title: L10n.Events.rsvpInterested, kicker: "\(people.interested.count)") {
                OpenedPeople(ids: people.interested)
            }
        }
    }
}

/// People as square tiles; a tap opens the profile.
struct OpenedPeople: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let ids: [String]
    /// The host says so on the tile.
    var host: String? = nil

    var body: some View {
        RefinedTileGrid {
            ForEach(ids.compactMap { model.person($0) }) { person in
                RefinedPersonTile(person: person, note: person.id == host ? L10n.Events.hostNote : nil) {
                    animate(reduced, Motion.page(reduced:)) { model.push(.person(person.id)) }
                }
            }
        }
    }
}

struct EventPlaceSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let event: EventItem
    let query: String
    let colours: OpenedColours

    var body: some View {
        let space = model.linkedSpace(event)
        if let space {
            OpenedSpaceStrip(space: space, fill: theme.surface, soft: theme.muted, maxWidth: .infinity) {
                model.openVenue(space.id, reduced: reduced)
            }
        }
        if event.parentEventId != nil {
            OpenedPill(icon: .mapPin, kicker: L10n.Events.fieldLocation, title: room)
        } else {
            card(space)
        }
    }

    private var room: String {
        if let room = event.room, !room.isEmpty { return room }
        return event.venue.isEmpty ? L10n.Events.roomPending : event.venue
    }

    private func card(_ space: SpaceItem?) -> some View {
        let hidden = event.addressHidden == true
        let shown = !hidden && !event.address.isEmpty
        let name = space == nil ? model.placeName(event) : ""
        let destination = MapDestination(name: name.isEmpty ? event.address : name, address: event.address,
                                         latitude: event.latitude, longitude: event.longitude)
        return OpenedMapCard(kind: .event, places: model.mappedPlaces(event), name: name, address: hidden ? "" : event.address,
                             distance: space.flatMap { SpaceFacts.distance($0.distance) },
                             hidden: hidden ? ItemCopy.hiddenAddress(event.rsvp) : nil, query: query,
                             fill: theme.surface, destination: shown ? destination : nil, navigateIdentifier: "event-navigate")
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("event-venue")
    }
}

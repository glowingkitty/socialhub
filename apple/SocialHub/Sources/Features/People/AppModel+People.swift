// People actions: the listing for the current filters (everyone available, fixture people as
// filler where they carry the "Dummy" label, saved contacts and live connections in one list,
// ordered in the widening circles) and opening a card.
//
// Web counterparts: frontend/src/lib/pages/PeoplePage.tsx (groups, guestContacts, shown, open()),
// frontend/src/lib/panels.ts (openPanel)
import SwiftUI
import SocialHubKit

extension AppModel {
    /// Grid groups, map pins and interest chips for the People section.
    func peopleListing(filter: CircleFilter, interests: [String]) -> PeopleDirectory.Result {
        let query = PeopleDirectory.Query(filter: filter, interests: interests, search: searches[.people] ?? "",
                                          sort: listSort(for: .people))
        let guestPreview = GuestPreviewLabel.fixtureGuest || (guest.isLive && guest.active)
        let connections = guest.isLive && guestPreview ? state.people.filter { $0.id.hasPrefix(LiveMirror.personPrefix) } : []
        let available = guest.isLive
            ? allPeople.filter { person in
                if !person.id.hasPrefix(LiveMirror.personPrefix) { return true }
                return !guestPreview && (person.connected || person.following)
            } : allPeople
        let publicProfiles = guest.isLive && guest.active
            ? PublicPreviewAPI.profiles(publicPreview ?? PublicPreview(), filter: filter, interests: interests, search: query.search, api: publicAPI)
            : []
        // Your interests as your profile shows them (live: account + private profile).
        var me = state.me
        me.interests = ownPerson.interests
        me.privateInterests = ownPerson.privateInterests
        return PeopleDirectory.build(available: available, contacts: state.contacts, me: me, query: query,
                                     seed: circleSeed, grouper: grouper, guestPreview: guestPreview,
                                     connections: connections, publicProfiles: publicProfiles)
    }

    /// The detail page of a card: a saved contact ("contact:<id>") or a person.
    func peopleRoute(for id: String) -> Route {
        if id.hasPrefix(PeopleDirectory.contactPrefix) {
            return .contact(String(id.dropFirst(PeopleDirectory.contactPrefix.count)))
        }
        return .person(id)
    }

    /// Open a card: slides in on phones; replaces the context pane on large screens.
    func openPeopleCard(_ id: String, replacesPane: Bool) {
        let route = peopleRoute(for: id)
        if replacesPane { show(route) } else { push(route) }
    }

    func setPeopleMap(_ on: Bool) {
        if on { mapMode.insert(.people) } else { mapMode.remove(.people) }
    }
}

// People actions: the grouped listing for the current filters and opening a card.
//
// Web counterparts: frontend/src/lib/pages/PeoplePage.tsx (groups, open()),
// frontend/src/lib/panels.ts (openPanel)
import SwiftUI
import SocialHubKit

extension AppModel {
    /// Grid groups, map pins and interest chips for the People section.
    func peopleListing(filter: CircleFilter, interests: [String]) -> PeopleDirectory.Result {
        let query = PeopleDirectory.Query(filter: filter, interests: interests, search: searches[.people] ?? "",
                                          sort: listSort(for: .people))
        // Live connections show in their own "Your people" group (PeopleScreen).
        let available = guest.isLive ? allPeople.filter { !$0.id.hasPrefix(LiveMirror.personPrefix) } : allPeople
        return PeopleDirectory.build(available: available, contacts: state.contacts, me: state.me, query: query,
                                     seed: circleSeed, grouper: grouper)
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

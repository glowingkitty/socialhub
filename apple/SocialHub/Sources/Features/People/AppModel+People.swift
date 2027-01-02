// People actions: the listing for the current filters (everyone available, fixture people as
// filler where they carry the "Dummy" label, saved contacts and live connections in one list,
// ordered in the widening circles, then the public People directory, the filler last) and
// opening a card.
//
// Web counterparts: frontend/src/lib/pages/PeoplePage.tsx (groups, guestContacts, shown, publicProfiles, open()),
// frontend/src/lib/panels.ts (openPanel)
import SwiftUI
import SocialHubKit

extension AppModel {
    var ownPeopleFilterProfile: PeopleFilterProfile { PeopleFilterProfile.allowed(ownPerson, met: true) }

    var activePeopleFilters: PeopleFilters {
        peopleFilterPreferences.filters.enabled(for: ownPeopleFilterProfile, grouper: grouper)
    }

    var activePeopleInterests: [String] {
        myInterestKeys.isEmpty ? [] : peopleFilterPreferences.interests
    }

    var peopleFilterLanguages: [String] {
        var seen = Set<String>()
        let candidates = allPeople + directoryProfiles(filter: .all, interests: [], search: "")
        let languages = candidates.flatMap { person in
            PeopleFilterProfile.allowed(person, met: person.connected &&
                PeopleDirectory.meetingKind(person, contacts: state.contacts) == .inPerson).languages ?? []
        }
        return languages.filter { seen.insert(Interests.fold($0)).inserted }.sorted { $0.localizedCompare($1) == .orderedAscending }
    }

    /// The stored details, before PeopleFilterSetupSheet lets you change them.
    func loadPeopleFilterDetails() async throws {
        if let fields = try await guest.live?.loadFilterDetails() { ownPublicProfile = fields }
    }

    func savePeopleFilterField(_ field: PeopleProfileField, profile: PeopleFilterProfile, audience: InterestVisibility) async throws {
        if let live = guest.live {
            if audience == .public {
                var latest = ownPublicProfile?.filterProfile ?? PeopleFilterProfile()
                latest.copy(field, from: profile)
                ownPublicProfile = try await live.setPublicFilterProfile(latest)
            } else {
                try await live.setPrivateFilterField(field, profile: profile)
            }
        } else {
            updatePerson("me") { person in
                var latest = (audience == .public ? person.filterProfile : person.privateFilterProfile) ?? PeopleFilterProfile()
                latest.copy(field, from: profile)
                if audience == .public { person.filterProfile = latest }
                else { person.privateFilterProfile = latest }
            }
        }
    }

    /// Grid groups, map pins and interest chips for the People section.
    func peopleListing(filter: CircleFilter, interests: [String]) -> PeopleDirectory.Result {
        let query = PeopleDirectory.Query(filter: filter, interests: interests, search: searches[.people] ?? "",
                                          sort: listSort(for: .people), filters: peopleFilterPreferences.filters)
        let guestPreview = GuestPreviewLabel.fixtureGuest || (guest.isLive && guest.active)
        let connections = guest.isLive && guestPreview ? state.people.filter { $0.id.hasPrefix(LiveMirror.personPrefix) } : []
        // A signed-in or restoring account never sees the sample profiles (guests and the demo do).
        let accountView = guest.isLive && directoryMode == .account
        let available = (guest.isLive
            ? allPeople.filter { person in
                if !person.id.hasPrefix(LiveMirror.personPrefix) { return true }
                return !guestPreview && (person.connected || person.following)
            } : allPeople).filter { !accountView || !DemoFiller.isDemoFiller($0) }
        // Every signed-up account with a public profile (docs/specs/message-requests.md): after
        // your own circles, nearest city first, before any dummy profile (AppModel+Directory.swift).
        let publicProfiles = directoryProfiles(filter: filter, interests: interests, search: query.search)
        // Your interests as your profile shows them (live: account + private profile).
        var me = state.me
        me.interests = ownPerson.interests
        me.privateInterests = ownPerson.privateInterests
        me.filterProfile = ownPerson.filterProfile
        me.privateFilterProfile = ownPerson.privateFilterProfile
        // Your home city for people you've met, and the city you are shown around (people-location.md).
        me.privateHomeCity = me.privateHomeCity ?? ownPerson.privateHomeCity
        me = locatedMe(me)
        // Impressions of this device (PeopleDiscoveryStore): not for guests; the visit stays the
        // same while People is in view (so the order is stable), and mixes in new faces.
        let discoveryAccount = guest.live == nil ? "local" : guest.live?.chatListAccount
        let discoveryOn = !guestPreview && discoveryAccount != nil
        if let discoveryAccount, discoveryOn { peopleDiscovery.open(account: discoveryAccount) }
        let visit = discoveryOn ? peopleDiscovery.enter() : nil
        var result = PeopleDirectory.build(available: available, contacts: state.contacts, me: me, query: query,
                                     seed: circleSeed, grouper: grouper, guestPreview: guestPreview,
                                     connections: connections, publicProfiles: publicProfiles, events: state.events, spaces: state.spaces, conversations: state.conversations,
                                     discovery: visit)
        if visit != nil { peopleDiscovery.remember(mix: result.discoveryMix) }
        if filter == .all, interests.isEmpty, query.search.isEmpty, query.filters == PeopleFilters() {
            result.groups = withWaitingScans(result.groups)
        }
        return result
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
        peopleDiscovery.engaged(id)
        let route = peopleRoute(for: id)
        if replacesPane { show(route) } else { push(route) }
    }

    func setPeopleMap(_ on: Bool) {
        if on { mapMode.insert(.people) } else { mapMode.remove(.people) }
    }
}

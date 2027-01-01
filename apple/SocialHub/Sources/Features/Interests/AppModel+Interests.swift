// Interests actions (docs/specs/interests.md): your interests and their comparison keys, the
// guidelines check of an own tag (fixture demo: the local stand-in; live: the core), saving the
// list (fixture demo: your profile on this device; live: public ones to the account, private
// ones into the encrypted private profile), and the People/Events/Spaces filter state with the
// number on the filter button.
//
// Web counterparts: frontend/src/lib/backend/fixtures.ts (interests), frontend/src/lib/backend/real.ts
// (interests), frontend/src/lib/pages/PeoplePage.tsx, EventsPage.tsx, SpacesPage.tsx (state.interests,
// activeCount), frontend/src/lib/components/InterestsEditor.tsx (save)
import SwiftUI
import SocialHubKit

extension AppModel {
    /// You, as your profile shows you (live: the account's and private profile's interests).
    var ownPerson: Person { person("me") ?? state.me }

    /// Your interests (public and private) as comparison keys; compared on this device only.
    var myInterestKeys: Set<String> { Interests.ownMatchKeys(ownPerson) }

    /// Public interests need an account in the live build (guests share private ones only).
    var interestsPublicAllowed: Bool { guest.live?.publicInterestsAllowed ?? true }

    /// The guidelines check of an own tag, before it is added or made public.
    func checkInterestTag(_ tag: String, visibility: InterestVisibility) async throws -> TagCheck {
        if let live = guest.live { return try await live.checkInterestTag(tag, visibility: visibility) }
        return Interests.fixtureCheck(tag)
    }

    /// Save your whole list (InterestsEditor; Edit profile saves it with the rest of the form).
    func saveInterests(_ list: [OwnInterest]) async throws {
        if let live = guest.live {
            try await live.saveInterests(list)
            return
        }
        let split = Interests.split(list)
        updatePerson("me") { me in
            me.interests = split.interests
            me.privateInterests = split.privateInterests
        }
    }

    // MARK: Filters

    /// The selected interests of a section's filter panel.
    func interestsBinding(for section: AppSection) -> Binding<[String]> {
        if section == .people {
            return Binding(get: { self.peopleFilterPreferences.interests },
                           set: { self.peopleFilterPreferences.interests = $0 })
        }
        return Binding(get: { self.sectionInterests[section] ?? [] },
                set: { self.sectionInterests[section] = $0.isEmpty ? nil : $0 })
    }

    /// Going only (Events) / Saved only (Spaces).
    func onlyMineBinding(for section: AppSection) -> Binding<Bool> {
        Binding(get: { self.onlyMine.contains(section) },
                set: { if $0 { self.onlyMine.insert(section) } else { self.onlyMine.remove(section) } })
    }

    /// The number on the filter button (web `activeCount`): the section's own filter when it is
    /// not All, plus each selected interest; Chats count who and unread.
    func filterCount(for section: AppSection) -> Int {
        switch section {
        case .home: HomePicks.count(home.picks)
        case .chats: chatFilter.activeCount
        case .people: Interests.filterCount(sectionFilterOn: peopleFilter != .all, interests: activePeopleInterests) + activePeopleFilters.count
        case .events, .spaces:
            Interests.filterCount(sectionFilterOn: onlyMine.contains(section), interests: sectionInterests[section] ?? [])
                + (section == .events ? narrowing.events.count : narrowing.spaces.count)
        default: 0
        }
    }

    /// Reset filters (the section's own filter and its interests).
    func resetSectionFilters(_ section: AppSection) {
        if section == .people { peopleFilterPreferences = PeopleFilterPreferences() }
        if section == .home { home.setPicks([]) }
        onlyMine.remove(section)
        sectionInterests[section] = nil
        if section == .events { narrowing.events = EventNarrowing() }
        if section == .spaces { narrowing.spaces = SpaceNarrowing() }
    }
}

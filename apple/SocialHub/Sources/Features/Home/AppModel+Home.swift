// Home on the app model: what the app knows goes into its shared logic, and what its buttons do is the
// app's own chats, calls, check-ins and sign-ups.
//
// Web counterparts: frontend/src/lib/home/data.ts, frontend/src/lib/home/actions.ts, frontend/src/lib/visitor.ts
import SwiftUI
import SocialHubKit

extension AppModel {
    /// Without an account, but with contacts, chats or a connection on this device.
    var hasGuestData: Bool {
        // The fixture guest stands for someone new: everything in the fixtures is a sample.
        guest.isLive && (!state.contacts.isEmpty || !state.conversations.isEmpty
            || state.people.contains { $0.connected && $0.id.hasPrefix(LiveMirror.personPrefix) })
    }

    /// Someone new here: no data on this device and no name chosen for a guest profile.
    var isVisitor: Bool { guest.active && !hasGuestData && !guest.hasProfile }

    var homeCity: String { PeopleOrder.whereabouts(locatedMe(ownPerson), fallback: here, grouper: grouper).here }

    /// The people with a public profile, for the first visit.
    var homePublicPeople: [Person] {
        let listed = directoryProfiles(filter: .all, interests: [], search: "")
        return listed.isEmpty ? state.people.filter { $0.publicDirectory == true && !$0.connected && !isBlocked($0.id) && !(guest.isLive && isFiller(person: $0)) } : listed
    }

    private func homeInput(now: Date) -> HomeInput {
        var input = HomeInput(now: now, me: locatedMe(ownPerson), city: homeCity, centre: nil, grouper: grouper)
        input.centre = shownPoint ?? grouper.knownCity(input.city)
        input.people = state.people
        input.chats = state.conversations
        input.events = catalogEvents.filter { $0.parentEventId == nil }
        input.spaces = catalogSpaces
        input.posts = state.posts
        input.marks = peerEventMarks
        for contact in state.contacts {
            if let id = PrivateMessengers.linkedProfileId(contact), let day = contact.birthday { input.birthdays[id] = day }
        }
        for (id, day) in guest.live?.peerBirthdays ?? [:] { input.birthdays[LiveMirror.personPrefix + id] = day }
        let known = input.people.map(\.id) + input.events.compactMap(\.hostId) + input.spaces.compactMap(\.hostId)
        input.blocked = Set(known.filter { isBlocked($0) })
        if guest.isLive { leaveOutSamples(&input) }
        input.checkin = checkins.event
        input.here = (checkins.here?.people ?? []).map(\.person.id)
        input.checkinsOff = !checkins.settings.enabled
        return home.complete(input)
    }

    private func leaveOutSamples(_ input: inout HomeInput) {
        input.samplePeople = Set(input.people.filter { isFiller(person: $0) }.map(\.id))
        input.sampleEvents = Set(input.events.filter { isFiller(event: $0) }.map(\.id))
        input.sampleSpaces = Set(input.spaces.filter { isFiller(space: $0) }.map(\.id))
        input.samplePosts = Set(input.posts.filter { isFiller(post: $0) }.map(\.id))
    }

    /// Keeps Home current while it shows: changes come at once, but never while someone scrolls or is about to tap.
    func keepHome() async {
        var applied: [HomePick]?
        while !Task.isCancelled {
            home.load()
            let visitor = isVisitor
            let first = visitor ? home.visitor == nil : home.plan == nil
            // The first view and someone's own filter change don't wait.
            if !first && applied == home.picks {
                while home.calmIn > 0 {
                    try? await Task.sleep(for: .seconds(home.calmIn))
                    if Task.isCancelled { return }
                }
            }
            let (changes, changed) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
            applied = home.picks
            let (input, people) = withObservationTracking {
                _ = home.picks
                _ = isVisitor
                return (homeInput(now: Date()), visitor ? homePublicPeople : [])
            } onChange: {
                changed.yield()
            }
            if visitor { await home.makeVisitor(input, people: people) } else { await home.make(input) }
            let minute = Task {
                try? await Task.sleep(for: .seconds(60))
                changed.yield()
            }
            for await _ in changes { break }
            minute.cancel()
            try? await Task.sleep(for: .milliseconds(applied == home.picks ? 200 : 0))
        }
    }

    /// What Home needs from the server is what People, Events and Spaces ask for anyway.
    func loadHome() async {
        await loadPublicPreview()
        refreshSpaces()
        if !isVisitor { await loadCheckins() }
        if guest.active { await loadDirectory() }
    }

    // MARK: Actions

    func hideFromHome(_ card: String, forGood: Bool) {
        do {
            try home.hide(card, forGood: forGood)
            notify(forGood ? L10n.Home.hiddenForGood : L10n.Home.hidden)
            Task { await home.make(homeInput(now: Date())) }
        } catch {
            notify(CoreErrors.message(error))
        }
    }

    func messageFromHome(_ person: Person) {
        if let chat = directChat(with: person.id) { openChat(chat.id) } else { startChat(with: person.id) }
    }

    func openHomeSection(_ next: AppSection) {
        prepareSwitch(to: next)
        withAnimation(Motion.section(reduced: Motion.forcedReduced)) { select(next) }
    }

    /// "Start without an account": the one sheet that asks for a name, then the own profile.
    func startWithoutAccount() {
        guest.require(.profile) { [weak self] in self?.openOwnProfile() }
    }
}

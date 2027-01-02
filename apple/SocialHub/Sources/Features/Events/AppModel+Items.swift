// Events and projects on the app model: the live core when an account is signed in, else the
// on-device demo (fixture mode), behind one set of actions the screens call: refresh, save
// (create or edit, media prepared on this device like posts), delete, RSVP, the host's list,
// the calendar file, in-app notices, reports and a person's projects.
//
// Web counterparts: frontend/src/lib/backend/real.ts (events, projects), frontend/src/lib/gatherings.ts
// (fixtureEvents, fixtureProjects, downloadIcs), frontend/src/lib/components/ItemNotices.tsx
import Foundation
import SocialHubKit

/// The composer or dialog of an event or project, shown above the shell.
enum ItemSheet: Equatable, Identifiable {
    case event(EventItem?)
    case space(SpaceItem?)
    case project(Project?)
    case report(kind: String, id: String, encrypted: Bool)
    /// The sign-up form of an event with questions (web `SignupForm`).
    case signup(EventItem)
    /// The host's list of people who want to join (web `HostRequests`), by event id.
    case requests(String)

    var id: String {
        switch self {
        case .space(let space): "space-\(space?.id ?? "new")"
        case .event(let e): "event-\(e?.id ?? "new")"
        case .project(let p): "project-\(p?.id ?? "new")"
        case .report(let kind, let id, _): "report-\(kind)-\(id)" // i18n-ignore: id
        case .signup(let e): "signup-\(e.id)" // i18n-ignore: id
        case .requests(let id): "requests-\(id)" // i18n-ignore: id
        }
    }
}

extension AppModel {
    /// A signed-in account on the live core: events and projects are real.
    var liveItems: LiveSession? {
        guard let live = guest.live, live.isSignedIn else { return nil }
        return live
    }

    /// The media of an event or project: decrypted live media or the demo's composed files.
    func itemAttachments(_ id: String) -> [PostAttachment] {
        _ = liveMediaRevision
        return liveMedia[id] ?? itemMedia[id] ?? []
    }

    // MARK: Events

    /// Opens an event's page (from the composer, a notice or a card).
    func openEvent(_ id: String) {
        if section != .events { prepareSwitch(to: .events); select(.events) }
        if topRoute != nil { show(.event(id)) } else { push(.event(id)) }
    }

    func refreshEvents() {
        if guest.isLive && guest.active {
            Task {
                guard let response = try? await publicCatalog("events"), guest.active else { return }
                let rows = (response["events"].array ?? []) + (response["community_events"].array ?? [])
                publicEvents = rows.compactMap { view in
                    ItemViews.event(view, ownId: nil, hostPerson: view["author"].text.map { PublicPreviewAPI.authorPrefix + $0 },
                                    publicAPI: publicAPI) { id, name in
                        ItemPerson(id: id, name: name)
                    }
                }
                await showGuestJoins()
            }
            return
        }
        guard let live = liveItems else { return }
        restoreFeedCache()
        Task {
            await keepGuestJoins(live)
            try? await live.refreshEvents()
            mirrorLive()
            loadLiveMedia()
            scheduleFeedCacheSave()
        }
    }

    /// Create (`id` nil) or edit an event. Throws the core's or the composer's error code.
    func saveEvent(_ body: EventBody, audience: ItemAudience, invitees: [String], media: [ItemMediaRef], id: String?,
                   progress: @escaping @MainActor (PostingStage) -> Void) async throws -> ItemSaveOutcome {
        try ItemValidation.check(body, audience: audience, invitees: invitees)
        if let live = liveItems {
            let outcome = try await live.saveEvent(body, audience: audience, invitees: invitees, media: media, id: id, progress: progress)
            if let id { liveMedia[id] = nil; liveMediaFailed.remove(id) }
            mirrorLive()
            loadLiveMedia()
            return outcome
        }
        #if DEBUG
        guard gatheringFixtures else { throw CoreError.accountRequired }
        let fresh = media.compactMap { if case .new(let m) = $0 { m } else { nil } }
        var next = state
        let saved = try ItemFixtures.saveEvent(body, audience: audience, invitees: invitees,
                                               cover: fresh.first.map { $0.isVideo ? "video" : "image" },
                                               keepCover: media.contains { if case .keep = $0 { true } else { false } },
                                               id: id, meId: state.me.id, in: &next)
        if !fresh.isEmpty {
            itemMedia[saved] = try postMedia.write(fresh, from: postDraft.files)
        } else if media.isEmpty {
            itemMedia[saved] = nil
        }
        state = next
        return ItemSaveOutcome(id: saved, status: PostStatus.published.rawValue, reason: nil)
        #else
        throw CoreError.accountRequired
        #endif
    }

    func deleteEvent(_ id: String) async throws {
        if let live = liveItems {
            try await live.deleteItem(id)
            mirrorLive()
        } else {
            state.events.removeAll { $0.id == id }
        }
        if let media = itemMedia.removeValue(forKey: id) { postMedia.remove(media) }
    }

    /// Going, interested, not going; nil leaves (web `EventRsvp.answer`).
    func answer(_ id: String, _ status: RsvpStatus?) async throws {
        if let live = liveItems {
            try await live.rsvp(id, status: status)
            mirrorLive()
        } else if joinsAsGuest {
            try await guestAnswer(id, joined: status == .going) { try await $0.rsvp(id, status: status) }
        } else if catalogEvents.first(where: { $0.id == id })?.isListingLike == true {
            // The demo's community listings: interested is a private mark on this device.
            if status == .interested { interestedEvents.insert(id); joinedListings.remove(id) } else { interestedEvents.remove(id) }
            PrivatePrefs.shared.set(interestedEvents.sorted(), forKey: "interestedEvents") // i18n-ignore: defaults key
            PrivatePrefs.shared.set(joinedListings.sorted(), forKey: "joinedListings") // i18n-ignore: defaults key
        } else {
            var next = state
            ItemFixtures.rsvp(id, status: status, in: &next)
            state = next
        }
        Haptics.like()
    }

    /// Sign up with the event's form; the core seals the answers to the host (web `events.signup`).
    func signup(_ id: String, answers: [String: String]) async throws {
        if let live = liveItems {
            try await live.signup(id, answers: answers)
            mirrorLive()
        } else if joinsAsGuest {
            try await guestAnswer(id, joined: true) { try await $0.signup(id, answers: answers) }
        } else {
            var next = state
            try ItemFixtures.signup(id, answers: answers, in: &next)
            state = next
        }
        Haptics.like()
    }

    func attendees(_ id: String) async throws -> [ItemAttendee] {
        if let live = liveItems { return try await live.attendees(id) }
        guard event(id)?.rsvp?.mine == .going else { return [] }
        return [ItemAttendee(id: "me", name: state.me.name, status: .going)]
    }

    /// The host accepts or declines a sign-up (web `events.decide`).
    func decideSignup(_ id: String, person: String, accepted: Bool) async throws {
        guard let live = liveItems else { return }
        try await live.decideSignup(id, person: person, accepted: accepted)
        mirrorLive()
    }

    /// All of these people together (web `events.decideAll`).
    func decideSignups(_ id: String, people: [String], accepted: Bool) async throws {
        guard let live = liveItems else { return }
        try await live.decideSignups(id, people: people, accepted: accepted)
        mirrorLive()
    }

    /// Who can join, changed first when `who` is given (web `events.joining`).
    func eventJoining(_ id: String, who: WhoCanJoin? = nil) async throws -> EventJoining? {
        guard let live = liveItems else { return nil }
        let setting = try await live.eventJoining(id, who: who)
        if who != nil { mirrorLive() }
        return setting
    }

    /// From the event, the banner and the notification.
    func openJoinRequests(_ id: String) {
        withAnimation(Motion.fade) { itemSheet = .requests(id) }
    }

    /// The event's calendar file in a temporary folder, for the share sheet.
    func loadItemNotices() {
        guard let live = liveItems else { return }
        Task {
            let list = (try? await live.itemNotices()) ?? []
            let unseen = list.filter { !$0.seen }
            if unseen.map(\.id) != itemNotices.map(\.id) { itemNotices = unseen }
        }
    }

    func dismissNotices(_ ids: [String]) {
        itemNotices.removeAll { ids.contains($0.id) }
        guard let live = liveItems else { return }
        Task { try? await live.itemNoticesSeen(ids) }
    }

    func reportItem(_ id: String, reason: ReportReason, note: String) async throws {
        if let live = liveItems {
            try await live.reportItem(id, reason: reason.rawValue, note: note)
            for key in itemProjects.keys { itemProjects[key]?.removeAll { $0.id == id } }
            mirrorLive()
        } else {
            state.events.removeAll { $0.id == id }
            state.projects.removeAll { $0.id == id }
        }
    }

    // MARK: Projects

    /// A person's projects: live ones loaded per person, else the demo's (web ProfilePage).
    func projects(of personId: String) -> [Project] {
        if liveItems != nil, let live = itemProjects[personId] { return live }
        return state.projects.filter { $0.memberIds.contains(personId) || (personId == "me" && $0.own == true) }
    }

    func project(_ id: String) -> Project? {
        state.projects.first { $0.id == id } ?? itemProjects.values.lazy.flatMap { $0 }.first { $0.id == id }
    }

    func loadProjects(of personId: String) {
        guard let live = liveItems else { return }
        Task {
            if let found = try? await live.projects(of: personId) {
                itemProjects[personId] = found
                loadLiveMedia()
            }
        }
    }

    /// A project page opened from a link or a notice: fetched by id when no list has it yet
    /// (web ProjectDetail `projects.get`). False when it isn't available to this account.
    @discardableResult
    func loadProject(_ id: String) async -> Bool {
        guard let live = liveItems else { return false }
        guard let found = try? await live.project(id) else { return false }
        itemProjects[LiveSession.openedKey, default: []].removeAll { $0.id == found.id }
        itemProjects[LiveSession.openedKey, default: []].append(found)
        loadLiveMedia()
        return true
    }

    func saveProject(_ body: ProjectBody, audience: ItemAudience, media: [ItemMediaRef], id: String?,
                     progress: @escaping @MainActor (PostingStage) -> Void) async throws -> ItemSaveOutcome {
        try ItemValidation.check(body)
        if let live = liveItems {
            let outcome = try await live.saveProject(body, audience: audience, media: media, id: id, progress: progress)
            if let id { liveMedia[id] = nil; liveMediaFailed.remove(id) }
            if let mine = live.projects["me"] { itemProjects["me"] = mine }
            loadLiveMedia()
            return outcome
        }
        let fresh = media.compactMap { if case .new(let m) = $0 { m } else { nil } }
        var next = state
        let saved = try ItemFixtures.saveProject(body, audience: audience, mediaCount: media.count, id: id, meId: state.me.id, in: &next)
        if !fresh.isEmpty {
            let kept = media.compactMap { if case .keep(let i) = $0 { itemMedia[saved]?[safe: i] } else { nil } }
            itemMedia[saved] = kept + (try postMedia.write(fresh, from: postDraft.files))
        } else if media.isEmpty {
            itemMedia[saved] = nil
        }
        state = next
        return ItemSaveOutcome(id: saved, status: PostStatus.published.rawValue, reason: nil)
    }

    func deleteProject(_ id: String) async throws {
        if let live = liveItems {
            try await live.deleteItem(id)
            for key in itemProjects.keys { itemProjects[key]?.removeAll { $0.id == id } }
        } else {
            state.projects.removeAll { $0.id == id }
        }
        if let media = itemMedia.removeValue(forKey: id) { postMedia.remove(media) }
    }

    /// Connections you can invite (web: connected people, not the example population).
    var invitableConnections: [Person] {
        shownPeople.filter { $0.connected && $0.dummy != true && $0.id != state.me.id }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

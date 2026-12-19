// Check-ins (docs/specs/check-ins.md): "I'm here" at events (server) and saved spaces (sealed
// peer cards only), the People banner, "At 40C3 now", Live Activities and geofences on iPhone.
// Kit logic: SocialHubKit/Checkins.swift; core calls: SocialHubKit/LiveCheckins.swift.
//
// Web counterparts: frontend/src/lib/checkins.ts, frontend/src/lib/checkin-state.ts,
// frontend/src/lib/backend/real.ts (`checkins`)
import Foundation
import SocialHubKit

/// What the app knows about check-ins right now (one per account; reset on sign-out/switch).
struct CheckinState: Equatable {
    var settings = Checkins.Settings()
    var event: Checkins.EventCheckin?
    var space: Checkins.SpaceCheckin?
    /// "At <event> now" while checked in at an event.
    var here: HereList?
    /// "Not now" today: event and space ids, and the day they were dismissed on.
    var dismissed: [String] = []
    var dismissedDay = ""
    /// The device's last coarse position near a saved space (geofence entry; never sent).
    var near: GeoPoint?
    /// The open check-in sheet.
    var sheet: CheckinSheetTarget?
    var busy = false
}

enum CheckinSheetTarget: Equatable, Identifiable {
    case event(EventItem)
    case space(SpaceItem)
    var id: String {
        switch self {
        case .event(let event): "event:\(event.id)"
        case .space(let space): "space:\(space.id)"
        }
    }
}

extension AppModel {
    private static let demoSettingsKey = "socialhub-demo-checkin-settings" // i18n-ignore: defaults key
    private static let dismissedKey = "socialhub-checkin-dismissed" // i18n-ignore: defaults key

    /// Today's dismissed ids (a new day forgets them).
    var checkinDismissed: [String] {
        checkins.dismissedDay == Checkins.dismissDay(Date()) ? checkins.dismissed : []
    }

    /// The People banner, if any.
    var checkinBanner: Checkins.Banner? {
        Checkins.banner(settings: checkins.settings, events: catalogEvents, spaces: catalogSpaces,
                        event: checkins.event, space: checkins.space, near: checkins.near,
                        dismissed: checkinDismissed, now: Date(), isFiller: { self.isFiller(event: $0) })
    }

    /// The event checked in at, from the catalog.
    var checkedInEvent: EventItem? {
        guard let id = checkins.event?.eventId, (checkins.event?.endsAt ?? .distantPast) > Date() else { return nil }
        return event(id)
    }

    var checkedInSpace: SpaceItem? {
        guard let own = checkins.space, own.until > Date() else { return nil }
        return space(own.spaceId)
    }

    /// "At <event> now": people you've met first, then by shared interests.
    var herePeople: [HerePerson] {
        guard let here = checkins.here, here.eventId == checkins.event?.eventId else { return [] }
        let mine = myInterestKeys
        return Checkins.orderHere(here.people, met: \.met) { Interests.sharedCount($0.person, mine, met: $0.met) }
    }

    /// Received space check-ins this device shows, grouped by space: `[space id: [person]]`.
    var spaceCheckinPeople: [String: [Person]] {
        let received = guest.live?.isSignedIn == true ? guest.live?.peerSpaceCheckins ?? [:] : demoPeerSpaceCheckins
        let saved = Set(catalogSpaces.filter(\.saved).map(\.id))
        let visible = Checkins.visible(received, saved: saved, muted: checkins.settings.muted, now: Date())
        return Checkins.bySpace(visible).mapValues { ids in ids.compactMap { person($0) } }.filter { !$0.value.isEmpty }
    }

    /// Demo: one person you've met is at a saved space (web fixture backend does the same).
    private var demoPeerSpaceCheckins: [String: Checkins.PeerSpaceCheckin] {
        guard !guest.isLive, let space = catalogSpaces.first(where: \.saved),
              let person = state.people.first(where: { $0.connected && $0.id != "me" }) else { return [:] }
        return [person.id: Checkins.PeerSpaceCheckin(spaceId: space.id, until: Date().addingTimeInterval(Checkins.spaceLength))]
    }

    // MARK: Loading

    /// On sign-in, launch and when People shows: settings and own running check-ins.
    func loadCheckins() async {
        let day = UserDefaults.standard.dictionary(forKey: Self.dismissedKey)
        if let day, let stored = day["day"] as? String, stored == Checkins.dismissDay(Date()) {
            checkins.dismissedDay = stored
            checkins.dismissed = day["ids"] as? [String] ?? []
        }
        if let live = liveItems {
            if let settings = try? await live.checkinSettings() { checkins.settings = settings }
            if let own = try? await live.ownCheckins() {
                checkins.event = own.event
                checkins.space = own.space
            }
        } else if let data = UserDefaults.standard.data(forKey: Self.demoSettingsKey),
                  let settings = try? JSONDecoder().decode(Checkins.Settings.self, from: data) {
            checkins.settings = settings
        }
        await refreshHere()
        afterCheckinChange()
    }

    /// "At <event> now" (only while checked in there). Called every 60 s while People shows.
    func refreshHere() async {
        guard let own = checkins.event, own.endsAt > Date() else {
            if checkins.event != nil { checkins.event = nil }
            checkins.here = nil
            return
        }
        if let live = liveItems {
            if let here = try? await live.here(eventId: own.eventId) { checkins.here = here }
        } else {
            checkins.here = demoHere(own.eventId)
        }
    }

    /// Demo: people you've met who are "here" first, a few strangers after.
    private func demoHere(_ eventId: String) -> HereList {
        let others = state.people.filter { $0.id != "me" && !isFiller(person: $0) }
        let met = others.filter(\.connected).prefix(2).map { HerePerson(person: $0, met: true) }
        let strangers = others.filter { !$0.connected }.prefix(3).map { HerePerson(person: $0, met: false) }
        let people = Array(met) + Array(strangers)
        return HereList(eventId: eventId, people: people, count: people.count + 1)
    }

    // MARK: Actions

    func openCheckin(_ target: CheckinSheetTarget) { checkins.sheet = target }
    func closeCheckinSheet() { checkins.sheet = nil }

    /// "Not now": hides the banner (and the day's Live Activity) for today.
    func dismissCheckin(_ id: String) {
        let today = Checkins.dismissDay(Date())
        if checkins.dismissedDay != today { checkins.dismissedDay = today; checkins.dismissed = [] }
        if !checkins.dismissed.contains(id) { checkins.dismissed.append(id) }
        UserDefaults.standard.set(["day": today, "ids": checkins.dismissed], forKey: Self.dismissedKey)
        #if os(iOS)
        CheckinActivity.shared.dismiss(id)
        #endif
    }

    /// "I'm here" at an event (its parent for a talk).
    func checkIn(event: EventItem) async {
        let target = Checkins.target(event, in: catalogEvents)
        checkins.busy = true
        defer { checkins.busy = false }
        do {
            if let live = liveItems {
                checkins.event = try await live.checkIn(event: target)
            } else {
                guard Checkins.windowOpen(target, now: Date()) else { notify(L10n.Checkins.closed); return }
                checkins.event = Checkins.EventCheckin(eventId: target.id, endsAt: Checkins.window(target).flatMap { ItemDates.date($0.endsAt) } ?? Date().addingTimeInterval(3600))
            }
            checkins.sheet = nil
            notify(L10n.Checkins.checkedIn(place: target.title))
            await refreshHere()
        } catch {
            notify(CoreErrors.message(error, fallback: (error as? CoreError)?.code == "checkin_closed" ? L10n.Checkins.closed : L10n.Checkins.failed))
        }
        afterCheckinChange()
    }

    /// "I left" at the event.
    func checkOutEvent() async {
        guard let own = checkins.event else { return }
        if let live = liveItems { try? await live.checkOut(eventId: own.eventId) }
        checkins.event = nil
        checkins.here = nil
        notify(L10n.Checkins.checkedOut)
        afterCheckinChange()
    }

    /// "I'm here" at a saved space; the choice becomes the default (asked once).
    func checkIn(space: SpaceItem, audience: Checkins.Audience, notify sendNotice: Bool) async {
        checkins.busy = true
        defer { checkins.busy = false }
        do {
            if let live = liveItems {
                checkins.space = try await live.checkIn(space: space, audience: audience, notify: sendNotice)
                if let settings = try? await live.checkinSettings() { checkins.settings = settings }
            } else {
                checkins.space = Checkins.SpaceCheckin(spaceId: space.id, until: Date().addingTimeInterval(Checkins.spaceLength),
                                                       audience: audience, notify: sendNotice)
                checkins.settings.audience = audience
                checkins.settings.notify = sendNotice
                checkins.settings.asked = true
                saveDemoCheckinSettings()
            }
            checkins.sheet = nil
            notify(L10n.Checkins.checkedIn(place: space.title))
        } catch {
            notify(CoreErrors.message(error, fallback: L10n.Checkins.failed))
        }
        afterCheckinChange()
    }

    /// "I left" at the space, or the geofence was left.
    func checkOutSpace(quiet: Bool = false) async {
        guard checkins.space != nil else { return }
        if let live = liveItems { try? await live.checkOutSpace() }
        checkins.space = nil
        if !quiet { notify(L10n.Checkins.checkedOut) }
        afterCheckinChange()
    }

    /// Settings → Check-ins: change some keys, keep the rest.
    func setCheckinSettings(_ change: [String: JSONValue], apply: (inout Checkins.Settings) -> Void) async {
        var next = checkins.settings
        apply(&next)
        let before = checkins.settings
        checkins.settings = next
        if let live = liveItems {
            do { checkins.settings = try await live.setCheckinSettings(change) }
            catch { checkins.settings = before; notify(CoreErrors.message(error, fallback: L10n.Privacy.saveSettingFailed)) }
        } else {
            saveDemoCheckinSettings()
        }
        afterCheckinChange()
    }

    private func saveDemoCheckinSettings() {
        if let data = try? JSONEncoder().encode(checkins.settings) { UserDefaults.standard.set(data, forKey: Self.demoSettingsKey) }
    }

    /// Switching to another account: only the active one can be checked in. Ends both check-ins
    /// with the outgoing account's own session, its Live Activities and the geofences.
    /// The multi-account chat registers this in `AccountContainers.shared.onLeave { … }` (Apple
    /// hook not written yet; web: `onLeaveContainer` in frontend/src/lib/accounts.ts).
    func endCheckinsForAccountSwitch() async {
        if let live = liveItems { try? await live.endAllCheckins() }
        checkins = CheckinState()
        #if os(iOS)
        CheckinActivity.shared.endAll()
        CheckinRegions.shared.stop()
        #endif
    }

    /// Keeps the Live Activity and the geofences in step with the state.
    func afterCheckinChange() {
        // A background push decides from this device's copy (CheckinNotices.swift).
        CheckinNotices.remember(saved: catalogSpaces.filter(\.saved).map(\.id), settings: checkins.settings)
        #if os(iOS)
        CheckinActivity.shared.update(self)
        CheckinRegions.shared.update(self)
        #endif
    }
}

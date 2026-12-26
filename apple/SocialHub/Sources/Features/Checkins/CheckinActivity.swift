// The check-in Live Activity on iPhone (docs/specs/check-ins.md "Where it is offered"): the
// primary nudge for an event you joined or are interested in, and for a saved space you arrived
// at. No push starts it: iOS lets an app start a Live Activity only in the foreground, so it starts
// when the app becomes active (up to 2 h before the event starts, once per event per day, never
// after "Not now" that day); when the app isn't opened, the 1-hour reminder notification
// (EventReminders) is the fallback. Before the window it shows the event, its space, the times, a
// countdown and Navigate (the default maps app, `MapsApp`); it flips to "on now" with "I'm here"
// by itself at start − 15 min through its stale date. It lasts the day's part of the event (at
// most 8 h, ActivityKit's limit). Tapping it opens the event. No title, place or Navigate while
// app lock is on; no position, ever.
//
// Web counterpart: none (Live Activities are native-only; web shows the People banner).
#if os(iOS)
import ActivityKit
import Foundation
import SocialHubKit
import UIKit

@MainActor
final class CheckinActivity {
    static let shared = CheckinActivity()
    private weak var model: AppModel?
    private static let startedKey = "socialhub-checkin-activity-started" // i18n-ignore: defaults key
    /// UI tests never start real Live Activities.
    private let enabled = !ProcessInfo.processInfo.arguments.contains("-SHUITest") || LockScreenProof.on

    private var started: Set<String> {
        get { Set(PrivatePrefs.shared.stringArray(forKey: Self.startedKey) ?? []) }
        set {
            // Only today's keys matter.
            let today = Checkins.dismissDay(Date()) + "|"
            PrivatePrefs.shared.set(newValue.filter { $0.hasPrefix(today) }.sorted(), forKey: Self.startedKey)
        }
    }

    /// Keep the activities equal to the state: start what is due (foreground only: app launch,
    /// becoming active and the reminder tick), update the phase, renew an ongoing event's
    /// activity before the 8-hour limit, end what is over, checked out or dismissed. In the
    /// background only updates and ends happen.
    func update(_ model: AppModel) {
        self.model = model
        guard enabled else { return }
        // Lockdown (docs/specs/lockdown.md LD-11): no Live Activities.
        if model.appLock.quiet { return endAll() }
        let now = Date()
        let settings = model.checkins.settings
        var wanted: [String: (CheckinAttributes, CheckinAttributes.ContentState, Date?)] = [:]
        /// Each wanted event's own end (renewal past the 8-hour limit).
        var eventEnds: [String: Date] = [:]
        let hideTitle = model.appLock.hidesContent
        // Navigate opens the default maps app; Google's app only when it is installed.
        let maps = MapsApp.stored()
        let googleApp = URL(string: "comgooglemaps://").map { UIApplication.shared.canOpenURL($0) } ?? false // i18n-ignore: URL scheme
        func attributes(_ event: EventItem) -> CheckinAttributes {
            let place = Checkins.livePlace(event, locked: hideTitle)
            return CheckinAttributes(id: event.id, kind: .event, title: hideTitle ? nil : event.title,
                                     place: place.isEmpty ? nil : place)
        }
        func navigate(_ event: EventItem) -> URL? {
            Checkins.liveNavigate(event, locked: hideTitle, app: maps, googleAppInstalled: googleApp)
        }
        if settings.enabled {
            if let event = model.checkedInEvent, let own = model.checkins.event {
                let state = CheckinAttributes.ContentState(phase: .checkedIn, startsAt: ItemDates.date(event.startsAt), endsAt: own.endsAt,
                                                           eventEndsAt: Checkins.end(event), navigate: navigate(event))
                wanted[event.id] = (attributes(event), state, own.endsAt)
            } else if model.checkins.event == nil {
                let dismissed = model.checkinDismissed
                let candidates = Checkins.offeredOrSoon(model.catalogEvents, now: now) { model.isFiller(event: $0) }
                if let event = candidates.first(where: { !dismissed.contains($0.id) }),
                   let window = Checkins.liveWindow(event, now: now) {
                    let start = ItemDates.date(event.startsAt)
                    let phase = Checkins.livePhase(event, checkedIn: false, now: now)
                    let stale = phase == .upcoming ? start?.addingTimeInterval(-Checkins.early) : window.end
                    eventEnds[event.id] = Checkins.end(event)
                    wanted[event.id] = (attributes(event),
                                        CheckinAttributes.ContentState(phase: phase, startsAt: start, endsAt: window.end,
                                                                       eventEndsAt: Checkins.end(event), navigate: navigate(event)),
                                        stale)
                }
            }
            if let space = model.checkedInSpace, let own = model.checkins.space {
                wanted[space.id] = (CheckinAttributes(id: space.id, kind: .space, title: hideTitle ? nil : space.title),
                                    CheckinAttributes.ContentState(phase: .checkedIn, startsAt: nil, endsAt: own.until), own.until)
            } else if case .space(let space) = model.checkinBanner {
                let ends = now.addingTimeInterval(Checkins.spaceLength)
                wanted[space.id] = (CheckinAttributes(id: space.id, kind: .space, title: hideTitle ? nil : space.title),
                                    CheckinAttributes.ContentState(phase: .onNow, startsAt: nil, endsAt: ends), ends)
            }
        }
        let canStart = UIApplication.shared.applicationState == .active && ActivityAuthorizationInfo().areActivitiesEnabled
        // One the system ended (the 8-hour limit) may still show; it gives way to a fresh one.
        let all = Activity<CheckinAttributes>.activities
        let running = all.filter { $0.activityState == .active || $0.activityState == .stale }
        if canStart {
            for activity in all where activity.activityState == .ended {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
        }
        // Replaced in the foreground only, where a fresh one can start right away: a new title or
        // place (attributes can't change on a running activity: app lock switched, the event
        // edited), or an ongoing event whose activity nears ActivityKit's 8-hour limit.
        var replaced = Set<String>()
        for activity in running {
            guard let entry = wanted[activity.attributes.id] else {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
                continue
            }
            let current = activity.content.state
            let isEvent = activity.attributes.kind == .event && entry.1.phase != .checkedIn && current.phase != .checkedIn
            let renew = isEvent && Checkins.needsRenewal(until: current.endsAt, eventEnd: eventEnds[activity.attributes.id], now: now)
            if canStart, activity.attributes != entry.0 || renew {
                replaced.insert(activity.attributes.id)
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
                continue
            }
            // A running event activity keeps its planned end (the window moves with `now`).
            var state = entry.1
            var stale = entry.2
            if isEvent {
                state.endsAt = current.endsAt
                if state.phase == .onNow { stale = current.endsAt }
            }
            if current != state {
                Task { await activity.update(ActivityContent(state: state, staleDate: stale)) }
            }
        }
        // New activities only in the foreground: once per event per day, again when the last one
        // ran to its planned end while the event goes on, never after "Not now".
        guard canStart else { return }
        for (id, entry) in wanted where replaced.contains(id) || !running.contains(where: { $0.attributes.id == id }) {
            let (attributes, state, stale) = entry
            guard replaced.contains(id) || state.phase == .checkedIn
                || Checkins.mayStartLiveActivity(eventId: id, started: started, dismissed: model.checkinDismissed, now: now) else { continue }
            if (try? Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: stale))) != nil {
                started.insert(Checkins.startedKey(eventId: id, until: state.endsAt, now: now))
            }
        }
    }

    /// "I'm here" from the Lock Screen or Dynamic Island (needs the device unlocked).
    func checkIn(id: String, kind: CheckinAttributes.Kind) async {
        guard let model else { return }
        switch kind {
        case .event:
            if let event = model.event(id) { await model.checkIn(event: event) }
        case .space:
            // No sheet here: the saved default once asked, else the strongest privacy.
            guard let space = model.space(id) else { return }
            let settings = model.checkins.settings
            await model.checkIn(space: space, audience: settings.asked ? settings.audience : Checkins.firstAskAudience,
                                notify: settings.asked && settings.notify)
        }
    }

    /// "Not now": gone for today.
    func notNow(_ id: String) {
        model?.dismissCheckin(id)
        dismiss(id)
    }

    func dismiss(_ id: String) {
        for activity in Activity<CheckinAttributes>.activities where activity.attributes.id == id {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// "I left".
    func left(_ kind: CheckinAttributes.Kind) async {
        guard let model else { return }
        switch kind {
        case .event: await model.checkOutEvent()
        case .space: await model.checkOutSpace()
        }
    }

    func endAll() {
        for activity in Activity<CheckinAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
#endif

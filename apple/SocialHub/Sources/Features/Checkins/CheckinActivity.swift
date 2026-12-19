// The check-in Live Activity on iPhone (docs/specs/check-ins.md "Where it is offered"): the
// primary nudge for an event you joined or are interested in, and for a saved space you arrived
// at. No push starts it: iOS lets an app start a Live Activity only in the foreground, so it starts
// when the app becomes active (up to 4 h before the window, once per event per day, never after
// "Not now" that day) and flips from "Starts at 10:00" to "on now" by itself at start − 15 min
// through its stale date. It lasts the day's part of the event (at most 8 h, ActivityKit's limit).
// No title while app lock is on; no position, ever.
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
    private let enabled = !ProcessInfo.processInfo.arguments.contains("-SHUITest")

    private var started: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.startedKey) ?? []) }
        set {
            // Only today's keys matter.
            let today = Checkins.dismissDay(Date()) + "|"
            UserDefaults.standard.set(newValue.filter { $0.hasPrefix(today) }.sorted(), forKey: Self.startedKey)
        }
    }

    /// Keep the activities equal to the state: start what is due (foreground only), update the
    /// phase, end what is over, checked out or dismissed.
    func update(_ model: AppModel) {
        self.model = model
        guard enabled else { return }
        let now = Date()
        let settings = model.checkins.settings
        var wanted: [String: (CheckinAttributes, CheckinAttributes.ContentState, Date?)] = [:]
        let hideTitle = model.appLock.settings.enabled
        if settings.enabled {
            if let event = model.checkedInEvent, let own = model.checkins.event {
                let state = CheckinAttributes.ContentState(phase: .checkedIn, startsAt: ItemDates.date(event.startsAt), endsAt: own.endsAt)
                wanted[event.id] = (CheckinAttributes(id: event.id, kind: .event, title: hideTitle ? nil : event.title), state, own.endsAt)
            } else if model.checkins.event == nil {
                let dismissed = model.checkinDismissed
                let candidates = Checkins.offeredOrSoon(model.catalogEvents, now: now) { model.isFiller(event: $0) }
                if let event = candidates.first(where: { !dismissed.contains($0.id) }),
                   let window = Checkins.liveWindow(event, now: now) {
                    let start = ItemDates.date(event.startsAt)
                    let phase = Checkins.livePhase(event, checkedIn: false, now: now)
                    let stale = phase == .upcoming ? start?.addingTimeInterval(-Checkins.early) : window.end
                    wanted[event.id] = (CheckinAttributes(id: event.id, kind: .event, title: hideTitle ? nil : event.title),
                                        CheckinAttributes.ContentState(phase: phase, startsAt: start, endsAt: window.end), stale)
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
        let running = Activity<CheckinAttributes>.activities
        for activity in running {
            if let entry = wanted[activity.attributes.id] {
                if activity.content.state != entry.1 {
                    Task { await activity.update(ActivityContent(state: entry.1, staleDate: entry.2)) }
                }
            } else {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
        }
        // New activities only in the foreground, once per event per day.
        guard UIApplication.shared.applicationState == .active, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        for (id, entry) in wanted where !running.contains(where: { $0.attributes.id == id }) {
            let (attributes, state, stale) = entry
            let key = Checkins.dismissDay(now) + "|" + id
            guard state.phase == .checkedIn || Checkins.mayStartLiveActivity(eventId: id, started: started,
                                                                            dismissed: model.checkinDismissed, now: now) else { continue }
            if (try? Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: stale))) != nil {
                started.insert(key)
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

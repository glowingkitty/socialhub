// "Where did you meet?" (docs/specs/met-default.md): the default place for a new contact, the
// SocialHub events and spaces the picker lists first, and where "Met at X" leads. The logic is
// SocialHubKit `MetDefault`; the position is read here only when location is already allowed,
// never prompts, and is compared on the device and never sent anywhere.
//
// Web counterparts: frontend/src/lib/met-default.ts, frontend/src/lib/met-context.ts
import Foundation
import SocialHubKit

/// What you chose on the code screen ("You're meeting here"): sealed on this device, until the end of the
/// evening or until your check-in changes.
@MainActor @Observable final class OwnMeeting {
    static let shared = OwnMeeting()
    private static let key = "socialhub-own-meeting" // i18n-ignore: stored key
    /// The card and the code follow a change at once.
    private(set) var revision = 0

    var stored: MetDefault.OwnPick? {
        _ = revision
        return PrivatePrefs.shared.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(MetDefault.OwnPick.self, from: $0) }
    }

    func store(_ pick: MetDefault.OwnPick) {
        PrivatePrefs.shared.set(try? JSONEncoder().encode(pick), forKey: Self.key)
        revision += 1
    }
}

extension AppModel {
    private var ownPick: MetDefault.OwnPick? {
        guard !noMeetingPlace, let pick = OwnMeeting.shared.stored else { return nil }
        let input = metDefaultInput()
        return pick.counts(at: input.now, checkin: MetDefault.checkinKey(input)) ? pick : nil
    }

    /// Choose where you are meeting; nil: no place at all, also not the one the app would name.
    func pickOwnMeeting(_ place: MeetingPlace?) {
        let input = metDefaultInput()
        var place = place.map(linkedMeetingPlace)
        // The date is the day someone connects, not the day of the choice.
        place?.date = nil
        OwnMeeting.shared.store(.init(place: place, since: input.now, until: MetDefault.endOfEvening(input.now), checkin: MetDefault.checkinKey(input)))
    }

    /// The place you chose, for someone who scanned your code at that time.
    func pickedMeetingPlace(at date: Date) -> MeetingPlace? { noMeetingPlace ? nil : OwnMeeting.shared.stored?.place(forConnectionAt: date) }

    /// "You're meeting here": your choice, else your check-in, else the joined event on now. No position.
    var ownMeetingPlace: MeetingPlace? {
        if let pick = ownPick { return pick.place }
        return MetDefault.defaultPlace(metDefaultInput())?.place
    }

    /// Events, spaces and own check-ins as the kit's input.
    func metDefaultInput(position: GeoPoint? = nil, hint: MetHint? = nil) -> MetDefault.Input {
        var input = MetDefault.Input(now: Date(), events: catalogEvents, spaces: catalogSpaces, ownEvent: checkins.event,
                                     ownSpace: checkins.space, position: position, hint: hint, fixtures: fixtures)
        input.off = noMeetingPlace
        return input
    }

    /// Lockdown (docs/specs/lockdown.md LD-5): no place is suggested, named in the own code or asked
    /// for. The same until this device has read the account's switch.
    var noMeetingPlace: Bool { lockdownOn || !lockdownKnown }

    /// The default place for a new contact, or nil. The position (only if location is already
    /// allowed) is read last, when nothing else decided.
    /// A place the other person chose themselves (`picked`) wins over all of that, and so does your own
    /// choice on the code screen over what the app would suggest.
    func defaultMetPlace(hint: MetHint? = nil, picked: Bool = false) async -> MeetingPlace? {
        if noMeetingPlace { return nil }
        if picked {
            // Their place only; nothing when this device doesn't know it or it is not public (it follows encrypted).
            guard hint != nil else { return nil }
            return MetDefault.defaultPlace(.init(now: Date(), events: catalogEvents.map { var event = $0; event.going = false; event.interested = false; return event },
                                                 spaces: catalogSpaces, hint: hint, fixtures: fixtures))?.place
        }
        if let place = ownPick?.place { return place }
        if let found = MetDefault.defaultPlace(metDefaultInput(hint: hint)) { return found.place }
        guard !noMeetingPlace, LocationFetcher.isGranted, let location = try? await LocationFetcher().current() else { return nil }
        let here = GeoPoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        return MetDefault.defaultPlace(metDefaultInput(position: here, hint: hint))?.place
    }

    /// What your own connection code says: a public event or space (`e.<id>` / `s.<id>`), and whether you
    /// chose the place yourself. A chosen place that is not public is never in the code.
    var ownCodeMet: (met: String?, picked: Bool) {
        if let pick = ownPick {
            let hint = pick.place.flatMap { MetDefault.publicHint($0, events: catalogEvents, spaces: catalogSpaces) }
            return (MetDefault.encodeHint(hint), pick.place != nil)
        }
        return (MetDefault.encodeHint(MetDefault.hintForOwnCode(metDefaultInput())), false)
    }

    /// The place with its SocialHub link (a map place that clearly is a space gets its id).
    func linkedMeetingPlace(_ place: MeetingPlace) -> MeetingPlace {
        MetDefault.link(place, spaces: catalogSpaces, fixtures: fixtures)
    }

    /// Where "Met at X" leads, if this device lists the event or space.
    func metTarget(_ place: MeetingPlace?) -> MetTarget? {
        MetDefault.target(place, events: catalogEvents, spaces: catalogSpaces, fixtures: fixtures)
    }

    /// Opens the event or space page (web `panel=event:<id>` / `panel=space:<id>`).
    func openMetTarget(_ target: MetTarget) {
        switch target.kind {
        case .event: openEvent(target.id)
        case .space:
            if section != .spaces { prepareSwitch(to: .spaces); select(.spaces) }
            if topRoute != nil { show(.space(target.id)) } else { push(.space(target.id)) }
        }
    }
}

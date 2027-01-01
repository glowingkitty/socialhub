// "Where did you meet?" (docs/specs/met-default.md): the default place for a new contact, the
// SocialHub events and spaces the picker lists first, and where "Met at X" leads. The logic is
// SocialHubKit `MetDefault`; the position is read here only when location is already allowed,
// never prompts, and is compared on the device and never sent anywhere.
//
// Web counterparts: frontend/src/lib/met-default.ts, frontend/src/lib/met-context.ts
import Foundation
import SocialHubKit

extension AppModel {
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
    func defaultMetPlace(hint: MetHint? = nil) async -> MeetingPlace? {
        if let found = MetDefault.defaultPlace(metDefaultInput(hint: hint)) { return found.place }
        guard !noMeetingPlace, LocationFetcher.isGranted, let location = try? await LocationFetcher().current() else { return nil }
        let here = GeoPoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        return MetDefault.defaultPlace(metDefaultInput(position: here, hint: hint))?.place
    }

    /// What your own connection code names (encoded `e.<id>` / `s.<id>`), or nil.
    var ownMetHint: String? {
        MetDefault.encodeHint(MetDefault.hintForOwnCode(metDefaultInput()))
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

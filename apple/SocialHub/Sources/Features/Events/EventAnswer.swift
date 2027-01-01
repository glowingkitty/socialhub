// Join, leave and the star of one event, for the refined design's buttons: the button changes the moment
// it is pressed, the server's answer replaces that, and a failure puts it back. What joining does is in
// JoinButton.swift (`AppModel.join`, `leave`, `setInterested`).
//
// Web counterpart: frontend/src/lib/components/JoinButton.tsx
import SwiftUI
import SocialHubKit

@MainActor @Observable
final class EventAnswer {
    private struct Shown {
        let going: Bool
        let interested: Bool
    }

    private(set) var busy = false
    private var shown: Shown?

    func pending(_ event: EventItem) -> Bool { event.rsvp?.approval == .pending }
    func declined(_ event: EventItem) -> Bool { event.rsvp?.approval == .declined }

    func going(_ event: EventItem) -> Bool {
        if pending(event) || declined(event) { return false }
        return shown?.going ?? event.going
    }

    func interested(_ event: EventItem) -> Bool {
        if going(event) || pending(event) || declined(event) { return false }
        return shown?.interested ?? event.interested
    }

    /// The host has to agree first.
    static func asks(_ event: EventItem) -> Bool {
        !event.isListingLike && event.own != true && event.body?.signup?.approval == true
    }

    func join(_ event: EventItem, in model: AppModel) {
        guard !busy else { return }
        busy = true
        let leaving = going(event) || pending(event)
        if leaving || Self.answersAtOnce(event) {
            if leaving || !model.joinsAsGuest || model.guest.hasProfile { show(Shown(going: !leaving, interested: false)) }
        }
        Task {
            if leaving { await model.leave(event) } else { await model.join(event) }
            shown = nil
            busy = false
        }
    }

    func star(_ event: EventItem, in model: AppModel) {
        guard !busy else { return }
        busy = true
        let next = !interested(event)
        show(Shown(going: false, interested: next))
        Task {
            await model.setInterested(event, next)
            shown = nil
            busy = false
        }
    }

    private func show(_ answer: Shown) {
        shown = answer
        Haptics.like()
    }

    /// A form or an approval comes first otherwise: there is nothing to show yet.
    private static func answersAtOnce(_ event: EventItem) -> Bool {
        if event.isListingLike || event.own == true { return true }
        let questions = event.body?.signup?.questions ?? []
        return questions.isEmpty && !asks(event)
    }
}

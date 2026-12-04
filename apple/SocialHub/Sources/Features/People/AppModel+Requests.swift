// Connection requests and invite links in the app model (docs/specs/invite-links.md): the
// "These people say you've met" cards' source (live requests, or the demo's requesters),
// accept → "where you met", silent reject and undo, the own invite link, and the email setting.
// Live work runs in the shared Rust core (SocialHubKit LiveInvites.swift); the demo stays on
// this device.
//
// Web counterparts: frontend/src/lib/pages/PeoplePage.tsx (acceptRequest, rejectRequest),
// frontend/src/lib/accepted-contact.ts, frontend/src/lib/demo-requests.ts,
// frontend/src/lib/backend/real.ts + fixtures.ts (`invites`)
import SwiftUI
import SocialHubKit

/// The accepted request handed to "where you met" once (web `AcceptedContact`).
struct AcceptedContact: Equatable {
    var personId: String
    var name: String
    /// Their private photo (JPEG, prepared like a contact photo), if they sent one.
    var photo: Data?
}

extension AppModel {
    /// The cards on People: live incoming requests (also the fixture guest's `-SHGuestRequests`
    /// stand-ins), else the demo's requesters (web `REAL_BACKEND ? social.incoming : demoRequests()`).
    var requestCards: [PendingRequest] {
        guest.simulatesIncoming ? guest.requests
            : DemoRequests.pending(people: state.people, dismissed: state.dismissedMeetingRequests)
    }

    /// Invite links are for accounts (the demo plays a signed-in account; a guest has none).
    var invitesAvailable: Bool { guest.live?.isSignedIn ?? !guest.active }

    /// "We've met": the same connect as a QR scan (live), or the demo's connection.
    func acceptRequest(_ request: PendingRequest) async throws {
        if let live = guest.live {
            try await live.acceptRequest(request.id)
        } else if guest.simulatesIncoming {
            guest.answerFixture(request.id, reject: false)
        } else {
            let id = DemoRequests.personId(ofRequest: request.id)
            updatePerson(id) { person in
                person.connected = true
                person.following = true
            }
        }
    }

    /// Silent reject: nothing is sent to them; Settings lists it to undo.
    func rejectRequest(_ request: PendingRequest) async throws {
        if let live = guest.live {
            try await live.rejectRequest(request.id)
        } else if guest.simulatesIncoming {
            guest.answerFixture(request.id, reject: true)
        } else {
            let id = DemoRequests.personId(ofRequest: request.id)
            if !state.dismissedMeetingRequests.contains(id) { state.dismissedMeetingRequests.append(id) }
        }
    }

    /// Undo a silent reject: the request is back in People.
    func restoreRequest(_ request: PendingRequest) async throws {
        if let live = guest.live {
            try await live.restoreRequest(request.id)
        } else if guest.simulatesIncoming {
            guest.restoreFixture(request.id)
        } else {
            let id = DemoRequests.personId(ofRequest: request.id)
            state.dismissedMeetingRequests.removeAll { $0 == id }
        }
    }

    /// Rejected requests for Settings; nil when not available (live guests).
    func rejectedRequests() async throws -> [PendingRequest] {
        if let live = guest.live { return try await live.rejectedRequests() }
        if guest.simulatesIncoming { return guest.fixtureRejected }
        return DemoRequests.rejected(people: state.people, dismissed: state.dismissedMeetingRequests)
    }

    /// The own invite link (made or renewed as needed); `reset` replaces it at once.
    func ownInviteLink(reset: Bool = false) async throws -> OwnInviteLink {
        if let live = guest.live { return try await live.inviteLink(reset: reset) }
        if reset { demoInviteVersion += 1 }
        let me = state.me
        let name = me.privateName.flatMap { $0.isEmpty ? nil : $0 } ?? ProfileInfo.firstName(me.name)
        let link = InviteLinks.demoLink(version: demoInviteVersion, name: name)
        let expires = ISO8601DateFormatter().string(from: Date().addingTimeInterval(Double(InviteLinks.validDays) * 86_400))
        return OwnInviteLink(url: InviteLinks.url(link, origin: InviteLinks.demoOrigin), expiresAt: expires)
    }

    /// The email setting. The demo runs in this native app, so it reads like a registered device.
    func emailSettings() async throws -> EmailSettings {
        if let live = guest.live { return try await live.emailSettings() }
        return EmailSettings(connectionRequests: demoEmailRequests, nativeApp: true, messageRequests: demoEmailMessageRequests)
    }

    func setEmailSettings(connectionRequests on: Bool) async throws -> EmailSettings {
        if let live = guest.live { return try await live.setEmailSettings(connectionRequests: on) }
        demoEmailRequests = on
        return EmailSettings(connectionRequests: on, nativeApp: true, messageRequests: demoEmailMessageRequests)
    }

    /// After "We've met": the add-contact form ("where you met"), prefilled with the private
    /// name and photo from the request (web `handOverAccepted` + AddContactPage `accepted`).
    func openAccepted(_ request: PendingRequest, reduced: Bool) {
        AddContactLaunch.shared.accepted = AcceptedContact(personId: request.personId, name: request.name,
                                                           photo: requestPhotoData(request))
        prepareSwitch(to: .addContact)
        DispatchQueue.main.async {
            animate(reduced, Motion.page(reduced:)) { self.select(.addContact) }
        }
    }

    /// The request's photo as contact-photo JPEG: the sealed private photo (live), else the
    /// fixture person's picture (demo; none in media-off mode).
    private func requestPhotoData(_ request: PendingRequest) -> Data? {
        if let photo = request.photo { return ContactPhotoImaging.prepared(photo) }
        guard !request.avatar.isEmpty, !DemoMediaMode.replaces(request.avatar) else { return nil }
        return AssetName.forWebPath(request.avatar).flatMap(PlatformImage.jpegData(ofAsset:)).flatMap(ContactPhotoImaging.prepared)
    }

    /// A push or banner about a request: People, at its top (the cards are first there).
    func openRequests(reduced: Bool) {
        overlay = .none
        if section != .people { prepareSwitch(to: .people) }
        animate(reduced, Motion.section(reduced:)) { select(.people) }
        routes[.people] = []
    }
}

/// Local date of an ISO 8601 expiry for the reset confirmation ("until 7 Dec 2026").
enum InviteExpiry {
    static func display(_ iso: String) -> String? {
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = fractional.date(from: iso) ?? plain.date(from: iso) else { return nil }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}

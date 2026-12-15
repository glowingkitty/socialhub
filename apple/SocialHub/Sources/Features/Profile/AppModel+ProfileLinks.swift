// Profile links in the app model (docs/specs/profile-links.md, owner decision 6 Dec 2026).
//
// A profile link (`/u/<id>#c=<code>&f=<fingerprint>`, or an old `/i/<code>` link) opens straight
// onto the owner's public profile, for anyone: no sign-up wall. Message there starts a normal,
// end-to-end encrypted chat at once; on a device without an identity the name sheet asks for a
// name and the terms first (ProfileLinkSheet.swift) and the device gets a guest identity. The code
// stays in memory only and is posted in request bodies, never in a URL. The owner's side of such a
// chat has one action, "We've met in person" (LinkChatTop.swift): it sends the normal met request,
// and only when they confirm are you connected and see each other's private profiles. The link shows
// only public data and never shares the private profile by itself. Your own link (Share, Settings → Your profile link) is made by the
// core; reset gives a new code.
//
// Web counterparts: frontend/src/lib/profile-link.ts, frontend/src/lib/profile-share.ts
// (`startProfileVisit`), frontend/src/lib/components/ProfileLinkSheet.tsx (`startLinkChat`),
// frontend/src/lib/pages/ProfilePage.tsx (`message()` via link), frontend/src/lib/link-chats.ts,
// frontend/src/lib/backend/real.ts + fixtures.ts (`profileLinks`)
import SwiftUI
import SocialHubKit

extension AppModel {
    // MARK: Your link

    /// Your profile link (made on first use); `reset` gives a new code at once.
    func ownProfileLink(reset: Bool = false) async throws -> String {
        if let live = guest.live { return try await live.profileLink(reset: reset) }
        if reset { demoInviteVersion += 1 }
        return ProfileLinks.demoURL(version: demoInviteVersion)
    }

    /// Accounts have a profile link (the demo plays one); guests share their in-person code only.
    var profileLinksAvailable: Bool { guest.live?.isSignedIn ?? !guest.active }

    // MARK: Opening someone's link

    /// The app opened a profile link: People, with their public profile on top (web
    /// `captureProfileLink` + `startProfileVisit`). A link that doesn't work says why.
    func openProfileLinkURL(_ link: ProfileLink) {
        profileLink = link
        if section != .people { select(.people) }
        func show(_ personId: String) {
            if topRoute != .person(personId) { push(.person(personId)) }
        }
        guard let live = guest.live, let api = publicAPI else {
            // The fixture demo has no server: a sample SocialHub user's id opens their profile.
            if let owner = link.ownerId, let person = person(owner), person.dummy != true, !isFiller(person: person) {
                show(owner)
            } else {
                profileLink = nil
                notify(ProfileLinks.problem("profile_link_unavailable"))
            }
            return
        }
        Task { @MainActor in
            do {
                var opened = try await Self.inspectProfileLink(api: api, link: link)
                guard profileLink?.code == link.code else { return }
                if live.isSignedIn, opened.ownerId == live.status?.accountId { opened.own = true }
                if profileLink?.ownerId == nil, !opened.ownerId.isEmpty { profileLink?.ownerId = opened.ownerId }
                guard !opened.own, let entry = opened.profile else {
                    // Your own link: your profile, with why Message isn't there (web startProfileVisit).
                    profileLink = nil
                    notify(ProfileLinks.problem("own_profile_link"))
                    show("me")
                    return
                }
                directoryVisited[entry.id] = entry
                show(PublicDirectory.personId(entry, signedIn: live.isSignedIn))
            } catch {
                guard profileLink?.code == link.code else { return }
                profileLink = nil
                notify(ProfileLinks.problem(CoreErrors.code(error)))
            }
        }
    }

    /// `POST /profile-links/inspect` (no session; the code only in the body).
    static func inspectProfileLink(api: URL, link: ProfileLink) async throws -> OpenedProfileLink {
        let (data, response) = try await URLSession.shared.data(for: ProfileLinks.inspectRequest(api: api, link: link))
        return try ProfileLinks.decodeInspect(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// The opened link if it belongs to this person (web `linkFor`).
    func linkFor(_ personId: String) -> ProfileLink? {
        guard let link = profileLink else { return nil }
        if guest.isLive { return link.belongs(to: personId) ? link : nil }
        return link.ownerId == personId ? link : nil
    }

    /// Message on a profile opened through its link needs the name sheet first: a device without
    /// an identity (no account, no guest name and current terms).
    var profileLinkNeedsProfile: Bool {
        if let live = guest.live { return !live.isSignedIn && !guest.hasProfile }
        return guest.active && !guest.hasProfile
    }

    /// Message through the link: the name sheet first when needed, else the chat at once.
    func messageViaProfileLink(_ personId: String, reduced: Bool) {
        if profileLinkNeedsProfile {
            withAnimation(Motion.fade) { profileLinkSheet = personId }
            return
        }
        Task { @MainActor in
            do {
                let id = try await startLinkChat(personId)
                animate(reduced, Motion.page(reduced:)) { openChat(id) }
            } catch {
                notify(ProfileLinks.problem(CoreErrors.code(error)))
            }
        }
    }

    /// Starts (or reopens) the chat with the link's owner and returns its id (web `startLinkChat`).
    /// `name`: from the name sheet, for a device without an identity.
    func startLinkChat(_ personId: String, name: String? = nil) async throws -> String {
        guard let link = linkFor(personId) else { throw CoreError("404: profile_link_unavailable") }
        if let name, profileLinkNeedsProfile { guest.accept(name: name) }
        if let live = guest.live {
            let id = try await live.profileLinkChat(link, personId: personId)
            mirrorLive()
            return id
        }
        // The fixture demo: a local chat marked as sent through the link.
        guard let person = person(personId) else { throw CoreError("404: profile_link_unavailable") }
        let id = ProfileChat.start(with: person, in: &state.conversations)
        if let index = state.conversations.firstIndex(where: { $0.id == id }) { state.conversations[index].link = "sent" }
        return id
    }

    // MARK: The owner's side

    func askedToMeet(_ personId: String) -> Bool {
        guard let live = guest.live else { return fixtureMetAsked.contains(personId) }
        return live.outgoing.contains { $0.via == "chat" && $0.personId == personId }
    }

    func incomingMetRequest(_ personId: String) -> PendingRequest? {
        guest.requests.first { $0.via == "chat" && $0.personId == personId }
    }

    func profileLinkMet(_ personId: String) async throws {
        if let live = guest.live {
            try await live.profileLinkMet(personId)
            await live.poll()
        } else {
            fixtureMetAsked.insert(personId)
        }
    }

    func confirmProfileLinkMet(_ request: PendingRequest) async throws {
        try await acceptRequest(request)
        if let live = guest.live { _ = try? await live.refreshChats() }
        mirrorLive()
    }
}

// Profile picture likes, replies and history (docs/specs/profile-picture-history.md): the
// Message path shared by the profile's Message button and the picture viewer's reply button,
// the reply waiting above the composer, and the demo's in-memory likes.
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx (`message()`),
// frontend/src/lib/components/ProfilePictureCarousel.tsx, the composer's picture quote.
import SwiftUI
import SocialHubKit

/// A reply to someone's profile picture waiting above the composer of the one-to-one chat with
/// them ("Replying to Ana’s profile picture", the small picture, ✕ to drop it).
struct PictureReplyDraft: Equatable {
    /// The owner's app person id ("acct:<id>" live, the fixture id in the demo).
    let personId: String
    let name: String
    let reply: PictureReply
}

extension AppModel {
    /// Opened through their profile link: a normal chat at once (web ProfilePage `viaLink`).
    func messagesViaProfileLink(_ person: Person) -> Bool {
        !person.connected && !CircleOrder.isMet(person) && linkFor(person.id) != nil
    }

    /// Whether this person's profile shows Message, and so their pictures the reply button:
    /// not yourself, a sample filler or someone blocked; people who turned message requests off
    /// only when connected or opened through their profile link (docs/specs/message-requests.md).
    func canMessage(_ person: Person) -> Bool {
        person.id != state.me.id && !isFiller(person: person) && !isBlocked(person.id)
            && (person.connected || person.messageRequests != false || linkFor(person.id) != nil)
    }

    /// Message (web ProfilePage `message()`): the chat, or for someone you haven't met their
    /// request chat: guests sign up first; otherwise the chat whose first message is the request,
    /// the waiting request's chat, or the accepted request's real chat.
    func messagePerson(_ person: Person, reduced: Bool) {
        // Opened through their profile link: a normal chat at once, for accounts and guests alike;
        // without an identity on this device, the name sheet first (web ProfilePage `viaLink`).
        if messagesViaProfileLink(person) {
            messageViaProfileLink(person.id, reduced: reduced)
            return
        }
        // A guest you share a group with (or you're the guest): a one-to-one chat right away,
        // the shared group vouches for it (web ProfilePage `message()`).
        if GroupProfiles.directChatWithGuest(person, viewerIsGuest: viewerIsLinkGuest, in: state.conversations) {
            animate(reduced, Motion.page(reduced:)) { openGroupGuestChat(person.id) }
            return
        }
        guard messageRequestApplies(to: person) else {
            guest.require(.chat) { [weak self] in
                guard let self else { return }
                animate(reduced, Motion.page(reduced:)) { self.profileMessage(person.id) }
            }
            return
        }
        if guest.active {
            // Same button for guests (web): it explains, then offers sign-up.
            notify(MessageRequestCopy.guest + ".")
            guest.signupOpen = true
        } else {
            // A normal chat with them; the first message sent there is the request.
            animate(reduced, Motion.page(reduced:)) { push(.chat(openRequestChat(with: person))) }
        }
    }

    // MARK: Replies

    /// The reply button under someone's picture: exactly what Message does, with the picture
    /// quoted above the composer. The message carries only the owner and picture ids.
    func replyToPicture(_ person: Person, picture: String, reduced: Bool) {
        let owner = guest.isLive ? PublicDirectory.accountId(person.id) : person.id
        pictureReplyDraft = PictureReplyDraft(personId: person.id, name: ProfileInfo.firstName(person.name),
                                              reply: PictureReply(owner: owner, picture: picture))
        visibleProfileMedia = nil
        messagePerson(person, reduced: reduced)
    }

    /// The waiting reply for this chat: only the one-to-one chat (or request chat) with the owner.
    func waitingPictureReply(in chat: Conversation) -> PictureReplyDraft? {
        guard let draft = pictureReplyDraft, chat.group == nil, chat.personIds.count == 1 else { return nil }
        let other = chat.request?.personId ?? chat.personIds[0]
        return PublicDirectory.accountId(other) == PublicDirectory.accountId(draft.personId) ? draft : nil
    }

    /// A reply's picture is yours (the bubble says "Replied to your profile picture").
    func ownsPicture(_ reply: PictureReply) -> Bool {
        if let live = guest.live { return live.status?.accountId == reply.owner }
        return reply.owner == state.me.id
    }

    /// The person a reply's picture belongs to (nil when this device doesn't know them).
    func pictureOwner(_ reply: PictureReply) -> Person? {
        person(guest.isLive ? LiveMirror.personPrefix + reply.owner : reply.owner) ?? person(reply.owner)
    }

    /// The quoted picture as an image path, scaled down on the device (a past picture only keeps
    /// its large size); nil when it was deleted or hidden ("Profile picture no longer available").
    func pictureReplyImage(_ reply: PictureReply) async -> String? {
        if let live = guest.live {
            let person = ownsPicture(reply) ? "me" : reply.owner
            return await live.profilePictureImage(person: person, id: reply.picture, size: .small)
        }
        // The demo: only a picture this viewer may still see (deleted or hidden: unavailable).
        let own = ownsPicture(reply)
        guard let owner = own ? Optional(state.me) : person(reply.owner),
              demoPictures(owner).contains(where: { $0.id == reply.picture }) else { return nil }
        return demoPictureImage(owner, id: reply.picture)
    }

    // MARK: Demo pictures

    /// The demo's pictures of a person (web `fixtureProfilePictures.list`): their current picture,
    /// generated past pictures (People I’ve met ones for connections), your own history.
    func demoPictures(_ person: Person) -> [ProfilePicture] {
        demoProfilePictures.pictures(personId: person.id, own: person.id == state.me.id, connected: person.connected,
                                     hasAvatar: !person.avatar.isEmpty, avatarAi: person.avatarAi == true)
    }

    /// A demo picture's image path: the profile's picture for a current one, else the generated
    /// ("generated-avatar:<seed>", drawn by `PictureImageFill`) or stored past picture.
    func demoPictureImage(_ person: Person, id: String) -> String? {
        let own = person.id == state.me.id
        if id == DemoProfilePictures.currentId(person.id, own: own) { return person.avatar.isEmpty ? nil : person.avatar }
        return demoProfilePictures.source(personId: person.id, own: own, id: id).map(DemoProfilePictures.path)
    }

    /// "Liked by" in the demo: the first fixture people (not samples), like the web.
    func demoPictureLikers(_ id: String) -> [ProfilePictureLike] {
        let people = state.people.filter { $0.dummy != true }
            .map { DemoProfilePictures.Liker(id: $0.id, name: $0.name, handle: $0.handle) }
        return demoProfilePictures.likers(id, people: people)
    }
}

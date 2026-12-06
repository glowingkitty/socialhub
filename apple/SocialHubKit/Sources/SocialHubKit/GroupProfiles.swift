// Profiles from a group chat (Marco, 6 Dec 2026; docs/specs/group-chats.md "Profiles from a
// group"): a member's name or photo on their message opens their regular profile. Guests (joined
// by link without an account) get the guest card: their name, the generated placeholder picture,
// "Guest" and one line about what guests can do, without tabs, share or "We've met". Message opens
// a one-to-one chat with a guest you share a group with (the server lets the shared group vouch
// for it). Block and Report sit on every other person's profile.
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx (`guestPerson`, `sharesGroup`,
// `message()`, `.profile-safety`), frontend/src/lib/group-chats.ts (`demoGuest`, `addJoiner`)
import Foundation

public enum GroupProfiles {
    /// The demo's guest who asks to join by link first (web `DEMO_GUEST_ID`).
    public static let demoGuestId = "guest-anna"
    /// What she says once she's in (web `addJoiner`).
    public static let demoGuestHello = "Hi all, thanks for having me!"

    /// The tag under a guest's name (web ProfileHeader `tag`).
    public static let guestTag = "Guest"

    /// The guest card's line (web ProfilePage `.guest-card`).
    public static func guestCard(_ name: String) -> String {
        "\(name) joined without an account. Guests can send text and stickers, not photos or files, and have no public profile."
    }

    /// The bubble's name button (web MessageBubble `aria-label`).
    public static func openProfileLabel(_ author: String) -> String { "Open \(author)\u{2019}s profile" }

    /// After a profile report (web ProfilePage `notify`).
    public static let reported = "Thanks for reporting. A person will look at it."

    /// Whether this person is in one of your group chats (web ProfilePage `sharesGroup`).
    public static func sharesGroup(_ personId: String, in conversations: [Conversation]) -> Bool {
        conversations.contains { $0.group != nil && $0.personIds.contains(personId) }
    }

    /// Message on this profile opens a one-to-one chat right away instead of a message request:
    /// not connected, no chat yet, a group in common and one of you is a guest; live accounts
    /// only (`acct:` ids; the server checks the shared group too). Web ProfilePage `message()`.
    public static func directChatWithGuest(_ person: Person, viewerIsGuest: Bool, in conversations: [Conversation]) -> Bool {
        guard !person.connected, person.guest == true || viewerIsGuest,
              person.id.hasPrefix(LiveMirror.personPrefix) else { return false }
        let existing = conversations.contains { $0.group == nil && $0.request == nil && $0.personIds == [person.id] }
        return !existing && sharesGroup(person.id, in: conversations)
    }
}

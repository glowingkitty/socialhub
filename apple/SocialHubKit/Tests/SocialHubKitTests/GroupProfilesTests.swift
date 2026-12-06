import XCTest
@testable import SocialHubKit

/// Profiles from a group chat (docs/specs/group-chats.md "Profiles from a group"; web
/// tests/flows/group-profiles.spec.ts).
final class GroupProfilesTests: XCTestCase {
    private func chat(_ id: String, _ personIds: [String], group: Bool) -> Conversation {
        var chat = Conversation(id: id, personIds: personIds, title: id, unread: 0, messages: [])
        if group { chat.group = GroupMeta(name: "G", admins: [], creatorId: "me") }
        return chat
    }

    func testCopyMatchesTheWeb() {
        XCTAssertEqual(GroupProfiles.guestTag, "Guest")
        XCTAssertEqual(GroupProfiles.guestCard("Anna"),
                       "Anna joined without an account. Guests can send text and stickers, not photos or files, and have no public profile.")
        XCTAssertEqual(GroupProfiles.openProfileLabel("Anna"), "Open Anna\u{2019}s profile")
        XCTAssertEqual(GroupProfiles.reported, "Thanks for reporting. A person will look at it.")
    }

    func testADirectChatWithAGuestNeedsASharedGroup() {
        var anna = Person.live(id: "acct:anna", name: "Anna", handle: "")
        anna.guest = true
        let group = chat("g", ["acct:anna", "acct:carol"], group: true)
        XCTAssertTrue(GroupProfiles.sharesGroup("acct:anna", in: [group]))
        XCTAssertTrue(GroupProfiles.directChatWithGuest(anna, viewerIsGuest: false, in: [group]))
        // No shared group: the usual request path.
        XCTAssertFalse(GroupProfiles.directChatWithGuest(anna, viewerIsGuest: false, in: []))
        // A chat already exists: keep it.
        XCTAssertFalse(GroupProfiles.directChatWithGuest(anna, viewerIsGuest: false, in: [group, chat("d", ["acct:anna"], group: false)]))
        // An account, when you're the guest.
        let carol = Person.live(id: "acct:carol", name: "Carol", handle: "carol")
        XCTAssertFalse(GroupProfiles.directChatWithGuest(carol, viewerIsGuest: false, in: [group]))
        XCTAssertTrue(GroupProfiles.directChatWithGuest(carol, viewerIsGuest: true, in: [group]))
        // Demo ids never go to the core.
        var demo = anna
        demo.id = GroupProfiles.demoGuestId
        XCTAssertFalse(GroupProfiles.directChatWithGuest(demo, viewerIsGuest: false, in: [chat("g", [demo.id], group: true)]))
    }

    func testTheLiveGuestFlagReachesThePerson() {
        var live = LivePerson(id: "acct:anna", coreId: "anna", username: "", name: "Anna", connected: false, closeFriend: false)
        XCTAssertNil(live.asPerson.guest)
        live.anonymous = true
        XCTAssertEqual(live.asPerson.guest, true)
    }

    func testTheDemoGuestAsksFirstAndSaysHello() throws {
        var s = DemoState(fixtures: try SocialHubKitTests.fixtures())
        let id = try s.createGroup(name: "Board games", personIds: [])
        _ = try s.createGroupLink(id)
        XCTAssertTrue(s.demoAskToJoin(id))
        let request = try XCTUnwrap(s.conversations.first { $0.id == id }?.group?.joinRequests?.first)
        XCTAssertEqual(request.personId, GroupProfiles.demoGuestId)
        XCTAssertEqual(request.name, "Anna")
        XCTAssertTrue(request.guest)
        XCTAssertEqual(s.people.first { $0.id == GroupProfiles.demoGuestId }?.guest, true)
        try s.approveJoin(id, request: request.id)
        let chat = try XCTUnwrap(s.conversations.first { $0.id == id })
        XCTAssertEqual(chat.messages.last?.text, GroupProfiles.demoGuestHello)
        XCTAssertEqual(chat.messages.last?.authorId, GroupProfiles.demoGuestId)
        // The next request is one of the demo's people.
        XCTAssertTrue(s.demoAskToJoin(id))
        XCTAssertNotEqual(s.conversations.first { $0.id == id }?.group?.joinRequests?.first?.personId, GroupProfiles.demoGuestId)
    }
}

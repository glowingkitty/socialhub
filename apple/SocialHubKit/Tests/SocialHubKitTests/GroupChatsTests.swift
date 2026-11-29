// Group chats in the demo and the shared helpers (docs/specs/group-chats.md).
// Web counterparts: frontend/src/lib/group-chats.ts, frontend/tests/flows/group-chats.spec.ts
import XCTest
@testable import SocialHubKit

final class GroupChatsTests: XCTestCase {
    private func state() throws -> DemoState { DemoState(fixtures: try SocialHubKitTests.fixtures()) }

    func testCreateAddRenameAdminRemoveAndLeaveEachLeaveALine() throws {
        var s = try state()
        let id = try s.createGroup(name: "  Supper   club ", personIds: ["lena", "noah"])
        var chat = try XCTUnwrap(s.conversations.first)
        XCTAssertEqual(chat.id, id)
        XCTAssertEqual(chat.title, "Supper club")
        XCTAssertEqual(chat.group?.admins, ["me"])
        try s.addToGroup(id, personIds: ["ben", "lena"])
        try s.renameGroup(id, name: "Supper club 🍝")
        try s.setGroupAdmin(id, personId: "lena", admin: true)
        try s.removeFromGroup(id, personId: "noah")
        chat = try XCTUnwrap(s.conversations.first { $0.id == id })
        XCTAssertEqual(chat.personIds, ["lena", "ben"])
        XCTAssertEqual(chat.group?.admins, ["me", "lena"])
        let name: (String) -> String = { id in s.people.first { $0.id == id }?.name ?? id }
        XCTAssertEqual(chat.messages.compactMap(\.system).map { GroupChats.systemText($0, authorId: "me", name: name) }, [
            "You created the group \u{201C}Supper club\u{201D}", "You added Ben", "You renamed the group to \u{201C}Supper club 🍝\u{201D}",
            "You made Lena an admin", "You removed Noah",
        ])
        try s.leaveGroup(id)
        XCTAssertNil(s.conversations.first { $0.id == id })
    }

    func testAdminRulesAndTheCreator() throws {
        var s = try state()
        // Friday Makers: Marco created it; you are an admin too (web fixtures).
        XCTAssertThrowsError(try s.removeFromGroup("makers", personId: "marco"))
        XCTAssertThrowsError(try s.setGroupAdmin("makers", personId: "marco", admin: false)) {
            XCTAssertEqual(CoreErrors.code($0), "creator_stays_admin")
        }
        let id = try s.createGroup(name: "Trip", personIds: ["lena"])
        try s.setGroupAdmin(id, personId: "lena", admin: true)
        XCTAssertThrowsError(try s.setGroupAdmin(id, personId: "me", admin: false), "the creator stays an admin")
        // A member who is not an admin manages nothing.
        let index = try XCTUnwrap(s.conversations.firstIndex { $0.id == "makers" })
        s.conversations[index].group?.admins = ["marco"]
        XCTAssertThrowsError(try s.renameGroup("makers", name: "Nope")) { XCTAssertEqual(CoreErrors.code($0), "admin_required") }
        XCTAssertThrowsError(try s.addToGroup("makers", personIds: ["ben"]))
    }

    func testNamesAreCheckedAndLimited() throws {
        var s = try state()
        XCTAssertThrowsError(try s.createGroup(name: "Selling drugs club", personIds: ["lena"])) {
            XCTAssertEqual(CoreErrors.message($0), "That group name breaks the community guidelines. Try another one.")
        }
        XCTAssertThrowsError(try s.createGroup(name: "   ", personIds: ["lena"]))
        XCTAssertThrowsError(try s.createGroup(name: String(repeating: "a", count: 61), personIds: ["lena"]))
        XCTAssertThrowsError(try s.createGroup(name: "Big", personIds: (0..<100).map { "p\($0)" })) {
            XCTAssertEqual(CoreErrors.code($0), "too_many_members")
        }
    }

    func testCandidatesAreMetPeopleCloseFriendsFirstAndSearchable() throws {
        let s = try state()
        let all = GroupChats.candidates(s.people, search: "")
        XCTAssertFalse(all.isEmpty)
        XCTAssertTrue(all.allSatisfy { CircleOrder.relation($0) != .other })
        let firstOther = all.firstIndex { $0.closeFriend != true } ?? all.count
        XCTAssertTrue(all[firstOther...].allSatisfy { $0.closeFriend != true }, "close friends come first")
        XCTAssertEqual(GroupChats.candidates(s.people, search: "noah").map(\.id), ["noah"])
        XCTAssertFalse(GroupChats.candidates(s.people, search: "", exclude: ["noah"]).contains { $0.id == "noah" })
        XCTAssertTrue(GroupChats.candidates(s.people, search: "", liveOnly: true).isEmpty)
    }

    func testGroupsFilterIncludesTwoPersonGroups() {
        var chat = Conversation(id: "g", personIds: ["lena"], title: "Two of us", unread: 0, messages: [])
        XCTAssertFalse(ChatFilter.matches(chat, who: .groups) { _ in nil })
        chat.group = GroupMeta(name: "Two of us", admins: ["me"], creatorId: "me")
        XCTAssertTrue(ChatFilter.matches(chat, who: .groups) { _ in nil })
        XCTAssertEqual(ChatList.preview(chat), "New group. Say hello!")
    }

    func testSystemTextNamesPeople() {
        let name: (String) -> String = { ["lena": "Lena", "noah": "Noah", "ben": "Ben"][$0] ?? $0 }
        XCTAssertEqual(GroupChats.systemText(GroupEvent(type: .added, ids: ["noah", "me"]), authorId: "lena", name: name), "Lena added Noah and you")
        XCTAssertEqual(GroupChats.systemText(GroupEvent(type: .added, ids: ["noah", "ben", "me"]), authorId: "lena", name: name), "Lena added Noah, Ben and you")
        XCTAssertEqual(GroupChats.systemText(GroupEvent(type: .left), authorId: "noah", name: name), "Noah left")
        XCTAssertEqual(GroupChats.systemText(GroupEvent(type: .admin, ids: ["ben"], admin: false), authorId: "me", name: name), "You made Ben a member")
    }

    func testOldSavedStateWithoutGroupsStillDecodes() throws {
        let json = #"{"id":"c","personIds":["a","b"],"title":"Old","unread":0,"messages":[{"id":"m","authorId":"a","text":"hi","time":"10:00"}]}"#
        let chat = try JSONDecoder().decode(Conversation.self, from: Data(json.utf8))
        XCTAssertNil(chat.group)
        XCTAssertTrue(GroupChats.isGroup(chat))
    }

    func testAGroupWithOnePersonIsNotTheirOneToOneChat() throws {
        var s = try state()
        let group = try s.createGroup(name: "Just us two", personIds: ["lena"])
        let lena = try XCTUnwrap(s.people.first { $0.id == "lena" })
        let direct = s.startChat(with: lena)
        XCTAssertNotEqual(direct, group)
        XCTAssertNil(s.conversations.first { $0.id == direct }?.group)
        var list = s.conversations
        XCTAssertNotEqual(ProfileChat.start(with: lena, in: &list), group)
    }
}

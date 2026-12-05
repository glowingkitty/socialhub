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
        // One size for every group: 20 members, you included (owner, 5 Dec 2026).
        XCTAssertThrowsError(try s.createGroup(name: "Big", personIds: (0..<20).map { "p\($0)" })) {
            XCTAssertEqual(CoreErrors.code($0), "group_full")
            XCTAssertEqual(CoreErrors.message($0), "Group is full (20/20).")
        }
        XCTAssertNoThrow(try s.createGroup(name: "Nineteen", personIds: (0..<19).map { "p\($0)" }))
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

    // Marco's corrections, 5 Dec 2026 (web frontend/tests/flows/group-chats.spec.ts).

    func testAGroupCanStartWithOnlyYou() throws {
        var s = try state()
        let id = try s.createGroup(name: "Just me", personIds: [])
        let chat = try XCTUnwrap(s.conversations.first { $0.id == id })
        XCTAssertEqual(chat.personIds, [])
        XCTAssertEqual(chat.group?.admins, ["me"])
        XCTAssertEqual(GroupChats.inviteSubtitle(1), "Share a link or QR code \u{00B7} 1/20 members")
    }

    func testFullTextAndHeadings() {
        XCTAssertEqual(GroupChats.memberMax, 20)
        XCTAssertEqual(GroupChats.fullText(), "Group is full (20/20)")
        XCTAssertEqual(GroupChats.inviteSubtitle(20), "Group is full (20/20)")
        XCTAssertEqual(GroupChats.membersHeading(6), "6 of 20 members")
        XCTAssertEqual(GroupChats.membersHeading(20), "Group is full (20/20)")
        XCTAssertEqual(GroupChats.nameMissing, "Give the group a name.")
    }

    func testRecentCandidatesNewestFirstDirectBeforeGroupsAndFilled() throws {
        let s = try state()
        let candidates = GroupChats.candidates(s.people, search: "")
        let recent = GroupChats.recentCandidates(s.conversations, candidates: candidates)
        XCTAssertEqual(recent.count, 4)
        XCTAssertEqual(Set(recent.map(\.id)).count, 4)
        // A new message moves that person to the top.
        guard let last = recent.last else { return XCTFail("no people") }
        var chats = s.conversations
        chats.append(Conversation(id: "fresh", personIds: [last.id], title: last.name, unread: 0, messages: [
            Message(id: "m", authorId: "me", text: "Picnic?", time: "now", sentAt: Date()),
        ]))
        XCTAssertEqual(GroupChats.recentCandidates(chats, candidates: candidates).first?.id, last.id)
        // One-to-one chats come before groups when neither has a time.
        let people = Array(candidates.prefix(3))
        let ordered = GroupChats.recentCandidates([
            Conversation(id: "g", personIds: [people[0].id, people[1].id], title: "G", unread: 0, messages: []),
            Conversation(id: "d", personIds: [people[2].id], title: "D", unread: 0, messages: []),
        ], candidates: people, limit: 3)
        XCTAssertEqual(ordered.map(\.id), [people[2].id, people[0].id, people[1].id])
        // Fewer chats than 4: the rest of your people fill the list.
        XCTAssertEqual(GroupChats.recentCandidates([], candidates: candidates).map(\.id), Array(candidates.prefix(4)).map(\.id))
    }

    func testPickerDetailHasNoRelationshipLabel() throws {
        let s = try state()
        for person in GroupChats.candidates(s.people, search: "") {
            let detail = GroupChats.pickerDetail(person)
            XCTAssertFalse(detail.contains("Close friend"))
            XCTAssertFalse(detail.contains("Met"))
        }
    }
}

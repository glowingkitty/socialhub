// Chats logic: list filter/grouping, sending, starting chats and emoji search/recents.
// Runs only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest
@testable import SocialHubKit

final class ChatsTests: XCTestCase {
    func testListSplitsRecentAndEarlierLikeTheWeb() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let all = ChatList.filter(fixtures.conversations, search: "")
        XCTAssertEqual(all.count, fixtures.conversations.count)
        XCTAssertEqual(ChatList.recent(all).first?.title, "Christopher")
        XCTAssertEqual(ChatList.earlier(all).map(\.title), ["Sofia"])
        XCTAssertTrue(ChatList.filter(all, search: "", filter: ChatFilter(unread: true)).allSatisfy { $0.unread > 0 })
        // The search reads the title and the last message (web chat list): "extension" is in the group's last one.
        XCTAssertEqual(ChatList.filter(all, search: "EXTENSION").map(\.title), ["Friday Makers"])
        XCTAssertTrue(ChatList.filter(all, search: "", filter: ChatFilter(who: .groups)).allSatisfy { $0.personIds.count > 1 })
    }

    func testSendingAndReading() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        var state = DemoState(fixtures: fixtures)
        let chat = try XCTUnwrap(state.conversations.first { $0.unread > 0 })
        XCTAssertTrue(state.markRead(chat.id))
        XCTAssertFalse(state.markRead(chat.id))
        var components = DateComponents()
        components.year = 2026; components.month = 11; components.day = 22; components.hour = 9; components.minute = 5
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = try XCTUnwrap(calendar.date(from: components))
        XCTAssertEqual(ChatMessages.clock(date, timeZone: TimeZone(identifier: "UTC")!), "09:05")
        let message = ChatMessages.make(text: "Hi", at: date, id: "m1")
        XCTAssertTrue(state.sendMessage(message, to: chat.id))
        XCTAssertEqual(state.conversations.first { $0.id == chat.id }?.messages.last?.text, "Hi")
        XCTAssertEqual(ChatMessages.compose(draft: "  ", attachment: nil), nil)
        XCTAssertEqual(ChatMessages.compose(draft: " a ", attachment: "x.pdf"),
                       "a\nLocal attachment: x.pdf (file contents are not uploaded)")
    }

    func testStartChatReusesOrCreates() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        var state = DemoState(fixtures: fixtures)
        let person = try XCTUnwrap(state.people.first)
        let count = state.conversations.count
        let id = state.startChat(with: person)
        XCTAssertEqual(state.startChat(with: person), id)
        XCTAssertLessThanOrEqual(state.conversations.count, count + 1)
    }

    func testEmojiSearchAndRecents() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let hits = EmojiLookup.search("heart eyes", in: fixtures.emojiCategories)
        XCTAssertTrue(hits.contains { $0.char == "😍" })
        XCTAssertTrue(EmojiLookup.search("   ", in: fixtures.emojiCategories).isEmpty)
        var recent: [String] = []
        recent = EmojiLookup.remember("😀", in: recent)
        recent = EmojiLookup.remember("😍", in: recent)
        recent = EmojiLookup.remember("😀", in: recent)
        XCTAssertEqual(recent, ["😀", "😍"])
        XCTAssertEqual(EmojiLookup.items(for: recent + ["?"], in: fixtures.emojiCategories).count, 2)
    }

    func testCommunityRowsKeepChannelsTogetherInListOrder() {
        let community = ChatCommunity(id: "workshop", title: "Workshop Collective")
        let wood = Conversation(id: "wood", personIds: [], title: "Woodworking", unread: 2, messages: [], community: community)
        let sewing = Conversation(id: "sewing", personIds: [], title: "Sewing", unread: 1, messages: [], community: community)
        let direct = Conversation(id: "direct", personIds: ["lena"], title: "Lena", unread: 0, messages: [])
        let rows = ChatList.rows([wood, direct, sewing])
        XCTAssertEqual(rows.map(\.id), ["community:workshop", "direct"])
        XCTAssertEqual(rows[0].channels.map(\.id), ["wood", "sewing"])
        XCTAssertEqual(ChatList.filter([direct, wood, sewing], search: "Collective").map(\.id), ["wood", "sewing"])
    }

}

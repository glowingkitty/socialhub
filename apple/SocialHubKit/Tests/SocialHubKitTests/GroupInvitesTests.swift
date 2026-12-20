// Group invite links (docs/specs/group-invite-links.md): the link format, the admin choices, the
// copy for links that don't work, the "joined via invite link" line and the demo's link ops.
// Web counterparts: frontend/src/lib/group-invite.ts, frontend/src/lib/group-chats.ts
// (systemText "joined", demoGroups), frontend/tests/flows/group-invite-links.spec.ts
import XCTest
@testable import SocialHubKit

final class GroupInvitesTests: XCTestCase {
    private let token = "Kq3v8TzR1nWm0YpXa5cHf7Ld2Sg9Bj4Ue6Ni1Oo3PrX"
    private let key = "Zt5Gh8Jk2Lm4Nb6Vc1Xz3Qw7Er9Ty0Ui5Op8As2DfYZ"

    func testParsesOnlyWellFormedLinksOnSocialHubHosts() throws {
        let url = "https://socialhub.glowingkitty.com/g/\(token)#k=\(key)"
        XCTAssertEqual(GroupInvites.parse(url), GroupInvite(token: token, key: key))
        XCTAssertEqual(GroupInvites.parse("https://socialhub.glowingkitty.com/g/\(token)/#k=\(key)"), GroupInvite(token: token, key: key))
        XCTAssertNil(GroupInvites.parse("https://example.org/g/\(token)#k=\(key)"))
        XCTAssertNil(GroupInvites.parse("https://socialhub.glowingkitty.com/g/\(token.dropLast())#k=\(key)"))
        XCTAssertNil(GroupInvites.parse("https://socialhub.glowingkitty.com/g/\(token)#k=\(key.dropLast())"))
        XCTAssertNil(GroupInvites.parse("https://socialhub.glowingkitty.com/g/\(token)"))
        XCTAssertNil(GroupInvites.parse("https://socialhub.glowingkitty.com/i/\(token)#k=\(key)"))
        // An invite link to a person is not a group link and the reverse.
        XCTAssertNil(InviteLinks.parse(url))
        // Round trip.
        XCTAssertEqual(GroupInvites.url(GroupInvite(token: token, key: key), origin: "https://socialhub.glowingkitty.com/"), url)
    }

    func testExpiryTextMetaLineAndClosestChoice() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func iso(_ days: Double) -> String { SharedFormatters.isoMilliseconds(now.addingTimeInterval(days * 86_400)) }
        XCTAssertEqual(GroupInvites.expiryText(nil, now: now), "Never expires")
        XCTAssertEqual(GroupInvites.expiryText(iso(-0.1), now: now), "Expired")
        XCTAssertEqual(GroupInvites.expiryText(iso(0.5), now: now), "Expires today")
        XCTAssertEqual(GroupInvites.expiryText(iso(1.5), now: now), "Expires tomorrow")
        XCTAssertEqual(GroupInvites.expiryText(iso(6.5), now: now), "Expires in 6 days")
        // The server writes microseconds and an offset.
        XCTAssertEqual(GroupInvites.expiryText("2027-01-22T00:00:00.123456+00:00", now: now), "Expires in 6 days")

        var link = GroupInviteLink(token: token, key: key, version: 1, expiresAt: iso(6.5), maxJoins: nil, joins: 3, active: true)
        XCTAssertEqual(GroupInvites.metaLine(link, now: now), "Expires in 6 days · 3 people joined")
        link.maxJoins = 10; link.joins = 1
        XCTAssertEqual(GroupInvites.metaLine(link, now: now), "Expires in 6 days · 1 person joined of 10")
        link.active = false
        XCTAssertEqual(GroupInvites.metaLine(link, now: now), "This link has stopped working · 1 person joined of 10")

        XCTAssertEqual(GroupInvites.expiryChoice(nil, now: now), 30, "30 days for a new link")
        XCTAssertEqual(GroupInvites.expiryChoice(link, now: now), 7)
        link.expiresAt = iso(25)
        XCTAssertEqual(GroupInvites.expiryChoice(link, now: now), 30)
        link.expiresAt = iso(0.8)
        XCTAssertEqual(GroupInvites.expiryChoice(link, now: now), 1)
        link.expiresAt = nil
        XCTAssertEqual(GroupInvites.expiryChoice(link, now: now), 0)
        XCTAssertEqual(GroupInvites.expiryChoices.map(\.label), ["1 day", "7 days", "30 days", "Never"])
        XCTAssertEqual(GroupInvites.maxJoinChoices.map(GroupInvites.maxJoinLabel), ["No limit", "Up to 10", "Up to 25", "Up to 50", "Up to 100"])
    }

    func testProblemsUseTheWebWording() {
        XCTAssertEqual(GroupInvites.problem(CoreError("410: group_link_expired")), "This invite link has expired. Ask an admin of the group for a new one.")
        XCTAssertEqual(GroupInvites.problem(CoreError("404: group_link_unavailable")),
                       "This invite link doesn\u{2019}t work anymore. It was reset or turned off by an admin. Ask them for a new one.")
        XCTAssertEqual(GroupInvites.problem(CoreError("409: gone")), GroupInvites.problem(CoreError("404: group_link_unavailable")))
        XCTAssertEqual(GroupInvites.problem(CoreError("409: group_link_full")),
                       "This invite link has reached its limit of people who can join. Ask an admin for a new one.")
        XCTAssertEqual(GroupInvites.problem(CoreError("409: group_full")), "Group is full (20/20). Ask an admin to make room.")
        XCTAssertEqual(GroupInvites.problem(CoreError("409: declined")), "An admin of the group declined your request to join.")
        XCTAssertEqual(GroupInvites.problem(CoreError("403: removed_from_group")),
                       "An admin removed you from this group, so the link can\u{2019}t add you again.")
        XCTAssertEqual(GroupInvites.problem(CoreError("409: refused")), "This invite link couldn\u{2019}t be checked. Ask an admin of the group for a new one.")
        XCTAssertEqual(GroupInvites.problem(CoreError("429: group_join_rate_limited")), "Too many people are joining right now. Try again in a few minutes.")
        XCTAssertNil(GroupInvites.problem(CoreError("network_error")))
        // "gone" only as a word.
        XCTAssertNil(GroupInvites.problem(message: "foregone"))
    }

    func testJoinedLineNamesTheJoiner() {
        let name: (String) -> String = { $0 == "anna" ? "Someone 49df" : "Lena" }
        let event = GroupEvent(type: .joined, name: "Anna", via: "link")
        XCTAssertEqual(GroupChats.systemText(event, authorId: "me", name: name), "You joined via invite link")
        XCTAssertEqual(GroupChats.systemText(event, authorId: "anna", name: name), "Anna joined via invite link")
        XCTAssertEqual(GroupChats.systemText(event, authorId: "lena", connected: { $0 == "lena" }, name: name), "Lena joined via invite link")
        XCTAssertEqual(GroupChats.systemText(GroupEvent(type: .joined, via: "link"), authorId: "anna", name: name), "Someone 49df joined via invite link")
    }

    func testDemoMakesLimitsResetsAndTurnsOffALinkAndJoinsTheSampleGroup() throws {
        var s = DemoState(fixtures: try SocialHubKitTests.fixtures())
        // A whole-millisecond instant: the link's expiry is stored with millisecond precision, so
        // the default 30 days read back as exactly 30 days (a fractional now shaved a day off).
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let id = try s.createGroup(name: "Board games", personIds: ["lena"])
        XCTAssertNil(try s.groupLink(id))
        let first = try s.createGroupLink(id, now: now)
        XCTAssertEqual(first.version, 1)
        XCTAssertEqual(GroupInvites.expiryText(first.expiresAt, now: now), "Expires in 30 days", "30 days by default")
        XCTAssertEqual(try s.createGroupLink(id, now: now).token, first.token)
        XCTAssertEqual(try s.updateGroupLink(id, maxJoins: 10, now: now).maxJoins, 10)
        XCTAssertNil(try s.updateGroupLink(id, expiresInDays: 0, now: now).expiresAt)
        let reset = try s.createGroupLink(id, reset: true, now: now)
        XCTAssertNotEqual(reset.token, first.token)
        XCTAssertEqual(reset.version, 2)
        XCTAssertEqual(reset.maxJoins, 10)
        // Your own group's link opens the group.
        XCTAssertTrue(try s.inspectGroupLink(reset.invite).member)
        try s.revokeGroupLink(id)
        XCTAssertNil(try s.groupLink(id))

        // An expired own link says so.
        var expired = try s.createGroupLink(id, expiresInDays: 1, now: now)
        expired = try s.updateGroupLink(id, expiresInDays: 1, now: now.addingTimeInterval(-3 * 86_400))
        XCTAssertThrowsError(try s.inspectGroupLink(expired.invite, now: now)) { XCTAssertEqual(CoreErrors.code($0), "group_link_expired") }

        // A link from elsewhere joins the sample group with the joined line.
        let invite = GroupInvite(token: token, key: key)
        let preview = try s.inspectGroupLink(invite)
        XCTAssertEqual(preview.name, "Climbing crew")
        XCTAssertFalse(preview.member)
        let joined = try s.joinGroupLink(invite)
        let chat = try XCTUnwrap(s.conversations.first { $0.id == joined })
        XCTAssertEqual(chat.messages.last?.system?.type, .joined)
        XCTAssertTrue(try s.inspectGroupLink(invite).member)
        XCTAssertEqual(try s.joinGroupLink(invite), joined)
        // Members can't change the sample group's link.
        XCTAssertThrowsError(try s.createGroupLink(joined)) { XCTAssertEqual(CoreErrors.code($0), "admin_required") }
    }

    // Approval by default, the waiting reasons and the cap (owner, 5 Dec 2026).

    func testApprovalIsTheDefaultAndOldLinksDecodeWithIt() throws {
        let old = #"{"token":"t","key":"k","version":1,"joins":0,"active":true}"#.data(using: .utf8)!
        XCTAssertTrue(try JSONDecoder().decode(GroupInviteLink.self, from: old).approval)
        XCTAssertEqual(GroupInviteLink(JSONValue.object(["token": .string("t"), "key": .string("k"), "approval": .bool(false)]))?.approval, false)
        XCTAssertEqual(GroupInvites.approvalChoices.map(\.1), ["Approve each person who joins", "Anyone with the link can join"])
    }

    func testWaitingTexts() {
        XCTAssertEqual(GroupInvites.waitingText(.approval), "Asked to join. Waiting for an admin to accept you\u{2026} You can leave this open.")
        XCTAssertEqual(GroupInvites.waitingText(.room), "Accepted. Group is full (20/20), so you\u{2019}re added as soon as there\u{2019}s room.")
        XCTAssertEqual(GroupInvites.waitingText(.device), GroupInvites.waiting)
        let full = GroupInvitePreview(chatId: "c", name: "G", members: 20, full: true)
        XCTAssertEqual(GroupInvites.joinFull(full), "Group is full (20/20). Ask an admin to make room.")
        XCTAssertEqual(GroupInvites.linkFull(20), "Group is full (20/20). The link admits no one until there\u{2019}s room; requests wait.")
    }

    func testDemoRequestsAcceptDeclineAndOpenJoining() throws {
        var s = DemoState(fixtures: try SocialHubKitTests.fixtures())
        let id = try s.createGroup(name: "Garden club", personIds: [])
        let link = try s.createGroupLink(id)
        XCTAssertTrue(link.approval)
        XCTAssertTrue(s.demoAskToJoin(id))
        var request = try XCTUnwrap(s.conversations.first { $0.id == id }?.group?.joinRequests?.first)
        try s.approveJoin(id, request: request.id)
        var chat = try XCTUnwrap(s.conversations.first { $0.id == id })
        XCTAssertEqual(chat.personIds, [request.personId])
        XCTAssertEqual(chat.group?.joinRequests, [])
        XCTAssertEqual(chat.messages.last(where: { $0.system != nil })?.system?.type, .joined)
        // The demo's guest then says hello (GroupProfiles), so the profile opens from a real message.
        XCTAssertEqual(chat.messages.last?.text, request.personId == GroupProfiles.demoGuestId ? GroupProfiles.demoGuestHello : "")
        // Decline: nobody is added.
        XCTAssertTrue(s.demoAskToJoin(id))
        request = try XCTUnwrap(s.conversations.first { $0.id == id }?.group?.joinRequests?.first)
        try s.declineJoin(id, request: request.id)
        chat = try XCTUnwrap(s.conversations.first { $0.id == id })
        XCTAssertEqual(chat.personIds.count, 1)
        // "Anyone with the link can join": added without a request.
        _ = try s.updateGroupLink(id, approval: false)
        XCTAssertTrue(s.demoAskToJoin(id))
        chat = try XCTUnwrap(s.conversations.first { $0.id == id })
        XCTAssertEqual(chat.personIds.count, 2)
        XCTAssertEqual(chat.group?.joinRequests ?? [], [])
    }

    func testAFullDemoLinkSaysSo() throws {
        var s = DemoState(fixtures: try SocialHubKitTests.fixtures())
        let token = "Kq3v8TzR1nWm0YpXa5cHf7Ld2Sg9Bj4Ue6Ni1OoFULL"
        let preview = try s.inspectGroupLink(GroupInvite(token: token, key: token))
        XCTAssertTrue(preview.full)
        XCTAssertEqual(preview.members, 20)
        XCTAssertThrowsError(try s.joinGroupLink(GroupInvite(token: token, key: token))) {
            XCTAssertEqual(CoreErrors.code($0), "group_full")
        }
    }
}

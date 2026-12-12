// The one request stack at the top of People (docs/specs/message-requests.md "One request stack"):
// message requests and "says you've met" share one stack, "1 of N" under the card, where and when
// for a meet request, and the Block/Report follow-up wording after a decline.
// They run only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/components/people-requests.spec.ts, frontend/tests/flows/invite-links.spec.ts
import XCTest
@testable import SocialHubKit

final class PeopleRequestStackTests: XCTestCase {
    private let jonas = MessageRequest(id: "m1", text: "Hi!", person: .init(id: "j1", username: "jonas", name: "Jonas", city: "Berlin"))
    private let amina = PendingRequest(id: "r1", personId: "acct:a1", name: "Amina", via: "qr", place: "Mauerpark flea market",
                                       sentAt: Date(timeIntervalSince1970: 1_000_000 - 2 * 86_400))

    func testMessageRequestsFirstThenMeet() {
        let items = PeopleRequestStack.items(messages: [jonas], meet: [amina])
        XCTAssertEqual(items.map(\.kind), [.message, .meet])
        XCTAssertEqual(items.map(\.id), ["message:m1", "meet:r1"])
        XCTAssertTrue(PeopleRequestStack.items(messages: [], meet: []).isEmpty)
    }

    func testPositionOnlyWithMoreThanOne() {
        XCTAssertNil(PeopleRequestStack.position(count: 0))
        XCTAssertNil(PeopleRequestStack.position(count: 1))
        XCTAssertEqual(PeopleRequestStack.position(count: 3), "1 of 3")
        XCTAssertEqual(PeopleRequestStack.positionLabel(count: 3), "Request 1 of 3")
        XCTAssertEqual(PeopleRequestStack.label, "Requests")
    }

    func testEachCardNamesItsKind() {
        XCTAssertEqual(PeopleRequestStack.title(.message), "Wants to message you")
        XCTAssertEqual(PeopleRequestStack.title(.meet), "Says you’ve met")
    }

    func testWhereAndWhen() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let text = PeopleRequestStack.metWhereWhen(amina, now: now)
        XCTAssertEqual(text?.hasPrefix("Met at Mauerpark flea market · "), true)
        XCTAssertNil(PeopleRequestStack.metWhereWhen(PendingRequest(id: "r2", personId: "acct:a2", name: "Sam")))
        XCTAssertEqual(PeopleRequestStack.metWhereWhen(PendingRequest(id: "r3", personId: "x", name: "S", place: "Park")), "Met at Park")
    }

    func testFollowUpAfterDecline() {
        XCTAssertEqual(PeopleRequestStack.followUp(.message(jonas)), "Declined Jonas. You can undo this in Settings. Also block or report them?")
        XCTAssertEqual(PeopleRequestStack.followUp(.meet(amina)), "Rejected Amina. You can undo this in Settings. Also block or report them?")
        XCTAssertEqual(PeopleRequestStack.followUpLabel("Amina"), "Block or report Amina")
        XCTAssertEqual(PeopleRequestStack.optionsLabel("Amina"), "More options for Amina")
    }

    func testDemoMeetRequestsSayWhere() throws {
        let people = try SocialHubKitTests.fixtures().people
        let pending = DemoRequests.pending(people: people, dismissed: [])
        XCTAssertFalse(pending.isEmpty)
        XCTAssertTrue(pending.allSatisfy { $0.place != nil && $0.sentAt != nil })
    }
}

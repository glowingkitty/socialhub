// A project's place: hand-picked space, space taken from the description (removal sticks),
// typed text, the body fields it writes, and the space page's on-device list (PA-34).
import XCTest
@testable import SocialHubKit

final class ProjectPlaceTests: XCTestCase {
    let xhain = ChatMention(kind: .space, id: "xhain", name: "xHain hack+makespace", area: "Berlin")
    let cbase = ChatMention(kind: .space, id: "cbase", name: "c-base", area: "Berlin")
    let event = ChatMention(kind: .event, id: "ev1", name: "Hack night")
    let hackathon = ChatMention(kind: .event, id: "hack", name: "Winter hackathon", startsAt: "2026-12-27T10:00:00+01:00")

    func testFirstSpaceInTheDescriptionBecomesThePlace() {
        var place = ProjectPlace()
        place.follow([xhain, cbase])
        XCTAssertEqual(place.space?.id, "xhain")
        XCTAssertFalse(place.byHand)
        XCTAssertEqual(place.body().space, ProjectSpace(id: "xhain", name: "xHain hack+makespace"))
        XCTAssertNil(place.body().event)
        place.follow([])
        XCTAssertNil(place.space, "a suggestion goes when its mention leaves the text")
    }

    func testAnEventComesBeforeASpace() {
        var place = ProjectPlace()
        place.follow([xhain, hackathon])
        XCTAssertEqual(place.event?.id, "hack")
        XCTAssertEqual(place.body().event, ProjectSpace(id: "hack", name: "Winter hackathon"))
        XCTAssertNil(place.body().space)
        place.remove()
        place.follow([xhain, hackathon])
        XCTAssertEqual(place.space?.id, "xhain", "the removed event stays removed; the space is next")
        let saved = ProjectBody(title: "Ball pit", text: "", event: ProjectSpace(id: "hack"), mentions: [ProjectMention(hackathon), ProjectMention(xhain)])
        let edited = ProjectPlace(body: saved)
        XCTAssertEqual(edited.event?.startsAt, hackathon.startsAt)
        XCTAssertTrue(edited.dismissed.contains(xhain.key))
    }

    func testAPrivateEventIsNamedOnlyByDevicesThatCanOpenIt() {
        var place = ProjectPlace()
        place.pick(hackathon)
        XCTAssertEqual(place.body(privateEvent: true).event, ProjectSpace(id: "hack"))
        var project = Project(id: "p", title: "Ball pit", description: "", image: "", memberIds: [], spaceId: "", postIds: nil, eventIds: nil, following: nil)
        project.body = ProjectBody(title: "Ball pit", text: "", event: ProjectSpace(id: "hack"))
        XCTAssertNil(ProjectPlace.linked(project), "a reader who can't open the event sees no place")
        XCTAssertEqual(ProjectPlace.linked(project) { $0 == "hack" ? self.hackathon : nil }?.name, "Winter hackathon")
    }

    func testRemovingTheSuggestionSticks() {
        var place = ProjectPlace()
        place.follow([xhain])
        place.remove()
        place.follow([xhain])
        XCTAssertNil(place.space)
        place.follow([xhain, cbase])
        XCTAssertEqual(place.space?.id, "cbase", "another space named later is still suggested")
    }

    func testAHandPickedPlaceWins() {
        var place = ProjectPlace()
        place.pick(cbase)
        place.follow([xhain])
        XCTAssertEqual(place.space?.id, "cbase")
        place.pickText("Garage behind the bakery")
        place.follow([xhain])
        XCTAssertNil(place.space)
        XCTAssertEqual(place.body().location, "Garage behind the bakery")
        place.remove()
        XCTAssertTrue(place.isEmpty)
    }

    func testEditingKeepsWhatWasSavedAndARemovedSpaceStaysRemoved() {
        let mentions = [ProjectMention(xhain)]
        let saved = ProjectBody(title: "Ball pit", text: "at @xHain hack+makespace", mentions: mentions)
        var place = ProjectPlace(body: saved)
        place.follow([xhain])
        XCTAssertNil(place.space, "saved without a place although the text names the space")

        let linked = ProjectBody(title: "Ball pit", text: "at @xHain hack+makespace", space: ProjectSpace(id: "xhain"), mentions: mentions)
        place = ProjectPlace(body: linked)
        XCTAssertEqual(place.space?.name, "xHain hack+makespace")
        XCTAssertTrue(place.byHand)
    }

    func testBodyEncodesTheSealedShape() throws {
        let body = ProjectBody(title: "Ball pit", text: "at @xHain hack+makespace", space: ProjectSpace(id: "xhain", name: "xHain hack+makespace"),
                               mentions: [ProjectMention(ChatMention(kind: .event, id: "ev1", name: "Hack night", startsAt: "2026-12-27T19:00:00+01:00"))])
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any]
        XCTAssertEqual((json?["space"] as? [String: String])?["id"], "xhain")
        let mention = (json?["mentions"] as? [[String: String]])?.first
        XCTAssertEqual(mention?["starts_at"], "2026-12-27T19:00:00+01:00")
        XCTAssertEqual(try JSONDecoder().decode(ProjectBody.self, from: JSONEncoder().encode(body)), body)
    }

    func testSpacePageListsOnlyProjectsLinkedHere() {
        func project(_ id: String, space: String?) -> Project {
            var p = Project(id: id, title: id, description: "", image: "", memberIds: [], spaceId: "", postIds: nil, eventIds: nil, following: nil)
            p.body = ProjectBody(title: id, text: "", space: space.map { ProjectSpace(id: $0) })
            return p
        }
        let listed = [project("public", space: "xhain")]
        let known = [project("met", space: "xhain"), project("elsewhere", space: "cbase"), project("none", space: nil), project("public", space: "xhain")]
        XCTAssertEqual(ProjectsAtSpace.list(spaceId: "xhain", listed: listed, known: known).map(\.id), ["public", "met"])
        XCTAssertEqual(ProjectsAtSpace.list(spaceId: "nowhere", listed: listed, known: known).map(\.id), [])
        var atEvent = project("hack-project", space: nil)
        atEvent.body?.event = ProjectSpace(id: "hack")
        XCTAssertEqual(ProjectsAt.list(.event, id: "hack", listed: [], known: known + [atEvent]).map(\.id), ["hack-project"])
        XCTAssertEqual(ProjectsAt.list(.space, id: "hack", listed: [], known: [atEvent]).map(\.id), [])
    }
}

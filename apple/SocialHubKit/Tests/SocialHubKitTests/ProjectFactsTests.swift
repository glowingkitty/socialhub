import XCTest
@testable import SocialHubKit

final class ProjectFactsTests: XCTestCase {
    override func setUp() {
        L10n.use(defaults: UserDefaults(suiteName: "ProjectFactsTests-\(UUID().uuidString)")!)
    }

    private func project(members: [String] = [], description: String = "Fixing things together") -> Project {
        Project(id: "p", title: "Repair library", description: description, image: "", memberIds: members, spaceId: "")
    }

    func testEventsOnlyWhereThereAreAny() {
        XCTAssertEqual(ProjectSection.of(events: false), [.posts, .about])
        XCTAssertEqual(ProjectSection.of(events: true), [.posts, .about, .events])
    }

    func testWhoMakesIt() {
        XCTAssertEqual(ProjectFacts.peopleIds(project(members: ["marco", "ellie"])), ["marco", "ellie"])
        var own = project()
        own.own = true
        XCTAssertEqual(ProjectFacts.peopleIds(own), ["me"])
        var other = project()
        XCTAssertEqual(ProjectFacts.peopleIds(other), [])
        other.ownerId = "lena"
        XCTAssertEqual(ProjectFacts.peopleIds(other), ["lena"])
        XCTAssertEqual(ProjectFacts.people([]), "")
        XCTAssertEqual(ProjectFacts.people(["Lena Berg"]), "Lena")
        XCTAssertEqual(ProjectFacts.people(["Lena Berg", "Noah", "Ellie"]), "Lena +2")
    }

    func testTheLineUnderTheTitle() {
        XCTAssertEqual(ProjectFacts.meta(project()), "Fixing things together")
        XCTAssertNil(ProjectFacts.meta(project(description: "")))
        var placed = project()
        placed.body = ProjectBody(title: placed.title, text: placed.description, location: "Kreuzberg")
        XCTAssertEqual(ProjectFacts.detail(placed), "Kreuzberg")
        XCTAssertEqual(ProjectFacts.meta(placed), "Kreuzberg")
    }

    func testWhatVoiceOverSays() {
        var shared = project(members: ["lena"])
        shared.audience = .close
        let spoken = ProjectFacts.spoken(shared, names: ["Lena Berg"])
        XCTAssertEqual(spoken, "View project Repair library, Fixing things together, Lena, \(ItemCopy.badge(.close))")
    }

    func testLinks() {
        let plain = ProjectFacts.link(ItemLink(url: "https://www.example.org/repair"))
        XCTAssertEqual(plain.title, "example.org")
        XCTAssertNil(plain.site)
        let named = ProjectFacts.link(ItemLink(url: "https://example.org/repair", label: "Our notes"))
        XCTAssertEqual(named.title, "Our notes")
        XCTAssertEqual(named.site, "example.org")
    }
}

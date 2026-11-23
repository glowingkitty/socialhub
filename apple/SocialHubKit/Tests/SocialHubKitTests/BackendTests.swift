// The fixture backend writes into the holder's DemoState like the web fixtures backend.
import XCTest
@testable import SocialHubKit

@MainActor
final class BackendTests: XCTestCase {
    final class Holder: DemoStateHolder {
        var state: DemoState
        init(_ state: DemoState) { self.state = state }
    }

    func testFixtureBackendSavesRemovesAndPublishes() throws {
        let holder = Holder(DemoState(fixtures: try SocialHubKitTests.fixtures()))
        let backend = FixtureBackend(holder: holder, makeId: { "post-1" })
        XCTAssertEqual(backend.mode, .fixtures)
        var draft = ContactDraft()
        draft.name = "Robin"
        let saved = try backend.contacts.save(draft, id: nil)
        XCTAssertEqual(holder.state.contacts.map(\.id), [saved.id])
        XCTAssertEqual(try backend.contacts.remove(saved.id)?.name, "Robin")
        XCTAssertTrue(holder.state.contacts.isEmpty)
        let post = try backend.posts.publish(NewPost(text: "  Hello  ", audience: "met"))
        XCTAssertEqual(post.text, "Hello")
        XCTAssertEqual(holder.state.posts.first?.id, "post-1")
        XCTAssertThrowsError(try backend.posts.publish(NewPost(text: "  ", audience: "met")))
    }
}

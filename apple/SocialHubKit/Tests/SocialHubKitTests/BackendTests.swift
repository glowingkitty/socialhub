// The fixture backend writes into the holder's DemoState like the web fixtures backend.
import XCTest
@testable import SocialHubKit

@MainActor
final class BackendTests: XCTestCase {
    final class Holder: DemoStateHolder {
        var state: DemoState
        init(_ state: DemoState) { self.state = state }
    }

    func testFixtureBackendSavesRemovesAndPublishes() async throws {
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

    func testFixtureBackendPersistsMediaOnlyPostMetadataAndResetRestoresFixtures() async throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: location) }
        let repository = LocalFixtureRepository(fixtures: fixtures, directory: location)
        let holder = Holder(repository.loadState())
        let backend = FixtureBackend(holder: holder, makeId: { "attachment-only" })
        let attachment = PostAttachment(fileExtension: "mp4", width: 120, height: 80, duration: 0.75)
        let post = try backend.posts.publish(NewPost(text: "", audience: "close", attachments: [attachment]))
        XCTAssertTrue(post.text.isEmpty)
        XCTAssertEqual(post.attachments, [attachment])
        XCTAssertEqual(post.audience, "close")
        XCTAssertNotNil(post.createdAt)
        try repository.save(holder.state)
        XCTAssertEqual(repository.loadState().posts.first?.attachments, [attachment])
        try repository.reset()
        XCTAssertFalse(repository.loadState().posts.contains { $0.id == post.id })
    }
}

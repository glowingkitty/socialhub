// The About me story (AboutStory.swift): the prompt catalog matches the web's JSON, one order
// split into the public list and the anchored private list and merged back, moves and drag drop
// positions, the public change and the server and directory shapes.
//
// Web counterparts: frontend/src/lib/about-story.ts, frontend/tests/flows/about-story.spec.ts,
// frontend/tests/real/about-story.spec.ts
import XCTest
@testable import SocialHubKit

final class AboutStoryTests: XCTestCase {
    private func prompt(_ id: String, _ prompt: String, _ visibility: StoryVisibility) -> StoryItem {
        StoryItem(id: id, visibility: visibility, content: .prompt(prompt: prompt, answer: "answer \(id)"))
    }

    func testThePromptCatalogMatchesTheWebJSON() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("frontend/src/lib/story-prompts.json")
        let json = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
        let web = (json["prompts"].array ?? []).map { "\($0["id"].string ?? "")=\($0["text"].string ?? "")" }
        XCTAssertEqual(AboutStory.prompts.map { "\($0.id)=\($0.text)" }, web)
        XCTAssertEqual(AboutStory.prompts.count, 36)
        XCTAssertEqual(Set(AboutStory.prompts.map(\.id)).count, 36)
    }

    func testOneOrderSplitsIntoAPublicListAndAnchoredPrivateItemsAndMergesBack() {
        let items = [
            prompt("aaaa", "happiest_when", .met),
            prompt("bbbb", "ask_me_about", .everyone),
            StoryItem(id: "cccc", visibility: .met, content: .project("0b7c5a1e-3f0e-4c35-9a53-6d1d7bd0f1aa")),
            StoryItem(id: "dddd", visibility: .met, content: .photos(["p1", "p2"])),
            prompt("eeee", "proud_of", .everyone),
            prompt("ffff", "small_joy", .met),
        ]
        let split = AboutStory.split(items)
        XCTAssertEqual(split.public.map { $0["id"].string }, ["bbbb", "eeee"])
        XCTAssertEqual(split.public[0], ["id": "bbbb", "kind": "prompt", "prompt": "ask_me_about", "answer": "answer bbbb"])
        XCTAssertEqual(split.private.map { $0["after"].string }, [nil, "bbbb", "bbbb", "eeee"])
        XCTAssertEqual(split.private[2]["posts"], ["p1", "p2"])
        XCTAssertEqual(AboutStory.merge(public: .array(split.public), private: .array(split.private)), items)
        // Strangers: the public items only, in order.
        XCTAssertEqual(AboutStory.merge(public: .array(split.public), private: nil).map(\.id), ["bbbb", "eeee"])
        // A private item whose anchor is gone goes to the end; unknown shapes are skipped.
        let stale: JSONValue = [["id": "zzzz", "kind": "prompt", "prompt": "proud_of", "answer": "x", "after": "gone"],
                                ["id": "yyyy", "kind": "video"],
                                ["id": "xxxx", "kind": "prompt", "prompt": "not_a_prompt", "answer": "x"]]
        XCTAssertEqual(AboutStory.merge(public: .array(split.public), private: stale).map(\.id), ["bbbb", "eeee", "zzzz"])
    }

    func testMovesAndDragDropPositions() {
        let items = ["a", "b", "c", "d"].map { prompt($0 + "aaa", "proud_of", .met) }
        XCTAssertEqual(AboutStory.move(items, from: 3, to: 0).map(\.id), ["daaa", "aaaa", "baaa", "caaa"])
        XCTAssertEqual(AboutStory.move(items, from: 0, to: 9), items)
        // Rows 100 apart: dragging row 3 up by 210 lands above row 1.
        let mids: [Double] = [50, 150, 250, 350]
        XCTAssertEqual(AboutStory.dropIndex(mids: mids, from: 3, offset: -210), 1)
        XCTAssertEqual(AboutStory.dropIndex(mids: mids, from: 0, offset: 120), 1)
        XCTAssertEqual(AboutStory.dropIndex(mids: mids, from: 1, offset: 0), 1)
    }

    func testThePublicChangeAndTheServerShapes() throws {
        let item = prompt("abcd", "ask_me_about", .everyone)
        let change = PublicProfileChange.story(AboutStory.split([item]).public)
        XCTAssertEqual(change.args, ["story": [["id": "abcd", "kind": "prompt", "prompt": "ask_me_about", "answer": "answer abcd"]]])
        let own = OwnPublicProfile(["name": "Ari", "story": [["id": "abcd", "kind": "prompt", "prompt": "ask_me_about", "answer": "answer abcd"]]])
        XCTAssertEqual(own.story, [item])
        let person = try JSONDecoder().decode(DirectoryPerson.self, from: Data("""
            {"id":"a1","username":"ari","name":"Ari","message_requests":true,
             "story":[{"id":"abcd","kind":"project","project":"0b7c5a1e-3f0e-4c35-9a53-6d1d7bd0f1aa"}]}
            """.utf8))
        XCTAssertEqual(person.story?.first?.content, .project("0b7c5a1e-3f0e-4c35-9a53-6d1d7bd0f1aa"))
        // The private profile keeps everything else; an empty story clears the field.
        let shared: JSONValue = ["note": "hi"]
        XCTAssertEqual(AboutStory.withStory(shared, []), ["note": "hi", "story": .null])
        // Items round-trip through Codable with their visibility (the saved demo state).
        let decoded = try JSONDecoder().decode([StoryItem].self, from: JSONEncoder().encode([item]))
        XCTAssertEqual(decoded, [item])
    }

    @MainActor
    func testSavingWritesOnlyTheListThatChanged() async throws {
        var shared: JSONValue = ["note": "hi"]
        var publicChanges: [PublicProfileChange] = []
        let store = OwnProfileStore(
            shared: { shared },
            setShared: { next in shared = next; return next },
            setPrivateName: { _ in },
            publicFields: { OwnPublicProfile() },
            setPublic: { change in publicChanges.append(change); return OwnPublicProfile(change.applied(to: [:])) })
        let first = [prompt("aaaa", "happiest_when", .met)]
        _ = try await OwnStoryStore.save(store, next: first, before: [])
        XCTAssertTrue(publicChanges.isEmpty)
        XCTAssertEqual(shared["story"][0]["id"], "aaaa")
        XCTAssertEqual(shared["note"], "hi")
        let second = first + [prompt("bbbb", "ask_me_about", .everyone)]
        _ = try await OwnStoryStore.save(store, next: second, before: first)
        XCTAssertEqual(publicChanges.count, 1)
        XCTAssertEqual(publicChanges[0].args["story"]?[0]["id"], "bbbb")
    }
}

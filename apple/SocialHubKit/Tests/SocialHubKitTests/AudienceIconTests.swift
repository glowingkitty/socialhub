// One audience icon language and the name each audience sees (owner request, 29 Nov 2026; web
// AudienceIcon.tsx, display-name.ts, tests/flows/posts-sharing.spec.ts and post-names.spec.ts).
import XCTest
@testable import SocialHubKit

final class AudienceIconTests: XCTestCase {
    func testOneIconPerAudienceEverywhere() {
        // GLOBE = Public / Everyone · PEOPLE = Met · STAR = Close friends (web AUDIENCE_ICON).
        XCTAssertEqual(AudienceKind.allCases.map(\.glyph), ["globe", "people", "star"])
        XCTAssertFalse(AudienceKind.allCases.map(\.glyph).contains("heart"), "the heart is for likes only")
        // The composer picker, the post icon, the change-audience dialog, events and projects
        // all read the same audience values into the same kind.
        XCTAssertEqual(AudienceKind(audience: "met"), .met)
        XCTAssertEqual(AudienceKind(audience: "close"), .close)
        XCTAssertEqual(AudienceKind(audience: "public"), .public)
        XCTAssertNil(AudienceKind(audience: "invited"))
        XCTAssertEqual(AudienceKind(item: .everyone), .public)
        XCTAssertEqual(AudienceKind(item: .met), .met)
        XCTAssertEqual(AudienceKind(item: .close), .close)
        XCTAssertNil(AudienceKind(item: .invited))
        XCTAssertNil(AudienceKind(item: nil))
        // Profiles and filters.
        XCTAssertEqual(AudienceKind(relation: .met), .met)
        XCTAssertEqual(AudienceKind(relation: .closeFriend), .close)
        XCTAssertEqual(AudienceKind(postFilter: .close), .close)
        XCTAssertEqual(AudienceKind(postFilter: .met), .met)
        XCTAssertNil(AudienceKind(postFilter: .all))
        XCTAssertNil(AudienceKind(postFilter: .following))
        XCTAssertEqual(AudienceKind(circleFilter: .close), .close)
        XCTAssertEqual(AudienceKind(circleFilter: .met), .met)
        XCTAssertNil(AudienceKind(circleFilter: .discover))
    }

    func testTheComposerPickerAndThePostIconDrawTheSamePaths() {
        // The composer passes its choice ("met", "close", "public"), the post its audience; both
        // become the same kind and so the same paths (web: identical SVG markup).
        for value in ["met", "close", "public"] {
            let composer = AudienceKind(audience: value)
            let post = AudienceKind(audience: Post(id: "p", authorId: "me", text: "", time: "", audience: value, liked: false, likes: 0, comments: []).audience)
            XCTAssertEqual(composer, post)
            XCTAssertEqual(composer?.paths, post?.paths)
        }
    }

    func testTheWebGlyphPathsParse() {
        XCTAssertEqual(AudienceGlyph.circle(6.5, 6, 2.6), "M3.9 6a2.6 2.6 0 1 0 5.2 0a2.6 2.6 0 1 0 -5.2 0Z")
        for kind in AudienceKind.allCases {
            for data in kind.paths {
                let commands = SVGPath.parse(data)
                XCTAssertGreaterThan(commands.count, 1, "\(kind) \(data)")
                XCTAssertTrue(commands.allSatisfy { command in
                    let points: [SVGPoint]
                    switch command {
                    case .move(let p), .line(let p): points = [p]
                    case .cubic(let a, let b, let c): points = [a, b, c]
                    case .close: points = []
                    }
                    return points.allSatisfy { (-0.5...18.5).contains($0.x) && (-0.5...18.5).contains($0.y) }
                }, "\(kind) stays in the 18×18 view box")
            }
        }
        for data in PostOwnIcons.linkPaths { XCTAssertGreaterThan(SVGPath.parse(data).count, 1) }
    }

    func testOnlyTheAuthorSeesTheAudienceAndLinkIcons() {
        XCTAssertTrue(PostOwnIcons.shows(own: true, sharedLink: false))
        XCTAssertFalse(PostOwnIcons.shows(own: false, sharedLink: false), "others never see a post's audience")
        XCTAssertFalse(PostOwnIcons.shows(own: true, sharedLink: true), "nor does a share-link view")
        XCTAssertTrue(PostOwnIcons.showsLink(audience: "met", sharedByLink: true))
        XCTAssertTrue(PostOwnIcons.showsLink(audience: "close", sharedByLink: true))
        XCTAssertFalse(PostOwnIcons.showsLink(audience: "public", sharedByLink: true))
        XCTAssertFalse(PostOwnIcons.showsLink(audience: "met", sharedByLink: nil))
        XCTAssertEqual(PostOwnIcons.audienceLabel("met"), "People you have met. Change who can see this")
        XCTAssertEqual(PostOwnIcons.audienceLabel("close"), "Close friends. Change who can see this")
        XCTAssertEqual(PostOwnIcons.audienceLabel("public"), "Public: anyone can see it. Change who can see this")
        XCTAssertEqual(PostOwnIcons.audienceLabel("met", canChange: false), "People you have met")
        XCTAssertEqual(PostOwnIcons.linkLabel, "Shared by link. Manage the link")
        XCTAssertEqual(PostOwnIcons.linkHint, "Anyone with the link can read this post")
    }

    func testNamesFollowWhoCanSeeThePost() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        var lena = try XCTUnwrap(fixtures.people.first { $0.id == "lena" })
        lena.privateName = "Lena Brandt"
        let met = Post(id: "a", authorId: "lena", text: "", time: "", audience: "met", liked: false, likes: 0, comments: [])
        let close = Post(id: "b", authorId: "lena", text: "", time: "", audience: "close", liked: false, likes: 0, comments: [])
        let open = Post(id: "c", authorId: "lena", text: "", time: "", audience: "public", liked: false, likes: 0, comments: [])
        XCTAssertEqual(DisplayName.postAuthor(lena, post: met), "Lena Brandt")
        XCTAssertEqual(DisplayName.postAuthor(lena, post: close), "Lena Brandt")
        XCTAssertEqual(DisplayName.postAuthor(lena, post: open), "lena", "strangers never see a private name")
        XCTAssertEqual(DisplayName.postAuthor(lena, post: open, own: true), "Lena Brandt")
        XCTAssertEqual(DisplayName.postAuthor(lena, post: open, sharedLink: true, own: true), "lena")
        XCTAssertEqual(DisplayName.postAuthor(lena, post: met, sharedLink: true), "lena", "a share link shows the username")
        // Without a private name: the shown name (web `privateNameOf`).
        let marco = try XCTUnwrap(fixtures.people.first { $0.id == "marco" })
        XCTAssertEqual(DisplayName.postAuthor(marco, post: met), "Marco")
        // No username: the name.
        XCTAssertEqual(DisplayName.postAuthor(name: "Robin", handle: "", privateName: nil, audience: "public"), "Robin")
        XCTAssertEqual(DisplayName.username("@alex"), "alex")
    }

    func testTheOwnProfileShowsThePrivateNameWithTheUsernameBelow() throws {
        let me = try SocialHubKitTests.fixtures().me
        XCTAssertEqual(DisplayName.privateName(me), "Alex")
        XCTAssertEqual(DisplayName.ownHandleLine(name: "Alex", handle: me.handle), "@alex")
        var named = me
        named.privateName = "Alex Rivera"
        XCTAssertEqual(DisplayName.privateName(named), "Alex Rivera")
        // A guest without a private name: the username is the name, shown once.
        XCTAssertNil(DisplayName.ownHandleLine(name: "mika_42", handle: "mika_42"))
        XCTAssertNil(DisplayName.ownHandleLine(name: "You", handle: ""))
    }
}

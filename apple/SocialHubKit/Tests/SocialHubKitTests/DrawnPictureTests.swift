// The drawings for Lockdown mode (docs/specs/drawn-pictures.md): the web's own file and the web's
// own layers and colours (docs/specs/drawn-pictures.vectors.json), so both apps draw the same.
import XCTest
@testable import SocialHubKit

final class DrawnPictureTests: XCTestCase {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    static let art = try! DrawnArt.decode(Data(contentsOf: root.appendingPathComponent("frontend/src/lib/drawn-pictures/drawings.json")))

    private struct Vector: Decodable { var thing: String?; var background: String?; var person: DrawnPerson?; var layers: [String] }

    func testTheLayersAndColoursAreTheWebs() throws {
        let vectors = try JSONDecoder().decode([Vector].self, from: Data(contentsOf: Self.root.appendingPathComponent("docs/specs/drawn-pictures.vectors.json")))
        XCTAssertGreaterThan(vectors.count, 82)
        for vector in vectors {
            let picture: DrawnPicture = vector.person.map { .person($0) } ?? .thing(vector.thing!, background: vector.background!)
            XCTAssertTrue(Self.art.knows(picture))
            XCTAssertEqual(Self.art.shapes(picture).map { "\($0.fill ?? "-") \($0.stroke ?? "-")" }, vector.layers, Self.art.name(picture))
        }
    }

    func testTheAutomaticDrawingOfAKeyIsTheSharedOne() throws {
        struct Automatic: Decodable { var key: String; var thing: String; var background: String }
        struct File: Decodable { var vectors: [Automatic] }
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: Self.root.appendingPathComponent("docs/specs/generated-avatars-v2.vectors.json")))
        XCTAssertGreaterThan(file.vectors.count, 15)
        for vector in file.vectors {
            let digits = Array(vector.key)
            let key = stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...$0 + 1]), radix: 16)! }
            XCTAssertEqual(Self.art.automatic(key), .thing(vector.thing, background: vector.background), vector.key)
        }
    }

    func testEveryPathIsReadToItsEnd() {
        for thing in Self.art.things.all {
            XCTAssertEqual(Set(thing.backgrounds).count, 5, thing.id)
            XCTAssertNotNil(Self.art.patterns[thing.pattern], thing.pattern)
            for shape in thing.shapes { if let d = shape.d { XCTAssertGreaterThan(SVGPath.parse(d).count, 1, "\(thing.id) \(d)") } }
        }
    }

    func testAPersonIsNeverOfferedByItself() {
        var choice = DrawnPictureChoice(things: Self.art.thingChoices, people: Self.art.peopleChoices)
        XCTAssertEqual(choice.picture, Self.art.thingChoices[0])
        choice.tab = .people
        XCTAssertNil(choice.picture)
        let first = choice.four
        XCTAssertEqual(Set(first).count, 4)
        choice.showOthers()
        XCTAssertTrue(Set(first).isDisjoint(with: choice.four))
        XCTAssertNil(choice.picture)
        choice.choose(choice.four[2])
        XCTAssertNotNil(choice.picture?.person)
        choice.tab = .things
        XCTAssertEqual(choice.picture, Self.art.thingChoices[0])
    }

    func testFourAtATimeGoRound() {
        var choice = DrawnPictureChoice(things: Self.art.thingChoices, people: [])
        var seen = Set<DrawnPicture>()
        for _ in 0..<13 { XCTAssertEqual(choice.four.count, 4); seen.formUnion(choice.four); choice.showOthers() }
        XCTAssertEqual(seen.count, 50)
    }

    func testWhatThisVersionCantDrawIsRefused() {
        XCTAssertFalse(Self.art.knows(.thing("dragon", background: "teal")))
        XCTAssertFalse(Self.art.knows(.thing("owl", background: "gold")))
        var person = Self.art.people.all[0]
        person.cloth = "#ZZZZZZ"
        XCTAssertFalse(Self.art.knows(.person(person)))
        person = Self.art.people.all[0]
        person.extras = ["hat"]
        XCTAssertFalse(Self.art.knows(.person(person)))
    }

    func testTheSealedFormGoesThereAndBack() throws {
        for picture in Self.art.thingChoices + Self.art.peopleChoices {
            XCTAssertEqual(DrawnPicture(json: picture.json), picture)
        }
        XCTAssertNil(DrawnPicture(json: .null))
        XCTAssertNil(DrawnPicture(json: ["thing": "owl"]))
        XCTAssertNil(DrawnPicture(json: ["person": ["style": "curls"]]))
    }

    /// Kept sealed on this device, always equally long; none looks like one.
    func testTheOwnDrawingIsKeptOnThisDevice() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("prefs.plist")
        let store = DrawnPictures(prefs: PrivatePrefs(file: file))
        XCTAssertNil(store.own)
        var lengths = Set<Int>()
        for picture in Self.art.peopleChoices + [Self.art.thingChoices[0]] {
            store.setOwn(picture)
            lengths.insert(PrivatePrefs(file: file).string(forKey: DrawnPictures.key)?.utf8.count ?? 0)
            XCTAssertEqual(DrawnPictures(prefs: PrivatePrefs(file: file)).own, picture)
        }
        store.setOwn(nil)
        lengths.insert(PrivatePrefs(file: file).string(forKey: DrawnPictures.key)?.utf8.count ?? 0)
        XCTAssertEqual(lengths.count, 1)
        XCTAssertNil(DrawnPictures(prefs: PrivatePrefs(file: file)).own)
    }

    func testADrawingReplacesEveryPicture() {
        let status = ProfileImageStatus(["public": ["version": 3, "ai": false], "private": false, "pending": false,
                                         "drawing": ["thing": "owl", "background": "night"], "face_kept": true])
        XCTAssertEqual(status.drawing, .thing("owl", background: "night"))
        XCTAssertTrue(status.faceKept)
        XCTAssertNil(status.shownKind)
        XCTAssertNotEqual(status.shownKey, ProfileImageStatus(["public": ["version": 3, "ai": false]]).shownKey)
    }

    func testTheBandHasTheBoardsGrid() {
        let owl = Self.art.marks(.thing("owl", background: "night"), width: 390, height: 150)
        XCTAssertEqual(owl.prefix(3).map(\.scale), [0.8, 0.8, 1])
        XCTAssertEqual(owl[0], .init(x: -10, y: 26, scale: 0.8))
        let dots = Self.art.marks(Self.art.peopleChoices[0], width: 390, height: 150)
        XCTAssertEqual(dots.prefix(3).map { ($0.scale * 9).rounded() }, [9, 9, 5])
    }
}

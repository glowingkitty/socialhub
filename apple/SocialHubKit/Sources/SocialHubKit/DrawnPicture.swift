// The drawings people in Lockdown mode have instead of a picture (docs/specs/drawn-pictures.md):
// fifty animals and things, and people put together from parts. `drawings.json` is the web's file,
// bundled as it is: the one definition of the art. A choice is a few small words, never an image.
//
// Web counterpart: frontend/src/lib/drawn-pictures/drawn-picture.ts
import Foundation

/// One shape of a drawing in its 100-unit box.
public struct DrawnShape: Decodable, Equatable, Sendable {
    public var d: String?
    public var circle: [Double]?
    public var ellipse: [Double]?
    /// x, y, width, height, corner radius
    public var rect: [Double]?
    /// A colour, or a part's colour: @skin, @hair, @cloth, @wrap, @frame, @brow, @light.
    public var fill: String?
    public var fillOpacity: Double?
    public var stroke: String?
    public var width: Double?
    public var round: Bool?
    public var evenOdd: Bool?
    public var opacity: Double?
    /// degrees, centre x, centre y
    public var turn: [Double]?
}

public struct DrawnPerson: Codable, Hashable, Sendable {
    public var style: String
    /// Missing: no hair (a beard is then dark).
    public var hair: String?
    public var skin: String
    public var background: String
    public var wear: String
    public var cloth: String
    public var wrap: String
    public var frame: String
    public var extras: [String]
}

/// What someone chose: an animal or a thing, or a person.
public enum DrawnPicture: Hashable, Sendable {
    case thing(String, background: String)
    case person(DrawnPerson)

    public var person: DrawnPerson? { if case .person(let person) = self { person } else { nil } }
}

public struct DrawnArt: Decodable, Sendable {
    public struct Tone: Decodable, Sendable { public var plain: String; public var deep: String; public var light: String }
    public struct Colours: Decodable, Sendable { public var background: [String: Tone]; public var skin: [String: String]; public var hair: [String: String] }
    public struct Thing: Decodable, Sendable { public var id: String; public var pattern: String; public var backgrounds: [String]; public var shapes: [DrawnShape] }
    public struct Things: Decodable, Sendable { public var place: [Double]; public var all: [Thing] }
    public struct Style: Decodable, Sendable { public var back: [DrawnShape]; public var front: [DrawnShape]; public var under: [DrawnShape]?; public var drape: [DrawnShape]?; public var ears: Bool? }
    public struct LightBrow: Decodable, Sendable { public var hair: [String]; public var colour: String }
    public struct Rows: Decodable, Sendable { public var style: [String]; public var hair: [String]; public var skin: [String]; public var extras: [String]; public var background: [String] }
    public struct People: Decodable, Sendable {
        public var place: [Double]; public var noHair: String; public var lightBrow: LightBrow
        public var styles: [String: Style]; public var wear: [String: [DrawnShape]]; public var extras: [String: [DrawnShape]]; public var base: [String: [DrawnShape]]
        public var order: [String]; public var pattern: String; public var rows: Rows; public var all: [DrawnPerson]
    }
    public var colours: Colours
    public var patterns: [String: [DrawnShape]]
    public var things: Things
    public var people: People

    public static func decode(_ data: Data) throws -> DrawnArt { try JSONDecoder().decode(DrawnArt.self, from: data) }

    /// The bundled drawings; nil only in a target without the file.
    public static let bundled: DrawnArt? = Bundle.main.url(forResource: "drawings", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? decode($0) }

    public func thing(_ id: String) -> Thing? { things.all.first { $0.id == id } }

    public var thingChoices: [DrawnPicture] { things.all.map { .thing($0.id, background: $0.backgrounds[0]) } }
    public var peopleChoices: [DrawnPicture] { people.all.map { .person($0) } }

    // MARK: Reading a received choice

    private static func isHex(_ text: String) -> Bool {
        text.count == 7 && text.first == "#" && text.dropFirst().allSatisfy { "0123456789abcdef".contains($0) }
    }

    /// Whether this version can draw it; otherwise the automatic picture shows instead.
    public func knows(_ picture: DrawnPicture) -> Bool {
        switch picture {
        case .thing(let id, let background): thing(id) != nil && colours.background[background] != nil
        case .person(let p):
            people.styles[p.style] != nil && colours.skin[p.skin] != nil && colours.background[p.background] != nil && people.wear[p.wear] != nil
                && [p.cloth, p.wrap, p.frame].allSatisfy(Self.isHex) && p.hair.map { colours.hair[$0] != nil } ?? true
                && p.extras.allSatisfy { people.extras[$0] != nil }
        }
    }

    // MARK: Drawing

    public func tone(_ picture: DrawnPicture) -> Tone {
        let id = switch picture { case .thing(_, let background): background; case .person(let person): person.background }
        return colours.background[id] ?? Tone(plain: "#1b7377", deep: "#155f63", light: "#3f979a")
    }

    public func place(_ picture: DrawnPicture) -> [Double] { picture.person == nil ? things.place : people.place }

    /// The shapes back to front, every part's colour filled in.
    public func shapes(_ picture: DrawnPicture) -> [DrawnShape] {
        switch picture {
        case .thing(let id, _): thing(id)?.shapes ?? []
        case .person(let person): layers(person).map { Self.coloured($0, partColours(person)) }
        }
    }

    public func pattern(_ picture: DrawnPicture) -> String {
        if case .thing(let id, _) = picture { thing(id)?.pattern ?? people.pattern } else { people.pattern }
    }

    /// One tile of the band behind the picture, around its own centre.
    public func patternShapes(_ picture: DrawnPicture) -> [DrawnShape] {
        (patterns[pattern(picture)] ?? []).map { Self.coloured($0, ["@light": tone(picture).light]) }
    }

    public struct Mark: Equatable, Sendable { public var x: Double; public var y: Double; public var scale: Double }

    /// Where the tiles sit on a band of this size: dots for people, bigger motifs for the rest.
    public func marks(_ picture: DrawnPicture, width: Double, height: Double) -> [Mark] {
        let dots = pattern(picture) == people.pattern
        let (stepX, stepY, startX, startY, shift) = dots ? (52.0, 44.0, 0.0, 22.0, 26.0) : (88.0, 62.0, -10.0, 26.0, 44.0)
        var out: [Mark] = []
        var row = 0
        while startY + Double(row) * stepY < height + 40 {
            var column = 0
            while startX + Double(column) * stepX < width + 60 {
                let third = dots ? ((column - row) % 3 + 3) % 3 == 2 : (column + (row + 1) / 2) % 3 == 2
                out.append(Mark(x: startX + Double(column) * stepX + (row % 2 == 1 ? shift : 0), y: startY + Double(row) * stepY,
                                scale: dots ? (third ? 5.0 / 9 : 1) : third ? 1 : 0.8))
                column += 1
            }
            row += 1
        }
        return out
    }

    private static func coloured(_ shape: DrawnShape, _ colours: [String: String]) -> DrawnShape {
        var out = shape
        out.fill = shape.fill.map { colours[$0] ?? $0 }
        out.stroke = shape.stroke.map { colours[$0] ?? $0 }
        return out
    }

    private func partColours(_ person: DrawnPerson) -> [String: String] {
        let hair = person.hair.flatMap { colours.hair[$0] } ?? people.noHair
        let brow = person.hair.map(people.lightBrow.hair.contains) == true ? people.lightBrow.colour : hair
        return ["@skin": colours.skin[person.skin] ?? "", "@hair": hair, "@cloth": person.cloth, "@wrap": person.wrap, "@frame": person.frame, "@brow": brow]
    }

    private func layers(_ person: DrawnPerson) -> [DrawnShape] {
        guard let style = people.styles[person.style] else { return [] }
        let on = Set(person.extras)
        return people.order.flatMap { layer -> [DrawnShape] in
            switch layer {
            case "back": return style.back
            case "front": return style.front
            case "drape": return style.drape ?? []
            case "under": return person.hair != nil && !on.contains("beard") ? style.under ?? [] : []
            case "wear": return people.wear[person.wear] ?? []
            case "ears": return style.ears == false ? [] : people.base["ears"] ?? []
            case "mouth": return on.contains("beard") ? [] : people.base[on.contains("moustache") ? "smallMouth" : "mouth"] ?? []
            default:
                if let extra = people.extras[layer] { return on.contains(layer) ? extra : [] }
                return people.base[layer] ?? []
            }
        }
    }

    // MARK: Automatic

    /// The automatic drawing of somebody without a picture, from the public identity key (same rule as the Rust core and the web).
    public func automatic(_ key: [UInt8]) -> DrawnPicture {
        let digest = SHA256Digest.hash(Array("socialhub/generated-avatar/v2\u{0}".utf8) + key)
        let first = (0..<4).reduce(UInt32(0)) { $0 | UInt32(digest[$1]) << UInt32(8 * $1) }
        let n = Int(first % UInt32(things.all.count * 5))
        let thing = things.all[n % things.all.count]
        return .thing(thing.id, background: thing.backgrounds[n / things.all.count])
    }

    // MARK: Words

    private static func word(_ group: String, _ id: String) -> String {
        L10n.string("drawings." + group + id.prefix(1).uppercased() + id.dropFirst(), id)
    }
    public static func styleName(_ id: String) -> String { word("style", id) }
    public static func extraName(_ id: String) -> String { word("extra", id) }
    public static func hairName(_ id: String) -> String { word("hair", id) }
    public static func backgroundName(_ id: String) -> String { word("background", id) }

    /// What VoiceOver says: "An owl at night", "Person with curls and glasses, hair colour: red".
    public func name(_ picture: DrawnPicture) -> String {
        switch picture {
        case .thing(let id, _): return Self.word("thing", id)
        case .person(let person):
            let extras = people.rows.extras.filter(person.extras.contains).map(Self.extraName)
            let features = L10nFormat.list([Self.styleName(person.style)] + extras)
            guard let hair = person.hair, !["scarf", "turban", "bald"].contains(person.style) else { return L10n.Drawings.person(features: features) }
            return L10n.Drawings.personHair(features: features, colour: Self.hairName(hair))
        }
    }
    /// The heading once it is chosen ("You’re the owl") and the button ("Use the owl").
    public static func chosenTitle(_ picture: DrawnPicture) -> String {
        if case .thing(let id, _) = picture { word("chosen", id) } else { L10n.Drawings.personChosen }
    }
    public static func useLabel(_ picture: DrawnPicture) -> String {
        if case .thing(let id, _) = picture { word("use", id) } else { L10n.Drawings.useThis }
    }
}

/// What the picture step shows: two tabs, four drawings at a time. An animal or a thing is offered;
/// a person is only ever the one somebody tapped.
public struct DrawnPictureChoice: Equatable, Sendable {
    public enum Tab: String, CaseIterable, Sendable { case things, people }

    public var tab: Tab
    private var offers: [Tab: [DrawnPicture]]
    private var pages: [Tab: Int] = [:]
    private var chosen: [Tab: DrawnPicture] = [:]

    public init(things: [DrawnPicture], people: [DrawnPicture], saved: DrawnPicture? = nil) {
        offers = [.things: things, .people: people]
        tab = saved?.person == nil ? .things : .people
        chosen[.things] = saved.flatMap { $0.person == nil ? $0 : nil } ?? things.first
        chosen[.people] = saved.flatMap { $0.person == nil ? nil : $0 }
    }

    public var picture: DrawnPicture? { chosen[tab] }
    public var four: [DrawnPicture] {
        guard let list = offers[tab], !list.isEmpty else { return [] }
        return (0..<4).map { list[((pages[tab] ?? 0) * 4 + $0) % list.count] }
    }
    public mutating func showOthers() { pages[tab, default: 0] += 1 }
    public mutating func choose(_ picture: DrawnPicture) { chosen[tab] = picture }
}

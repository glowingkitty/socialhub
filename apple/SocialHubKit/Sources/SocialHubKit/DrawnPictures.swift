// Who is shown as a drawing on this device, in Lockdown mode (docs/specs/drawn-pictures.md): the
// own choice, kept sealed here so it shows at once, and what connections sent end-to-end encrypted.
// A person with a drawing has no picture path; GeneratedAvatarFill (and the Watch) draws it instead.
//
// Web counterparts: frontend/src/lib/drawn-pictures/own.ts, backend/real.ts (refreshPeerImages)
import Foundation
import Observation

extension DrawnPicture {
    /// The sealed form the core hands out; nil for none or anything this version cannot draw.
    public init?(json: JSONValue) {
        let picture: DrawnPicture
        if let thing = json["thing"].string, let background = json["background"].string {
            picture = .thing(thing, background: background)
        } else if json["person"].object != nil, let data = try? JSONEncoder().encode(json["person"]),
                  let person = try? JSONDecoder().decode(DrawnPerson.self, from: data) {
            picture = .person(person)
        } else {
            return nil
        }
        guard DrawnArt.bundled?.knows(picture) ?? true else { return nil }
        self = picture
    }

    public var json: JSONValue {
        switch self {
        case .thing(let id, let background): return ["thing": .string(id), "background": .string(background)]
        case .person(let person):
            let value = (try? JSONEncoder().encode(person)).flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) }
            return ["person": value ?? .null]
        }
    }
}

/// Changed on the main actor only (LiveSession, the views).
@Observable
public final class DrawnPictures: @unchecked Sendable {
    public static let shared = DrawnPictures()
    public static let key = "socialhub-drawn-picture-v1" // i18n-ignore: storage key
    /// The stored value is always equally long.
    static let length = 512

    public private(set) var own: DrawnPicture?
    /// By app person id.
    public private(set) var people: [String: DrawnPicture] = [:]
    @ObservationIgnored private let prefs: PrivatePrefs

    public init(prefs: PrivatePrefs = .shared) {
        self.prefs = prefs
        own = prefs.string(forKey: Self.key).flatMap { try? JSONValue.parse($0) }.flatMap { DrawnPicture(json: $0) }
    }

    public func setOwn(_ picture: DrawnPicture?) {
        if own != picture { own = picture }
        let data = (picture?.json).flatMap { try? JSONEncoder().encode($0) }
        let text = (data.map { String(decoding: $0, as: UTF8.self) } ?? "null").padding(toLength: Self.length, withPad: " ", startingAt: 0)
        if prefs.string(forKey: Self.key) != text { prefs.set(text, forKey: Self.key) }
    }

    public func set(_ picture: DrawnPicture?, for personId: String) {
        if people[personId] != picture { people[personId] = picture }
    }

    /// The drawing `personId` is shown as ("me": the own one).
    public func picture(_ personId: String) -> DrawnPicture? { personId == "me" ? own : people[personId] }

    public func forgetAll() {
        setOwn(nil)
        people = [:]
    }
}

extension LiveSession {
    /// Use a drawing instead of a picture; the core seals it in the private profile.
    public func setDrawnPicture(_ picture: DrawnPicture) async throws {
        let result = try await call("drawn_picture_set", ["choice": picture.json])
        DrawnPictures.shared.setOwn(DrawnPicture(json: result["drawing"]))
        onChange?()
        await refreshOwnProfileImages()
    }

    /// Lockdown mode was switched off: the kept picture shows again, or the face photo step opens.
    public func endDrawnPicture() async {
        DrawnPictures.shared.setOwn(nil)
        onChange?()
        await refreshOwnProfileImages()
    }
}

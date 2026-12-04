// Web counterpart: frontend/src/lib/backend/real.ts (spaces and publicCatalog).
import Foundation

public enum SpaceViews {
    public static func item(_ value: JSONValue) -> SpaceItem? {
        guard let id = value["id"].text, let title = value["title"].text else { return nil }
        return SpaceItem(city: value["city"].string, id: id, title: title, distance: value["city"].string ?? "",
                         rating: "\(value["saves"].int ?? 0) saved", image: "",
                         description: value["description"].string ?? "", category: value["category"].string ?? "",
                         visitors: [], saved: value["saved"].bool == true, address: value["address"].string ?? "",
                         interests: value["interests"].array?.compactMap(\.text), hours: value["hours"].string ?? "",
                         x: 0, y: 0, latitude: value["latitude"].double, longitude: value["longitude"].double,
                         listingSource: ItemViews.decode(value["listing_source"], as: ListingSource.self))
    }
}

extension LiveSession {
    public func catalogSpaces() async throws -> [SpaceItem] {
        let response = try await call("spaces")
        return (response["spaces"].array ?? []).compactMap(SpaceViews.item)
    }

    public func saveSpace(_ id: String, saved: Bool) async throws {
        _ = try await call("space_save", ["id": .string(id), "saved": .bool(saved)])
    }

    public func createSpace(_ title: String, address: String, interests: [String]) async throws {
        _ = try await call("space_create", ["title": .string(title), "address": .string(address),
                                            "interests": .array(interests.map(JSONValue.string))])
    }
}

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
                         listingSource: ItemViews.decode(value["listing_source"], as: ListingSource.self),
                         website: value["website"].text, live: true,
                         meetingPlaces: ItemViews.decode(value["meeting_places"], as: [CommunityPlace].self))
    }

    /// Open directories list thousands of places: ask for the 500 nearest to `near`
    /// (web real.ts spaces.refresh, server `/spaces?lat=&lon=&limit=`).
    public static func publicPath(near: GeoPoint?) -> String {
        guard let near else { return "spaces?limit=500" }
        return String(format: "spaces?limit=500&lat=%.5f&lon=%.5f", near.latitude, near.longitude)
    }
}

extension LiveSession {
    public func catalogSpaces(near: GeoPoint? = nil) async throws -> [SpaceItem] {
        var args: JSONValue = ["limit": .number(500)]
        if let near { args["lat"] = .number(near.latitude); args["lon"] = .number(near.longitude) }
        let response = try await call("spaces", args)
        return (response["spaces"].array ?? []).compactMap(SpaceViews.item)
    }

    public func saveSpace(_ id: String, saved: Bool) async throws {
        _ = try await call("space_save", ["id": .string(id), "saved": .bool(saved)])
    }

    public func createSpace(_ title: String, address: String, interests: [String], meetingPlaces: [String] = [],
                            id: String = UUID().uuidString.lowercased(), city: String = "", category: String = "",
                            hours: String = "", description: String = "") async throws {
        func field(_ value: String) -> JSONValue { .string(value.trimmingCharacters(in: .whitespacesAndNewlines)) }
        _ = try await call("space_create", ["id": .string(id), "title": .string(title), "address": .string(address),
                                            "save_to_account": .bool(true), "city": field(city), "category": field(category),
                                            "hours": field(hours), "description": field(description),
                                            "interests": .array(interests.map(JSONValue.string)),
                                            "meeting_places": .array(meetingPlaces.map { ["address": .string($0)] })])
    }
}

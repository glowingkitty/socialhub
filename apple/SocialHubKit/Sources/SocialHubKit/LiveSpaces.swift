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
                         meetingPlaces: ItemViews.decode(value["meeting_places"], as: [CommunityPlace].self),
                         photos: ItemViews.decode(value["photos"], as: [SpacePhoto].self),
                         own: value["own"].bool, kind: value["kind"].text)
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

    public func writeSpace(_ draft: JSONValue, editing id: String? = nil) async throws -> SpaceItem {
        guard isSignedIn else { throw CoreError.accountRequired }
        let result: JSONValue
        if let id {
            result = try await call("space_update", ["id": .string(id), "space": draft])
        } else {
            var newSpace = draft
            newSpace["save_to_account"] = .bool(true)
            result = try await call("space_create", newSpace)
        }
        guard let space = SpaceViews.item(result["space"]) else { throw CoreError("invalid_space_response") }
        return space
    }
}

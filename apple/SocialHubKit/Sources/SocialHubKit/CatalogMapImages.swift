// The same public raster images as frontend/src/lib/components/GatheringCard.tsx.
import Foundation

public enum CatalogMapImages {
    public static func url(api: URL?, event: EventItem) -> URL? {
        guard event.live == true, event.audience == .everyone,
              event.latitude != nil, event.longitude != nil else { return nil }
        return url(api: api, kind: .event, id: event.id)
    }

    public static func url(api: URL?, space: SpaceItem) -> URL? {
        guard space.live == true, space.latitude != nil, space.longitude != nil else { return nil }
        return url(api: api, kind: .space, id: space.id)
    }

    private static func url(api: URL?, kind: GatheringKind, id: String) -> URL? {
        guard UUID(uuidString: id) != nil else { return nil }
        // The server chooses the public point and always uses the offset area for hidden venues.
        return api?.appendingPathComponent("public")
            .appendingPathComponent("map-images")
            .appendingPathComponent(kind.rawValue)
            .appendingPathComponent(id)
    }
}

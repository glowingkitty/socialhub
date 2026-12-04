// Web counterpart: frontend/src/lib/components/CommunityListingSource.preview.ts.
import SocialHubKit

extension AppModel {
    func applyCommunityListingPreview() {
        let source: JSONValue = ["name": "Community Workshop", "url": "https://example.org/workshop"]
        let event: JSONValue = [
            "id": "preview-community-event", "kind": "event", "body_access": "available", "visibility": "public",
            "listing_source": source,
            "item": ["title": "Community Workshop Event", "text": "An open workshop.",
                     "starts_at": "2030-12-05T14:00:00+01:00", "ends_at": "2030-12-05T17:00:00+01:00",
                     "timezone": "Europe/Berlin", "place": ["address": "Berlin", "lat_e6": 52_520_000, "lon_e6": 13_380_000]],
        ]
        let space: JSONValue = ["id": "preview-community-space", "title": "Community Workshop Space",
                                "address": "Berlin", "city": "Berlin", "latitude": .number(52.52), "longitude": .number(13.38),
                                "listing_source": source]
        state.events = [ItemViews.event(event, ownId: nil, hostPerson: nil, person: ItemPerson.init(id:name:))].compactMap { $0 }
        state.spaces = [SpaceViews.item(space)].compactMap { $0 }
    }
}

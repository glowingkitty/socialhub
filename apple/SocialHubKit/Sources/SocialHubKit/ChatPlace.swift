import Foundation

/// A snapshot of the selected place, passed through the encrypted chat body.
public struct ChatPlace: Codable, Hashable, Sendable {
    public let name: String
    public let category: String?
    public let streetAddress: String?
    public let postcode: String?
    public let city: String?
    public let latitude: Double?
    public let longitude: Double?
    public let osmId: String?

    public init(name: String, category: String? = nil, streetAddress: String? = nil, postcode: String? = nil,
                city: String? = nil, latitude: Double? = nil, longitude: Double? = nil, osmId: String? = nil) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.category = category
        self.streetAddress = streetAddress
        self.postcode = postcode
        self.city = city
        self.latitude = latitude
        self.longitude = longitude
        self.osmId = osmId
    }

    public init(_ place: MeetingPlace) {
        self.init(name: place.name, category: place.category, streetAddress: place.streetAddress ?? place.address,
                  postcode: place.postcode, city: place.city, latitude: place.latitude, longitude: place.longitude,
                  osmId: place.osmId)
    }

    public init?(wire: JSONValue) {
        guard let name = wire["name"].text, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        self.init(name: name, category: wire["category"].text, streetAddress: wire["street_address"].text,
                  postcode: wire["postcode"].text, city: wire["city"].text,
                  latitude: wire["latitude"].double, longitude: wire["longitude"].double, osmId: wire["osm_id"].text)
        if latitude != nil || longitude != nil, point == nil { return nil }
    }

    public var wire: JSONValue {
        var fields: [String: JSONValue] = ["name": .string(name)]
        let labels = ["category": category, "street_address": streetAddress, "postcode": postcode, "city": city, "osm_id": osmId]
        for (key, value) in labels {
            if let value { fields[key] = .string(value) }
        }
        if let latitude, let longitude, point != nil {
            fields["latitude"] = .number(latitude)
            fields["longitude"] = .number(longitude)
        }
        return .object(fields)
    }

    public var locality: String { [postcode, city].compactMap { $0 }.joined(separator: " ") }

    private var point: String? {
        guard let latitude, let longitude, (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        return "\(latitude),\(longitude)"
    }

    private var label: String {
        [name, streetAddress, postcode, city].compactMap { $0 }.joined(separator: ", ")
    }

    public var fallbackText: String {
        guard point != nil, let latitude, let longitude else { return name }
        return "\(name)\nhttps://www.openstreetmap.org/?mlat=\(latitude)&mlon=\(longitude)"
    }

    public var googleMaps: URL? {
        var url = URLComponents(string: "https://www.google.com/maps/search/")
        url?.queryItems = [.init(name: "api", value: "1"), .init(name: "query", value: point ?? label)]
        if point != nil { url?.fragment = name }
        return url?.url
    }

    public var googleMapsApp: URL? {
        var url = URLComponents(string: "comgooglemaps://")
        url?.queryItems = [.init(name: "q", value: point ?? label)]
        if point != nil { url?.fragment = name }
        return url?.url
    }

    public var appleMaps: URL? {
        var url = URLComponents(string: "https://maps.apple.com/")
        url?.queryItems = [.init(name: "q", value: point == nil ? label : name)]
        if let point { url?.queryItems?.append(.init(name: "ll", value: point)) }
        return url?.url
    }

    /// The original Share button wrote a name line followed by an OSM marker link.
    public static func legacy(_ text: String) -> Self? {
        let lines = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.count == 2, !lines[0].trimmingCharacters(in: .whitespaces).isEmpty,
              let url = URLComponents(string: lines[1].trimmingCharacters(in: .whitespaces)),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(), ["openstreetmap.org", "www.openstreetmap.org"].contains(host),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              url.path == "/" || url.path.isEmpty,
              let items = url.queryItems,
              let lat = items.first(where: { $0.name == "mlat" })?.value.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }),
              let lon = items.first(where: { $0.name == "mlon" })?.value.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return Self(name: lines[0], latitude: lat, longitude: lon)
    }
}

public extension Message {
    var chatPlace: ChatPlace? {
        guard details?.deleted != true, sticker == nil, attachment == nil, media?.isEmpty != false else { return nil }
        return details?.place ?? ChatPlace.legacy(text)
    }
}

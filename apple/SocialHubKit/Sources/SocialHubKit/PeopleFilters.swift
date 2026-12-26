// Web counterparts: frontend/src/lib/people-filters.ts, PeoplePage.tsx
import Foundation

public enum PeopleProfileField: String, CaseIterable, Identifiable, Sendable {
    case interests, city, birthYear, gender, languages
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .interests: L10n.Interests.title
        case .city: L10n.People.filterDistance
        case .birthYear: L10n.People.filterAge
        case .gender: L10n.People.filterGender
        case .languages: L10n.People.filterLanguages
        }
    }

    public var setupPrompt: String {
        switch self {
        case .interests: L10n.People.setupInterests
        case .city: L10n.People.setupCity
        case .birthYear: L10n.People.setupBirthYear
        case .gender: L10n.People.setupGender
        case .languages: L10n.People.setupLanguages
        }
    }
}

public enum PeopleGender: String, Codable, Hashable, CaseIterable, Sendable {
    case woman, man, nonBinary, selfDescribe, preferNotToSay

    public var label: String {
        switch self {
        case .woman: L10n.People.setupWoman
        case .man: L10n.People.setupMan
        case .nonBinary: L10n.People.setupNonBinary
        case .selfDescribe: L10n.People.setupSelfDescribe
        case .preferNotToSay: L10n.People.setupPreferNotToSay
        }
    }
}

public struct PeopleFilterProfile: Codable, Hashable, Sendable {
    public struct Gender: Codable, Hashable, Sendable {
        public var kind: PeopleGender
        public var description: String?
        public init(kind: PeopleGender, description: String? = nil) {
            self.kind = kind
            self.description = description
        }
    }

    public var city: String?
    public var birthYear: Int?
    public var gender: Gender?
    public var languages: [String]?

    public init(city: String? = nil, birthYear: Int? = nil, gender: Gender? = nil, languages: [String]? = nil) {
        self.city = city
        self.birthYear = birthYear
        self.gender = gender
        self.languages = languages
    }

    public init(wire: JSONValue) {
        city = wire["city"].text
        birthYear = wire["birthYear"].int
        if let kind = wire["gender"]["kind"].text.flatMap(PeopleGender.init(rawValue:)) {
            gender = Gender(kind: kind, description: wire["gender"]["description"].text)
        }
        languages = wire["languages"].array?.compactMap(\.text)
    }

    public func value(_ field: PeopleProfileField) -> JSONValue {
        switch field {
        case .city: city.map(JSONValue.string) ?? .null
        case .birthYear: birthYear.map { .number(Double($0)) } ?? .null
        case .gender: gender.map { ["kind": .string($0.kind.rawValue), "description": $0.description.map(JSONValue.string) ?? .null] } ?? .null
        case .languages: languages.map { .array($0.map(JSONValue.string)) } ?? .null
        case .interests: .null
        }
    }

    public mutating func copy(_ field: PeopleProfileField, from other: Self) {
        switch field {
        case .city: city = other.city
        case .birthYear: birthYear = other.birthYear
        case .gender: gender = other.gender
        case .languages: languages = other.languages
        case .interests: break
        }
    }

    /// The public fields are visible to everyone. Use the private fields only for people met in person.
    public static func allowed(_ person: Person, met: Bool) -> Self {
        var result = person.filterProfile ?? Self()
        guard met, let profile = person.privateFilterProfile else { return result }
        result.city = profile.city ?? result.city
        result.birthYear = profile.birthYear
        result.gender = profile.gender ?? result.gender
        var seen = Set<String>()
        result.languages = ((result.languages ?? []) + (profile.languages ?? [])).filter { seen.insert(Interests.fold($0)).inserted }
        return result
    }

    public func ready(_ field: PeopleProfileField, grouper: ListGrouper) -> Bool {
        switch field {
        case .city: grouper.knownCity(city) != nil
        case .birthYear: birthYear != nil
        case .gender: gender.map { $0.kind != .preferNotToSay } ?? false
        case .languages: languages?.isEmpty == false
        case .interests: false
        }
    }
}

public enum PeopleMeeting: String, Codable, Hashable, CaseIterable, Sendable {
    case inPerson, online
    public var label: String {
        switch self {
        case .inPerson: L10n.People.filterInPerson
        case .online: L10n.People.filterOnline
        }
    }
}

public enum PeopleSharedGathering: String, Codable, Hashable, CaseIterable, Sendable {
    case communities, events
    public var label: String {
        switch self {
        case .communities: L10n.People.filterCommunities
        case .events: L10n.People.filterEvents
        }
    }
}

public struct PeopleFilters: Codable, Equatable, Sendable {
    public var distance: Int? = nil
    public var minAge: Int? = nil
    public var maxAge: Int? = nil
    public var gender: PeopleGender? = nil
    /// Any of these.
    public var languages: [String] = []
    public var shared: PeopleSharedGathering? = nil
    public var meeting: PeopleMeeting? = nil

    public init() {}

    private enum Older: String, CodingKey { case language }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        distance = try values.decodeIfPresent(Int.self, forKey: .distance)
        minAge = try values.decodeIfPresent(Int.self, forKey: .minAge)
        maxAge = try values.decodeIfPresent(Int.self, forKey: .maxAge)
        gender = try values.decodeIfPresent(PeopleGender.self, forKey: .gender)
        shared = try values.decodeIfPresent(PeopleSharedGathering.self, forKey: .shared)
        meeting = try values.decodeIfPresent(PeopleMeeting.self, forKey: .meeting)
        // Older versions kept one language.
        let older = try decoder.container(keyedBy: Older.self).decodeIfPresent(String.self, forKey: .language)
        languages = try values.decodeIfPresent([String].self, forKey: .languages) ?? older.map { [$0] } ?? []
    }

    /// Today's panel chooses one.
    public var language: String? {
        get { languages.first }
        set { languages = newValue.map { [$0] } ?? [] }
    }

    public static let distances = [5, 25, 50, 100, 250, 500]
    public static var currentYear: Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.component(.year, from: Date())
    }

    public var count: Int {
        [distance != nil, minAge != nil || maxAge != nil, gender != nil, !languages.isEmpty, shared != nil, meeting != nil]
            .filter { $0 }.count
    }

    public func enabled(for profile: PeopleFilterProfile, grouper: ListGrouper) -> Self {
        var result = self
        if !profile.ready(.city, grouper: grouper) { result.distance = nil }
        if !profile.ready(.birthYear, grouper: grouper) { result.minAge = nil; result.maxAge = nil }
        if !profile.ready(.gender, grouper: grouper) { result.gender = nil }
        if !profile.ready(.languages, grouper: grouper) { result.languages = [] }
        return result
    }

    public func matches(profile: PeopleFilterProfile, own: PeopleFilterProfile, grouper: ListGrouper,
                        meeting: PeopleMeeting?, sharedEvent: Bool, sharedCommunity: Bool, year: Int = Self.currentYear) -> Bool {
        if let expected = self.meeting, expected != meeting { return false }
        if shared == .events && !sharedEvent || shared == .communities && !sharedCommunity { return false }
        if let gender, profile.gender?.kind != gender { return false }
        if !languages.isEmpty {
            let wanted = Set(languages.map { Interests.fold($0) })
            guard profile.languages?.contains(where: { wanted.contains(Interests.fold($0)) }) == true else { return false }
        }
        if minAge != nil || maxAge != nil {
            guard let birthYear = profile.birthYear else { return false }
            let age = year - birthYear
            if age < minAge ?? 0 || age > maxAge ?? Int.max { return false }
        }
        if let distance {
            guard let mine = grouper.knownCity(own.city), let theirs = grouper.knownCity(profile.city),
                  Geo.distanceKm(mine, theirs) <= Double(distance) else { return false }
        }
        return true
    }
}

public struct PeopleFilterPreferences: Codable, Equatable, Sendable {
    public var relation: CircleFilter = .all
    public var interests: [String] = []
    public var sort: ListSort = .nearby
    public var filters = PeopleFilters()

    public init() {}

    public static func load(defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: "socialhub.peopleFilters"),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }

    public func save(defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: "socialhub.peopleFilters")
    }
}

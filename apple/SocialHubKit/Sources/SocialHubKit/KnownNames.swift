import Foundation

/// Names of saved spaces and joined events, for on-device summaries and name correction. Kept on
/// this device only, in the sealed private settings (`PrivatePrefs`; `defaults` picks which).
/// Web counterpart: frontend/src/lib/known-names.ts.
public struct KnownNames: Codable, Equatable, Sendable {
    public var spaces: [String]
    public var events: [String]

    public static let max = 50
    private static let key = "knownNames" // i18n-ignore: defaults key

    public init(spaces: [String] = [], events: [String] = []) {
        self.spaces = Self.clean(spaces)
        self.events = Self.clean(events)
    }

    private static func clean(_ names: [String]) -> [String] {
        var seen: Set<String> = []
        return Array(names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(max))
    }

    public static func current(defaults: UserDefaults = .standard) -> KnownNames {
        PrivatePrefs.for(defaults).data(forKey: key).flatMap { try? JSONDecoder().decode(KnownNames.self, from: $0) } ?? KnownNames()
    }

    public func save(defaults: UserDefaults = .standard) {
        guard self != Self.current(defaults: defaults) else { return }
        if let data = try? JSONEncoder().encode(self) { PrivatePrefs.for(defaults).set(data, forKey: Self.key) }
    }

    public static func clear(defaults: UserDefaults = .standard) {
        PrivatePrefs.for(defaults).removeObject(forKey: key)
        defaults.removeObject(forKey: key)
    }
}

// When a guest is asked to keep the people they met (Guest and Plus): once the third person is there,
// then quiet for 30 days after every "Not now". Decided on this device; the server learns nothing.
//
// Web counterpart: frontend/src/lib/keep-safe.ts
import Foundation

public enum KeepSafe {
    public static let from = 3
    public static let quietDays = 30
    /// The time it was last shown, seconds since 1970; no personal data.
    public static let askedKey = "socialhub.keep-safe-asked"

    /// The people someone really met, the latest first. `live`: only accounts, never example people.
    public static func metPeople(_ people: [Person], live: Bool) -> [Person] {
        people.enumerated().filter { $0.element.connected && $0.element.dummy != true && (!live || $0.element.id.hasPrefix(LiveMirror.personPrefix)) }
            .sorted { a, b in
                let first = a.element.connectedAt ?? "", second = b.element.connectedAt ?? ""
                return first == second ? a.offset < b.offset : first > second
            }
            .map(\.element)
    }

    /// Names come from the other device and can arrive later: never "Keep Someone safe".
    public static func nameArrived(_ person: Person) -> Bool {
        let prefix = LiveMirror.personPrefix
        return !person.id.hasPrefix(prefix) || person.name != LiveSession.unnamed(String(person.id.dropFirst(prefix.count)))
    }

    /// `askedAt`: 0 for never. A clock set back doesn't bring it back early.
    public static func due(met: Int, askedAt: Double, now: Date = .now) -> Bool {
        met >= from && (askedAt == 0 || abs(now.timeIntervalSince1970 - askedAt) >= Double(quietDays) * 86_400)
    }

    /// "Lena, Ravi, and Elif": first names only.
    public static func names(_ people: [Person]) -> String {
        people.map { $0.name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? $0.name }
            .formatted(.list(type: .and).locale(L10n.locale))
    }
}

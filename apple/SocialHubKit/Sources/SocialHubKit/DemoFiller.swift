// Demo filler: the generated sample population and the fixture people, posts, events and spaces
// the live app shows, to guests and signed-in accounts alike, so the early app never looks empty
// and people can see how it will look. Filler is never a real connection: the shared circle order
// (`CircleOrder.swift`) puts it last ("Other people"), it never counts as a mutual connection,
// never gets a met or close-friend treatment and never outranks real people.
//
// Live app: every list shows the real data first and the filler after it, in its own trailing
// groups (`trailing`), each card labelled "Dummy". Filler never reaches the server: likes on a
// dummy post stay on this device; comments, share links, RSVPs, saves, reports, connect/follow and
// messages are off with a small hint (`Hint`). Live events and posts are mirrored first and the
// filler appended (`LiveMirror`), so counts and quotas only ever see real data.
//
// This is the one place to remove it: set `enabled = false` and People, Posts, Events, Spaces and
// the profile sections show only real data.
//
// Web counterparts: frontend/src/lib/demo-filler.ts, frontend/src/lib/population.ts,
// frontend/src/lib/population-state.ts
import Foundation

public enum DemoFiller {
    /// Web `DEMO_FILLER`.
    /// Off in the app (owner decision 18 Dec 2026: real accounts, no dummy people or posts); on
    /// only inside the Kit's unit-test process, which still covers the grouping and ordering
    /// code with sample data.
    public static var enabled: Bool = {
        let info = ProcessInfo.processInfo
        return info.environment["XCTestConfigurationFilePath"] != nil
            || info.processName.hasSuffix("PackageTests.xctest") || info.processName.hasSuffix("PackageTests")
    }()

    /// Web `FILLER_HINT`: the note where an action on filler would be.
    public enum Hint {
        public static var post: String { L10n.Shell.fillerPost }
        public static var event: String { L10n.Shell.fillerEvent }
        public static var space: String { L10n.Shell.fillerSpace }
        public static var profile: String { L10n.Shell.fillerProfile }
    }

    /// The generated population's ids ("example-person-1" …).
    static func isPopulationId(_ id: String) -> Bool {
        let prefix = "example-person-"
        guard id.hasPrefix(prefix) else { return false }
        let number = id.dropFirst(prefix.count)
        guard let first = number.first, first != "0" else { return false }
        return number.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// Web `isDemoFiller`: marked with `dummy`, or one of the generated population.
    public static func isDemoFiller(_ person: Person?) -> Bool {
        guard let person else { return false }
        return person.dummy == true || isPopulationId(person.id)
    }

    /// Web `asDemoFiller`: copies marked as filler (the source fixtures stay untouched); empty
    /// once filler is off.
    public static func asDemoFiller(_ people: [Person]) -> [Person] {
        guard enabled else { return [] }
        return people.map { person in
            var copy = person
            copy.dummy = true
            return copy
        }
    }

    /// Web `fillerGroups`: filler groups get their own keys so they never merge with real ones.
    public static func fillerGroups<T>(_ groups: [ListGroup<T>]) -> [ListGroup<T>] {
        groups.map { group in
            var copy = group
            copy.key = "filler:\(group.key)" // i18n-ignore: group id
            return copy
        }
    }

    /// The real items grouped, then the filler grouped the same way after every real group
    /// (web PeoplePage / PostsPage / EventsPage / SpacesPage). `group` gets the items and whether
    /// they are filler (filler dates are relative to the demo's today).
    public static func trailing<T>(_ items: [T], isFiller: (T) -> Bool,
                                   group: ([T], Bool) -> [ListGroup<T>]) -> [ListGroup<T>] {
        let real = items.filter { !isFiller($0) }
        let filler = items.filter(isFiller)
        return group(real, false) + fillerGroups(filler.isEmpty ? [] : group(filler, true))
    }

    /// Live and signed in: the account's items, then the sample items as filler (copies already
    /// on this device keep their local likes), never a sample that came from the core.
    public static func appended<T: Identifiable>(live: [T], samples: [T], kept: [T], isLive: (T) -> Bool) -> [T] where T.ID == String {
        guard enabled else { return live }
        let local = Dictionary(kept.filter { !isLive($0) }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ids = Set(live.map(\.id))
        return live + samples.filter { !isLive($0) && !ids.contains($0.id) }.map { local[$0.id] ?? $0 }
    }
}

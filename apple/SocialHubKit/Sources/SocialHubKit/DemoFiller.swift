// Demo filler: the generated sample population and the fixture people and posts the guest
// preview (and the live app, where posts, events and spaces are not live yet) shows so the early
// app feels alive. Filler is never a real connection: the shared circle order
// (`CircleOrder.swift`) puts it last ("Other people"), it never counts as a mutual connection,
// never gets a met or close-friend treatment and never outranks real people.
//
// This is the one place to remove it: set `enabled = false` and People, Posts and the profile
// sections show only real data.
//
// Web counterparts: frontend/src/lib/demo-filler.ts, frontend/src/lib/population.ts,
// frontend/src/lib/population-state.ts
import Foundation

public enum DemoFiller {
    /// Web `DEMO_FILLER`.
    public static let enabled = true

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
}

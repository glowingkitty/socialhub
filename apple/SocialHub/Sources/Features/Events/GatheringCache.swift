// The Events and Spaces screens' derived lists (filtered, grouped, map places, interest tags),
// kept until one of their inputs changes: the screens' bodies run on every model change and
// on every frame of some animations, and recomputing hundreds of items there stalled them.
//
// Web counterpart: the `useMemo`s of frontend/src/lib/pages/EventsPage.tsx and SpacesPage.tsx
import SwiftUI

/// One screen's last result. Not observable: reading or filling it never invalidates a view.
@MainActor
final class GatheringCache<Key: Equatable, Value> {
    private var last: (key: Key, value: Value)?

    func value(for key: Key, _ make: () -> Value) -> Value {
        if let last, last.key == key { return last.value }
        let value = make()
        last = (key, value)
        return value
    }
}

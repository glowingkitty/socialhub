// Fresh faces on People (docs/specs/people-location.md "Discovery"): the base ranking (distance,
// then shared interests) stays; on this device only, profiles the user has seen several times
// without interacting sink a little inside their section, and 2–3 never-seen profiles from just
// below the top join the top of the new-people list for the visit.
//
// - Only the "new people" sections (`circle-e:*` from CircleOrder) are touched. Sections above them
//   (In town now, "At <event> now") and everything below stay as they are.
// - Stable inside a visit: the order is a pure function of the visit's seed and the impression log
//   as it was when the visit began; the mixed-in profiles are remembered for the visit.
// - Relevance stays: a profile is only pulled from the first `pool` places below the top, and the
//   penalty moves a seen-and-ignored profile at most `step * maxSteps` places down.
// - The impressions never leave the device: the app keeps them in one sealed file (AES-GCM, key
//   in the Keychain, this device only; SealedChatListVault.discovery()), cleared with the account.
//   The record also holds the visit count and the one-time filter tip.
//
// Web counterpart: frontend/src/lib/people-discovery.ts (same cases in
// frontend/tests/unit/people-discovery.spec.ts and PeopleDiscoveryTests.swift).
import Foundation

public enum PeopleDiscovery {
    /// Width of the filter tip: up to 240pt, less on a narrow phone so its right edge stays clear of the
    /// round add button (48pt, 12pt from the edge, plus a gap). The tip starts beside the filter button
    /// (48pt) and a 6pt gap, after the row's left padding.
    public static func tipWidth(rowWidth: Double, wide: Bool, button: Double = 48) -> Double {
        let side: Double = wide ? 24 : 10
        return max(150, min(240, rowWidth - side - button - 6 - 8 - 12 - button - 8))
    }

    public static let staleAfter = 3
    public static let step = 8
    public static let maxSteps = 4
    public static let topWindow = 6
    public static let pool = 30
    public static let impressionWindow = 12
    public static let visitGap: TimeInterval = 30 * 60
    /// The filter tip appears from this visit on: after two visits that showed a list, on the third.
    public static let tipFromVisit = 3
    public static let maxEntries = 500
    public static let maxAge: TimeInterval = 90 * 24 * 3600

    public struct Impression: Codable, Equatable, Sendable {
        /// Visits that showed this person in the top of the new people.
        public var seen: Int
        /// Opened, followed or messaged: never pushed down, never "new".
        public var engaged: Bool
        /// Last visit (seconds since 1970), for pruning.
        public var last: TimeInterval
        public init(seen: Int, engaged: Bool = false, last: TimeInterval = 0) {
            self.seen = seen; self.engaged = engaged; self.last = last
        }
    }
    public typealias Log = [String: Impression]

    public enum Tip: String, Codable, Sendable { case pending, shown, dismissed }

    public struct Record: Codable, Equatable, Sendable {
        public var v = 1
        public var account: String
        public var visits = 0
        public var tip: Tip = .pending
        public var people: Log = [:]
        public init(account: String) { self.account = account }
    }

    /// One visit: its seed, the log as it was when the visit began, and what it mixed in.
    public struct Visit: Equatable, Sendable {
        public var seed: String
        public var lastActive: Date
        public var log: Log
        public var mix: [String] = []
        public var counted = false
        public var recorded = false
        public var tipShown = false
        public init(seed: String, lastActive: Date, log: Log) {
            self.seed = seed; self.lastActive = lastActive; self.log = log
        }
    }

    /// The visit that goes on, or a new one when People was out of sight for `visitGap`.
    public static func visit(at now: Date, previous: Visit?, seed: String, log: Log) -> Visit {
        if var previous, now.timeIntervalSince(previous.lastActive) <= visitGap {
            previous.lastActive = now
            return previous
        }
        return Visit(seed: seed, lastActive: now, log: log)
    }

    public static func isUnseen(_ entry: Impression?) -> Bool { entry.map { !$0.engaged && $0.seen == 0 } ?? true }
    public static func isWornOut(_ entry: Impression?) -> Bool { entry.map { !$0.engaged && $0.seen >= staleAfter } ?? false }
    /// Places down for a profile seen too often without interaction.
    public static func penalty(_ entry: Impression?) -> Int {
        guard let entry, isWornOut(entry) else { return 0 }
        return min(entry.seen - staleAfter + 1, maxSteps) * step
    }

    static let newPeoplePrefix = "circle-e:"
    public static func isNewPeopleGroup(_ key: String) -> Bool { key.hasPrefix(newPeoplePrefix) }

    public struct Freshened<T> {
        public var groups: [ListGroup<T>]
        /// The mixed-in profiles, to remember for the rest of the visit.
        public var mix: [String]
    }

    /// Apply the discovery rules to the arranged groups (`PeopleOrder.groups` output, before any
    /// filler). `mix` is what this visit already mixed in (kept while those people are still listed).
    public static func freshen<T>(_ groups: [ListGroup<T>], personOf: (T) -> Person, log: Log, seed: String,
                                  mix: [String] = []) -> Freshened<T> {
        func idOf(_ item: T) -> String { personOf(item).id }
        func isNew(_ group: ListGroup<T>) -> Bool {
            isNewPeopleGroup(group.key) && group.items.allSatisfy { CircleOrder.relation(personOf($0)) == .other }
        }
        // 1. Seen-enough profiles sink inside their section (stable: ties keep the base order).
        let sunk = groups.map { group -> ListGroup<T> in
            guard isNew(group) else { return group }
            var group = group
            // Spelled out: the one-expression chain is too slow for the type checker in Xcode.
            var ranked: [(index: Int, item: T, at: Int)] = []
            for (index, item) in group.items.enumerated() {
                let at: Int = index + penalty(log[idOf(item)])
                ranked.append((index: index, item: item, at: at))
            }
            ranked.sort { lhs, rhs in lhs.at != rhs.at ? lhs.at < rhs.at : lhs.index < rhs.index }
            group.items = ranked.map { $0.item }
            return group
        }
        guard let firstNew = sunk.firstIndex(where: isNew) else { return Freshened(groups: sunk, mix: []) }
        let flat = sunk.filter(isNew).flatMap(\.items)
        guard flat.count > topWindow else { return Freshened(groups: sunk, mix: []) }

        // 2. Never-seen profiles from just below the top: the ones already mixed in this visit
        //    first, then by the visit's seed.
        let count = 2 + Int(CircleOrder.rank("mix", seed: seed) % 2)
        let listed = Set(flat.map(idOf))
        var chosen = Array(mix.filter { listed.contains($0) && isUnseen(log[$0]) }.prefix(count))
        let candidates = flat.dropFirst(topWindow).prefix(pool).map(idOf)
            .filter { isUnseen(log[$0]) && !chosen.contains($0) }
            .sorted { a, b in
                let ra = CircleOrder.rank(a, seed: seed), rb = CircleOrder.rank(b, seed: seed)
                return ra != rb ? ra < rb : a < b
            }
        for id in candidates where chosen.count < count { chosen.append(id) }
        let top = Set(flat.prefix(topWindow).map(idOf))
        let moving = flat.filter { chosen.contains(idOf($0)) && !top.contains(idOf($0)) }
        guard !moving.isEmpty else { return Freshened(groups: sunk, mix: chosen) }

        // 3. They join the first new-people section at positions 1, 3, 5 (after its best match).
        let gone = Set(moving.map(idOf))
        var arranged: [ListGroup<T>] = []
        for (index, group) in sunk.enumerated() {
            var group = group
            if isNew(group) { group.items.removeAll { gone.contains(idOf($0)) } }
            if index == firstNew {
                for (n, item) in moving.enumerated() { group.items.insert(item, at: min(1 + n * 2, group.items.count)) }
            }
            if !group.items.isEmpty { arranged.append(group) }
        }
        return Freshened(groups: arranged, mix: chosen)
    }

    /// The new people a visit shows first (what counts as seen).
    public static func shownNewPeople<T>(_ groups: [ListGroup<T>], personOf: (T) -> Person) -> [String] {
        Array(groups.filter { isNewPeopleGroup($0.key) }.flatMap(\.items).prefix(impressionWindow).map { personOf($0).id })
    }

    /// One more visit saw these people.
    public static func recordImpressions(_ log: inout Log, ids: [String], now: Date) {
        let stamp = now.timeIntervalSince1970
        for id in ids {
            let entry = log[id] ?? Impression(seen: 0, last: stamp)
            log[id] = Impression(seen: entry.engaged ? entry.seen : entry.seen + 1, engaged: entry.engaged, last: stamp)
        }
        prune(&log, now: now)
    }

    /// The user interacted with this person: they stop being pushed down.
    public static func markEngaged(_ log: inout Log, id: String, now: Date) {
        log[id] = Impression(seen: log[id]?.seen ?? 0, engaged: true, last: now.timeIntervalSince1970)
        prune(&log, now: now)
    }

    /// Old and surplus entries leave (oldest first), so the record stays small.
    public static func prune(_ log: inout Log, now: Date) {
        let stamp = now.timeIntervalSince1970
        for (id, entry) in log where stamp - entry.last > maxAge { log[id] = nil }
        if log.count > maxEntries {
            for id in log.sorted(by: { $0.value.last != $1.value.last ? $0.value.last < $1.value.last : $0.key < $1.key })
                .prefix(log.count - maxEntries).map(\.key) { log[id] = nil }
        }
    }

    /// The one-time tip about the filter button: from the 3rd visit, never again once shown, and
    /// not for someone who already filters.
    public static func tipDue(visits: Int, tip: Tip, filtering: Bool) -> Bool {
        tip == .pending && visits >= tipFromVisit && !filtering
    }
}

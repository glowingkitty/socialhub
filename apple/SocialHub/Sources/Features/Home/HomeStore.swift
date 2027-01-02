// What Home shows now. The last plan is kept sealed on this device, so the first view is there at once and
// offline; a new one replaces it only while nobody is scrolling or about to tap.
//
// Web counterpart: frontend/src/lib/home/state.ts
import Foundation
import SocialHubKit

@MainActor @Observable
final class HomeStore {
    private static let key = "socialhub-home-v1" // i18n-ignore: storage key
    private static let seenKey = "socialhub-home-seen-v1" // i18n-ignore: storage key
    private static let maxSeen = 400
    /// A kept plan older than this is not worth showing first: its words name another part of the day.
    private static let keptFor: TimeInterval = 12 * 3600
    /// After a scroll or touch the page stands still for this long.
    private static let calm: TimeInterval = 1.5

    private struct Kept: Codable {
        var at = Date.distantPast
        var plan: HomePlan?
        var places: [String: HomeSeenPlace] = [:]
    }

    private(set) var plan: HomePlan?
    private(set) var visitor: HomeVisitorPlan?
    private(set) var failed = false
    /// What someone likes, as pictures with their finer topics.
    private(set) var picks: [HomePick] = []

    @ObservationIgnored private var kept = Kept()
    @ObservationIgnored private var seen: [String] = []
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var calmAt = Date.distantPast
    @ObservationIgnored private var moving = false

    func load() {
        guard !loaded else { return }
        loaded = true
        let prefs = PrivatePrefs.shared
        kept = prefs.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } ?? Kept()
        seen = prefs.data(forKey: Self.seenKey).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
        picks = HomePicks.load(prefs)
        if Date().timeIntervalSince(kept.at) < Self.keptFor { plan = kept.plan }
    }

    /// Nothing of the person before stays in memory (sign-out, "Delete account").
    func forget() {
        plan = nil; visitor = nil; failed = false; picks = []
        kept = Kept(); seen = []; loaded = false
    }

    func setPicks(_ chosen: [PictureType], topics: [PictureType: [String]] = [:]) {
        picks = HomePicks.make(chosen, topics: topics)
        HomePicks.save(picks)
    }

    // MARK: Standing still

    /// Scrolling, or a finger on the page.
    func stir(_ now: Bool) {
        moving = now
        calmAt = Date().addingTimeInterval(Self.calm)
    }

    /// How long until the page may change, 0 for now.
    var calmIn: TimeInterval { moving ? Self.calm : max(0, calmAt.timeIntervalSinceNow) }

    // MARK: The plan

    /// Adds what this device remembers to what the app knows.
    func complete(_ input: HomeInput) -> HomeInput {
        var input = input
        input.picks = picks
        input.seen = Set(seen)
        input.history = kept.plan?.history ?? .null
        input.places = HomeInput.note(kept.places, people: input.people.filter { !input.samplePeople.contains($0.id) }, now: input.now)
        return input
    }

    func make(_ input: HomeInput) async {
        let json = input.plan()
        let revision = kept.plan?.history
        do {
            let next = try await Task.detached { try FFICore.home("plan", json).decoded(as: HomePlan.self) }.value // i18n-ignore: op
            // Something was hidden meanwhile: that answer counts, the next round has it.
            guard !Task.isCancelled, loaded, revision == kept.plan?.history else { return }
            failed = false
            if next != kept.plan || input.places != kept.places { keep(Kept(at: input.now, plan: next, places: input.places)) }
            if !next.looksLike(plan) { plan = next }
        } catch {
            failed = true
        }
    }

    func makeVisitor(_ input: HomeInput, people: [Person]) async {
        let json = input.visitor(people: people)
        let made = Task.detached { () throws -> HomeVisitorPlan in
            try FFICore.home("visitor", json).decoded(as: HomeVisitorPlan.self) // i18n-ignore: op
        }
        guard let next = try? await made.value, !Task.isCancelled, loaded else { return }
        if next != visitor { visitor = next }
    }

    private func keep(_ next: Kept) {
        kept = next
        PrivatePrefs.shared.set(try? JSONEncoder().encode(next), forKey: Self.key)
    }

    /// "Not now" (until tomorrow) and "Don't suggest again".
    func hide(_ card: String, forGood: Bool) throws {
        guard var plan = kept.plan else { return }
        plan.history = try FFICore.home("hide", HomeInput.hide(card, forGood: forGood, history: plan.history, now: Date())) // i18n-ignore: op
        keep(Kept(at: kept.at, plan: plan, places: kept.places))
    }

    /// A post was on screen on Home: it isn't suggested there again. Stays on this device.
    func markSeen(_ id: String) {
        guard !seen.contains(id) else { return }
        seen = (seen + [id]).suffix(Self.maxSeen)
        PrivatePrefs.shared.set(try? JSONEncoder().encode(seen), forKey: Self.seenKey)
    }
}

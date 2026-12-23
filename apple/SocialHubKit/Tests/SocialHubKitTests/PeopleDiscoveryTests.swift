// Fresh faces on People and the one-time filter tip: the same cases as the web unit spec.
//
// Web counterpart: frontend/tests/unit/people-discovery.spec.ts
import XCTest
@testable import SocialHubKit

final class PeopleDiscoveryTests: XCTestCase {
    typealias D = PeopleDiscovery

    func person(_ id: String, connected: Bool = false) -> Person {
        Person(id: id, name: id, handle: id, location: "", tagline: "", about: "", avatar: "", cover: "",
               connected: connected, following: false, mutual: 0, interests: [])
    }
    func ids(_ count: Int, _ prefix: String = "n") -> [String] {
        (1...count).map { "\(prefix)\(String(format: "%02d", $0))" }
    }
    func group(_ key: String, _ list: [String], connected: Bool = false) -> ListGroup<Person> {
        ListGroup(key: key, heading: ListHeading(title: key), items: list.map { person($0, connected: connected) })
    }
    func order(_ groups: [ListGroup<Person>]) -> [String] { groups.map { "\($0.key)=" + $0.items.map(\.id).joined(separator: ",") } }
    func flat(_ groups: [ListGroup<Person>]) -> [String] {
        groups.filter { $0.key.hasPrefix("circle-e:") }.flatMap { $0.items.map(\.id) }
    }
    func entry(_ seen: Int, engaged: Bool = false) -> D.Impression { D.Impression(seen: seen, engaged: engaged, last: 0) }
    func freshen(_ groups: [ListGroup<Person>], _ log: D.Log = [:], _ seed: String = "seed-a", mix: [String] = []) -> D.Freshened<Person> {
        D.freshen(groups, personOf: { $0 }, log: log, seed: seed, mix: mix)
    }

    var berlin: [String] { ids(20) }
    var base: [ListGroup<Person>] {
        [group("in-town", ["visitor"], connected: true), group("circle-e:city:berlin", berlin),
         group("circle-e:city:porto", ids(5, "p")), group("met-local", ["friend"], connected: true)]
    }

    func testWithoutHistoryTwoOrThreeUnseenProfilesJoinTheTopFromJustBelow() {
        let result = freshen(base)
        XCTAssertTrue((2...3).contains(result.mix.count))
        let top = flat(result.groups)
        XCTAssertEqual(top[0], "n01")
        for (n, id) in result.mix.enumerated() { XCTAssertEqual(top[1 + n * 2], id) }
        let baseline = flat(base)
        for id in result.mix {
            let at = baseline.firstIndex(of: id)!
            XCTAssertGreaterThanOrEqual(at, D.topWindow)
            XCTAssertLessThan(at, D.topWindow + D.pool)
        }
        XCTAssertEqual(top.sorted(), baseline.sorted())
        XCTAssertEqual(top.filter { !result.mix.contains($0) }, baseline.filter { !result.mix.contains($0) })
    }

    func testSectionsAroundTheNewPeopleAreNeverTouched() {
        let event = group("at-event:now", ["guest-1", "guest-2"])
        let groups = [event] + base
        let result = freshen(groups, ["n01": entry(5)]).groups
        XCTAssertEqual(order(result).first, order(groups).first)
        XCTAssertEqual(order(result)[1], "in-town=visitor")
        XCTAssertEqual(order(result).last, "met-local=friend")
    }

    func testSeenProfilesSinkAFewPlacesPerExtraImpression() {
        XCTAssertEqual(D.penalty(entry(2)), 0)
        XCTAssertEqual(D.penalty(entry(3)), D.step)
        XCTAssertEqual(D.penalty(entry(4)), 2 * D.step)
        XCTAssertEqual(D.penalty(entry(99)), D.maxSteps * D.step)
        var log: D.Log = Dictionary(uniqueKeysWithValues: berlin.map { ($0, entry(1)) })
        log["n01"] = entry(3); log["n02"] = entry(3)
        let result = flat(freshen([group("circle-e:city:berlin", berlin)], log, "s").groups)
        XCTAssertGreaterThan(result.firstIndex(of: "n01")!, result.firstIndex(of: "n08")!)
        XCTAssertGreaterThan(result.firstIndex(of: "n02")!, result.firstIndex(of: "n09")!)
        XCTAssertLessThan(result.firstIndex(of: "n03")!, result.firstIndex(of: "n01")!)
    }

    func testSomeoneTheUserInteractedWithNeverSinksAndIsNeverNew() {
        let result = freshen([group("circle-e:city:berlin", berlin)], ["n01": entry(9, engaged: true)], "s")
        XCTAssertEqual(flat(result.groups)[0], "n01")
        XCTAssertFalse(result.mix.contains("n01"))
        let seen: D.Log = Dictionary(uniqueKeysWithValues: berlin.dropFirst(6).map { ($0, entry(1)) })
        XCTAssertEqual(freshen([group("circle-e:city:berlin", berlin)], seen, "s").mix, [])
    }

    func testStableInsideAVisitFreshBetweenVisits() {
        var log: D.Log = [:]
        let t0 = Date(timeIntervalSince1970: 1000)
        var first = D.visit(at: t0, previous: nil, seed: "visit-1", log: log)
        let again = D.visit(at: t0.addingTimeInterval(60), previous: first, seed: "visit-2", log: log)
        XCTAssertEqual(again.seed, "visit-1")
        let a = freshen(base, first.log, first.seed, mix: first.mix)
        first.mix = a.mix
        log["n05"] = entry(7)
        D.recordImpressions(&log, ids: ["n02"], now: t0)
        let b = freshen(base, again.log, again.seed, mix: again.mix)
        XCTAssertEqual(order(b.groups), order(a.groups))
        let next = D.visit(at: t0.addingTimeInterval(D.visitGap + 1), previous: first, seed: "visit-2", log: log)
        XCTAssertEqual(next.seed, "visit-2")
        XCTAssertEqual(next.log["n05"]?.seen, 7)
        let mixes = Set(["v1", "v2", "v3", "v4", "v5", "v6"].map { freshen(base, [:], $0).mix.joined(separator: ",") })
        XCTAssertGreaterThan(mixes.count, 2)
    }

    func testMixedInProfilesStayWhileTheListChangesUnderIt() {
        let first = freshen(base)
        let more = [base[0], group("circle-e:city:berlin", berlin + ids(6, "z"))] + Array(base.dropFirst(2))
        let later = freshen(more, [:], "seed-a", mix: first.mix)
        XCTAssertEqual(later.mix, first.mix)
        XCTAssertEqual(Array(flat(later.groups).prefix(6)), Array(flat(first.groups).prefix(6)))
    }

    func testShortListsAndOtherRelationsStayAsTheyAre() {
        let short = [group("circle-e:city:berlin", ids(6))]
        let result = freshen(short)
        XCTAssertEqual(order(result.groups), order(short))
        XCTAssertEqual(result.mix, [])
        let met = [group("circle-e:city:berlin", ids(12), connected: true)]
        XCTAssertEqual(order(freshen(met).groups), order(met))
    }

    func testImpressionsCountOnceEngagedStopCountingAndTheLogStaysBounded() {
        var log: D.Log = [:]
        D.recordImpressions(&log, ids: ["a", "b"], now: Date(timeIntervalSince1970: 10))
        D.recordImpressions(&log, ids: ["a"], now: Date(timeIntervalSince1970: 20))
        XCTAssertEqual(log["a"], D.Impression(seen: 2, engaged: false, last: 20))
        D.markEngaged(&log, id: "a", now: Date(timeIntervalSince1970: 30))
        D.recordImpressions(&log, ids: ["a"], now: Date(timeIntervalSince1970: 40))
        XCTAssertEqual(log["a"], D.Impression(seen: 2, engaged: true, last: 40))
        var many: D.Log = [:]
        for i in 0..<(D.maxEntries + 20) { many["p\(i)"] = D.Impression(seen: 1, last: 1000 + TimeInterval(i)) }
        D.prune(&many, now: Date(timeIntervalSince1970: 2000))
        XCTAssertEqual(many.count, D.maxEntries)
        XCTAssertNil(many["p0"])
        var old: D.Log = ["gone": D.Impression(seen: 1, last: 0)]
        D.prune(&old, now: Date(timeIntervalSince1970: D.maxAge + 1))
        XCTAssertTrue(old.isEmpty)
        XCTAssertEqual(D.shownNewPeople(base, personOf: { $0 }).count, D.impressionWindow)
    }

    func testFilterTipFromTheThirdVisitOncePerAccountNeverForSomeoneWhoFilters() {
        XCTAssertFalse(D.tipDue(visits: 1, tip: .pending, filtering: false))
        XCTAssertFalse(D.tipDue(visits: 2, tip: .pending, filtering: false))
        XCTAssertTrue(D.tipDue(visits: 3, tip: .pending, filtering: false))
        XCTAssertTrue(D.tipDue(visits: 8, tip: .pending, filtering: false))
        XCTAssertFalse(D.tipDue(visits: 3, tip: .pending, filtering: true))
        XCTAssertFalse(D.tipDue(visits: 8, tip: .shown, filtering: false))
        XCTAssertFalse(D.tipDue(visits: 8, tip: .dismissed, filtering: false))
    }

    func testFilterTipStaysClearOfTheAddButtonOnSmallAndLargePhones() {
        // iPhone SE / mini / standard / Pro Max widths.
        for width in [320.0, 375.0, 390.0, 430.0] {
            let tip = D.tipWidth(rowWidth: width, wide: false)
            XCTAssertGreaterThanOrEqual(tip, 150)
            XCTAssertLessThanOrEqual(tip, 240)
            let tipRight = 10 + 48 + 6 + tip
            let addLeft = width - 12 - 48
            if width >= 320 { XCTAssertLessThanOrEqual(tipRight, addLeft - 8 + 0.001, "width \(width)") }
        }
        XCTAssertEqual(D.tipWidth(rowWidth: 430, wide: false), 240)
        XCTAssertEqual(D.tipWidth(rowWidth: 320, wide: false), 180)
    }
}

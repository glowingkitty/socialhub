// Lockdown mode, the Apple layer's logic (docs/specs/lockdown.md LD-11, LD-12; Lockdown.swift):
// the plan sent one step at a time with random 1.5–7.5 s pauses (never a batch), the core call
// path, the generic "New message" notification text, the app code's wait after wrong codes, and
// the backup exclusion flag.
//
// Web counterparts: frontend/src/lib/lockdown.ts, frontend/tests/flows/lockdown.spec.ts
import Foundation
@testable import SocialHubKit
import XCTest
#if canImport(UserNotifications)
import UserNotifications
#endif

@MainActor
final class LockdownTests: XCTestCase {
    private let planWire: JSONValue = [
        ["setting": "last_seen", "value": false, "command": "last_seen_set", "args": ["on": false]],
        ["setting": "checkins", "value": false, "command": "checkins_settings", "args": ["change": ["enabled": false]]],
        ["setting": "broken"],
        ["setting": "event_audience", "value": "nobody", "command": "event_audience", "args": ["audience": "nobody"]],
    ]

    func testThePlanIsDecodedAndSentOneStepAtATimeWithRandomPauses() async {
        let steps = LockdownLogic.decodePlan(planWire)
        XCTAssertEqual(steps.map(\.command), ["last_seen_set", "checkins_settings", "event_audience"], "malformed rows are left out")
        XCTAssertEqual(steps[0].args, ["on": false])

        var events: [String] = []
        var randoms = [0.0, 1.0, 0.5]
        let applied = await LockdownLogic.run(steps, random: { randoms.removeFirst() },
                                              sleep: { events.append("pause \($0)") },
                                              apply: { step in
                                                  events.append(step.command)
                                                  if step.command == "checkins_settings" { throw CoreError("offline") }
                                              })
        // Every step waits on its own pause first; a failing step doesn't stop the rest.
        XCTAssertEqual(events, ["pause 1.5", "last_seen_set", "pause 7.5", "checkins_settings", "pause 4.5", "event_audience"])
        XCTAssertEqual(applied, 2)
    }

    func testPausesStayBetweenOneAndAHalfAndSevenAndAHalfSeconds() {
        XCTAssertEqual(LockdownLogic.pause(0), 1.5)
        XCTAssertEqual(LockdownLogic.pause(1), 7.5)
        XCTAssertEqual(LockdownLogic.pause(-3), 1.5)
        XCTAssertEqual(LockdownLogic.pause(9), 7.5)
        for _ in 0..<200 {
            XCTAssertTrue(LockdownLogic.pauseRange.contains(LockdownLogic.pause(Double.random(in: 0..<1))))
        }
    }

    func testTheCoreCallsSwitchThenAskForThePlanAndCheckCodes() async throws {
        var calls: [(String, JSONValue)] = []
        let core = LockdownCore { op, args in
            calls.append((op, args))
            switch op {
            case "lockdown": return ["on": true]
            case "lockdown_set": return ["on": args["on"], "places_changed": 0]
            case "lockdown_plan": return self.planWire
            case "app_lock_set": return ["v": 1, "salt": "s", "hash": "h", "failures": 0, "until": 0]
            case "app_lock_verify":
                let ok = args["code"].string == "246810"
                return ["ok": .bool(ok), "state": ["v": 1, "failures": ok ? 0 : 5], "wait_ms": ok ? 0 : 30_000]
            default: return [:]
            }
        }
        let loaded = try await core.load()
        XCTAssertTrue(loaded)
        try await core.set(true, places: .blur)
        let steps = try await core.plan(true)
        XCTAssertEqual(steps.count, 3)
        XCTAssertEqual(calls[1].0, "lockdown_set")
        XCTAssertEqual(calls[1].1, ["on": true, "places": "blur"])
        XCTAssertEqual(calls[2].0, "lockdown_plan")
        XCTAssertEqual(calls[2].1, ["on": true])
        try await core.apply(steps[0])
        XCTAssertEqual(calls.last?.0, "last_seen_set")
        XCTAssertEqual(calls.last?.1, ["on": false])

        let state = try await core.setCode("246810")
        XCTAssertEqual(state["v"].int, 1)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let wrong = try await core.verify(state: state, code: "111111", now: now)
        XCTAssertEqual(wrong, AppCodeAnswer(ok: false, state: ["v": 1, "failures": 5], waitMs: 30_000))
        XCTAssertEqual(calls.last?.1["now"].double, 1_800_000_000_000, "the core gets this device's clock in ms")
        let right = try await core.verify(state: state, code: "246810", now: now)
        XCTAssertTrue(right.ok)
    }

    func testWrongCodesWaitAsLongAsTheCoreSays() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let wrong = AppCodeAnswer(ok: false, state: ["v": 1, "failures": 1], waitMs: 0)
        XCTAssertNil(AppCodeWait.until(wrong, now: now))
        XCTAssertEqual(AppCodeWait.message(wrong, until: nil, now: now), "Wrong PIN. Try again.")

        let waiting = AppCodeAnswer(ok: false, state: ["v": 1, "failures": 5], waitMs: 30_000)
        let until = AppCodeWait.until(waiting, now: now)
        XCTAssertEqual(until, now.addingTimeInterval(30))
        XCTAssertEqual(AppCodeWait.seconds(until: until, now: now.addingTimeInterval(0.4)), 30, "rounded up")
        XCTAssertEqual(AppCodeWait.message(waiting, until: until, now: now.addingTimeInterval(10)),
                       "Too many wrong PINs. Try again in 20 s.")
        XCTAssertEqual(AppCodeWait.seconds(until: until, now: now.addingTimeInterval(31)), 0)
        XCTAssertEqual(AppCodeWait.message(AppCodeAnswer(ok: true, state: [:], waitMs: 0), until: nil, now: now), "")

        // A wait stored in the state still applies after a relaunch.
        let stored: JSONValue = ["v": 1, "until": .number((now.timeIntervalSince1970 + 60) * 1000)]
        XCTAssertEqual(AppCodeWait.until(state: stored, now: now), now.addingTimeInterval(60))
        XCTAssertNil(AppCodeWait.until(state: stored, now: now.addingTimeInterval(61)))
        XCTAssertNil(AppCodeWait.until(state: ["v": 1, "until": 0], now: now))

        XCTAssertNil(AppCodeAnswer(json: ["ok": true]), "no state: not a valid answer")
        XCTAssertEqual(AppCodeAnswer(json: ["ok": false, "state": ["v": 1], "wait_ms": -5])?.waitMs, 0)
    }

    func testTheCodeIsSixToTwelveDigits() {
        XCTAssertTrue(AppCode.valid("123456"))
        XCTAssertTrue(AppCode.valid("123456789012"))
        XCTAssertFalse(AppCode.valid("12345"))
        XCTAssertFalse(AppCode.valid("1234567890123"))
        XCTAssertFalse(AppCode.valid("12345a"))
        XCTAssertFalse(AppCode.valid("١٢٣٤٥٦"), "ASCII digits only")
        XCTAssertEqual(AppCode.problem("123", repeated: "123"), "Choose a PIN of 6 to 12 digits.")
        XCTAssertEqual(AppCode.problem("123456", repeated: "123457"), "The PINs don’t match.")
        XCTAssertEqual(AppCode.problem("123456", repeated: "123456"), "")
    }

    func testNotificationsSayOnlyNewMessage() {
        let text = NotificationText(title: "Anna", body: "See you at 7?")
        XCTAssertEqual(QuietNotifications.text(text, quiet: false), text)
        XCTAssertEqual(QuietNotifications.text(text, quiet: true), NotificationText(title: "New message", body: ""))
        #if canImport(UserNotifications)
        let content = UNMutableNotificationContent()
        content.title = "Climbing crew"
        content.subtitle = "Anna"
        content.body = "Anna: see you"
        QuietNotifications.apply(content, quiet: false)
        XCTAssertEqual(content.title, "Climbing crew")
        QuietNotifications.apply(content, quiet: true)
        XCTAssertEqual([content.title, content.subtitle, content.body], ["New message", "", ""])

        // Local reminders follow the shared flag.
        let before = QuietNotifications.isOn
        defer { QuietNotifications.isOn = before }
        QuietNotifications.isOn = { true }
        let reminder = UNMutableNotificationContent()
        reminder.title = "Reply to Christopher"
        QuietNotifications.apply(reminder)
        XCTAssertEqual(reminder.title, "New message")
        #endif
    }

    /// Sealed private settings, never UserDefaults: those are in iCloud and computer backups.
    func testTheDemoSwitchIsSealedUnderTheWebKey() {
        let defaults = UserDefaults(suiteName: "LockdownTests-\(UUID().uuidString)")!
        let prefs = PrivatePrefs.for(defaults)
        XCTAssertFalse(LockdownLogic.demoOn(prefs))
        LockdownLogic.setDemoOn(true, prefs)
        XCTAssertEqual(prefs.string(forKey: "socialhub-lockdown-v1"), "on")
        XCTAssertNil(defaults.object(forKey: "socialhub-lockdown-v1"))
        XCTAssertTrue(LockdownLogic.demoOn(prefs))
        LockdownLogic.setDemoOn(false, prefs)
        XCTAssertNil(prefs.string(forKey: "socialhub-lockdown-v1"))
    }

    /// The app was closed after the first setting: the next start sends only what is still missing.
    func testAnInterruptedSwitchIsFinishedAtTheNextStart() async throws {
        let server = LockdownServer()
        let prefs = PrivatePrefs.for(UserDefaults(suiteName: "LockdownTests-\(UUID().uuidString)")!)
        LockdownLogic.setOpen(LockdownOpen(on: true, places: .blur), "a", prefs)
        let first = try await server.core.finish("a", prefs: prefs, sleep: { _ in server.closed = !server.changed.isEmpty }, current: { !server.closed })
        XCTAssertTrue(first, "the closed run stops")
        XCTAssertEqual(server.changed, ["last_seen"])
        XCTAssertEqual(LockdownLogic.open("a", prefs), LockdownOpen(on: true, places: nil), "still open")

        let done = try await server.core.finish("a", prefs: prefs, sleep: { _ in }, current: { true })
        XCTAssertTrue(done)
        XCTAssertEqual(server.changed, ["last_seen", "directory", "message_requests"], "each once")
        XCTAssertNil(LockdownLogic.open("a", prefs))
        XCTAssertTrue(LockdownLogic.knows("a", prefs))
    }

    func testAFailedSettingStaysOpenAndIsTriedAgain() async throws {
        let server = LockdownServer()
        server.failOnce = "directory"
        let prefs = PrivatePrefs.for(UserDefaults(suiteName: "LockdownTests-\(UUID().uuidString)")!)
        LockdownLogic.setOpen(LockdownOpen(on: true, places: nil), "a", prefs)
        let first = try await server.core.finish("a", prefs: prefs, sleep: { _ in }, current: { true })
        XCTAssertFalse(first)
        XCTAssertNotNil(LockdownLogic.open("a", prefs))
        let second = try await server.core.finish("a", prefs: prefs, sleep: { _ in }, current: { true })
        XCTAssertTrue(second)
        XCTAssertEqual(server.changed, ["last_seen", "message_requests", "directory"])
        XCTAssertNil(LockdownLogic.open("a", prefs))
    }

    /// The core's plan leaves out a setting it can't read: an empty plan alone proves nothing.
    func testAnEmptyPlanIsNotEnoughWhileSearchStillFindsThem() async throws {
        let server = LockdownServer()
        server.planIsBlind = true
        let prefs = PrivatePrefs.for(UserDefaults(suiteName: "LockdownTests-\(UUID().uuidString)")!)
        LockdownLogic.setOpen(LockdownOpen(on: true, places: nil), "a", prefs)
        let done = try await server.core.finish("a", prefs: prefs, sleep: { _ in }, current: { true })
        XCTAssertFalse(done)
        XCTAssertNotNil(LockdownLogic.open("a", prefs))
    }

    /// Switched off on another device meanwhile: nothing is sent, the mark goes.
    func testASwitchUndoneElsewhereIsNotFinished() async throws {
        let server = LockdownServer()
        server.on = false
        let prefs = PrivatePrefs.for(UserDefaults(suiteName: "LockdownTests-\(UUID().uuidString)")!)
        LockdownLogic.setOpen(LockdownOpen(on: true, places: .delete), "a", prefs)
        let done = try await server.core.finish("a", prefs: prefs, sleep: { _ in }, current: { true })
        XCTAssertTrue(done)
        XCTAssertTrue(server.changed.isEmpty)
        XCTAssertNil(LockdownLogic.open("a", prefs))
    }

    func testEveryStoredSwitchIsEquallyLong() {
        let prefs = PrivatePrefs.for(UserDefaults(suiteName: "LockdownTests-\(UUID().uuidString)")!)
        let all: [LockdownOpen?] = [nil] + [true, false].flatMap { on in
            [LockdownOpen(on: on, places: nil)] + LockdownPlaces.allCases.map { LockdownOpen(on: on, places: $0) }
        }
        var lengths: Set<Int> = []
        for open in all {
            LockdownLogic.setOpen(open, "a", prefs)
            XCTAssertEqual(LockdownLogic.open("a", prefs), open)
            XCTAssertNil(LockdownLogic.open("b", prefs), "another account's switch is not ours")
            lengths.insert(prefs.string(forKey: LockdownLogic.knownKey)?.count ?? 0)
        }
        XCTAssertEqual(lengths.count, 1)
    }

    /// A device counts as informed only for the account whose switch it has read.
    func testTheReadSwitchBelongsToOneAccount() {
        let prefs = PrivatePrefs.for(UserDefaults(suiteName: "LockdownTests-\(UUID().uuidString)")!)
        XCTAssertFalse(LockdownLogic.knows("a", prefs))
        LockdownLogic.setKnown("a", prefs)
        XCTAssertTrue(LockdownLogic.knows("a", prefs))
        XCTAssertFalse(LockdownLogic.knows("b", prefs))
        XCTAssertTrue(LockdownLogic.knownKey.hasPrefix("socialhub-"), "a sign-out wipe forgets it")
    }

    func testLocalDataIsLeftOutOfBackupsAndBackInAfter() throws {
        #if canImport(Darwin)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("LockdownTests-\(UUID().uuidString)", isDirectory: true)
        let support = root.appendingPathComponent("Application Support", isDirectory: true)
        let documents = root.appendingPathComponent("Documents", isDirectory: true)
        for folder in [support, documents] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        defer { try? FileManager.default.removeItem(at: root) }
        let missing = root.appendingPathComponent("missing", isDirectory: true)

        XCTAssertEqual(LockdownBackup.set(excluded: true, on: [support, documents, missing]), 2, "missing folders are skipped")
        XCTAssertEqual(LockdownBackup.isExcluded(support), true)
        XCTAssertEqual(LockdownBackup.isExcluded(documents), true)
        XCTAssertEqual(LockdownBackup.set(excluded: false, on: [support, documents]), 2)
        XCTAssertEqual(LockdownBackup.isExcluded(support), false)
        XCTAssertFalse(LockdownBackup.folders().isEmpty)
        #else
        throw XCTSkip("Backup flags exist on Apple platforms only")
        #endif
    }
}

/// The core's lockdown commands over three ordinary settings.
@MainActor
private final class LockdownServer {
    var on = true
    var failOnce: String?
    var planIsBlind = false
    var closed = false
    var changed: [String] = []
    private let settings = ["last_seen", "directory", "message_requests"]

    var core: LockdownCore {
        LockdownCore { [self] op, args in
            switch op {
            case "lockdown": return ["on": .bool(on)]
            case "lockdown_plan":
                let open = planIsBlind ? [] : settings.filter { !changed.contains($0) }
                return .array(open.map { ["setting": .string($0), "value": false, "command": "change", "args": ["setting": .string($0)]] })
            case "discovery_settings":
                return ["listed": .bool(!changed.contains("directory")), "message_requests": .bool(!changed.contains("message_requests"))]
            case "change":
                let setting = args["setting"].string ?? ""
                if failOnce == setting {
                    failOnce = nil
                    throw CoreError("offline")
                }
                changed.append(setting)
                return [:]
            default: return [:]
            }
        }
    }
}

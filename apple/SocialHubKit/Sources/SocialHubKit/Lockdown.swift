// Lockdown mode (docs/specs/lockdown.md): the thin Apple layer's logic. The switch lives only in
// the account's encrypted preferences record (Rust core `lockdown`, `lockdown_set`; a guest's on
// this device), never on the server. Its effects are ordinary privacy settings that anyone can
// change, sent one at a time through their normal calls (`lockdown_plan`), each after a random
// pause of 1.5 to 7.5 s, never as one batch (a batch would be a fingerprint). On the device
// (LD-11) notifications say only "New message", system search, suggestions, widgets, Live
// Activities and calendar entries go away, the app-switcher preview is covered and local data is
// left out of backups. LD-12: a SocialHub code at every open (core `app_lock_set` /
// `app_lock_verify`; its state stays in this device's Keychain, never synced).
//
// The sheet's steps are LockdownSheetFlow.swift; the sheet, the Settings switch and the face photo
// step are app views (Features/Privacy/LockdownSheet.swift, Features/Profile/SignupProfileStepView.swift).
//
// Web counterparts: frontend/src/lib/lockdown.ts
import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// What happens to the saved meeting places and dates when lockdown turns on.
public enum LockdownPlaces: String, CaseIterable, Sendable, Identifiable {
    case keep, blur, delete

    public var id: String { rawValue }
}

/// One ordinary setting to change, with the normal core call a person changing it by hand uses
/// (`lockdown_plan` → `{setting, value, command, args}`).
public struct LockdownStep: Equatable, Sendable {
    public var setting: String
    public var value: JSONValue
    public var command: String
    public var args: JSONValue

    public init(setting: String, value: JSONValue, command: String, args: JSONValue) {
        self.setting = setting
        self.value = value
        self.command = command
        self.args = args
    }

    /// Nil without a setting or a command.
    public init?(json: JSONValue) {
        guard let setting = json["setting"].text, let command = json["command"].text else { return nil }
        self.init(setting: setting, value: json["value"], command: command,
                  args: json["args"].object == nil ? [:] : json["args"])
    }
}

/// A switch that isn't through yet: its direction, and the places choice until that is done.
public struct LockdownOpen: Equatable, Sendable {
    public var on: Bool
    public var places: LockdownPlaces?

    public init(on: Bool, places: LockdownPlaces?) {
        self.on = on
        self.places = places
    }
}

public enum LockdownLogic {
    /// The demo's switch, sealed under the web's key ("on" while on; unset: off).
    public static let demoKey = "socialhub-lockdown-v1" // i18n-ignore: storage key
    /// Random spacing between ordinary setting changes (web lockdown.ts `pause`).
    public static let pauseRange: ClosedRange<TimeInterval> = 1.5...7.5

    public static func demoOn(_ prefs: PrivatePrefs = .shared) -> Bool {
        prefs.string(forKey: demoKey) == "on" // i18n-ignore: stored value
    }

    public static func setDemoOn(_ on: Bool, _ prefs: PrivatePrefs = .shared) {
        if on { prefs.set("on", forKey: demoKey) } else { prefs.removeObject(forKey: demoKey) } // i18n-ignore: stored value
    }

    /// What this device knows of an account's switch: that it was read once, and a switch that isn't
    /// through yet. Every value is equally long; `socialhub-…` so a sign-out wipe forgets it.
    public static let knownKey = "socialhub-device-quiet-read" // i18n-ignore: storage key

    public static func knows(_ account: String, _ prefs: PrivatePrefs = .shared) -> Bool {
        prefs.string(forKey: knownKey)?.hasSuffix(" " + account) == true
    }

    /// Read; an open switch stays open.
    public static func setKnown(_ account: String, _ prefs: PrivatePrefs = .shared) {
        setOpen(open(account, prefs), account, prefs)
    }

    /// A switch whose settings haven't all been changed yet.
    public static func open(_ account: String, _ prefs: PrivatePrefs = .shared) -> LockdownOpen? {
        guard knows(account, prefs), let words = prefs.string(forKey: knownKey)?.split(separator: " "), words.count == 3,
              words[0] != "-" else { return nil }
        return LockdownOpen(on: words[0] == "on", places: LockdownPlaces(rawValue: String(words[1])))
    }

    public static func setOpen(_ open: LockdownOpen?, _ account: String, _ prefs: PrivatePrefs = .shared) {
        func pad(_ text: String, _ width: Int) -> String { text + String(repeating: " ", count: max(0, width - text.count)) }
        let direction = open.map { $0.on ? "on" : "off" } ?? "-" // i18n-ignore: stored values
        prefs.set([pad(direction, 3), pad(open?.places?.rawValue ?? "-", 6), account].joined(separator: " "), forKey: knownKey)
    }

    /// The pause after a round that left something open: 10 s, doubling up to 5 minutes.
    public static func retryDelay(round: Int, random: Double) -> TimeInterval {
        min(10 * pow(2, Double(min(round, 10))), 300) * (1 + min(max(random, 0), 1) / 2)
    }

    /// The pause before a step for a random number in 0..<1 (1.5 + r × 6 s).
    public static func pause(_ random: Double) -> TimeInterval {
        let r = min(max(random, 0), 1)
        return pauseRange.lowerBound + r * (pauseRange.upperBound - pauseRange.lowerBound)
    }

    /// The core's `lockdown_plan` answer; malformed rows are left out.
    public static func decodePlan(_ wire: JSONValue) -> [LockdownStep] {
        (wire.array ?? []).compactMap(LockdownStep.init(json:))
    }

    /// Sends the plan one step at a time, each after its own random pause; a failing step doesn't
    /// stop the rest (the person can change that setting by hand). Returns how many went through.
    @MainActor @discardableResult
    public static func run(_ steps: [LockdownStep], random: @MainActor () -> Double = { Double.random(in: 0..<1) },
                           sleep: @MainActor (TimeInterval) async -> Void,
                           apply: @MainActor (LockdownStep) async throws -> Void) async -> Int {
        var applied = 0
        for step in steps {
            await sleep(pause(random()))
            if Task.isCancelled { break }
            do {
                try await apply(step)
                applied += 1
            } catch {
                continue
            }
        }
        return applied
    }
}

/// The core's lockdown commands, through any core call (LiveSession: `lockdownCore`).
@MainActor
public struct LockdownCore {
    public let call: @MainActor (String, JSONValue) async throws -> JSONValue

    public init(call: @escaping @MainActor (String, JSONValue) async throws -> JSONValue) {
        self.call = call
    }

    public func load() async throws -> Bool {
        try await call("lockdown", [:])["on"].bool ?? false
    }

    /// Saves the switch and applies the places choice.
    public func set(_ on: Bool, places: LockdownPlaces) async throws {
        _ = try await call("lockdown_set", ["on": .bool(on), "places": .string(places.rawValue)])
    }

    /// The ordinary settings that still have to change.
    public func plan(_ on: Bool) async throws -> [LockdownStep] {
        LockdownLogic.decodePlan(try await call("lockdown_plan", ["on": .bool(on)]))
    }

    /// One round of finishing an open switch: everything still missing, one by one. True when nothing
    /// is open any more. `current` turns false when another switch or account took over.
    public func finish(_ account: String, prefs: PrivatePrefs = .shared,
                       random: @MainActor () -> Double = { Double.random(in: 0..<1) },
                       sleep: @MainActor (TimeInterval) async -> Void,
                       current: @MainActor () -> Bool) async throws -> Bool {
        guard let open = LockdownLogic.open(account, prefs) else { return true }
        let on = try await load()
        guard current() else { return true }
        // Switched the other way since, here or on another device, or never saved.
        guard on == open.on else {
            LockdownLogic.setOpen(nil, account, prefs)
            return true
        }
        if let places = open.places {
            try await set(on, places: places)
            guard current() else { return true }
            LockdownLogic.setOpen(LockdownOpen(on: on, places: nil), account, prefs)
        }
        let steps = try await plan(on)
        let applied = await LockdownLogic.run(steps, random: random, sleep: sleep, apply: { step in
            guard current() else { throw CancellationError() }
            try await self.apply(step)
        })
        guard current() else { return true }
        guard applied == steps.count else { return false }
        // Done only when the settings themselves say so: the plan leaves out what it couldn't read.
        let seen = try await call("discovery_settings", [:])
        if on, seen["listed"].bool == true || seen["message_requests"].bool == true { return false }
        guard try await plan(on).isEmpty else { return false }
        if current() { LockdownLogic.setOpen(nil, account, prefs) }
        return true
    }

    /// One ordinary setting through its usual command.
    public func apply(_ step: LockdownStep) async throws {
        _ = try await call(step.command, step.args)
    }

    /// A new code's state (`{"v","salt","hash","failures","until"}`), kept on this device only.
    public func setCode(_ code: String) async throws -> JSONValue {
        try await call("app_lock_set", ["code": .string(code)])
    }

    public func verify(state: JSONValue, code: String, now: Date) async throws -> AppCodeAnswer {
        let wire = try await call("app_lock_verify", ["state": state, "code": .string(code),
                                                       "now": .number((now.timeIntervalSince1970 * 1000).rounded(.down))])
        guard let answer = AppCodeAnswer(json: wire) else { throw CoreError("invalid_app_lock") }
        return answer
    }
}

extension LiveSession {
    /// Lockdown and the app code through this session's core (guests: this device's).
    public var lockdownCore: LockdownCore {
        LockdownCore { [weak self] op, args in
            guard let self else { throw CoreError("not_ready") }
            return try await self.call(op, args)
        }
    }
}

// MARK: App code (LD-12)

/// The SocialHub code: digits only, 6 to 12, like the web's app lock PIN.
public enum AppCode {
    public static let digits: ClosedRange<Int> = 6...12

    public static func valid(_ code: String) -> Bool {
        digits.contains(code.count) && code.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// The setup form's problem, "" when it can be saved.
    public static func problem(_ code: String, repeated: String) -> String {
        guard valid(code) else { return L10n.Settings.errorPin }
        return code == repeated ? "" : L10n.Settings.pinsDiffer
    }
}

/// The core's `app_lock_verify` answer: `ok`, the state to store, and how long to wait.
public struct AppCodeAnswer: Equatable, Sendable {
    public var ok: Bool
    public var state: JSONValue
    public var waitMs: Int

    public init(ok: Bool, state: JSONValue, waitMs: Int) {
        self.ok = ok
        self.state = state
        self.waitMs = waitMs
    }

    public init?(json: JSONValue) {
        guard let ok = json["ok"].bool, json["state"].object != nil else { return nil }
        self.init(ok: ok, state: json["state"], waitMs: max(0, json["wait_ms"].int ?? 0))
    }
}

/// Wrong codes: the core decides the wait; the lock screen shows it and blocks input until then.
public enum AppCodeWait {
    /// When the next try is allowed (nil: now).
    public static func until(_ answer: AppCodeAnswer, now: Date) -> Date? {
        answer.waitMs > 0 ? now.addingTimeInterval(TimeInterval(answer.waitMs) / 1000) : nil
    }

    /// A stored state's own wait (`until`, ms since 1970), e.g. after relaunching during one.
    public static func until(state: JSONValue, now: Date) -> Date? {
        guard let ms = state["until"].double, ms > 0 else { return nil }
        let date = Date(timeIntervalSince1970: ms / 1000)
        return date > now ? date : nil
    }

    /// Whole seconds left, rounded up (0: try now).
    public static func seconds(until: Date?, now: Date) -> Int {
        guard let until else { return 0 }
        return max(0, Int((until.timeIntervalSince(now)).rounded(.up)))
    }

    /// The line under the field: "" for a right code, the wait while one runs, else wrong code.
    public static func message(_ answer: AppCodeAnswer?, until: Date?, now: Date) -> String {
        let left = seconds(until: until, now: now)
        if left > 0 { return L10n.Settings.tooManyPins + " " + L10n.Settings.tryAgainIn(seconds: String(left)) } // i18n-ignore: joined sentences
        guard let answer, !answer.ok else { return "" }
        return L10n.Settings.wrongPin
    }
}

// MARK: Device effects (LD-11)

/// While lockdown is on, every notification says only "New message" (core
/// `GENERIC_NOTIFICATION`): no sender, group, text or post. The app and its notification
/// extension set `isOn` from the flag they share in the Keychain (NotificationKeychain.swift).
public enum QuietNotifications {
    nonisolated(unsafe) public static var isOn: (@Sendable () -> Bool)?

    public static var generic: NotificationText {
        NotificationText(title: L10n.Notifications.newMessage, body: "")
    }

    /// The text to show: the generic one while quiet, else the given one.
    public static func text(_ text: NotificationText, quiet: Bool) -> NotificationText {
        quiet ? generic : text
    }

    #if canImport(UserNotifications)
    /// A local notification about to be scheduled: neutral while lockdown is on.
    public static func apply(_ content: UNMutableNotificationContent, quiet: Bool? = nil) {
        guard quiet ?? (isOn?() ?? false) else { return }
        content.title = generic.title
        content.subtitle = ""
        content.body = generic.body
    }
    #endif
}

/// Local data left out of iCloud and computer backups while lockdown is on (and back in after).
public enum LockdownBackup {
    /// This app's own data folders under `home` (Application Support and Documents; Caches and
    /// tmp are never backed up).
    public static func folders(in fileManager: FileManager = .default) -> [URL] {
        [FileManager.SearchPathDirectory.applicationSupportDirectory, .documentDirectory]
            .compactMap { fileManager.urls(for: $0, in: .userDomainMask).first }
    }

    /// Sets the flag on each existing folder; returns how many were changed.
    @discardableResult
    public static func set(excluded: Bool, on folders: [URL], fileManager: FileManager = .default) -> Int {
        #if canImport(Darwin)
        var changed = 0
        for folder in folders where fileManager.fileExists(atPath: folder.path) {
            var url = folder
            var values = URLResourceValues()
            values.isExcludedFromBackup = excluded
            if (try? url.setResourceValues(values)) != nil { changed += 1 }
        }
        return changed
        #else
        return 0
        #endif
    }

    public static func isExcluded(_ folder: URL) -> Bool? {
        #if canImport(Darwin)
        var url = folder
        url.removeAllCachedResourceValues()
        return (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup
        #else
        return nil
        #endif
    }
}

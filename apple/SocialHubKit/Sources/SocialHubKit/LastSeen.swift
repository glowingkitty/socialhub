// Rough last seen (docs/specs/last-seen.md): "Active today", "Active this week" or "Active over a
// week ago" under the name of someone met in person, in the one-to-one chat header and on their
// profile. Never an exact time, never in groups, communities or message requests, never on your
// own profile, never for demo filler. Live accounts: the Rust core decides who and what
// (`last_seen`, `last_seen_set`, `last_seen_activity`); the demo uses the fixtures' values and a
// switch kept on this device.
//
// Web counterparts: frontend/src/lib/last-seen.ts (`lastSeenLine`, `setDemoLastSeen`),
// frontend/src/lib/backend/real.ts (`refreshLastSeen`, `lastSeenActivity`, `lastSeenSetting`,
// `setLastSeen`), frontend/src/lib/pages/ChatsPage.tsx (`headerLastSeen`)
import Foundation

/// How long ago someone met in person last used the app, on this device's calendar.
public enum LastSeen: String, Codable, Hashable, CaseIterable, Sendable {
    case today, week, older

    public var label: String {
        switch self {
        case .today: L10n.People.lastSeenToday
        case .week: L10n.People.lastSeenWeek
        case .older: L10n.People.lastSeenOlder
        }
    }
}

public enum LastSeenLogic {
    /// The demo's switch, under the web's localStorage key ("off" while off; unset: on).
    public static let storageKey = "socialhub-last-seen-v1" // i18n-ignore: storage key
    /// The app reports use at most this often while it is in the foreground (web `LAST_SEEN_TICK_MS`).
    public static let activityInterval: TimeInterval = 5 * 60

    /// The demo's "Show when I was last active": on by default (the live switch is the account's
    /// synced setting in the core).
    public static func demoEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.string(forKey: storageKey) != "off" // i18n-ignore: stored value
    }

    public static func setDemoEnabled(_ on: Bool, defaults: UserDefaults = .standard) {
        if on { defaults.removeObject(forKey: storageKey) } else { defaults.set("off", forKey: storageKey) } // i18n-ignore: stored value
    }

    /// Minutes east of UTC: the core counts days on this device's calendar (web `timezoneOffset`).
    public static func offsetMinutes(_ timeZone: TimeZone = .current, at date: Date = Date()) -> Int {
        timeZone.secondsFromGMT(for: date) / 60
    }

    /// The line to show for a person, or nil: switch off, not met in person, demo filler, or
    /// nothing known (web `lastSeenLine`).
    public static func label(_ person: Person?, enabled: Bool) -> String? {
        guard let person, enabled, person.id != "me", person.connected, person.meetingKind != .online,
              person.dummy != true else { return nil }
        return person.lastSeen?.label
    }

    /// The chat header's line: one-to-one chats only; never groups, communities or message
    /// requests (web ChatsPage `headerLastSeen`).
    public static func chatLabel(_ chat: Conversation, partner: Person?, enabled: Bool) -> String? {
        guard !GroupChats.isGroup(chat), chat.community == nil, chat.request == nil,
              !RequestChats.isRequestChat(chat), chat.personIds.count == 1,
              let partner, partner.id == chat.personIds.first else { return nil }
        return label(partner, enabled: enabled)
    }

    /// The core's `last_seen` answer: the switch and, per app person id (account ids get the
    /// `acct:` prefix like ChatReceipts.swift), what to show. Unknown values are left out.
    public static func decode(_ wire: JSONValue) -> (enabled: Bool, people: [String: LastSeen]) {
        var people: [String: LastSeen] = [:]
        for (id, value) in wire["people"].object ?? [:] {
            guard let seen = value.string.flatMap(LastSeen.init(rawValue:)) else { continue }
            people["\(LiveMirror.personPrefix)\(id)"] = seen // i18n-ignore: id
        }
        return (wire["enabled"].bool ?? false, people)
    }
}

extension LiveSession {
    private var lastSeenOffset: JSONValue {
        ["offset": .number(Double(LastSeenLogic.offsetMinutes(at: clock())))]
    }

    /// Who shows what (the core keeps it to people met in person, decayed on this device's
    /// calendar); everybody's is cleared while the switch is off (web real.ts `refreshLastSeen`).
    public func refreshLastSeen() async throws {
        let wire = try await call("last_seen", lastSeenOffset)
        let (enabled, shown) = LastSeenLogic.decode(wire)
        var changed = lastSeenEnabled != enabled
        lastSeenEnabled = enabled
        for index in people.indices {
            let next = shown[people[index].id]
            if people[index].lastSeen != next {
                people[index].lastSeen = next
                changed = true
            }
        }
        if changed { onChange?() }
    }

    /// The app is in use: the core announces a new day to people met in person after a random
    /// delay. At most every 5 minutes (web real.ts `lastSeenActivity`, called from its sync loop).
    public func lastSeenActivity() async {
        let now = clock()
        guard now.timeIntervalSince(lastSeenTick) >= LastSeenLogic.activityInterval else { return }
        lastSeenTick = now
        _ = try? await call("last_seen_activity", lastSeenOffset)
        try? await refreshLastSeen()
    }

    /// Settings → Privacy → Last active: this account's switch, mutual, on by default.
    public func lastSeenSetting() async throws -> Bool {
        let wire = try await call("last_seen", lastSeenOffset)
        let enabled = LastSeenLogic.decode(wire).enabled
        if lastSeenEnabled != enabled {
            lastSeenEnabled = enabled
            onChange?()
        }
        return enabled
    }

    public func setLastSeen(_ on: Bool) async throws {
        try await call("last_seen_set", ["on": .bool(on)])
        try await refreshLastSeen()
    }
}

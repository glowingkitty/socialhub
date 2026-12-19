// The data seam of the native app. Views never read fixtures or files directly: they go
// through `SocialRepository`. Today `LocalFixtureRepository` serves the web demo fixtures and
// keeps edits in a local JSON file (like the web demo's localStorage). Later a repository
// backed by the shared Rust client core (UniFFI bindings: sync, E2EE, protected storage)
// implements the same protocol; signup/login/sync are built in the core, not in Swift.
//
// Web counterparts: frontend/src/lib/demo.ts (initial(), saveDemo(), resetDemo())
import Foundation

/// Everything the UI shows and edits, as one value (web `DemoData`).
public struct DemoState: Codable, Sendable, Equatable {
    public static let schemaVersion = 3
    public var schemaVersion: Int = DemoState.schemaVersion
    public var people: [Person]
    public var me: Person
    public var posts: [Post]
    public var events: [EventItem]
    public var spaces: [SpaceItem]
    public var conversations: [Conversation]
    public var sharePresets: [SharePreset]
    public var projects: [Project]
    public var contacts: [SavedContact] = []
    /// Edited example-population people (others come from the fixtures).
    public var populationEdits: [Person] = []
    /// Pending "X says you have met" requests: person id → message.
    public var meetingRequests: [String: String] = [:]
    /// Share-profile preset in use (web `activeSharePreset`).
    public var activeSharePreset: String = "default"
    public var dismissedMeetingRequests: [String] = []
    /// Demo message requests declined on this device (person ids; web `dismissedMessageRequests`).
    /// Optional so older saved states decode.
    public var dismissedMessageRequests: [String]? = nil
    /// Last opened profile tab per person id.
    public var profileTabs: [String: String] = [:]
    /// Sample posts deleted or reported on this device (they stay away after a relaunch).
    public var removedPostIds: [String]? = nil
    /// Your own About me in the fixtures demo (OwnAbout.swift, web `socialhub.demoOwnProfile`);
    /// nil until first saved. Optional so older saved states decode.
    public var demoOwnProfile: DemoOwnProfile? = nil

    public init(fixtures: DemoFixtures) {
        people = fixtures.people
        me = fixtures.me
        posts = fixtures.posts
        events = fixtures.events
        spaces = fixtures.spaces
        conversations = fixtures.conversations
        sharePresets = fixtures.sharePresets
        projects = fixtures.projects
    }
}

/// Demo preferences (web `demo-settings.ts` and the appearance/palette menu).
public struct DemoSettings: Codable, Sendable, Equatable {
    public enum Appearance: String, Codable, Sendable, CaseIterable { case system, light, dark }
    public enum CardStyle: String, Codable, Sendable, CaseIterable { case portrait, background }
    public var appearance: Appearance = .system
    public var palette: String = "terracotta"
    public var nearbyPeople: Int = 72
    public var profileCards: CardStyle = .portrait
    /// Reply reminders on this device (guests and the demo; accounts use the server setting).
    /// Optional so older saved settings decode: nil minutes is the 2-day default.
    public var replyRemindersOff: Bool?
    /// "Show message previews in widgets" (docs/specs/widgets.md): nil (off) by default.
    public var widgetPreviews: Bool?
    public var replyReminderMinutes: Int?
    /// The delay in minutes, nil when off.
    public var replyDelay: Int? {
        get { replyRemindersOff == true ? nil : (replyReminderMinutes ?? ReplyReminders.defaultDelayMinutes) }
        set {
            replyRemindersOff = newValue == nil ? true : nil
            replyReminderMinutes = newValue
        }
    }
    public init() {}
}

public protocol SocialRepository: Sendable {
    /// Read-only reference data (population pool, stickers, emoji, known cities).
    var fixtures: DemoFixtures { get }
    func loadState() -> DemoState
    func save(_ state: DemoState) throws
    func loadSettings() -> DemoSettings
    func save(_ settings: DemoSettings) throws
    /// Forget local edits (web "Reset demo").
    func reset() throws
}

public final class LocalFixtureRepository: SocialRepository, @unchecked Sendable {
    public let fixtures: DemoFixtures
    private let directory: URL?
    private let container: String?
    private let lock = NSLock()
    /// The demo state and settings are sealed (`demo-state.json.sealed`, `demo-settings.json.sealed`,
    /// purpose `demo-state`; PrivateFiles.swift): the demo may hold contact details and addresses.
    public static let purpose = "demo-state"

    /// - Parameter directory: where edits are kept; nil keeps everything in memory (UI tests).
    public init(fixtures: DemoFixtures, directory: URL?, container: String? = nil) {
        self.fixtures = fixtures
        self.directory = directory
        self.container = container
    }

    /// Sealed bytes, or once the plaintext file of an older build (then sealed and shredded).
    private func read(_ url: URL?) -> Data? {
        url.flatMap { PrivateFiles.read($0, purpose: Self.purpose, container: container) }
    }

    private var stateURL: URL? { directory?.appendingPathComponent("demo-state.json") }
    private var settingsURL: URL? { directory?.appendingPathComponent("demo-settings.json") }

    public func loadState() -> DemoState {
        lock.lock(); defer { lock.unlock() }
        if let data = read(stateURL),
           var saved = try? JSONDecoder().decode(DemoState.self, from: data),
           saved.schemaVersion == DemoState.schemaVersion {
            let savedPostIds = Set(saved.posts.map(\.id)).union(saved.removedPostIds ?? [])
            saved.posts.append(contentsOf: fixtures.posts.filter { !savedPostIds.contains($0.id) })
            let postsById = Dictionary(uniqueKeysWithValues: fixtures.posts.map { ($0.id, $0) })
            for index in saved.posts.indices {
                guard let seed = postsById[saved.posts[index].id] else { continue }
                if saved.posts[index].createdAt == nil { saved.posts[index].createdAt = seed.createdAt }
                if saved.posts[index].location == nil { saved.posts[index].location = seed.location }
            }
            let eventHosts = Dictionary(uniqueKeysWithValues: fixtures.events.compactMap { item in item.host.map { (item.id, $0) } })
            let spaceHosts = Dictionary(uniqueKeysWithValues: fixtures.spaces.compactMap { item in item.host.map { (item.id, $0) } })
            for index in saved.events.indices where saved.events[index].host == nil && saved.events[index].hostId == nil {
                saved.events[index].host = eventHosts[saved.events[index].id]
            }
            for index in saved.spaces.indices where saved.spaces[index].host == nil && saved.spaces[index].hostId == nil {
                saved.spaces[index].host = spaceHosts[saved.spaces[index].id]
            }
            let projectsById = Dictionary(uniqueKeysWithValues: fixtures.projects.map { ($0.id, $0) })
            for index in saved.projects.indices {
                guard let project = projectsById[saved.projects[index].id] else { continue }
                saved.projects[index].postIds = project.postIds
                saved.projects[index].eventIds = project.eventIds
            }
            return saved
        }
        return DemoState(fixtures: fixtures)
    }

    public func save(_ state: DemoState) throws {
        try write(state, to: stateURL)
    }

    public func loadSettings() -> DemoSettings {
        lock.lock(); defer { lock.unlock() }
        guard let data = read(settingsURL),
              let saved = try? JSONDecoder().decode(DemoSettings.self, from: data) else { return DemoSettings() }
        return saved
    }

    public func save(_ settings: DemoSettings) throws {
        try write(settings, to: settingsURL)
    }

    public func reset() throws {
        lock.lock(); defer { lock.unlock() }
        for url in [stateURL].compactMap({ $0 }) { PrivateFiles.remove(url) }
    }

    private func write<T: Encodable>(_ value: T, to url: URL?) throws {
        guard let url else { return }
        lock.lock(); defer { lock.unlock() }
        // Sealed, folder excluded from backups, Data Protection on iOS/watchOS.
        try PrivateFiles.write(JSONEncoder().encode(value), to: url, purpose: Self.purpose, container: container)
    }
}

/// App files never go to device or iCloud backups (owner decision 28 Nov 2026: nothing
/// unencrypted leaves the device; data-inventory F4).
public enum DeviceFiles {
    public static func excludeFromBackup(_ url: URL) {
        #if canImport(Darwin)
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        #endif
    }
}

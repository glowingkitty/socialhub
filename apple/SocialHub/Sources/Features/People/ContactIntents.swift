// i18n-ignore-file: App Intents metadata must be static LocalizedStringResource literals. Each one
// names its shared catalog key (settings.spotlight*), so the shown text comes from
// Localizable.xcstrings like every L10n string; Siri phrases are translated in AppShortcuts.xcstrings.
//
// On-device contact entities and shortcuts for opening conversations and calling through SocialHub.
// Web counterpart: none (system search and Siri are native-only).
import AppIntents
import CoreSpotlight
import SocialHubKit
import SwiftUI

struct ContactEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("settings.spotlightContactType", defaultValue: "SocialHub contact"))
    static let defaultQuery: ContactEntityQuery = ContactEntityQuery()

    let id: String
    let name: String
    let subtitle: String?
    let image: Data?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)",
                              subtitle: subtitle.map { "\($0)" },
                              image: image.map { DisplayRepresentation.Image(data: $0) })
    }
}

struct ContactEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [ContactEntity] {
        await ContactEntities.find(identifiers)
    }

    func entities(matching string: String) async throws -> [ContactEntity] {
        await ContactEntities.search(string)
    }

    func suggestedEntities() async throws -> [ContactEntity] {
        await ContactEntities.search(nil)
    }
}

/// A separate parameter type keeps imported contacts out of the SocialHub VoIP picker and phrases.
struct CallableContactEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("settings.spotlightContactType", defaultValue: "SocialHub contact"))
    static let defaultQuery = CallableContactQuery()

    let contact: ContactEntity
    var id: String { contact.id }
    var displayRepresentation: DisplayRepresentation { contact.displayRepresentation }
}

struct CallableContactQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [CallableContactEntity] {
        await ContactEntities.find(identifiers, callable: true).map { CallableContactEntity(contact: $0) }
    }

    func entities(matching string: String) async throws -> [CallableContactEntity] {
        await ContactEntities.search(string, callable: true).map { CallableContactEntity(contact: $0) }
    }

    func suggestedEntities() async throws -> [CallableContactEntity] {
        await ContactEntities.search(nil, callable: true).map { CallableContactEntity(contact: $0) }
    }
}

@MainActor
enum ContactEntities {
    private static func snapshot() async -> SpotlightSearch.Snapshot? {
        guard let model = ContactActions.shared.model, model.spotlightEnabled, !model.appLock.settings.enabled,
              ProtectedData.available, let live = model.guest.live else { return nil }
        await live.start()
        guard model.guest.live === live, live.isSignedIn, model.spotlightEnabled, !model.appLock.settings.enabled,
              ProtectedData.available, let account = live.status?.accountId else { return nil }
        model.restoreFeedCache()
        if model.spotlightContactsAccount != account { await model.loadLiveContacts() }
        guard model.guest.live === live, live.status?.accountId == account, live.isSignedIn,
              model.spotlightEnabled, !model.appLock.settings.enabled, ProtectedData.available else { return nil }
        return model.spotlightSnapshot
    }

    static func find(_ identifiers: [String], callable: Bool = false) async -> [ContactEntity] {
        guard let snapshot = await snapshot() else { return [] }
        return identifiers.compactMap { id in
            guard let unscoped = snapshot.resolve(id), let entry = snapshot.entries[unscoped],
                  entry.kind.isContact, !callable || entry.canCallInSocialHub else { return nil }
            return entity(entry, id: id)
        }
    }

    static func search(_ text: String?, callable: Bool = false) async -> [ContactEntity] {
        guard let snapshot = await snapshot() else { return [] }
        let entries = snapshot.entries.values.filter { !callable || $0.canCallInSocialHub }
        let matches = text.map { ContactShortcuts.matches(entries, query: $0) } ?? ContactShortcuts.suggested(entries)
        return matches.compactMap { entry in
            snapshot.scope(entry.identifier).map { entity(entry, id: $0) }
        }
    }

    static func entity(_ entry: SpotlightEntry, id: String, withImage: Bool = true) -> ContactEntity {
        ContactEntity(id: id, name: entry.title, subtitle: entry.text.isEmpty ? nil : entry.text,
                      image: withImage ? SpotlightSearch.thumbnailData(entry) : nil)
    }

    static func perform(_ id: String, call: Bool = false) async throws {
        guard let model = ContactActions.shared.model else { throw CancellationError() }
        try await model.performIndexedContactAction(id, call: call)
    }
}

/// Runs a contact action in the app: at once when the model is ready, else when it attaches.
@MainActor
final class ContactActions {
    static let shared = ContactActions()
    private(set) weak var model: AppModel?
    private var pending: ContactShortcuts.Action?

    func attach(_ model: AppModel) {
        if let previous = self.model, previous !== model {
            SpotlightSearch.shared.update(.init(account: nil))
        }
        self.model = model
        if let action = pending {
            pending = nil
            model.performContactAction(action)
        }
    }

    func perform(_ action: ContactShortcuts.Action) {
        guard let model else {
            pending = action
            return
        }
        model.performContactAction(action)
    }
}

struct OpenContactIntent: OpenIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("settings.spotlightOpenAction", defaultValue: "Open contact")

    @Parameter(title: LocalizedStringResource("settings.spotlightContactParameter", defaultValue: "Contact"))
    var target: ContactEntity

    init() {}
    init(target: ContactEntity) { self.target = target }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await ContactEntities.perform(target.id)
        return .result()
    }
}

struct MessageContactIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("settings.spotlightMessageAction", defaultValue: "Message contact")
    static let openAppWhenRun: Bool = true

    @Parameter(title: LocalizedStringResource("settings.spotlightContactParameter", defaultValue: "Contact"))
    var contact: ContactEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Message \(\.$contact)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        try await ContactEntities.perform(contact.id)
        return .result()
    }
}

struct CallContactIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("settings.spotlightCallAction", defaultValue: "Call contact")
    static let openAppWhenRun: Bool = true

    @Parameter(title: LocalizedStringResource("settings.spotlightContactParameter", defaultValue: "Contact"))
    var contact: CallableContactEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Call \(\.$contact)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        try await ContactEntities.perform(contact.id, call: true)
        return .result()
    }
}

/// Siri phrases and the actions Spotlight shows for SocialHub (refreshed when contacts change).
struct SocialHubShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: MessageContactIntent(),
                    phrases: ["Message \(\.$contact) in \(.applicationName)",
                              "Send a message to \(\.$contact) in \(.applicationName)",
                              "Message someone in \(.applicationName)"],
                    shortTitle: LocalizedStringResource("settings.spotlightMessageShort", defaultValue: "Message"),
                    systemImageName: "message")
        AppShortcut(intent: CallContactIntent(),
                    phrases: ["Call \(\.$contact) in \(.applicationName)",
                              "Call \(\.$contact) with \(.applicationName)",
                              "Call someone in \(.applicationName)"],
                    shortTitle: LocalizedStringResource("settings.spotlightCallShort", defaultValue: "Call"),
                    systemImageName: "phone")
        AppShortcut(intent: OpenContactIntent(),
                    phrases: ["Open \(\.$target) in \(.applicationName)",
                              "Show \(\.$target) in \(.applicationName)"],
                    shortTitle: LocalizedStringResource("settings.spotlightOpenAction", defaultValue: "Open contact"),
                    systemImageName: "person.crop.circle")
    }
}

#if os(iOS)
import Intents

/// SiriKit associates unqualified calling requests with an app using system preferences and
/// interactions. Resolve only SocialHub contacts and hand the chosen account-scoped ID to CallKit.
final class SocialHubStartCallHandler: NSObject, INStartCallIntentHandling {
    static let activityContactKey = "dev.socialhub.call-contact"

    func resolveContacts(for intent: INStartCallIntent) async -> [INStartCallContactResolutionResult] {
        guard let recipients = intent.contacts, recipients.count == 1, let recipient = recipients.first else {
            return [INStartCallContactResolutionResult(personResolutionResult: .needsValue())]
        }
        let matches: [ContactEntity]
        if let identifier = recipient.customIdentifier {
            matches = await ContactEntities.find([identifier], callable: true)
        } else {
            guard !ContactShortcuts.folded(recipient.displayName).isEmpty else {
                return [INStartCallContactResolutionResult(personResolutionResult: .needsValue())]
            }
            matches = await ContactEntities.search(recipient.displayName, callable: true)
        }
        let exact = matches.filter { ContactShortcuts.folded($0.name) == ContactShortcuts.folded(recipient.displayName) }
        let people = (exact.isEmpty ? matches : exact).prefix(5).map { contact in
            INPerson(personHandle: INPersonHandle(value: contact.id, type: .unknown), nameComponents: nil,
                     displayName: contact.name, image: nil, contactIdentifier: nil, customIdentifier: contact.id)
        }
        let resolution: INPersonResolutionResult
        switch people.count {
        case 0: resolution = .unsupported()
        case 1: resolution = .success(with: people[0])
        default: resolution = .disambiguation(with: people)
        }
        return [INStartCallContactResolutionResult(personResolutionResult: resolution)]
    }

    func handle(intent: INStartCallIntent) async -> INStartCallIntentResponse {
        guard intent.destinationType == .normal || intent.destinationType == .unknown,
              intent.callCapability != .videoCall,
              let people = intent.contacts, people.count == 1,
              let identifier = people.first?.customIdentifier,
              !(await ContactEntities.find([identifier], callable: true)).isEmpty else {
            return INStartCallIntentResponse(code: .failure, userActivity: nil)
        }
        let activity = NSUserActivity(activityType: "INStartCallIntent")
        activity.userInfo = [Self.activityContactKey: identifier]
        return INStartCallIntentResponse(code: .continueInApp, userActivity: activity)
    }
}
#endif

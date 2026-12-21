// i18n-ignore-file: App Intents metadata must be static LocalizedStringResource literals. Each one
// names its shared catalog key (settings.spotlight*), so the shown text comes from
// Localizable.xcstrings like every L10n string; Siri phrases are translated in AppShortcuts.xcstrings.
//
// On-device contact entities and shortcuts for calling through SocialHub.
// Web counterpart: none (system search and Siri are native-only).
import AppIntents
import SocialHubKit
import SwiftUI

/// A call recipient has the same stable account-scoped ID as its Spotlight record.
struct CallableContactEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("settings.spotlightContactType", defaultValue: "SocialHub contact"))
    static let defaultQuery = CallableContactQuery()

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

struct CallableContactQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [CallableContactEntity] {
        await ContactEntities.find(identifiers)
    }

    func entities(matching string: String) async throws -> [CallableContactEntity] {
        await ContactEntities.search(string)
    }

    func suggestedEntities() async throws -> [CallableContactEntity] {
        await ContactEntities.search(nil)
    }
}

@MainActor
enum ContactEntities {
    private static func snapshot() async -> SpotlightSearch.Snapshot? {
        guard let model = ContactActions.shared.model, model.spotlightEnabled, !model.appLock.settings.enabled,
              ProtectedData.available, let live = model.guest.live else { return nil }
        await live.start()
        guard model.guest.live === live, live.isSignedIn, model.spotlightEnabled, !model.appLock.settings.enabled,
              ProtectedData.available else { return nil }
        model.restoreFeedCache()
        return model.spotlightSnapshot
    }

    static func find(_ identifiers: [String]) async -> [CallableContactEntity] {
        guard let snapshot = await snapshot() else { return [] }
        return identifiers.compactMap { id in
            guard let unscoped = snapshot.resolve(id), let entry = snapshot.entries[unscoped],
                  entry.canCallInSocialHub else { return nil }
            return entity(entry, id: id)
        }
    }

    static func search(_ text: String?) async -> [CallableContactEntity] {
        guard let snapshot = await snapshot() else { return [] }
        let entries = snapshot.entries.values.filter(\.canCallInSocialHub)
        let matches = text.map { ContactShortcuts.matches(entries, query: $0) } ?? ContactShortcuts.suggested(entries)
        return matches.compactMap { entry in
            snapshot.scope(entry.identifier).map { entity(entry, id: $0) }
        }
    }

    private static func entity(_ entry: SpotlightEntry, id: String) -> CallableContactEntity {
        CallableContactEntity(id: id, name: entry.title, subtitle: entry.text.isEmpty ? nil : entry.text,
                              image: SpotlightSearch.thumbnailData(entry))
    }

    static func call(_ id: String) async throws {
        guard let model = ContactActions.shared.model else { throw CancellationError() }
        try await model.callIndexedContact(id)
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
        try await ContactEntities.call(contact.id)
        return .result()
    }
}

/// Siri calling phrases, refreshed when the available recipients change.
struct SocialHubShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CallContactIntent(),
                    phrases: ["Call \(\.$contact) in \(.applicationName)",
                              "Call \(\.$contact) with \(.applicationName)",
                              "Call someone in \(.applicationName)"],
                    shortTitle: LocalizedStringResource("settings.spotlightCallShort", defaultValue: "Call"),
                    systemImageName: "phone")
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
        let matches: [CallableContactEntity]
        if let identifier = recipient.customIdentifier {
            matches = await ContactEntities.find([identifier])
        } else {
            guard !ContactShortcuts.folded(recipient.displayName).isEmpty else {
                return [INStartCallContactResolutionResult(personResolutionResult: .needsValue())]
            }
            matches = await ContactEntities.search(recipient.displayName)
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
              !(await ContactEntities.find([identifier])).isEmpty else {
            return INStartCallIntentResponse(code: .failure, userActivity: nil)
        }
        let activity = NSUserActivity(activityType: "INStartCallIntent")
        activity.userInfo = [Self.activityContactKey: identifier]
        return INStartCallIntentResponse(code: .continueInApp, userActivity: activity)
    }
}
#endif

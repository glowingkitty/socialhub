// i18n-ignore-file: App Intents metadata must be static LocalizedStringResource literals. Each one
// names its shared catalog key (settings.spotlight*), so the shown text comes from
// Localizable.xcstrings like every L10n string; Siri phrases are translated in AppShortcuts.xcstrings.
//
// SocialHub contacts for Siri, Shortcuts and Spotlight (iPhone, iPad and Mac): a contact entity
// that Spotlight's index points at (SpotlightSearch.swift), its query over the indexed contacts
// only, and three actions: open the profile, message (opens the one-to-one chat) and call (the
// app's normal call, through CallKit on iPhone and iPad). Nothing is offered while the Privacy
// setting "Show SocialHub in Spotlight" is off, while app lock is on or when signed out: the
// contact list is then empty.
//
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
    let nickname: String?
    let image: Data?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)",
                              subtitle: nickname.map { "\($0)" },
                              image: image.map { DisplayRepresentation.Image(data: $0) })
    }
}

struct ContactEntityQuery: EntityStringQuery {
    func entities(for identifiers: [ContactEntity.ID]) async throws -> [ContactEntity] {
        await ContactEntities.find(identifiers)
    }

    func entities(matching string: String) async throws -> [ContactEntity] {
        await ContactEntities.matching(string)
    }

    func suggestedEntities() async throws -> [ContactEntity] {
        await ContactEntities.suggested()
    }
}

/// The contacts the intents may use: those in the Spotlight index, or (when Siri starts the app
/// in the background before a window exists) the same list computed from the model.
@MainActor
enum ContactEntities {
    static func contacts() -> [SpotlightEntry] {
        let indexed = SpotlightSearch.shared.contacts
        if !indexed.isEmpty { return indexed }
        guard let model = ContactActions.shared.model else { return [] }
        return model.spotlightSnapshot.entries.values.filter { $0.kind == .contact }
    }

    static func find(_ identifiers: [String]) -> [ContactEntity] {
        let all = contacts()
        return identifiers.compactMap { id in all.first { $0.id == id } }.map { entity($0) }
    }

    static func matching(_ text: String) -> [ContactEntity] {
        ContactShortcuts.matches(contacts(), query: text).map { entity($0) }
    }

    static func suggested() -> [ContactEntity] {
        ContactShortcuts.suggested(contacts()).map { entity($0) }
    }

    static func entity(_ entry: SpotlightEntry, withImage: Bool = true) -> ContactEntity {
        ContactEntity(id: entry.id, name: entry.title, nickname: entry.nickname,
                      image: withImage ? SpotlightSearch.thumbnailData(entry) : nil)
    }
}

/// Runs a contact action in the app: at once when the model is ready, else when it attaches.
@MainActor
final class ContactActions {
    static let shared = ContactActions()
    private(set) weak var model: AppModel?
    private var pending: ContactShortcuts.Action?

    func attach(_ model: AppModel) {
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
        ContactActions.shared.perform(.open(target.id))
        return .result()
    }
}

struct MessageContactIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("settings.spotlightMessageAction", defaultValue: "Message contact")
    static let openAppWhenRun: Bool = true

    @Parameter(title: LocalizedStringResource("settings.spotlightContactParameter", defaultValue: "Contact"))
    var contact: ContactEntity

    init() {}
    init(contact: ContactEntity) { self.contact = contact }

    @MainActor
    func perform() async throws -> some IntentResult {
        ContactActions.shared.perform(.message(contact.id))
        return .result()
    }
}

struct CallContactIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("settings.spotlightCallAction", defaultValue: "Call contact")
    static let openAppWhenRun: Bool = true

    @Parameter(title: LocalizedStringResource("settings.spotlightContactParameter", defaultValue: "Contact"))
    var contact: ContactEntity

    @Parameter(title: LocalizedStringResource("settings.spotlightVideoParameter", defaultValue: "Video call"),
               default: false)
    var video: Bool

    init() {}
    init(contact: ContactEntity, video: Bool = false) {
        self.contact = contact
        self.video = video
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        ContactActions.shared.perform(.call(contact.id, video: video))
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

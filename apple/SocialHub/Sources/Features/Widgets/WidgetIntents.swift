// i18n-ignore-file: App Intents metadata must be static LocalizedStringResource literals; each names
// its shared catalog key (widgets.callIntent*), so the text comes from Localizable.xcstrings.
//
// The Recent chats widget's call button (docs/specs/widgets.md "Call and message"): an interactive
// widget button that opens SocialHub and starts the app's normal call to that person, through
// CallKit on iPhone and iPad (the same `ContactActions` path as Siri and Spotlight's Call). The file
// is in the app and in the widget extension; the system runs `perform` in the app (it opens the
// app, so the device is unlocked). With SocialHub app lock on, the chat opens instead and no call
// starts. A URL never starts a call (`WidgetLink` has no call link).
//
// Web counterpart: none (widgets are native-only).
import AppIntents
import SocialHubKit

struct WidgetCallIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("widgets.callIntent", defaultValue: "Call from a widget")
    static let openAppWhenRun: Bool = true
    static let isDiscoverable: Bool = false

    @Parameter(title: LocalizedStringResource("widgets.callIntentContact", defaultValue: "Contact"))
    var personId: String

    init() {}
    init(personId: String) { self.personId = personId }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !SOCIALHUB_WIDGET
        ContactActions.shared.perform(.call(personId, video: false))
        #endif
        return .result()
    }
}

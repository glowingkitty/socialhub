// Settings → Appearance → Language: "System default" (the device's language, including the
// per-app language in iOS Settings) or one of the app's languages, each in its own language.
// Web counterpart: frontend/src/lib/components/LanguageSetting.tsx.
import SwiftUI
import SocialHubKit

struct LanguageSettingView: View {
    @State private var selection: String = L10n.preference ?? "system"

    var body: some View {
        let system = L10n.languages.first { $0.code == L10n.systemLanguage() }?.name ?? L10n.languages[0].name
        // A row with the current language that opens the choices (web LanguageSetting.tsx).
        SettingsValueRow(icon: .language, label: L10n.Language.label,
                         options: [SettingsChoice("system", .auto, L10n.Language.systemWithCurrent(language: system))]
                            + L10n.languages.map { SettingsChoice($0.code, .language, $0.name) },
                         selection: selection, identifier: "language",
                         display: selection == "system" ? L10n.Settings.psLanguageAuto : nil) { value in
            selection = value
            L10n.setPreference(value == "system" ? nil : value)
        }
    }
}

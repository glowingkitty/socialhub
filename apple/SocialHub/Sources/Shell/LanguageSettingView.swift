// Settings → Appearance → Language: "System default" (the device's language, including the
// per-app language in iOS Settings) or one of the app's languages, each in its own language.
// Web counterpart: frontend/src/lib/components/LanguageSetting.tsx.
import SwiftUI
import SocialHubKit

struct LanguageSettingView: View {
    @Environment(\.theme) private var theme
    @State private var selection: String = L10n.preference ?? "system"

    var body: some View {
        let system = L10n.languages.first { $0.code == L10n.systemLanguage() }?.name ?? L10n.languages[0].name
        VStack(alignment: .leading, spacing: 8) {
            ChoiceRow(title: L10n.Language.label,
                      options: [("system", L10n.Language.systemWithCurrent(language: system))] + L10n.languages.map { ($0.code, $0.name) },
                      selection: $selection, identifier: "language")
            Text(L10n.Language.hint).font(.lexend(12)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: selection) { _, value in
            L10n.setPreference(value == "system" ? nil : value)
        }
    }
}

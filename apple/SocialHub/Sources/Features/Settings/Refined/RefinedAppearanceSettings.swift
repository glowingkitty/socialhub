// Settings → Appearance, refined: the look, then language and maps, each a row with its current choice.
//
// Web counterparts: frontend/src/lib/components/refined-settings/AppearanceSettings.tsx,
// LanguageSetting.tsx, MapsAppSetting.tsx
import SwiftUI
import SocialHubKit

struct RefinedAppearancePage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        RefinedSettingsBlock(title: L10n.Settings.psLook, identifier: "appearance-look") {
            RefinedSettingsPickRow(glyph(model.settings.appearance), L10n.Settings.psTheme,
                                   options: DemoSettings.Appearance.allCases.map { RefinedChoice($0, glyph($0), $0.label) },
                                   selection: model.settings.appearance, identifier: "appearance-theme") { model.settings.appearance = $0 }
            RefinedSettingsPickRow(.palette, L10n.Settings.colorPalette,
                                   options: PaletteInfo.all.map { RefinedChoice($0.id, .palette, $0.name, detail: $0.description, swatch: $0.swatch) },
                                   selection: model.settings.palette, identifier: "appearance-palette") { model.settings.palette = $0 }
            RefinedSettingsPickRow(.card, L10n.Settings.peopleCardStyle, options: cards,
                                   selection: model.settings.profileCards, identifier: "appearance-cards") { model.settings.profileCards = $0 }
        }
        RefinedSettingsBlock(title: L10n.Settings.psLanguageRegion, more: [
            RefinedSettingsMore(label: L10n.Language.label, text: L10n.Language.hint),
            RefinedSettingsMore(label: L10n.Settings.mapsApp, text: L10n.Settings.mapsAppHint),
        ], identifier: "appearance-language") {
            RefinedLanguageSettingView()
            RefinedMapsAppSettingView()
        }
    }

    private var cards: [RefinedChoice<DemoSettings.CardStyle>] {
        [RefinedChoice(.background, .card, L10n.Settings.psCardBackground, detail: L10n.Settings.cardBackgroundPortrait),
         RefinedChoice(.portrait, .card, L10n.Settings.psCardPortrait, detail: L10n.Settings.cardFullPortrait)]
    }

    private func glyph(_ value: DemoSettings.Appearance) -> SettingsGlyph {
        switch value {
        case .light: .sun
        case .dark: .moon
        default: .auto
        }
    }
}

struct RefinedLanguageSettingView: View {
    @State private var selection: String = L10n.preference ?? "system"

    var body: some View {
        let system = L10n.languages.first { $0.code == L10n.systemLanguage() }?.name ?? L10n.languages[0].name
        RefinedSettingsPickRow(.language, L10n.Language.label,
                         options: [RefinedChoice("system", .auto, L10n.Language.systemWithCurrent(language: system))]
                            + L10n.languages.map { RefinedChoice($0.code, .language, $0.name) },
                         selection: selection, identifier: "language",
                         display: selection == "system" ? L10n.Settings.psLanguageAuto : nil) { value in
            selection = value
            L10n.setPreference(value == "system" ? nil : value)
        }
    }
}

struct RefinedMapsAppSettingView: View {
    @State private var selection: MapsApp = MapsApp.stored()

    var body: some View {
        RefinedSettingsPickRow(.map, L10n.Settings.mapsApp,
                         options: [RefinedChoice(MapsApp.google, .map, L10n.Chats.placeGoogleMaps, image: "map-googlemaps"),
                                   RefinedChoice(MapsApp.apple, .map, L10n.Chats.placeAppleMaps, image: "map-apple")],
                         selection: selection, identifier: "maps-app") { value in
            selection = value
            MapsApp.store(value)
        }
    }
}

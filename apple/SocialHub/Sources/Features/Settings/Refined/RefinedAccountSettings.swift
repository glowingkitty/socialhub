// Settings → Account and profile, and the short pages that sit inside another one: data (in Storage),
// legal documents and About (in Legal). Refined design; today's are in `Shell/DemoMenu.swift`.
//
// Web counterpart: frontend/src/lib/components/refined-settings/RefinedSettings.tsx
import SwiftUI
import SocialHubKit

struct RefinedDataPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let close: () -> Void

    var body: some View {
        RefinedSettingsBlock(title: L10n.Settings.psContacts, identifier: "data-contacts") {
            RefinedSettingsRow(.plus, L10n.Settings.addContact, identifier: "menu-add-contact") { goToAddContact() }
            if !model.guest.isLive {
                RefinedSettingsRow(.reset, L10n.Settings.contactRecovery, identifier: "menu-contact-recovery") {
                    goToAddContact { AddContactLaunch.shared.recoverContacts = true }
                }
            }
        }
    }

    private func goToAddContact(_ prepare: () -> Void = {}) {
        close()
        prepare()
        model.prepareSwitch(to: .addContact)
        animate(reduced, Motion.page(reduced:)) { model.select(.addContact) }
    }
}

struct RefinedLegalPage: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void

    var body: some View {
        RefinedSettingsBlock(title: L10n.Settings.psDocuments, identifier: "legal-documents") {
            ForEach(LegalDoc.allCases) { doc in
                RefinedSettingsRow(.doc, doc.title, identifier: "menu-legal-\(doc.rawValue)") {
                    close()
                    model.guest.legalDoc = doc
                }
            }
        }
    }
}

struct RefinedAboutPage: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void

    var body: some View {
        RefinedSettingsNote(L10n.Settings.aboutText)
        RefinedSettingsBlock(title: L10n.Settings.psDemoTools, identifier: "about-tools") {
            if !model.guest.isLive {
                RefinedSettingsPickRow(.group, L10n.Settings.samplePopulation,
                                       options: model.fixtures.populationOptions.map { RefinedChoice($0, .group, L10n.Settings.populationCount(count: $0)) },
                                       selection: model.settings.nearbyPeople, identifier: "population") { model.settings.nearbyPeople = $0 }
            }
            RefinedSettingsRow(.search, L10n.Shell.searchThisSection, arrow: false, identifier: "search-this-section") {
                close()
                model.overlay = .filter
            }
        }
        if !model.guest.isLive {
            RefinedSettingsBlock(title: L10n.Settings.psDemoData, identifier: "about-demo") {
                RefinedSettingsRow(.reset, L10n.Settings.resetDemo, detail: L10n.Settings.psResetDetail, arrow: false, identifier: "reset-demo") {
                    close()
                    model.resetDemo()
                }
            }
        }
        // The credits the licences of the transcription models ask for.
        TranscriptionCreditsView().padding(.horizontal, 4)
    }
}

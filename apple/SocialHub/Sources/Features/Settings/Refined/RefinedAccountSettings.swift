// Settings → Account and profile, and the short pages that sit inside another one: data (in Storage),
// legal documents and About (in Legal). Refined design; today's are in `Shell/DemoMenu.swift`.
//
// Web counterpart: frontend/src/lib/components/refined-settings/RefinedSettings.tsx
import SwiftUI
import SocialHubKit

struct RefinedAccountPage: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void
    let openProfile: () -> Void
    let openModeration: () -> Void

    var body: some View {
        let signedIn = model.guest.live?.isSignedIn == true
        RefinedSettingsBlock(title: L10n.Settings.psProfile, identifier: "account-profile") {
            if model.guest.isLive && !signedIn {
                RefinedSettingsRow(.signOut, L10n.Settings.logIn, arrow: false, identifier: "menu-log-in") {
                    close()
                    model.guest.signupTab = "Log in" // i18n-ignore: tab id
                    model.guest.signupOpen = true
                }
            }
            RefinedSettingsRow(.edit, L10n.Settings.editProfile, identifier: "menu-edit-profile", action: openProfile)
            if signedIn, !model.guest.username.isEmpty {
                RefinedValueRow(tile: .glyph(.person), title: OwnAbout.settingsUsername(model.guest.username),
                                detail: L10n.Settings.psUsernameDetail, value: "", identifier: "settings-username")
            }
        }
        if signedIn || !model.guest.isLive {
            RefinedSettingsBlock(title: L10n.Settings.psAccountSection, identifier: "account-account") {
                if signedIn {
                    RefinedSettingsRow(.device, L10n.Settings.linkDevice, identifier: "menu-link-device") {
                        close()
                        model.deviceApprovalCode = ""
                    }
                    RefinedSettingsRow(.signOut, L10n.Settings.logOut, arrow: false, identifier: "menu-sign-out") {
                        close()
                        model.requestSignOut()
                    }
                }
                // Only here, never on posts or the profile.
                RefinedSettingsRow(.flag, L10n.Settings.moderationStatus, identifier: "menu-moderation-status", action: openModeration)
            }
        }
    }
}

struct RefinedDataPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let close: () -> Void

    var body: some View {
        RefinedSettingsBlock(title: L10n.Settings.psYourData, identifier: "data-export") {
            RefinedSettingsRow(.export, L10n.Settings.exportMyData, detail: L10n.Settings.psExportDetail, identifier: "menu-export-data") {
                close()
                model.guest.privacySheet = .export(auto: false)
            }
        }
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

// Settings → Security, refined: account protection, password and passkeys, devices, and the app lock. Every
// change keeps its confirmation: the sheets in Features/Security and the actions in AppModel+Security.
//
// Web counterparts: frontend/src/lib/components/refined-settings/SecuritySettings.tsx, AccountProtection.tsx
import SwiftUI
import SocialHubKit

struct RefinedSecuritySettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var devices: [SecurityDevice]?
    @State private var recovery: RecoveryStatus?
    @State private var protection: AccountProtection?
    @State private var backupCount: Int?
    @State private var passkeys: [SecurityPasskey] = []
    @State private var error = ""

    private var hasAccountSections: Bool { model.securityAccount != nil || model.securityDemo }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if hasAccountSections {
                if let protection {
                    RefinedNotice(text: headline(protection), warning: protection.level == .risk)
                        .accessibilityIdentifier("protection-summary-\(protection.level.rawValue)")
                }
                protectionSection
                passwordSection
                devicesSection
            } else {
                RefinedNotice(text: SecurityCopy.guestNote)
                    .accessibilityIdentifier("security-guest-note")
            }
            RefinedAppLockSettingsView()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("security-settings")
        .task(id: model.securityRevision) { await load() }
    }

    private func load() async {
        guard hasAccountSections else { return }
        do {
            devices = try await model.securityDevices()
            recovery = try await model.recoveryStatus()
            passkeys = try await model.securityPasskeys()
            backupCount = try await model.securityBackupCodeCount()
            protection = try await model.accountProtection()
            error = ""
        } catch {
            self.error = CoreErrors.message(error, fallback: L10n.Settings.devicesLoadFailed)
        }
    }

    private func headline(_ protection: AccountProtection) -> String {
        switch protection.level {
        case .good: ProtectionCopy.protected
        case .risk: ProtectionCopy.atRisk
        case .partly: ProtectionCopy.partly
        }
    }

    // MARK: Account protection

    private var protectionSection: some View {
        RefinedSettingsBlock(title: ProtectionCopy.title, more: [
            RefinedSettingsMore(label: ProtectionCopy.factorTitle, text: ProtectionCopy.factorNote),
            RefinedSettingsMore(label: SecurityCopy.recoveryTitle, text: L10n.Settings.securityRecoveryNone),
            RefinedSettingsMore(label: L10n.Settings.backupCodesTitle, text: L10n.Settings.backupCodesNote),
        ], status: error, identifier: "security-protection") {
            RefinedSecondFactorChoiceView(protection: protection, error: $error)
            RefinedSettingsSheetRow(.key, SecurityCopy.recoveryTitle,
                             value: recovery.map { $0.recoveryKey ? L10n.Settings.psKeySaved : L10n.Settings.psNone } ?? "…",
                             identifier: "security-recovery") { close in
                recoverySheet(close)
            }
            RefinedSettingsSheetRow(.codes, L10n.Settings.backupCodesTitle,
                             value: backupCount.map { L10n.Settings.psCodesLeft(count: $0) } ?? "…",
                             identifier: "security-backup-codes") { close in
                backupSheet(close)
            }
        }
    }

    // The security dialogs are a layer under presented sheets (AppShell), so a sheet closes
    // before its action opens one.
    private func recoverySheet(_ close: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let recovery {
                RefinedSettingsNote(recovery.recoveryKey ? SecurityCopy.recoveryHave : SecurityCopy.recoveryNone)
                    .accessibilityIdentifier("security-recovery-status")
                RefinedSmallButton(title: recovery.recoveryKey ? SecurityCopy.recoveryReplace : SecurityCopy.recoveryCreate,
                              identifier: "security-recovery-create") {
                    close()
                    Task { if let message = await model.runSecurity(.createRecoveryKey) { error = message } }
                }
                if recovery.recoveryKey {
                    RefinedSmallButton(title: SecurityCopy.recoveryRemove, identifier: "security-recovery-remove") {
                        close()
                        Task { if let message = await model.runSecurity(.removeRecoveryKey) { error = message } }
                    }
                }
            } else {
                ProgressView()
            }
        }
    }

    private func backupSheet(_ close: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            RefinedSettingsNote(L10n.Settings.backupCodesNote)
            if let backupCount {
                RefinedSettingsNote(L10n.Settings.backupCodesRemaining(count: backupCount))
                RefinedSmallButton(title: backupCount == 0 ? L10n.Settings.backupCodesCreate : L10n.Settings.backupCodesReplace,
                              identifier: "backup-codes-generate") {
                    close()
                    if backupCount > 0 {
                        model.securitySheet = .backupReplace
                    } else {
                        Task { if let message = await model.runSecurity(.replaceBackupCodes) { error = message } }
                    }
                }
            }
        }
    }

    // MARK: Devices

    private var devicesSection: some View {
        RefinedSettingsBlock(title: SecurityCopy.devicesTitle, more: [
            RefinedSettingsMore(label: SecurityCopy.devicesTitle, text: SecurityCopy.devicesNote),
            RefinedSettingsMore(label: SecurityCopy.signOut, text: SecurityCopy.signOutSmallPrint),
            RefinedSettingsMore(label: SecurityCopy.alertsTitle, text: SecurityCopy.alertsNote, identifier: "security-alerts-note"),
        ], identifier: "security-devices-section") {
            RefinedSettingsSheetRow(.device, L10n.Settings.signedInDevices,
                             value: devices.map { String($0.count) } ?? "…", identifier: "security-devices-row") { close in
                VStack(alignment: .leading, spacing: 10) {
                    if let devices {
                        VStack(spacing: 0) {
                            ForEach(devices) { device in deviceRow(device, close: close) }
                        }
                        .accessibilityIdentifier("security-devices")
                        if devices.contains(where: { !$0.current }) {
                            RefinedSmallButton(title: SecurityCopy.signOutOthers, identifier: "security-sign-out-others") {
                                close()
                                model.securitySheet = .signOutOthers
                            }
                        }
                    } else if error.isEmpty {
                        ProgressView().padding(.vertical, 8)
                    }
                    if !error.isEmpty {
                        Text(error).font(RefinedText.small).foregroundStyle(theme.error)
                            .accessibilityIdentifier("security-error")
                    }
                }
            }
        }
    }

    private func deviceRow(_ device: SecurityDevice, close: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(device.label).font(RefinedText.caption).foregroundStyle(theme.ink)
                    if device.current && device.label != SecurityCopy.thisDevice {
                        Text(SecurityCopy.thisDevice)
                            .font(RefinedText.smallStrong).foregroundStyle(theme.inverse)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Capsule().fill(theme.accent))
                    }
                }
                Text(SecurityCopy.deviceLine(device)).font(RefinedText.small).foregroundStyle(theme.muted)
            }
            Spacer(minLength: 8)
            if !device.current {
                RefinedSmallButton(title: SecurityCopy.signOut, name: L10n.Settings.securitySignOutDevice(device: device.label),
                                   identifier: "security-sign-out-\(device.id)") {
                    close()
                    model.securitySheet = .signOut(device)
                }
            }
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("security-device-\(device.id)")
    }

    // MARK: Password and passkeys

    private var passwordSection: some View {
        RefinedSettingsBlock(title: SecurityCopy.passwordTitle, identifier: "security-password") {
            RefinedSettingsRow(.key, SecurityCopy.changePassword, identifier: "security-change-password") {
                model.securitySheet = .changePassword
            }
            RefinedSettingsRow(.findMe, SecurityCopy.addPasskey, arrow: false, identifier: "security-add-passkey") {
                Task { if let message = await model.runSecurity(.addPasskey) { model.notify(message) } }
            }
            if !passkeys.isEmpty {
                RefinedSettingsSheetRow(.findMe, L10n.Settings.psPasskeysRow, value: String(passkeys.count),
                                 identifier: "security-passkeys") { close in
                    VStack(spacing: 0) {
                        ForEach(Array(passkeys.enumerated()), id: \.element.id) { index, key in
                            let label = key.name ?? L10n.Settings.passkeyDefault(number: String(index + 1))
                            VStack(alignment: .leading, spacing: 6) {
                                Text(label).font(RefinedText.caption).foregroundStyle(theme.ink)
                                HStack(spacing: 8) {
                                    RefinedSmallButton(title: L10n.Settings.passkeyRename, identifier: "passkey-rename") {
                                        close()
                                        model.securitySheet = .passkey(key, label: label, rename: true)
                                    }
                                    RefinedSmallButton(title: L10n.Settings.passkeyRemove, identifier: "passkey-remove") {
                                        close()
                                        model.securitySheet = .passkey(key, label: label, rename: false)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                        }
                    }
                }
            }
            if model.securityAccount != nil, let protection, protection.authenticatorEnrolled,
               let email = protection.email {
                RefinedSettingsRow(.device, L10n.Onboarding.resetWithAuthenticator, identifier: "security-authenticator-reset") {
                    model.securitySheet = .authenticatorReset(email)
                }
            }
        }
    }
}

/// App lock: on/off, when, and what unlocks it (this device only).
struct RefinedAppLockSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let lock = model.appLock
        RefinedSettingsBlock(title: SecurityCopy.appLockTitle, more: [
            RefinedSettingsMore(label: SecurityCopy.appLockTitle, text: SecurityCopy.appLockAppleNote),
        ], status: !lock.error.isEmpty && !lock.locked ? lock.error : "", identifier: "app-lock-settings") {
            RefinedSettingsSwitch(.lock, SecurityCopy.appLockSwitch, isOn: lock.settings.enabled, identifier: "app-lock-switch") { next in
                Task { await lock.setEnabled(next) }
            }
            RefinedSettingsPickRow(.clock, SecurityCopy.appLockAfter,
                             options: AppLockAfter.allCases.map { RefinedChoice($0, .clock, $0.label) },
                             selection: lock.settings.after, identifier: "app-lock-after") { lock.setAfter($0) }
                .opacity(lock.settings.enabled ? 1 : 0.6)
        }
    }
}

/// "Login on a new device" (`SecondFactorChoice`): a radio group; changing it may ask "Confirm it’s
/// you" (the re-auth sheet runs the change again).
struct RefinedSecondFactorChoiceView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let protection: AccountProtection?
    @Binding var error: String

    // A row with the current step that opens the three choices (owner, 23 Dec 2026; web
    // SecondFactorChoice). The authenticator setup and the "turn off" warning keep their sheets.
    var body: some View {
        RefinedSettingsSheetRow(.device, ProtectionCopy.factorTitle,
                         value: protection.map { ProtectionCopy.factorLabel($0.secondFactor) } ?? "…",
                         identifier: "second-factor") { close in
            RefinedSettingsChoices(label: ProtectionCopy.factorTitle,
                               options: SecondFactor.allCases.map { method in
                                   RefinedChoice(method, glyph(method), ProtectionCopy.factorLabel(method),
                                                  detail: ProtectionCopy.factorOptionNote(method), danger: method == .off)
                               },
                               selection: protection?.secondFactor ?? .email,
                               identify: { "second-factor-\($0.rawValue)" }) { method in
                close()
                // After the choices sheet has gone, so a setup or warning sheet can show.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    choose(method)
                }
            }
        }
        .disabled(protection == nil)
    }

    private func glyph(_ method: SecondFactor) -> SettingsGlyph {
        switch method {
        case .email: .mail
        case .authenticator: .device
        case .off: .block
        }
    }

    private func choose(_ method: SecondFactor) {
        guard let protection, method != protection.secondFactor else { return }
        Haptics.tap()
        switch method {
        case .off: model.securitySheet = .secondFactorOff
        case .authenticator where !protection.authenticatorEnrolled: model.securitySheet = .authenticatorSetup
        default:
            Task { if let message = await model.runSecurity(.setSecondFactor(method, password: nil)) { error = message } }
        }
    }
}

// Settings → Security (docs/specs/account-security.md "UI"): Account protection, Devices, Password
// and passkeys, Login on a new device, Recovery key, Security alerts and App lock, with the same copy as the web. Accounts read the
// live core; guests see App lock and a note; the fixture demo shows two sample devices and acts
// locally. Dialogs are in SecuritySheets.swift, actions in AppModel+Security.swift.
//
// Web counterparts: frontend/src/lib/components/SecuritySettings.tsx, SecuritySettings.css,
// frontend/src/lib/components/AccountProtection.tsx (ProtectionSummary, SecondFactorChoice),
// frontend/tests/flows/security-settings.spec.ts
import SwiftUI
import SocialHubKit

struct SecuritySettingsView: View {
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
        // Owner, 23 Dec 2026 (docs/specs/settings-design.md): one row per setting with its
        // state; lists and actions in sheets, explanations under "Learn more"; every
        // confirmation stays (web SecuritySettings.tsx).
        VStack(alignment: .leading, spacing: 18) {
            if hasAccountSections {
                if let protection {
                    SettingsNotice(text: headline(protection), warning: protection.level == .risk)
                        .accessibilityIdentifier("protection-summary-\(protection.level.rawValue)")
                }
                protectionSection
                passwordSection
                devicesSection
            } else {
                SettingsNotice(text: SecurityCopy.guestNote)
                    .accessibilityIdentifier("security-guest-note")
            }
            AppLockSettingsView()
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

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.lexend(14.4)).foregroundStyle(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Account protection

    private var protectionSection: some View {
        SettingsSection(icon: .shield, title: ProtectionCopy.title, more: [
            SettingsMore(label: ProtectionCopy.factorTitle, text: ProtectionCopy.factorNote),
            SettingsMore(label: SecurityCopy.recoveryTitle, text: L10n.Settings.securityRecoveryNone),
            SettingsMore(label: L10n.Settings.backupCodesTitle, text: L10n.Settings.backupCodesNote),
        ], status: error, identifier: "security-protection") {
            SecondFactorChoiceView(protection: protection, error: $error)
            SettingsSheetRow(icon: .key, label: SecurityCopy.recoveryTitle,
                             value: recovery.map { $0.recoveryKey ? L10n.Settings.psKeySaved : L10n.Settings.psNone } ?? "…",
                             identifier: "security-recovery") { close in
                recoverySheet(close)
            }
            SettingsSheetRow(icon: .codes, label: L10n.Settings.backupCodesTitle,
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
                note(recovery.recoveryKey ? SecurityCopy.recoveryHave : SecurityCopy.recoveryNone)
                    .accessibilityIdentifier("security-recovery-status")
                ProfileButton(title: recovery.recoveryKey ? SecurityCopy.recoveryReplace : SecurityCopy.recoveryCreate,
                              kind: .outline, identifier: "security-recovery-create") {
                    close()
                    Task { if let message = await model.runSecurity(.createRecoveryKey) { error = message } }
                }
                if recovery.recoveryKey {
                    ProfileButton(title: SecurityCopy.recoveryRemove, kind: .outline, identifier: "security-recovery-remove") {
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
            note(L10n.Settings.backupCodesNote)
            if let backupCount {
                note(L10n.Settings.backupCodesRemaining(count: backupCount))
                ProfileButton(title: backupCount == 0 ? L10n.Settings.backupCodesCreate : L10n.Settings.backupCodesReplace,
                              kind: .outline, identifier: "backup-codes-generate") {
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
        SettingsSection(icon: .device, title: SecurityCopy.devicesTitle, more: [
            SettingsMore(label: SecurityCopy.devicesTitle, text: SecurityCopy.devicesNote),
            SettingsMore(label: SecurityCopy.signOut, text: SecurityCopy.signOutSmallPrint),
            SettingsMore(label: SecurityCopy.alertsTitle, text: SecurityCopy.alertsNote, identifier: "security-alerts-note"),
        ], identifier: "security-devices-section") {
            SettingsSheetRow(icon: .device, label: L10n.Settings.signedInDevices,
                             value: devices.map { String($0.count) } ?? "…", identifier: "security-devices-row") { close in
                VStack(alignment: .leading, spacing: 10) {
                    if let devices {
                        VStack(spacing: 0) {
                            ForEach(devices) { device in deviceRow(device, close: close) }
                        }
                        .accessibilityIdentifier("security-devices")
                        if devices.contains(where: { !$0.current }) {
                            ProfileButton(title: SecurityCopy.signOutOthers, kind: .outline, identifier: "security-sign-out-others") {
                                close()
                                model.securitySheet = .signOutOthers
                            }
                        }
                    } else if error.isEmpty {
                        ProgressView().padding(.vertical, 8)
                    }
                    if !error.isEmpty {
                        Text(error).font(.lexend(12.8, .semibold)).foregroundStyle(theme.accent)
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
                    Text(device.label).font(.lexend(14, .semibold)).foregroundStyle(theme.ink)
                    if device.current && device.label != SecurityCopy.thisDevice {
                        Text(SecurityCopy.thisDevice)
                            .font(.lexend(11.2, .medium)).foregroundStyle(theme.inverse)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Capsule().fill(theme.accent))
                    }
                }
                Text(SecurityCopy.deviceLine(device)).font(.lexend(12)).foregroundStyle(theme.muted)
            }
            Spacer(minLength: 8)
            if !device.current {
                Button { close(); model.securitySheet = .signOut(device) } label: {
                    Text(SecurityCopy.signOut).font(.lexend(13, .medium)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(theme.surfaceSoft))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Settings.securitySignOutDevice(device: device.label))
                .accessibilityIdentifier("security-sign-out-\(device.id)")
            }
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("security-device-\(device.id)")
    }

    // MARK: Password and passkeys

    private var passwordSection: some View {
        SettingsSection(icon: .key, title: SecurityCopy.passwordTitle, identifier: "security-password") {
            SettingsRow(.key, SecurityCopy.changePassword, identifier: "security-change-password") {
                model.securitySheet = .changePassword
            }
            SettingsRow(.findMe, SecurityCopy.addPasskey, arrow: false, identifier: "security-add-passkey") {
                Task { if let message = await model.runSecurity(.addPasskey) { model.notify(message) } }
            }
            if !passkeys.isEmpty {
                SettingsSheetRow(icon: .findMe, label: L10n.Settings.psPasskeysRow, value: String(passkeys.count),
                                 identifier: "security-passkeys") { close in
                    VStack(spacing: 0) {
                        ForEach(Array(passkeys.enumerated()), id: \.element.id) { index, key in
                            let label = key.name ?? L10n.Settings.passkeyDefault(number: String(index + 1))
                            VStack(alignment: .leading, spacing: 6) {
                                Text(label).font(.lexend(14, .semibold)).foregroundStyle(theme.ink)
                                HStack(spacing: 8) {
                                    ProfileButton(title: L10n.Settings.passkeyRename, kind: .outline, identifier: "passkey-rename") {
                                        close()
                                        model.securitySheet = .passkey(key, label: label, rename: true)
                                    }
                                    ProfileButton(title: L10n.Settings.passkeyRemove, kind: .outline, identifier: "passkey-remove") {
                                        close()
                                        model.securitySheet = .passkey(key, label: label, rename: false)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                            .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                        }
                    }
                }
            }
            if model.securityAccount != nil, let protection, protection.authenticatorEnrolled,
               let email = protection.email {
                SettingsRow(.device, L10n.Onboarding.resetWithAuthenticator, identifier: "security-authenticator-reset") {
                    model.securitySheet = .authenticatorReset(email)
                }
            }
        }
    }
}

/// App lock: on/off, when, and what unlocks it (this device only).
struct AppLockSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let lock = model.appLock
        SettingsSection(icon: .lock, title: SecurityCopy.appLockTitle, more: [
            SettingsMore(label: SecurityCopy.appLockTitle, text: SecurityCopy.appLockAppleNote),
        ], status: !lock.error.isEmpty && !lock.locked ? lock.error : "", identifier: "app-lock-settings") {
            SettingsSwitchRow(.lock, SecurityCopy.appLockSwitch, isOn: lock.settings.enabled, identifier: "app-lock-switch") { next in
                Task { await lock.setEnabled(next) }
            }
            SettingsValueRow(icon: .clock, label: SecurityCopy.appLockAfter,
                             options: AppLockAfter.allCases.map { SettingsChoice($0, .clock, $0.label) },
                             selection: lock.settings.after, identifier: "app-lock-after") { lock.setAfter($0) }
                .opacity(lock.settings.enabled ? 1 : 0.6)
        }
    }
}

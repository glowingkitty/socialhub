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
        VStack(alignment: .leading, spacing: 0) {
            if hasAccountSections {
                protectionSection
                devicesSection
                passwordSection
                SecondFactorChoiceView(protection: protection, error: $error)
                recoverySection
                backupSection
                alertsSection
            } else {
                Text(SecurityCopy.guestNote)
                    .font(.lexend(12.8)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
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

    private func heading(_ text: String, first: Bool = false) -> some View {
        Text(text)
            .font(.lexend(15.2, .bold))
            .foregroundStyle(theme.ink)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, first ? 0 : 18)
            .padding(.bottom, 6)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.lexend(12.8)).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Account protection

    @ViewBuilder private var protectionSection: some View {
        heading(ProtectionCopy.title, first: true)
        if let protection {
            ProtectionSummaryView(protection: protection)
        }
    }

    // MARK: Devices

    @ViewBuilder private var devicesSection: some View {
        heading(SecurityCopy.devicesTitle)
        note(SecurityCopy.devicesNote)
        if let devices {
            VStack(spacing: 0) {
                ForEach(devices) { device in deviceRow(device) }
            }
            .padding(.top, 6)
            .accessibilityIdentifier("security-devices")
            if devices.contains(where: { !$0.current }) {
                ProfileButton(title: SecurityCopy.signOutOthers, kind: .outline, identifier: "security-sign-out-others") {
                    model.securitySheet = .signOutOthers
                }
                .padding(.top, 10)
            }
            note(SecurityCopy.signOutSmallPrint).padding(.top, 8)
        } else if error.isEmpty {
            ProgressView().padding(.vertical, 8)
        }
        if !error.isEmpty {
            Text(error).font(.lexend(12.8, .semibold)).foregroundStyle(theme.accent)
                .accessibilityIdentifier("security-error")
        }
    }

    private func deviceRow(_ device: SecurityDevice) -> some View {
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
                Button { model.securitySheet = .signOut(device) } label: {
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

    @ViewBuilder private var passwordSection: some View {
        heading(SecurityCopy.passwordTitle)
        VStack(spacing: 0) {
            MenuRow(title: SecurityCopy.changePassword, trailing: "") { model.securitySheet = .changePassword }
                .accessibilityIdentifier("security-change-password")
            MenuRow(title: SecurityCopy.addPasskey, trailing: "") {
                Task { if let message = await model.runSecurity(.addPasskey) { model.notify(message) } }
            }
            .accessibilityIdentifier("security-add-passkey")
            if model.securityAccount != nil, let protection, protection.authenticatorEnrolled,
               let email = protection.email {
                MenuRow(title: L10n.Onboarding.resetWithAuthenticator, trailing: "") {
                    model.securitySheet = .authenticatorReset(email)
                }
                .accessibilityIdentifier("security-authenticator-reset")
            }
            ForEach(Array(passkeys.enumerated()), id: \.element.id) { index, key in
                let label = key.name ?? L10n.Settings.passkeyDefault(number: String(index + 1))
                VStack(alignment: .leading, spacing: 6) {
                    Text(label).font(.lexend(14, .semibold)).foregroundStyle(theme.ink)
                    HStack(spacing: 8) {
                        ProfileButton(title: L10n.Settings.passkeyRename, kind: .outline, identifier: "passkey-rename") {
                            model.securitySheet = .passkey(key, label: label, rename: true)
                        }
                        ProfileButton(title: L10n.Settings.passkeyRemove, kind: .outline, identifier: "passkey-remove") {
                            model.securitySheet = .passkey(key, label: label, rename: false)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            }

        }
    }

    // MARK: Recovery key

    @ViewBuilder private var recoverySection: some View {
        heading(SecurityCopy.recoveryTitle)
        if let recovery {
            note(recovery.recoveryKey ? SecurityCopy.recoveryHave : SecurityCopy.recoveryNone)
                .accessibilityIdentifier("security-recovery-status")
            VStack(spacing: 0) {
                MenuRow(title: recovery.recoveryKey ? SecurityCopy.recoveryReplace : SecurityCopy.recoveryCreate, trailing: "") {
                    Task { if let message = await model.runSecurity(.createRecoveryKey) { error = message } }
                }
                .accessibilityIdentifier("security-recovery-create")
                if recovery.recoveryKey {
                    MenuRow(title: SecurityCopy.recoveryRemove, trailing: "") {
                        Task { if let message = await model.runSecurity(.removeRecoveryKey) { error = message } }
                    }
                    .accessibilityIdentifier("security-recovery-remove")
                }
            }
            .padding(.top, 4)
        }
    }

    @ViewBuilder private var backupSection: some View {
        heading(L10n.Settings.backupCodesTitle)
        note(L10n.Settings.backupCodesNote)
        if let backupCount {
            note(L10n.Settings.backupCodesRemaining(count: backupCount))
            ProfileButton(title: backupCount == 0 ? L10n.Settings.backupCodesCreate : L10n.Settings.backupCodesReplace,
                          kind: .outline, identifier: "backup-codes-generate") {
                if backupCount > 0 {
                    model.securitySheet = .backupReplace
                } else {
                    Task { if let message = await model.runSecurity(.replaceBackupCodes) { error = message } }
                }
            }
        }
    }

    // MARK: Alerts

    @ViewBuilder private var alertsSection: some View {
        heading(SecurityCopy.alertsTitle)
        note(SecurityCopy.alertsNote).accessibilityIdentifier("security-alerts-note")
    }
}

/// App lock: on/off, when, and what unlocks it (this device only).
struct AppLockSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let lock = model.appLock
        VStack(alignment: .leading, spacing: 8) {
            Text(SecurityCopy.appLockTitle)
                .font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            SettingsCheckbox(title: SecurityCopy.appLockSwitch, on: lock.settings.enabled, identifier: "app-lock-switch") { next in
                Task { await lock.setEnabled(next) }
            }
            ChoiceRow(title: SecurityCopy.appLockAfter,
                      options: AppLockAfter.allCases.map { ($0, $0.label) },
                      selection: Binding(get: { lock.settings.after }, set: { lock.setAfter($0) }),
                      identifier: "app-lock-after")
                .opacity(lock.settings.enabled ? 1 : 0.6)
            Text(SecurityCopy.appLockAppleNote)
                .font(.lexend(12.8)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !lock.error.isEmpty && !lock.locked {
                Text(lock.error).font(.lexend(12.8, .semibold)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("app-lock-settings-error")
            }
        }
        .padding(.top, 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("app-lock-settings")
    }
}

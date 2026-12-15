// Settings → Security dialogs (docs/specs/account-security.md): sign a device out, sign out of
// all other devices, change the password, "Confirm it’s you" (passkey through the OS sheet,
// authenticator app or an emailed code; the same methods as account deletion) and the new
// recovery key, shown once with the save flow. Account protection sheets:
// AccountProtectionViews.swift.
//
// Web counterparts: frontend/src/lib/components/SecuritySettings.tsx (SecurityDialogs),
// frontend/src/lib/components/ReauthDialog.tsx
import SwiftUI
import SocialHubKit

struct SecuritySheetLayer: View {
    @Environment(AppModel.self) private var model
    let sheet: SecuritySheetKind

    var body: some View {
        switch sheet {
        case .signOut(let device): SignOutDeviceSheet(device: device, close: close)
        case .signOutOthers: SignOutDeviceSheet(device: nil, close: close)
        case .changePassword: ChangePasswordSheet(close: close)
        case .authenticatorReset(let email):
            CompactSheet(label: L10n.Onboarding.resetWithAuthenticator, maxWidth: 480, onClose: close) {
                Text(L10n.Onboarding.resetWithAuthenticator).accessibilityAddTraits(.isHeader)
                LiveRecoverForm(initialEmail: email, done: close, back: close, authenticatorOnly: true)
            }
        case .backupReplace: BackupCodesSheet(codes: nil, close: close)
        case .backupCodes(let codes): BackupCodesSheet(codes: codes, close: close)
        case .passkey(let key, let label, let rename):
            ManagePasskeySheet(key: key, label: label, rename: rename, close: close)
        case .reauth(let action): ReauthSheet(action: action, close: close)
        case .recoveryKey(let key): RecoveryKeySheet(key: key, close: close)
        case .authenticatorSetup: AuthenticatorSetupSheet(close: close)
        case .secondFactorOff: TurnOffSecondFactorSheet(close: close)
        case .protectAccount(let signOut, let recoveryOnly): ProtectAccountSheet(signOut: signOut, recoveryOnly: recoveryOnly, close: close)
        case .protectRecoveryKey(let key): ProtectRecoveryKeySheet(key: key, close: close)
        }
    }

    private func close() { withAnimation(Motion.fade) { model.securitySheet = nil } }
}

struct BackupCodesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let codes: [String]?
    let close: () -> Void
    @State private var working = false
    @State private var error: String?

    var body: some View {
        let title = codes == nil ? L10n.Settings.backupCodesReplace : L10n.Settings.backupCodesSave
        CompactSheet(label: title, maxWidth: 480, onClose: close) {
            Text(title).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            if let codes {
                Text(L10n.Settings.backupCodesShownOnce)
                ForEach(codes, id: \.self) { code in
                    Text(code)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .accessibilityIdentifier("backup-code-value")
                }
                HStack {
                    Spacer()
                    ProfileButton(title: L10n.Common.copy, kind: .outline, identifier: "backup-codes-copy") {
                        if !Pasteboard.copy(codes.joined(separator: "\n")) { error = L10n.Common.errorGeneric }
                    }
                    ProfileButton(title: L10n.Common.done, kind: .primary, identifier: "backup-codes-done", action: close)
                }
            } else {
                Text(L10n.Settings.backupCodesReplaceNote)
                HStack {
                    Spacer()
                    ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "backup-codes-cancel", action: close)
                    ProfileButton(title: title, kind: .primary, identifier: "backup-codes-confirm") {
                        working = true
                        Task {
                            error = await model.runSecurity(.replaceBackupCodes)
                            working = false
                        }
                    }
                    .disabled(working)
                }
            }
            if let error { Text(error).foregroundStyle(theme.accent) }
        }
        .accessibilityIdentifier(codes == nil ? "backup-codes-replace-sheet" : "backup-codes-save-sheet")
    }
}

struct ManagePasskeySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let key: SecurityPasskey
    let label: String
    let rename: Bool
    let close: () -> Void
    @State private var name = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        let title = rename ? L10n.Settings.passkeyRename : L10n.Settings.passkeyRemove
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        CompactSheet(label: title, maxWidth: 480, onClose: close) {
            Text(title).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            if rename {
                TextField(L10n.Settings.passkeyName, text: $name)
                    .accessibilityIdentifier("passkey-name")
                    .onChange(of: name) { _, value in name = String(value.prefix(64)) }
            } else {
                Text(label)
                Text(L10n.Settings.passkeyRemoveNote)
            }
            if let error { Text(error).foregroundStyle(theme.accent) }
            HStack {
                Spacer()
                ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "passkey-cancel", action: close)
                ProfileButton(title: title, kind: rename ? .primary : .danger, identifier: "passkey-confirm") {
                    working = true
                    Task {
                        error = await model.runSecurity(rename ? .renamePasskey(key.id, trimmed) : .removePasskey(key.id))
                        working = false
                    }
                }
                .disabled(working || (rename && trimmed.isEmpty))
            }
        }
        .onAppear { name = label }
        .accessibilityIdentifier(rename ? "passkey-rename-sheet" : "passkey-remove-sheet")
    }
}

/// One device (`device`), or every other device (`nil`).
struct SignOutDeviceSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let device: SecurityDevice?
    let close: () -> Void
    @State private var working = false
    @State private var error = ""

    private var title: String { device.map { SecurityCopy.signOutQuestion($0.label) } ?? SecurityCopy.signOutOthersQuestion }

    var body: some View {
        CompactSheet(label: title, maxWidth: 480, onClose: { if !working { close() } }) {
            Text(title).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            Text(SecurityCopy.signOutExplain).font(.lexend(14.4)).foregroundStyle(theme.ink).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(SecurityCopy.signOutSmallPrint).font(.lexend(13.6)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !error.isEmpty {
                Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("security-sheet-error")
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "security-sign-out-cancel") { if !working { close() } }
                ProfileButton(title: SecurityCopy.signOut, kind: .danger, identifier: "security-sign-out-confirm") { confirm() }
                    .opacity(working ? 0.6 : 1)
            }
            .padding(.top, 4)
        }
        .accessibilityIdentifier("security-sign-out-sheet")
    }

    private func confirm() {
        guard !working else { return }
        working = true
        error = ""
        Task {
            do {
                if let device { try await model.signOutDevice(device) } else { try await model.signOutOtherDevices() }
                Haptics.success()
                close()
                model.notify(SecurityCopy.signedOut)
            } catch {
                self.error = SecurityCopy.friendly(error)
            }
            working = false
        }
    }
}

struct ChangePasswordSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let close: () -> Void
    @State private var password = ""
    @State private var repeated = ""
    @State private var working = false
    @State private var error = ""

    var body: some View {
        CompactSheet(label: SecurityCopy.changePassword, maxWidth: 480, onClose: { if !working { close() } }) {
            Text(SecurityCopy.changePassword).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            SecurityField(title: SecurityCopy.newPassword, text: $password, secure: true, identifier: "security-new-password")
            NewPasswordStrength(password: password)
            SecurityField(title: L10n.Onboarding.confirmPassword, text: $repeated, secure: true, identifier: "security-repeat-password")
            if !error.isEmpty {
                Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("security-sheet-error")
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "security-password-cancel") { if !working { close() } }
                ProfileButton(title: SecurityCopy.changePassword, kind: .primary, identifier: "security-password-save") { save() }
                    .opacity(working ? 0.6 : 1)
            }
            .padding(.top, 4)
        }
        .accessibilityIdentifier("security-password-sheet")
    }

    private func save() {
        guard !working else { return }
        guard password == repeated else { error = L10n.Onboarding.passwordsDontMatch; return }
        working = true
        error = ""
        Task {
            defer { working = false }
            do {
                if let live = model.guest.live, let problem = try await live.newPasswordProblem(password) {
                    error = problem
                    return
                }
                if let problem = SecurityCopy.passwordProblem(password, repeated: repeated) {
                    error = problem
                    return
                }
                // A re-authentication prompt can replace this sheet and then rerun the change.
                if let message = await model.runSecurity(.changePassword(password)) { error = message }
            } catch {
                self.error = SecurityCopy.friendly(error)
            }
        }
    }
}

struct ReauthSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let action: SecurityAction
    let close: () -> Void
    @State private var options: ReauthOptions?
    @State private var method: DeleteOptions.Method = .email
    @State private var verification = ""
    @State private var code = ""
    @State private var working = false
    @State private var error = ""

    var body: some View {
        CompactSheet(label: SecurityCopy.reauthTitle, maxWidth: 480, onClose: { if !working { close() } }) {
            Text(SecurityCopy.reauthTitle).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            Text(SecurityCopy.reauthNote).font(.lexend(14.4)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let options {
                HStack(spacing: 8) {
                    ForEach(options.methods, id: \.self) { m in
                        Button { method = m; code = ""; error = "" } label: {
                            Text(m == .passkey ? L10n.Settings.methodPasskey : m == .authenticator ? L10n.Settings.methodAuthenticator : L10n.Settings.methodEmail)
                                .font(.lexend(13.6, .medium)).foregroundStyle(method == m ? theme.inverse : theme.ink)
                                .padding(.vertical, 9).padding(.horizontal, 14)
                                .background(Capsule().fill(method == m ? theme.accent : theme.surface))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityAddTraits(method == m ? .isSelected : [])
                        .accessibilityIdentifier("reauth-method-\(m.rawValue)")
                    }
                }
                if method == .passkey {
                    Text(L10n.Settings.passkeyDeviceNote).font(.lexend(13.6)).foregroundStyle(theme.muted)
                } else {
                    if method == .email {
                        ProfileButton(title: !verification.isEmpty ? L10n.Settings.sendNewCode
                                        : options.email.map { L10n.Settings.sendCodeTo(email: $0) } ?? L10n.Settings.sendCodeToYourEmail,
                                      kind: .outline, identifier: "reauth-send-code") { sendCode() }
                    }
                    SecurityField(title: method == .email ? L10n.Settings.codeFromEmail : L10n.Settings.codeFromAuthenticator,
                                  text: Binding(get: { code }, set: { code = String($0.filter(\.isNumber).prefix(6)) }),
                                  secure: false, numeric: true, identifier: "reauth-code")
                }
            } else if error.isEmpty {
                ProgressView()
            }
            if !error.isEmpty {
                Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("reauth-error")
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "reauth-cancel") { if !working { close() } }
                ProfileButton(title: L10n.Settings.confirm, kind: .primary, identifier: "reauth-confirm") { confirm() }
                    .opacity(working || (method != .passkey && code.count != 6) ? 0.6 : 1)
            }
            .padding(.top, 4)
        }
        .accessibilityIdentifier("reauth-sheet")
        .task {
            do {
                let next = try await model.reauthOptions()
                options = next
                if let first = next.methods.first { method = first }
            } catch {
                self.error = SecurityCopy.friendly(error)
            }
        }
    }

    private func sendCode() {
        Task {
            do { verification = try await model.sendReauthCode() } catch { self.error = SecurityCopy.friendly(error) }
        }
    }

    private func confirm() {
        guard !working, let options else { return }
        if method != .passkey {
            guard code.count == 6 else { return }
            if method == .email && verification.isEmpty { error = L10n.Settings.sendCodeFirst; return }
        }
        working = true
        error = ""
        Task {
            do {
                switch method {
                case .passkey: try await model.reauthenticate(passkey: options)
                case .authenticator: try await model.reauthenticate(.authenticator(code: code))
                default: try await model.reauthenticate(.email(verificationId: verification, code: code))
                }
                // Confirmed for 10 minutes: run the change it was asked for.
                model.securitySheet = nil
                if let message = await model.runSecurity(action) { model.notify(message) }
            } catch {
                self.error = SecurityCopy.friendly(error)
            }
            working = false
        }
    }
}

/// A new recovery key from Settings → Security: shown once, saved with the same flow as the
/// protect dialog (Passwords, PDF, copy, then the last 4 characters; AccountProtectionViews.swift).
struct RecoveryKeySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let key: String
    let close: () -> Void
    @State private var email = ""

    var body: some View {
        CompactSheet(label: SecurityCopy.recoveryNewTitle, maxWidth: 480, onClose: close) {
            Text(SecurityCopy.recoveryNewTitle).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            RecoveryKeySaveView(key: key, email: email, onDone: close)
        }
        .accessibilityIdentifier("security-recovery-sheet")
        .task { email = (try? await model.accountProtection())?.email ?? model.securityAccount?.status?.email ?? "" }
    }
}

/// A labelled text or password field in the security dialogs.
struct SecurityField: View {
    @Environment(\.theme) private var theme
    let title: String
    @Binding var text: String
    var secure = false
    var numeric = false
    let identifier: String
    /// The account password (AutoFill offers it) instead of a new one.
    var currentPassword = false
    /// Capital letters, no autocorrection (the recovery key's last 4 characters).
    var characters = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            Group {
                if secure {
                    SecureField("", text: $text)
                        #if os(iOS)
                        .textContentType(currentPassword ? .password : .newPassword)
                        #endif
                } else {
                    TextField("", text: $text)
                        .autocorrectionDisabled(characters)
                        #if os(iOS)
                        .keyboardType(numeric ? .numberPad : .default)
                        .textContentType(numeric ? .oneTimeCode : nil)
                        .textInputAutocapitalization(characters ? .characters : nil)
                        #endif
                }
            }
            .font(.lexend(16)).textFieldStyle(.plain)
            .padding(.vertical, 11).padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
            .accessibilityLabel(title)
            .accessibilityIdentifier(identifier)
        }
    }
}

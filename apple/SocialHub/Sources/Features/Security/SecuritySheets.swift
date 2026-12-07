// Settings → Security dialogs (docs/specs/account-security.md): sign a device out, sign out of
// all other devices, change the password, "Confirm it’s you" (passkey through the OS sheet,
// authenticator app or an emailed code; the same methods as account deletion) and the new
// recovery key, shown once.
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
        case .reauth(let action): ReauthSheet(action: action, close: close)
        case .recoveryKey(let key): RecoveryKeySheet(key: key, close: close)
        }
    }

    private func close() { withAnimation(Motion.fade) { model.securitySheet = nil } }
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
                ProfileButton(title: "Cancel", kind: .outline, identifier: "security-sign-out-cancel") { if !working { close() } }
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
                model.notify("Signed out.")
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
            SecurityField(title: SecurityCopy.repeatPassword, text: $repeated, secure: true, identifier: "security-repeat-password")
            if !error.isEmpty {
                Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("security-sheet-error")
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: "Cancel", kind: .outline, identifier: "security-password-cancel") { if !working { close() } }
                ProfileButton(title: SecurityCopy.changePassword, kind: .primary, identifier: "security-password-save") { save() }
                    .opacity(working ? 0.6 : 1)
            }
            .padding(.top, 4)
        }
        .accessibilityIdentifier("security-password-sheet")
    }

    private func save() {
        guard !working else { return }
        if let problem = SecurityCopy.passwordProblem(password, repeated: repeated) { error = problem; return }
        working = true
        error = ""
        Task {
            // Done, or "Confirm it’s you" replaced this sheet and runs the change after it.
            if let message = await model.runSecurity(.changePassword(password)) { error = message }
            working = false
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
                            Text(m == .passkey ? "Passkey" : m == .authenticator ? "Authenticator app" : "Code by email")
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
                    Text("Your device asks for your passkey.").font(.lexend(13.6)).foregroundStyle(theme.muted)
                } else {
                    if method == .email {
                        ProfileButton(title: verification.isEmpty ? "Send a code to \(options.email ?? "your email")" : "Send a new code",
                                      kind: .outline, identifier: "reauth-send-code") { sendCode() }
                    }
                    SecurityField(title: method == .email ? "Code from the email" : "Code from your authenticator app",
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
                ProfileButton(title: "Cancel", kind: .outline, identifier: "reauth-cancel") { if !working { close() } }
                ProfileButton(title: "Confirm", kind: .primary, identifier: "reauth-confirm") { confirm() }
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
            if method == .email && verification.isEmpty { error = "Send the code first."; return }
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

struct RecoveryKeySheet: View {
    @Environment(\.theme) private var theme
    let key: String
    let close: () -> Void
    @State private var copied = false

    var body: some View {
        CompactSheet(label: SecurityCopy.recoveryNewTitle, maxWidth: 480, onClose: close) {
            Text(SecurityCopy.recoveryNewTitle).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            Text(key)
                .font(.system(size: 16, weight: .semibold, design: .monospaced))
                .foregroundStyle(theme.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityLabel("Recovery key")
                .accessibilityValue(key)
                .accessibilityIdentifier("security-recovery-key")
            Text(SecurityCopy.recoveryNewNote).font(.lexend(13.6)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: copied ? "Copied" : "Copy", kind: .outline, identifier: "security-recovery-copy") {
                    copied = Pasteboard.copy(key)
                }
                ProfileButton(title: "Done", kind: .primary, identifier: "security-recovery-done", action: close)
            }
            .padding(.top, 4)
        }
        .accessibilityIdentifier("security-recovery-sheet")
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

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            Group {
                if secure {
                    SecureField("", text: $text)
                        #if os(iOS)
                        .textContentType(.newPassword)
                        #endif
                } else {
                    TextField("", text: $text)
                        #if os(iOS)
                        .keyboardType(numeric ? .numberPad : .default)
                        .textContentType(numeric ? .oneTimeCode : nil)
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

// Live account forms of the compact account sheet: Sign up (email code, then the code, username
// with availability check and suggestions, password), Log in (a passkey through the OS passkey
// sheet without an email, or email + password, then the email or authenticator code only when
// the password was right) and the recovery-key login (a new password, then the new key saved). Every step is a core op through
// `LiveSession`; errors show the web's sentences.
//
// Web counterparts: frontend/src/lib/backend/AccountGate.tsx (SignUp, LogIn, Recover, UsernameField,
// useUsernameCheck, message), AccountGate.css, frontend/src/lib/components/AccountProtection.tsx
// (RecoveryKeySave)
import SwiftUI
import SocialHubKit
#if canImport(UIKit)
import UIKit
#endif

/// What a field holds (iOS text content type for AutoFill).
enum AccountFieldKind {
    case email, username, password, newPassword, code
    /// A recovery key: no AutoFill, capital letters.
    case key

    #if os(iOS)
    var contentType: UITextContentType? {
        switch self {
        case .key: nil
        case .email: .emailAddress
        case .username: .username
        case .password: .password
        case .newPassword: .newPassword
        case .code: .oneTimeCode
        }
    }
    #endif
}

/// A labelled text or password field (`.ag-field`).
struct AccountField: View {
    @Environment(\.theme) private var theme
    let label: String
    @Binding var text: String
    var secure = false
    var identifier: String
    var numeric = false
    var readOnly = false
    var kind: AccountFieldKind = .username

    #if os(iOS)
    /// The simulator's password suggestions would cover the fields in the signup test.
    private var contentType: UITextContentType? {
        #if DEBUG
        if SignupTestCore.active { return nil }
        #endif
        return kind.contentType
    }
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.lexend(13.6)).foregroundStyle(theme.muted)
            Group {
                if secure {
                    SecureField("", text: $text)
                } else {
                    TextField("", text: $text)
                }
            }
            .font(.lexend(16))
            .foregroundStyle(readOnly ? theme.muted : theme.ink)
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            .disabled(readOnly)
            #if os(iOS)
            .textInputAutocapitalization(kind == .key ? .characters : .never)
            .textContentType(contentType)
            .keyboardType(numeric ? .numberPad : .default)
            #endif
            .padding(.vertical, 11).padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
        }
    }
}

/// The error line under a form (`.ag-error`, role alert).
private struct AccountError: View {
    @Environment(\.theme) private var theme
    let text: String
    var body: some View {
        if !text.isEmpty {
            Text(text)
                .font(.lexend(13.6, .semibold))
                .foregroundStyle(theme.accent)
                .accessibilityIdentifier("account-error")
                .onAppear { AccessibilityNotification.Announcement(text).post() }
                .onChange(of: text) { _, value in AccessibilityNotification.Announcement(value).post() }
        }
    }
}

/// Live strength feedback for signup, recovery and password changes.
struct NewPasswordStrength: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let password: String
    @State private var checked: (password: String, hint: String)?

    var body: some View {
        Text(password.isEmpty ? L10n.Onboarding.passwordStrengthShort : checked?.password == password ? checked?.hint ?? "" : "")
            .font(.lexend(13.6)).foregroundStyle(theme.muted)
            .accessibilityIdentifier("password-strength")
            .task(id: password) {
                guard !password.isEmpty, let live = model.guest.live else { return }
                do {
                    try await Task.sleep(for: .milliseconds(120))
                    let problem = try await live.newPasswordProblem(password)
                    guard !Task.isCancelled else { return }
                    checked = (password, problem ?? L10n.Onboarding.passwordStrengthReady)
                } catch {
                    return
                }
            }
    }
}

struct LiveSignupForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    /// On the way to Plus: the App Store's payment follows.
    var plus = false
    let done: () -> Void
    @State private var email = ""
    @State private var verification = ""
    @State private var code = ""
    @State private var username = ""
    @State private var password = ""
    @State private var repeated = ""
    @State private var check: UsernameCheck?
    @State private var contactDiscovery = false
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AccountField(label: L10n.Onboarding.email, text: $email, identifier: "signup-email", readOnly: !verification.isEmpty, kind: .email)
            if plus, verification.isEmpty { note(L10n.Billing.plusEmailNote, "plus-email-note") }
            if !verification.isEmpty {
                Text(L10n.Onboarding.signupCodeSent(email: email))
                    .font(.lexend(13.6)).foregroundStyle(theme.muted)
                AccountField(label: L10n.Onboarding.emailCodeLabel, text: $code, identifier: "signup-code", numeric: true, kind: .code)
                HStack {
                    TextLink(title: L10n.Onboarding.sendNewCode) { submit(resend: true) }
                    TextLink(title: L10n.Onboarding.changeEmailShort) {
                        verification = ""
                        code = ""
                        password = ""
                        repeated = ""
                        contactDiscovery = false
                        error = ""
                    }
                }
                .disabled(busy)
                SignupUsernameField(name: $username, check: $check)
                AccountField(label: L10n.Onboarding.password, text: $password, secure: true, identifier: "signup-password", kind: .newPassword)
                NewPasswordStrength(password: password)
                AccountField(label: L10n.Onboarding.confirmPassword, text: $repeated, secure: true, identifier: "signup-confirm-password", kind: .newPassword)
                ContactDiscoveryConsent(enabled: contactDiscovery, disabled: busy) { contactDiscovery = $0 }
            }
            AccountError(text: error)
            ProfileButton(title: verification.isEmpty ? L10n.Onboarding.sendCode : L10n.Onboarding.createAccount, kind: .primary,
                          identifier: "signup-submit", fillsRow: true, action: { submit() })
                .disabled(busy)
                .opacity(busy ? 0.6 : 1)
            if plus { note(L10n.Billing.plusEmailPay, "plus-email-pay") }
        }
        .onAppear { if username.isEmpty { username = model.guest.username } }
    }

    private func note(_ text: String, _ identifier: String) -> some View {
        Text(text).font(.lexend(13.6)).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
    }

    private func submit(resend: Bool = false) {
        guard let live = model.guest.live, !busy else { return }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestCode = verification.isEmpty || resend
        if requestCode {
            guard address.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil else {
                error = L10n.Onboarding.enterValidEmail
                return
            }
        } else {
            guard code.utf8.count == 6, code.utf8.allSatisfy({ (48...57).contains($0) }) else {
                error = L10n.Onboarding.enterEmailCode
                return
            }
            let problem = LocalUsername.problem(username)
            guard problem.isEmpty, check?.available != false else {
                error = problem.isEmpty ? L10n.Errors.usernameTakenPickAnother : problem
                return
            }
            guard password == repeated else {
                error = L10n.Onboarding.passwordsDontMatch
                return
            }
        }
        busy = true
        error = ""
        Task {
            defer { busy = false }
            do {
                if requestCode {
                    verification = try await live.requestEmailCode(address)
                    code = ""
                } else {
                    if let problem = try await live.newPasswordProblem(password) { error = problem; return }
                    try await live.signUp(email: address, username: username,
                                          password: password, verificationId: verification, code: code, contactDiscovery: contactDiscovery)
                    if plus, live.isSignedIn { PlanStore.shared.startSignup() }
                    done()
                }
            } catch {
                self.error = CoreErrors.accountMessage(error)
            }
        }
    }

}

/// Log in (docs/specs/login.md): a passkey (no email needed), or email + password. The password
/// field is always there; the second step (email code or authenticator) appears only after a
/// correct password, so the form never shows whether an address has an account.
struct LiveLoginForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let done: () -> Void
    @State private var email = ""
    @State private var password = ""
    @State private var step: PasswordLoginStep?
    @State private var code = ""
    @State private var migration = false
    @State private var recovering = false
    @State private var busy = false
    @State private var error = ""

    #if canImport(UIKit)
    @State private var passkeyWindow = PasskeyWindowSource()
    #endif

    private var codeBinding: Binding<String> {
        Binding(get: { code }, set: {
            let digits = $0.utf8.filter { (48...57).contains($0) }.prefix(6)
            code = String(decoding: digits, as: UTF8.self)
        })
    }

    var body: some View {
        Group {
            if recovering {
                LiveRecoverForm(initialEmail: email, done: done, back: { recovering = false })
            } else if let step {
                stepForm(step)
            } else if migration {
                migrationForm
            } else {
                credentialsForm
            }
        }
        #if canImport(UIKit)
        .background {
            PasskeyWindowReader(source: passkeyWindow)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        #endif
    }

    private var credentialsForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            ProfileButton(title: LoginCopy.passkey, kind: .primary, identifier: "login-passkey", fillsRow: true, action: passkey)
                .disabled(busy)
                .opacity(busy ? 0.6 : 1)
            HStack(spacing: 10) {
                Rectangle().fill(theme.line).frame(height: 1)
                Text(LoginCopy.or).font(.lexend(12.8)).foregroundStyle(theme.muted)
                Rectangle().fill(theme.line).frame(height: 1)
            }
            .accessibilityHidden(true)
            AccountField(label: LoginCopy.email, text: $email, identifier: "login-email", kind: .email)
            AccountField(label: LoginCopy.password, text: $password, secure: true, identifier: "login-password", kind: .password)
            let ready = !email.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
            ProfileButton(title: busy ? LoginCopy.loggingIn : LoginCopy.withPassword, kind: .outline, identifier: "login-submit",
                          fillsRow: true, action: submit)
                .disabled(busy || !ready)
                .opacity(busy || !ready ? 0.6 : 1)
            TextLink(title: LoginCopy.forgot) { error = ""; recovering = true }
                .accessibilityIdentifier("login-forgot")
            AccountError(text: error)
            if error == L10n.Errors.invalidCredentials {
                TextLink(title: L10n.Onboarding.olderAccount) {
                    error = ""
                    migration = true
                }
                .accessibilityIdentifier("login-migration")
            }
        }
    }

    private var migrationForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.Onboarding.olderAccountNote)
                .font(.lexend(13.6)).foregroundStyle(theme.muted)
            ProfileButton(title: L10n.Onboarding.emailMeCode, kind: .outline, identifier: "login-migration-email", fillsRow: true) {
                migrate(.emailCode)
            }
            .disabled(busy)
            ProfileButton(title: L10n.Onboarding.useAuthenticatorCode, kind: .outline, identifier: "login-migration-authenticator", fillsRow: true) {
                migrate(.authenticator)
            }
            .disabled(busy)
            TextLink(title: L10n.Onboarding.backToLogIn) { migration = false; error = "" }
                .accessibilityIdentifier("login-migration-back")
            AccountError(text: error)
        }
    }

    private func stepNote(_ step: PasswordLoginStep) -> String {
        guard step == .emailCode else { return LoginCopy.authenticatorNote }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if migration { return L10n.Onboarding.migrationCodeSent(email: address) }
        return LoginCopy.emailCodeNote(address)
    }

    private func stepForm(_ step: PasswordLoginStep) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(stepNote(step))
                .font(.lexend(13.6)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("login-step-note")
            AccountField(label: step == .emailCode ? LoginCopy.emailCodeLabel : LoginCopy.authenticatorLabel,
                         text: codeBinding, identifier: "login-code", numeric: true, kind: .code)
            ProfileButton(title: LoginCopy.logIn, kind: .primary, identifier: "login-code-submit", fillsRow: true, action: submitCode)
                .disabled(busy || code.count != 6)
                .opacity(busy || code.count != 6 ? 0.6 : 1)
            if step == .emailCode {
                ProfileButton(title: LoginCopy.resend, kind: .outline, identifier: "login-resend", fillsRow: true, action: resend)
                    .disabled(busy)
            }
            TextLink(title: LoginCopy.startOver) {
                self.step = nil
                migration = false
                code = ""
                error = ""
            }
            .accessibilityIdentifier("login-start-over")
            if step == .authenticator {
                TextLink(title: LoginCopy.lostAuthenticator) { error = ""; recovering = true }
                    .accessibilityIdentifier("login-lost-authenticator")
            }
            AccountError(text: error)
        }
    }

    private func run(_ task: @escaping (LiveSession) async throws -> Void) {
        guard let live = model.guest.live, !busy else { return }
        busy = true
        error = ""
        Task {
            defer { busy = false }
            do {
                try await task(live)
            } catch {
                self.error = (error as? PasskeySystemFailure)?.errorDescription ?? CoreErrors.accountMessage(error)
            }
        }
    }

    private func loggedIn() {
        model.mirrorLive()
        model.notify(LoginCopy.loggedIn)
        done()
    }

    private func passkey() {
        #if canImport(UIKit)
        let authorizer = passkeyWindow.begin()
        #else
        let authorizer = SystemPasskeys()
        #endif
        run { live in
            try await live.passkeyLogin(authorizer)
            loggedIn()
        }
    }

    private func submit() {
        guard LoginCopy.emailLooksValid(email) else {
            error = LoginCopy.invalidEmail
            return
        }
        guard !password.isEmpty else { return }
        let address = email, secret = password
        run { live in
            if let next = try await live.passwordLogin(email: address, password: secret) {
                step = next
                code = ""
            } else {
                loggedIn()
            }
        }
    }

    private func migrate(_ method: PasswordLoginStep) {
        let address = email, secret = password
        run { live in
            try await live.migratePasswordLogin(email: address, password: secret, method: method)
            step = method
            code = ""
        }
    }

    private func submitCode() {
        guard LoginCopy.isCode(code) else { return }
        let value = code
        run { live in
            try await live.passwordLoginCode(value)
            loggedIn()
        }
    }

    private func resend() {
        run { live in
            try await live.passwordLoginResend()
            model.notify(migration ? L10n.Onboarding.newCodeCheckEmail : LoginCopy.resent)
        }
    }
}

/// Forgotten password with the recovery key: email → code → key + new password, then the new
/// key is shown once with the save flow (web AccountGate `Recover`). The code is only sent when
/// the address has a recovery key; the screen reads the same either way.
struct LiveRecoverForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let initialEmail: String
    let done: () -> Void
    let back: () -> Void
    var authenticatorOnly = false
    @State private var email = ""
    @State private var verification = ""
    @State private var code = ""
    @State private var key = ""
    @State private var authenticatorCode = ""
    @State private var password = ""
    @State private var repeated = ""
    @State private var recovered: RecoveredAccount?
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let recovered {
                Text(LoginCopy.newKeyNote)
                    .font(.lexend(13.6)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                RecoveryKeySaveView(key: recovered.recoveryKey, email: email.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    finish(recovered)
                }
            } else {
                Text(verification.isEmpty ? (authenticatorOnly ? L10n.Onboarding.recoverLinkedDevice : LoginCopy.recoverIntro)
                                          : LoginCopy.recoverSent(email.trimmingCharacters(in: .whitespacesAndNewlines)))
                    .font(.lexend(13.6)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("recover-note")
                AccountField(label: LoginCopy.email, text: $email, identifier: "recover-email", readOnly: authenticatorOnly || !verification.isEmpty, kind: .email)
                if verification.isEmpty {
                    ProfileButton(title: LoginCopy.sendCode, kind: .primary, identifier: "recover-send-code", fillsRow: true, action: { submit() })
                        .disabled(busy || email.trimmingCharacters(in: .whitespaces).isEmpty)
                        .opacity(busy || email.trimmingCharacters(in: .whitespaces).isEmpty ? 0.6 : 1)
                } else {
                    AccountField(label: LoginCopy.emailCodeLabel,
                                 text: Binding(get: { code }, set: { code = String($0.filter(\.isNumber).prefix(6)) }),
                                 identifier: "recover-code", numeric: true, kind: .code)
                    if authenticatorOnly {
                        AccountField(label: LoginCopy.authenticatorLabel,
                                     text: Binding(get: { authenticatorCode }, set: { authenticatorCode = String($0.filter(\.isNumber).prefix(6)) }),
                                     identifier: "recover-authenticator", numeric: true, kind: .code)
                    } else {
                        AccountField(label: L10n.Onboarding.recoveryKeyOrBackupCode, text: $key, identifier: "recover-key", kind: .key)
                    }
                    AccountField(label: LoginCopy.newPassword, text: $password, secure: true, identifier: "recover-password", kind: .newPassword)
                    NewPasswordStrength(password: password)
                    AccountField(label: L10n.Onboarding.confirmPassword, text: $repeated, secure: true, identifier: "recover-repeat", kind: .newPassword)
                    let hasFactor = authenticatorOnly ? authenticatorCode.count == 6 : !key.trimmingCharacters(in: .whitespaces).isEmpty
                    let ready = code.count == 6 && hasFactor && !password.isEmpty
                    ProfileButton(title: LoginCopy.recover, kind: .primary, identifier: "recover-submit", fillsRow: true, action: { submit() })
                        .disabled(busy || !ready)
                        .opacity(busy || !ready ? 0.6 : 1)
                    if !authenticatorOnly {
                        ProfileButton(title: L10n.Onboarding.recoverWithPasskey, kind: .outline,
                                      identifier: "recover-passkey", fillsRow: true) { submit(usePasskey: true) }
                            .disabled(busy || code.count != 6 || password.isEmpty)
                    }
                    TextLink(title: LoginCopy.resend, action: resend)
                        .disabled(busy)
                    if !authenticatorOnly {
                        Text(L10n.Onboarding.recoverLinkedDevice)
                            .font(.lexend(13.6)).foregroundStyle(theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(L10n.Onboarding.recoveryUnavailable)
                            .font(.lexend(13.6)).foregroundStyle(theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                TextLink(title: authenticatorOnly ? L10n.Common.cancel : LoginCopy.backToLogIn, action: back)
                    .accessibilityIdentifier("recover-back")
                AccountError(text: error)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recover-form")
        .onAppear { if email.isEmpty { email = initialEmail } }
    }

    private func submit(usePasskey: Bool = false) {
        guard let live = model.guest.live, !busy else { return }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if verification.isEmpty {
            guard LoginCopy.emailLooksValid(address) else { error = LoginCopy.invalidEmail; return }
        } else if password != repeated {
            error = L10n.Onboarding.passwordsDontMatch
            return
        }
        busy = true
        error = ""
        Task {
            defer { busy = false }
            do {
                if verification.isEmpty {
                    verification = try await live.recoverEmailCode(address)
                } else {
                    if let problem = try await live.newPasswordProblem(password) { error = problem; return }
                    if authenticatorOnly {
                        try await live.recoverWithAuthenticator(verificationId: verification, code: code,
                                                                 authenticatorCode: authenticatorCode, password: password)
                        model.mirrorLive()
                        model.notify(SecurityCopy.passwordChanged)
                        done()
                        return
                    }
                    let result: RecoveredAccount
                    if usePasskey {
                        result = try await live.recoverWithPasskey(email: address, verificationId: verification,
                                                                   code: code, password: password, authorizer: SystemPasskeys())
                    } else {
                        result = try await live.recover(email: address, verificationId: verification, code: code,
                                                         recoveryKey: key, password: password)
                    }
                    if result.recoveryKey.isEmpty { finish(result) }
                    else { recovered = result }
                }
            } catch {
                self.error = CoreErrors.accountMessage(error)
            }
        }
    }

    private func resend() {
        guard let live = model.guest.live, !busy else { return }
        busy = true
        error = ""
        Task {
            defer { busy = false }
            do {
                verification = try await live.recoverEmailCode(email)
                code = ""
            } catch {
                self.error = CoreErrors.accountMessage(error)
            }
        }
    }

    private func finish(_ recovered: RecoveredAccount) {
        guard let live = model.guest.live else { return }
        Task {
            await live.finishRecovery(recovered)
            model.mirrorLive()
            model.notify(LoginCopy.loggedIn)
            done()
        }
    }
}

#if canImport(UIKit)
private struct PasskeyWindowReader: UIViewRepresentable {
    let source: PasskeyWindowSource

    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ view: UIView, context: Context) { source.view = view }
}
#endif

/// The receiving device's side of the web account dialog's Link device tab.
struct LiveLinkDeviceForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var pairing: DevicePairing?
    @State private var qr: CGImage?
    @State private var approved = false
    @State private var busy = false
    @State private var error = ""
    let done: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            if let pairing, !approved {
                if let qr {
                    Image(decorative: qr, scale: 1)
                        .interpolation(.none).resizable().scaledToFit()
                        .padding(6).background(.white, in: RoundedRectangle(cornerRadius: 12))
                        .frame(maxWidth: 240)
                        .accessibilityLabel(L10n.Onboarding.a11yLinkQr)
                }
                Text(L10n.Onboarding.linkScanNote)
                    .multilineTextAlignment(.center)
                Text(DevicePairing.formatted(pairing.code))
                    .font(.lexend(20, .semibold).monospacedDigit())
                    .padding(8).background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel(L10n.Onboarding.a11yMatchCode)
                Text(pairing.url.absoluteString).lineLimit(1).textSelection(.enabled).accessibilityLabel(L10n.Onboarding.a11yLinkUrl)
                Text(L10n.Onboarding.waitingForApproval)
            } else if approved {
                Text(L10n.Onboarding.linkApprovedApp).frame(maxWidth: .infinity, alignment: .leading)
                ProfileButton(title: L10n.Onboarding.finishLinking, kind: .primary, fillsRow: true) { submit() }
                    .disabled(busy)
            } else {
                Text(L10n.Onboarding.linkIntro)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ProfileButton(title: L10n.Onboarding.showLink, kind: .primary, fillsRow: true) { submit() }
                    .disabled(busy)
            }
            AccountError(text: error)
        }
        .font(.lexend(14.4))
        .foregroundStyle(theme.muted)
        .task(id: pairing?.code) {
            guard pairing != nil, let live = model.guest.live else { return }
            while !Task.isCancelled {
                if (try? await live.devicePairingApproved()) == true {
                    if !Task.isCancelled { approved = true }
                    break
                }
                try? await Task.sleep(for: .milliseconds(1500))
            }
        }
    }

    private func submit() {
        guard let live = model.guest.live, !busy else { return }
        busy = true
        error = ""
        Task {
            defer { busy = false }
            do {
                if approved {
                    try await live.finishDevicePairing()
                    model.mirrorLive()
                    done()
                } else {
                    let result = try await live.beginDevicePairing()
                    qr = ProfileQRCode.image(for: result.url.absoluteString)
                    pairing = result
                }
            } catch {
                self.error = CoreErrors.accountMessage(error)
            }
        }
    }
}

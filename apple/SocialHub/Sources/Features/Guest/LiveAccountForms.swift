// Live account forms of the compact account sheet: Sign up (email code, then the code, username
// with availability check and suggestions, password) and Log in (email, password, authenticator
// code, or a passkey through the OS passkey sheet). Every step is a core op through
// `LiveSession`; errors show the web's sentences.
//
// Web counterparts: frontend/src/lib/backend/AccountGate.tsx (SignUp, LogIn, UsernameField,
// useUsernameCheck, message), AccountGate.css
import SwiftUI
import SocialHubKit
#if canImport(UIKit)
import UIKit
#endif

/// What a field holds (iOS text content type for AutoFill).
enum AccountFieldKind {
    case email, username, password, newPassword, code

    #if os(iOS)
    var contentType: UITextContentType {
        switch self {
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
            .textInputAutocapitalization(.never)
            .textContentType(kind.contentType)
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

struct LiveSignupForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let done: () -> Void
    @State private var email = ""
    @State private var verification = ""
    @State private var code = ""
    @State private var username = ""
    @State private var password = ""
    @State private var check: UsernameCheck?
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AccountField(label: "Email", text: $email, identifier: "signup-email", readOnly: !verification.isEmpty, kind: .email)
            if !verification.isEmpty {
                Text("We sent a 6-digit code to \(email).")
                    .font(.lexend(13.6)).foregroundStyle(theme.muted)
                AccountField(label: "Code from the email", text: $code, identifier: "signup-code", numeric: true, kind: .code)
                HStack {
                    TextLink(title: "Send a new code") { submit(resend: true) }
                    TextLink(title: "Change email") {
                        verification = ""
                        code = ""
                        error = ""
                    }
                }
                .disabled(busy)
                SignupUsernameField(name: $username, check: $check)
                AccountField(label: "Password", text: $password, secure: true, identifier: "signup-password", kind: .newPassword)
            }
            AccountError(text: error)
            ProfileButton(title: verification.isEmpty ? "Send code" : "Create account", kind: .primary,
                          identifier: "signup-submit", fillsRow: true, action: { submit() })
                .disabled(busy)
                .opacity(busy ? 0.6 : 1)
        }
        .onAppear { if username.isEmpty { username = model.guest.username } }
    }

    private func submit(resend: Bool = false) {
        guard let live = model.guest.live, !busy else { return }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestCode = verification.isEmpty || resend
        if requestCode {
            guard address.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil else {
                error = "Enter a valid email address."
                return
            }
        } else {
            guard code.utf8.count == 6, code.utf8.allSatisfy({ (48...57).contains($0) }) else {
                error = "Enter the 6-digit code from your email."
                return
            }
            let problem = LocalUsername.problem(username)
            guard problem.isEmpty, check?.available != false else {
                error = problem.isEmpty ? "That username is already taken. Pick another one." : problem
                return
            }
            guard password.count >= 12 else {
                error = "Choose a password with at least 12 characters."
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
                    try await live.signUp(email: address, username: username,
                                          password: password, verificationId: verification, code: code)
                    model.notify("Your account is ready.")
                    done()
                }
            } catch {
                self.error = CoreErrors.accountMessage(error)
            }
        }
    }

}

struct LiveLoginForm: View {
    @Environment(AppModel.self) private var model
    let done: () -> Void
    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var busy = false
    @State private var error = ""

    #if canImport(UIKit)
    @State private var passkeyWindow = PasskeyWindowSource()
    #endif

    private var byEmail: Bool { email.trimmingCharacters(in: .whitespaces).contains("@") }
    private var ready: Bool { byEmail && !password.isEmpty && code.count == 6 && code.allSatisfy(\.isNumber) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AccountField(label: "Email", text: $email, identifier: "login-email", kind: .email)
            ProfileButton(title: "Log in with a passkey", kind: .primary, identifier: "login-passkey", fillsRow: true, action: passkey)
                .disabled(busy || !byEmail)
                .opacity(busy || !byEmail ? 0.6 : 1)
            if byEmail {
                AccountField(label: "Password", text: $password, secure: true, identifier: "login-password", kind: .password)
                AccountField(label: "Authenticator code", text: Binding(get: { code }, set: { code = String($0.filter(\.isNumber).prefix(6)) }),
                             identifier: "login-code", numeric: true, kind: .code)
                ProfileButton(title: "Log in with password", kind: .outline, identifier: "login-submit", fillsRow: true, action: submit)
                    .disabled(busy || !ready)
                    .opacity(busy || !ready ? 0.6 : 1)
            }
            AccountError(text: error)
        }
        #if canImport(UIKit)
        .background {
            PasskeyWindowReader(source: passkeyWindow)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        #endif
    }

    private func passkey() {
        guard let live = model.guest.live, !busy, byEmail else { return }
        let accountEmail = email
        #if canImport(UIKit)
        let authorizer = passkeyWindow.begin()
        #else
        let authorizer = SystemPasskeys()
        #endif
        busy = true
        error = ""
        Task {
            defer { busy = false }
            do {
                try await live.passkeyLogin(email: accountEmail, authorizer)
                model.mirrorLive()
                model.notify("You’re logged in.")
                done()
            } catch {
                self.error = (error as? PasskeySystemFailure)?.errorDescription ?? CoreErrors.accountMessage(error)
            }
        }
    }

    private func submit() {
        guard let live = model.guest.live, ready, !busy else { return }
        busy = true
        error = ""
        Task {
            defer { busy = false }
            do {
                try await live.logIn(email: email, password: password, code: code)
                model.mirrorLive()
                model.notify("You’re logged in.")
                done()
            } catch {
                self.error = CoreErrors.accountMessage(error)
            }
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
                        .accessibilityLabel("QR code to link this device")
                }
                Text("Scan this on a signed-in device, or open the link there. Then check both show the same code.")
                    .multilineTextAlignment(.center)
                Text(DevicePairing.formatted(pairing.code))
                    .font(.lexend(20, .semibold).monospacedDigit())
                    .padding(8).background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Match code")
                Text(pairing.url.absoluteString).lineLimit(1).textSelection(.enabled).accessibilityLabel("Link for the other device")
                Text("Waiting for approval…")
            } else if approved {
                Text("Approved. Finish linking this device.").frame(maxWidth: .infinity, alignment: .leading)
                ProfileButton(title: "Finish linking", kind: .primary, fillsRow: true) { submit() }
                    .disabled(busy)
            } else {
                Text("Already signed in on another device? Link this one without typing your account password.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                ProfileButton(title: "Show link", kind: .primary, fillsRow: true) { submit() }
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

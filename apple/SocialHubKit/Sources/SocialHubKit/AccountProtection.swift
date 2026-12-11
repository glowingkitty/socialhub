// Account protection (docs/specs/login.md): the second step for password logins on a new
// device (email code, authenticator app, or off), the status at the top of Settings → Security,
// the "Protect your account" card policy, the recovery-key PDF and the "type the last 4
// characters" check, and the login and recovery ops of the shared core. Policy (who needs a
// second step, which error) lives in the core and the server; this file shapes JSON, keeps the
// web's wording and the card's local state (UserDefaults per account, like the web's
// localStorage).
//
// Web counterparts: frontend/src/lib/components/AccountProtection.tsx (PROTECTION_COPY,
// errorText), frontend/src/lib/protect-account.ts (PROTECT_COPY, protectAsk, dismissed),
// frontend/src/lib/recovery-key-pdf.ts (RECOVERY_PDF_LINES, recoveryKeyPdf, lastFour),
// frontend/src/lib/backend/AccountGate.tsx (LogIn, Recover), frontend/src/lib/backend/real.ts
import Foundation

/// The second step for password logins on a new device.
public enum SecondFactor: String, CaseIterable, Sendable {
    case email, authenticator, off
}

/// `account_protection`: the second step, passkeys and recovery key of the signed-in account.
public struct AccountProtection: Equatable, Sendable {
    public var secondFactor: SecondFactor
    public var authenticatorEnrolled: Bool
    public var passkeys: Int
    public var recoveryKey: Bool
    /// The protect-your-account card waits 7 days unless there is a connection.
    public var createdAt: Date?
    public var hasConnections: Bool
    public var email: String?

    public init(secondFactor: SecondFactor = .email, authenticatorEnrolled: Bool = false, passkeys: Int = 0,
                recoveryKey: Bool = false, createdAt: Date? = nil, hasConnections: Bool = false, email: String? = nil) {
        self.secondFactor = secondFactor; self.authenticatorEnrolled = authenticatorEnrolled; self.passkeys = passkeys
        self.recoveryKey = recoveryKey; self.createdAt = createdAt; self.hasConnections = hasConnections; self.email = email
    }

    public init(_ json: JSONValue) {
        secondFactor = json["second_factor"].string.flatMap(SecondFactor.init(rawValue:)) ?? .email
        authenticatorEnrolled = json["authenticator_enrolled"].bool == true
        passkeys = json["passkeys"].int ?? 0
        recoveryKey = json["recovery_key"].bool == true
        createdAt = json["created_at"].string.flatMap(SharedFormatters.parseISO)
        hasConnections = json["has_connections"].bool == true
        email = json["email"].text
    }

    /// A passkey or a recovery key: the account can always be got back.
    public var isProtected: Bool { recoveryKey || passkeys > 0 }

    public enum Level: String, Sendable { case good, partly, risk }
    /// The status colour and headline (web `ProtectionSummary`).
    public var level: Level { secondFactor == .off ? .risk : isProtected ? .good : .partly }
}

/// The wording of the account protection views (web `PROTECTION_COPY`).
public enum ProtectionCopy {
    public static let title = "Account protection"
    public static let protected = "Your account is protected."
    public static let partly = "Add a passkey or a recovery key so you never lose your chats."
    public static let atRisk = "Anyone with your password can log in. Turn on a second step."
    public static func passkeys(_ n: Int) -> String { n == 0 ? "No passkey" : n == 1 ? "1 passkey" : "\(n) passkeys" }
    public static let recoveryOn = "Recovery key saved"
    public static let recoveryOff = "No recovery key"
    public static func factorLine(_ factor: SecondFactor) -> String {
        switch factor {
        case .email: "New devices: email code"
        case .authenticator: "New devices: authenticator app"
        case .off: "New devices: password only"
        }
    }
    public static let factorTitle = "Login on a new device"
    public static let factorNote = "When you log in with your password on a new device, we ask for a second step. Passkey logins never need one."
    public static let factorEmail = "Email code"
    public static let factorEmailNote = "Default. We email you a 6-digit code."
    public static let factorAuthenticator = "Authenticator app"
    public static let factorAuthenticatorNote = "A code from an app like 1Password, Google Authenticator or Authy."
    public static let factorOff = "Password only"
    public static let factorOffNote = "Not recommended."
    public static func factorLabel(_ factor: SecondFactor) -> String {
        switch factor {
        case .email: factorEmail
        case .authenticator: factorAuthenticator
        case .off: factorOff
        }
    }
    public static func factorOptionNote(_ factor: SecondFactor) -> String {
        switch factor {
        case .email: factorEmailNote
        case .authenticator: factorAuthenticatorNote
        case .off: factorOffNote
        }
    }
    public static let offTitle = "Turn off the second step?"
    public static let offWarning = "Anyone with your password can log in to your account and read your messages. Not recommended."
    public static let offPassword = "Your password"
    public static let offConfirm = "Turn off"
    public static let offDone = "Password only. You can turn the second step back on at any time."
    public static let onDone = "Second step turned on."
    public static let wrongPassword = "That password isn’t right."
    public static let authTitle = "Set up an authenticator app"
    public static let authNote = "Scan this QR code with your authenticator app, or enter the setup key. Then type the 6-digit code it shows. If you lose the app, your recovery key gets you back in."
    public static let authKey = "Setup key"
    public static let authCode = "Code from the app"
    public static let authConfirm = "Turn on"
    public static let authQRLabel = "Authenticator setup QR code"
    public static let preparing = "Preparing…"
    public static let savedTitle = "Your recovery key"
    public static let savedNote = "Save it now. It is shown only once. Anyone with this key and access to your email can unlock your account."
    public static let saveToPasswords = "Save to Passwords"
    public static let downloadPdf = "Download PDF"
    public static let copy = "Copy"
    public static let copied = "Copied."
    public static let passwordsFailed = "Couldn’t open the password manager. Download or copy the key instead."
    public static let confirmLabel = "Type the last 4 characters of the key"
    public static let confirmNote = "So we know it’s saved."
    public static let confirmDone = "Done"
    /// The password-manager entry (separate from the account password's entry).
    public static func passwordsAccount(_ email: String) -> String { "\(email) (recovery key)" }
    public static let pdfFilename = "SocialHub recovery key.pdf"

    /// The setup key in groups of four ("JBSW Y3DP …").
    public static func groupedKey(_ secret: String) -> String {
        var groups: [String] = []
        var rest = Substring(secret)
        while !rest.isEmpty {
            groups.append(String(rest.prefix(4)))
            rest = rest.dropFirst(4)
        }
        return groups.joined(separator: " ")
    }

    /// A failed protection change (web `errorText`).
    public static func errorText(_ error: Error) -> String {
        let text = String(describing: error)
        if text.contains("wrong_password") { return wrongPassword }
        if text.contains("invalid_authenticator_code") { return "That code is wrong. Try the next one." }
        if text.contains("passkey_cancelled") { return "Passkey check cancelled." }
        if text.contains("too_many_attempts") { return "Too many attempts. Please wait and try again." }
        return "Something went wrong. Please try again."
    }
}

/// The login and recovery forms' wording (web AccountGate `LogIn`, `Recover`).
public enum LoginCopy {
    public static let passkey = "Log in with a passkey"
    public static let or = "or"
    public static let email = "Email"
    public static let password = "Password"
    public static let withPassword = "Log in with password"
    public static let loggingIn = "Logging in…"
    public static let forgot = "Forgot your password?"
    public static let logIn = "Log in"
    public static func emailCodeNote(_ email: String) -> String { "We sent a 6-digit code to \(email). It expires in 10 minutes." }
    public static let authenticatorNote = "Enter the 6-digit code from your authenticator app."
    public static let emailCodeLabel = "Code from the email"
    public static let authenticatorLabel = "Authenticator code"
    public static let resend = "Send a new code"
    public static let resent = "We sent a new code."
    public static let startOver = "Start over"
    public static let lostAuthenticator = "Lost your authenticator? Use your recovery key"
    public static let invalidEmail = "Enter a valid email address."
    public static let loggedIn = "You’re logged in."

    public static let recoverIntro = "Use the recovery key you saved to get back in and choose a new password."
    public static func recoverSent(_ email: String) -> String { "If \(email) has an account with a recovery key, we sent it a 6-digit code." }
    public static let recoveryKey = "Recovery key"
    public static let newPassword = "New password"
    public static let repeatPassword = "Repeat new password"
    public static let recover = "Recover account"
    public static let sendCode = "Send code"
    public static let backToLogIn = "Back to log in"
    public static let newKeyNote = "You’re back in. Your old recovery key no longer works. Save the new one now."
    public static let newKeyTitle = "Your new recovery key"

    /// A plausible address (the server answers the same for every address).
    public static func emailLooksValid(_ value: String) -> Bool {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil
    }

    /// Six digits.
    public static func isCode(_ value: String) -> Bool {
        let code = value.trimmingCharacters(in: .whitespaces)
        return code.utf8.count == 6 && code.utf8.allSatisfy { (48...57).contains($0) }
    }
}

/// "Protect your account so you never lose your chats" (web `protect-account.ts`): never at
/// signup; once the account has something to lose (a connection) or is 7 days old, and only
/// while it has neither a passkey nor a recovery key. "Not now" shows it once more after 7
/// days; signing out of an unprotected account asks again first.
public enum ProtectAccountPolicy {
    public static let title = "Protect your account so you never lose your chats"
    public static let body = "Your chats are end-to-end encrypted. If you forget your password and lose this device, a passkey or a recovery key is the only way back in."
    public static let primary = "Protect my account"
    public static let notNow = "Not now"
    public static let dialogTitle = "Protect your account"
    public static let passkeyTitle = "Add a passkey"
    public static let passkeyNote = "Recommended. Your passkey is saved in your password manager (iCloud Keychain or Google Password Manager) and syncs to your other devices."
    public static let recoveryTitle = "Create a recovery key"
    public static let recoveryNote = "A long key you save in your password manager, as a PDF or on paper. With it and your email you can always get back in."
    public static let signOutTitle = "Before you sign out"
    public static let signOutBody = "Your account has no passkey or recovery key. If you forget your password, you can’t get back to your chats."
    public static let signOutAnyway = "Sign out anyway"
    public static let done = "Your account is protected."
    public static let passkeyAdded = "Passkey added. You can log in with it now."

    public static let day: TimeInterval = 86_400

    public enum Ask: String, Sendable { case first, reminder }

    /// The answer kept per account on this device.
    public struct State: Codable, Equatable, Sendable {
        /// Milliseconds since 1970, like the web's `dismissedAt`.
        public var dismissedAt: Double?
        public var reminded: Bool?
        public init(dismissedAt: Double? = nil, reminded: Bool? = nil) { self.dismissedAt = dismissedAt; self.reminded = reminded }
    }

    public static func ask(_ protection: AccountProtection, _ state: State, now: Date = Date()) -> Ask? {
        if protection.isProtected { return nil }
        let nowMs = now.timeIntervalSince1970 * 1000
        guard let dismissedAt = state.dismissedAt else {
            let age = protection.createdAt.map { now.timeIntervalSince($0) } ?? 0
            return protection.hasConnections || age >= 7 * day ? .first : nil
        }
        return state.reminded != true && nowMs - dismissedAt >= 7 * day * 1000 ? .reminder : nil
    }

    /// "Not now": the first time starts the 7-day wait, the reminder ends the asking.
    public static func dismissed(_ state: State, _ ask: Ask?, now: Date = Date()) -> State {
        if ask == .reminder {
            var next = state
            next.reminded = true
            return next
        }
        return State(dismissedAt: now.timeIntervalSince1970 * 1000)
    }

    public static func key(_ account: String) -> String { "socialhub-protect-account:\(account)" }

    public static func load(_ account: String, defaults: UserDefaults = .standard) -> State {
        guard let data = defaults.data(forKey: key(account)) else { return State() }
        return (try? JSONDecoder().decode(State.self, from: data)) ?? State()
    }

    public static func save(_ account: String, _ state: State, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: key(account))
    }
}

/// The recovery key as a one-page PDF ("Download PDF"): the same text, sizes and positions as
/// the web's hand-built PDF (standard Helvetica, nothing leaves the device).
public enum RecoveryKeyPDF {
    public struct Line: Equatable, Sendable {
        public var size: Int
        public var text: String
    }

    public static func lines(key: String, email: String, product: String = "SocialHub", date: String) -> [Line] {
        [Line(size: 20, text: "\(product) recovery key"),
         Line(size: 11, text: "Account: \(email)"),
         Line(size: 11, text: "Created: \(date)"),
         Line(size: 16, text: key),
         Line(size: 11, text: "With this key and your email address you can get back into your account if you"),
         Line(size: 11, text: "forget your password or lose your devices. Keep it somewhere safe and offline."),
         Line(size: 11, text: "Anyone who has it and can read your email can unlock your account.")]
    }

    /// "7 December 2026" (web `toLocaleDateString("en-GB", …)`).
    public static func date(_ now: Date, timeZone: TimeZone = .current) -> String {
        SharedFormatters.string(now, .format("d MMMM yyyy"), locale: Locale(identifier: "en_GB"), timeZone: timeZone)
    }

    private static func escape(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            if scalar == "\\" || scalar == "(" || scalar == ")" { out += "\\" + String(scalar) }
            else if scalar.value >= 0x20 && scalar.value <= 0x7e { out.unicodeScalars.append(scalar) }
            else { out += "?" }
        }
        return out
    }

    /// The PDF bytes (web `recoveryKeyPdf`).
    public static func data(key: String, email: String, product: String = "SocialHub", now: Date = Date(),
                            timeZone: TimeZone = .current) -> Data {
        var y = 780
        let content = lines(key: key, email: email, product: product, date: date(now, timeZone: timeZone)).map { line -> String in
            y -= line.size == 16 ? 44 : line.size == 20 ? 0 : 22
            let text = "BT /F1 \(line.size) Tf 56 \(y) Td (\(escape(line.text))) Tj ET"
            if line.size == 16 { y -= 18 }
            return text
        }.joined(separator: "\n")
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            "<< /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream",
        ]
        var pdf = "%PDF-1.4\n"
        var offsets: [Int] = []
        for (index, body) in objects.enumerated() {
            offsets.append(pdf.utf8.count)
            pdf += "\(index + 1) 0 obj\n\(body)\nendobj\n"
        }
        let xref = pdf.utf8.count
        pdf += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        pdf += offsets.map { String(repeating: "0", count: max(0, 10 - String($0).count)) + "\($0) 00000 n \n" }.joined()
        pdf += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Data(pdf.utf8)
    }

    /// The last 4 characters of a recovery key, for the "type them to confirm" step.
    public static func lastFour(_ key: String) -> String {
        String(key.unicodeScalars.filter { $0.isASCII && CharacterSet.alphanumerics.contains($0) }.map(Character.init).suffix(4)).uppercased()
    }

    /// Whether what was typed matches (case and surrounding spaces ignored).
    public static func confirms(_ typed: String, key: String) -> Bool {
        let four = lastFour(key)
        return !four.isEmpty && typed.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == four
    }
}

/// `password_login`: signed in, or the second step it asks for.
public enum PasswordLoginStep: String, Sendable {
    case emailCode = "email_code"
    case authenticator
}

/// `recover`: the new recovery key (shown once) and the status to adopt after it is saved.
public struct RecoveredAccount: Equatable, Sendable {
    public var recoveryKey: String
    public var status: CoreStatus
}

extension LiveSession {
    /// A finished login on this device: the app state follows the core.
    func didLogIn(_ status: CoreStatus) {
        adopt(status)
        if isSignedIn { newDeviceSignIn = true }
        // adopt starts the chat refresh. The account form can close as soon as the core has
        // authenticated and committed the journal, even when loading Chats is slow.
    }

    /// Email + password (docs/specs/login.md). Returns nil when signed in, else the second step
    /// (asked only after a correct password; `invalid_credentials` otherwise).
    public func passwordLogin(email: String, password: String) async throws -> PasswordLoginStep? {
        await start()
        let result = try await call("password_login", [
            "email": .string(email.trimmingCharacters(in: .whitespacesAndNewlines)), "password": .string(password),
        ])
        if let step = result["step"].string { return PasswordLoginStep(rawValue: step) ?? .emailCode }
        didLogIn(CoreStatus(result))
        return nil
    }

    public func migratePasswordLogin(email: String, password: String, method: PasswordLoginStep) async throws {
        await start()
        try await call("password_login_migrate", [
            "email": .string(email.trimmingCharacters(in: .whitespacesAndNewlines)),
            "password": .string(password), "method": .string(method == .emailCode ? "email" : "authenticator"),
        ])
    }

    /// The emailed or authenticator code of the waiting password login.
    public func passwordLoginCode(_ code: String) async throws {
        didLogIn(CoreStatus(try await call("password_login_code", ["code": .string(code.trimmingCharacters(in: .whitespaces))])))
    }

    public func passwordLoginResend() async throws {
        try await call("password_login_resend")
    }

    /// Forgotten password: emails a code when the address has a recovery key (same answer either way).
    public func recoverEmailCode(_ email: String) async throws -> String {
        await start()
        let result = try await call("recover_email_code", ["email": .string(email.trimmingCharacters(in: .whitespacesAndNewlines))])
        return result["verification_id"].text ?? ""
    }

    /// Recovers the account with the key and sets a new password. The new key is shown once;
    /// call `finishRecovery` after it is saved.
    public func recover(email: String, verificationId: String, code: String, recoveryKey: String,
                        password: String) async throws -> RecoveredAccount {
        let result = try await call("recover", [
            "email": .string(email.trimmingCharacters(in: .whitespacesAndNewlines)), "verification_id": .string(verificationId),
            "code": .string(code.trimmingCharacters(in: .whitespaces)), "recovery_key": .string(recoveryKey),
            "password": .string(password),
        ])
        return RecoveredAccount(recoveryKey: result["recovery_key"].string ?? "", status: CoreStatus(result))
    }

    public func finishRecovery(_ recovered: RecoveredAccount) async {
        didLogIn(recovered.status)
    }

    public func accountProtection() async throws -> AccountProtection {
        AccountProtection(try await call("account_protection"))
    }

    /// `off` needs a recent re-authentication and the password (checked on this device).
    public func setSecondFactor(_ method: SecondFactor, password: String? = nil) async throws {
        var args: [String: JSONValue] = ["method": .string(method.rawValue)]
        if let password { args["password"] = .string(password) }
        try await call("second_factor_set", .object(args))
    }

    /// The setup key and the `otpauth://` URI for the QR code.
    public func startAuthenticator() async throws -> (secret: String, uri: String) {
        let result = try await call("authenticator_start")
        return (result["secret"].string ?? "", result["uri"].string ?? "")
    }

    public func confirmAuthenticator(_ code: String) async throws {
        try await call("authenticator_confirm", ["code": .string(code)])
    }
}

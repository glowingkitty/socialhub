// i18n-ignore-file: what is left are storage keys and the recovery-key PDF, an English document drawn in standard Helvetica (WinAnsi, no other scripts; web recovery-key-pdf.ts). UI copy uses L10n.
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
    public static var title: String { L10n.Privacy.protectionTitle }
    public static var protected: String { L10n.Privacy.protectionProtected }
    public static var partly: String { L10n.Privacy.protectionPartly }
    public static var atRisk: String { L10n.Privacy.protectionAtRisk }
    public static func passkeys(_ n: Int) -> String { L10n.Privacy.protectionPasskeys(count: n) }
    public static var recoveryOn: String { L10n.Privacy.protectionRecoveryOn }
    public static var recoveryOff: String { L10n.Privacy.protectionRecoveryOff }
    public static func factorLine(_ factor: SecondFactor) -> String {
        switch factor {
        case .email: L10n.Privacy.protectionFactorLineEmail
        case .authenticator: L10n.Privacy.protectionFactorLineAuthenticator
        case .off: L10n.Privacy.protectionFactorLineOff
        }
    }
    public static var factorTitle: String { L10n.Privacy.protectionFactorTitle }
    public static var factorNote: String { L10n.Privacy.protectionFactorNote }
    public static var factorEmail: String { L10n.Privacy.protectionFactorEmail }
    public static var factorEmailNote: String { L10n.Privacy.protectionFactorEmailNote }
    public static var factorAuthenticator: String { L10n.Privacy.protectionFactorAuthenticator }
    public static var factorAuthenticatorNote: String { L10n.Privacy.protectionFactorAuthenticatorNote }
    public static var factorOff: String { L10n.Privacy.protectionFactorOff }
    public static var factorOffNote: String { L10n.Privacy.protectionFactorOffNote }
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
    public static var offTitle: String { L10n.Privacy.protectionOffTitle }
    public static var offWarning: String { L10n.Privacy.protectionOffWarning }
    public static var offPassword: String { L10n.Privacy.protectionOffPassword }
    public static var offConfirm: String { L10n.Privacy.protectionOffConfirm }
    public static var offDone: String { L10n.Privacy.protectionOffDone }
    public static var onDone: String { L10n.Privacy.protectionOnDone }
    public static var wrongPassword: String { L10n.Privacy.protectionWrongPassword }
    public static var authTitle: String { L10n.Privacy.protectionAuthTitle }
    public static var authNote: String { L10n.Privacy.protectionAuthNote }
    public static var authKey: String { L10n.Privacy.protectionAuthKey }
    public static var authCode: String { L10n.Privacy.protectionAuthCode }
    public static var authConfirm: String { L10n.Privacy.protectionAuthConfirm }
    public static var authQRLabel: String { L10n.Privacy.protectionAuthQrLabel }
    public static var preparing: String { L10n.Privacy.protectionPreparing }
    public static var savedTitle: String { L10n.Privacy.protectionSavedTitle }
    public static var savedNote: String { L10n.Privacy.protectionSavedNote }
    public static var saveToPasswords: String { L10n.Privacy.protectionSaveToPasswords }
    public static var downloadPdf: String { L10n.Privacy.protectionDownloadPdf }
    public static var copy: String { L10n.Common.copy }
    public static var copied: String { L10n.Privacy.protectionCopied }
    public static var passwordsFailed: String { L10n.Privacy.protectionPasswordsFailed }
    public static var confirmLabel: String { L10n.Privacy.protectionConfirmLabel }
    public static var confirmNote: String { L10n.Privacy.protectionConfirmNote }
    public static var confirmDone: String { L10n.Common.done }
    /// The password-manager entry (separate from the account password's entry).
    public static func passwordsAccount(_ email: String) -> String { L10n.Privacy.protectionPasswordsAccount(email: email) }
    public static let pdfFilename = "SocialHub recovery key.pdf" // i18n-ignore: the PDF is an English document (web recovery-key-pdf.ts)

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
        if text.contains("invalid_authenticator_code") { return L10n.Privacy.protectionErrorCodeWrong }
        if text.contains("passkey_cancelled") { return L10n.Privacy.errorPasskeyCancelled }
        if text.contains("too_many_attempts") { return L10n.Privacy.errorTooManyAttempts }
        return L10n.Common.errorGeneric
    }
}

/// The login and recovery forms' wording (web AccountGate `LogIn`, `Recover`).
public enum LoginCopy {
    public static var passkey: String { L10n.Onboarding.logInWithPasskey }
    public static var or: String { L10n.Onboarding.or }
    public static var email: String { L10n.Onboarding.email }
    public static var password: String { L10n.Onboarding.password }
    public static var withPassword: String { L10n.Onboarding.logInWithPassword }
    public static var loggingIn: String { L10n.Onboarding.loggingIn }
    public static var forgot: String { L10n.Onboarding.forgotPassword }
    public static var logIn: String { L10n.Onboarding.logIn }
    public static func emailCodeNote(_ email: String) -> String { L10n.Onboarding.loginCodeSent(email: email) }
    public static var authenticatorNote: String { L10n.Onboarding.enterAuthenticatorCode }
    public static var emailCodeLabel: String { L10n.Onboarding.emailCodeLabel }
    public static var authenticatorLabel: String { L10n.Onboarding.authenticatorCodeLabel }
    public static var resend: String { L10n.Onboarding.sendNewCode }
    public static var resent: String { L10n.Onboarding.newCodeSent }
    public static var startOver: String { L10n.Onboarding.startOver }
    public static var lostAuthenticator: String { L10n.Onboarding.lostAuthenticator }
    public static var invalidEmail: String { L10n.Onboarding.enterValidEmail }
    public static var loggedIn: String { L10n.Onboarding.loggedIn }

    public static var recoverIntro: String { L10n.Onboarding.recoverIntro }
    public static func recoverSent(_ email: String) -> String { L10n.Onboarding.recoverCodeSent(email: email) }
    public static var recoveryKey: String { L10n.Onboarding.recoveryKey }
    public static var newPassword: String { L10n.Onboarding.newPassword }
    public static var repeatPassword: String { L10n.Onboarding.repeatNewPassword }
    public static var recover: String { L10n.Onboarding.recoverAccount }
    public static var sendCode: String { L10n.Onboarding.sendCode }
    public static var backToLogIn: String { L10n.Onboarding.backToLogIn }
    public static var newKeyNote: String { L10n.Onboarding.recoveredNote }
    public static var newKeyTitle: String { L10n.Onboarding.newRecoveryKeyTitle }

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
    public static var title: String { L10n.Privacy.protectTitle }
    public static var body: String { L10n.Privacy.protectBody }
    public static var primary: String { L10n.Privacy.protectPrimary }
    public static var notNow: String { L10n.Onboarding.notNow }
    public static var dialogTitle: String { L10n.Privacy.protectDialogTitle }
    public static var passkeyTitle: String { L10n.Onboarding.addPasskey }
    public static var passkeyNote: String { L10n.Privacy.protectPasskeyNote }
    public static var recoveryTitle: String { L10n.Privacy.protectRecoveryTitle }
    public static var recoveryNote: String { L10n.Privacy.protectRecoveryNote }
    public static var signOutTitle: String { L10n.Privacy.protectSignOutTitle }
    public static var signOutBody: String { L10n.Privacy.protectSignOutBody }
    public static var signOutAnyway: String { L10n.Privacy.protectSignOutAnyway }
    public static var done: String { L10n.Privacy.protectionProtected }
    public static var passkeyAdded: String { L10n.Onboarding.passkeyAdded }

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

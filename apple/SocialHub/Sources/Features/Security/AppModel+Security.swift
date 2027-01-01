// Settings → Security actions (docs/specs/account-security.md): the device list, remote
// sign-out, and the changes that need a recent "Confirm it’s you" (password, recovery key,
// passkeys, the second step), account protection (the status, the authenticator setup and the
// "Protect your account" card and sign-out ask). A change that answers `reauthentication_required` opens the re-auth sheet, which
// runs the same change again once confirmed. The fixture demo acts locally.
//
// Web counterparts: frontend/src/lib/components/SecuritySettings.tsx, frontend/src/lib/backend/real.ts,
// frontend/src/lib/components/AccountProtection.tsx, frontend/src/lib/protect-account.ts,
// frontend/src/lib/demo-security.ts, frontend/src/lib/backend/AccountGate.tsx (AccountSheet sign out)
import Foundation
import SocialHubKit

/// A change that may need "Confirm it’s you" first.
enum SecurityAction: Equatable {
    case changePassword(String)
    case createRecoveryKey
    case removeRecoveryKey
    case addPasskey
    case replaceBackupCodes
    case renamePasskey(String, String)
    case removePasskey(String)
    /// "Login on a new device": `off` needs the password (and a recent "Confirm it’s you").
    case setSecondFactor(SecondFactor, password: String?)
    /// From the "Protect your account" dialog (the same changes, its own wording after).
    case protectWithPasskey
    case protectWithRecoveryKey
    /// Settings → Account → Email: a code to the new address, then the change.
    case sendEmailCode(String)
    case changeEmail(String, verificationId: String, code: String)
}

/// The dialogs of Settings → Security (shown over the settings menu).
enum SecuritySheetKind: Equatable, Identifiable {
    case signOut(SecurityDevice)
    case signOutOthers
    case changePassword
    case authenticatorReset(String)
    case backupReplace
    case backupCodes([String])
    case passkey(SecurityPasskey, label: String, rename: Bool)
    case reauth(SecurityAction)
    case recoveryKey(String)
    case authenticatorSetup
    case secondFactorOff
    /// "Protect your account"; `signOut`: asked before signing out of an unprotected account.
    case protectAccount(signOut: Bool, recoveryOnly: Bool = false)
    /// A recovery key made from the protect dialog ("Your recovery key").
    case protectRecoveryKey(String)

    var id: String {
        switch self {
        case .signOut(let device): "sign-out-\(device.id)" // i18n-ignore: id
        case .signOutOthers: "sign-out-others"
        case .changePassword: "change-password"
        case .authenticatorReset: "authenticator-reset"
        case .backupReplace: "backup-replace"
        case .backupCodes: "backup-codes"
        case .passkey(let key, _, let rename): "\(key.id)-\(rename)" // i18n-ignore: sheet identity
        case .reauth: "reauth"
        case .recoveryKey: "recovery-key"
        case .authenticatorSetup: "authenticator-setup"
        case .secondFactorOff: "second-factor-off"
        case .protectAccount(let signOut, _): signOut ? "protect-account-sign-out" : "protect-account"
        case .protectRecoveryKey: "protect-recovery-key"
        }
    }
}

extension AppModel {
    /// A signed-in account on the live core (guests have no devices list).
    var securityAccount: LiveSession? {
        guard let live = guest.live, live.isSignedIn else { return nil }
        return live
    }

    /// The fixture demo (no live core): sample devices, local actions.
    var securityDemo: Bool { !guest.isLive }

    /// Settings → Security (a tapped security alert).
    func openSecuritySettings() {
        securitySettingsPending = true
        overlay = .menu
    }

    func securityDevices() async throws -> [SecurityDevice] {
        if let live = securityAccount { return try await live.securityDevices().ordered }
        return securityDemo ? SecurityDevices(devices: demoSecurityDevices).ordered : []
    }

    func securityPasskeys() async throws -> [SecurityPasskey] {
        if let live = securityAccount { return try await live.securityPasskeys() }
        return securityDemo ? demoPasskeys : []
    }

    func securityBackupCodeCount() async throws -> Int {
        if let live = securityAccount { return try await live.backupCodeCount() }
        return demoBackupCodeCount
    }

    func recoveryStatus() async throws -> RecoveryStatus? {
        if let live = securityAccount { return try await live.recoveryStatus() }
        return securityDemo ? RecoveryStatus(recoveryKey: demoRecoveryKey) : nil
    }

    func signOutDevice(_ device: SecurityDevice) async throws {
        if let live = securityAccount {
            try await live.signOutDevice(device.id)
        } else {
            demoSecurityDevices.removeAll { $0.id == device.id }
        }
        securityRevision += 1
    }

    func signOutOtherDevices() async throws {
        if let live = securityAccount {
            try await live.signOutOtherDevices()
        } else {
            demoSecurityDevices.removeAll { !$0.current }
        }
        securityRevision += 1
    }

    func reauthOptions() async throws -> ReauthOptions {
        if let live = securityAccount { return try await live.reauthOptions() }
        return ReauthOptions(methods: [.email], email: "you@example.org")
    }

    func sendReauthCode() async throws -> String {
        if let live = securityAccount { return try await live.sendReauthCode() }
        return "demo"
    }

    func reauthenticate(_ proof: DeleteReauth) async throws {
        if let live = securityAccount { return try await live.reauthenticate(proof) }
        // Demo (same as frontend/src/lib/demo-security.ts): any 6-digit code confirms.
        demoReauthUntil = Date().addingTimeInterval(10 * 60)
    }

    func reauthenticate(passkey options: ReauthOptions) async throws {
        guard let live = securityAccount else { return }
        try await live.reauthenticate(passkey: options, authorizer: SystemPasskeys())
    }

    /// Runs a security change. Returns nil when it is done (or "Confirm it’s you" took over),
    /// otherwise the message to show.
    @discardableResult
    func runSecurity(_ action: SecurityAction) async -> String? {
        do {
            if let live = securityAccount {
                switch action {
                case .changePassword(let password):
                    try await live.changePassword(password)
                    securitySheet = nil
                    notify(SecurityCopy.passwordChanged)
                case .createRecoveryKey:
                    let key = try await live.createRecoveryKey()
                    securitySheet = .recoveryKey(key)
                case .removeRecoveryKey:
                    try await live.removeRecoveryKey()
                    securitySheet = nil
                    notify(SecurityCopy.recoveryRemoved)
                case .addPasskey:
                    try await live.enrollPasskey(SystemPasskeys())
                    securitySheet = nil
                    notify(SecurityCopy.passkeyAdded)
                case .replaceBackupCodes:
                    securitySheet = .backupCodes(try await live.replaceBackupCodes())
                case .renamePasskey(let id, let name):
                    try await live.renamePasskey(id, name: name)
                    securitySheet = nil
                case .removePasskey(let id):
                    try await live.removePasskey(id)
                    securitySheet = nil
                case .setSecondFactor(let method, let password):
                    try await live.setSecondFactor(method, password: password)
                    securitySheet = nil
                    notify(method == .off ? ProtectionCopy.offDone : ProtectionCopy.onDone)
                case .protectWithPasskey:
                    try await live.enrollPasskey(SystemPasskeys())
                    securitySheet = nil
                    protectAsk = false
                    notify(ProtectAccountPolicy.passkeyAdded)
                case .protectWithRecoveryKey:
                    securitySheet = .protectRecoveryKey(try await live.createRecoveryKey())
                case .sendEmailCode(let email):
                    emailChange = EmailChange(email: email, verificationId: try await live.sendEmailChangeCode(email))
                    securitySheet = nil
                case .changeEmail(let email, let id, let code):
                    try await live.changeEmail(email, verificationId: id, code: code)
                    emailChanged(to: email)
                }
            } else if Self.demoNeedsReauth(action), Date() > demoReauthUntil {
                securitySheet = .reauth(action)
                return nil
            } else {
                try runDemoSecurity(action)
            }
            securityRevision += 1
            return nil
        } catch {
            if SecurityCopy.needsReauth(error) {
                securitySheet = .reauth(action)
                return nil
            }
            if action == .addPasskey { return CoreErrors.accountMessage(error) }
            switch action {
            case .sendEmailCode, .changeEmail: return AccountCopy.errorText(error)
            case .setSecondFactor, .protectWithPasskey, .protectWithRecoveryKey: return ProtectionCopy.errorText(error)
            default: return SecurityCopy.friendly(error)
            }
        }
    }

    /// The web demo asks "Confirm it’s you" for these (demo-security.ts `confirmed()`).
    private static func demoNeedsReauth(_ action: SecurityAction) -> Bool {
        if case .setSecondFactor(let method, _) = action { return method == .off }
        return true
    }

    private func runDemoSecurity(_ action: SecurityAction) throws {
        switch action {
        case .sendEmailCode(let email):
            emailChange = EmailChange(email: email, verificationId: "demo")
            securitySheet = nil
        case .changeEmail(let email, _, let code):
            guard code.count == 6 else { throw CoreError("403: invalid_verification") }
            demoEmail = email
            emailChanged(to: email)
        case .changePassword:
            securitySheet = nil
            notify(SecurityCopy.passwordChanged)
        case .createRecoveryKey:
            demoRecoveryKey = true
            securitySheet = .recoveryKey(Self.sampleRecoveryKey())
        case .removeRecoveryKey:
            demoRecoveryKey = false
            securitySheet = nil
            notify(SecurityCopy.recoveryRemoved)
        case .addPasskey:
            demoPasskeys.append(SecurityPasskey(id: UUID().uuidString))
            securitySheet = nil
            notify(SecurityCopy.passkeyAdded)
        case .replaceBackupCodes:
            demoBackupCodeCount = 5
            securitySheet = .backupCodes((0..<demoBackupCodeCount).map { _ in "B-" + Self.sampleRecoveryKey() })
        case .renamePasskey(let id, let name):
            if let index = demoPasskeys.firstIndex(where: { $0.id == id }) {
                demoPasskeys[index].name = name
            }
            securitySheet = nil
        case .removePasskey(let id):
            demoPasskeys.removeAll { $0.id == id }
            securitySheet = nil
        case .setSecondFactor(let method, let password):
            if method == .off, (password ?? "").count < 12 { throw CoreError("wrong_password") }
            if method == .authenticator, !demoAuthenticator { throw CoreError("409: authenticator_not_enrolled") }
            demoSecondFactor = method
            securitySheet = nil
            notify(method == .off ? ProtectionCopy.offDone : ProtectionCopy.onDone)
        case .protectWithPasskey:
            demoPasskeys.append(SecurityPasskey(id: UUID().uuidString))
            securitySheet = nil
            protectAsk = false
            notify(ProtectAccountPolicy.passkeyAdded)
        case .protectWithRecoveryKey:
            demoRecoveryKey = true
            securitySheet = .protectRecoveryKey(Self.sampleRecoveryKey())
        }
    }

    // MARK: Account protection

    /// The fixture demo's account protection (web demo-security.ts).
    private var demoProtection: AccountProtection {
        AccountProtection(secondFactor: demoSecondFactor, authenticatorEnrolled: demoAuthenticator, passkeys: demoPasskeys.count,
                          recoveryKey: demoRecoveryKey, createdAt: Date().addingTimeInterval(-12 * 86_400),
                          hasConnections: true, email: "you@example.org")
    }

    func accountProtection() async throws -> AccountProtection? {
        if let live = securityAccount { return try await live.accountProtection() }
        return securityDemo ? demoProtection : nil
    }

    /// The setup key and `otpauth://` URI for the authenticator QR code.
    func startAuthenticator() async throws -> (secret: String, uri: String) {
        if let live = securityAccount { return try await live.startAuthenticator() }
        demoAuthenticatorPending = true
        // A sample setup key (not a real account secret), as in the web demo.
        let secret = "JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP"
        return (secret, "otpauth://totp/SocialHub:you%40example.org?secret=\(secret)&issuer=SocialHub&algorithm=SHA1&digits=6&period=30")
    }

    func confirmAuthenticator(_ code: String) async throws {
        if let live = securityAccount { return try await live.confirmAuthenticator(code) }
        guard demoAuthenticatorPending, LoginCopy.isCode(code) else { throw CoreError("403: invalid_authenticator_code") }
        demoAuthenticator = true
        demoAuthenticatorPending = false
    }

    /// Claims the recommendation from an open chat. The server counts messages and makes
    /// the claim apply across devices.
    func refreshProtectAsk(now: Date = Date()) async {
        let owner = securityAccount?.status?.accountId
        if recoveryPromptOwner != owner {
            recoveryPromptOwner = owner
            recoveryPromptClaimed = false
            protectAsk = false
        }
        let notifications = NotificationAskFlow.shared
        guard !recoveryPromptClaimed, !recoveryPromptChecking, notifications.shown == nil,
              !ProtectAccountPolicy.recoveryPromptDeferred(lastPromptAt: notifications.lastShownAt, now: now)
        else { return }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-SHUITest") {
            guard arguments.contains("-SHProtectCard"), !demoRecoveryKey else { return }
        } else {
            guard let live = securityAccount else { return }
            recoveryPromptChecking = true
            defer { recoveryPromptChecking = false }
            guard (try? await live.claimRecoveryPrompt()) == true,
                  recoveryPromptOwner == owner, securityAccount?.status?.accountId == owner else { return }
        }
        recoveryPromptClaimed = true
        protectAsk = true
    }

    func dismissProtectCard() {
        protectAsk = false
    }

    /// Log out, but first offer to protect an account without a passkey or recovery key (web
    /// AccountSheet "Before you sign out").
    func requestSignOut() {
        guard let live = securityAccount else { return signOutLive() }
        Task {
            if let protection = try? await live.accountProtection(), !protection.isProtected {
                securitySheet = .protectAccount(signOut: true)
            } else {
                signOutLive()
            }
        }
    }

    /// A key in the recovery format (Crockford base32 in groups of four) for the demo only.
    static func sampleRecoveryKey() -> String {
        let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
        let characters = (0..<52).map { _ in alphabet.randomElement()! }
        return stride(from: 0, to: characters.count, by: 4)
            .map { String(characters[$0..<min($0 + 4, characters.count)]) }
            .joined(separator: "-")
    }
}

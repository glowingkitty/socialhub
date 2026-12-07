// Settings → Security actions (docs/specs/account-security.md): the device list, remote
// sign-out, and the changes that need a recent "Confirm it’s you" (password, recovery key,
// passkeys). A change that answers `reauthentication_required` opens the re-auth sheet, which
// runs the same change again once confirmed. The fixture demo acts locally.
//
// Web counterparts: frontend/src/lib/components/SecuritySettings.tsx, frontend/src/lib/backend/real.ts
import Foundation
import SocialHubKit

/// A change that may need "Confirm it’s you" first.
enum SecurityAction: Equatable {
    case changePassword(String)
    case createRecoveryKey
    case removeRecoveryKey
    case addPasskey
}

/// The dialogs of Settings → Security (shown over the settings menu).
enum SecuritySheetKind: Equatable, Identifiable {
    case signOut(SecurityDevice)
    case signOutOthers
    case changePassword
    case reauth(SecurityAction)
    case recoveryKey(String)

    var id: String {
        switch self {
        case .signOut(let device): "sign-out-\(device.id)"
        case .signOutOthers: "sign-out-others"
        case .changePassword: "change-password"
        case .reauth: "reauth"
        case .recoveryKey: "recovery-key"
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
                    notify("Recovery key removed.")
                case .addPasskey:
                    try await live.enrollPasskey(SystemPasskeys())
                    securitySheet = nil
                    notify("Passkey added. You can log in with it now.")
                }
            } else if Date() > demoReauthUntil {
                securitySheet = .reauth(action)
                return nil
            } else {
                runDemoSecurity(action)
            }
            securityRevision += 1
            return nil
        } catch {
            if SecurityCopy.needsReauth(error) {
                securitySheet = .reauth(action)
                return nil
            }
            if action == .addPasskey { return CoreErrors.accountMessage(error) }
            return SecurityCopy.friendly(error)
        }
    }

    private func runDemoSecurity(_ action: SecurityAction) {
        switch action {
        case .changePassword:
            securitySheet = nil
            notify(SecurityCopy.passwordChanged)
        case .createRecoveryKey:
            demoRecoveryKey = true
            securitySheet = .recoveryKey(Self.sampleRecoveryKey())
        case .removeRecoveryKey:
            demoRecoveryKey = false
            securitySheet = nil
            notify("Recovery key removed.")
        case .addPasskey:
            securitySheet = nil
            notify("Passkey added. You can log in with it now.")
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

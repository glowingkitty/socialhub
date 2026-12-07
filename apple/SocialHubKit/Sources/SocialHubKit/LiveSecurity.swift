// Settings → Security against the shared core (docs/specs/account-security.md): the signed-in
// devices, remote sign-out, re-authentication ("Confirm it’s you"), password change and the
// recovery key. Policy (what needs re-authentication, the device gate, alerts) lives in the
// Rust core and the server; this file only shapes the JSON for the views.
//
// Web counterparts: frontend/src/lib/components/SecuritySettings.tsx, frontend/src/lib/backend/real.ts
import Foundation

/// One signed-in device of the account (`security_devices`).
public struct SecurityDevice: Equatable, Sendable, Identifiable {
    public var id: String
    public var label: String
    public var platform: String
    public var createdAt: Date?
    public var lastSeenAt: Date?
    public var current: Bool

    public init(id: String, label: String, platform: String, createdAt: Date?, lastSeenAt: Date?, current: Bool) {
        self.id = id; self.label = label; self.platform = platform
        self.createdAt = createdAt; self.lastSeenAt = lastSeenAt; self.current = current
    }

    public init(_ json: JSONValue) {
        id = json["id"].string ?? ""
        platform = json["platform"].string ?? ""
        label = json["label"].text ?? "Unknown device"
        createdAt = json["created_at"].string.flatMap(SharedFormatters.parseISO)
        lastSeenAt = json["last_seen_at"].string.flatMap(SharedFormatters.parseISO)
        current = json["current"].bool == true
    }
}

public struct SecurityDevices: Equatable, Sendable {
    public var devices: [SecurityDevice]
    public var reauthUntil: Date?
    public init(devices: [SecurityDevice], reauthUntil: Date? = nil) { self.devices = devices; self.reauthUntil = reauthUntil }
    public init(_ json: JSONValue) {
        devices = (json["devices"].array ?? []).map(SecurityDevice.init)
        reauthUntil = json["reauth_until"].string.flatMap(SharedFormatters.parseISO)
    }
    /// This device first, then the others (the server sorts by activity).
    public var ordered: [SecurityDevice] { devices.filter(\.current) + devices.filter { !$0.current } }
    public var others: [SecurityDevice] { devices.filter { !$0.current } }
}

/// How this device can confirm it’s you (`security_reauth_options`; same shape as deletion).
public struct ReauthOptions: Equatable, Sendable {
    public var methods: [DeleteOptions.Method]
    public var email: String?
    public var passkeyChallenge: DeleteOptions.PasskeyChallenge?
    public init(methods: [DeleteOptions.Method], email: String? = nil, passkeyChallenge: DeleteOptions.PasskeyChallenge? = nil) {
        self.methods = methods; self.email = email; self.passkeyChallenge = passkeyChallenge
    }
    public init(_ json: JSONValue) {
        methods = (json["methods"].array ?? []).compactMap { $0.string.flatMap(DeleteOptions.Method.init(rawValue:)) }
            .filter { $0 != .confirm }
        email = json["email"].text
        if let id = json["passkey"]["challenge_id"].text, json["passkey"]["options"].object != nil {
            passkeyChallenge = DeleteOptions.PasskeyChallenge(id: id, options: json["passkey"]["options"])
        }
    }
}

/// `recovery_status`: which unlock routes the account has.
public struct RecoveryStatus: Equatable, Sendable {
    public var recoveryKey: Bool
    public var password: Bool
    public var passkeys: Int
    public init(recoveryKey: Bool, password: Bool = true, passkeys: Int = 0) {
        self.recoveryKey = recoveryKey; self.password = password; self.passkeys = passkeys
    }
    public init(_ json: JSONValue) {
        recoveryKey = json["recovery_key"].bool == true
        password = json["password"].bool ?? true
        passkeys = json["passkeys"].int ?? 0
    }
}

/// The wording of Settings → Security (same as the web).
public enum SecurityCopy {
    public static let devicesTitle = "Devices"
    public static let devicesNote = "Devices signed in to your account. Sign out any you don’t recognise."
    public static let thisDevice = "This device"
    public static let signOut = "Sign out"
    public static let signOutOthers = "Sign out of all other devices"
    public static let signOutOthersQuestion = "Sign out of all other devices?"
    public static func signOutQuestion(_ label: String) -> String { "Sign out \(label)?" }
    public static let signOutExplain = "It loses access at once, and its data is cleared the next time it connects. To use it again, sign in with an email code, a passkey or a device link."
    public static let signOutSmallPrint = "Signing out can’t take back data a device already downloaded."
    public static let passwordTitle = "Password and passkeys"
    public static let changePassword = "Change password"
    public static let newPassword = "New password"
    public static let repeatPassword = "Repeat new password"
    public static let passwordChanged = "Password changed."
    public static let passwordTooShort = "Choose a password with at least 12 characters."
    public static let passwordsDiffer = "The passwords don’t match."
    public static let addPasskey = "Add a passkey"
    public static let recoveryTitle = "Recovery key"
    public static let recoveryHave = "You have a recovery key."
    public static let recoveryNone = "No recovery key yet. It lets you back in if you forget your password."
    public static let recoveryCreate = "Create a recovery key"
    public static let recoveryReplace = "Replace recovery key"
    public static let recoveryRemove = "Remove recovery key"
    public static let recoveryNewTitle = "Your new recovery key"
    public static let recoveryNewNote = "Store it offline. It is shown once. Anyone with it and your email address can unlock your account."
    public static let alertsTitle = "Security alerts"
    public static let alertsNote = "We email you and send a notification when a new device signs in, when your password, passkeys or recovery key change, and when your recovery key is used. These alerts can’t be turned off."
    public static let appLockTitle = "App lock"
    public static let appLockSwitch = "Lock SocialHub"
    public static let appLockAfter = "Lock after"
    public static let appLockAppleNote = "Unlock with Face ID, Touch ID or your device passcode."
    public static let guestNote = "Devices, password and recovery key are for accounts."
    public static let reauthTitle = "Confirm it’s you"
    public static let reauthNote = "For your security, confirm it’s you before you change this."
    public static let lockedTitle = "SocialHub is locked"
    public static let unlock = "Unlock"
    public static let logOut = "Log out"

    /// "Signed in 6 Dec · Active today".
    public static func deviceLine(_ device: SecurityDevice, now: Date = Date(), calendar: Calendar = .current,
                                  timeZone: TimeZone = .current) -> String {
        var parts: [String] = []
        if let created = device.createdAt { parts.append("Signed in \(day(created, now: now, calendar: calendar, timeZone: timeZone))") }
        if let seen = device.lastSeenAt { parts.append("Active \(day(seen, now: now, calendar: calendar, timeZone: timeZone))") }
        return parts.joined(separator: " · ")
    }

    /// "today", "yesterday" or "6 Dec" (with the year when it isn't this year).
    public static func day(_ date: Date, now: Date, calendar: Calendar = .current, timeZone: TimeZone = .current) -> String {
        var cal = calendar
        cal.timeZone = timeZone
        if cal.isDate(date, inSameDayAs: now) { return "today" }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(date, inSameDayAs: yesterday) { return "yesterday" }
        let pattern = cal.component(.year, from: date) == cal.component(.year, from: now) ? "d MMM" : "d MMM yyyy"
        return SharedFormatters.string(date, .format(pattern), locale: Locale(identifier: "en_GB"), timeZone: timeZone)
    }

    /// The message for a failed security action.
    public static func friendly(_ error: Error) -> String {
        let text = String(describing: error)
        if text.contains("invalid_verification") { return "That code is wrong or expired. Request a new one." }
        if text.contains("invalid_authenticator_code") { return "That authenticator code is wrong. Try the next one." }
        if text.contains("passkey_cancelled") { return "Passkey check cancelled." }
        if text.contains("too_many_attempts") { return "Too many attempts. Please wait and try again." }
        if text.contains("reauthentication_required") { return "Confirm it’s you first." }
        if text.contains("password_too_short") { return passwordTooShort }
        if text.contains("current_device") { return "Use Log out for this device." }
        return "Something went wrong. Please try again."
    }

    /// Whether a failed change needs "Confirm it’s you" first (then it is retried).
    public static func needsReauth(_ error: Error) -> Bool {
        String(describing: error).contains("reauthentication_required")
    }

    /// The minimum the core enforces too (`password_too_short_min_12`).
    public static func passwordProblem(_ password: String, repeated: String) -> String? {
        if password.count < 12 { return passwordTooShort }
        if password != repeated { return passwordsDiffer }
        return nil
    }

    /// Sample devices of the fixture demo (no server).
    public static func demoDevices(now: Date = Date()) -> [SecurityDevice] {
        [SecurityDevice(id: "demo-this", label: thisDevice, platform: "this", createdAt: now.addingTimeInterval(-12 * 86_400),
                        lastSeenAt: now, current: true),
         SecurityDevice(id: "demo-iphone", label: "iPhone", platform: "iphone", createdAt: now.addingTimeInterval(-4 * 86_400),
                        lastSeenAt: now.addingTimeInterval(-3_600), current: false)]
    }
}

/// The platform label this app reports for its device list entry (`device_platform`).
public enum DevicePlatform: String, Sendable {
    case iphone, ipad, mac, watch
}

extension CoreError {
    /// Errors after which this device must clear itself: the account was deleted elsewhere, or
    /// this device was signed out (or is no longer allowed to renew its session).
    public static func wipesDevice(_ error: Error) -> Bool {
        let text = String(describing: error)
        return text.contains("account_deleted") || text.contains("device_signed_out")
            || text.contains("device_verification_required")
    }

    /// Signed out remotely rather than deleted (the app words its notice differently).
    public static func deviceSignedOut(_ error: Error) -> Bool {
        let text = String(describing: error)
        return text.contains("device_signed_out") || text.contains("device_verification_required")
    }
}

extension LiveSession {
    /// Tells the core how this device appears in the device list (once per start).
    public func setDevicePlatform(_ platform: DevicePlatform) async {
        _ = try? await call("device_platform", ["platform": .string(platform.rawValue)])
    }

    public func securityDevices() async throws -> SecurityDevices {
        SecurityDevices(try await call("security_devices"))
    }

    /// Signs out another device of this account.
    public func signOutDevice(_ id: String) async throws {
        try await call("security_device_sign_out", ["id": .string(id)])
    }

    /// Signs out every device except this one; returns how many.
    @discardableResult
    public func signOutOtherDevices() async throws -> Int {
        try await call("security_sign_out_others")["signed_out"].int ?? 0
    }

    public func reauthOptions() async throws -> ReauthOptions {
        ReauthOptions(try await call("security_reauth_options"))
    }

    public func sendReauthCode() async throws -> String {
        try await call("security_reauth_email_code")["verification_id"].string ?? ""
    }

    /// Confirms it’s you with an authenticator or email code (or a prepared passkey assertion).
    public func reauthenticate(_ proof: DeleteReauth) async throws {
        try await call("security_reauth", proof.json)
    }

    /// Confirms it’s you with a passkey through the OS passkey sheet.
    public func reauthenticate(passkey options: ReauthOptions, authorizer: PasskeyAuthorizer) async throws {
        guard let challenge = options.passkeyChallenge else { throw CoreError("passkey_unavailable") }
        let assertion = try await authorizer.assert(try WebAuthnJSON.request(challenge.options))
        try await reauthenticate(.passkey(challengeId: challenge.id, credential: WebAuthnJSON.credential(assertion)))
    }

    public func changePassword(_ password: String) async throws {
        try await call("change_password", ["password": .string(password)])
    }

    public func recoveryStatus() async throws -> RecoveryStatus {
        RecoveryStatus(try await call("recovery_status"))
    }

    /// A new recovery key (replacing any old one); the only copy, shown once.
    public func createRecoveryKey() async throws -> String {
        try await call("recovery_key_create")["recovery_key"].string ?? ""
    }

    @discardableResult
    public func removeRecoveryKey() async throws -> RecoveryStatus {
        RecoveryStatus(try await call("recovery_key_remove"))
    }
}

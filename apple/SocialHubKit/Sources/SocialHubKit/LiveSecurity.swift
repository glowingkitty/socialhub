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
        label = json["label"].text ?? L10n.Settings.unknownDevice
        createdAt = json["created_at"].string.flatMap(SharedFormatters.parseISO)
        lastSeenAt = json["last_seen_at"].string.flatMap(SharedFormatters.parseISO)
        current = json["current"].bool == true
    }
}

public struct SecurityPasskey: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String?

    public init(id: String, name: String? = nil) {
        self.id = id
        self.name = name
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
    public static var devicesTitle: String { L10n.Settings.securityDevicesTitle }
    public static var devicesNote: String { L10n.Settings.securityDevicesNote }
    public static var thisDevice: String { L10n.Settings.securityThisDevice }
    public static var signOut: String { L10n.Settings.securitySignOut }
    public static var signOutOthers: String { L10n.Settings.securitySignOutOthers }
    public static var signOutOthersQuestion: String { L10n.Settings.securitySignOutOthersQuestion }
    public static func signOutQuestion(_ label: String) -> String { L10n.Settings.securitySignOutQuestion(device: label) }
    public static var signedOut: String { L10n.Settings.securitySignedOut }
    public static var recoveryRemoved: String { L10n.Settings.securityRecoveryRemoved }
    public static var passkeyAdded: String { L10n.Settings.securityPasskeyAdded }
    public static var signOutExplain: String { L10n.Settings.securitySignOutExplain }
    public static var signOutSmallPrint: String { L10n.Settings.securitySignOutSmallPrint }
    public static var passwordTitle: String { L10n.Settings.securityPasswordTitle }
    public static var changePassword: String { L10n.Settings.securityChangePassword }
    public static var newPassword: String { L10n.Settings.securityNewPassword }
    public static var repeatPassword: String { L10n.Settings.securityRepeatPassword }
    public static var passwordChanged: String { L10n.Settings.securityPasswordChanged }
    public static var passwordTooShort: String { L10n.Settings.securityPasswordTooShort }
    public static var passwordsDiffer: String { L10n.Settings.securityPasswordsDiffer }
    public static var addPasskey: String { L10n.Settings.addPasskey }
    public static var recoveryTitle: String { L10n.Settings.securityRecoveryTitle }
    public static var recoveryHave: String { L10n.Settings.securityRecoveryHave }
    public static var recoveryNone: String { L10n.Settings.securityRecoveryNone }
    public static var recoveryCreate: String { L10n.Settings.securityRecoveryCreate }
    public static var recoveryReplace: String { L10n.Settings.securityRecoveryReplace }
    public static var recoveryRemove: String { L10n.Settings.securityRecoveryRemove }
    public static var recoveryNewTitle: String { L10n.Settings.securityRecoveryNewTitle }
    public static var recoveryNewNote: String { L10n.Settings.securityRecoveryNewNote }
    public static var alertsTitle: String { L10n.Settings.securityAlertsTitle }
    public static var alertsNote: String { L10n.Settings.securityAlertsNote }
    public static var appLockTitle: String { L10n.Settings.appLockTitle }
    public static var appLockSwitch: String { L10n.Settings.appLockSwitch }
    public static var appLockAfter: String { L10n.Settings.appLockAfter }
    public static var appLockAppleNote: String { L10n.Settings.appLockAppleNote }
    public static var guestNote: String { L10n.Settings.securityGuestNote }
    public static var reauthTitle: String { L10n.Settings.reauthTitle }
    public static var reauthNote: String { L10n.Settings.reauthNote }
    public static var lockedTitle: String { L10n.Settings.lockedTitle }
    public static var unlock: String { L10n.Settings.unlock }
    public static var logOut: String { L10n.Settings.logOut }

    /// "Signed in 6 Dec · Active today".
    public static func deviceLine(_ device: SecurityDevice, now: Date = Date(), calendar: Calendar = .current,
                                  timeZone: TimeZone = .current) -> String {
        var parts: [String] = []
        if let created = device.createdAt { parts.append(L10n.Settings.deviceSignedIn(day: day(created, now: now, calendar: calendar, timeZone: timeZone))) }
        if let seen = device.lastSeenAt { parts.append(L10n.Settings.deviceActive(day: day(seen, now: now, calendar: calendar, timeZone: timeZone))) }
        return parts.joined(separator: " · ")
    }

    /// "today", "yesterday" or "6 Dec" (with the year when it isn't this year).
    public static func day(_ date: Date, now: Date, calendar: Calendar = .current, timeZone: TimeZone = .current) -> String {
        var cal = calendar
        cal.timeZone = timeZone
        if cal.isDate(date, inSameDayAs: now) { return L10n.Settings.dayToday }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(date, inSameDayAs: yesterday) { return L10n.Settings.dayYesterday }
        let thisYear = cal.component(.year, from: date) == cal.component(.year, from: now)
        // English keeps the day-first "6 Dec" (web `securityDay`); other languages use their own order.
        guard L10n.language == "en" else { return L10nFormat.date(date, template: thisYear ? "dMMM" : "dMMMyyyy", timeZone: timeZone) }
        return SharedFormatters.string(date, .format(thisYear ? "d MMM" : "d MMM yyyy"), locale: Locale(identifier: "en_GB"), timeZone: timeZone) // i18n-ignore: date format
    }

    /// The message for a failed security action.
    public static func friendly(_ error: Error) -> String {
        let text = String(describing: error)
        if text.contains("invalid_verification") { return L10n.Settings.errorInvalidCode }
        if text.contains("invalid_authenticator_code") { return L10n.Settings.errorAuthenticatorCode }
        if text.contains("last_passkey") { return L10n.Settings.lastPasskeyError }
        if text.contains("passkey_cancelled") { return L10n.Settings.errorPasskeyCancelled }
        if text.contains("too_many_attempts") { return L10n.Settings.errorTooManyAttempts }
        if text.contains("reauthentication_required") { return L10n.Settings.errorConfirmFirst }
        if text.contains("password_too_common") { return L10n.Onboarding.passwordStrengthCommon }
        if text.contains("password_too_short") { return passwordTooShort }
        if text.contains("current_device") { return L10n.Settings.errorCurrentDevice }
        return L10n.Common.errorGeneric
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

    /// Paused: the account goes on on another device (Guest and Plus). Never clears anything.
    public static func devicePaused(_ error: Error) -> Bool {
        String(describing: error).contains("device_paused")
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

    /// Without a paid plan: goes on with one device (nil: this one); the others are paused and keep everything.
    public func useOnlyDevice(_ id: String?) async throws {
        try await call("security_use_only", ["id": id.map { .string($0) } ?? .null])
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

    public func securityPasskeys() async throws -> [SecurityPasskey] {
        let response = try await call("passkeys")
        return (response.array ?? []).compactMap { row in
            guard let id = row["id"].text else { return nil }
            return SecurityPasskey(id: id, name: row["name"].text)
        }
    }

    public func renamePasskey(_ id: String, name: String) async throws {
        try await call("passkey_rename", ["id": .string(id), "name": .string(name)])
    }

    public func removePasskey(_ id: String) async throws {
        try await call("passkey_remove", ["id": .string(id)])
    }

    public func backupCodeCount() async throws -> Int {
        try await call("backup_code_count")["count"].int ?? 0
    }

    public func replaceBackupCodes() async throws -> [String] {
        let response = try await call("backup_codes_replace")
        return (response["codes"].array ?? []).compactMap(\.text)
    }

    public func claimRecoveryPrompt() async throws -> Bool {
        try await call("recovery_prompt_claim")["show"].bool == true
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

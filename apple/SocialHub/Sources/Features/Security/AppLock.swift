// App lock (docs/specs/account-security.md "App lock"): off by default and kept on this device
// only. Unlocks with Face ID or Touch ID, with the device passcode as fallback
// (LocalAuthentication `.deviceOwnerAuthentication`). Locks on launch and when the app was in the
// background longer than the chosen time. The web uses a PIN instead (an allowed difference:
// the browser has no device-owner check); the lock screen and its copy are the same.
//
// Lockdown (docs/specs/lockdown.md LD-11, LD-12): while it is on, `quiet` hides SocialHub from
// the system (widgets, search, suggestions, Live Activities, notification text) and a SocialHub
// code is asked at every open. The code is checked by the core (`app_lock_verify`, which also
// sets the waits after wrong codes); its state stays in this device's Keychain, never synced.
// Face ID / Touch ID is off by default and optional. "Log out" on the code screen signs out
// to the normal account recovery without clearing this device.
//
// Web counterparts: frontend/src/lib/components/AppLock.tsx, frontend/src/lib/app-lock.ts,
// frontend/src/lib/lockdown.ts
import SwiftUI
import SocialHubKit
import LocalAuthentication

@MainActor
@Observable
final class AppLockController {
    private(set) var settings = AppLockSettings.load()
    /// The lock screen covers the app.
    var locked = false
    var error = ""
    @ObservationIgnored private var backgroundedAt: Date?
    @ObservationIgnored private var launched = false
    @ObservationIgnored private var unlocking = false

    /// Lockdown is on on this device: no traces in the system, and the code lock.
    private(set) var quiet = PrivatePrefs.shared.bool(forKey: AppLockController.quietKey)
    /// In the sealed private settings, never UserDefaults: those are in iCloud and computer backups,
    /// where the flag alone would show who uses lockdown.
    /// `socialhub-…` so a sign-out or deletion wipe (DeviceWipe) forgets it with everything else.
    nonisolated static let quietKey = "socialhub-device-quiet" // i18n-ignore: defaults key
    static let biometricsKey = "socialhub-app-code-biometrics" // i18n-ignore: defaults key
    /// The code's state from the core (`app_lock_set`), nil without a code.
    private(set) var codeState: JSONValue? = AppCodeKeychain.load()
    /// Face ID / Touch ID for the code lock: off by default.
    private(set) var codeBiometrics = PrivatePrefs.shared.bool(forKey: AppLockController.biometricsKey)
    /// After wrong codes: no new try before this (the core's `wait_ms`).
    var codeUntil: Date?
    @ObservationIgnored var lastAnswer: AppCodeAnswer?

    /// Read without the controller (CalendarSync, CallKit).
    nonisolated static var quietStored: Bool { PrivatePrefs.shared.bool(forKey: quietKey) }

    /// Nothing personal in widgets, search, suggestions, Live Activities and reminders.
    var hidesContent: Bool { settings.enabled || quiet }
    /// The lockdown code lock: on while lockdown is on and a code is set.
    var codeLock: Bool { quiet && codeState != nil }

    /// UI tests can't answer Face ID: the check passes there.
    static var testing: Bool { ProcessInfo.processInfo.arguments.contains("-SHUITest") }

    /// Once per launch: lock at once when it is on.
    func launch() {
        guard !launched else { return }
        launched = true
        locked = settings.enabled || codeLock
        if codeLock, let state = codeState { codeUntil = AppCodeWait.until(state: state, now: Date()) }
    }

    func scenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            if backgroundedAt == nil { backgroundedAt = Date() }
        case .active:
            guard let at = backgroundedAt else { return }
            backgroundedAt = nil
            // Lockdown: the code at every open.
            if codeLock || AppLockPolicy.locksOnReturn(settings, backgroundedAt: at, now: Date()) { locked = true }
        default:
            break
        }
    }

    func unlock() async {
        guard !unlocking else { return }
        unlocking = true
        defer { unlocking = false }
        if codeLock {
            // Face ID / Touch ID only when chosen; the code always works.
            guard codeBiometrics else { return }
            if case .success = await Self.authenticate(reason: L10n.Settings.unlockReason, biometricsOnly: true) {
                locked = false
                error = ""
            }
            return
        }
        switch await Self.authenticate(reason: L10n.Settings.unlockReason) {
        case .success:
            locked = false
            error = ""
        case .failure(let failure):
            error = failure.message
        }
    }

    /// Turning it on asks for one successful check first, so nobody locks themselves out.
    func setEnabled(_ on: Bool) async {
        error = ""
        if on {
            if case .failure(let failure) = await Self.authenticate(reason: L10n.Settings.turnOnAppLockReason) {
                error = failure.message
                return
            }
        }
        settings.enabled = on
        settings.save()
    }

    func setAfter(_ after: AppLockAfter) {
        settings.after = after
        settings.save()
    }

    /// After a sign-out or wipe: off, unlocked.
    func reset() {
        settings = AppLockSettings()
        UserDefaults.standard.removeObject(forKey: AppLockSettings.storageKey)
        setQuiet(false)
        locked = false
        error = ""
    }

    // MARK: Lockdown (docs/specs/lockdown.md)

    /// Lockdown on or off on this device (the account's switch is the core's). Off removes the code.
    func setQuiet(_ on: Bool) {
        quiet = on
        if on { PrivatePrefs.shared.set(true, forKey: Self.quietKey) } else { PrivatePrefs.shared.removeObject(forKey: Self.quietKey) }
        if !Self.testing { NotificationKeychain.setQuiet(on) }
        if !on { forgetCode() }
    }

    /// The new code's state from the core; replaces any earlier one.
    func saveCode(_ state: JSONValue, biometrics: Bool) {
        codeState = state
        if !Self.testing { AppCodeKeychain.save(state) }
        setCodeBiometrics(biometrics)
        codeUntil = nil
        error = ""
    }

    func setCodeBiometrics(_ on: Bool) {
        codeBiometrics = on
        PrivatePrefs.shared.set(on, forKey: Self.biometricsKey)
    }

    /// Checks a code with the core; wrong codes wait as long as the core says.
    func unlock(code: String, core: LockdownCore) async {
        guard let state = codeState, !unlocking else { return }
        let now = Date()
        if AppCodeWait.seconds(until: codeUntil, now: now) > 0 { return }
        unlocking = true
        defer { unlocking = false }
        do {
            let answer = try await core.verify(state: state, code: code, now: now)
            codeState = answer.state
            if !Self.testing { AppCodeKeychain.save(answer.state) }
            lastAnswer = answer
            codeUntil = AppCodeWait.until(answer, now: now)
            if answer.ok {
                locked = false
                error = ""
            } else {
                error = AppCodeWait.message(answer, until: codeUntil, now: Date())
            }
        } catch {
            self.error = L10n.Settings.unlockFailed
        }
    }

    /// Forgot the code: the code goes, lockdown stays on; signing in again asks for a new one.
    func forgetCode() {
        codeState = nil
        codeUntil = nil
        lastAnswer = nil
        AppCodeKeychain.delete()
        PrivatePrefs.shared.removeObject(forKey: Self.biometricsKey)
        codeBiometrics = false
        if !settings.enabled { locked = false }
    }

    struct Failure: Error {
        let message: String
    }

    /// `biometricsOnly`: Face ID / Touch ID without the device passcode (the lockdown code is the fallback).
    static func authenticate(reason: String, biometricsOnly: Bool = false) async -> Result<Void, Failure> {
        if testing { return .success(()) }
        let context = LAContext()
        let policy: LAPolicy = biometricsOnly ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication
        var problem: NSError?
        guard context.canEvaluatePolicy(policy, error: &problem) else {
            return .failure(Failure(message: L10n.Settings.setPasscodeFirst))
        }
        do {
            let ok = try await context.evaluatePolicy(policy, localizedReason: reason)
            return ok ? .success(()) : .failure(Failure(message: L10n.Settings.unlockFailed))
        } catch let error as LAError where error.code == .userCancel || error.code == .appCancel || error.code == .systemCancel {
            return .failure(Failure(message: ""))
        } catch {
            return .failure(Failure(message: L10n.Settings.unlockFailed))
        }
    }
}

/// The lock screen over the whole app.
struct AppLockOverlay: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        if model.appLock.codeLock {
            AppCodeLockScreen()
        } else {
            deviceLock
        }
    }

    private var deviceLock: some View {
        let lock = model.appLock
        return ZStack {
            theme.page.ignoresSafeArea()
            VStack(spacing: 16) {
                StrokeGlyph(path: SettingsGroup.security.iconPath, size: 44, lineWidth: 1.7)
                    .foregroundStyle(theme.accent)
                    .accessibilityHidden(true)
                Text(SecurityCopy.lockedTitle)
                    .font(.lexend(20, .bold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                if !lock.error.isEmpty {
                    Text(lock.error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("app-lock-error")
                }
                ProfileButton(title: SecurityCopy.unlock, kind: .primary, identifier: "app-lock-unlock") {
                    Task { await lock.unlock() }
                }
                ProfileButton(title: SecurityCopy.logOut, kind: .outline, identifier: "app-lock-log-out") { logOut() }
            }
            .padding(24)
            .frame(maxWidth: 360)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(SecurityCopy.lockedTitle)
        .accessibilityIdentifier("app-lock-screen")
        .accessibilityAddTraits(.isModal)
        // Ask for Face ID at once (UI tests tap Unlock themselves).
        .task { if !AppLockController.testing { await lock.unlock() } }
    }

    /// Log out ends the lock: an account signs out (the device is cleared, the lock with it);
    /// a guest or the demo clears this device.
    private func logOut() {
        if model.guest.live?.isSignedIn == true {
            model.signOutLive()
            model.appLock.reset()
        } else {
            Task { await model.wipeDevice() }
        }
    }
}

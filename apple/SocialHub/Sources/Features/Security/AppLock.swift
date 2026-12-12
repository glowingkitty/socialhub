// App lock (docs/specs/account-security.md "App lock"): off by default and kept on this device
// only. Unlocks with Face ID or Touch ID, with the device passcode as fallback
// (LocalAuthentication `.deviceOwnerAuthentication`). Locks on launch and when the app was in the
// background longer than the chosen time. The web uses a PIN instead (an allowed difference:
// the browser has no device-owner check); the lock screen and its copy are the same.
//
// Web counterparts: frontend/src/lib/components/AppLock.tsx, frontend/src/lib/app-lock.ts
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

    /// UI tests can't answer Face ID: the check passes there.
    static var testing: Bool { ProcessInfo.processInfo.arguments.contains("-SHUITest") }

    /// Once per launch: lock at once when it is on.
    func launch() {
        guard !launched else { return }
        launched = true
        locked = settings.enabled
    }

    func scenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            if backgroundedAt == nil { backgroundedAt = Date() }
        case .active:
            guard let at = backgroundedAt else { return }
            backgroundedAt = nil
            if AppLockPolicy.locksOnReturn(settings, backgroundedAt: at, now: Date()) { locked = true }
        default:
            break
        }
    }

    func unlock() async {
        guard !unlocking else { return }
        unlocking = true
        defer { unlocking = false }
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
        locked = false
        error = ""
    }

    struct Failure: Error {
        let message: String
    }

    static func authenticate(reason: String) async -> Result<Void, Failure> {
        if testing { return .success(()) }
        let context = LAContext()
        var problem: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &problem) else {
            return .failure(Failure(message: L10n.Settings.setPasscodeFirst))
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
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
        let lock = model.appLock
        ZStack {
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

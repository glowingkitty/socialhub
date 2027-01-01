// Lockdown mode (docs/specs/lockdown.md): this device's side of it. The sheet and the Settings
// switch (LockdownSheet.swift) and the face photo step (SignupProfileStepView.swift) call
// `setLockdown(_:places:)`. The switch is the account's encrypted preference
// (core `lockdown` / `lockdown_set`; a guest's stays on this device); its ordinary settings go one
// by one through their usual commands after a random 1.5–7.5 s pause each (`lockdown_plan`, kit
// LockdownLogic.run), never as one batch. While on (LD-11): notifications say only "New message",
// Spotlight items, Siri and share-sheet suggestions are deleted and no longer donated, widgets
// show the neutral locked state, Live Activities end, SocialHub adds no calendar entries (and
// removes the ones it added), the app-switcher preview is covered and Application Support and
// Documents are left out of backups. LD-12: a SocialHub code at every open (AppCodeLock.swift).
//
// Web counterparts: frontend/src/lib/lockdown.ts
import SocialHubKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if canImport(UserNotifications)
import UserNotifications
#endif

extension AppModel {
    /// Lockdown is on (this device's copy of the account's switch).
    var lockdownOn: Bool { appLock.quiet }

    /// True, and "Not in lockdown mode" opens, while lockdown is on (LD-18 to LD-21). Decided on
    /// this device: nothing is sent. A device that has never read the switch reads it first; `again`
    /// then does what was asked for.
    func refusedInLockdown(_ reason: LockdownRefusal, after delay: Duration = .zero,
                           again: (@MainActor () -> Void)? = nil) -> Bool {
        if !lockdownOn, lockdownKnown { return false }
        Task { @MainActor in
            guard await learnLockdown() else { return }
            guard lockdownOn else {
                again?()
                return
            }
            // A sheet that is just closing goes first.
            if delay > .zero { try? await Task.sleep(for: delay) }
            lockdownNotice = reason
        }
        return true
    }

    /// False until this device has read this account's switch once (just after a first sign-in).
    var lockdownKnown: Bool {
        guard let live = guest.live, live.isSignedIn, let account = live.status?.accountId, !AppLockController.testing else { return true }
        return lockdownOn || LockdownLogic.knows(account)
    }

    /// Reads the switch if needed; without an answer nothing public goes out, and the person is
    /// told to try again.
    func learnLockdown() async -> Bool {
        if lockdownKnown { return true }
        await loadLockdown()
        if lockdownKnown { return true }
        notify(CoreErrors.fallback)
        return false
    }

    /// The core's lockdown commands (nil in fixture mode: the demo keeps the switch here).
    var lockdownCore: LockdownCore? { guest.live?.lockdownCore }

    /// The account's switch (guests: this device's), then this device's effects.
    func loadLockdown() async {
        // UI tests that start with lockdown on keep it.
        if AppLockController.testing, ProcessInfo.processInfo.arguments.contains("-SHLockdownOn") { return }
        let on: Bool
        if let core = lockdownCore {
            let account = guest.live?.status?.accountId
            // Left over from before the app was closed.
            defer { if lockdownPlanTask == nil { finishLockdown() } }
            guard let loaded = try? await core.load(), guest.live?.status?.accountId == account else { return }
            if let account { LockdownLogic.setKnown(account) }
            on = loaded
        } else {
            on = LockdownLogic.demoOn()
        }
        applyLockdownDevice(on)
        // Lockdown found on (another device switched it on): choose this device's code.
        if on, lockdownCore != nil, appLock.codeState == nil, !AppLockController.testing { codeSetupOpen = true }
    }

    func setLockdown(_ on: Bool, places: LockdownPlaces) async -> Bool {
        if let core = lockdownCore {
            let account = guest.live?.isSignedIn == true ? guest.live?.status?.accountId : nil
            lockdownPlanTask?.cancel()
            lockdownPlanTask = nil
            // Kept before anything is sent: from here on the switch is either undone or finished.
            if let account { LockdownLogic.setOpen(LockdownOpen(on: on, places: places), account) }
            do {
                try await core.set(on, places: places)
                if let account { LockdownLogic.setOpen(LockdownOpen(on: on, places: nil), account) }
            } catch {
                // The switch itself may be saved although the answer got lost.
                let now = try? await core.load()
                guard now == on else {
                    if now != nil, let account { LockdownLogic.setOpen(nil, account) }
                    return false
                }
            }
            applyLockdownDevice(on)
            finishLockdown()
            if !on { await guest.live?.endDrawnPicture() }
            if on, appLock.codeState == nil, !AppLockController.testing { codeSetupOpen = true }
        } else {
            LockdownLogic.setDemoOn(on)
            applyLockdownDevice(on)
            if !on { DrawnPictures.shared.setOwn(nil) }
        }
        return true
    }

    /// Uses a drawing instead of a picture; turns Lockdown mode on first if it isn't.
    func useDrawing(_ picture: DrawnPicture) async -> Bool {
        if !lockdownOn, !(await setLockdown(true, places: .keep)) { return false }
        guard let live = guest.live else {
            DrawnPictures.shared.setOwn(picture)
            return true
        }
        do {
            try await live.setDrawnPicture(picture)
            return true
        } catch {
            return false
        }
    }

    /// Sends what an open switch still needs, each ordinary setting through its usual command, spaced
    /// randomly and never as one batch; again with growing pauses until all of it is confirmed. Also
    /// at start and when the network returns, since iOS can end the app at any moment.
    func finishLockdown() {
        lockdownPlanTask?.cancel()
        lockdownPlanTask = nil
        guard let core = lockdownCore, let live = guest.live, live.isSignedIn, let account = live.status?.accountId,
              LockdownLogic.open(account) != nil else {
            lockdownOpen = false
            return
        }
        lockdownOpen = true
        lockdownPlanTask = Task { @MainActor [weak self] in
            let current: @MainActor () -> Bool = { [weak self] in !Task.isCancelled && self?.guest.live?.status?.accountId == account }
            let sleep: @MainActor (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) }
            var round = 0
            while current() {
                if (try? await core.finish(account, sleep: sleep, current: current)) == true { break }
                guard current() else { return }
                await sleep(LockdownLogic.retryDelay(round: round, random: Double.random(in: 0..<1)))
                round += 1
            }
            guard let self, current() else { return }
            self.lockdownOpen = false
            self.lockdownPlanTask = nil
            // Show the settings as they are now.
            await self.loadCheckins()
            try? await self.guest.live?.refreshLastSeen()
        }
    }

    /// This device follows the switch (LD-11). Called at start, after sign-in and on every change.
    func applyLockdownDevice(_ on: Bool) {
        // A missing face photo doesn't reopen the face photo step while on (LD-2).
        guest.live?.lockdownOn = on
        let changed = appLock.quiet != on
        if changed {
            appLock.setQuiet(on)
        } else if !AppLockController.testing, NotificationKeychain.quiet() != on {
            // After a wipe the shared flag may be left over (or missing): follow the switch.
            NotificationKeychain.setQuiet(on)
        }
        if !AppLockController.testing { LockdownBackup.set(excluded: on, on: LockdownBackup.folders()) }
        guard changed else { return }
        scheduleWidgetRefresh(immediately: true)
        _ = updateSpotlightIndex()
        guard on else { return }
        // Remove what the system already has.
        ContactDonations.removeAll()
        #if os(iOS)
        CheckinActivity.shared.endAll()
        #endif
        CalendarSync.shared.removeAll(state.events)
        if !AppLockController.testing { Task { await Self.quietNotifications() } }
    }

    /// Delivered notifications go; waiting reminders keep their time but lose their text.
    private static func quietNotifications() async {
        #if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        for request in await center.pendingNotificationRequests() {
            guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else { continue }
            QuietNotifications.apply(content, quiet: true)
            try? await center.add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: request.trigger))
        }
        #endif
    }

    /// "Log out" on the code screen: sign out to the normal login and account recovery; this
    /// device's files stay. The code goes only once the sign-out went through. A guest has no
    /// account to recover: like the app lock, this device is cleared.
    func forgotAppCode() {
        guard let live = guest.live, live.isSignedIn else {
            Task {
                await wipeDevice()
                appLock.reset()
            }
            return
        }
        Task {
            do {
                try await live.signOut()
            } catch {
                appLock.error = CoreErrors.message(error)
                return
            }
            appLock.forgetCode()
            mirrorLive()
            guest.signupTab = "Log in" // i18n-ignore: tab id
            guest.signupOpen = true
        }
    }
}

// MARK: Host

/// The code setup over the whole app (the lockdown sheet itself opens where it was asked for:
/// LockdownSheet.swift, SignupProfileStepView.swift).
struct LockdownHost: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if model.codeSetupOpen, !model.appLock.locked {
                AppCodeSetupSheet().transition(.opacity)
            }
        }
        .animation(Motion.fade, value: model.codeSetupOpen)
    }
}

// MARK: App switcher

/// While lockdown is on, the app-switcher preview shows only the page colour (iPhone and iPad).
struct LockdownSnapshotCover: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        #if os(iOS)
        if model.appLock.quiet, scenePhase != .active {
            theme.page.ignoresSafeArea()
                .accessibilityHidden(true)
                .accessibilityIdentifier("lockdown-snapshot-cover")
        }
        #endif
    }
}

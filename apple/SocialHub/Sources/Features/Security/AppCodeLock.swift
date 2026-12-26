// Lockdown's own lock (docs/specs/lockdown.md LD-12): a SocialHub code asked at every open while
// lockdown is on, set when switching it on (or on a device that learns it is on). The core checks
// the code and sets the waits after wrong codes (`app_lock_set` / `app_lock_verify`, kit
// Lockdown.swift); the state stays in this device's Keychain (this device only, no iCloud
// Keychain, no backups). Face ID / Touch ID is off by default and optional. "Log out" signs out
// to the normal login and account recovery and keeps this device's data. An incoming call still
// rings through CallKit, which shows only "SocialHub call" while lockdown is on.
//
// The two views here are plain placeholders until the owner approves the new lockdown design.
//
// Web counterparts: frontend/src/lib/components/AppLock.tsx (PIN lock screen and setup; the web has
// no lockdown code yet), frontend/src/lib/lockdown.ts
import Foundation
import Security
import SocialHubKit
import SwiftUI

/// The code's state from the core, in this app's own Keychain group, this device only.
enum AppCodeKeychain {
    private static let service = "dev.socialhub.app-code" // i18n-ignore: Keychain service
    private static let account = "state" // i18n-ignore: Keychain account
    /// UI tests never touch the real item.
    private static var testing: Bool { ProcessInfo.processInfo.arguments.contains("-SHUITest") } // i18n-ignore: launch argument

    private static var query: [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false,
        ]
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }

    static func load() -> JSONValue? {
        if testing { return nil }
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
              let state = try? JSONDecoder().decode(JSONValue.self, from: data), state.object != nil else { return nil }
        return state
    }

    static func save(_ state: JSONValue) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        _ = SecItemAdd(item as CFDictionary, nil)
    }

    static func delete() {
        if testing { return }
        SecItemDelete(query as CFDictionary)
    }
}

/// The code screen over the whole app (`app-code-screen`).
struct AppCodeLockScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var code = ""
    @State private var now = Date()

    var body: some View {
        let lock = model.appLock
        let waiting = AppCodeWait.seconds(until: lock.codeUntil, now: now) > 0
        ZStack {
            theme.page.ignoresSafeArea()
            VStack(spacing: 16) {
                StrokeGlyph(path: SettingsGroup.security.iconPath, size: 44, lineWidth: 1.7)
                    .foregroundStyle(theme.accent)
                    .accessibilityHidden(true)
                Text(SecurityCopy.lockedTitle)
                    .font(.lexend(20, .bold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                AccountField(label: L10n.Settings.pin, text: $code, secure: true, identifier: "app-code-field",
                             numeric: true, kind: .key)
                    .disabled(waiting)
                    .onSubmit(unlock)
                let line = waiting ? AppCodeWait.message(lock.lastAnswer, until: lock.codeUntil, now: now) : lock.error
                if !line.isEmpty {
                    Text(line).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("app-code-error")
                }
                ProfileButton(title: SecurityCopy.unlock, kind: .primary, identifier: "app-code-unlock", action: unlock)
                    .disabled(waiting || code.isEmpty)
                    .opacity(waiting || code.isEmpty ? 0.45 : 1)
                // Forgot the code: sign out to the normal login and recovery; this device keeps its data.
                ProfileButton(title: SecurityCopy.logOut, kind: .outline, identifier: "app-code-log-out") {
                    model.forgotAppCode()
                }
            }
            .padding(24)
            .frame(maxWidth: 360)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(SecurityCopy.lockedTitle)
        .accessibilityIdentifier("app-code-screen")
        .accessibilityAddTraits(.isModal)
        // Face ID / Touch ID only when chosen (off by default).
        .task { if lock.codeBiometrics, !AppLockController.testing { await lock.unlock() } }
        // The wait counts down.
        .task(id: lock.codeUntil) {
            while !Task.isCancelled, AppCodeWait.seconds(until: lock.codeUntil, now: Date()) > 0 {
                now = Date()
                try? await Task.sleep(for: .seconds(1))
            }
            now = Date()
        }
    }

    private func unlock() {
        guard let core = model.lockdownCore, !code.isEmpty else { return }
        let typed = code
        Task {
            await model.appLock.unlock(code: typed, core: core)
            code = ""
            now = Date()
        }
    }
}

/// Choose the code (when lockdown turns on, or on a device that finds it on without one).
struct AppCodeSetupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var code = ""
    @State private var repeated = ""
    @State private var biometrics = false
    @State private var problem = ""
    @State private var busy = false

    var body: some View {
        RefinedSheet(title: L10n.Settings.choosePin, note: L10n.Privacy.lockdownCodeLead,
                     picture: AnyView(LockdownIconArt(icon: .lockKeyhole)), pictureHeight: 130, tint: LockdownStyle.tint,
                     footer: AnyView(RefinedMainButton(title: L10n.Settings.turnOn, icon: .check, minWidth: 200, height: 56,
                                                       identifier: "app-code-save", action: save).disabled(busy)),
                     identifier: "app-code-setup", close: { model.codeSetupOpen = false }) {
            VStack(alignment: .leading, spacing: 12) {
                AccountField(label: L10n.Settings.pin, text: $code, secure: true, identifier: "app-code-new", numeric: true, kind: .key)
                AccountField(label: L10n.Settings.repeatPin, text: $repeated, secure: true, identifier: "app-code-repeat",
                             numeric: true, kind: .key)
                // Optional, off by default (LD-12).
                SettingsCheckbox(title: SecurityCopy.appLockAppleNote, on: biometrics, identifier: "app-code-biometrics") { biometrics = $0 }
                if !problem.isEmpty {
                    Text(problem).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("app-code-problem")
                }
            }
        }
    }

    private func save() {
        problem = AppCode.problem(code, repeated: repeated)
        guard problem.isEmpty, let core = model.lockdownCore else { return }
        busy = true
        let typed = code
        let withBiometrics = biometrics
        Task {
            defer { busy = false }
            do {
                let state = try await core.setCode(typed)
                model.appLock.saveCode(state, biometrics: withBiometrics)
                model.codeSetupOpen = false
            } catch {
                problem = CoreErrors.message(error, fallback: L10n.Privacy.saveSettingFailed)
            }
        }
    }
}

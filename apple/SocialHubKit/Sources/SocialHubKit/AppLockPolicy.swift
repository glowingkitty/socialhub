// App lock (docs/specs/account-security.md "App lock"): off by default, device only. The Apple
// app unlocks with Face ID, Touch ID or the device passcode (LocalAuthentication, in the app
// target); this file holds the choices, the stored setting and when to lock.
//
// Web counterparts: frontend/src/lib/app-lock.ts, frontend/src/lib/components/AppLock.tsx
import Foundation

public enum AppLockAfter: Int, CaseIterable, Sendable, Codable, Identifiable {
    case immediately = 0
    case oneMinute = 60
    case fiveMinutes = 300
    case fifteenMinutes = 900
    case oneHour = 3600

    public var id: Int { rawValue }
    public var seconds: TimeInterval { TimeInterval(rawValue) }

    public var label: String {
        switch self {
        case .immediately: L10n.Settings.lockImmediately
        case .oneMinute, .fiveMinutes, .fifteenMinutes: L10n.Settings.lockAfterMinutes(count: rawValue / 60)
        case .oneHour: L10n.Settings.lockAfterHours(count: 1)
        }
    }
}

public struct AppLockSettings: Equatable, Sendable, Codable {
    public var enabled: Bool
    public var after: AppLockAfter

    public init(enabled: Bool = false, after: AppLockAfter = .fiveMinutes) {
        self.enabled = enabled
        self.after = after
    }

    /// `socialhub-…` so a sign-out or deletion wipe (DeviceWipe) forgets it with everything else.
    public static let storageKey = "socialhub-app-lock"

    public static func load(_ defaults: UserDefaults = .standard) -> AppLockSettings {
        guard let text = defaults.string(forKey: storageKey),
              let value = try? JSONDecoder().decode(AppLockSettings.self, from: Data(text.utf8)) else { return AppLockSettings() }
        return value
    }

    /// Stored as a JSON string, like the other `socialhub-…` settings (the export reads them).
    public func save(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(String(decoding: data, as: UTF8.self), forKey: Self.storageKey) }
    }
}

public enum AppLockPolicy {
    /// Lock when the app comes back after being in the background at least `after`
    /// (`immediately`: any time in the background). Without a background time (launch), lock.
    public static func shouldLock(backgroundedAt: Date?, now: Date, after: AppLockAfter) -> Bool {
        guard let backgroundedAt else { return true }
        let away = now.timeIntervalSince(backgroundedAt)
        if after == .immediately { return away >= 0 }
        return away >= after.seconds
    }

    /// Whether the lock screen shows when the app returns to the foreground.
    public static func locksOnReturn(_ settings: AppLockSettings, backgroundedAt: Date?, now: Date) -> Bool {
        settings.enabled && shouldLock(backgroundedAt: backgroundedAt, now: now, after: settings.after)
    }
}

// Settings behind ••• (owner request 28 Nov 2026): a short list of groups with icons, each on its
// own page with one "‹ Settings" back button; Delete account is the last row and acts at once.
// The same groups, labels, order and icon paths as the web.
//
// Web counterparts: frontend/src/lib/components/SettingsMenu.tsx (ICON_PATHS, SettingsGroup),
// frontend/src/lib/components/AppShell.tsx (the groups' contents), frontend/tests/settings.ts
import Foundation

/// The menu's titled cards (owner, 23 Dec 2026), in order; web `SettingsMenuSection`.
public enum SettingsMenuSection: String, CaseIterable, Sendable {
    case you, privacy, app, data, help, danger

    /// The card's caption; the first and last cards have none.
    public var title: String? {
        switch self {
        case .privacy: L10n.Settings.sectionPrivacy
        case .app: L10n.Settings.sectionApp
        case .data: L10n.Settings.sectionData
        case .help: L10n.Settings.sectionHelp
        case .you, .danger: nil
        }
    }

    public var groups: [SettingsGroup] { SettingsGroup.allCases.filter { $0.menuSection == self } }
}

public enum SettingsGroup: String, CaseIterable, Sendable, Identifiable {
    // Order = web MENU_LAYOUT (SettingsMenu.tsx): most used first within each card.
    case account, plan
    case privacy, security
    case notifications, appearance, ai, connected
    case storage, backups, data
    case reportProblem = "report-problem"
    case removal, legal, about
    case delete

    public var id: String { rawValue }

    public var menuSection: SettingsMenuSection {
        switch self {
        case .account, .plan: .you
        case .privacy, .security: .privacy
        case .notifications, .appearance, .ai, .connected: .app
        case .storage, .backups, .data: .data
        case .reportProblem, .removal, .legal, .about: .help
        case .delete: .danger
        }
    }

    public var label: String {
        switch self {
        case .reportProblem: L10n.Settings.reportProblem
        case .account: L10n.Settings.groupAccount
        case .plan: L10n.Billing.groupBilling
        case .privacy: L10n.Settings.groupPrivacy
        case .security: L10n.Settings.groupSecurity
        case .notifications: L10n.Settings.groupNotifications
        case .connected: L10n.Settings.groupConnected
        case .appearance: L10n.Settings.groupAppearance
        case .data: L10n.Settings.groupData
        case .ai: L10n.Settings.groupAi
        case .storage: L10n.Settings.groupStorage
        case .backups: L10n.Settings.backups
        case .legal: L10n.Settings.groupLegal
        case .removal: RemovalRequestCopy.settingsLabel
        case .about: L10n.Settings.groupAbout
        case .delete: L10n.Privacy.deleteAccount
        }
    }

    /// Delete account opens its confirmation directly instead of a page.
    public var actsAtOnce: Bool { self == .delete }

    /// Original 24×24 line icons (stroke, round caps), identical to the web's `ICON_PATHS`.
    public var iconPath: String {
        switch self {
        // A star: the plan and its limits (web SettingsMenu.tsx `plan`).
        case .plan: "M12 3.5l2.6 5.3 5.9.9-4.3 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8-4.3-4.1 5.9-.9z"
        case .account: "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8Zm-7 8c.8-3.4 3.6-5.5 7-5.5s6.2 2.1 7 5.5"
        case .privacy: "M7 10V7.5a5 5 0 0 1 10 0V10M6 10h12v10H6zM12 14v2.5"
        case .security: "M12 3.5 5 6.5v5c0 4.3 2.9 7.9 7 9 4.1-1.1 7-4.7 7-9v-5zM9 12l2 2 4-4"
        case .notifications: "M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 1.5h-15zM10 20.5a2.2 2.2 0 0 0 4 0"
        case .connected: "M10 14a4.5 4.5 0 0 0 6.4 0l3-3a4.5 4.5 0 0 0-6.4-6.4l-1.2 1.2M14 10a4.5 4.5 0 0 0-6.4 0l-3 3a4.5 4.5 0 0 0 6.4 6.4l1.2-1.2"
        case .appearance: "M12 3.5a8.5 8.5 0 1 0 0 17c1.2 0 1.8-.8 1.8-1.7 0-1.3-1-1.6-1-2.6 0-.9.7-1.5 1.7-1.5H17a3.5 3.5 0 0 0 3.5-3.5c0-4.3-3.8-7.7-8.5-7.7ZM8 11h.01M11 7.5h.01M15.5 8.5h.01"
        case .data: "M8 4v13M8 4 4.5 7.5M8 4l3.5 3.5M16 20V7M16 20l-3.5-3.5M16 20l3.5-3.5"
        case .ai: "M12 2l2.4 7.6L22 12l-7.6 2.4L12 22l-2.4-7.6L2 12l7.6-2.4L12 2Z"
        case .storage: "M4.5 7.5c0-1.9 3.4-3.5 7.5-3.5s7.5 1.6 7.5 3.5-3.4 3.5-7.5 3.5-7.5-1.6-7.5-3.5Zm0 0v9c0 1.9 3.4 3.5 7.5 3.5s7.5-1.6 7.5-3.5v-9M4.5 12c0 1.9 3.4 3.5 7.5 3.5s7.5-1.6 7.5-3.5"
        // A clock with an arrow running back round it, like the web (SettingsMenu.tsx).
        case .backups: "M4 12a8 8 0 1 0 2.4-5.7M4 4.5v3.8h3.8M12 8v4.5l3 2"
        case .legal: "M7 3.5h7l4 4V20.5H7zM14 3.5v4h4M9.5 12h6M9.5 15.5h6"
        // A speech bubble with an exclamation mark (web `problem`).
        case .reportProblem: "M20 17H9l-5 3V5h16zM12 8.5V12M12 14.5h.01"
        case .removal: "M6 20.5V4M6 4.5h11.5l-2.5 4 2.5 4H6"
        case .about: "M12 20.5a8.5 8.5 0 1 0 0-17 8.5 8.5 0 0 0 0 17ZM12 11v5.5M12 7.8h.01"
        case .delete: "M5 7h14M10 7V4.5h4V7M7 7l1 13h8l1-13M10.5 10.5v6M13.5 10.5v6"
        }
    }

    /// The group holding a former menu item (accessibility identifier or title), so callers and
    /// UI tests can open it; nil for the root (Delete account).
    public static func holding(_ item: String) -> SettingsGroup? {
        switch item {
        case "menu-log-in", "menu-edit-profile", "menu-sign-out": .account
        case "menu-verify", "menu-add-passkey", "sensitive-content-note": .privacy
        case "removal-request-send": .removal
        case "menu-export-data", "menu-add-contact", "Add a contact", "Import contacts", "Contact data recovery": .data // i18n-ignore: ids and titles to look up
        case "Reset demo data", "Search this section": .about // i18n-ignore: ids and titles to look up
        case "menu-delete-account": nil
        default:
            if item.hasPrefix("menu-legal-") { .legal }
            else if item.hasPrefix("reply-reminders") || item.hasPrefix("email-") { .notifications }
            else if item.hasPrefix("rejected-") { .privacy }
            else if item.hasPrefix("security-") || item.hasPrefix("app-lock") { .security }
            else if item.hasPrefix("appearance-") || item.hasPrefix("palette-") || item.hasPrefix("card-style-") || (item.hasPrefix("Use ") && item.hasSuffix(" palette")) { .appearance }
            else if item.hasPrefix("population-") { .about }
            else if item.hasPrefix("auto-download-") || item.hasPrefix("storage-") { .storage }
            else if item.hasPrefix("history-") { .backups }
            else { nil }
        }
    }
}

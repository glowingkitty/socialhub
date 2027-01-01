// The settings menu of the refined design: which page sits in which part of the menu, which page lies
// inside another one, and the icons. The rows' names are the app's (`refinedTitle`).
//
// Web counterpart: frontend/src/lib/components/RefinedSettingsMenu.tsx (SECTIONS, INSIDE, ICONS)
import Foundation

public enum RefinedSettingsMenu {
    public enum Section: String, CaseIterable, Sendable, Identifiable {
        case you, safety, app, help

        public var id: String { rawValue }

        /// The rows of this part of the menu, in order.
        public var groups: [SettingsGroup] {
            switch self {
            case .you: [.account, .plan, .connected]
            case .safety: [.privacy, .security, .notifications]
            case .app: [.appearance, .ai, .storage, .backups]
            // The web also has "Learn more" here, which opens an explainer the Apple app doesn't have.
            case .help: [.reportProblem, .legal]
            }
        }
    }

    /// The page that holds this one as a row at its end; nil for a row of the menu itself.
    public static func parent(of group: SettingsGroup) -> SettingsGroup? {
        switch group {
        case .delete: .account
        case .data: .storage
        case .removal, .about: .legal
        default: nil
        }
    }

    /// The rows at the end of this page.
    public static func inside(_ group: SettingsGroup) -> [SettingsGroup] {
        SettingsGroup.allCases.filter { parent(of: $0) == group }
    }

    /// The rows shown there. Account lists its pages itself (`AccountPage`), Delete account among them.
    public static func rows(_ group: SettingsGroup) -> [SettingsGroup] {
        group == .account ? [] : inside(group)
    }

    /// The part of the menu that gives a page its colour.
    public static func section(of group: SettingsGroup) -> Section {
        let row = parent(of: group) ?? group
        return Section.allCases.first { $0.groups.contains(row) } ?? .help
    }

    public static func icon(_ group: SettingsGroup) -> LucideIcon {
        switch group {
        case .account: .userRound
        case .plan: .creditCard
        case .connected: .share2
        case .privacy: .lock
        case .security: .shieldCheck
        case .notifications: .bell
        case .appearance: .palette
        case .ai: .sparkles
        case .storage: .hardDrive
        case .backups: .archiveRestore
        case .reportProblem: .lifeBuoy
        case .legal: .scale
        case .delete: .trash2
        case .data: .contact
        case .removal: .flag
        case .about: .circleHelp
        }
    }

    /// The day of the last backup: "Today", "Yesterday", "3 days ago", then the date (web `backupDay`).
    public static func backupDay(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let from = calendar.startOfDay(for: date), to = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        let text = switch days {
        case ...0: L10n.Settings.dayToday
        case 1: L10n.Settings.dayYesterday
        case 2..<7: L10nFormat.relative(from, to: to, short: false)
        default: L10nFormat.date(date, template: "dMMM", timeZone: calendar.timeZone)
        }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// The pages one step inside Settings → Account (web `RefinedSettings.tsx`, `inside: "account"`).
public enum AccountPage: String, CaseIterable, Sendable, Identifiable {
    case username, email, download, keep, allowed, ask, delete

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .username: L10n.Account.username
        case .email: L10n.Account.email
        case .download: L10n.Account.download
        case .keep: L10n.Account.keepTitle
        case .allowed: L10n.Account.allowed
        case .ask: L10n.Account.ask
        case .delete: L10n.Settings.groupDelete
        }
    }
}

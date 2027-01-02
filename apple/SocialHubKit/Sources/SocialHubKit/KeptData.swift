// "What we keep, and why" (docs/specs/account-page.md). Every line is a fact about the server, checked
// against crates/socialhub-server/src/privacy.rs on 1 January 2027: change them together.
//
// Web counterpart: frontend/src/lib/privacy/kept.ts (same ids and order)
import Foundation

public struct KeptData: Identifiable, Equatable, Sendable {
    public enum Group: Sendable, CaseIterable {
        /// Encrypted on the device, we can't read it.
        case sealed
        case open
    }
    public enum Who: Sendable { case account, guest }

    public let id: String
    public let group: Group
    public let icon: LucideIcon
    /// Only accounts, or only guests, have it.
    public let only: Who?
    public let what: String
    public let why: String
    public let until: String

    public static var all: [KeptData] { [
        KeptData(id: "chats", group: .sealed, icon: .messageCircle, only: nil, what: L10n.Account.keptChats, why: L10n.Account.keptChatsWhy, until: L10n.Account.keptChatsUntil),
        KeptData(id: "files", group: .sealed, icon: .image, only: nil, what: L10n.Account.keptFiles, why: L10n.Account.keptFilesWhy, until: L10n.Account.keptFilesUntil),
        KeptData(id: "posts", group: .sealed, icon: .users, only: nil, what: L10n.Account.keptPosts, why: L10n.Account.keptPostsWhy, until: L10n.Account.keptPostsUntil),
        KeptData(id: "contacts", group: .sealed, icon: .bookUser, only: .account, what: L10n.Account.keptContacts, why: L10n.Account.keptContactsWhy, until: L10n.Account.keptContactsUntil),
        KeptData(id: "backup", group: .sealed, icon: .archiveRestore, only: .account, what: L10n.Account.keptBackup, why: L10n.Account.keptBackupWhy, until: L10n.Account.keptBackupUntil),
        KeptData(id: "email", group: .open, icon: .mail, only: .account, what: L10n.Account.keptEmail, why: L10n.Account.keptEmailWhy, until: L10n.Account.keptEmailUntil),
        KeptData(id: "device", group: .open, icon: .smartphone, only: .guest, what: L10n.Account.keptDevice, why: L10n.Account.keptDeviceWhy, until: L10n.Account.keptDeviceUntil),
        KeptData(id: "connections", group: .open, icon: .link, only: nil, what: L10n.Account.keptConnections, why: L10n.Account.keptConnectionsWhy, until: L10n.Account.keptConnectionsUntil),
        KeptData(id: "calls", group: .open, icon: .phone, only: nil, what: L10n.Account.keptCalls, why: L10n.Account.keptCallsWhy, until: L10n.Account.keptCallsUntil),
        KeptData(id: "public", group: .open, icon: .globe, only: .account, what: L10n.Account.keptPublic, why: L10n.Account.keptPublicWhy, until: L10n.Account.keptPublicUntil),
        KeptData(id: "events", group: .open, icon: .calendarCheck, only: nil, what: L10n.Account.keptEvents, why: L10n.Account.keptEventsWhy, until: L10n.Account.keptEventsUntil),
        KeptData(id: "plan", group: .open, icon: .receipt, only: .account, what: L10n.Account.keptPlan, why: L10n.Account.keptPlanWhy, until: L10n.Account.keptPlanUntil),
        KeptData(id: "devices", group: .open, icon: .smartphone, only: .account, what: L10n.Account.keptDevices, why: L10n.Account.keptDevicesWhy, until: L10n.Account.keptDevicesUntil),
        KeptData(id: "security", group: .open, icon: .shieldCheck, only: .account, what: L10n.Account.keptSecurity, why: L10n.Account.keptSecurityWhy, until: L10n.Account.keptSecurityUntil),
        KeptData(id: "reports", group: .open, icon: .flag, only: nil, what: L10n.Account.keptReports, why: L10n.Account.keptReportsWhy, until: L10n.Account.keptReportsUntil),
        KeptData(id: "questions", group: .open, icon: .hand, only: nil, what: L10n.Account.keptQuestions, why: L10n.Account.keptQuestionsWhy, until: L10n.Account.keptQuestionsUntil),
        KeptData(id: "copies", group: .open, icon: .hardDrive, only: nil, what: L10n.Account.keptCopies, why: L10n.Account.keptCopiesWhy, until: L10n.Account.keptCopiesUntil),
    ] }

    public static func items(account: Bool) -> [KeptData] {
        all.filter { $0.only == nil || $0.only == (account ? .account : .guest) }
    }
}

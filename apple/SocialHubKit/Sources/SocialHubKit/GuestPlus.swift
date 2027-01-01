// Guest and Plus: the switch for the new plans and the numbers the
// overview compares. Off until every line is true: the overview must not promise a limit the server
// doesn't keep yet.
//
// Web counterpart: frontend/src/lib/guest-plus.ts
import Foundation

public enum GuestPlus {
    /// The new plans for everyone. Tests ask for them with `-SHGuestPlus`.
    public static let released = false

    public static func isOn(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        released || (arguments.contains("-SHUITest") && arguments.contains("-SHGuestPlus"))
    }

    /// What the server does with a sent file. `limit`: deleted at the latest after the plan's days.
    /// `delivered`: also as soon as everyone has it. Stays `limit` until that is true for everyone,
    /// guests and people who only use a browser included.
    public enum FileDeletion: Sendable { case limit, delivered }
    public static let fileDeletion = FileDeletion.limit

    public static func fileNote(_ deletion: FileDeletion = fileDeletion) -> String {
        deletion == .delivered ? L10n.Billing.numbersNoteFilesDelivered : L10n.Billing.numbersNoteFilesLimit
    }

    public struct Number: Identifiable, Hashable, Sendable {
        public let id: String
        public let icon: LucideIcon
        public let label: String
        public let guest: String
        public let plus: String
        /// The guest's bar against a full one for Plus, 0 to 1. Nil: no bars, the values share no scale.
        public let share: Double?
        /// Words instead of a figure: set smaller.
        public var wordy: (guest: Bool, plus: Bool) {
            (share == nil || id == "devices", share == nil || id == "devices")
        }
    }

    public static var numbers: [Number] {
        [
            Number(id: "devices", icon: .monitorSmartphone, label: L10n.Billing.numberDevices, guest: L10n.Billing.numberDevicesGuest, plus: L10n.Billing.numberDevicesPlus, share: 0.12),
            Number(id: "group", icon: .usersRound, label: L10n.Billing.numberGroup, guest: L10n.Billing.numberCount(count: 5), plus: L10n.Billing.numberCount(count: 50), share: 0.1),
            Number(id: "posts", icon: .globe, label: L10n.Billing.numberPosts, guest: L10n.Billing.numberCount(count: 0), plus: L10n.Billing.numberNoLimit, share: 0),
            Number(id: "photos", icon: .image, label: L10n.Billing.numberPhotos, guest: L10n.Billing.numberCount(count: 0), plus: L10n.Billing.numberCount(count: 45), share: 0),
            Number(id: "file-size", icon: .fileUp, label: L10n.Billing.numberFileSize, guest: L10n.Billing.numberMegabytes(count: 10), plus: L10n.Billing.numberMegabytes(count: 100), share: 0.1),
            Number(id: "file-time", icon: .clock, label: L10n.Billing.numberFileTime, guest: L10n.Billing.numberDays(count: 7), plus: L10n.Billing.numberDays(count: 30), share: 0.23),
            Number(id: "backup", icon: .cloudUpload, label: L10n.Billing.numberBackup, guest: L10n.Billing.numberNo, plus: L10n.Billing.numberYes, share: 0),
        ]
    }

    /// The lines "Compare everything" adds. Never a storage number for posts and backup (owner, 1 January 2027).
    public static var moreNumbers: [Number] {
        [
            Number(id: "files", icon: .fileText, label: L10n.Billing.moreFiles, guest: L10n.Billing.moreFilesGuest, plus: L10n.Billing.moreFilesPlus, share: nil),
            Number(id: "connect", icon: .qrCode, label: L10n.Billing.moreConnect, guest: L10n.Billing.numberADay(count: 20), plus: L10n.Billing.numberADay(count: 100), share: nil),
            Number(id: "requests", icon: .send, label: L10n.Billing.moreRequests, guest: L10n.Billing.numberNo, plus: L10n.Billing.numberADay(count: 20), share: nil),
            Number(id: "join", icon: .calendarCheck, label: L10n.Billing.moreJoin, guest: L10n.Billing.numberAWeek(count: 3), plus: L10n.Billing.numberNoLimit, share: nil),
            Number(id: "create", icon: .calendarPlus, label: L10n.Billing.moreCreate, guest: L10n.Billing.numberNo, plus: L10n.Billing.moreCreatePlus, share: nil),
            Number(id: "communities", icon: .users, label: L10n.Billing.moreCommunities, guest: L10n.Billing.numberNo, plus: L10n.Billing.numberYes, share: nil),
            Number(id: "met-posts", icon: .pencil, label: L10n.Billing.moreMetPosts, guest: L10n.Billing.numberADay(count: 3), plus: L10n.Billing.moreMetPostsPlus, share: nil),
        ]
    }
}

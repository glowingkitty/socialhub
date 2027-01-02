// What this person's plan allows, guests included, as the server says it (`GET /me/limits`): for the
// sheets at a real limit. Nothing is known, and nothing changes, while Guest and Plus is off.
//
// Web counterpart: frontend/src/lib/plan-limits.ts
import Foundation

public struct PlanLimits: Equatable, Sendable {
    /// Without a paid plan.
    public var free: Bool
    /// Most people in a group they start, they included; nil: the one size for all.
    public var groupMembers: Int?
    /// The same with Plus.
    public var plusGroupMembers: Int?
    /// Largest file they may send in a chat; nil: guests send none.
    public var fileBytes: Int?
    public var plusFileBytes: Int?

    public init(free: Bool = false, groupMembers: Int? = nil, plusGroupMembers: Int? = nil, fileBytes: Int? = nil, plusFileBytes: Int? = nil) {
        self.free = free; self.groupMembers = groupMembers; self.plusGroupMembers = plusGroupMembers
        self.fileBytes = fileBytes; self.plusFileBytes = plusFileBytes
    }
    init(_ json: JSONValue) {
        self.init(free: json["free"].bool == true, groupMembers: json["group_members"].int,
                  plusGroupMembers: json["plus"]["group_members"].int,
                  fileBytes: json["file_bytes"].int, plusFileBytes: json["plus"]["file_bytes"].int)
    }
}

extension LiveSession {
    /// Asks before somebody starts or fills a group; a failure asks again the next time.
    public func refreshPlanLimits() async {
        guard GuestPlus.isOn(), online, let answer = try? await call("my_limits") else { return }
        planLimits = PlanLimits(answer)
        planLimitsKnown = true
    }
    /// Until the limits are known nobody is sent to sign up: `fitToPlan` and the core ask first.
    var guestsMaySendFiles: Bool { GuestPlus.isOn() && (!planLimitsKnown || planLimits.fileBytes != nil) }
    /// A chat with several people: with Guest and Plus guests start small ones too, never communities.
    public var canStartGroups: Bool { canCreateGroups || (online && planLimits.groupMembers != nil) }
}

/// A file larger than the plan allows in chats (web `file-limit.ts`).
public enum FileLimit {
    /// What the smaller version of a video aims for.
    public static func target(_ limit: Int) -> Int { Int((Double(limit) * 0.9).rounded()) }
    /// "48 MB", whole megabytes.
    public static func size(_ bytes: Int) -> String {
        L10n.Chats.bytesMB(size: L10nFormat.number(max(1, Int((Double(bytes) / (1024 * 1024)).rounded()))))
    }
}

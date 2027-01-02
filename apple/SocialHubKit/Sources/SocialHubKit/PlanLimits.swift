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

    public init(free: Bool = false, groupMembers: Int? = nil, plusGroupMembers: Int? = nil) {
        self.free = free; self.groupMembers = groupMembers; self.plusGroupMembers = plusGroupMembers
    }
    init(_ json: JSONValue) {
        self.init(free: json["free"].bool == true, groupMembers: json["group_members"].int,
                  plusGroupMembers: json["plus"]["group_members"].int)
    }
}

extension LiveSession {
    /// Asks before somebody starts or fills a group; a failure asks again the next time.
    public func refreshPlanLimits() async {
        guard GuestPlus.isOn(), online, let answer = try? await call("my_limits") else { return }
        planLimits = PlanLimits(answer)
    }
    /// A chat with several people: with Guest and Plus guests start small ones too, never communities.
    public var canStartGroups: Bool { canCreateGroups || (online && planLimits.groupMembers != nil) }
}

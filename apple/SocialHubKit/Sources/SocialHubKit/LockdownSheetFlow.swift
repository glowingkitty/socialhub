// The lockdown sheets' steps (docs/specs/lockdown.md LD-1, LD-3; screens approved by Marco on
// 25 Dec 2026), shared by the face photo step ("I'd rather not") and Settings > Privacy. On: six
// tiles → with saved meeting places keep / city only / delete → its own confirmation for delete.
// Once it is on: the same tiles with "Turn off", which says in one line what changes and asks
// again. "What it can't do" sits behind the info button. The view (LockdownSheet.swift) only draws
// the current step; this decides what each button does.
//
// Web counterpart: frontend/src/lib/components/LockdownSheet.tsx
import Foundation

public enum LockdownSheetMode: String, Sendable, Identifiable {
    case on, off

    public var id: String { rawValue }
}

public enum LockdownSheetStep: String, Sendable {
    case intro, limits, places, confirmDelete, confirmOff
}

/// What a button press leads to: another step, or the confirmed switch.
public enum LockdownSheetOutcome: Equatable, Sendable {
    case step(LockdownSheetStep)
    case confirm(LockdownPlaces)
}

public struct LockdownSheetFlow: Equatable, Sendable {
    /// "on": offer to turn it on. "off": it is on; offer to turn it off.
    public let mode: LockdownSheetMode
    /// Ask about saved meeting places and dates (none during signup).
    public let askPlaces: Bool
    public private(set) var step: LockdownSheetStep = .intro
    public var places: LockdownPlaces = .keep

    public init(mode: LockdownSheetMode, askPlaces: Bool) {
        self.mode = mode
        self.askPlaces = askPlaces
    }

    /// The main button.
    @discardableResult
    public mutating func primary() -> LockdownSheetOutcome {
        switch step {
        case .intro:
            if mode == .off { return go(.confirmOff) }
            return askPlaces ? go(.places) : .confirm(.keep)
        case .limits: return go(.intro)
        case .places: return places == .delete ? go(.confirmDelete) : .confirm(places)
        case .confirmDelete: return .confirm(.delete)
        // Switching off never touches places.
        case .confirmOff: return .confirm(.keep)
        }
    }

    public mutating func showLimits() { step = .limits }

    /// The round back button of the two confirmations.
    public mutating func back() {
        switch step {
        case .confirmDelete: step = .places
        case .places, .limits, .confirmOff: step = .intro
        case .intro: break
        }
    }

    private mutating func go(_ next: LockdownSheetStep) -> LockdownSheetOutcome {
        step = next
        return .step(next)
    }

    public var title: String {
        switch step {
        case .intro: mode == .on ? L10n.Privacy.lockdownTitle : L10n.Privacy.lockdownOnTitle
        case .limits: L10n.Privacy.lockdownLimitsTitle
        case .places: L10n.Privacy.lockdownPlacesTitle
        case .confirmDelete: L10n.Privacy.lockdownDeleteTitle
        case .confirmOff: L10n.Privacy.lockdownOffTitle
        }
    }

    /// The one line under the title.
    public var note: String? {
        switch step {
        case .intro: mode == .on ? L10n.Privacy.lockdownLead : nil
        case .limits: nil
        case .places: L10n.Privacy.lockdownPlacesNote
        case .confirmDelete: L10n.Privacy.lockdownDeleteBody
        case .confirmOff: L10n.Privacy.lockdownOffBody
        }
    }

    public var primaryTitle: String {
        switch step {
        case .intro: mode == .on ? L10n.Privacy.lockdownTurnOn : L10n.Privacy.lockdownTurnOff
        case .limits: L10n.Posts.gotIt
        case .places: L10n.Common.`continue`
        case .confirmDelete: L10n.Privacy.lockdownDeleteConfirm
        case .confirmOff: L10n.Privacy.lockdownTurnOff
        }
    }
}

/// What someone in lockdown can't do (LD-18 to LD-21), each with its one line why. Decided on this
/// device: nothing is sent, so neither the server nor the other person learns why nothing happened.
public enum LockdownRefusal: String, CaseIterable, Identifiable, Sendable {
    case comment, like, picture, post, project, request

    public var id: String { rawValue }

    public var why: String {
        switch self {
        case .comment: L10n.Privacy.lockdownNoComment
        case .like: L10n.Privacy.lockdownNoLike
        case .picture: L10n.Privacy.lockdownNoPictureLike
        case .post: L10n.Privacy.lockdownNoPost
        case .project: L10n.Privacy.lockdownNoProject
        case .request: L10n.Privacy.lockdownNoRequest
        }
    }

    public var icon: LucideIcon {
        switch self {
        case .comment, .request: .messageCircle
        case .like, .picture: .heart
        case .post: .globe
        case .project: .folderX
        }
    }
}

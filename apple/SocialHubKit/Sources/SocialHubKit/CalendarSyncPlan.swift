import Foundation

/// How SocialHub may use the system calendar (native apps). The person chooses once, the first
/// time they join or star an event, and can change it in Settings.
public enum CalendarSyncMode: String, Sendable, CaseIterable {
    /// No calendar entries.
    case off
    /// Write-only access: new events are added, existing entries are never changed or removed.
    case add
    /// Full access: SocialHub updates or removes the entries it added itself, and only those.
    case keep
}

/// What the system lets the app do with the calendar right now.
public enum CalendarAccess: Sendable, Equatable {
    case notDetermined, denied, writeOnly, full
}

public enum CalendarAnswer: Sendable, Equatable { case going, interested }

public enum CalendarAccessRequest: Sendable, Equatable { case writeOnly, full }

public enum CalendarAction: Sendable, Equatable {
    case skip
    /// Add a new entry (`free`: interested is free, going is busy).
    case add(free: Bool)
    /// Change the entry this app added earlier.
    case update(free: Bool)
    /// Remove the entry this app added earlier.
    case remove
}

/// The decisions behind the calendar sync, free of EventKit so both modes are unit-tested.
public enum CalendarSyncPlan {
    /// The permission to ask for before acting, or nil when the current one is enough.
    public static func request(mode: CalendarSyncMode, access: CalendarAccess) -> CalendarAccessRequest? {
        switch mode {
        case .off: return nil
        case .add: return access == .notDetermined ? .writeOnly : nil
        case .keep: return access == .notDetermined || access == .writeOnly ? .full : nil
        }
    }

    /// `hasEntry`: this app already added an entry for the event. `answer == nil`: the person left
    /// the event or cleared the star.
    public static func action(mode: CalendarSyncMode, access: CalendarAccess, hasEntry: Bool, answer: CalendarAnswer?) -> CalendarAction {
        guard mode != .off, access == .writeOnly || access == .full else { return .skip }
        let free = answer == .interested
        // Only the full mode with full access reaches the entries it created.
        if mode == .keep, access == .full {
            guard answer != nil else { return hasEntry ? .remove : .skip }
            return hasEntry ? .update(free: free) : .add(free: free)
        }
        // Only add: a new entry once, never a second one next to an existing entry.
        guard answer != nil, !hasEntry else { return .skip }
        return .add(free: free)
    }

    /// Whether an event's changes (time, place, title) may be written to its entry.
    public static func refreshes(mode: CalendarSyncMode, access: CalendarAccess) -> Bool {
        mode == .keep && access == .full
    }
}

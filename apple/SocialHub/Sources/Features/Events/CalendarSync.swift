import EventKit
import Foundation
import SocialHubKit
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Adds the events a person joins or stars to the system calendar in the background. The first
/// time, a sheet asks how (CalendarChoiceSheet): "Only add events" (write-only access: entries are
/// never changed or removed afterwards) or "Add and keep them up to date" (full access: SocialHub
/// updates or removes only the entries it added itself, tracked by identifier), or not now. The
/// system permission is requested only after that choice; Settings changes it later. Going is busy,
/// interested is free. The decisions live in SocialHubKit (`CalendarSyncPlan`, unit-tested).
/// Web asks per event instead: `calendar-prompt.ts`.
@MainActor
@Observable
final class CalendarSync {
    static let shared = CalendarSync()

    typealias Answer = CalendarAnswer

    /// The first-time sheet is open.
    private(set) var choosing = false
    private var choice: CheckedContinuation<CalendarSyncMode, Never>?

    static let modeKey = "calendarSyncMode" // i18n-ignore: defaults key
    private static let legacyOffKey = "calendarSyncEnabled" // i18n-ignore: defaults key
    /// The UI tests run without EventKit; `-SHUICalendarChoice` still shows the choice sheet.
    private static var testRun: Bool { ProcessInfo.processInfo.arguments.contains("-SHUITest") }
    static var testChoice: Bool { ProcessInfo.processInfo.arguments.contains("-SHUICalendarChoice") }

    /// The person's choice, nil until they were asked (an older "off" switch counts as off).
    static var mode: CalendarSyncMode? {
        get {
            _ = resetForTest
            if let raw = UserDefaults.standard.string(forKey: modeKey) { return CalendarSyncMode(rawValue: raw) }
            return UserDefaults.standard.object(forKey: legacyOffKey) as? Bool == false ? .off : nil
        }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: modeKey) }
    }

    /// `-SHUICalendarChoice` starts every UI test run without a remembered choice.
    private static let resetForTest: Void = {
        if testChoice { UserDefaults.standard.removeObject(forKey: modeKey) }
    }()

    private let store = EKEventStore()

    static var access: CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .full
        case .writeOnly: .writeOnly
        case .denied, .restricted: .denied
        default: .notDetermined
        }
    }

    /// `answer == nil` removes the entry (the person left or cleared the star).
    func sync(_ event: EventItem, answer: Answer?, link: URL) async {
        // Lockdown (docs/specs/lockdown.md LD-11): no calendar entries.
        guard !AppLockController.quietStored else { return }
        var current = Self.mode
        if current == nil {
            guard answer != nil else { return }
            current = await ask()
            Self.mode = current
        }
        guard let mode = current, mode != .off, !Self.testRun else { return }
        guard await ensureAccess(for: mode) else { return }
        let known = CalendarAdded.entry(event)
        let plan = CalendarSyncPlan.action(mode: mode, access: Self.access, hasEntry: known != nil, answer: answer)
        switch plan {
        case .skip:
            return
        case .add(let free):
            let entry = make(CalendarPrefill(event: event, link: link), free: free)
            guard (try? store.save(entry, span: .thisEvent, commit: true)) != nil else { return }
            CalendarAdded.insert(event)
            CalendarAdded.remember(entry: entry.eventIdentifier, for: event)
        case .update(let free):
            guard let found = known.flatMap({ store.event(withIdentifier: $0) }) else {
                // The entry is gone (deleted by the person): add it again.
                CalendarAdded.remember(entry: nil, for: event)
                await sync(event, answer: answer, link: link)
                return
            }
            found.availability = free ? .free : .busy
            try? store.save(found, span: .thisEvent, commit: true)
        case .remove:
            if let found = known.flatMap({ store.event(withIdentifier: $0) }) {
                try? store.remove(found, span: .thisEvent, commit: true)
            }
            CalendarAdded.remember(entry: nil, for: event)
        }
    }

    /// Writes changes of the event (title, time, place) to the entries this app added, in the
    /// full mode only. Only entries it created are looked up, by their stored identifier.
    func refresh(_ events: [EventItem]) {
        guard !Self.testRun, !AppLockController.quietStored, let mode = Self.mode,
              CalendarSyncPlan.refreshes(mode: mode, access: Self.access) else { return }
        for event in events {
            guard let id = CalendarAdded.entry(event), let found = store.event(withIdentifier: id) else { continue }
            let prefill = CalendarPrefill(event: event, link: SharedPostLink.gathering(kind: "event", id: event.id))
            var changed = false
            if found.title != prefill.title { found.title = prefill.title; changed = true }
            if found.startDate != prefill.start { found.startDate = prefill.start; changed = true }
            if found.endDate != prefill.end { found.endDate = prefill.end; changed = true }
            if (found.structuredLocation?.title ?? "") != prefill.location {
                found.structuredLocation = prefill.location.isEmpty ? nil : EKStructuredLocation(title: prefill.location)
                changed = true
            }
            if changed { try? store.save(found, span: .thisEvent, commit: true) }
        }
    }

    /// Lockdown turned on: the entries this app added go (they can only be found again with full
    /// access; write-only entries stay where the person can delete them).
    func removeAll(_ events: [EventItem]) {
        guard !Self.testRun, Self.access == .full else { return }
        for event in events {
            guard let id = CalendarAdded.entry(event) else { continue }
            if let found = store.event(withIdentifier: id) { try? store.remove(found, span: .thisEvent, commit: true) }
            CalendarAdded.remember(entry: nil, for: event)
        }
    }

    /// Settings: switch the mode, asking the matching permission now. False when the system
    /// permission is denied (the view then offers the system settings).
    @discardableResult
    func choose(_ mode: CalendarSyncMode) async -> Bool {
        Self.mode = mode
        guard mode != .off, !Self.testRun else { return true }
        return await ensureAccess(for: mode)
    }

    private func ensureAccess(for mode: CalendarSyncMode) async -> Bool {
        if let request = CalendarSyncPlan.request(mode: mode, access: Self.access) {
            if request == .full { _ = try? await store.requestFullAccessToEvents() }
            else { _ = try? await store.requestWriteOnlyAccessToEvents() }
        }
        let access = Self.access
        return access == .full || access == .writeOnly
    }

    private func ask() async -> CalendarSyncMode {
        choosing = true
        return await withCheckedContinuation { choice = $0 }
    }

    /// The first-time sheet's answer ("Not now" is `.off`: no calendar until Settings changes it).
    func answer(_ mode: CalendarSyncMode) {
        choosing = false
        choice?.resume(returning: mode)
        choice = nil
    }

    private func make(_ prefill: CalendarPrefill, free: Bool) -> EKEvent {
        let entry = EKEvent(eventStore: store)
        entry.calendar = store.defaultCalendarForNewEvents
        entry.title = prefill.title
        entry.timeZone = prefill.timeZone
        entry.startDate = prefill.start
        entry.endDate = prefill.end
        if !prefill.location.isEmpty {
            let place = EKStructuredLocation(title: prefill.location)
            if let latitude = prefill.latitude, let longitude = prefill.longitude {
                place.geoLocation = CLLocation(latitude: latitude, longitude: longitude)
            }
            entry.structuredLocation = place
        }
        entry.url = prefill.url
        entry.notes = prefill.notes
        entry.availability = free ? .free : .busy
        return entry
    }
}

/// The first-time choice, shown before any system permission prompt.
struct CalendarChoiceSheet: View {
    @Environment(\.theme) private var theme
    let answer: (CalendarSyncMode) -> Void

    var body: some View {
        BottomSheet(title: L10n.Events.calendarAccessTitle, identifier: "calendar-choice-sheet", close: { answer(.off) }) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.Events.calendarAccessBody)
                    .font(.body).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                option(L10n.Events.calendarModeAdd, note: L10n.Events.calendarModeAddNote, mode: .add, id: "calendar-choice-add", prominent: false)
                option(L10n.Events.calendarModeKeep, note: L10n.Events.calendarModeKeepNote, mode: .keep, id: "calendar-choice-keep", prominent: true)
                Button { answer(.off) } label: {
                    Text(L10n.Events.calendarAccessSkip)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(theme.ink)
                        .background(Capsule().fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("calendar-choice-off")
            }
        }
    }

    private func option(_ title: String, note: String, mode: CalendarSyncMode, id: String, prominent: Bool) -> some View {
        Button { answer(mode) } label: {
            VStack(spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(note).font(.lexend(11.2)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(prominent ? theme.inverse.opacity(0.9) : theme.muted)
            }
            .padding(.vertical, 10).padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(prominent ? theme.inverse : theme.ink)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(prominent ? theme.accent : theme.surfaceSoft))
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(id)
    }
}

/// Settings → Notifications → Calendar: Off / Only add / Add and keep up to date.
struct CalendarSyncSettingView: View {
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @State private var mode = CalendarSync.mode ?? .off
    @State private var denied = false

    private var options: [(CalendarSyncMode, String)] {
        [(.off, L10n.Events.calendarModeOffLabel), (.add, L10n.Events.calendarModeAddLabel), (.keep, L10n.Events.calendarModeKeepLabel)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ChoiceRow(title: L10n.Events.calendarModeTitle, options: options,
                      selection: Binding(get: { mode }, set: pick), identifier: "calendar-sync-mode")
            Text(L10n.Events.calendarSettingNoteApp)
                .font(.lexend(10.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if denied {
                Text(L10n.Events.calendarDeniedNote)
                    .font(.lexend(10.4)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("calendar-sync-denied")
                ItemButton(title: L10n.Events.calendarOpenSettings, identifier: "calendar-sync-open-settings") {
                    #if os(iOS)
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    #else
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { openURL(url) } // i18n-ignore: system URL
                    #endif
                }
            }
        }
        .padding(.top, 14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("calendar-sync-settings")
    }

    private func pick(_ next: CalendarSyncMode) {
        mode = next
        Task { denied = !(await CalendarSync.shared.choose(next)) }
    }
}

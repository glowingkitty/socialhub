import EventKit
import Foundation
import SocialHubKit
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Adds the events a person joins or stars to the system calendar in the background, with
/// add-only access (`requestWriteOnlyAccessToEvents`): going is busy, interested is free. The
/// first time, a short explanation comes before the system prompt. Changing the answer updates the
/// same entry and leaving removes it, as far as the system lets an app with add-only access reach
/// its own entries (full access, granted earlier, reaches them); otherwise the entry stays and a
/// new one is never added next to it. Declining skips the calendar silently; the event's
/// "Add to calendar" action stays. Web asks first instead: `calendar-prompt.ts`.
@MainActor
final class CalendarSync {
    static let shared = CalendarSync()

    enum Answer { case going, interested }

    static let enabledKey = "calendarSyncEnabled" // i18n-ignore: defaults key
    private static let askedKey = "calendarSyncAsked" // i18n-ignore: defaults key

    /// The Settings switch: on unless turned off.
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    private let store = EKEventStore()

    /// `answer == nil` removes the entry (the person left or cleared the star).
    func sync(_ event: EventItem, answer: Answer?, link: URL) async {
        guard Self.enabled else { return }
        let known = CalendarAdded.entry(event)
        guard answer != nil || known != nil else { return }
        guard await hasAccess() else { return }
        let reachable = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        let found = known.flatMap { reachable ? store.event(withIdentifier: $0) : nil }
        guard let answer else {
            if let found { try? store.remove(found, span: .thisEvent, commit: true) }
            if found != nil || reachable { CalendarAdded.remember(entry: nil, for: event) }
            return
        }
        let free = answer == .interested
        if let found {
            found.availability = free ? .free : .busy
            try? store.save(found, span: .thisEvent, commit: true)
            return
        }
        // An entry we added earlier but cannot reach (add-only access): leave it, never double it.
        if known != nil, !reachable { return }
        let entry = make(CalendarPrefill(event: event, link: link), free: free)
        guard (try? store.save(entry, span: .thisEvent, commit: true)) != nil else { return }
        CalendarAdded.insert(event)
        CalendarAdded.remember(entry: entry.eventIdentifier, for: event)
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

    /// Asked once, with a plain explanation first; a "no" skips the calendar from then on.
    private func hasAccess() async -> Bool {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .writeOnly: return true
        case .denied, .restricted: return false
        default:
            if UserDefaults.standard.bool(forKey: Self.askedKey) { return false }
            UserDefaults.standard.set(true, forKey: Self.askedKey)
            guard await explain() else { return false }
            return (try? await store.requestWriteOnlyAccessToEvents()) == true
        }
    }

    private func explain() async -> Bool {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        guard var top = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController ?? scene?.windows.first?.rootViewController else { return false }
        while let presented = top.presentedViewController { top = presented }
        return await withCheckedContinuation { answer in
            let alert = UIAlertController(title: L10n.Events.calendarAccessTitle, message: L10n.Events.calendarAccessBody, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: L10n.Events.calendarAccessSkip, style: .cancel) { _ in answer.resume(returning: false) })
            alert.addAction(UIAlertAction(title: L10n.Events.calendarAccessAllow, style: .default) { _ in answer.resume(returning: true) })
            top.present(alert, animated: true)
        }
        #else
        let alert = NSAlert()
        alert.messageText = L10n.Events.calendarAccessTitle
        alert.informativeText = L10n.Events.calendarAccessBody
        alert.addButton(withTitle: L10n.Events.calendarAccessAllow)
        alert.addButton(withTitle: L10n.Events.calendarAccessSkip)
        return alert.runModal() == .alertFirstButtonReturn
        #endif
    }
}

/// Settings → Notifications: "Add joined events to my calendar".
struct CalendarSyncSettingView: View {
    @Environment(\.theme) private var theme
    @State private var on = CalendarSync.enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsCheckbox(title: L10n.Events.calendarSetting, on: on, identifier: "calendar-sync-setting") { value in
                on = value
                CalendarSync.enabled = value
            }
            Text(L10n.Events.calendarSettingNoteApp)
                .font(.lexend(10.4))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 14)
        .accessibilityElement(children: .contain)
    }
}

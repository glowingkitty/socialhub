// The schedule on a conference's page: a search field, the days, and each day's rooms with their
// sessions ("Room to be announced" for sessions without a room, cancelled ones struck through with a
// "Cancelled" label, "Ticket required" badges, stars once the conference is marked), then the
// attribution line with the source's link. Grouping and search are SocialHubKit `Programme`.
//
// Web counterpart: frontend/src/lib/components/EventSchedule.tsx.
import SwiftUI
import SocialHubKit

struct EventScheduleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let parent: EventItem
    let sessions: [EventItem]
    let conference: ConferenceSummary?
    let open: (String) -> Void
    @State private var day: String?
    @State private var query = ""

    private var zone: TimeZone { conference?.zone ?? TimeZone(identifier: "Europe/Berlin") ?? .current }

    private func date(_ item: EventItem) -> String {
        guard let start = ItemDates.date(item.startsAt) else { return item.date }
        let locale = L10n.locale.language.languageCode?.identifier == "en" ? Locale(identifier: "en_GB") : L10n.locale
        return SharedFormatters.string(start, .template("EEE d MMM"), locale: locale, timeZone: zone) // i18n-ignore: ICU date skeleton
    }

    private func time(_ item: EventItem) -> String {
        guard let start = ItemDates.date(item.startsAt), let end = ItemDates.date(item.endsAt) else { return item.time }
        return [start, end].map { SharedFormatters.string($0, .template("HHmm"), locale: L10n.locale, timeZone: zone) }
            .joined(separator: "–")
    }

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let days = Programme.days(sessions, timeZone: zone)
        let active = days.first { $0.key == day } ?? days.first
        let found = Programme.search(sessions, query: term).sorted(by: Programme.before)
        VStack(alignment: .leading, spacing: 12) {
            ItemHeading(text: L10n.Events.schedule)
            ItemTextField(label: L10n.Events.findSession, identifier: "congress-search", text: $query)
            if !model.isMarked(parent.id) {
                ItemHint(text: model.starHint(forParent: parent.id), identifier: "conference-star-hint")
            }
            if term.isEmpty && days.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(days, id: \.key) { entry in
                            ItemButton(title: entry.start.map { label(for: $0) } ?? entry.key, kind: entry.key == active?.key ? .primary : .plain,
                                       identifier: "congress-day-\(entry.key)") { day = entry.key }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            if term.isEmpty {
                if let active {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(active.rooms.enumerated()), id: \.offset) { _, room in
                            Text(room.name ?? L10n.Events.roomPending)
                                .font(.lexend(14, .bold)).foregroundStyle(theme.muted)
                                .padding(.top, 6)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("congress-room-\(room.name ?? "pending")") // i18n-ignore: id
                            ForEach(room.sessions) { row($0, showDate: false) }
                        }
                    }
                } else {
                    ItemHint(text: L10n.Events.noSessions)
                }
            } else if found.isEmpty {
                ItemHint(text: L10n.Events.noSessions)
            } else {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(found) { row($0, showDate: true) }
                }
            }
            if let source = conference?.source { ScheduleAttribution(source: source).padding(.top, 4) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("congress-schedule")
    }

    private func label(for start: Date) -> String {
        let locale = L10n.locale.language.languageCode?.identifier == "en" ? Locale(identifier: "en_GB") : L10n.locale
        return SharedFormatters.string(start, .template("EEE d MMM"), locale: locale, timeZone: zone) // i18n-ignore: ICU date skeleton
    }

    private func row(_ session: EventItem, showDate: Bool) -> some View {
        let cancelled = session.cancelled == true
        let marked = model.isMarked(session.id)
        let parts = [showDate ? date(session) : "", time(session),
                     showDate ? (Programme.roomName(session) ?? L10n.Events.roomPending) : "",
                     session.host ?? ""]
        return HStack(alignment: .top, spacing: 8) {
            Button {
                open(session.id)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.title).font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                        .strikethrough(cancelled)
                        .multilineTextAlignment(.leading)
                    Text(parts.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.lexend(14)).foregroundStyle(theme.muted)
                        .multilineTextAlignment(.leading)
                    if cancelled || ConferenceCopy.isTicketed(session) || session.imported?.selfOrganised == true {
                        FlowLayout(spacing: 6) {
                            if cancelled { ConferenceBadge(text: ConferenceText.cancelled, filled: true) }
                            if ConferenceCopy.isTicketed(session) { ConferenceBadge(text: ConferenceText.ticketRequired) }
                            if session.imported?.selfOrganised == true { ConferenceBadge(text: ConferenceText.selfOrganised) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(theme.surfaceSoft))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(cancelled ? ConferenceText.sessionCancelled(title: session.title) : session.title)
            .accessibilityIdentifier("congress-session-\(session.id)")
            if model.canStar(session) && !ItemDates.isOver(session.endsAt) {
                Button {
                    Task { await model.toggleStar(session) }
                } label: {
                    Image(systemName: marked ? "star.fill" : "star")
                        .font(.lexend(16, .bold)).foregroundStyle(theme.accent)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Events.rsvpInterested)
                .accessibilityAddTraits(marked ? .isSelected : [])
                .accessibilityIdentifier("congress-star-\(session.id)")
            }
        }
    }
}

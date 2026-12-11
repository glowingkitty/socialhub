// Web counterpart: frontend/src/lib/components/EventSchedule.tsx.
import SwiftUI
import SocialHubKit

struct EventScheduleView: View {
    @Environment(\.theme) private var theme
    let sessions: [EventItem]
    let open: (String) -> Void
    @State private var day: String?
    @State private var query = ""

    private var days: [(key: String, label: String)] {
        var seen = Set<String>()
        return sessions.compactMap { item in
            guard let key = CongressSchedule.day(item.startsAt), seen.insert(key).inserted else { return nil }
            return (key, item.date)
        }
    }

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let available = days
        let active = day ?? available.first?.key
        let visible = sessions.filter { session in
            if term.isEmpty { return CongressSchedule.day(session.startsAt) == active }
            return [session.title, session.venue, session.host ?? ""].contains { $0.localizedCaseInsensitiveContains(term) }
        }
        VStack(alignment: .leading, spacing: 12) {
            ItemHeading(text: "Schedule")
            ItemTextField(label: "Find a session", identifier: "congress-search", text: $query)
            if term.isEmpty && available.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(available, id: \.key) { entry in
                            ItemButton(title: entry.label, kind: entry.key == active ? .primary : .plain,
                                       identifier: "congress-day-\(entry.key)") { day = entry.key }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            if visible.isEmpty {
                ItemHint(text: "No sessions found.")
            } else {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(visible) { session in
                        Button {
                            open(session.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(session.title).font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                                let parts = [term.isEmpty ? "" : session.date, session.time,
                                             session.venue.isEmpty ? "Room to be announced" : session.venue,
                                             session.host ?? ""]
                                Text(parts.filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.lexend(14)).foregroundStyle(theme.muted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(theme.surfaceSoft))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("congress-session-\(session.id)")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("congress-schedule")
    }
}

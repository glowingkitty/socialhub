// Small pieces of conference pages: the badges (Ticket required, Cancelled, Self-organised), the
// change banner of a starred session, the footer of every imported event and the schedule's
// attribution line. Texts: ConferenceText (SocialHubKit).
//
// Web counterparts: frontend/src/lib/components/ConferenceParts.tsx
import SwiftUI
import SocialHubKit

struct ConferenceBadge: View {
    @Environment(\.theme) private var theme
    let text: String
    var filled = false

    var body: some View {
        Text(text)
            .font(.lexend(12.8, .medium))
            .foregroundStyle(filled ? theme.inverse : theme.accent)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(filled ? theme.accent : theme.accentSoft))
    }
}

/// "Ticket required", "Cancelled" and "Self-organised" under the date line.
struct ConferenceBadges: View {
    let event: EventItem

    var body: some View {
        let ticket = ConferenceCopy.isTicketed(event)
        let cancelled = event.cancelled == true
        let selfOrganised = event.imported?.selfOrganised == true
        if ticket || cancelled || selfOrganised {
            FlowLayout(spacing: 6, alignCenter: true) {
                if cancelled { ConferenceBadge(text: ConferenceText.cancelled, filled: true).accessibilityIdentifier("badge-cancelled") }
                if ticket { ConferenceBadge(text: ConferenceText.ticketRequired).accessibilityIdentifier("badge-ticket") }
                if selfOrganised { ConferenceBadge(text: ConferenceText.selfOrganised).accessibilityIdentifier("badge-self-organised") }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("conference-badges")
        }
    }
}

/// What changed on a session the person starred, and what it was before.
struct ConferenceBanner: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(.lexend(14.4)).foregroundStyle(theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.accentSoft))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("conference-change-banner")
    }
}

/// Footer of every imported event page: imported automatically, change it at the source.
struct ImportedFooter: View {
    @Environment(\.theme) private var theme
    let event: EventItem

    var body: some View {
        if let imported = event.imported {
            VStack(alignment: .leading, spacing: 8) {
                Text(ConferenceText.importedFooter)
                    .font(.lexend(13)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("imported-footer")
                if let url = (imported.pageUrl ?? event.listingSource?.url).flatMap({ URL(string: $0) }) {
                    Link(destination: url) {
                        Text(verbatim: "\(ConferenceText.openAtSource) \u{2197}\u{FE0E}") // i18n-ignore: no words (translated parts)
                            .font(.lexend(14.4, .medium)).foregroundStyle(theme.accent)
                    }
                    .accessibilityIdentifier("imported-source-link")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
        }
    }
}

/// "Schedule data: …" with the source's link, under the schedule.
struct ScheduleAttribution: View {
    @Environment(\.theme) private var theme
    let source: ConferenceSource

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(source.attribution ?? source.name).font(.lexend(13)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let url = URL(string: source.url) {
                Link(destination: url) {
                    Text(verbatim: "\(source.name) \u{2197}\u{FE0E}") // i18n-ignore: no words (ids, values or translated parts)
                        .font(.lexend(13, .medium)).foregroundStyle(theme.accent)
                }
                .accessibilityLabel(ConferenceText.scheduleSource + ": " + source.name) // i18n-ignore: translated parts
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("schedule-attribution")
    }
}

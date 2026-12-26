// Opening hours of a space: when it opens next with the week as seven small bars, and the whole week in
// words. Hours that aren't clearly a week stay as they were written.
//
// Web counterpart: frontend/src/lib/components/SpaceHours.tsx
import SwiftUI
import SocialHubKit

struct SpaceHoursCard: View {
    @Environment(\.theme) private var theme
    let hours: String
    let colours: OpenedColours
    var now = Date()
    let open: () -> Void

    var body: some View {
        if let week = OpeningWeek(hours), let next = week.next(now: now) {
            Button(action: open) { card(week, next: next) }
                .buttonStyle(.pressableFlat)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(next.label), \(next.hours.label)") // i18n-ignore: translated parts
                .accessibilityValue(week.spoken)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, open)
                .accessibilityIdentifier("space-hours")
        } else if !hours.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            OpenedFact(icon: .clock, text: hours, glass: colours.glass).accessibilityIdentifier("space-hours")
        }
    }

    private func card(_ week: OpeningWeek, next: OpeningWeek.Next) -> some View {
        HStack(spacing: 22) {
            VStack(alignment: .leading, spacing: 2) {
                Text(next.label).font(RefinedText.bodyStrong).foregroundStyle(theme.ink)
                Text(next.hours.label).font(RefinedText.value).foregroundStyle(colours.soft)
            }
            .multilineTextAlignment(.leading)
            WeekBars(week: week)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(colours.glass, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// Seven small bars, higher for longer days.
struct WeekBars: View {
    @Environment(\.theme) private var theme
    let week: OpeningWeek

    var body: some View {
        HStack(alignment: .bottom, spacing: 7) {
            ForEach(week.days.indices, id: \.self) { day in bar(day) }
        }
    }

    private func bar(_ day: Int) -> some View {
        let hours = week.days[day]
        let open = hours != nil
        return VStack(spacing: 4) {
            Capsule()
                .fill(open ? theme.accent : theme.ink.opacity(0.2))
                .frame(width: 9, height: CGFloat(OpeningWeek.barHeight(hours)))
                .frame(height: 28, alignment: .bottom)
            Text(OpeningWeek.dayName(day, narrow: true))
                .font(.lexendFixed(11, open ? .semibold : .regular))
                .foregroundStyle(open ? theme.ink : theme.muted)
        }
    }
}

/// The whole week in words, today marked.
struct SpaceHoursList: View {
    @Environment(\.theme) private var theme
    let hours: String
    var now = Date()

    var body: some View {
        if let week = OpeningWeek(hours) {
            VStack(spacing: 2) {
                ForEach(week.days.indices, id: \.self) { day in
                    row(day, text: week.days[day]?.label ?? L10n.Spaces.closed)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("space-hours-list")
        } else {
            OpenedText(text: hours)
        }
    }

    private func row(_ day: Int, text: String) -> some View {
        let today = day == OpeningWeek.weekday(now)
        return HStack(spacing: 16) {
            Text(OpeningWeek.dayName(day))
            Spacer(minLength: 0)
            Text(text)
        }
        .font(today ? RefinedText.bodyStrong : RefinedText.body)
        .foregroundStyle(today ? theme.accent : theme.ink)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(today ? theme.accentSoft : theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(today ? .isSelected : [])
    }
}

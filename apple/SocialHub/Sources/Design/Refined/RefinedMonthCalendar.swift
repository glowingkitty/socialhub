// One month to pick a day from, Monday first. The chosen days are filled.
//
// Web counterpart: frontend/src/lib/components/FormSheet.tsx (`MonthCalendar`)
import SwiftUI
import SocialHubKit

struct RefinedMonthCalendar: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    @State private var month: MonthGrid
    let isOn: (Date) -> Bool
    let pick: (Date) -> Void

    init(showing date: Date, timeZone: TimeZone, isOn: @escaping (Date) -> Bool, pick: @escaping (Date) -> Void) {
        _month = State(initialValue: MonthGrid(of: date, timeZone: timeZone))
        self.isOn = isOn
        self.pick = pick
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                step(.chevronLeft, label: L10n.Events.previousMonth, by: -1, identifier: "month-previous")
                Spacer(minLength: 0)
                Text(month.name()).font(.lexend(17, .semibold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits([.isHeader, .updatesFrequently])
                    .accessibilityIdentifier("month-name")
                Spacer(minLength: 0)
                step(.chevronRight, label: L10n.Events.nextMonth, by: 1, identifier: "month-next")
            }
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(0..<7, id: \.self) { day in
                    Text(OpeningWeek.dayName(day, narrow: true)).font(RefinedText.small).foregroundStyle(theme.ink)
                        .padding(.top, 6).padding(.bottom, 4)
                        .accessibilityHidden(true)
                }
                // Below zero, so they never share an identity with a weekday.
                ForEach(-month.blank..<0, id: \.self) { _ in Color.clear.frame(height: 1).accessibilityHidden(true) }
                ForEach(month.days, id: \.self) { day in button(day) }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(field ?? theme.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(month.name())
        .accessibilityIdentifier("month-calendar")
    }

    private func step(_ icon: LucideIcon, label: String, by months: Int, identifier: String) -> some View {
        Button { month = month.moved(by: months) } label: {
            RefinedIcon(icon, size: 20).foregroundStyle(theme.accent)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .refinedTooltip(label)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private func button(_ day: Date) -> some View {
        let on = isOn(day)
        return Button { pick(day) } label: {
            Text(month.number(day))
                .font(.lexendFixed(16, on ? .semibold : .medium))
                .foregroundStyle(on ? theme.inverse : theme.ink)
                .frame(maxWidth: 42)
                .frame(height: 42)
                .background(on ? theme.accent : .clear, in: Circle())
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(month.spoken(day))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("month-day-\(month.number(day))")
    }
}

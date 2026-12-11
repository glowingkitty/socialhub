// Web counterparts: MeetingDateInput.tsx, meeting-date.ts.
import SocialHubKit
import SwiftUI

struct MeetingDateField: View {
    @Environment(\.theme) private var theme
    @Binding var value: String?
    @State private var precision: MeetingDate.Precision
    @State private var year: String
    @State private var month: String

    init(value: Binding<String?>) {
        _value = value
        let date = value.wrappedValue ?? ""
        _precision = State(initialValue: MeetingDate.precision(date))
        _year = State(initialValue: String(date.prefix(4)))
        _month = State(initialValue: String(date.dropFirst(5).prefix(2)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MeetingDateChoice(title: L10n.Places.whenMet, choice: precision.rawValue,
                              options: MeetingDate.Precision.allCases.map(\.rawValue),
                              labels: [L10n.Places.precisionChoose, L10n.Places.precisionYear, L10n.Places.precisionMonth, L10n.Places.dateAndTime],
                              identifier: "contact-meeting-precision") { selected in
                guard let next = MeetingDate.Precision(rawValue: selected) else { return }
                precision = next
                switch next {
                case .unset: value = nil
                case .year, .month: savePartial()
                case .exact: value = SharedFormatters.isoSeconds(Date())
                }
            }
            if precision == .year || precision == .month {
                Text(L10n.Places.year).font(.lexend(14)).foregroundStyle(theme.muted)
                TextField(L10n.Places.year, text: $year)
                    .fieldBox(fill: theme.surfaceStrong)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .accessibilityIdentifier("contact-meeting-year")
                    .onChange(of: year) { _, value in
                        year = String(value.filter { $0.isASCII && $0.isNumber }.prefix(4))
                        savePartial()
                    }
            }
            if precision == .month {
                let months = { var calendar = Calendar.current; calendar.locale = L10n.locale; return calendar.standaloneMonthSymbols }()
                MeetingDateChoice(title: L10n.Places.month, choice: month, options: [""] + (1...12).map { String(format: "%02d", $0) },
                                  labels: [L10n.Places.chooseMonth] + months, identifier: "contact-meeting-month") { selected in
                    month = selected
                    savePartial()
                }
            }
            if precision == .exact {
                DatePicker(L10n.Places.dateAndTime, selection: Binding(
                    get: { MeetingDate.parse(value) ?? Date() },
                    set: { date in
                        let encoded = SharedFormatters.isoSeconds(date)
                        year = String(encoded.prefix(4))
                        month = String(encoded.dropFirst(5).prefix(2))
                        value = encoded
                    }))
                    .font(.lexend(14))
                    .accessibilityIdentifier("contact-meeting-time")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("contact-meeting-date")
    }

    private func savePartial() {
        value = MeetingDate.partialValue(year: year, month: precision == .month ? month : nil)
    }
}

private struct MeetingDateChoice: View {
    @Environment(\.theme) private var theme
    let title: String
    let choice: String
    let options: [String]
    let labels: [String]
    let identifier: String
    let select: (String) -> Void
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.lexend(14)).foregroundStyle(theme.muted)
            Button { expanded.toggle() } label: {
                HStack {
                    Text(labels[options.firstIndex(of: choice) ?? 0])
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                }
                .fieldBox(fill: theme.surfaceStrong)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier(identifier)
            if expanded {
                ForEach(options.indices, id: \.self) { index in
                    Button {
                        select(options[index])
                        expanded = false
                    } label: {
                        Text(labels[index])
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .buttonStyle(.pressableFlat)
                }
            }
        }
    }
}

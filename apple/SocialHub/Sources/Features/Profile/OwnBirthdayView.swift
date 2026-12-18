// About me → Birthday (docs/specs/birthdays.md): day and month, "Show my age / year" as a separate
// opt-in, and who sees it (Nobody / Close friends / People I've met; default Close friends).
// End-to-end encrypted: only the chosen people get it, inside their encrypted card. The
// "Birthday reminders" switch is in Settings → Notifications (BirthdayReminderSettingView).
// Also holds `BirthdayFields`, the month/day/year row shared with the contact form.
//
// Web counterparts: frontend/src/lib/components/OwnBirthday.tsx, BirthdayInput.tsx,
// frontend/src/lib/own-birthday.ts
import SwiftUI
import SocialHubKit

/// Month, day and an optional year. An impossible date (30 Feb) is refused and `onInvalid` is called.
struct BirthdayFields: View {
    @Environment(\.theme) private var theme
    let value: BirthdayDay?
    var showYear = true
    let onChange: (BirthdayDay?) -> Void
    var onInvalid: () -> Void = {}
    @State private var yearText = ""

    private func months() -> [(Int, String)] {
        let calendar = Calendar.current
        return (1...12).map { ($0, calendar.monthSymbols[$0 - 1]) }
    }

    private func set(m: Int?, d: Int?, y: Int?) {
        guard m != nil || d != nil else { onChange(nil); return }
        let next = BirthdayDay(m: m ?? 1, d: d ?? 1, y: y)
        if Birthdays.valid(next) { onChange(next) } else { onInvalid() }
    }

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(months(), id: \.0) { month in
                    Button(month.1) { set(m: month.0, d: value?.d, y: value?.y) }
                }
            } label: {
                chip(value.map { months()[$0.m - 1].1 } ?? L10n.Profile.birthdayMonthOption)
            }
            .accessibilityLabel(L10n.Profile.birthdayMonth)
            .accessibilityIdentifier("birthday-month")
            Menu {
                ForEach(1...31, id: \.self) { day in
                    Button("\(day)") { set(m: value?.m, d: day, y: value?.y) }
                }
            } label: {
                chip(value.map { "\($0.d)" } ?? L10n.Profile.birthdayDayOption)
            }
            .accessibilityLabel(L10n.Profile.birthdayDay)
            .accessibilityIdentifier("birthday-day")
            if showYear, value != nil {
                TextField(L10n.AddContact.birthdayYearOption, text: $yearText)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .font(.lexend(15))
                    .frame(width: 72)
                    .accessibilityLabel(L10n.Profile.birthdayYear)
                    .accessibilityIdentifier("birthday-year")
                    .onSubmit { set(m: value?.m, d: value?.d, y: Int(yearText)) }
                    .onChange(of: yearText) { _, text in
                        if text.count == 4 || text.isEmpty { set(m: value?.m, d: value?.d, y: Int(text)) }
                    }
            }
        }
        .onAppear { yearText = value?.y.map(String.init) ?? "" }
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.lexend(15))
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Capsule().fill(theme.surfaceSoft))
            .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
    }
}

struct OwnBirthdayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var own = Birthdays.Own()
    @State private var error = ""
    @State private var loaded = false

    var body: some View {
        ProfilePanel(spacing: 14, accented: false) {
            Text(L10n.Profile.birthdayHeading)
                .font(.lexend(20, .bold))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 10) {
                BirthdayFields(value: own.day, showYear: own.showYear,
                               onChange: { day in Task { await save(day: .some(day)) } },
                               onInvalid: { error = L10n.Profile.birthdayInvalid })
                if own.day != nil {
                    Button(L10n.Profile.birthdayRemove) { Task { await save(day: .some(nil), showYear: false) } }
                        .font(.lexend(14)).foregroundStyle(theme.accent)
                        .accessibilityIdentifier("birthday-remove")
                }
            }
            if own.day != nil {
                SettingsCheckbox(title: L10n.Profile.birthdayShowYear, on: own.showYear, identifier: "birthday-show-year") { on in
                    Task { await save(showYear: on) }
                }
            }
            Menu {
                ForEach(Birthdays.Audience.allCases) { audience in
                    Button(audience.label) { Task { await save(audience: audience) } }
                }
            } label: {
                HStack {
                    Text(L10n.Profile.birthdayWho).foregroundStyle(theme.muted)
                    Spacer()
                    Text(own.audience.label).foregroundStyle(theme.ink)
                }
                .font(.lexend(15))
            }
            .accessibilityIdentifier("birthday-audience")
            Text(L10n.Profile.birthdayNote)
                .font(.lexend(13)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !error.isEmpty {
                Text(error).font(.lexend(13)).foregroundStyle(theme.accent).accessibilityIdentifier("birthday-error")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Profile.birthdayHeading)
        .accessibilityIdentifier("own-birthday")
        .task { await load() }
    }

    private func load() async {
        if let live = model.guest.live, live.isSignedIn { own = (try? await live.loadOwnBirthday()) ?? own }
        else { own = BirthdayStore.demo }
        loaded = true
    }

    private func save(day: BirthdayDay?? = nil, showYear: Bool? = nil, audience: Birthdays.Audience? = nil) async {
        error = ""
        if let live = model.guest.live, live.isSignedIn {
            do { own = try await live.setOwnBirthday(day: day, showYear: showYear, audience: audience) }
            catch { self.error = CoreErrors.message(error, fallback: L10n.Profile.birthdaySaveFailed) }
        } else {
            if let day { own.day = day }
            if let showYear { own.showYear = showYear }
            if let audience { own.audience = audience }
            BirthdayStore.demo = own
        }
        BirthdayScheduler.shared.settingsChanged()
    }
}

/// The fixtures demo and guests keep the same shape on this device.
enum BirthdayStore {
    private static let key = "socialhub-demo-own-birthday"
    static var demo: Birthdays.Own {
        get {
            guard let text = UserDefaults.standard.string(forKey: key), let json = try? JSONValue.parse(text) else { return Birthdays.Own() }
            return Birthdays.Own(json: json)
        }
        set {
            var json: JSONValue = ["show_year": .bool(newValue.showYear), "audience": .string(newValue.audience.rawValue), "reminders": .bool(newValue.reminders)]
            json["day"] = newValue.day?.json ?? .null
            UserDefaults.standard.set(json.jsonText, forKey: key)
        }
    }
}

/// Settings → Notifications → Birthday reminders (on by default, the same on all your devices).
struct BirthdayReminderSettingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var on = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsCheckbox(title: L10n.Notifications.birthdayRemindersTitle, on: on, identifier: "birthday-reminders-switch") { next in
                on = next
                Task {
                    if let live = model.guest.live, live.isSignedIn { _ = try? await live.setOwnBirthday(reminders: next) }
                    else { var own = BirthdayStore.demo; own.reminders = next; BirthdayStore.demo = own }
                    if next { ChatReminders.shared.askPermission() }
                    BirthdayScheduler.shared.settingsChanged()
                }
            }
            Text(L10n.Notifications.birthdayRemindersNote)
                .font(.lexend(10.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("birthday-reminders-settings")
        .task {
            if let live = model.guest.live, live.isSignedIn { on = (try? await live.loadOwnBirthday())?.reminders ?? on }
            else { on = BirthdayStore.demo.reminders }
        }
    }
}

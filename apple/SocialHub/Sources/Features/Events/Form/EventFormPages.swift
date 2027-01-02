// The further pages of the refined event sheet: when, where, sign-up, ticket and link, invite.
//
// Web counterpart: frontend/src/lib/components/EventSheet.tsx
import SwiftUI
import SocialHubKit

struct EventWhenPage: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Bindable var form: EventForm
    /// The time whose wheel is open.
    @State private var setting: Time?

    private enum Time { case start, end }

    var body: some View {
        let days = form.days
        VStack(spacing: 18) {
            RefinedMonthCalendar(showing: form.start, timeZone: form.timeZone, isOn: { form.days.contains($0) }, pick: pick)
            HStack(spacing: 12) {
                time(.start, label: L10n.Events.startTime, value: days.startTime, identifier: "event-start-time")
                RefinedIcon(.arrowRight, size: 22).foregroundStyle(theme.accent)
                    .flipsForRightToLeftLayoutDirection(true).accessibilityHidden(true)
                time(.end, label: L10n.Events.endTime, value: days.endTime, identifier: "event-end-time")
            }
            if let setting { wheel(setting) }
            RefinedFormGroup {
                RefinedFormSwitch(icon: .calendarDays, title: L10n.Events.severalDays, note: days.range ?? "", identifier: "event-several-days",
                                  isOn: days.several) { on in
                    var days = form.days
                    days.setSeveral(on)
                    form.days = days
                }
            }
            RefinedFormHint(ItemDates.zoneHint(form.zone), identifier: "event-zone")
        }
    }

    private func pick(_ day: Date) {
        var days = form.days
        days.pick(day)
        form.days = days
    }

    /// The large time opens the system's own time control.
    private func time(_ which: Time, label: String, value: String, identifier: String) -> some View {
        Button {
            animate(reduced, Motion.small(reduced:)) { setting = setting == which ? nil : which }
        } label: {
            EventTimeLabel(value: value, open: setting == which)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityAddTraits(setting == which ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func wheel(_ which: Time) -> some View {
        DatePicker(which == .start ? L10n.Events.startTime : L10n.Events.endTime, selection: which == .start ? $form.start : $form.end,
                   displayedComponents: .hourAndMinute)
            .labelsHidden()
            #if os(iOS)
            .datePickerStyle(.wheel)
            #else
            .datePickerStyle(.stepperField)
            #endif
            .environment(\.timeZone, form.timeZone)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("event-time-wheel")
    }
}

private struct EventTimeLabel: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let value: String
    let open: Bool

    var body: some View {
        Text(value).font(.lexend(26, .semibold)).foregroundStyle(open ? theme.accent : theme.ink)
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(open ? theme.accentSoft : field ?? theme.surface, in: Capsule())
            .contentShape(Rectangle())
    }
}

struct EventPlacePage: View {
    @Environment(AppModel.self) private var model
    @Bindable var form: EventForm
    @State private var query = ""

    var body: some View {
        VStack(spacing: 18) {
            RefinedFormField(label: L10n.Events.spaceSearch, placeholder: L10n.Events.spaceSearchShort, text: $query, limit: 120, icon: .search,
                             identifier: "event-space-search")
            VStack(spacing: 8) {
                ForEach(choices) { space in row(space) }
                RefinedFormRow(icon: .plus, title: L10n.Events.spaceAdd, end: nil, identifier: "event-space-add") { form.addingSpace = true }
                RefinedFormRow(icon: .video, title: L10n.Events.online, end: nil, selected: form.online, identifier: "event-where-online") { form.online = true }
            }
            if form.online {
                RefinedFormHint(L10n.Events.onlineNudge, identifier: "event-online-nudge")
                RefinedFormField(label: L10n.Events.onlineLink, placeholder: "https://", text: $form.onlineUrl, limit: 2000, kind: .url, // i18n-ignore: URL scheme
                                 identifier: "event-online-url")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("event-space-picker")
    }

    /// The chosen space first, then what the search finds or what is near.
    private var choices: [SpaceItem] {
        var spaces = EventSpace.choices(model.catalogSpaces, query: query, from: model.hereCenter)
        if query.trimmingCharacters(in: .whitespaces).isEmpty, let id = form.point?.spaceId, let chosen = model.space(id) {
            spaces.removeAll { $0.id == id }
            spaces.insert(chosen, at: 0)
        }
        return Array(spaces.prefix(6))
    }

    private func row(_ space: SpaceItem) -> some View {
        let note = [SpaceFacts.distance(space.distance) ?? "", space.address].filter { !$0.isEmpty }.joined(separator: " · ")
        return RefinedFormRow(title: space.title, note: note, end: nil, selected: !form.online && form.point?.spaceId == space.id,
                              identifier: "event-space-\(space.id)", action: { choose(space) }) {
            GatheringPicture(pictures: model.gatheringPictures(space))
        }
    }

    private func choose(_ space: SpaceItem) {
        form.online = false
        form.choose(space)
        form.error = ""
    }
}

struct EventSignupPage: View {
    @Environment(\.theme) private var theme
    @Bindable var form: EventForm

    private var publicPlace: Bool { !form.online && form.audience == .everyone }

    var body: some View {
        VStack(spacing: 18) {
            if form.audience == .everyone { whoCanJoin }
            RefinedFormGroup {
                RefinedFormSwitch(icon: .userCheck, title: L10n.Events.confirmEveryone, identifier: "event-approval", isOn: form.approval) { form.approval = $0 }
                if publicPlace {
                    RefinedFormSwitch(icon: .mapPin, title: L10n.Events.addressAfterSignup, line: true, identifier: "event-address-attendees",
                                      isOn: form.addressFor == .attendees) { form.addressFor = $0 ? .attendees : .everyone }
                }
            }
            VStack(spacing: 8) {
                ForEach(Array(form.questions.enumerated()), id: \.element.id) { entry in
                    EventQuestionRow(form: form, index: entry.offset, required: entry.element.required)
                }
                if form.questions.count < ItemCopy.maxQuestions {
                    RefinedFormAdd(icon: .plus, title: L10n.Events.askQuestion, identifier: "event-add-question") {
                        form.questions.append(SignupQuestion(id: ItemValidation.questionId(form.questions), text: "", required: true))
                    }
                }
            }
            if !form.questions.isEmpty { RefinedFormHint(L10n.Events.questionsHint) }
            if !form.online, form.audience != .everyone { RefinedFormHint(L10n.Events.addressPrivateHint) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("signup-settings")
    }

    private var whoCanJoin: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Events.whoCanJoin).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
                .padding(.leading, 6)
                .accessibilityAddTraits(.isHeader)
            RefinedFormRow(icon: .users, title: L10n.Events.joinEveryone, note: L10n.Events.joinEveryoneNote, end: nil,
                           selected: form.who == .everyone, identifier: "event-who-everyone") { form.who = .everyone }
            RefinedFormRow(icon: .sparkles, title: L10n.Events.joinPlus, note: L10n.Events.joinPlusNote, end: nil,
                           selected: form.who == .plus, identifier: "event-who-plus") { form.who = .plus }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Events.whoCanJoin)
    }
}

private struct EventQuestionRow: View {
    @Environment(\.theme) private var theme
    let form: EventForm
    let index: Int
    let required: Bool

    var body: some View {
        let number = L10nFormat.number(index + 1)
        VStack(alignment: .trailing, spacing: 0) {
            RefinedFormField(label: L10n.Events.questionNumber(number: number), placeholder: L10n.Events.questionPlaceholder, text: text,
                             limit: ItemCopy.maxQuestion, icon: .circleHelp, identifier: "event-question-\(index)")
            HStack(spacing: 4) {
                requiredButton
                Button(action: remove) {
                    RefinedIcon(.x, size: 18).foregroundStyle(theme.ink).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(L10n.Events.removeQuestion(number: number))
                .accessibilityIdentifier("event-question-remove-\(index)")
            }
        }
    }

    private var text: Binding<String> {
        Binding(get: { form.questions[safe: index]?.text ?? "" },
                set: { if form.questions.indices.contains(index) { form.questions[index].text = $0 } })
    }

    private var requiredButton: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(required ? theme.accent : .clear)
                    .overlay { RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(required ? theme.accent : theme.ink, lineWidth: 1.5) }
                    .overlay { if required { RefinedIcon(.check, size: 13, lineWidth: 3).foregroundStyle(theme.inverse) } }
                    .frame(width: 18, height: 18)
                Text(L10n.Events.required).font(RefinedText.small).foregroundStyle(theme.ink)
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(L10n.Events.required)
        .accessibilityValue(required ? L10n.Common.on : L10n.Common.off)
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier("event-question-required-\(index)")
    }

    private func toggle() {
        if form.questions.indices.contains(index) { form.questions[index].required.toggle() }
    }

    private func remove() {
        if form.questions.indices.contains(index) { form.questions.remove(at: index) }
    }
}

struct EventTicketPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Bindable var form: EventForm

    var body: some View {
        let parents = form.parentOptions(model)
        VStack(spacing: 18) {
            RefinedFormGroup {
                RefinedFormSwitch(icon: .ticket, title: L10n.Events.ticketRequiredCheck, identifier: "event-ticket-required",
                                  isOn: form.ticketRequired) { form.ticketRequired = $0 }
                RefinedFormSwitch(icon: .externalLink, title: L10n.Events.externalCheck, line: true, identifier: "event-external",
                                  isOn: form.external) { form.external = $0 }
            }
            if form.external {
                RefinedFormField(label: L10n.Events.externalPageLink, placeholder: "https://", text: $form.externalUrl, limit: 2000, kind: .url, // i18n-ignore: URL scheme
                                 identifier: "event-external-url")
                RefinedFormHint(L10n.Events.externalHint)
            }
            if !parents.isEmpty || !form.parentEventId.isEmpty { parentPicker(parents) }
        }
    }

    /// The conference or festival it belongs to.
    private func parentPicker(_ parents: [EventItem]) -> some View {
        VStack(spacing: 8) {
            Text(L10n.Events.parentPicker).font(RefinedText.bodyStrong).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            RefinedFormRow(icon: .calendar, title: L10n.Events.standalone, end: nil, selected: form.parentEventId.isEmpty,
                           identifier: "standalone-event") { form.parentEventId = "" }
            if !form.parentEventId.isEmpty, !parents.contains(where: { $0.id == form.parentEventId }) {
                RefinedFormRow(icon: .calendarDays, title: L10n.Events.currentConference, end: nil, selected: true, identifier: "current-conference") {}
            }
            ForEach(parents) { parent in
                RefinedFormRow(title: parent.title, note: parent.date, end: nil, selected: parent.id == form.parentEventId,
                               identifier: "conference-\(parent.id)", action: { form.parentEventId = parent.id }) {
                    GatheringPicture(pictures: model.gatheringPictures(parent))
                }
            }
        }
    }
}

struct EventInvitePage: View {
    @Environment(AppModel.self) private var model
    let form: EventForm

    var body: some View {
        let people = model.invitableConnections
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                ForEach(people) { person in
                    RefinedFormRow(title: person.name, end: nil, selected: form.invitees.contains(person.id), identifier: "invite-\(person.id)",
                                   action: { form.toggleInvited(person.id) }) {
                        Avatar(path: person.avatar, size: 56, id: person.id, name: person.name)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Events.invite)
            .accessibilityIdentifier("event-invitees")
            RefinedFormHint(people.isEmpty ? L10n.Events.connectFirst : L10n.Events.audienceInvitedHint)
        }
    }
}

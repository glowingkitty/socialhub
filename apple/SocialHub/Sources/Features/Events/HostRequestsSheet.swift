// The host's list of people who want to join an event (docs/specs/events-projects.md "Who can join, and
// the rush guard"): one by one, or all that are on this list together. People who ask while it is open
// are not decided with them. Opens from the event, the banner and the notification.
//
// Web counterparts: frontend/src/lib/components/HostRequests.tsx, HostRequests.css
import SwiftUI
import SocialHubKit

struct HostRequestsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let eventId: String
    let close: () -> Void
    @State private var people: [ItemAttendee]?
    @State private var joining: EventJoining?
    @State private var all = false
    @State private var busy = false

    private var event: EventItem? { model.event(eventId) }

    var body: some View {
        RefinedSheet(title: people.map(HostRequestsList.title) ?? event?.title ?? "", note: note, tint: Color.hex(0x6b3a28), width: 540,
                     identifier: "host-requests", close: close) {
            if let people { list(people) } else { Color.clear.frame(height: 200) }
        }
        .task { await load() }
    }

    private var note: String? {
        guard let people else { return nil }
        return people.isEmpty || event?.body?.signup?.approval == true ? event?.title : L10n.Events.requestsRush
    }

    private func list(_ people: [ItemAttendee]) -> some View {
        VStack(spacing: 13) {
            LazyVStack(spacing: 8) {
                ForEach(all ? people : Array(people.prefix(HostRequestsList.first))) { person in
                    HostRequestRow(person: person, questions: event?.body?.signup?.questions ?? []) { accepted in one(person, accepted: accepted) }
                }
            }
            if !all, people.count > HostRequestsList.first {
                Button { all = true } label: {
                    Text(L10n.Events.requestsShowAll(count: people.count)).font(.lexend(16, .semibold)).foregroundStyle(theme.accent)
                        .padding(.horizontal, 20).frame(minHeight: 46).contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("host-requests-all")
            }
            if let joining {
                RefinedFormGroup {
                    RefinedFormSwitch(icon: .sparkles, title: L10n.Events.requestsPlusOnly, identifier: "host-requests-plus",
                                      isOn: joining.who == .plus) { on in plusOnly(on) }
                }
            }
            if people.count > 1 {
                RefinedMainButton(title: L10n.Events.requestsLetAllIn(count: people.count), icon: .check, maxWidth: .infinity, height: 56,
                                  identifier: "host-requests-let-in") { everyone(people, accepted: true) }
                HostRequestsDecline { everyone(people, accepted: false) }
            }
        }
        .disabled(busy)
    }

    // MARK: Actions

    private func load() async {
        do {
            let list = try await model.attendees(eventId)
            joining = try await model.eventJoining(eventId)
            people = HostRequestsList.waiting(list)
        } catch is CancellationError {
        } catch {
            model.notify(ItemCopy.error(error))
            close()
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await action() } catch { model.notify(ItemCopy.error(error)) }
        }
    }

    private func one(_ person: ItemAttendee, accepted: Bool) {
        run {
            try await model.decideSignup(eventId, person: person.id, accepted: accepted)
            model.notify(ItemCopy.decided(person.name, accepted: accepted))
            people?.removeAll { $0.id == person.id }
            if people?.isEmpty != false { close() }
        }
    }

    private func everyone(_ seen: [ItemAttendee], accepted: Bool) {
        run {
            try await model.decideSignups(eventId, people: seen.map(\.id), accepted: accepted)
            model.notify(accepted ? L10n.Events.requestsLetIn(count: seen.count) : L10n.Events.requestsDeclined(count: seen.count))
            close()
        }
    }

    private func plusOnly(_ on: Bool) {
        run { joining = try await model.eventJoining(eventId, who: on ? .plus : .everyone) }
    }
}

private struct HostRequestRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let person: ItemAttendee
    let questions: [SignupQuestion]
    let decide: (Bool) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Avatar(path: model.person(person.id)?.avatar, size: 46, id: person.id, name: person.name)
            VStack(alignment: .leading, spacing: 1) {
                Text(person.name).font(.lexend(17, .semibold)).foregroundStyle(theme.ink)
                if !when.isEmpty { Text(when).font(.lexend(14)).foregroundStyle(theme.ink.opacity(0.8)) }
                ForEach(questions.filter { !(person.answers[$0.id] ?? "").isEmpty }) { question in
                    Text(question.text).font(.lexend(14)).foregroundStyle(theme.ink.opacity(0.8))
                    Text(person.answers[question.id] ?? "").font(.lexend(14, .medium)).foregroundStyle(theme.ink)
                }
                if person.answersUnreadable {
                    Text(L10n.Events.answersUnreadable).font(.lexend(14)).foregroundStyle(theme.ink.opacity(0.8))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            RefinedRoundButton(icon: .x, label: L10n.Events.declineName(name: person.name), size: 46, iconSize: 20,
                               identifier: "host-decline-\(person.id)") { decide(false) }
                .environment(\.refinedField, theme.ink.opacity(0.13))
            RefinedRoundButton(icon: .check, label: L10n.Events.letIn(name: person.name), tone: .primary, size: 46, iconSize: 22,
                               identifier: "host-accept-\(person.id)") { decide(true) }
        }
        .padding(.vertical, 7).padding(.leading, 7).padding(.trailing, 8)
        .background(field ?? theme.surface, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private var when: String {
        let time = person.at.map { L10nFormat.relative($0, short: false) }
        guard person.guest else { return time ?? "" }
        return time.map { L10n.Events.requestGuest(when: $0) } ?? L10n.Events.guest
    }
}

private struct HostRequestsDecline: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    @Environment(\.isEnabled) private var enabled
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(L10n.Events.requestsDeclineAll).font(.lexend(16, .semibold)).foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(field ?? theme.surface, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.pressableFlat)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityIdentifier("host-requests-decline")
    }
}
